// stdlib_dav_propfind_xmod — STDLIB std_dav PROPFIND/multistatus contract.
//
// Covers: URI prefix variants, 207, multiple propstat merge, propstat 404
// retained as missing, non-2xx response skipped, missing href skipped, status
// text forms (HTTP/1.1 200 OK / HTTP/1.0 200 / bare 200), absolute/%20/UTF-8
// hrefs, collection trailing slash + missing size -> 0, traversal href
// normalization (local write stays app-side via std_path83), cross-host href
// BadResponse, invalid getcontentlength -> 0, ETag quotes, href >2048
// EntryTooLarge, >4096 entries TooManyEntries, emit callback error abort,
// malformed/non-multistatus body BadResponse.
//
// GREEN: deterministic stdout `dav propfind ok\n` (RUNRC=0).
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

const Hop = struct {
    resp: []const u8,
    pos: usize,
    step: usize,
    req: [4096]u8,
    req_len: usize,
    closes: u32,
};

var g_hops: [8]Hop = undefined;
var g_nhops: usize = 0;
var g_open_i: usize = 0;

fn hopsReset() void {
    g_nhops = 0;
    g_open_i = 0;
}

fn hopAdd(resp: []const u8, step: usize) void {
    if (g_nhops >= g_hops.len) @panic("hops full");
    g_hops[g_nhops] = Hop{
        .resp = resp,
        .pos = 0,
        .step = step,
        .req = undefined,
        .req_len = 0,
        .closes = 0,
    };
    g_nhops += 1;
}

fn hopRead(state: *void, buf: []u8) !usize {
    var h: *Hop = @ptrCast(*Hop, state);
    if (h.pos >= h.resp.len) return 0;
    if (buf.len == 0) return 0;
    var n = h.resp.len - h.pos;
    if (h.step > 0 and n > h.step) n = h.step;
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

const Want = struct {
    href: []const u8,
    name: []const u8,
    is_dir: bool,
    size: u64,
    modified: []const u8,
    etag: []const u8,
};

var g_wants: [8]Want = undefined;
var g_nwant: usize = 0;
var g_emit_i: usize = 0;

fn collectEmit(state: *void, e: *const dav.Entry) dav.DavError!void {
    _ = state;
    if (g_emit_i >= g_nwant) @panic("too many emitted entries");
    const w = g_wants[g_emit_i];
    ck(eqBytes(e.href, w.href), "entry href");
    ck(eqBytes(e.name, w.name), "entry name");
    ck(e.is_dir == w.is_dir, "entry is_dir");
    ck(e.size == w.size, "entry size");
    ck(eqBytes(e.modified, w.modified), "entry modified");
    ck(eqBytes(e.etag, w.etag), "entry etag");
    g_emit_i += 1;
    return;
}

var g_count: usize = 0;

fn countEmit(state: *void, e: *const dav.Entry) dav.DavError!void {
    _ = state;
    _ = e;
    g_count += 1;
    return;
}

var g_abort_calls: usize = 0;

fn abortEmit(state: *void, e: *const dav.Entry) dav.DavError!void {
    _ = state;
    _ = e;
    g_abort_calls += 1;
    if (g_abort_calls >= 2) return error.Conflict;
    return;
}

var g_body: [800000]u8 = undefined;
var g_blen: usize = 0;

fn bReset() void {
    g_blen = 0;
}

fn bPut(s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        g_body[g_blen] = s[i];
        g_blen += 1;
    }
}

fn bRep(c: u8, n: usize) void {
    var i: usize = 0;
    while (i < n) : (i += 1) {
        g_body[g_blen] = c;
        g_blen += 1;
    }
}

var g_storage: [262144]u8 = undefined;
var g_empty_src: [1]u8 = undefined;

fn zeroRead(state: *void, dst: []u8) http.HttpError!usize {
    _ = state;
    _ = dst;
    return 0;
}

fn doPropfind(ar: *std.arena.Arena, base: []const u8, path: []const u8, auth: []const u8, sink: *dav.EntrySink) dav.DavError!void {
    var factory = http.TransportFactory{ .state = @ptrCast(*void, &g_empty_src), .open_fn = hopOpen };
    var c = try dav.clientInit(ar, base, auth, &factory);
    return dav.propfindDepth1(&c, path, sink);
}

fn testMainListing() void {
    var ar = std.arena.init(g_storage[0..]);
    hopsReset();
    bReset();
    bPut("HTTP/1.1 207 Multi-Status\r\n\r\n");
    bPut("<D:multistatus xmlns:D=\"DAV:\">");
    bPut("<D:response><D:href>/dav/a.txt</D:href><D:propstat><D:prop><D:displayname>Alpha &amp; Co</D:displayname><D:getcontentlength>123</D:getcontentlength><D:getlastmodified>Wed, 21 Oct 2015 07:28:00 GMT</D:getlastmodified><D:getetag>\"etag-a\"</D:getetag></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat><D:propstat><D:prop><D:displayname/><D:getcontentlength/></D:prop><D:status>HTTP/1.1 404 Not Found</D:status></D:propstat></D:response>");
    bPut("<D:response><D:href>/dav/sub</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.0 200</D:status></D:propstat></D:response>");
    bPut("<D:response><D:href>/dav/b%20c%20%E2%9C%93.txt</D:href><D:propstat><D:prop><D:getcontentlength>abc</D:getcontentlength><D:getetag>\"e3\"</D:getetag></D:prop><D:status>200</D:status></D:propstat></D:response>");
    bPut("<D:response><D:href>http://example.com/dav/abs%20file.txt</D:href><D:propstat><D:prop><D:resourcetype/></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat><D:propstat><D:prop><D:getcontentlength>42</D:getcontentlength><D:getlastmodified>Mon, 02 Jan 2006 15:04:05 GMT</D:getlastmodified><D:getetag>\"e4\"</D:getetag></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>");
    bPut("<D:response><D:href>sub/rel.txt</D:href><D:propstat><D:prop><D:getcontentlength>5</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>");
    bPut("<D:response><D:href>../../AUTOEXEC.BAT</D:href><D:propstat><D:prop><D:getcontentlength>9</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>");
    bPut("<D:response><D:href>/dav/dead</D:href><D:status>HTTP/1.1 404 Not Found</D:status></D:response>");
    bPut("<D:response><D:propstat><D:prop><D:getcontentlength>7</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>");
    bPut("<D:response><D:href>/dav/direct.txt</D:href><D:status>HTTP/1.1 200 OK</D:status><D:propstat><D:prop><D:getcontentlength>7</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>");
    bPut("</D:multistatus>");
    hopAdd(g_body[0..g_blen], 13);
    g_wants[0] = Want{ .href = "/dav/a.txt", .name = "Alpha & Co", .is_dir = false, .size = 123, .modified = "Wed, 21 Oct 2015 07:28:00 GMT", .etag = "\"etag-a\"" };
    g_wants[1] = Want{ .href = "/dav/sub/", .name = "sub", .is_dir = true, .size = 0, .modified = "", .etag = "" };
    g_wants[2] = Want{ .href = "/dav/b%20c%20%E2%9C%93.txt", .name = "b c \xe2\x9c\x93.txt", .is_dir = false, .size = 0, .modified = "", .etag = "\"e3\"" };
    g_wants[3] = Want{ .href = "/dav/abs%20file.txt", .name = "abs file.txt", .is_dir = false, .size = 42, .modified = "Mon, 02 Jan 2006 15:04:05 GMT", .etag = "\"e4\"" };
    g_wants[4] = Want{ .href = "/dav/sub/rel.txt", .name = "rel.txt", .is_dir = false, .size = 5, .modified = "", .etag = "" };
    g_wants[5] = Want{ .href = "/AUTOEXEC.BAT", .name = "AUTOEXEC.BAT", .is_dir = false, .size = 9, .modified = "", .etag = "" };
    g_wants[6] = Want{ .href = "/dav/direct.txt", .name = "direct.txt", .is_dir = false, .size = 7, .modified = "", .etag = "" };
    g_nwant = 7;
    g_emit_i = 0;
    var sink = dav.EntrySink{ .ctx = @ptrCast(*void, &g_empty_src), .emit_fn = collectEmit };
    doPropfind(&ar, "http://example.com/dav/", "", "Bearer tok", &sink) catch @panic("propfind main listing");
    ck(g_emit_i == 7, "main listing count");
    ck(g_open_i == 1, "main listing opens");
    const req = g_hops[0].req[0..g_hops[0].req_len];
    ck(contains(req, "PROPFIND /dav/ HTTP/1.1\r\n"), "request line");
    ck(contains(req, "Depth: 1\r\n"), "depth header");
    ck(contains(req, "Authorization: Bearer tok\r\n"), "auth header");
    ck(g_hops[0].closes == 1, "transport closed");
}

fn testDefaultNamespaceAndPrefix() void {
    var ar = std.arena.init(g_storage[0..]);
    hopsReset();
    bReset();
    bPut("HTTP/1.1 207 Multi-Status\r\n\r\n");
    bPut("<multistatus xmlns=\"DAV:\"><response><href>/dav/def.txt</href><propstat><prop><getcontentlength>8</getcontentlength></prop><status>HTTP/1.1 200 OK</status></propstat></response></multistatus>");
    hopAdd(g_body[0..g_blen], 5);
    g_wants[0] = Want{ .href = "/dav/def.txt", .name = "def.txt", .is_dir = false, .size = 8, .modified = "", .etag = "" };
    g_nwant = 1;
    g_emit_i = 0;
    var sink = dav.EntrySink{ .ctx = @ptrCast(*void, &g_empty_src), .emit_fn = collectEmit };
    doPropfind(&ar, "http://example.com/dav/", "", "", &sink) catch @panic("default ns");
    ck(g_emit_i == 1, "default ns count");
}

fn testUriPrefixVariants() void {
    var ar = std.arena.init(g_storage[0..]);
    hopsReset();
    bReset();
    bPut("HTTP/1.1 207 Multi-Status\r\n\r\n");
    bPut("<d:multistatus xmlns:d=\"DAV:\"><d:response><d:href>item</d:href><d:propstat><d:prop><d:getcontentlength>1</d:getcontentlength></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response><d:response><d:href>http://EXAMPLE.COM/dav/sub/item2</d:href><d:propstat><d:prop><d:getcontentlength>2</d:getcontentlength></d:prop><d:status>200</d:status></d:propstat></d:response></d:multistatus>");
    hopAdd(g_body[0..g_blen], 9);
    g_wants[0] = Want{ .href = "/dav/sub/item", .name = "item", .is_dir = false, .size = 1, .modified = "", .etag = "" };
    g_wants[1] = Want{ .href = "/dav/sub/item2", .name = "item2", .is_dir = false, .size = 2, .modified = "", .etag = "" };
    g_nwant = 2;
    g_emit_i = 0;
    var sink = dav.EntrySink{ .ctx = @ptrCast(*void, &g_empty_src), .emit_fn = collectEmit };
    doPropfind(&ar, "http://example.com/dav", "sub/", "", &sink) catch @panic("prefix variants");
    ck(g_emit_i == 2, "prefix variants count");
    const req = g_hops[0].req[0..g_hops[0].req_len];
    ck(contains(req, "PROPFIND /dav/sub/ HTTP/1.1\r\n"), "single slash join");
}

fn testCrossHostHref() void {
    var ar = std.arena.init(g_storage[0..]);
    hopsReset();
    bReset();
    bPut("HTTP/1.1 207 Multi-Status\r\n\r\n");
    bPut("<D:multistatus xmlns:D=\"DAV:\"><D:response><D:href>http://evil.example/x</D:href><D:propstat><D:prop><D:getcontentlength>1</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response></D:multistatus>");
    hopAdd(g_body[0..g_blen], 0);
    g_count = 0;
    var sink = dav.EntrySink{ .ctx = @ptrCast(*void, &g_empty_src), .emit_fn = countEmit };
    var saw = false;
    doPropfind(&ar, "http://example.com/dav/", "", "", &sink) catch |e| {
        ck(e == error.BadResponse, "cross-host error");
        saw = true;
    };
    ck(saw, "cross-host seen");
    ck(g_count == 0, "cross-host no emit");

    hopsReset();
    bReset();
    bPut("HTTP/1.1 207 Multi-Status\r\n\r\n");
    bPut("<D:multistatus xmlns:D=\"DAV:\"><D:response><D:href>//evil.example/x</D:href><D:propstat><D:prop><D:getcontentlength>1</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response></D:multistatus>");
    hopAdd(g_body[0..g_blen], 0);
    saw = false;
    doPropfind(&ar, "http://example.com/dav/", "", "", &sink) catch |e| {
        ck(e == error.BadResponse, "protocol-relative cross-host error");
        saw = true;
    };
    ck(saw, "protocol-relative cross-host seen");
}

fn testHrefTooLarge() void {
    var ar = std.arena.init(g_storage[0..]);
    hopsReset();
    bReset();
    bPut("HTTP/1.1 207 Multi-Status\r\n\r\n");
    bPut("<D:multistatus xmlns:D=\"DAV:\"><D:response><D:href>/dav/");
    bRep('a', 2050);
    bPut("</D:href><D:propstat><D:prop><D:getcontentlength>1</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response></D:multistatus>");
    hopAdd(g_body[0..g_blen], 0);
    var sink = dav.EntrySink{ .ctx = @ptrCast(*void, &g_empty_src), .emit_fn = countEmit };
    var saw = false;
    doPropfind(&ar, "http://example.com/dav/", "", "", &sink) catch |e| {
        ck(e == error.EntryTooLarge, "href too large");
        saw = true;
    };
    ck(saw, "href too large seen");
}

fn testTooManyEntries() void {
    var ar = std.arena.init(g_storage[0..]);
    hopsReset();
    bReset();
    bPut("HTTP/1.1 207 Multi-Status\r\n\r\n");
    bPut("<D:multistatus xmlns:D=\"DAV:\">");
    var i: usize = 0;
    while (i < 4097) : (i += 1) {
        bPut("<D:response><D:href>/e</D:href><D:propstat><D:prop><D:getcontentlength>1</D:getcontentlength></D:prop><D:status>200</D:status></D:propstat></D:response>");
    }
    bPut("</D:multistatus>");
    hopAdd(g_body[0..g_blen], 0);
    g_count = 0;
    var sink = dav.EntrySink{ .ctx = @ptrCast(*void, &g_empty_src), .emit_fn = countEmit };
    var saw = false;
    doPropfind(&ar, "http://example.com/dav/", "", "", &sink) catch |e| {
        ck(e == error.TooManyEntries, "too many entries");
        saw = true;
    };
    ck(saw, "too many entries seen");
    ck(g_count == 4096, "4096 emitted before cap");
}

fn testMalformedAndAbort() void {
    var ar = std.arena.init(g_storage[0..]);
    hopsReset();
    bReset();
    bPut("HTTP/1.1 207 Multi-Status\r\n\r\n");
    bPut("<D:multistatus xmlns:D=\"DAV:\"><D:response><D:href>/x</D:href>");
    hopAdd(g_body[0..g_blen], 0);
    var sink = dav.EntrySink{ .ctx = @ptrCast(*void, &g_empty_src), .emit_fn = countEmit };
    var saw = false;
    doPropfind(&ar, "http://example.com/dav/", "", "", &sink) catch |e| {
        ck(e == error.BadResponse, "malformed xml");
        saw = true;
    };
    ck(saw, "malformed xml seen");

    hopsReset();
    bReset();
    bPut("HTTP/1.1 207 Multi-Status\r\n\r\n");
    bPut("<other/>");
    hopAdd(g_body[0..g_blen], 0);
    saw = false;
    doPropfind(&ar, "http://example.com/dav/", "", "", &sink) catch |e| {
        ck(e == error.BadResponse, "non-multistatus root");
        saw = true;
    };
    ck(saw, "non-multistatus root seen");

    hopsReset();
    bReset();
    bPut("HTTP/1.1 207 Multi-Status\r\n\r\n");
    bPut("<D:multistatus xmlns:D=\"DAV:\"><D:response><D:href>/e1</D:href><D:propstat><D:prop><D:getcontentlength>1</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response><D:response><D:href>/e2</D:href><D:propstat><D:prop><D:getcontentlength>1</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response></D:multistatus>");
    hopAdd(g_body[0..g_blen], 0);
    g_abort_calls = 0;
    var asink = dav.EntrySink{ .ctx = @ptrCast(*void, &g_empty_src), .emit_fn = abortEmit };
    saw = false;
    doPropfind(&ar, "http://example.com/dav/", "", "", &asink) catch |e| {
        ck(e == error.Conflict, "emit error abort");
        saw = true;
    };
    ck(saw, "emit error abort seen");
    ck(g_abort_calls == 2, "emit abort calls");
}

pub fn main() void {
    testMainListing();
    testDefaultNamespaceAndPrefix();
    testUriPrefixVariants();
    testCrossHostHref();
    testHrefTooLarge();
    testTooManyEntries();
    testMalformedAndAbort();

    if (g_fail == 0) {
        std.io.write("dav propfind ok\n");
    } else {
        std.io.write("dav propfind FAIL\n");
    }
}
