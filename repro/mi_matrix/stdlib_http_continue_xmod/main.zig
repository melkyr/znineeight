// stdlib_http_continue_xmod — STDLIB std_http opt-in Expect: 100-continue fixture.
//
// Drives `httpRequestBodyContinueOver` through a mock transport (no sockets):
//   - 100 Continue -> the exact request body is streamed only after the 100 is
//     read, then the final response is parsed;
//   - a final response (200 or 401) before 100 -> the body is never sent;
//   - a failing wait seam (timeout / not-readable) -> fail closed: no body, no
//     transport read, error.Timeout;
//   - binary POST payload with Content-Type/Content-Length and a 401 challenge;
//   - regression: existing `httpRequestBodyOver`/`httpPutStreamBodyOver` keep
//     immediate-body behavior (body written before the first transport read).
//
// GREEN (contract): deterministic byte-exact stdout `http continue ok\n`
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

// requestBodyLen returns the bytes written after the first header terminator.
fn requestBodyLen(req: []const u8) usize {
    var i: usize = 0;
    while (i + 3 < req.len) : (i += 1) {
        if (req[i] == '\r' and req[i + 1] == '\n' and req[i + 2] == '\r' and req[i + 3] == '\n') {
            return req.len - (i + 4);
        }
    }
    return 0;
}

const Mock = struct {
    resp: []const u8,
    pos: usize,
    req: [8192]u8,
    req_len: usize,
    reads: u32,
    closes: u32,
    first_read_seen: bool,
    first_read_body_len: usize,
    waits: u32,
    first_wait_seen: bool,
    first_wait_remaining: u32,
    body_first_seen: bool,
    body_first_seen_pos: usize,
    fail_wait: bool,
};

fn mockInit(resp: []const u8) Mock {
    return Mock{
        .resp = resp,
        .pos = 0,
        .req = undefined,
        .req_len = 0,
        .reads = 0,
        .closes = 0,
        .first_read_seen = false,
        .first_read_body_len = 0,
        .waits = 0,
        .first_wait_seen = false,
        .first_wait_remaining = 0,
        .body_first_seen = false,
        .body_first_seen_pos = 0,
        .fail_wait = false,
    };
}

fn mockReadOne(state: *void, buf: []u8) !usize {
    var m: *Mock = @ptrCast(*Mock, state);
    m.reads += 1;
    if (!m.first_read_seen) {
        m.first_read_seen = true;
        m.first_read_body_len = requestBodyLen(m.req[0..m.req_len]);
    }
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

fn waitAlways(state: *void, remaining_ms: u32) bool {
    var m: *Mock = @ptrCast(*Mock, state);
    m.waits += 1;
    if (!m.first_wait_seen) {
        m.first_wait_seen = true;
        m.first_wait_remaining = remaining_ms;
    }
    const blen = requestBodyLen(m.req[0..m.req_len]);
    if (blen > 0 and !m.body_first_seen) {
        m.body_first_seen = true;
        m.body_first_seen_pos = m.pos;
    }
    return true;
}

fn waitNever(state: *void, remaining_ms: u32) bool {
    var m: *Mock = @ptrCast(*Mock, state);
    m.waits += 1;
    m.fail_wait = true;
    _ = remaining_ms;
    return false;
}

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

fn runContinueThenBody() void {
    const cont = "HTTP/1.1 100 Continue\r\n\r\n";
    const resp_bytes = "HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok";
    const want_body = "hello";
    const timeout_ms: u32 = 5000;

    var ar = std.arena.init(g_storage[0..]);
    var m = mockInit(resp_bytes);
    var t = http.HttpTransport{
        .state = @ptrCast(*void, &m),
        .read_fn = mockReadOne,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };
    var caller = [1]http.Header{
        .{ .name = "Content-Range", .value = "bytes 0-4/5" },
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
    var wait = http.ContinueWait{
        .ctx = @ptrCast(*void, &m),
        .wait_fn = waitAlways,
    };

    http.httpRequestBodyContinueOver(&ar, &t, "POST", "http://example.com/print", caller[0..], want_body.len, "application/octet-stream", "*/*", timeout_ms, &wait, &body, &sink, &head) catch @panic("continue then body");

    ck(head.status == 200, "continue final status");
    ck(eqBytes(s.buf[0..s.len], "ok"), "continue final body");
    ck(m.closes == 1, "continue closes once");
    ck(src.reads > 1, "continue body streamed in slices");
    ck(m.first_read_body_len == 0, "body not sent before first read");
    ck(m.first_wait_seen and m.first_wait_remaining <= timeout_ms, "wait gets caller deadline");
    ck(m.body_first_seen, "body sent after continue");
    ck(m.body_first_seen_pos >= cont.len, "body only after 100 consumed");
    const req = m.req[0..m.req_len];
    ck(contains(req, "POST /print HTTP/1.1\r\n"), "continue request line");
    ck(contains(req, "Content-Range: bytes 0-4/5\r\n"), "continue caller header");
    ck(contains(req, "Content-Type: application/octet-stream\r\n"), "continue content-type");
    ck(contains(req, "Content-Length: 5\r\n"), "continue content-length");
    ck(contains(req, "Expect: 100-continue\r\n"), "continue expect");
    ck(endsWith(req, "\r\n\r\nhello"), "continue body exact");
}

fn runFinalBeforeContinue() void {
    const resp_bytes = "HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\nnope";
    const want_body = "hello";
    const timeout_ms: u32 = 5000;

    var ar = std.arena.init(g_storage[0..]);
    var m = mockInit(resp_bytes);
    var t = http.HttpTransport{
        .state = @ptrCast(*void, &m),
        .read_fn = mockReadOne,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };
    var src = Source{ .bytes = want_body, .pos = 0, .step = 5, .reads = 0 };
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
    var wait = http.ContinueWait{
        .ctx = @ptrCast(*void, &m),
        .wait_fn = waitAlways,
    };

    http.httpRequestBodyContinueOver(&ar, &t, "POST", "http://example.com/early", noHeaders(), want_body.len, "", "", timeout_ms, &wait, &body, &sink, &head) catch @panic("final before continue");

    ck(head.status == 200, "early final status");
    ck(eqBytes(s.buf[0..s.len], "nope"), "early final body");
    ck(src.reads == 0, "early body source untouched");
    ck(m.first_read_body_len == 0, "early no body before first read");
    ck(!m.body_first_seen, "early no body ever sent");
    ck(requestBodyLen(m.req[0..m.req_len]) == 0, "early request body empty");
}

fn runEarly401() void {
    const resp_bytes = "HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"ipp\"\r\nContent-Length: 0\r\n\r\n";
    const want_body = "payload";
    const timeout_ms: u32 = 5000;

    var ar = std.arena.init(g_storage[0..]);
    var m = mockInit(resp_bytes);
    var t = http.HttpTransport{
        .state = @ptrCast(*void, &m),
        .read_fn = mockReadOne,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };
    var src = Source{ .bytes = want_body, .pos = 0, .step = 4, .reads = 0 };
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
    var wait = http.ContinueWait{
        .ctx = @ptrCast(*void, &m),
        .wait_fn = waitAlways,
    };

    http.httpRequestBodyContinueOver(&ar, &t, "POST", "http://example.com/auth", noHeaders(), want_body.len, "application/ipp", "", timeout_ms, &wait, &body, &sink, &head) catch @panic("early 401");

    ck(head.status == 401, "401 status");
    ck(src.reads == 0, "401 body source untouched");
    ck(!m.body_first_seen, "401 no body sent");
    ck(requestBodyLen(m.req[0..m.req_len]) == 0, "401 request body empty");
}

fn runTimeoutFailClosed() void {
    const resp_bytes = "HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n";
    const want_body = "hello";
    const timeout_ms: u32 = 5000;

    var ar = std.arena.init(g_storage[0..]);
    var m = mockInit(resp_bytes);
    var t = http.HttpTransport{
        .state = @ptrCast(*void, &m),
        .read_fn = mockReadOne,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };
    var src = Source{ .bytes = want_body, .pos = 0, .step = 5, .reads = 0 };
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
    var wait = http.ContinueWait{
        .ctx = @ptrCast(*void, &m),
        .wait_fn = waitNever,
    };

    var saw = false;
    http.httpRequestBodyContinueOver(&ar, &t, "POST", "http://example.com/slow", noHeaders(), want_body.len, "", "", timeout_ms, &wait, &body, &sink, &head) catch |e| {
        ck(e == error.Timeout, "timeout error");
        saw = true;
    };
    ck(saw, "timeout seen");
    ck(m.fail_wait, "wait seam consulted");
    ck(m.reads == 0, "timeout no transport read");
    ck(src.reads == 0, "timeout body source untouched");
    ck(requestBodyLen(m.req[0..m.req_len]) == 0, "timeout request body empty");
    ck(m.closes == 1, "timeout closes once");
}

fn runZeroRemainingFailClosed() void {
    const resp_bytes = "HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n";
    const want_body = "hello";
    const timeout_ms: u32 = 0;

    var ar = std.arena.init(g_storage[0..]);
    var m = mockInit(resp_bytes);
    var t = http.HttpTransport{
        .state = @ptrCast(*void, &m),
        .read_fn = mockReadOne,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };
    var src = Source{ .bytes = want_body, .pos = 0, .step = 5, .reads = 0 };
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
    var wait = http.ContinueWait{
        .ctx = @ptrCast(*void, &m),
        .wait_fn = waitAlways,
    };

    var saw = false;
    http.httpRequestBodyContinueOver(&ar, &t, "POST", "http://example.com/now", noHeaders(), want_body.len, "", "", timeout_ms, &wait, &body, &sink, &head) catch |e| {
        ck(e == error.Timeout, "zero remaining timeout error");
        saw = true;
    };
    ck(saw, "zero remaining timeout seen");
    ck(m.waits == 0, "zero remaining skips wait seam");
    ck(m.reads == 0, "zero remaining no transport read");
    ck(src.reads == 0, "zero remaining body source untouched");
    ck(requestBodyLen(m.req[0..m.req_len]) == 0, "zero remaining request body empty");
    ck(m.closes == 1, "zero remaining closes once");
}

fn runBinary401() void {
    const resp_bytes = "HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"ipp\"\r\nContent-Length: 0\r\n\r\n";
    const want_body = [_]u8{ 0x00, 0x01, 0xff, 0x80, 0x7f, 0x0a };
    const timeout_ms: u32 = 5000;

    var ar = std.arena.init(g_storage[0..]);
    var m = mockInit(resp_bytes);
    var t = http.HttpTransport{
        .state = @ptrCast(*void, &m),
        .read_fn = mockReadOne,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };
    var src = Source{ .bytes = want_body[0..], .pos = 0, .step = 2, .reads = 0 };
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
    var wait = http.ContinueWait{
        .ctx = @ptrCast(*void, &m),
        .wait_fn = waitAlways,
    };

    http.httpRequestBodyContinueOver(&ar, &t, "POST", "http://example.com/ipp", noHeaders(), want_body.len, "application/ipp", "", timeout_ms, &wait, &body, &sink, &head) catch @panic("binary 401");

    ck(head.status == 401, "binary final status 401");
    ck(src.reads > 1, "binary body streamed in slices");
    ck(m.body_first_seen, "binary body sent after continue");
    const req = m.req[0..m.req_len];
    ck(contains(req, "Content-Type: application/ipp\r\n"), "binary content-type");
    ck(contains(req, "Content-Length: 6\r\n"), "binary content-length");
    ck(requestBodyLen(req) == want_body.len, "binary body length");
    const got = req[req.len - want_body.len ..];
    ck(eqBytes(got, want_body[0..]), "binary body exact");
}

fn runLegacyImmediate() void {
    const resp_bytes = "HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n";
    const want_body = "legacy";
    var ar = std.arena.init(g_storage[0..]);
    var m = mockInit(resp_bytes);
    var t = http.HttpTransport{
        .state = @ptrCast(*void, &m),
        .read_fn = mockReadOne,
        .write_fn = mockWrite,
        .close_fn = mockClose,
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

    http.httpRequestBodyOver(&ar, &t, "POST", "http://example.com/legacy", noHeaders(), want_body.len, "", "", &body, &sink, &head) catch @panic("legacy body over");

    ck(head.status == 200, "legacy status");
    ck(m.first_read_body_len == want_body.len, "legacy body immediate before first read");
    ck(requestBodyLen(m.req[0..m.req_len]) == want_body.len, "legacy body length");
    ck(endsWith(m.req[0..m.req_len], want_body), "legacy body exact");
}

fn runLegacyPut() void {
    const resp_bytes = "HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n";
    const want_body = "putbody";
    var ar = std.arena.init(g_storage[0..]);
    var m = mockInit(resp_bytes);
    var t = http.HttpTransport{
        .state = @ptrCast(*void, &m),
        .read_fn = mockReadOne,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };
    var src = Source{ .bytes = want_body, .pos = 0, .step = 4, .reads = 0 };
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

    http.httpPutStreamBodyOver(&ar, &t, "http://example.com/put", noHeaders(), want_body.len, "application/octet-stream", "", &body, &sink, &head) catch @panic("legacy put");

    ck(head.status == 200, "legacy put status");
    ck(m.first_read_body_len == want_body.len, "legacy put body immediate before first read");
    ck(requestBodyLen(m.req[0..m.req_len]) == want_body.len, "legacy put body length");
}

var g_empty_headers: [1]http.Header = undefined;

fn noHeaders() []const http.Header {
    return g_empty_headers[0..0];
}

pub fn main() void {
    runContinueThenBody();
    runFinalBeforeContinue();
    runEarly401();
    runTimeoutFailClosed();
    runZeroRemainingFailClosed();
    runBinary401();
    runLegacyImmediate();
    runLegacyPut();

    if (g_fail == 0) {
        std.io.write("http continue ok\n");
    } else {
        std.io.write("http continue FAIL\n");
    }
}
