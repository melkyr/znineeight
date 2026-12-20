// stdlib_http_continue_retry_xmod — STDLIB std_http Expect/417 retry GREEN fixture.
//
// Drives httpRequestBodyContinueRetryOver over TransportFactory + ReplaySource:
//   - first attempt sends `Expect: 100-continue`; a 417 before the body resets
//     the replay source and resends ONCE without `Expect`, sending the body
//     exactly once (no duplicate body);
//   - a second 417 is returned to the caller (no third attempt);
//   - a 100 followed by 417 after the body was sent is returned, never retried;
//   - a final 200 before 100 returns without sending the body;
//   - wait seam failure fails closed with error.Timeout before body/read;
//   - policy/https_only and redirect replay (307 preserve method/body) reuse the
//     replay reset; reset failure is RedirectDenied.
//
// GREEN (contract): deterministic byte-exact stdout `http continue retry ok\n`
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

fn requestBodyLen(req: []const u8) usize {
    var i: usize = 0;
    while (i + 3 < req.len) : (i += 1) {
        if (req[i] == '\r' and req[i + 1] == '\n' and req[i + 2] == '\r' and req[i + 3] == '\n') {
            return req.len - (i + 4);
        }
    }
    return 0;
}

const HOP_MAX: usize = 8;

const Hop = struct {
    resp: []const u8,
    pos: usize,
    req: [4096]u8,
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

const Wait = struct {
    waits: u32,
    first_remaining: u32,
    fail: bool,
};

var g_wait: Wait = undefined;

fn waitFn(state: *void, remaining_ms: u32) bool {
    var w: *Wait = @ptrCast(*Wait, state);
    w.waits += 1;
    if (w.waits == 1) w.first_remaining = remaining_ms;
    if (w.fail) return false;
    return true;
}

const Sink = struct {
    buf: [1024]u8,
    len: usize,
};

fn sinkWrite(state: *void, data: []const u8) http.HttpError!void {
    var s: *Sink = @ptrCast(*Sink, state);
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

fn policyExact(max_hops: u8, https_only: bool) http.RedirectPolicy {
    return http.RedirectPolicy{ .max_hops = max_hops, .https_only = https_only, .allow_host_suffix = "", .forward_sensitive_headers = true };
}

fn callRetry(method: []const u8, url: []const u8, headers: []const http.Header, body_bytes: []const u8, timeout_ms: u32, policy: http.RedirectPolicy, fail_reset: bool, wait_fail: bool, out_head: *http.Response) http.HttpError!void {
    var ar = std.arena.init(g_storage[0..]);
    var factory = http.TransportFactory{ .state = @ptrCast(*void, &g_open_i), .open_fn = hopOpen };
    g_replay = Replay{ .bytes = body_bytes, .pos = 0, .resets = 0, .fail_reset = fail_reset };
    var body = http.ReplaySource{ .state = @ptrCast(*void, &g_replay), .read_fn = replayRead, .reset_fn = replayReset };
    g_wait = Wait{ .waits = 0, .first_remaining = 0, .fail = wait_fail };
    var wait = http.ContinueWait{ .ctx = @ptrCast(*void, &g_wait), .wait_fn = waitFn };
    g_sink = Sink{ .buf = undefined, .len = 0 };
    var sink = http.ResponseSink{ .state = @ptrCast(*void, &g_sink), .write_fn = sinkWrite };
    try http.httpRequestBodyContinueRetryOver(&ar, &factory, method, url, headers, body_bytes.len, "application/octet-stream", "", timeout_ms, &wait, &body, policy, &sink, out_head);
}

fn run417RetryOnce() void {
    hopReset();
    hopAdd("HTTP/1.1 417 Expectation Failed\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok");
    const body_bytes = "payload";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    var head: http.Response = undefined;
    callRetry("PUT", "https://example.com/obj", headers[0..], body_bytes, 5000, policy, false, false, &head) catch @panic("417 retry");

    ck(head.status == 200, "417 retry status");
    ck(g_open_i == 2, "417 retry opens");
    ck(g_hops[0].closes == 1 and g_hops[1].closes == 1, "417 retry closed");
    ck(g_replay.resets == 1, "417 retry reset once");
    ck(g_sink.len == 2 and g_sink.buf[0] == 'o' and g_sink.buf[1] == 'k', "417 retry response body");
    const h0 = g_hops[0].req[0..g_hops[0].req_len];
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h0, "PUT /obj HTTP/1.1\r\n"), "417 first line");
    ck(contains(h0, "Expect: 100-continue\r\n"), "417 first expect");
    ck(requestBodyLen(h0) == 0, "417 first no body");
    ck(contains(h1, "PUT /obj HTTP/1.1\r\n"), "417 retry line");
    ck(!contains(h1, "Expect:"), "417 retry no expect");
    ck(contains(h1, "Content-Length: 7\r\n"), "417 retry length");
    ck(requestBodyLen(h1) == 7, "417 retry body once");
    ck(endsWith(h1, "\r\n\r\npayload"), "417 retry body exact");
    ck(g_wait.waits > 0, "417 retry wait consulted");
    ck(g_wait.first_remaining > 0 and g_wait.first_remaining <= 5000, "417 retry remaining budget");
}

fn run417Twice() void {
    hopReset();
    hopAdd("HTTP/1.1 417 Expectation Failed\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 417 Expectation Failed\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    var head: http.Response = undefined;
    callRetry("PUT", "https://example.com/obj", headers[0..], body_bytes, 5000, policy, false, false, &head) catch @panic("417 twice");

    ck(head.status == 417, "417 twice returned");
    ck(g_open_i == 2, "417 twice opens");
    ck(g_replay.resets == 1, "417 twice reset once");
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(!contains(h1, "Expect:"), "417 twice retry no expect");
    ck(requestBodyLen(h1) == 3, "417 twice retry body once");
}

fn run417AfterBody() void {
    hopReset();
    hopAdd("HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 417 Expectation Failed\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    var head: http.Response = undefined;
    callRetry("PUT", "https://example.com/obj", headers[0..], body_bytes, 5000, policy, false, false, &head) catch @panic("417 after body");

    ck(head.status == 417, "417 after body status");
    ck(g_open_i == 1, "417 after body no retry");
    ck(g_replay.resets == 0, "417 after body no reset");
    const h0 = g_hops[0].req[0..g_hops[0].req_len];
    ck(contains(h0, "Expect: 100-continue\r\n"), "417 after body expect");
    ck(requestBodyLen(h0) == 3, "417 after body sent once");
}

fn run200Before100() void {
    hopReset();
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    var head: http.Response = undefined;
    callRetry("PUT", "https://example.com/obj", headers[0..], body_bytes, 5000, policy, false, false, &head) catch @panic("200 before 100");

    ck(head.status == 200, "200 before 100 status");
    ck(g_open_i == 1, "200 before 100 opens");
    ck(g_replay.resets == 0, "200 before 100 no reset");
    ck(g_sink.len == 2 and g_sink.buf[0] == 'o' and g_sink.buf[1] == 'k', "200 before 100 body");
    const h0 = g_hops[0].req[0..g_hops[0].req_len];
    ck(requestBodyLen(h0) == 0, "200 before 100 no body");
}

fn runWaitFail() void {
    hopReset();
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    var head: http.Response = undefined;
    var saw = false;
    callRetry("PUT", "https://example.com/obj", headers[0..], body_bytes, 5000, policy, false, true, &head) catch |e| {
        ck(e == error.Timeout, "wait fail timeout");
        saw = true;
    };
    ck(saw, "wait fail seen");
    ck(g_open_i == 1, "wait fail opens");
    ck(g_wait.waits > 0, "wait fail consulted");
    ck(g_replay.resets == 0, "wait fail no reset");
    const h0 = g_hops[0].req[0..g_hops[0].req_len];
    ck(requestBodyLen(h0) == 0, "wait fail no body");
}

fn runResetFail() void {
    hopReset();
    hopAdd("HTTP/1.1 417 Expectation Failed\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    var head: http.Response = undefined;
    var saw = false;
    callRetry("PUT", "https://example.com/obj", headers[0..], body_bytes, 5000, policy, true, false, &head) catch |e| {
        ck(e == error.RedirectDenied, "reset fail denied");
        saw = true;
    };
    ck(saw, "reset fail seen");
    ck(g_open_i == 1, "reset fail opens");
    ck(g_replay.resets == 1, "reset fail attempted");
}

fn runPolicyInitialDenied() void {
    hopReset();
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    var head: http.Response = undefined;
    var saw = false;
    callRetry("PUT", "http://example.com/obj", headers[0..], body_bytes, 5000, policy, false, false, &head) catch |e| {
        ck(e == error.RedirectDenied, "policy initial denied");
        saw = true;
    };
    ck(saw, "policy initial denied seen");
    ck(g_open_i == 0, "policy initial no open");
    ck(g_replay.resets == 0, "policy initial no reset");
}

fn runRedirect307AfterRetry() void {
    hopReset();
    hopAdd("HTTP/1.1 417 Expectation Failed\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: /final\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n");
    const body_bytes = "abc";
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var policy = policyExact(5, true);
    var head: http.Response = undefined;
    callRetry("PUT", "https://example.com/obj", headers[0..], body_bytes, 5000, policy, false, false, &head) catch @panic("redirect after retry");

    ck(head.status == 200, "redirect after retry status");
    ck(g_open_i == 3, "redirect after retry opens");
    ck(g_replay.resets == 2, "redirect after retry resets");
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    const h2 = g_hops[2].req[0..g_hops[2].req_len];
    ck(contains(h1, "PUT /obj HTTP/1.1\r\n"), "redirect retry line");
    ck(!contains(h1, "Expect:"), "redirect retry no expect");
    ck(requestBodyLen(h1) == 3, "redirect retry body once");
    ck(contains(h2, "PUT /final HTTP/1.1\r\n"), "redirect final line");
    ck(requestBodyLen(h2) == 3, "redirect final body once");
}

pub fn main() void {
    run417RetryOnce();
    run417Twice();
    run417AfterBody();
    run200Before100();
    runWaitFail();
    runResetFail();
    runPolicyInitialDenied();
    runRedirect307AfterRetry();

    if (g_fail == 0) {
        std.io.write("http continue retry ok\n");
    } else {
        std.io.write("http continue retry FAIL\n");
    }
}
