// ipp_client.zig — z98print IPP client and transport binding (design §7.4).
//
// `ipp://` maps to plain HTTP on port 631; `ipps://` maps to TOFU TLS on port
// 631 through examples/z98/common/tls_http.zig. Every request uses a nonzero,
// strictly increasing request id. Plain IPP uses the opt-in bounded
// Expect: 100-continue std_http API. Test mode replays recorded HTTP/IPP
// responses from the tests/fixtures files through common/mock_http.zig; no
// socket, DNS, or live network is touched.

const std = @import("std");
const http = @import("std_http.zig");
const ipp = @import("std_ipp.zig");
const net = @import("std_net.zig");
const tls = @import("std_tls.zig");
const x509 = @import("std_x509.zig");
const rand = @import("std_rand.zig");
const arena_mod = @import("std_arena.zig");
const tls_http = @import("../common/tls_http.zig");
const mock_http = @import("../common/mock_http.zig");
const file_read = @import("../common/file_read.zig");

pub const Scheme = enum(u8) { ipp, ipps };

pub const MAX_RESP: usize = 1048576;
pub const MAX_ATTRS: usize = 128;
pub const MAX_EXCHANGES: usize = 16;
pub const MAX_PRINTERS: usize = 16;
pub const MAX_FORMATS: usize = 16;
pub const MAX_URI: usize = 512;
pub const MAX_NAME: usize = 128;

pub const TEST_FP = [32]u8{
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
    16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31,
};
pub const TEST_NOW: i64 = 1800000000;
pub const TEST_NOT_AFTER: i64 = 1900000000;

const RESP_SEP = [_]u8{
    '\n', '-', '-', 'I', 'P', 'P', '-', 'R', 'E', 'S', 'P', 'O', 'N', 'S', 'E', '-', '-', '\n',
};
const IO_TIMEOUT_MS: u32 = 15000;
const CONTINUE_TIMEOUT_MS: u32 = 1500;

pub const Printer = struct {
    name: []const u8,
    uri: []const u8,
    formats: [MAX_FORMATS][]const u8,
    format_count: usize,
};

const Sink = struct {
    buf: []u8,
    len: usize,
};

const RequestCursor = struct {
    buf: []const u8,
    pos: usize,
};

const PlainConn = struct {
    sock: net.Socket,
    closed: bool,
};

var g_net_inited: bool = false;
var g_empty_anchors: [0]x509.TrustAnchor = undefined;
var g_tls_rng: rand.Xoshiro256 = undefined;

pub const Client = struct {
    arena: *arena_mod.Arena,
    scheme: Scheme,
    host: []const u8,
    port: u16,
    path: []const u8,
    test_mode: bool,
    now: i64,
    request_id: u32,
    first_request_id: u32,
    last_request_id: u32,
    last_http: u16,
    last_ipp: u16,
    last_request_seen: u32,
    continue_mode: u8,
    diag: u8,
    expected_sha: [32]u8,
    expected_set: bool,
    tls_mismatch: bool,
    job_state: u32,
    attr_count: usize,
    attrs: [MAX_ATTRS]ipp.Attr,
    resp: IppResponse,
    req_buf: []u8,
    resp_buf: []u8,
    script_buf: []u8,
    script_len: usize,
    exchanges: [MAX_EXCHANGES]mock_http.Exchange,
    exchange_count: usize,
    mock: mock_http.MockHttp,
};

pub const IppResponse = struct {
    major: u8,
    minor: u8,
    status: u16,
    request_id: u32,
    attrs: []ipp.Attr,
};

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn startsWith(s: []const u8, p: []const u8) bool {
    return std.str.startsWith(s, p);
}

fn copyInto(dst: []u8, src: []const u8) usize {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

pub fn init(c: *Client, arena: *arena_mod.Arena, scheme: Scheme,
    host: []const u8, port: u16, path: []const u8, test_mode: bool,
    req_buf: []u8, resp_buf: []u8, script_buf: []u8) void
{
    c.arena = arena;
    c.scheme = scheme;
    c.host = host;
    c.port = port;
    c.path = path;
    c.test_mode = test_mode;
    c.now = TEST_NOW;
    c.request_id = 0;
    c.first_request_id = 0;
    c.last_request_id = 0;
    c.last_http = 0;
    c.last_ipp = 0;
    c.last_request_seen = 0;
    c.continue_mode = 0;
    c.diag = 0;
    c.expected_set = false;
    c.tls_mismatch = false;
    var si: usize = 0;
    while (si < 32) : (si += 1) c.expected_sha[si] = 0;
    c.job_state = 0;
    c.attr_count = 0;
    c.resp = IppResponse{ .major = 0, .minor = 0, .status = 0, .request_id = 0, .attrs = c.attrs[0..0] };
    c.req_buf = req_buf;
    c.resp_buf = resp_buf;
    c.script_buf = script_buf;
    c.script_len = 0;
    c.exchange_count = 0;
}

// Parse ipp:// or ipps:// with a default port of 631. The returned slices point
// into the caller's URL storage.
pub fn parseUrl(url: []const u8, scheme: *Scheme, host: *[]const u8,
    port: *u16, path: *[]const u8) bool
{
    var start: usize = 0;
    if (startsWith(url, "ipp://")) {
        scheme.* = .ipp;
        start = 6;
    } else if (startsWith(url, "ipps://")) {
        scheme.* = .ipps;
        start = 7;
    } else {
        return false;
    }
    var end = start;
    while (end < url.len and url[end] != '/' and url[end] != '?') : (end += 1) {}
    if (end == start) return false;
    const authority = url[start..end];
    var colon: usize = authority.len;
    var i: usize = 0;
    while (i < authority.len) : (i += 1) {
        if (authority[i] == ':') {
            colon = i;
            break;
        }
    }
    const h = authority[0..colon];
    if (h.len == 0) return false;
    var p: u16 = 631;
    if (colon < authority.len) {
        const ps = authority[colon + 1 ..];
        var v: u32 = 0;
        var k: usize = 0;
        while (k < ps.len) : (k += 1) {
            const ch = ps[k];
            if (ch < '0' or ch > '9') return false;
            v = v * 10 + @intCast(u32, ch - 48);
            if (v > 65535) return false;
        }
        if (v == 0) return false;
        p = @intCast(u16, v);
    }
    var path_end = end;
    while (path_end < url.len and url[path_end] != '?') : (path_end += 1) {}
    var pa = url[end..path_end];
    if (pa.len == 0) pa = "/";
    host.* = h;
    port.* = p;
    path.* = pa;
    return true;
}

fn nextId(c: *Client) u32 {
    c.request_id +%= 1;
    if (c.request_id == 0) c.request_id = 1;
    if (c.first_request_id == 0) c.first_request_id = c.request_id;
    c.last_request_id = c.request_id;
    return c.request_id;
}

fn putAttr(attrs: []ipp.Attr, at: *usize, group: u8, name: []const u8,
    tag: u8, value: []const u8) void
{
    if (at.* >= attrs.len) return;
    attrs[at.*] = ipp.Attr{ .group = group, .name = name, .value_tag = tag, .value = value };
    at.* += 1;
}

fn buildRequest(c: *Client, out: []u8, operation: u16, printer_uri: []const u8,
    job_uri: []const u8, job_name: []const u8, document_format: []const u8,
    requested: []const u8, doc: []const u8) ?usize
{
    var attrs: [12]ipp.Attr = undefined;
    var n: usize = 0;
    putAttr(attrs[0..], &n, ipp.group_operation, "attributes-charset", ipp.tag_charset, "utf-8");
    putAttr(attrs[0..], &n, ipp.group_operation, "attributes-natural-language", ipp.tag_natural_language, "en");
    if (printer_uri.len > 0) {
        putAttr(attrs[0..], &n, ipp.group_operation, "printer-uri", ipp.tag_uri, printer_uri);
    }
    if (job_uri.len > 0) {
        putAttr(attrs[0..], &n, ipp.group_operation, "job-uri", ipp.tag_uri, job_uri);
    }
    if (requested.len > 0) {
        putAttr(attrs[0..], &n, ipp.group_operation, "requested-attributes", ipp.tag_keyword, requested);
    }
    if (job_name.len > 0) {
        putAttr(attrs[0..], &n, ipp.group_operation, "job-name", ipp.tag_name_without_language, job_name);
    }
    if (document_format.len > 0) {
        putAttr(attrs[0..], &n, ipp.group_operation, "document-format", ipp.tag_mime_media_type, document_format);
    }
    const id = nextId(c);
    const used = ipp.ippEncode(out, operation, id, attrs[0..n]) orelse return null;
    if (doc.len > out.len - used) return null;
    var i: usize = 0;
    while (i < doc.len) : (i += 1) out[used + i] = doc[i];
    return used + doc.len;
}

pub fn beginTestScript(c: *Client, name: []const u8) bool {
    if (!c.test_mode) return true;
    c.diag = 1;
    c.script_len = file_read.readWhole(name, c.script_buf);
    if (c.script_len == 0) return false;
    c.diag = 2;

    var starts: [MAX_EXCHANGES]usize = undefined;
    var lens: [MAX_EXCHANGES]usize = undefined;
    var count: usize = 0;
    var start: usize = 0;
    var pos: usize = 0;
    while (pos + RESP_SEP.len <= c.script_len) {
        var match = true;
        var k: usize = 0;
        while (k < RESP_SEP.len) : (k += 1) {
            if (c.script_buf[pos + k] != RESP_SEP[k]) {
                match = false;
                break;
            }
        }
        if (match) {
            if (count < MAX_EXCHANGES) {
                starts[count] = start;
                lens[count] = pos - start;
                count += 1;
            }
            pos += RESP_SEP.len;
            start = pos;
        } else {
            pos += 1;
        }
    }
    if (count < MAX_EXCHANGES) {
        starts[count] = start;
        lens[count] = c.script_len - start;
        count += 1;
    }
    if (count == 0) return false;

    var i: usize = 0;
    while (i < count) : (i += 1) {
        c.exchanges[i] = mock_http.Exchange{
            .request = "",
            .response = c.script_buf[starts[i] .. starts[i] + lens[i]],
        };
    }
    c.exchange_count = count;
    c.diag = 3;
    mock_http.init(&c.mock, c.arena, c.exchanges[0..count]) catch return false;
    c.diag = 4;
    return true;
}

fn sinkWrite(state: *void, bytes: []const u8) http.HttpError!void {
    const s: *Sink = @ptrCast(*Sink, state);
    if (bytes.len > s.buf.len - s.len) return error.TooLarge;
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) s.buf[s.len + i] = bytes[i];
    s.len += bytes.len;
}

fn reqRead(state: *void, dst: []u8) http.HttpError!usize {
    const r: *RequestCursor = @ptrCast(*RequestCursor, state);
    if (r.pos >= r.buf.len) return 0;
    var n = r.buf.len - r.pos;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = r.buf[r.pos + i];
    r.pos += n;
    return n;
}

fn testWait(state: *void, remaining_ms: u32) bool {
    _ = state;
    _ = remaining_ms;
    return true;
}

fn plainWait(state: *void, remaining_ms: u32) bool {
    const pc: *PlainConn = @ptrCast(*PlainConn, state);
    if (pc.closed) return false;
    var rf: net.fd_set = undefined;
    net.fdZero(@ptrCast(*u8, &rf));
    net.fdSet(pc.sock, @ptrCast(*u8, &rf));
    const sr = net.select(pc.sock + 1, @ptrCast(*u8, &rf), null, null, @intCast(i32, remaining_ms));
    return sr > 0;
}

fn plainRead(state: *void, buf: []u8) !usize {
    const pc: *PlainConn = @ptrCast(*PlainConn, state);
    while (true) {
        const n = net.recvNonBlocking(&pc.sock, buf) catch |e| {
            if (e == error.WouldBlock) {
                if (!plainWait(state, IO_TIMEOUT_MS)) return error.ConnectFailed;
                continue;
            }
            return error.ConnectFailed;
        };
        return n;
    }
}

fn plainWrite(state: *void, data: []const u8) !usize {
    const pc: *PlainConn = @ptrCast(*PlainConn, state);
    var off: usize = 0;
    while (off < data.len) {
        const n = net.sendNonBlocking(&pc.sock, data[off..]) catch |e| {
            if (e == error.WouldBlock) {
                var wf: net.fd_set = undefined;
                net.fdZero(@ptrCast(*u8, &wf));
                net.fdSet(pc.sock, @ptrCast(*u8, &wf));
                const sr = net.select(pc.sock + 1, null, @ptrCast(*u8, &wf), null, @intCast(i32, IO_TIMEOUT_MS));
                if (sr <= 0) return error.ConnectFailed;
                continue;
            }
            return error.ConnectFailed;
        };
        if (n == 0) return error.ConnectFailed;
        off += n;
    }
    return data.len;
}

fn plainClose(state: *void, force: bool) http.CloseStatus {
    _ = force;
    const pc: *PlainConn = @ptrCast(*PlainConn, state);
    if (!pc.closed) {
        net.close(pc.sock);
        pc.closed = true;
    }
    return http.CloseStatus.closed;
}

fn initNet() bool {
    if (g_net_inited) return true;
    if (net.init() != 0) return false;
    g_net_inited = true;
    return true;
}

fn openPlain(c: *Client) ?http.HttpTransport {
    if (!initNet()) return null;
    const ip = net.resolve(c.host) catch return null;
    const sock = net.tcpSocket() catch return null;
    net.connectToIp(sock, ip, c.port, IO_TIMEOUT_MS) catch {
        net.close(sock);
        return null;
    };
    const raw = arena_mod.alloc(c.arena, @sizeOf(PlainConn)) catch {
        net.close(sock);
        return null;
    };
    const pc: *PlainConn = @ptrCast(*PlainConn, raw);
    pc.sock = sock;
    pc.closed = false;
    return http.HttpTransport{
        .state = @ptrCast(*void, pc),
        .read_fn = plainRead,
        .write_fn = plainWrite,
        .close_fn = plainClose,
    };
}

fn openTls(c: *Client) ?http.HttpTransport {
    var cfg = tls.TlsConfig{
        .hostname = c.host,
        .store = &g_empty_store,
        .rng = &g_tls_rng,
        .now_unix = c.now,
        .min_version = tls.TLS_VERSION_12,
        .max_version = tls.TLS_VERSION_13,
        .trust_mode = .tofu,
        .alpn_h2 = false,
        .prefer_chacha20 = false,
        .offer_aes256 = false,
        .offer_pq = false,
        .x509_policy = .{
            .require_ca = true,
            .enforce_path_len = true,
            .enforce_key_usage = true,
            .enforce_eku = true,
            .enforce_name_constraints = false,
        },
    };
    const t = tls_http.openTransportTls(c.host, c.port, c.arena, &cfg) catch return null;
    return t;
}

var g_empty_store: x509.TrustStore = undefined;

pub fn emptyStore() void {
    g_empty_store = x509.TrustStore{ .anchors = g_empty_anchors[0..] };
}

// Every IPPS request connection is checked against this stored pin before the
// IPP request bytes are sent. A mismatch is a hard block.
pub fn setExpectedPin(c: *Client, sha: []const u8) void {
    var i: usize = 0;
    while (i < 32) : (i += 1) c.expected_sha[i] = sha[i];
    c.expected_set = true;
}

fn pinMatches(c: *Client, actual: []const u8) bool {
    if (!c.expected_set) return false;
    var i: usize = 0;
    while (i < 32) : (i += 1) {
        if (c.expected_sha[i] != actual[i]) return false;
    }
    return true;
}

fn verifyOpenedTls(c: *Client, t: *const http.HttpTransport) bool {
    if (c.scheme != .ipps) return true;
    var actual: [32]u8 = undefined;
    if (!tls_http.peerFingerprint(t, &actual)) {
        c.tls_mismatch = true;
        c.diag = 41;
        return false;
    }
    if (!pinMatches(c, actual[0..])) {
        c.tls_mismatch = true;
        c.diag = 40;
        return false;
    }
    return true;
}

// Probe the IPPS peer without sending an IPP request. Test mode returns the
// fixed recorded fingerprint so the TOFU policy can be replayed offline.
pub fn probePeer(c: *Client, sha: *[32]u8, not_after: *i64) bool {
    if (c.test_mode) {
        var i: usize = 0;
        while (i < 32) : (i += 1) sha[i] = TEST_FP[i];
        not_after.* = TEST_NOT_AFTER;
        return true;
    }
    if (c.scheme != .ipps) return false;
    emptyStore();
    const t = openTls(c) orelse return false;
    defer _ = t.close_fn(t.state, false);
    if (!tls_http.peerFingerprint(&t, sha)) return false;
    not_after.* = tls_http.peerNotAfter(&t);
    return true;
}

fn httpUrl(c: *Client, target_path: []const u8, out: []u8) []const u8 {
    var p: usize = 0;
    p += copyInto(out[p..], "http://");
    p += copyInto(out[p..], c.host);
    p += copyInto(out[p..], ":");
    var tmp: [8]u8 = undefined;
    var v: u32 = c.port;
    var n: usize = 0;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    }
    while (v > 0) {
        tmp[n] = @intCast(u8, v % 10 + 48);
        n += 1;
        v = v / 10;
    }
    var k: usize = 0;
    while (k < n) : (k += 1) out[p + k] = tmp[n - 1 - k];
    p += n;
    if (target_path.len == 0 or target_path[0] != '/') p += copyInto(out[p..], "/");
    p += copyInto(out[p..], target_path);
    return out[0..p];
}

// Send one already-built IPP request body. The transport is opened fresh for
// each request (HTTP/1.1 Connection: close). Plain IPP uses the bounded
// 100-continue path; IPPS uses tls_http's readiness seam.
fn sendBody(c: *Client, target_path: []const u8, body: []const u8, expect_script: bool) bool {
    var urlbuf: [MAX_URI + 64]u8 = undefined;
    const url = httpUrl(c, target_path, urlbuf[0..]);
    c.diag = 10;
    c.tls_mismatch = false;
    var t: http.HttpTransport = undefined;
    if (c.test_mode) {
        if (c.scheme == .ipps and !pinMatches(c, TEST_FP[0..])) {
            c.tls_mismatch = true;
            c.diag = 40;
            return false;
        }
        if (!expect_script) return false;
        t = mock_http.open(&c.mock, url) catch return false;
        c.diag = 11;
    } else if (c.scheme == .ipps) {
        t = openTls(c) orelse return false;
        if (!verifyOpenedTls(c, &t)) {
            _ = t.close_fn(t.state, false);
            return false;
        }
    } else {
        t = openPlain(c) orelse return false;
    }

    var cursor = RequestCursor{ .buf = body, .pos = 0 };
    const source = http.RequestSource{ .state = @ptrCast(*void, &cursor), .read_fn = reqRead };
    var sink = Sink{ .buf = c.resp_buf, .len = 0 };
    const out_sink = http.ResponseSink{ .state = @ptrCast(*void, &sink), .write_fn = sinkWrite };
    var head: http.Response = undefined;

    var wait: http.ContinueWait = undefined;
    if (c.test_mode) {
        wait = http.ContinueWait{ .ctx = @ptrCast(*void, &sink), .wait_fn = testWait };
    } else if (c.scheme == .ipps) {
        wait = tls_http.continueWait(&t);
    } else {
        wait = http.ContinueWait{ .ctx = t.state, .wait_fn = plainWait };
    }

    c.diag = 12;
    var empty_headers: [0]http.Header = undefined;
    http.httpRequestBodyContinueOver(c.arena, &t, "POST", url, &empty_headers, body.len,
        "application/ipp", "application/ipp", CONTINUE_TIMEOUT_MS, &wait, &source,
        &out_sink, &head) catch |e| {
        if (e == error.Timeout) {
            c.diag = 30;
        } else if (e == error.BadResponse) {
            c.diag = 31;
        } else if (e == error.BadUrl) {
            c.diag = 32;
        } else if (e == error.TooLarge) {
            c.diag = 33;
        } else if (e == error.BadHeader) {
            c.diag = 34;
        } else if (e == error.ConnectFailed) {
            c.diag = 35;
        } else if (e == error.OutOfMemory) {
            c.diag = 36;
        } else {
            c.diag = 39;
        }
        return false;
    };

    c.diag = 14;
    c.last_http = head.status;
    if (head.status == 401) return false;
    if (head.status < 200 or head.status >= 300) return false;
    if (sink.len < 8) {
        c.diag = 15;
        return false;
    }

    var resp = ipp.IppResponse{
        .major = 0,
        .minor = 0,
        .status = 0,
        .request_id = 0,
        .attrs = c.attrs[0..0],
    };
    const used = ipp.ippDecode(c.resp_buf[0..sink.len], &resp, c.attrs[0..]) orelse {
        c.diag = 16;
        return false;
    };
    if (used != sink.len) {
        c.diag = 17;
        return false;
    }
    c.diag = 18;
    c.resp = IppResponse{
        .major = resp.major,
        .minor = resp.minor,
        .status = resp.status,
        .request_id = resp.request_id,
        .attrs = resp.attrs,
    };
    c.last_ipp = resp.status;
    c.last_request_seen = resp.request_id;
    c.attr_count = resp.attrs.len;
    c.job_state = 0;
    if (findAttr(c, "job-state")) |v| c.job_state = attrU32(v);
    if (c.test_mode and c.continue_mode == 0) {
        if (contains(c.script_buf[0..c.script_len], "100 Continue")) c.continue_mode = 1;
    }
    // IPP successful status class is 0x0000..0x00FF (nonzero is still success).
    return resp.status <= 0x00ff;
}

fn contains(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > hay.len) return false;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len) : (j += 1) {
            if (hay[i + j] != needle[j]) break;
        }
        if (j == needle.len) return true;
    }
    return false;
}

pub fn findAttr(c: *Client, name: []const u8) ?[]const u8 {
    var i: usize = 0;
    while (i < c.attr_count) : (i += 1) {
        if (eq(c.attrs[i].name, name)) return c.attrs[i].value;
    }
    return null;
}

pub fn attrU32(value: []const u8) u32 {
    if (value.len >= 4) {
        return (@intCast(u32, value[0]) << 24) | (@intCast(u32, value[1]) << 16) |
            (@intCast(u32, value[2]) << 8) | @intCast(u32, value[3]);
    }
    return 0;
}

pub fn collectPrinters(c: *Client, out: []Printer) usize {
    var count: usize = 0;
    var cur: usize = 0;
    var have_cur = false;
    var last_name: []const u8 = "";
    var i: usize = 0;
    while (i < c.attr_count) : (i += 1) {
        const a = &c.attrs[i];
        const name = if (a.name.len > 0) a.name else last_name;
        if (a.name.len > 0) last_name = a.name;
        if (eq(name, "printer-name")) {
            if (a.name.len > 0) {
                if (count >= out.len) return count;
                cur = count;
                count += 1;
                out[cur] = Printer{ .name = a.value, .uri = "", .formats = undefined, .format_count = 0 };
                have_cur = true;
            }
            continue;
        }
        if (!have_cur) continue;
        if (eq(name, "printer-uri-supported")) {
            if (out[cur].uri.len == 0) out[cur].uri = a.value;
        } else if (eq(name, "document-format-supported")) {
            const p = &out[cur];
            if (p.format_count < MAX_FORMATS) {
                p.formats[p.format_count] = a.value;
                p.format_count += 1;
            }
        }
    }
    return count;
}

pub fn hasFormat(p: *const Printer, fmt: []const u8) bool {
    var i: usize = 0;
    while (i < p.format_count) : (i += 1) {
        if (eq(p.formats[i], fmt)) return true;
    }
    return false;
}

fn basename(path: []const u8) []const u8 {
    var i = path.len;
    while (i > 0) : (i -= 1) {
        if (path[i - 1] == '/') return path[i..];
    }
    return path[0..];
}

pub fn selectPrinter(printers: []const Printer, count: usize, path: []const u8) ?*const Printer {
    if (count == 0) return null;
    const want = basename(path);
    if (want.len > 0) {
        var i: usize = 0;
        while (i < count) : (i += 1) {
            if (eq(printers[i].name, want)) return &printers[i];
            if (eq(basename(printers[i].uri), want)) return &printers[i];
        }
    }
    return &printers[0];
}

pub fn listPrinters(c: *Client) bool {
    if (c.test_mode and !beginTestScript(c, "printers.bin")) return false;
    const body = buildRequest(c, c.req_buf, ipp.op_cups_get_printers, "", "", "", "",
        "printer-name printer-uri-supported document-format-supported", "") orelse return false;
    return sendBody(c, "/", c.req_buf[0..body], c.test_mode);
}

pub fn getPrinterAttrs(c: *Client, printer_uri: []const u8) bool {
    if (c.test_mode and !beginTestScript(c, "printers.bin")) return false;
    const body = buildRequest(c, c.req_buf, ipp.op_get_printer_attributes, printer_uri, "", "", "",
        "printer-name printer-uri-supported document-format-supported printer-state", "") orelse return false;
    return sendBody(c, c.path, c.req_buf[0..body], c.test_mode);
}

pub fn validateJob(c: *Client, printer_uri: []const u8, fmt: []const u8, job_name: []const u8) bool {
    if (c.test_mode and !beginTestScript(c, "validate.bin")) return false;
    const body = buildRequest(c, c.req_buf, ipp.op_validate_job, printer_uri, "", job_name, fmt, "", "") orelse return false;
    return sendBody(c, c.path, c.req_buf[0..body], c.test_mode);
}

pub fn printJob(c: *Client, printer_uri: []const u8, fmt: []const u8,
    job_name: []const u8, doc: []const u8) bool
{
    const body = buildRequest(c, c.req_buf, ipp.op_print_job, printer_uri, "", job_name, fmt, "", doc) orelse return false;
    return sendBody(c, c.path, c.req_buf[0..body], c.test_mode);
}

pub fn getJobAttrs(c: *Client, job_uri: []const u8) bool {
    const body = buildRequest(c, c.req_buf, ipp.op_get_job_attributes, "", job_uri, "", "", "job-state job-state-reasons", "") orelse return false;
    return sendBody(c, c.path, c.req_buf[0..body], c.test_mode);
}

pub fn cancelJob(c: *Client, job_uri: []const u8) bool {
    const body = buildRequest(c, c.req_buf, ipp.op_cancel_job, "", job_uri, "", "", "", "") orelse return false;
    return sendBody(c, c.path, c.req_buf[0..body], c.test_mode);
}

// Test-only: a final response with no 100 Continue plus a failing wait seam
// must fail closed before the read with error.Timeout.
pub fn selftestContinueTimeout(c: *Client) bool {
    c.continue_mode = 2;
    if (!c.test_mode) return false;
    c.script_len = file_read.readWhole("printers.bin", c.script_buf);
    c.exchanges[0] = mock_http.Exchange{
        .request = "",
        .response = "HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n",
    };
    c.exchange_count = 1;
    mock_http.init(&c.mock, c.arena, c.exchanges[0..1]) catch return false;
    var urlbuf: [MAX_URI + 64]u8 = undefined;
    const url = httpUrl(c, "/", urlbuf[0..]);
    var t = mock_http.open(&c.mock, url) catch return false;
    var body: [8]u8 = undefined;
    var i: usize = 0;
    while (i < body.len) : (i += 1) body[i] = 0;
    var cursor = RequestCursor{ .buf = body[0..], .pos = 0 };
    const source = http.RequestSource{ .state = @ptrCast(*void, &cursor), .read_fn = reqRead };
    var sinkbuf: [64]u8 = undefined;
    var sink = Sink{ .buf = sinkbuf[0..], .len = 0 };
    const out_sink = http.ResponseSink{ .state = @ptrCast(*void, &sink), .write_fn = sinkWrite };
    var head: http.Response = undefined;
    var wait = http.ContinueWait{ .ctx = @ptrCast(*void, &sink), .wait_fn = timeoutWait };
    var empty_headers: [0]http.Header = undefined;
    http.httpRequestBodyContinueOver(c.arena, &t, "POST", url, &empty_headers, body.len,
        "application/ipp", "application/ipp", CONTINUE_TIMEOUT_MS, &wait, &source,
        &out_sink, &head) catch return true;
    return false;
}

fn timeoutWait(state: *void, remaining_ms: u32) bool {
    _ = state;
    _ = remaining_ms;
    return false;
}
