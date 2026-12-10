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

fn mockClose(state: *void) void {
    var m: *Mock = @ptrCast(*Mock, state);
    m.closes += 1;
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

pub fn main() void {
    runPut308();
    runGenericPutChunked();
    runBadMethod();

    if (g_fail == 0) {
        std.io.write("http put ok\n");
    } else {
        std.io.write("http put FAIL\n");
    }
}
