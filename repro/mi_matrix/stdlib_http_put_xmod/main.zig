// stdlib_http_put_xmod — STDLIB std_http streaming PUT + 100-continue GREEN fixture.
//
// Drives `httpPutStreamBodyOver` / `httpRequestBodyOver` through a mock transport
// (no sockets):
//   - exact PUT request shape: request line, Host, Connection: close, the caller
//     headers in caller order (Content-Range, IA `x-archive-auto-make-bucket`,
//     IA `x-archive-meta-*`), Content-Type, Accept, Content-Length,
//     `Expect: 100-continue`, blank line, streamed body bytes
//   - the fixture emits ONLY the caller headers (no Bilibili/upos header added)
//   - interim `100 Continue` is skipped and the final `308 Resume Incomplete`
//     response with `Range` is returned
//   - a final chunked 200 response body still streams to the ResponseSink
//   - an invalid method is rejected before any write
//
// GREEN (contract): deterministic byte-exact stdout `http put ok\n`
// (RUNRC=0). A mismatch increments g_fail and calls @panic.
const std = @import("std");
const http = @import("std_http.zig");

var g_fail: u32 = 0;
var g_storage: [2097152]u8 = undefined;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

const Mock = struct {
    resp: []const u8,
    pos: usize,
    req: [2048]u8,
    req_len: usize,
    reads: u32,
    closes: u32,
};

fn mockReadOne(state: *void, buf: []u8) !usize {
    var m: *Mock = @ptrCast(*Mock, state);
    m.reads += 1;
    if (m.pos >= m.resp.len) return 0;
    if (buf.len == 0) return 0;
    buf[0] = m.resp[m.pos];
    m.pos += 1;
    return 1;
}

fn mockWrite(state: *void, data: []const u8) !usize {
    var m: *Mock = @ptrCast(*Mock, state);
    var i: usize = 0;
    while (i < data.len and m.req_len < m.req.len) : (i += 1) {
        m.req[m.req_len] = data[i];
        m.req_len += 1;
    }
    return data.len;
}

fn mockClose(state: *void, force: bool) http.CloseStatus {
    _ = force;
    var m: *Mock = @ptrCast(*Mock, state);
    m.closes += 1;
    return http.CloseStatus.closed;
}

// RequestSource that hands out the body in fixed-size slices and refuses to
// hand out more than declared.
const Source = struct {
    bytes: []const u8,
    pos: usize,
    step: usize,
    reads: u32,
};

fn sourceRead(state: *void, dst: []u8) http.HttpError!usize {
    var s: *Source = @ptrCast(*Source, state);
    s.reads += 1;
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

const SinkState = struct {
    buf: [4096]u8,
    len: usize,
    calls: u32,
};

// Malicious source that claims more bytes than the caller requested. The
// transport must reject n > want with BadResponse before writing the excess.
fn overRead(state: *void, dst: []u8) http.HttpError!usize {
    var s: *Source = @ptrCast(*Source, state);
    s.reads += 1;
    return dst.len + 1;
}

fn sinkWrite(state: *void, data: []const u8) http.HttpError!void {
    var s: *SinkState = @ptrCast(*SinkState, state);
    s.calls += 1;
    if (s.len + data.len > s.buf.len) return error.TooLarge;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        s.buf[s.len + i] = data[i];
    }
    s.len += data.len;
    return;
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

fn headerValue(resp: http.Response, name: []const u8) []const u8 {
    var i: usize = 0;
    while (i < resp.headers.len) : (i += 1) {
        if (eqBytes(resp.headers[i].name, name)) return resp.headers[i].value;
    }
    var empty: []const u8 = "";
    return empty;
}

// countHeaderLines counts the header lines between the request line and the
// first blank line. Used to prove the API adds no header beyond the caller's and
// the fixed request headers.
fn countHeaderLines(req: []const u8) usize {
    const first = findCrlf(req, 0);
    if (first >= req.len) return 0;
    var pos: usize = first + 2;
    var count: usize = 0;
    while (pos < req.len) {
        const le = findCrlf(req, pos);
        if (le >= req.len) break;
        if (le == pos) break;
        count += 1;
        pos = le + 2;
    }
    return count;
}

fn findCrlf(hay: []const u8, from: usize) usize {
    var i: usize = from;
    while (i + 1 < hay.len) : (i += 1) {
        if (hay[i] == '\r' and hay[i + 1] == '\n') return i;
    }
    return hay.len;
}

fn noBilibiliOrUpos(req: []const u8) bool {
    if (contains(req, "Bilibili")) return false;
    if (contains(req, "bilibili")) return false;
    if (contains(req, "upos")) return false;
    if (contains(req, "UPOS")) return false;
    return true;
}

fn runPut308() void {
    const resp_bytes = "HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 308 Resume Incomplete\r\nRange: bytes=0-4\r\nContent-Length: 0\r\nX-Archive: ok\r\n\r\n";
    const want_body = "hello";

    var ar = std.arena.init(g_storage[0..]);

    var m = Mock{ .resp = "", .pos = 0, .req = undefined, .req_len = 0, .reads = 0, .closes = 0 };
    m.resp = resp_bytes;
    var t = http.HttpTransport{
        .state = @ptrCast(*void, &m),
        .read_fn = mockReadOne,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };

    var caller = [3]http.Header{
        .{ .name = "Content-Range", .value = "bytes 0-4/5" },
        .{ .name = "x-archive-auto-make-bucket", .value = "1" },
        .{ .name = "x-archive-meta-title", .value = "Z98 Test" },
    };

    var src = Source{ .bytes = want_body, .pos = 0, .step = 3, .reads = 0 };
    var body = http.RequestSource{
        .state = @ptrCast(*void, &src),
        .read_fn = sourceRead,
    };

    var no_headers: [1]http.Header = undefined;
    var no_body: [1]u8 = undefined;
    var head = http.Response{ .status = 0, .headers = no_headers[0..0], .body = no_body[0..0] };
    var s = SinkState{ .buf = undefined, .len = 0, .calls = 0 };
    var sink = http.ResponseSink{
        .state = @ptrCast(*void, &s),
        .write_fn = sinkWrite,
    };

    http.httpPutStreamBodyOver(&ar, &t, "http://s3.us.archive.org/z98-test/file.bin?x=1", caller[0..], want_body.len, "application/octet-stream", "*/*", &body, &sink, &head) catch @panic("put stream");

    ck(head.status == 308, "final status after interim 100");
    ck(head.body.len == 0, "head body empty");
    const range = headerValue(head, "Range");
    ck(eqBytes(range, "bytes=0-4"), "Range header");
    ck(headerValue(head, "X-Archive").len > 0, "final response header");
    ck(s.calls == 0 and s.len == 0, "empty 308 body");
    ck(m.closes == 1, "closed exactly once");
    ck(src.reads > 1, "body streamed in slices");

    const req = m.req[0..m.req_len];
    ck(contains(req, "PUT /z98-test/file.bin?x=1 HTTP/1.1\r\n"), "request line");
    ck(contains(req, "Host: s3.us.archive.org\r\n"), "host");
    ck(contains(req, "Connection: close\r\n"), "connection close");
    ck(contains(req, "Content-Range: bytes 0-4/5\r\n"), "caller content-range");
    ck(contains(req, "x-archive-auto-make-bucket: 1\r\n"), "caller ia make bucket");
    ck(contains(req, "x-archive-meta-title: Z98 Test\r\n"), "caller ia meta");
    ck(contains(req, "Content-Type: application/octet-stream\r\n"), "content-type");
    ck(contains(req, "Accept: */*\r\n"), "accept");
    ck(contains(req, "Content-Length: 5\r\n"), "content-length");
    ck(contains(req, "Expect: 100-continue\r\n"), "expect continue");
    ck(endsWith(req, "\r\n\r\nhello"), "request body exact");
    ck(contains(req, "Content-Range: bytes 0-4/5\r\n"), "content-range once");
    // Host + Connection + 3 caller + Content-Type + Accept + Content-Length + Expect.
    ck(countHeaderLines(req) == 9, "only caller + fixed headers");
    ck(noBilibiliOrUpos(req), "no bilibili/upos header");
}

fn runGenericPutChunked() void {
    const resp_bytes = "HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nresum\r\n2\r\ned\r\n0\r\n\r\n";
    const want_resp = "resumed";

    var ar = std.arena.init(g_storage[0..]);

    var m = Mock{ .resp = "", .pos = 0, .req = undefined, .req_len = 0, .reads = 0, .closes = 0 };
    m.resp = resp_bytes;
    var t = http.HttpTransport{
        .state = @ptrCast(*void, &m),
        .read_fn = mockReadOne,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };

    var caller = [1]http.Header{
        .{ .name = "Content-Range", .value = "bytes 0-3/4" },
    };
    var src = Source{ .bytes = "data", .pos = 0, .step = 2, .reads = 0 };
    var body = http.RequestSource{
        .state = @ptrCast(*void, &src),
        .read_fn = sourceRead,
    };
    var no_headers: [1]http.Header = undefined;
    var no_body: [1]u8 = undefined;
    var head = http.Response{ .status = 0, .headers = no_headers[0..0], .body = no_body[0..0] };
    var s = SinkState{ .buf = undefined, .len = 0, .calls = 0 };
    var sink = http.ResponseSink{
        .state = @ptrCast(*void, &s),
        .write_fn = sinkWrite,
    };

    http.httpRequestBodyOver(&ar, &t, "PUT", "http://example.com/resume", caller[0..], 4, "application/octet-stream", "", &body, &sink, &head) catch @panic("generic put");

    ck(head.status == 200, "generic final status");
    ck(eqBytes(s.buf[0..s.len], want_resp), "chunked response body streams");
    ck(m.closes == 1, "generic closed exactly once");
    const req = m.req[0..m.req_len];
    ck(contains(req, "PUT /resume HTTP/1.1\r\n"), "generic request line");
    ck(contains(req, "Expect: 100-continue\r\n"), "generic expect");
    ck(endsWith(req, "\r\n\r\ndata"), "generic body exact");
}

fn runBadMethod() void {
    var storage: [65536]u8 = undefined;
    var ar = std.arena.init(storage[0..]);

    var m = Mock{ .resp = "", .pos = 0, .req = undefined, .req_len = 0, .reads = 0, .closes = 0 };
    var t = http.HttpTransport{
        .state = @ptrCast(*void, &m),
        .read_fn = mockReadOne,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };
    var caller = [1]http.Header{
        .{ .name = "X-Test", .value = "y" },
    };
    var src = Source{ .bytes = "x", .pos = 0, .step = 1, .reads = 0 };
    var body = http.RequestSource{
        .state = @ptrCast(*void, &src),
        .read_fn = sourceRead,
    };
    var no_headers: [1]http.Header = undefined;
    var no_body: [1]u8 = undefined;
    var head = http.Response{ .status = 0, .headers = no_headers[0..0], .body = no_body[0..0] };
    var s = SinkState{ .buf = undefined, .len = 0, .calls = 0 };
    var sink = http.ResponseSink{
        .state = @ptrCast(*void, &s),
        .write_fn = sinkWrite,
    };

    var saw: bool = false;
    http.httpRequestBodyOver(&ar, &t, "PU T", "http://example.com/x", caller[0..], 1, "", "", &body, &sink, &head) catch |e| {
        ck(e == error.BadHeader, "bad method error");
        saw = true;
    };
    ck(saw, "bad method seen");
    ck(m.req_len == 0, "no write on bad method");
    ck(m.closes == 1, "bad method closes once");
}

// --- redirect/replay fixture support ---------------------------------------

const HOP_MAX: usize = 8;

const Hop = struct {
    resp: []const u8,
    pos: usize,
    req: [2048]u8,
    req_len: usize,
    reads: u32,
    closes: u32,
};

var g_hops: [HOP_MAX]Hop = undefined;
var g_nhops: usize = 0;
var g_open_i: usize = 0;

fn hopReset() void {
    g_nhops = 0;
    g_open_i = 0;
}

fn hopAdd(resp: []const u8) void {
    if (g_nhops >= HOP_MAX) @panic("hops");
    g_hops[g_nhops] = Hop{ .resp = resp, .pos = 0, .req = undefined, .req_len = 0, .reads = 0, .closes = 0 };
    g_nhops += 1;
}

fn hopRead(state: *void, buf: []u8) !usize {
    var h: *Hop = @ptrCast(*Hop, state);
    h.reads += 1;
    if (h.pos >= h.resp.len) return 0;
    if (buf.len == 0) return 0;
    buf[0] = h.resp[h.pos];
    h.pos += 1;
    return 1;
}

fn hopWrite(state: *void, data: []const u8) !usize {
    var h: *Hop = @ptrCast(*Hop, state);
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

const Replay = struct {
    bytes: []const u8,
    pos: usize,
    resets: u32,
    fail_reset: bool,
};

fn replayRead(state: *void, dst: []u8) http.HttpError!usize {
    var r: *Replay = @ptrCast(*Replay, state);
    const remain = r.bytes.len - r.pos;
    if (remain == 0) return 0;
    var n: usize = remain;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = r.bytes[r.pos + i];
    r.pos += n;
    return n;
}

fn replayReset(state: *void) http.HttpError!void {
    var r: *Replay = @ptrCast(*Replay, state);
    r.resets += 1;
    if (r.fail_reset) return error.BadResponse;
    r.pos = 0;
}

var g_redirect_replay: Replay = undefined;
var g_redirect_sink: SinkState = undefined;
var g_redirect_head: http.Response = undefined;

fn callRedirect(method: []const u8, url: []const u8, headers: []const http.Header, body_bytes: []const u8, policy: http.RedirectPolicy, fail_reset: bool, out_head: *http.Response) http.HttpError!void {
    var ar = std.arena.init(g_storage[0..]);
    var factory = http.TransportFactory{ .state = @ptrCast(*void, &g_open_i), .open_fn = hopOpen };
    g_redirect_replay = Replay{ .bytes = body_bytes, .pos = 0, .resets = 0, .fail_reset = fail_reset };
    var body = http.ReplaySource{
        .state = @ptrCast(*void, &g_redirect_replay),
        .read_fn = replayRead,
        .reset_fn = replayReset,
    };
    g_redirect_sink = SinkState{ .buf = undefined, .len = 0, .calls = 0 };
    var sink = http.ResponseSink{ .state = @ptrCast(*void, &g_redirect_sink), .write_fn = sinkWrite };
    try http.httpRequestBodyRedirectOver(&ar, &factory, method, url, headers, body_bytes.len, "application/octet-stream", "", &body, policy, &sink, out_head);
}

fn policyExact(max_hops: u8, https_only: bool) http.RedirectPolicy {
    return http.RedirectPolicy{ .max_hops = max_hops, .https_only = https_only, .allow_host_suffix = "", .forward_sensitive_headers = true };
}

fn policyArchive(max_hops: u8, forward_sensitive: bool) http.RedirectPolicy {
    return http.RedirectPolicy{ .max_hops = max_hops, .https_only = true, .allow_host_suffix = "archive.org", .forward_sensitive_headers = forward_sensitive };
}

fn runRedirect307SameHost() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: https://example.com/final\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    callRedirect("PUT", "https://example.com/start", headers[0..], body_bytes, policy, false, &g_redirect_head) catch @panic("307 same host");

    ck(g_redirect_head.status == 200, "307 final status");
    ck(g_open_i == 2, "307 two opens");
    ck(g_hops[0].closes == 1 and g_hops[1].closes == 1, "307 both closed");
    ck(g_redirect_replay.resets == 1, "307 reset once");
    const h0 = g_hops[0].req[0..g_hops[0].req_len];
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h0, "PUT /start HTTP/1.1\r\n"), "307 first line");
    ck(contains(h1, "PUT /final HTTP/1.1\r\n"), "307 second line");
    ck(endsWith(h0, "\r\n\r\nabc"), "307 first body");
    ck(endsWith(h1, "\r\n\r\nabc"), "307 replay body");
    ck(g_redirect_sink.calls == 0 and g_redirect_sink.len == 0, "307 no redirect body to sink");
}

fn runRedirectRelative() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: next\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "xyz";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    callRedirect("PUT", "https://example.com/dir/start", headers[0..], body_bytes, policy, false, &g_redirect_head) catch @panic("relative redirect");

    ck(g_redirect_head.status == 200, "relative final status");
    ck(g_open_i == 2, "relative two opens");
    ck(g_redirect_replay.resets == 1, "relative reset once");
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h1, "PUT /dir/next HTTP/1.1\r\n"), "relative resolves against base path");
    ck(contains(h1, "Host: example.com\r\n"), "relative preserves host");
    ck(endsWith(h1, "\r\n\r\nxyz"), "relative replay body");
}

fn runRedirectCrossHostAuth() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: https://ia800.us.archive.org/item/file\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "zzz";
    var headers = [3]http.Header{
        .{ .name = "Authorization", .value = "LOW a:b" },
        .{ .name = "Proxy-Authorization", .value = "BASIC c" },
        .{ .name = "X-Test", .value = "y" },
    };
    var policy = policyArchive(5, true);
    callRedirect("PUT", "https://s3.us.archive.org/item/file", headers[0..], body_bytes, policy, false, &g_redirect_head) catch @panic("cross-host auth");

    ck(g_redirect_head.status == 200, "cross host final status");
    ck(g_open_i == 2, "cross host two opens");
    ck(g_redirect_replay.resets == 1, "cross host reset once");
    const h0 = g_hops[0].req[0..g_hops[0].req_len];
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h0, "Authorization: LOW a:b\r\n"), "first auth present");
    ck(contains(h1, "Host: ia800.us.archive.org\r\n"), "cross host allowed");
    ck(contains(h1, "Authorization: LOW a:b\r\n"), "auth forwarded");
    ck(contains(h1, "Proxy-Authorization: BASIC c\r\n"), "proxy auth forwarded");
    ck(endsWith(h1, "\r\n\r\nzzz"), "cross host replay body");
}

fn runRedirectDisallowedHost() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: https://evil.example.com/file\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "Authorization", .value = "LOW a:b" }};
    var policy = policyArchive(5, true);
    var saw = false;
    callRedirect("PUT", "https://s3.us.archive.org/item/file", headers[0..], body_bytes, policy, false, &g_redirect_head) catch |e| {
        ck(e == error.RedirectDenied, "disallowed host error");
        saw = true;
    };
    ck(saw, "disallowed host seen");
    ck(g_open_i == 1, "disallowed host no replay");
    ck(g_hops[0].closes == 1, "disallowed host first closed");
    ck(g_redirect_replay.resets == 0, "disallowed host no reset");
}

fn runRedirectHttpsDowngrade() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: http://example.com/final\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, false);
    var saw = false;
    callRedirect("PUT", "https://example.com/start", headers[0..], body_bytes, policy, false, &g_redirect_head) catch |e| {
        ck(e == error.RedirectDenied, "https downgrade error");
        saw = true;
    };
    ck(saw, "https downgrade seen");
    ck(g_open_i == 1, "https downgrade no replay");
    ck(g_redirect_replay.resets == 0, "https downgrade no reset");
}

fn runRedirectMissingLocation() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    var saw = false;
    callRedirect("PUT", "https://example.com/start", headers[0..], body_bytes, policy, false, &g_redirect_head) catch |e| {
        ck(e == error.RedirectDenied, "missing location error");
        saw = true;
    };
    ck(saw, "missing location seen");
    ck(g_open_i == 1, "missing location no replay");
    ck(g_redirect_replay.resets == 0, "missing location no reset");
}

fn runRedirectMaxHops() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: https://example.com/a\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: https://example.com/a\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: https://example.com/a\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(2, true);
    var saw = false;
    callRedirect("PUT", "https://example.com/start", headers[0..], body_bytes, policy, false, &g_redirect_head) catch |e| {
        ck(e == error.RedirectDenied, "max hops error");
        saw = true;
    };
    ck(saw, "max hops seen");
    ck(g_open_i == 3, "max hops three opens");
    ck(g_hops[0].closes == 1 and g_hops[1].closes == 1 and g_hops[2].closes == 1, "max hops all closed");
    ck(g_redirect_replay.resets == 2, "max hops resets before each replay");
}

fn runRedirectResetFailure() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: https://example.com/final\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    var saw = false;
    callRedirect("PUT", "https://example.com/start", headers[0..], body_bytes, policy, true, &g_redirect_head) catch |e| {
        ck(e == error.RedirectDenied, "reset failure error");
        saw = true;
    };
    ck(saw, "reset failure seen");
    ck(g_open_i == 1, "reset failure no replay");
    ck(g_hops[0].closes == 1, "reset failure first closed");
    ck(g_redirect_replay.resets == 1, "reset failure attempted once");
}

fn runRedirect308RangeResume() void {
    hopReset();
    hopAdd("HTTP/1.1 308 Resume Incomplete\r\nRange: bytes=0-2\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    callRedirect("PUT", "https://example.com/start", headers[0..], body_bytes, policy, false, &g_redirect_head) catch @panic("308 range resume");

    ck(g_redirect_head.status == 308, "308 range returned as resume");
    ck(eqBytes(headerValue(g_redirect_head, "Range"), "bytes=0-2"), "308 range preserved");
    ck(g_open_i == 1, "308 range no replay");
    ck(g_hops[0].closes == 1, "308 range closed");
    ck(g_redirect_replay.resets == 0, "308 range no reset");
}

fn runRedirect308Location() void {
    hopReset();
    hopAdd("HTTP/1.1 308 Permanent Redirect\r\nLocation: https://example.com/final\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    callRedirect("PUT", "https://example.com/start", headers[0..], body_bytes, policy, false, &g_redirect_head) catch @panic("308 location");

    ck(g_redirect_head.status == 200, "308 location final status");
    ck(g_open_i == 2, "308 location two opens");
    ck(g_redirect_replay.resets == 1, "308 location reset once");
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h1, "PUT /final HTTP/1.1\r\n"), "308 location replay");
}

fn runRedirect308Both() void {
    hopReset();
    hopAdd("HTTP/1.1 308 Resume Incomplete\r\nLocation: https://example.com/final\r\nRange: bytes=0-2\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    var saw = false;
    callRedirect("PUT", "https://example.com/start", headers[0..], body_bytes, policy, false, &g_redirect_head) catch |e| {
        ck(e == error.RedirectDenied, "308 both error");
        saw = true;
    };
    ck(saw, "308 both seen");
    ck(g_open_i == 1, "308 both no replay");
    ck(g_redirect_replay.resets == 0, "308 both no reset");
}

fn runReject302() void {
    hopReset();
    hopAdd("HTTP/1.1 302 Found\r\nLocation: https://example.com/final\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    var saw = false;
    callRedirect("PUT", "https://example.com/start", headers[0..], body_bytes, policy, false, &g_redirect_head) catch |e| {
        ck(e == error.BadResponse, "302 rejected");
        saw = true;
    };
    ck(saw, "302 seen");
    ck(g_open_i == 1, "302 no replay");
    ck(g_redirect_replay.resets == 0, "302 no reset");
}

fn runRedirectInitialHostRejected() void {
    hopReset();
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "Authorization", .value = "LOW a:b" }};
    var policy = policyArchive(5, true);
    var saw = false;
    callRedirect("PUT", "https://evil.example.com/item/file", headers[0..], body_bytes, policy, false, &g_redirect_head) catch |e| {
        ck(e == error.RedirectDenied, "initial host rejected");
        saw = true;
    };
    ck(saw, "initial host rejection seen");
    ck(g_open_i == 0, "initial host rejected before open");
    ck(g_redirect_replay.resets == 0, "initial host rejection no reset");
}

fn runRedirectAbsoluteInjection() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: https://example.com/final\x00evil\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    var saw = false;
    callRedirect("PUT", "https://example.com/start", headers[0..], body_bytes, policy, false, &g_redirect_head) catch |e| {
        ck(e == error.RedirectDenied, "absolute location injection rejected");
        saw = true;
    };
    ck(saw, "absolute location injection seen");
    ck(g_open_i == 1, "absolute location injection no replay");
    ck(g_redirect_replay.resets == 0, "absolute location injection no reset");
}

fn runRedirectSensitiveWhitespace() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: https://ia800.us.archive.org/item/file\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [2]http.Header{
        .{ .name = "Authorization\t", .value = "LOW a:b" },
        .{ .name = "Proxy-Authorization ", .value = "BASIC c" },
    };
    var policy = policyArchive(5, false);
    callRedirect("PUT", "https://s3.us.archive.org/item/file", headers[0..], body_bytes, policy, false, &g_redirect_head) catch @panic("sensitive whitespace");

    ck(g_redirect_head.status == 200, "sensitive whitespace final status");
    ck(g_open_i == 2, "sensitive whitespace two opens");
    ck(g_redirect_replay.resets == 1, "sensitive whitespace reset once");
    const h0 = g_hops[0].req[0..g_hops[0].req_len];
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h0, "Authorization\t"), "sensitive whitespace first request carries name");
    ck(!contains(h1, "Authorization"), "sensitive whitespace auth stripped");
    ck(!contains(h1, "Proxy-Authorization"), "sensitive whitespace proxy auth stripped");
}

fn runRedirectDotSegments() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: ../next?x=1\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    callRedirect("PUT", "https://example.com/a/b/start", headers[0..], body_bytes, policy, false, &g_redirect_head) catch @panic("dot segments");

    ck(g_redirect_head.status == 200, "dot segments final status");
    ck(g_open_i == 2, "dot segments two opens");
    ck(g_redirect_replay.resets == 1, "dot segments reset once");
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h1, "PUT /a/next?x=1 HTTP/1.1\r\n"), "dot segments normalized");
}

fn runRedirectAbsoluteNormalized() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: https://example.com/a/../c//d/./e.html?q=1\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    callRedirect("PUT", "https://example.com/a/b/start", headers[0..], body_bytes, policy, false, &g_redirect_head) catch @panic("absolute normalized");

    ck(g_redirect_head.status == 200, "absolute normalized final status");
    ck(g_open_i == 2, "absolute normalized two opens");
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h1, "PUT /c/d/e.html?q=1 HTTP/1.1\r\n"), "absolute dot/duplicate normalized");
    ck(contains(h1, "Host: example.com\r\n"), "absolute host preserved");
}

fn runRedirectProtocolRelative() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: //ia800.us.archive.org/x//y/./z?k=v\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyArchive(5, true);
    callRedirect("PUT", "https://s3.us.archive.org/a/b/start", headers[0..], body_bytes, policy, false, &g_redirect_head) catch @panic("protocol relative");

    ck(g_redirect_head.status == 200, "protocol relative final status");
    ck(g_open_i == 2, "protocol relative two opens");
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h1, "PUT /x/y/z?k=v HTTP/1.1\r\n"), "protocol relative path normalized");
    ck(contains(h1, "Host: ia800.us.archive.org\r\n"), "protocol relative inherits scheme/host");
}

fn runRedirectProtocolRelativeDenied() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: //evil.example.com/x\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyArchive(5, true);
    var saw = false;
    callRedirect("PUT", "https://s3.us.archive.org/a/b/start", headers[0..], body_bytes, policy, false, &g_redirect_head) catch |e| {
        ck(e == error.RedirectDenied, "protocol relative denied error");
        saw = true;
    };
    ck(saw, "protocol relative denied seen");
    ck(g_open_i == 1, "protocol relative denied no replay");
    ck(g_redirect_replay.resets == 0, "protocol relative denied no reset");
}

fn runRedirectQueryOnly() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: ?new=2\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    callRedirect("PUT", "https://example.com/dir/start?old=1", headers[0..], body_bytes, policy, false, &g_redirect_head) catch @panic("query only");

    ck(g_redirect_head.status == 200, "query only final status");
    ck(g_open_i == 2, "query only two opens");
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h1, "PUT /dir/start?new=2 HTTP/1.1\r\n"), "query only keeps path and replaces query");
}

fn runRedirectTrailingSlash() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: /dir/\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    callRedirect("PUT", "https://example.com/start", headers[0..], body_bytes, policy, false, &g_redirect_head) catch @panic("trailing slash");

    ck(g_redirect_head.status == 200, "trailing slash final status");
    ck(g_open_i == 2, "trailing slash two opens");
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h1, "PUT /dir/ HTTP/1.1\r\n"), "trailing slash preserved");
}

fn runRedirectDuplicateSlash() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: sub//dir\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    callRedirect("PUT", "https://example.com/base/start", headers[0..], body_bytes, policy, false, &g_redirect_head) catch @panic("duplicate slash");

    ck(g_redirect_head.status == 200, "duplicate slash final status");
    ck(g_open_i == 2, "duplicate slash two opens");
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h1, "PUT /base/sub/dir HTTP/1.1\r\n"), "duplicate slash collapsed");
}

fn headerReject(name: []const u8, value: []const u8, what: []const u8) void {
    var storage: [65536]u8 = undefined;
    var ar = std.arena.init(storage[0..]);
    var m = Mock{ .resp = "", .pos = 0, .req = undefined, .req_len = 0, .reads = 0, .closes = 0 };
    var t = http.HttpTransport{
        .state = @ptrCast(*void, &m),
        .read_fn = mockReadOne,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };
    var hs = [1]http.Header{.{ .name = name, .value = value }};
    var src = Source{ .bytes = "x", .pos = 0, .step = 1, .reads = 0 };
    var body = http.RequestSource{ .state = @ptrCast(*void, &src), .read_fn = sourceRead };
    var no_headers: [1]http.Header = undefined;
    var no_body: [1]u8 = undefined;
    var head = http.Response{ .status = 0, .headers = no_headers[0..0], .body = no_body[0..0] };
    var s = SinkState{ .buf = undefined, .len = 0, .calls = 0 };
    var sink = http.ResponseSink{ .state = @ptrCast(*void, &s), .write_fn = sinkWrite };

    var saw = false;
    http.httpRequestBodyOver(&ar, &t, "PUT", "http://example.com/x", hs[0..], 1, "", "", &body, &sink, &head) catch |e| {
        ck(e == error.BadHeader, what);
        saw = true;
    };
    ck(saw, what);
    ck(m.req_len == 0, what);
    ck(m.closes == 1, what);
}

fn runHeaderRejection() void {
    headerReject("X-Bad\r", "ok", "CR in header name rejected");
    headerReject("X-Bad", "a\nb", "LF in header value rejected");
    headerReject("X-Bad", "a\x00b", "NUL in header value rejected");
}

fn bodyLengthReject(bytes: []const u8, body_len: usize, over: bool, what: []const u8) void {
    var storage: [65536]u8 = undefined;
    var ar = std.arena.init(storage[0..]);
    var m = Mock{ .resp = "", .pos = 0, .req = undefined, .req_len = 0, .reads = 0, .closes = 0 };
    var t = http.HttpTransport{
        .state = @ptrCast(*void, &m),
        .read_fn = mockReadOne,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };
    var hs: [1]http.Header = undefined;
    var src = Source{ .bytes = bytes, .pos = 0, .step = 2, .reads = 0 };
    var body = http.RequestSource{ .state = @ptrCast(*void, &src), .read_fn = sourceRead };
    if (over) body.read_fn = overRead;
    var no_headers: [1]http.Header = undefined;
    var no_body: [1]u8 = undefined;
    var head = http.Response{ .status = 0, .headers = no_headers[0..0], .body = no_body[0..0] };
    var s = SinkState{ .buf = undefined, .len = 0, .calls = 0 };
    var sink = http.ResponseSink{ .state = @ptrCast(*void, &s), .write_fn = sinkWrite };

    var saw = false;
    http.httpRequestBodyOver(&ar, &t, "PUT", "http://example.com/x", hs[0..0], body_len, "", "", &body, &sink, &head) catch |e| {
        ck(e == error.BadResponse, what);
        saw = true;
    };
    ck(saw, what);
    ck(m.closes == 1, what);
}

fn runBodyLengthRejection() void {
    bodyLengthReject("ab", 5, false, "short body length rejected");
    bodyLengthReject("ab", 2, true, "over body length rejected");
}

pub fn main() void {
    runPut308();
    runGenericPutChunked();
    runBadMethod();
    runRedirect307SameHost();
    runRedirectRelative();
    runRedirectCrossHostAuth();
    runRedirectDisallowedHost();
    runRedirectHttpsDowngrade();
    runRedirectMissingLocation();
    runRedirectMaxHops();
    runRedirectResetFailure();
    runRedirect308RangeResume();
    runRedirect308Location();
    runRedirect308Both();
    runReject302();
    runRedirectInitialHostRejected();
    runRedirectAbsoluteInjection();
    runRedirectSensitiveWhitespace();
    runRedirectDotSegments();
    runRedirectAbsoluteNormalized();
    runRedirectProtocolRelative();
    runRedirectProtocolRelativeDenied();
    runRedirectQueryOnly();
    runRedirectTrailingSlash();
    runRedirectDuplicateSlash();
    runHeaderRejection();
    runBodyLengthRejection();

    if (g_fail == 0) {
        std.io.write("http put ok\n");
    } else {
        std.io.write("http put FAIL\n");
    }
}
