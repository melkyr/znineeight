// stdlib_http_request_xmod — STDLIB std_http arbitrary-method streaming request
// helper + fixed 32 KB transport streaming buffer GREEN fixture.
//
// Covers:
//   - httpRequestOver with arbitrary methods (PROPFIND/MKCOL/REPORT/MOVE/COPY/
//     DELETE), caller headers, zero-length body source, and streamed response;
//   - streaming request body from a RequestSource (large body, multiple reads);
//   - streaming response sink chunk bound: a 70000-byte response is delivered in
//     chunks no larger than the fixed 32 KB (32768) transport buffer and is
//     byte-exact to the sink.
//
// GREEN (contract): deterministic byte-exact stdout `http request ok\n`
// (RUNRC=0). A mismatch increments g_fail and calls @panic.
const std = @import("std");
const http = @import("std_http.zig");

var g_fail: u32 = 0;
var g_storage: [262144]u8 = undefined;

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

const Mock = struct {
    resp: []const u8,
    resp_pos: usize,
    synth_len: usize,
    synth_pos: usize,
    synth_byte: u8,
    req: [4096]u8,
    req_len: usize,
    total_written: usize,
    reads: u32,
    closes: u32,
};

fn mockRead(state: *void, buf: []u8) !usize {
    var m: *Mock = @ptrCast(*Mock, state);
    m.reads += 1;
    if (buf.len == 0) return 0;
    if (m.resp_pos < m.resp.len) {
        var n = m.resp.len - m.resp_pos;
        if (n > buf.len) n = buf.len;
        var i: usize = 0;
        while (i < n) : (i += 1) {
            buf[i] = m.resp[m.resp_pos + i];
        }
        m.resp_pos += n;
        return n;
    }
    if (m.synth_pos < m.synth_len) {
        var n = m.synth_len - m.synth_pos;
        if (n > buf.len) n = buf.len;
        var i: usize = 0;
        while (i < n) : (i += 1) {
            buf[i] = m.synth_byte;
        }
        m.synth_pos += n;
        return n;
    }
    return 0;
}

fn mockWrite(state: *void, data: []const u8) !usize {
    var m: *Mock = @ptrCast(*Mock, state);
    m.total_written += data.len;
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

const Sink = struct {
    buf: [4096]u8,
    len: usize,
    total: usize,
    max_chunk: usize,
    calls: u32,
    check_fill: bool,
    fill_byte: u8,
    bad: bool,
};

fn sinkWrite(state: *void, data: []const u8) http.HttpError!void {
    var s: *Sink = @ptrCast(*Sink, state);
    s.calls += 1;
    if (data.len > s.max_chunk) s.max_chunk = data.len;
    if (s.total + data.len <= s.buf.len) {
        var i: usize = 0;
        while (i < data.len) : (i += 1) {
            s.buf[s.total + i] = data[i];
        }
    }
    if (s.check_fill) {
        var i: usize = 0;
        while (i < data.len) : (i += 1) {
            if (data[i] != s.fill_byte) s.bad = true;
        }
    }
    s.total += data.len;
    return;
}

fn runReq(method: []const u8, url: []const u8, headers: []const http.Header, body_bytes: []const u8, resp_bytes: []const u8, want_status: u16, want_body: []const u8, what: []const u8) void {
    var ar = std.arena.init(g_storage[0..]);
    var m = Mock{
        .resp = resp_bytes,
        .resp_pos = 0,
        .synth_len = 0,
        .synth_pos = 0,
        .synth_byte = 0,
        .req = undefined,
        .req_len = 0,
        .total_written = 0,
        .reads = 0,
        .closes = 0,
    };
    var t = http.HttpTransport{
        .state = @ptrCast(*void, &m),
        .read_fn = mockRead,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };
    var src = Source{ .bytes = body_bytes, .pos = 0, .step = 3, .reads = 0 };
    var body = http.RequestSource{ .state = @ptrCast(*void, &src), .read_fn = sourceRead };
    var s = Sink{
        .buf = undefined,
        .len = 0,
        .total = 0,
        .max_chunk = 0,
        .calls = 0,
        .check_fill = false,
        .fill_byte = 0,
        .bad = false,
    };
    var sink = http.ResponseSink{ .state = @ptrCast(*void, &s), .write_fn = sinkWrite };
    var head: http.Response = undefined;
    http.httpRequestOver(&ar, &t, method, url, headers, body_bytes.len, "application/octet-stream", "application/xml", &body, &sink, &head) catch @panic(what);

    ck(head.status == want_status, what);
    ck(s.total == want_body.len, what);
    var i: usize = 0;
    while (i < want_body.len) : (i += 1) {
        ck(s.buf[i] == want_body[i], what);
    }
    ck(m.closes == 1, what);
    const req = m.req[0..m.req_len];
    ck(contains(req, method), what);
    ck(contains(req, " HTTP/1.1\r\n"), what);
    ck(contains(req, "Host: example.com\r\n"), what);
    ck(contains(req, "Connection: close\r\n"), what);
    ck(contains(req, "Content-Type: application/octet-stream\r\n"), what);
    ck(contains(req, "Accept: application/xml\r\n"), what);
    ck(contains(req, "Content-Length: "), what);
    ck(!contains(req, "Expect:"), what);
    if (body_bytes.len > 0) ck(endsWith(req, body_bytes), what);
    if (headers.len > 0) {
        ck(contains(req, headers[0].name), what);
        ck(contains(req, headers[0].value), what);
    }
}

fn runPropfind() void {
    var headers = [1]http.Header{.{ .name = "Depth", .value = "1" }};
    runReq("PROPFIND", "http://example.com/dav/", headers[0..], "", "HTTP/1.1 207 Multi-Status\r\nContent-Length: 9\r\n\r\n<multista", 207, "<multista", "propfind 207");
}

fn runMkcol() void {
    runReq("MKCOL", "http://example.com/dav/new/", emptyHeaders(), "", "HTTP/1.1 201 Created\r\nContent-Length: 0\r\n\r\n", 201, "", "mkcol 201");
}

fn runReport() void {
    var headers = [2]http.Header{
        .{ .name = "Depth", .value = "1" },
        .{ .name = "If-Match", .value = "\"etag\"" },
    };
    runReq("REPORT", "http://example.com/dav/", headers[0..], "query", "HTTP/1.1 200 OK\r\nContent-Length: 6\r\n\r\nreport", 200, "report", "report 200");
}

fn runMoveDeleteCopy() void {
    var h1 = [2]http.Header{
        .{ .name = "Destination", .value = "http://example.com/dav/dst" },
        .{ .name = "Overwrite", .value = "F" },
    };
    runReq("MOVE", "http://example.com/dav/src", h1[0..], "", "HTTP/1.1 201 Created\r\nContent-Length: 0\r\n\r\n", 201, "", "move 201");
    var h2 = [1]http.Header{.{ .name = "If-Match", .value = "\"x\"" }};
    runReq("DELETE", "http://example.com/dav/src", h2[0..], "", "HTTP/1.1 204 No Content\r\nContent-Length: 0\r\n\r\n", 204, "", "delete 204");
    var h3 = [1]http.Header{.{ .name = "Depth", .value = "infinity" }};
    runReq("COPY", "http://example.com/dav/src", h3[0..], "", "HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n", 200, "", "copy 200");
}

var g_empty_header: [1]http.Header = undefined;

fn emptyHeaders() []const http.Header {
    return g_empty_header[0..0];
}

fn runLargeDownload() void {
    var ar = std.arena.init(g_storage[0..]);
    var m = Mock{
        .resp = "HTTP/1.1 200 OK\r\nContent-Length: 70000\r\n\r\n",
        .resp_pos = 0,
        .synth_len = 70000,
        .synth_pos = 0,
        .synth_byte = 'x',
        .req = undefined,
        .req_len = 0,
        .total_written = 0,
        .reads = 0,
        .closes = 0,
    };
    var t = http.HttpTransport{
        .state = @ptrCast(*void, &m),
        .read_fn = mockRead,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };
    var src = Source{ .bytes = "", .pos = 0, .step = 1, .reads = 0 };
    var body = http.RequestSource{ .state = @ptrCast(*void, &src), .read_fn = sourceRead };
    var s = Sink{
        .buf = undefined,
        .len = 0,
        .total = 0,
        .max_chunk = 0,
        .calls = 0,
        .check_fill = true,
        .fill_byte = 'x',
        .bad = false,
    };
    var sink = http.ResponseSink{ .state = @ptrCast(*void, &s), .write_fn = sinkWrite };
    var head: http.Response = undefined;
    http.httpRequestOver(&ar, &t, "POST", "http://example.com/big", emptyHeaders(), 0, "", "", &body, &sink, &head) catch @panic("large download");

    ck(head.status == 200, "large status");
    ck(s.total == 70000, "large total");
    ck(s.max_chunk <= 32768, "stream buffer <= 32 KB");
    ck(s.calls >= 3, "large multiple sink calls");
    ck(!s.bad, "large byte pattern");
    ck(m.synth_pos == 70000, "large consumed");
    ck(m.closes == 1, "large closed");
}

fn runLargeUpload() void {
    var ar = std.arena.init(g_storage[0..]);
    var m = Mock{
        .resp = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok",
        .resp_pos = 0,
        .synth_len = 0,
        .synth_pos = 0,
        .synth_byte = 0,
        .req = undefined,
        .req_len = 0,
        .total_written = 0,
        .reads = 0,
        .closes = 0,
    };
    var t = http.HttpTransport{
        .state = @ptrCast(*void, &m),
        .read_fn = mockRead,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };
    var big: [70000]u8 = undefined;
    var i: usize = 0;
    while (i < big.len) : (i += 1) big[i] = 'z';
    var src = Source{ .bytes = big[0..], .pos = 0, .step = 8191, .reads = 0 };
    var body = http.RequestSource{ .state = @ptrCast(*void, &src), .read_fn = sourceRead };
    var s = Sink{
        .buf = undefined,
        .len = 0,
        .total = 0,
        .max_chunk = 0,
        .calls = 0,
        .check_fill = false,
        .fill_byte = 0,
        .bad = false,
    };
    var sink = http.ResponseSink{ .state = @ptrCast(*void, &s), .write_fn = sinkWrite };
    var head: http.Response = undefined;
    http.httpRequestOver(&ar, &t, "PUT", "http://example.com/big", emptyHeaders(), big.len, "application/octet-stream", "", &body, &sink, &head) catch @panic("large upload");

    ck(head.status == 200, "upload status");
    ck(s.total == 2 and s.buf[0] == 'o' and s.buf[1] == 'k', "upload response");
    ck(m.total_written >= 70000, "upload bytes written");
    ck(src.pos == 70000, "upload source drained");
    ck(src.reads >= 9, "upload multiple reads");
    const req = m.req[0..m.req_len];
    ck(contains(req, "PUT /big HTTP/1.1\r\n"), "upload request line");
    ck(contains(req, "Content-Length: 70000\r\n"), "upload content length");
    ck(!contains(req, "Expect:"), "upload no expect");
    ck(m.closes == 1, "upload closed");
}

fn runBadMethod() void {
    var ar = std.arena.init(g_storage[0..]);
    var m = Mock{
        .resp = "",
        .resp_pos = 0,
        .synth_len = 0,
        .synth_pos = 0,
        .synth_byte = 0,
        .req = undefined,
        .req_len = 0,
        .total_written = 0,
        .reads = 0,
        .closes = 0,
    };
    var t = http.HttpTransport{
        .state = @ptrCast(*void, &m),
        .read_fn = mockRead,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };
    var src = Source{ .bytes = "", .pos = 0, .step = 1, .reads = 0 };
    var body = http.RequestSource{ .state = @ptrCast(*void, &src), .read_fn = sourceRead };
    var s = Sink{
        .buf = undefined,
        .len = 0,
        .total = 0,
        .max_chunk = 0,
        .calls = 0,
        .check_fill = false,
        .fill_byte = 0,
        .bad = false,
    };
    var sink = http.ResponseSink{ .state = @ptrCast(*void, &s), .write_fn = sinkWrite };
    var head: http.Response = undefined;
    var saw = false;
    http.httpRequestOver(&ar, &t, "BAD METHOD", "http://example.com/", emptyHeaders(), 0, "", "", &body, &sink, &head) catch |e| {
        ck(e == error.BadHeader, "bad method error");
        saw = true;
    };
    ck(saw, "bad method seen");
    ck(m.total_written == 0, "bad method no write");
}

pub fn main() void {
    runPropfind();
    runMkcol();
    runReport();
    runMoveDeleteCopy();
    runLargeDownload();
    runLargeUpload();
    runBadMethod();

    if (g_fail == 0) {
        std.io.write("http request ok\n");
    } else {
        std.io.write("http request FAIL\n");
    }
}
