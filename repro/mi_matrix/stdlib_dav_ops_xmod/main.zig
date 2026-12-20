// stdlib_dav_ops_xmod — STDLIB std_dav operations/status/auth/path boundary.
//
// Covers: GET streaming to sink with caller headers; PUT streaming from source
// with content type + If-Match ETag; MKCOL; DELETE If-Match; MOVE/COPY
// Destination percent-encoded URL + Overwrite T/F; Authorization only from
// Client.auth_value (never Basic, caller Authorization ignored); path
// re-encoding (%/space/UTF-8); invalid remote paths; status map 200/201/204
// success, 401 AuthRequired, 409/412 Conflict, 403/404/5xx BadResponse,
// redirect on non-followable PUT RedirectDenied; and app-side local write
// sanitization via std_path83.sanitizeFilename + reserveUnique collision
// (fixture-only file writes).
//
// GREEN: deterministic stdout `dav ops ok\n` (RUNRC=0).
const std = @import("std");
const dav = @import("std_dav.zig");
const http = @import("std_http.zig");
const path83 = @import("std_path83.zig");
const file = @import("std_file.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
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

fn endsWith(hay: []const u8, needle: []const u8) bool {
    if (needle.len > hay.len) return false;
    const off: usize = hay.len - needle.len;
    var i: usize = 0;
    while (i < needle.len) : (i += 1) {
        if (hay[off + i] != needle[i]) return false;
    }
    return true;
}

const Hop = struct {
    resp: []const u8,
    pos: usize,
    req: [4096]u8,
    req_len: usize,
    closes: u32,
};

var g_hops: [4]Hop = undefined;
var g_nhops: usize = 0;
var g_open_i: usize = 0;
var g_empty_src: [1]u8 = undefined;
var g_factory: http.TransportFactory = undefined;
var g_write_denied: bool = false;

fn hopsReset() void {
    g_nhops = 0;
    g_open_i = 0;
    g_write_denied = false;
}

fn hopAdd(resp: []const u8) void {
    if (g_nhops >= g_hops.len) @panic("hops full");
    g_hops[g_nhops] = Hop{
        .resp = resp,
        .pos = 0,
        .req = undefined,
        .req_len = 0,
        .closes = 0,
    };
    g_nhops += 1;
}

fn one(resp: []const u8) void {
    hopsReset();
    hopAdd(resp);
}

fn hopRead(state: *void, buf: []u8) !usize {
    var h: *Hop = @ptrCast(*Hop, state);
    if (h.pos >= h.resp.len) return 0;
    if (buf.len == 0) return 0;
    var n = h.resp.len - h.pos;
    if (n > buf.len) n = buf.len;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        buf[i] = h.resp[h.pos + i];
    }
    h.pos += n;
    return n;
}

fn hopWrite(state: *void, data: []const u8) !usize {
    var h: *Hop = @ptrCast(*Hop, state);
    if (g_write_denied) return error.RedirectDenied;
    var i: usize = 0;
    while (i < data.len and h.req_len < h.req.len) : (i += 1) {
        h.req[h.req_len] = data[i];
        h.req_len += 1;
    }
    return data.len;
}

fn hopClose(state: *void, force: bool) http.CloseStatus {
    _ = force;
    var h: *Hop = @ptrCast(*Hop, state);
    h.closes += 1;
    return http.CloseStatus.closed;
}

fn hopOpen(state: *void, url: []const u8) http.HttpError!http.HttpTransport {
    _ = state;
    _ = url;
    if (g_open_i >= g_nhops) return error.BadResponse;
    const h = &g_hops[g_open_i];
    g_open_i += 1;
    return http.HttpTransport{
        .state = @ptrCast(*void, h),
        .read_fn = hopRead,
        .write_fn = hopWrite,
        .close_fn = hopClose,
    };
}

fn newClient(ar: *std.arena.Arena, base: []const u8, auth: []const u8) dav.DavError!dav.Client {
    g_factory = http.TransportFactory{ .state = @ptrCast(*void, &g_empty_src), .open_fn = hopOpen };
    return dav.clientInit(ar, base, auth, &g_factory);
}

fn reqOf(i: usize) []const u8 {
    return g_hops[i].req[0..g_hops[i].req_len];
}

const Sink = struct {
    buf: [1024]u8,
    len: usize,
    calls: u32,
};

fn sinkWrite(state: *void, data: []const u8) http.HttpError!void {
    var s: *Sink = @ptrCast(*Sink, state);
    s.calls += 1;
    if (s.len + data.len > s.buf.len) return error.TooLarge;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        s.buf[s.len + i] = data[i];
    }
    s.len += data.len;
    return;
}

const Source = struct {
    bytes: []const u8,
    pos: usize,
    step: usize,
};

fn sourceRead(state: *void, dst: []u8) http.HttpError!usize {
    var s: *Source = @ptrCast(*Source, state);
    const remain = s.bytes.len - s.pos;
    if (remain == 0) return 0;
    var n: usize = remain;
    if (n > s.step) n = s.step;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        dst[i] = s.bytes[s.pos + i];
    }
    s.pos += n;
    return n;
}

fn zeroRead(state: *void, dst: []u8) http.HttpError!usize {
    _ = state;
    _ = dst;
    return 0;
}

var g_storage: [1048576]u8 = undefined;

fn testInvalidPaths() void {
    var ar = std.arena.init(g_storage[0..]);
    var bads = [_][]const u8{
        "/etc/passwd",
        "//server/share",
        "../x",
        "..",
        "a/../b",
        "a\\b",
        "C:/x",
        "C:foo",
        "a\x01b",
        "a\x7fb",
        "http://evil/x",
    };
    var i: usize = 0;
    while (i < bads.len) : (i += 1) {
        one("HTTP/1.1 201 Created\r\nContent-Length: 0\r\n\r\n");
        var c = newClient(&ar, "http://example.com/dav/", "") catch @panic("client invalid");
        var saw = false;
        dav.mkcol(&c, bads[i]) catch |e| {
            ck(e == error.InvalidPath, "invalid path error");
            saw = true;
        };
        ck(saw, "invalid path seen");
        ck(g_open_i == 0, "invalid path no open");
    }

    one("HTTP/1.1 201 Created\r\nContent-Length: 0\r\n\r\n");
    var c2 = newClient(&ar, "http://example.com/dav/", "") catch @panic("client invalid2");
    var saw2 = false;
    dav.move(&c2, "ok", "../bad", true) catch |e| {
        ck(e == error.InvalidPath, "move dst invalid path");
        saw2 = true;
    };
    ck(saw2, "move dst invalid seen");
    ck(g_open_i == 0, "move invalid no open");

    one("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    var s = Sink{ .buf = undefined, .len = 0, .calls = 0 };
    var rs = http.ResponseSink{ .state = @ptrCast(*void, &s), .write_fn = sinkWrite };
    var head: http.Response = undefined;
    saw2 = false;
    dav.getToSink(&c2, "/abs", emptyHeaders(), &rs, &head) catch |e| {
        ck(e == error.InvalidPath, "get invalid path");
        saw2 = true;
    };
    ck(saw2, "get invalid seen");
    ck(g_open_i == 0, "get invalid no open");
}

var g_hdr_empty: [1]http.Header = undefined;

fn emptyHeaders() []const http.Header {
    return g_hdr_empty[0..0];
}

fn testGetAndAuth() void {
    var ar = std.arena.init(g_storage[0..]);
    one("HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhello");
    var c = newClient(&ar, "http://example.com/dav/", "Bearer tok123") catch @panic("client get");
    var hdrs = [1]http.Header{.{ .name = "Range", .value = "bytes=0-4" }};
    var s = Sink{ .buf = undefined, .len = 0, .calls = 0 };
    var rs = http.ResponseSink{ .state = @ptrCast(*void, &s), .write_fn = sinkWrite };
    var head: http.Response = undefined;
    dav.getToSink(&c, "dir/na me.txt", hdrs[0..], &rs, &head) catch @panic("get success");
    ck(head.status == 200, "get status");
    ck(s.len == 5 and eqBytes(s.buf[0..5], "hello"), "get body");
    const r = reqOf(0);
    ck(contains(r, "GET /dav/dir/na%20me.txt HTTP/1.1\r\n"), "get request line");
    ck(contains(r, "Range: bytes=0-4\r\n"), "get range header");
    ck(contains(r, "Authorization: Bearer tok123\r\n"), "get auth header");
    ck(!contains(r, "Basic "), "no basic construction");
    ck(g_hops[0].closes == 1, "get closed");

    // Caller-supplied Authorization is ignored; only Client.auth_value is used.
    one("HTTP/1.1 200 OK\r\nContent-Length: 1\r\n\r\nx");
    var c0 = newClient(&ar, "http://example.com/dav/", "") catch @panic("client noauth");
    var hh = [1]http.Header{.{ .name = "Authorization", .value = "Basic injected" }};
    var s0 = Sink{ .buf = undefined, .len = 0, .calls = 0 };
    var rs0 = http.ResponseSink{ .state = @ptrCast(*void, &s0), .write_fn = sinkWrite };
    var head0: http.Response = undefined;
    dav.getToSink(&c0, "f", hh[0..], &rs0, &head0) catch @panic("get noauth");
    ck(!contains(reqOf(0), "Authorization"), "caller authorization stripped");
    ck(s0.len == 1, "noauth body");

    // Error response body is not forwarded to caller sink.
    one("HTTP/1.1 404 Not Found\r\nContent-Length: 2\r\n\r\nnf");
    var s2 = Sink{ .buf = undefined, .len = 0, .calls = 0 };
    var rs2 = http.ResponseSink{ .state = @ptrCast(*void, &s2), .write_fn = sinkWrite };
    var head2: http.Response = undefined;
    var saw = false;
    dav.getToSink(&c, "missing", emptyHeaders(), &rs2, &head2) catch |e| {
        ck(e == error.BadResponse, "get 404");
        saw = true;
    };
    ck(saw, "get 404 seen");
    ck(s2.len == 0, "get 404 body discarded");

    one("HTTP/1.1 401 Unauthorized\r\nContent-Length: 0\r\n\r\n");
    saw = false;
    dav.getToSink(&c0, "f", emptyHeaders(), &rs0, &head0) catch |e| {
        ck(e == error.AuthRequired, "get 401");
        saw = true;
    };
    ck(saw, "get 401 seen");

    // Path re-encoding: literal % becomes %25, UTF-8 bytes become uppercase hex.
    one("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    dav.getToSink(&c, "a%b.txt", emptyHeaders(), &rs, &head) catch @panic("get pct");
    ck(contains(reqOf(0), "GET /dav/a%25b.txt HTTP/1.1\r\n"), "pct reencode");
    one("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    dav.getToSink(&c, "caf\xc3\xa9.txt", emptyHeaders(), &rs, &head) catch @panic("get utf8");
    ck(contains(reqOf(0), "GET /dav/caf%C3%A9.txt HTTP/1.1\r\n"), "utf8 reencode");
}

fn testPut() void {
    var ar = std.arena.init(g_storage[0..]);
    one("HTTP/1.1 201 Created\r\nContent-Length: 0\r\n\r\n");
    var c = newClient(&ar, "http://example.com/dav/", "Bearer tok") catch @panic("client put");
    const payload = "payload-123";
    var src = Source{ .bytes = payload, .pos = 0, .step = 3 };
    var body = http.RequestSource{ .state = @ptrCast(*void, &src), .read_fn = sourceRead };
    var out: http.Response = undefined;
    dav.putFromSource(&c, "up load.txt", &body, @intCast(u64, payload.len), "text/plain", "\"e1\"", &out) catch @panic("put ok");
    ck(out.status == 201, "put status");
    ck(src.pos == payload.len, "put source drained");
    const r = reqOf(0);
    ck(contains(r, "PUT /dav/up%20load.txt HTTP/1.1\r\n"), "put request line");
    ck(contains(r, "Content-Type: text/plain\r\n"), "put content type");
    ck(contains(r, "If-Match: \"e1\"\r\n"), "put if-match");
    ck(contains(r, "Authorization: Bearer tok\r\n"), "put auth");
    ck(endsWith(r, payload), "put body");

    one("HTTP/1.1 412 Precondition Failed\r\nContent-Length: 0\r\n\r\n");
    src = Source{ .bytes = "x", .pos = 0, .step = 1 };
    body = http.RequestSource{ .state = @ptrCast(*void, &src), .read_fn = sourceRead };
    var saw = false;
    dav.putFromSource(&c, "up.txt", &body, 1, "text/plain", "\"old\"", &out) catch |e| {
        ck(e == error.Conflict, "put 412");
        saw = true;
    };
    ck(saw, "put 412 seen");

    one("HTTP/1.1 401 Unauthorized\r\nContent-Length: 0\r\n\r\n");
    src = Source{ .bytes = "x", .pos = 0, .step = 1 };
    body = http.RequestSource{ .state = @ptrCast(*void, &src), .read_fn = sourceRead };
    saw = false;
    dav.putFromSource(&c, "up.txt", &body, 1, "", "", &out) catch |e| {
        ck(e == error.AuthRequired, "put 401");
        saw = true;
    };
    ck(saw, "put 401 seen");

    one("HTTP/1.1 500 Internal Server Error\r\nContent-Length: 0\r\n\r\n");
    src = Source{ .bytes = "x", .pos = 0, .step = 1 };
    body = http.RequestSource{ .state = @ptrCast(*void, &src), .read_fn = sourceRead };
    saw = false;
    dav.putFromSource(&c, "up.txt", &body, 1, "", "", &out) catch |e| {
        ck(e == error.BadResponse, "put 500");
        saw = true;
    };
    ck(saw, "put 500 seen");

    one("HTTP/1.1 301 Moved Permanently\r\nLocation: /dav/other\r\nContent-Length: 0\r\n\r\n");
    src = Source{ .bytes = "x", .pos = 0, .step = 1 };
    body = http.RequestSource{ .state = @ptrCast(*void, &src), .read_fn = sourceRead };
    saw = false;
    dav.putFromSource(&c, "up.txt", &body, 1, "", "", &out) catch |e| {
        ck(e == error.RedirectDenied, "put redirect denied");
        saw = true;
    };
    ck(saw, "put redirect denied seen");
    ck(g_open_i == 1, "put redirect no follow");
}

fn testMkcolDeleteMoveCopy() void {
    var ar = std.arena.init(g_storage[0..]);
    var c = newClient(&ar, "http://example.com/dav/", "") catch @panic("client ops");

    one("HTTP/1.1 201 Created\r\nContent-Length: 0\r\n\r\n");
    dav.mkcol(&c, "new dir") catch @panic("mkcol ok");
    ck(contains(reqOf(0), "MKCOL /dav/new%20dir HTTP/1.1\r\n"), "mkcol line");

    one("HTTP/1.1 204 No Content\r\nContent-Length: 0\r\n\r\n");
    dav.delete(&c, "old.txt", "\"abc\"") catch @panic("delete ok");
    const rd = reqOf(0);
    ck(contains(rd, "DELETE /dav/old.txt HTTP/1.1\r\n"), "delete line");
    ck(contains(rd, "If-Match: \"abc\"\r\n"), "delete if-match");
    ck(g_hops[0].closes == 1, "delete closed");

    one("HTTP/1.1 204 No Content\r\nContent-Length: 0\r\n\r\n");
    dav.delete(&c, "old.txt", "") catch @panic("delete no match ok");
    ck(!contains(reqOf(0), "If-Match"), "delete omitted if-match");

    one("HTTP/1.1 409 Conflict\r\nContent-Length: 0\r\n\r\n");
    var saw = false;
    dav.delete(&c, "old.txt", "") catch |e| {
        ck(e == error.Conflict, "delete 409");
        saw = true;
    };
    ck(saw, "delete 409 seen");

    one("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n");
    saw = false;
    dav.mkcol(&c, "x") catch |e| {
        ck(e == error.BadResponse, "mkcol 403");
        saw = true;
    };
    ck(saw, "mkcol 403 seen");

    one("HTTP/1.1 401 Unauthorized\r\nContent-Length: 0\r\n\r\n");
    saw = false;
    dav.mkcol(&c, "x") catch |e| {
        ck(e == error.AuthRequired, "mkcol 401");
        saw = true;
    };
    ck(saw, "mkcol 401 seen");

    one("HTTP/1.1 201 Created\r\nContent-Length: 0\r\n\r\n");
    dav.move(&c, "a b.txt", "dir/c d.txt", true) catch @panic("move ok");
    const rm = reqOf(0);
    ck(contains(rm, "MOVE /dav/a%20b.txt HTTP/1.1\r\n"), "move line");
    ck(contains(rm, "Destination: http://example.com/dav/dir/c%20d.txt\r\n"), "move destination");
    ck(contains(rm, "Overwrite: T\r\n"), "move overwrite T");

    one("HTTP/1.1 204 No Content\r\nContent-Length: 0\r\n\r\n");
    dav.copy(&c, "src", "dst dir/x", false) catch @panic("copy ok");
    const rc = reqOf(0);
    ck(contains(rc, "COPY /dav/src HTTP/1.1\r\n"), "copy line");
    ck(contains(rc, "Destination: http://example.com/dav/dst%20dir/x\r\n"), "copy destination");
    ck(contains(rc, "Overwrite: F\r\n"), "copy overwrite F");
    ck(g_hops[0].closes == 1, "copy closed");

    // Base URL without trailing slash joins with a single slash.
    var c2 = newClient(&ar, "http://example.com/dav", "") catch @panic("client ops2");
    one("HTTP/1.1 201 Created\r\nContent-Length: 0\r\n\r\n");
    dav.move(&c2, "src", "dst dir/x", false) catch @panic("move base no slash");
    ck(contains(reqOf(0), "MOVE /dav/src HTTP/1.1\r\n"), "base join src");
    ck(contains(reqOf(0), "Destination: http://example.com/dav/dst%20dir/x\r\n"), "base join dst");

    one("HTTP/1.1 412 Precondition Failed\r\nContent-Length: 0\r\n\r\n");
    saw = false;
    dav.copy(&c, "src", "dst", true) catch |e| {
        ck(e == error.Conflict, "copy 412");
        saw = true;
    };
    ck(saw, "copy 412 seen");

    one("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n");
    saw = false;
    dav.move(&c, "src", "dst", true) catch |e| {
        ck(e == error.BadResponse, "move 404");
        saw = true;
    };
    ck(saw, "move 404 seen");
}

var g_round_buf: [128]u8 = undefined;
var g_round_len: usize = 0;

fn hexNib(c: u8) u8 {
    if (c >= '0' and c <= '9') return c - 48;
    if (c >= 'A' and c <= 'F') return c - 55;
    return c - 87;
}

fn emitRoundTrip(state: *void, e: *const dav.Entry) dav.DavError!void {
    _ = state;
    ck(eqBytes(e.href, "/dav/dir/My%20File.txt"), "roundtrip href");
    ck(eqBytes(e.name, "My File.txt"), "roundtrip name");
    var pos: usize = 5;
    var out: usize = 0;
    while (pos < e.href.len) {
        if (e.href[pos] == '%' and pos + 2 < e.href.len) {
            const hi: u8 = hexNib(e.href[pos + 1]);
            const lo: u8 = hexNib(e.href[pos + 2]);
            g_round_buf[out] = (hi << 4) | lo;
            out += 1;
            pos += 3;
            continue;
        }
        g_round_buf[out] = e.href[pos];
        out += 1;
        pos += 1;
    }
    g_round_len = out;
    return;
}

fn testHrefRoundTrip() void {
    var ar = std.arena.init(g_storage[0..]);
    hopsReset();
    hopAdd("HTTP/1.1 207 Multi-Status\r\n\r\n<D:multistatus xmlns:D=\"DAV:\"><D:response><D:href>/dav/dir/My%20File.txt</D:href><D:propstat><D:prop><D:getcontentlength>1</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response></D:multistatus>");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    var c = newClient(&ar, "http://example.com/dav/", "") catch @panic("client roundtrip");
    g_round_len = 0;
    var sink = dav.EntrySink{ .ctx = @ptrCast(*void, &g_empty_src), .emit_fn = emitRoundTrip };
    dav.propfindDepth1(&c, "dir/", &sink) catch @panic("roundtrip propfind");
    ck(g_round_len == 15 and eqBytes(g_round_buf[0..g_round_len], "dir/My File.txt"), "roundtrip decoded path");
    var rdr = Sink{ .buf = undefined, .len = 0, .calls = 0 };
    var rs = http.ResponseSink{ .state = @ptrCast(*void, &rdr), .write_fn = sinkWrite };
    var head: http.Response = undefined;
    dav.getToSink(&c, g_round_buf[0..g_round_len], emptyHeaders(), &rs, &head) catch @panic("roundtrip get");
    ck(head.status == 200, "roundtrip get status");
    const req = reqOf(1);
    ck(contains(req, "GET /dav/dir/My%20File.txt HTTP/1.1\r\n"), "roundtrip request encoded once");
    ck(!contains(req, "%2520"), "roundtrip no double encode");
}

fn testTransportRedirectDenied() void {
    var ar = std.arena.init(g_storage[0..]);
    one("HTTP/1.1 201 Created\r\nContent-Length: 0\r\n\r\n");
    var c = newClient(&ar, "http://example.com/dav/", "") catch @panic("client denied map");
    g_write_denied = true;
    var saw = false;
    dav.mkcol(&c, "x") catch |e| {
        if (e == error.RedirectDenied) saw = true;
    };
    g_write_denied = false;
    ck(saw, "transport RedirectDenied propagates");
}

fn testLocalBoundary() void {
    var out: [260]u8 = undefined;
    const n1 = path83.sanitizeFilename("../../AUTOEXEC.BAT", out[0..]) catch |e| {
        _ = e;
        @panic("sanitize traversal");
    };
    ck(eqBytes(out[0..n1], "AUTOEXEC.BAT"), "sanitize traversal");
    const n2 = path83.sanitizeFilename("My File.txt", out[0..]) catch |e| {
        _ = e;
        @panic("sanitize space");
    };
    ck(eqBytes(out[0..n2], "MY_FILE.TXT"), "sanitize space");

    file.remove("LOCAL\\B_C.TXT") catch {};
    file.remove("LOCAL\\B_C~1.TXT") catch {};
    file.remove("LOCAL\\B_C~2.TXT") catch {};
    file.writeAll("LOCAL\\B_C.TXT", "x") catch @panic("write collision base");
    path83.reserveUnique("LOCAL", "B_C.txt", out[0..]) catch |e| {
        _ = e;
        @panic("reserveUnique 1");
    };
    ck(eqBytes(out[0..15], "LOCAL\\B_C~1.TXT"), "reserveUnique collision 1");
    file.writeAll("LOCAL\\B_C~1.TXT", "x") catch @panic("write collision 1");
    path83.reserveUnique("LOCAL", "B_C.txt", out[0..]) catch |e| {
        _ = e;
        @panic("reserveUnique 2");
    };
    ck(eqBytes(out[0..15], "LOCAL\\B_C~2.TXT"), "reserveUnique collision 2");
    file.remove("LOCAL\\B_C.TXT") catch {};
    file.remove("LOCAL\\B_C~1.TXT") catch {};
}

pub fn main() void {
    testInvalidPaths();
    testGetAndAuth();
    testPut();
    testMkcolDeleteMoveCopy();
    testHrefRoundTrip();
    testTransportRedirectDenied();
    testLocalBoundary();

    if (g_fail == 0) {
        std.io.write("dav ops ok\n");
    } else {
        std.io.write("dav ops FAIL\n");
    }
}
