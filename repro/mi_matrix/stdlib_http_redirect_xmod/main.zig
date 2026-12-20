// stdlib_http_redirect_xmod — STDLIB std_http get/post redirect GREEN fixture.
//
// Drives the `get`/`post` convenience wrappers through a mock TransportFactory
// (no sockets) so an HTTPS URL is served by the caller transport, never plain
// TCP:
//   - `get` uses the supplied factory for an https URL;
//   - a relative Location resolves against the base path and is followed;
//   - a cross-host, an HTTPS downgrade, and a missing Location are rejected;
//   - 301/302/303/307/308 are all followed for GET;
//   - a POST 303 becomes a body-less GET, while 301/302/307/308 replay the POST
//     body (one policy, not a legacy one-hop path);
//   - `plainFactory()` refuses https so the plain path cannot silently speak
//     cleartext to a TLS port.
//
// GREEN (contract): deterministic byte-exact stdout `http redirect ok\n`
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
    reads: u32,
    closes: u32,
    url: [256]u8,
    url_len: usize,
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
    g_hops[g_nhops] = Hop{ .resp = resp, .pos = 0, .req = undefined, .req_len = 0, .reads = 0, .closes = 0, .url = undefined, .url_len = 0 };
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
    if (g_open_i >= g_nhops) return error.BadResponse;
    const h = &g_hops[g_open_i];
    g_open_i += 1;
    var n: usize = url.len;
    if (n > h.url.len) n = h.url.len;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        h.url[i] = url[i];
    }
    h.url_len = n;
    return http.HttpTransport{
        .state = @ptrCast(*void, h),
        .read_fn = hopRead,
        .write_fn = hopWrite,
        .close_fn = hopClose,
    };
}

fn hopFactory() http.TransportFactory {
    return http.TransportFactory{ .state = @ptrCast(*void, &g_open_i), .open_fn = hopOpen };
}

fn hopUrlIs(i: usize, want: []const u8) bool {
    return eqBytes(g_hops[i].url[0..g_hops[i].url_len], want);
}

fn getThrough(url: []const u8, out: *http.Response) http.HttpError!void {
    var ar = std.arena.init(g_storage[0..]);
    var factory = hopFactory();
    out.* = try http.get(&ar, url, 5000, &factory);
}

fn postThrough(url: []const u8, headers: []const http.Header, body: []const u8, out: *http.Response) http.HttpError!void {
    var ar = std.arena.init(g_storage[0..]);
    var factory = hopFactory();
    out.* = try http.post(&ar, url, 5000, headers, body, &factory);
}

fn runGetHttpsTransport() void {
    hopReset();
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok");
    var resp: http.Response = undefined;
    getThrough("https://example.com/x", &resp) catch @panic("get https");

    ck(resp.status == 200, "get https status");
    ck(eqBytes(resp.body, "ok"), "get https body");
    ck(g_open_i == 1, "get https one open");
    ck(hopUrlIs(0, "https://example.com/x"), "get https factory url");
    ck(g_hops[0].closes == 1, "get https closed");
    const req = g_hops[0].req[0..g_hops[0].req_len];
    ck(contains(req, "GET /x HTTP/1.1\r\n"), "get https request line");
    ck(contains(req, "Host: example.com\r\n"), "get https host");
    ck(contains(req, "Connection: close\r\n\r\n"), "get https connection");
}

fn runRelativeRedirect() void {
    hopReset();
    hopAdd("HTTP/1.1 302 Found\r\nLocation: next\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok");
    var resp: http.Response = undefined;
    getThrough("https://example.com/dir/start", &resp) catch @panic("relative redirect");

    ck(resp.status == 200, "relative status");
    ck(g_open_i == 2, "relative two opens");
    ck(g_hops[0].closes == 1 and g_hops[1].closes == 1, "relative closed");
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h1, "GET /dir/next HTTP/1.1\r\n"), "relative path resolved");
    ck(contains(h1, "Host: example.com\r\n"), "relative host kept");
}

fn runCrossHostRejected() void {
    hopReset();
    hopAdd("HTTP/1.1 302 Found\r\nLocation: https://other.example/final\r\nContent-Length: 0\r\n\r\n");
    var ar = std.arena.init(g_storage[0..]);
    var factory = hopFactory();

    var saw = false;
    http.get(&ar, "https://example.com/start", 5000, &factory) catch |e| {
        ck(e == error.RedirectDenied, "cross host error");
        saw = true;
    };
    ck(saw, "cross host seen");
    ck(g_open_i == 1, "cross host one open");
    ck(g_hops[0].closes == 1, "cross host closed");
}

fn runHttpsDowngradeRejected() void {
    hopReset();
    hopAdd("HTTP/1.1 307 Temporary Redirect\r\nLocation: http://example.com/final\r\nContent-Length: 0\r\n\r\n");
    var ar = std.arena.init(g_storage[0..]);
    var factory = hopFactory();

    var saw = false;
    http.get(&ar, "https://example.com/start", 5000, &factory) catch |e| {
        ck(e == error.RedirectDenied, "downgrade error");
        saw = true;
    };
    ck(saw, "downgrade seen");
    ck(g_open_i == 1, "downgrade one open");
    ck(g_hops[0].closes == 1, "downgrade closed");
}

fn runMissingLocationRejected() void {
    hopReset();
    hopAdd("HTTP/1.1 302 Found\r\nContent-Length: 0\r\n\r\n");
    var ar = std.arena.init(g_storage[0..]);
    var factory = hopFactory();

    var saw = false;
    http.get(&ar, "https://example.com/start", 5000, &factory) catch |e| {
        ck(e == error.RedirectDenied, "missing location error");
        saw = true;
    };
    ck(saw, "missing location seen");
    ck(g_open_i == 1, "missing location one open");
    ck(g_hops[0].closes == 1, "missing location closed");
}

fn runGetStatusFollow(resp_bytes: []const u8, what: []const u8) void {
    hopReset();
    hopAdd(resp_bytes);
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok");
    var resp: http.Response = undefined;
    getThrough("https://example.com/start", &resp) catch @panic(what);

    ck(resp.status == 200, what);
    ck(g_open_i == 2, what);
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h1, "GET /final HTTP/1.1\r\n"), what);
}

fn runGetStatusMapping() void {
    runGetStatusFollow("HTTP/1.1 301 Moved Permanently\r\nLocation: /final\r\nContent-Length: 0\r\n\r\n", "follow 301");
    runGetStatusFollow("HTTP/1.1 302 Found\r\nLocation: /final\r\nContent-Length: 0\r\n\r\n", "follow 302");
    runGetStatusFollow("HTTP/1.1 303 See Other\r\nLocation: /final\r\nContent-Length: 0\r\n\r\n", "follow 303");
    runGetStatusFollow("HTTP/1.1 307 Temporary Redirect\r\nLocation: /final\r\nContent-Length: 0\r\n\r\n", "follow 307");
    runGetStatusFollow("HTTP/1.1 308 Permanent Redirect\r\nLocation: /final\r\nContent-Length: 0\r\n\r\n", "follow 308");
}

fn runPost303ToGet() void {
    hopReset();
    hopAdd("HTTP/1.1 303 See Other\r\nLocation: /result\r\nContent-Length: 0\r\n\r\n");
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok");
    var headers = [1]http.Header{.{ .name = "Content-Type", .value = "application/octet-stream" }};
    var resp: http.Response = undefined;
    postThrough("https://example.com/submit", headers[0..], "payload", &resp) catch @panic("303 post");

    ck(resp.status == 200, "303 status");
    ck(g_open_i == 2, "303 two opens");
    const h0 = g_hops[0].req[0..g_hops[0].req_len];
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h0, "POST /submit HTTP/1.1\r\n"), "303 first is POST");
    ck(contains(h0, "Content-Length: 7\r\n"), "303 first length");
    ck(endsWith(h0, "\r\n\r\npayload"), "303 first body");
    ck(contains(h1, "GET /result HTTP/1.1\r\n"), "303 second is GET");
    ck(!contains(h1, "Content-Length:"), "303 second no length");
    ck(!contains(h1, "payload"), "303 second no body");
}

fn runPostReplay(resp_bytes: []const u8, what: []const u8) void {
    hopReset();
    hopAdd(resp_bytes);
    hopAdd("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok");
    var headers = [1]http.Header{.{ .name = "X-Test", .value = "y" }};
    var resp: http.Response = undefined;
    postThrough("https://example.com/submit", headers[0..], "body!", &resp) catch @panic(what);

    ck(resp.status == 200, what);
    ck(g_open_i == 2, what);
    const h0 = g_hops[0].req[0..g_hops[0].req_len];
    const h1 = g_hops[1].req[0..g_hops[1].req_len];
    ck(contains(h0, "POST /submit HTTP/1.1\r\n"), what);
    ck(contains(h1, "POST /next HTTP/1.1\r\n"), what);
    ck(contains(h1, "X-Test: y\r\n"), what);
    ck(contains(h1, "Content-Length: 5\r\n"), what);
    ck(endsWith(h1, "\r\n\r\nbody!"), what);
}

fn runPostStatusMapping() void {
    runPostReplay("HTTP/1.1 301 Moved Permanently\r\nLocation: /next\r\nContent-Length: 0\r\n\r\n", "post replay 301");
    runPostReplay("HTTP/1.1 302 Found\r\nLocation: /next\r\nContent-Length: 0\r\n\r\n", "post replay 302");
    runPostReplay("HTTP/1.1 307 Temporary Redirect\r\nLocation: /next\r\nContent-Length: 0\r\n\r\n", "post replay 307");
    runPostReplay("HTTP/1.1 308 Permanent Redirect\r\nLocation: /next\r\nContent-Length: 0\r\n\r\n", "post replay 308");
}

fn runPlainFactoryRejectsHttps() void {
    var ar = std.arena.init(g_storage[0..]);
    var factory = http.plainFactory();

    var saw = false;
    http.get(&ar, "https://example.com/", 1000, &factory) catch |e| {
        ck(e == error.BadUrl, "plain factory https error");
        saw = true;
    };
    ck(saw, "plain factory https seen");
}

pub fn main() void {
    runGetHttpsTransport();
    runRelativeRedirect();
    runCrossHostRejected();
    runHttpsDowngradeRejected();
    runMissingLocationRejected();
    runGetStatusMapping();
    runPost303ToGet();
    runPostStatusMapping();
    runPlainFactoryRejectsHttps();

    if (g_fail == 0) {
        std.io.write("http redirect ok\n");
    } else {
        std.io.write("http redirect FAIL\n");
    }
}
