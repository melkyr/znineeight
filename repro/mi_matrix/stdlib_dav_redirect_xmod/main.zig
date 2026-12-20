// stdlib_dav_redirect_xmod — STDLIB std_dav redirect self-loop contract.
//
// Covers: DAV_REDIRECT/NO_FOLLOW exact fields; 301/302/307/308 preserve method;
// 303 -> GET; relative/absolute Location resolution; hop cap 5 (5 followed then
// success, 6th denied); missing/empty Location BadResponse; same-host pin
// (case-insensitive, port may change, www. mismatch denied); https latch
// (http->https upgrade retains auth, https->http and post-latch downgrade
// denied before request); cross-host denied before request; Authorization
// rebuilt every hop; PUT/DELETE/MKCOL/MOVE/COPY redirects denied.
//
// GREEN: deterministic stdout `dav redirect ok\n` (RUNRC=0).
const std = @import("std");
const dav = @import("std_dav.zig");
const http = @import("std_http.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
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

fn startsWith(hay: []const u8, needle: []const u8) bool {
    if (needle.len > hay.len) return false;
    var i: usize = 0;
    while (i < needle.len) : (i += 1) {
        if (hay[i] != needle[i]) return false;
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

var g_hops: [10]Hop = undefined;
var g_nhops: usize = 0;
var g_open_i: usize = 0;
var g_empty_src: [1]u8 = undefined;
var g_factory: http.TransportFactory = undefined;

fn hopsReset() void {
    g_nhops = 0;
    g_open_i = 0;
}

fn add(resp: []const u8) void {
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
    add(resp);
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

fn noopEmit(state: *void, e: *const dav.Entry) dav.DavError!void {
    _ = state;
    _ = e;
    return;
}

const Source = struct {
    bytes: []const u8,
    pos: usize,
};

fn sourceRead(state: *void, dst: []u8) http.HttpError!usize {
    var s: *Source = @ptrCast(*Source, state);
    const remain = s.bytes.len - s.pos;
    if (remain == 0) return 0;
    var n: usize = remain;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        dst[i] = s.bytes[s.pos + i];
    }
    s.pos += n;
    return n;
}

var g_storage: [1048576]u8 = undefined;

const OK207: []const u8 = "HTTP/1.1 207 Multi-Status\r\n\r\n<D:multistatus xmlns:D=\"DAV:\"></D:multistatus>";
const OK200: []const u8 = "HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n";
const REDIR_SAME: []const u8 = "HTTP/1.1 302 Found\r\nLocation: /dav/loop\r\nContent-Length: 0\r\n\r\n";

fn testConstants() void {
    ck(dav.DAV_REDIRECT.max_hops == 5, "DAV_REDIRECT max_hops");
    ck(!dav.DAV_REDIRECT.https_only, "DAV_REDIRECT https_only");
    ck(dav.DAV_REDIRECT.allow_host_suffix.len == 0, "DAV_REDIRECT host suffix");
    ck(!dav.DAV_REDIRECT.forward_sensitive_headers, "DAV_REDIRECT sensitive");
    ck(dav.NO_FOLLOW.max_hops == 0, "NO_FOLLOW max_hops");
    ck(!dav.NO_FOLLOW.https_only, "NO_FOLLOW https_only");
    ck(dav.NO_FOLLOW.allow_host_suffix.len == 0, "NO_FOLLOW host suffix");
    ck(!dav.NO_FOLLOW.forward_sensitive_headers, "NO_FOLLOW sensitive");
}

fn testBasicFollowAndMethods() void {
    var ar = std.arena.init(g_storage[0..]);
    var sink = dav.EntrySink{ .ctx = @ptrCast(*void, &g_empty_src), .emit_fn = noopEmit };

    // 301 /dav/dir -> /dav/dir/ + auth on both hops.
    hopsReset();
    add("HTTP/1.1 301 Moved Permanently\r\nLocation: /dav/dir/\r\nContent-Length: 0\r\n\r\n");
    add(OK207);
    var c = newClient(&ar, "http://example.com/dav/", "Bearer tok") catch @panic("client basic");
    dav.propfindDepth1(&c, "dir", &sink) catch @panic("301 follow");
    ck(g_open_i == 2, "301 opens");
    ck(contains(reqOf(0), "PROPFIND /dav/dir HTTP/1.1\r\n"), "301 first line");
    ck(contains(reqOf(1), "PROPFIND /dav/dir/ HTTP/1.1\r\n"), "301 second line");
    ck(contains(reqOf(0), "Authorization: Bearer tok\r\n"), "auth hop0");
    ck(contains(reqOf(1), "Authorization: Bearer tok\r\n"), "auth hop1");
    ck(g_hops[0].closes == 1 and g_hops[1].closes == 1, "both closed");

    // Relative Location resolves against current URL directory.
    hopsReset();
    add("HTTP/1.1 301 Moved Permanently\r\nLocation: next\r\nContent-Length: 0\r\n\r\n");
    add(OK207);
    dav.propfindDepth1(&c, "dir/", &sink) catch @panic("relative follow");
    ck(contains(reqOf(0), "PROPFIND /dav/dir/ HTTP/1.1\r\n"), "relative first");
    ck(contains(reqOf(1), "PROPFIND /dav/dir/next HTTP/1.1\r\n"), "relative second");

    // 303 switches method to GET.
    hopsReset();
    add("HTTP/1.1 303 See Other\r\nLocation: /dav/y\r\nContent-Length: 0\r\n\r\n");
    add(OK200);
    dav.propfindDepth1(&c, "x", &sink) catch @panic("303 follow");
    ck(startsWith(reqOf(1), "GET /dav/y HTTP/1.1\r\n"), "303 -> GET");

    // 302/307/308 preserve PROPFIND method.
    var redirs = [_][]const u8{
        "HTTP/1.1 302 Found\r\nLocation: /dav/y\r\nContent-Length: 0\r\n\r\n",
        "HTTP/1.1 307 Temporary Redirect\r\nLocation: /dav/y\r\nContent-Length: 0\r\n\r\n",
        "HTTP/1.1 308 Permanent Redirect\r\nLocation: /dav/y\r\nContent-Length: 0\r\n\r\n",
    };
    var i: usize = 0;
    while (i < redirs.len) : (i += 1) {
        hopsReset();
        add(redirs[i]);
        add(OK207);
        dav.propfindDepth1(&c, "x", &sink) catch @panic("preserve follow");
        ck(startsWith(reqOf(1), "PROPFIND /dav/y HTTP/1.1\r\n"), "method preserved");
    }
}

fn testCapAndLocationErrors() void {
    var ar = std.arena.init(g_storage[0..]);
    var c = newClient(&ar, "http://example.com/dav/", "") catch @panic("client cap");
    var sink = dav.EntrySink{ .ctx = @ptrCast(*void, &g_empty_src), .emit_fn = noopEmit };

    // 5 redirects followed then success.
    hopsReset();
    var i: usize = 0;
    while (i < 5) : (i += 1) add(REDIR_SAME);
    add(OK207);
    dav.propfindDepth1(&c, "x", &sink) catch @panic("cap 5 allowed");
    ck(g_open_i == 6, "cap 5 opens");

    // 6th redirect denied (only 6 opens).
    hopsReset();
    i = 0;
    while (i < 6) : (i += 1) add(REDIR_SAME);
    add(OK207);
    var saw = false;
    dav.propfindDepth1(&c, "x", &sink) catch |e| {
        ck(e == error.RedirectDenied, "cap 6 denied");
        saw = true;
    };
    ck(saw, "cap 6 seen");
    ck(g_open_i == 6, "cap 6 opens");

    one("HTTP/1.1 302 Found\r\nContent-Length: 0\r\n\r\n");
    saw = false;
    dav.propfindDepth1(&c, "x", &sink) catch |e| {
        ck(e == error.BadResponse, "missing location");
        saw = true;
    };
    ck(saw, "missing location seen");

    one("HTTP/1.1 302 Found\r\nLocation: \r\nContent-Length: 0\r\n\r\n");
    saw = false;
    dav.propfindDepth1(&c, "x", &sink) catch |e| {
        ck(e == error.BadResponse, "empty location");
        saw = true;
    };
    ck(saw, "empty location seen");
}

fn testHostAndScheme() void {
    var ar = std.arena.init(g_storage[0..]);
    var c = newClient(&ar, "http://example.com/dav/", "Bearer tok") catch @panic("client host");
    var sink = dav.EntrySink{ .ctx = @ptrCast(*void, &g_empty_src), .emit_fn = noopEmit };
    var saw = false;

    // Cross-host denied before any request.
    one("HTTP/1.1 302 Found\r\nLocation: http://evil.example/x\r\nContent-Length: 0\r\n\r\n");
    saw = false;
    dav.propfindDepth1(&c, "x", &sink) catch |e| {
        ck(e == error.RedirectDenied, "cross host denied");
        saw = true;
    };
    ck(saw, "cross host seen");
    ck(g_open_i == 1, "cross host opens");

    one("HTTP/1.1 302 Found\r\nLocation: http://www.example.com/x\r\nContent-Length: 0\r\n\r\n");
    saw = false;
    dav.propfindDepth1(&c, "x", &sink) catch |e| {
        ck(e == error.RedirectDenied, "www mismatch denied");
        saw = true;
    };
    ck(saw, "www mismatch seen");

    // Same host, changed port allowed.
    hopsReset();
    add("HTTP/1.1 302 Found\r\nLocation: http://example.com:8080/dav/x\r\nContent-Length: 0\r\n\r\n");
    add(OK207);
    dav.propfindDepth1(&c, "x", &sink) catch @panic("port change allowed");
    ck(contains(reqOf(1), "Host: example.com:8080\r\n"), "port change host");

    // Host case-insensitive allowed.
    hopsReset();
    add("HTTP/1.1 302 Found\r\nLocation: http://EXAMPLE.COM/dav/x\r\nContent-Length: 0\r\n\r\n");
    add(OK207);
    dav.propfindDepth1(&c, "a", &sink) catch @panic("host case allowed");
    ck(contains(reqOf(1), "PROPFIND /dav/x HTTP/1.1\r\n"), "host case line");

    // http -> https upgrade allowed and retains Authorization.
    hopsReset();
    add("HTTP/1.1 302 Found\r\nLocation: https://example.com/dav/secure\r\nContent-Length: 0\r\n\r\n");
    add(OK207);
    dav.propfindDepth1(&c, "a", &sink) catch @panic("upgrade allowed");
    ck(g_open_i == 2, "upgrade opens");
    ck(contains(reqOf(1), "Authorization: Bearer tok\r\n"), "upgrade auth retained");

    // https latch: later downgrade denied before request.
    hopsReset();
    add("HTTP/1.1 302 Found\r\nLocation: https://example.com/dav/b\r\nContent-Length: 0\r\n\r\n");
    add("HTTP/1.1 302 Found\r\nLocation: http://example.com/dav/c\r\nContent-Length: 0\r\n\r\n");
    add(OK207);
    saw = false;
    dav.propfindDepth1(&c, "a", &sink) catch |e| {
        ck(e == error.RedirectDenied, "https latch downgrade");
        saw = true;
    };
    ck(saw, "https latch seen");
    ck(g_open_i == 2, "https latch opens");

    // Base https -> http denied before second request.
    hopsReset();
    add("HTTP/1.1 302 Found\r\nLocation: http://example.com/dav/x\r\nContent-Length: 0\r\n\r\n");
    var cs = newClient(&ar, "https://example.com/dav/", "Bearer tok") catch @panic("client https");
    saw = false;
    dav.propfindDepth1(&cs, "", &sink) catch |e| {
        ck(e == error.RedirectDenied, "base https downgrade");
        saw = true;
    };
    ck(saw, "base https downgrade seen");
    ck(g_open_i == 1, "base https opens");
}

fn testNonFollowableRedirects() void {
    var ar = std.arena.init(g_storage[0..]);
    var c = newClient(&ar, "http://example.com/dav/", "") catch @panic("client nf");
    const r301: []const u8 = "HTTP/1.1 301 Moved Permanently\r\nLocation: /dav/other\r\nContent-Length: 0\r\n\r\n";
    var saw = false;

    one(r301);
    saw = false;
    dav.mkcol(&c, "x") catch |e| {
        ck(e == error.RedirectDenied, "mkcol redirect");
        saw = true;
    };
    ck(saw, "mkcol redirect seen");
    ck(g_open_i == 1, "mkcol redirect opens");

    one(r301);
    saw = false;
    dav.delete(&c, "x", "") catch |e| {
        ck(e == error.RedirectDenied, "delete redirect");
        saw = true;
    };
    ck(saw, "delete redirect seen");

    one(r301);
    var src = Source{ .bytes = "x", .pos = 0 };
    var body = http.RequestSource{ .state = @ptrCast(*void, &src), .read_fn = sourceRead };
    var out: http.Response = undefined;
    saw = false;
    dav.putFromSource(&c, "x", &body, 1, "", "", &out) catch |e| {
        ck(e == error.RedirectDenied, "put redirect");
        saw = true;
    };
    ck(saw, "put redirect seen");

    one(r301);
    saw = false;
    dav.move(&c, "x", "y", true) catch |e| {
        ck(e == error.RedirectDenied, "move redirect");
        saw = true;
    };
    ck(saw, "move redirect seen");

    one(r301);
    saw = false;
    dav.copy(&c, "x", "y", true) catch |e| {
        ck(e == error.RedirectDenied, "copy redirect");
        saw = true;
    };
    ck(saw, "copy redirect seen");
}

pub fn main() void {
    testConstants();
    testBasicFollowAndMethods();
    testCapAndLocationErrors();
    testHostAndScheme();
    testNonFollowableRedirects();

    if (g_fail == 0) {
        std.io.write("dav redirect ok\n");
    } else {
        std.io.write("dav redirect FAIL\n");
    }
}
