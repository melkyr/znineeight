// stdlib_http_redirect_methods_xmod — STDLIB std_http arbitrary-method redirect
// helper GREEN fixture.
//
// Covers httpRequestRedirectOver over TransportFactory + ReplaySource:
//   - 301/302/307/308 preserve method, request headers, and replayed body;
//   - 303 switches to GET with no body/Content-Length;
//   - 308 Range resume (no Location) returns the 308 + Range to the caller;
//   - 308 with both Location and Range is denied;
//   - redirect hop cap, HTTPS downgrade, disallowed host, sensitive header
//     drop/forward policy, and ReplaySource reset before each body replay.
//
// GREEN (contract): deterministic byte-exact stdout `http redirect methods ok\n`
// (RUNRC=0). A mismatch increments g_fail and calls @panic.
const std = @import("std");
const http = @import("std_http.zig");

var g_fail: u32 = 0;
var g_storage: [1048576]u8 = undefined;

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

const HOP_MAX: usize = 8;

const Hop = struct {
    resp: []const u8,
    pos: usize,
    req: [4096]u8,
    req_len: usize,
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
    g_hops[g_nhops] = Hop{ .resp = resp, .pos = 0, .req = undefined, .req_len = 0, .closes = 0 };
    g_nhops += 1;
}

fn hopRead(state: *void, buf: []u8) !usize {
    var h: *Hop = @ptrCast(*Hop, state);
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
    while (i < n) : (i += 1) {
        dst[i] = r.bytes[r.pos + i];
    }
    r.pos += n;
    return n;
}

fn replayReset(state: *void) http.HttpError!void {
    var r: *Replay = @ptrCast(*Replay, state);
    r.resets += 1;
    if (r.fail_reset) return error.BadResponse;
    r.pos = 0;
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

var g_replay: Replay = undefined;
var g_sink: Sink = undefined;

fn headerValue(resp: http.Response, name: []const u8) []const u8 {
    var i: usize = 0;
    while (i < resp.headers.len) : (i += 1) {
        if (eqBytes(resp.headers[i].name, name)) return resp.headers[i].value;
    }
    var empty: []const u8 = "";
    return empty;
}

fn callRedirect(method: []const u8, url: []const u8, headers: []const http.Header, body_bytes: []const u8, content_type: []const u8, accept: []const u8, policy: http.RedirectPolicy, fail_reset: bool, out_head: *http.Response) http.HttpError!void {
    var ar = std.arena.init(g_storage[0..]);
    var factory = http.TransportFactory{ .state = @ptrCast(*void, &g_open_i), .open_fn = hopOpen };
    g_replay = Replay{ .bytes = body_bytes, .pos = 0, .resets = 0, .fail_reset = fail_reset };
    var body = http.ReplaySource{ .state = @ptrCast(*void, &g_replay), .read_fn = replayRead, .reset_fn = replayReset };
    g_sink = Sink{ .buf = undefined, .len = 0, .calls = 0 };
    var sink = http.ResponseSink{ .state = @ptrCast(*void, &g_sink), .write_fn = sinkWrite };
    try http.httpRequestRedirectOver(&ar, &factory, method, url, headers, body_bytes.len, content_type, accept, &body, policy, &sink, out_head);
}

fn policyExact(max_hops: u8, https_only: bool, forward_sensitive: bool) http.RedirectPolicy {
    return http.RedirectPolicy{ .max_hops = max_hops, .https_only = https_only, .allow_host_suffix = "", .forward_sensitive_headers = forward_sensitive };
}

fn policyArchive(max_hops: u8, forward_sensitive: bool) http.RedirectPolicy {
    return http.RedirectPolicy{ .max_hops = max_hops, .https_only = true, .allow_host_suffix = "archive.org", .forward_sensitive_headers = forward_sensitive };
}

fn runPreserve(resp_bytes: []const u8, what: []const u8) void {
    hopReset();
    hopAdd(resp_bytes);
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true, true);
    var head: http.Response = undefined;
    callRedirect("PUT", "https://example.com/start", headers[0..], body_bytes, "application/octet-stream", "", policy, false, &head) catch @panic(what);

    ck(head.status == 200, what);
    ck(g_open_i == 2, what);
    ck(g_hops[0].closes == 1 and g_hops[1].closes == 1, what);
    ck(g_replay.resets == 1, what);
    const h0 = g_hops[0].req[0..g_hops[0].req_len];
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h0, "PUT /start HTTP/1.1\r\n"), what);
    ck(endsWith(h0, "\r\n\r\nabc"), what);
    ck(contains(h1, "PUT /final HTTP/1.1\r\n"), what);
    ck(contains(h1, "X-Test: y\r\n"), what);
    ck(contains(h1, "Content-Length: 3\r\n"), what);
    ck(endsWith(h1, "\r\n\r\nabc"), what);
}

fn run303ToGet() void {
    hopReset();
    hopAdd("HTTP/1.1 303 See Other\r\nLocation: /result\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok");
    const body_bytes = "payload";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true, true);
    var head: http.Response = undefined;
    callRedirect("PUT", "https://example.com/submit", headers[0..], body_bytes, "application/octet-stream", "text/plain", policy, false, &head) catch @panic("303 to get");

    ck(head.status == 200, "303 status");
    ck(g_open_i == 2, "303 two opens");
    ck(g_hops[0].closes == 1 and g_hops[1].closes == 1, "303 closed");
    const h0 = g_hops[0].req[0..g_hops[0].req_len];
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h0, "PUT /submit HTTP/1.1\r\n"), "303 first method");
    ck(endsWith(h0, "\r\n\r\npayload"), "303 first body");
    ck(contains(h1, "GET /result HTTP/1.1\r\n"), "303 second GET");
    ck(contains(h1, "X-Test: y\r\n"), "303 second headers kept");
    ck(!contains(h1, "Content-Length:"), "303 no content length");
    ck(!contains(h1, "Content-Type:"), "303 no content type");
    ck(!contains(h1, "payload"), "303 no body");
    ck(g_sink.len == 2 and g_sink.buf[0] == 'o' and g_sink.buf[1] == 'k', "303 response body");
}

fn run308RangeResume() void {
    hopReset();
    hopAdd("HTTP/1.1 308 Resume Incomplete\r\nRange: bytes=0-2\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true, true);
    var head: http.Response = undefined;
    callRedirect("PUT", "https://example.com/start", headers[0..], body_bytes, "application/octet-stream", "", policy, false, &head) catch @panic("308 range resume");

    ck(head.status == 308, "308 range status");
    ck(eqBytes(headerValue(head, "Range"), "bytes=0-2"), "308 range preserved");
    ck(g_open_i == 1, "308 range no replay");
    ck(g_hops[0].closes == 1, "308 range closed");
    ck(g_replay.resets == 0, "308 range no reset");
}

fn run308Both() void {
    hopReset();
    hopAdd("HTTP/1.1 308 Resume Incomplete\r\nLocation: https://example.com/final\r\nRange: bytes=0-2\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true, true);
    var head: http.Response = undefined;
    var saw = false;
    callRedirect("PUT", "https://example.com/start", headers[0..], body_bytes, "application/octet-stream", "", policy, false, &head) catch |e| {
        ck(e == error.RedirectDenied, "308 both error");
        saw = true;
    };
    ck(saw, "308 both seen");
    ck(g_open_i == 1, "308 both no replay");
    ck(g_replay.resets == 0, "308 both no reset");
}

fn runHopCap() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: /a\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: /a\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: /a\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(2, true, true);
    var head: http.Response = undefined;
    var saw = false;
    callRedirect("PUT", "https://example.com/start", headers[0..], body_bytes, "application/octet-stream", "", policy, false, &head) catch |e| {
        ck(e == error.RedirectDenied, "hop cap error");
        saw = true;
    };
    ck(saw, "hop cap seen");
    ck(g_open_i == 3, "hop cap opens");
    ck(g_hops[0].closes == 1 and g_hops[1].closes == 1 and g_hops[2].closes == 1, "hop cap closed");
    ck(g_replay.resets == 2, "hop cap resets");
}

fn runDowngradeDenied() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: http://example.com/final\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, false, true);
    var head: http.Response = undefined;
    var saw = false;
    callRedirect("PUT", "https://example.com/start", headers[0..], body_bytes, "application/octet-stream", "", policy, false, &head) catch |e| {
        ck(e == error.RedirectDenied, "downgrade error");
        saw = true;
    };
    ck(saw, "downgrade seen");
    ck(g_open_i == 1, "downgrade no replay");
    ck(g_replay.resets == 0, "downgrade no reset");
}

fn runDisallowedHost() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: https://evil.example.com/file\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "Authorization", .value = "Basic secret" }};
    var policy = policyArchive(5, true);
    var head: http.Response = undefined;
    var saw = false;
    callRedirect("PUT", "https://s3.us.archive.org/item/file", headers[0..], body_bytes, "application/octet-stream", "", policy, false, &head) catch |e| {
        ck(e == error.RedirectDenied, "disallowed host error");
        saw = true;
    };
    ck(saw, "disallowed host seen");
    ck(g_open_i == 1, "disallowed host no replay");
    ck(g_replay.resets == 0, "disallowed host no reset");
}

fn runSensitiveHeaders() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: https://ia800.us.archive.org/item/file\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "xyz";
    var headers = [3]http.Header{
        .{ .name = "Authorization", .value = "LOW a:b" },
        .{ .name = "Proxy-Authorization", .value = "BASIC c" },
        .{ .name = "X-Test", .value = "y" },
    };
    var policy = policyArchive(5, false);
    var head: http.Response = undefined;
    callRedirect("PUT", "https://s3.us.archive.org/item/file", headers[0..], body_bytes, "application/octet-stream", "", policy, false, &head) catch @panic("sensitive strip");

    ck(head.status == 200, "sensitive strip status");
    ck(g_open_i == 2, "sensitive strip opens");
    ck(g_replay.resets == 1, "sensitive strip reset");
    const h0 = g_hops[0].req[0..g_hops[0].req_len];
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h0, "Authorization: LOW a:b\r\n"), "sensitive first present");
    ck(contains(h0, "Proxy-Authorization: BASIC c\r\n"), "sensitive first proxy present");
    ck(!contains(h1, "Authorization"), "sensitive second stripped");
    ck(!contains(h1, "Proxy-Authorization"), "sensitive second proxy stripped");
    ck(contains(h1, "X-Test: y\r\n"), "sensitive second x-test kept");
    ck(endsWith(h1, "\r\n\r\nxyz"), "sensitive second body replay");

    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: https://ia800.us.archive.org/item/file\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    policy = policyArchive(5, true);
    callRedirect("PUT", "https://s3.us.archive.org/item/file", headers[0..], body_bytes, "application/octet-stream", "", policy, false, &head) catch @panic("sensitive forward");
    ck(head.status == 200, "sensitive forward status");
    const f1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(f1, "Authorization: LOW a:b\r\n"), "sensitive forwarded");
    ck(contains(f1, "Proxy-Authorization: BASIC c\r\n"), "sensitive proxy forwarded");
}

fn runResetFailure() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: https://example.com/final\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true, true);
    var head: http.Response = undefined;
    var saw = false;
    callRedirect("PUT", "https://example.com/start", headers[0..], body_bytes, "application/octet-stream", "", policy, true, &head) catch |e| {
        ck(e == error.RedirectDenied, "reset failure error");
        saw = true;
    };
    ck(saw, "reset failure seen");
    ck(g_open_i == 1, "reset failure no replay");
    ck(g_replay.resets == 1, "reset failure attempted");
}

pub fn main() void {
    runPreserve("HTTP/1.1 301 Moved Permanently\r\nLocation: /final\r\nContent-Length: 0\r\n\r\n", "301 preserve");
    runPreserve("HTTP/1.1 302 Found\r\nLocation: /final\r\nContent-Length: 0\r\n\r\n", "302 preserve");
    runPreserve("HTTP/1.1 307 Temporary Redirect\r\nLocation: /final\r\nContent-Length: 0\r\n\r\n", "307 preserve");
    runPreserve("HTTP/1.1 308 Permanent Redirect\r\nLocation: /final\r\nContent-Length: 0\r\n\r\n", "308 preserve");
    run303ToGet();
    run308RangeResume();
    run308Both();
    runHopCap();
    runDowngradeDenied();
    runDisallowedHost();
    runSensitiveHeaders();
    runResetFailure();

    if (g_fail == 0) {
        std.io.write("http redirect methods ok\n");
    } else {
        std.io.write("http redirect methods FAIL\n");
    }
}
