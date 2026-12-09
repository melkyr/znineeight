// fetch_test.zig — native mock-transport gate for z98wall metadata fetch.
//
// No live network. A scripted std_http.HttpTransport factory serves manifest,
// featured-feed, imageinfo, and image responses. The assertions cover the
// metadata-first path (mime/pixels/bytes gates before an image GET), NASA
// url-only selection with count=5&thumbs=true, Wikimedia featured+imageinfo
// with iiurlwidth bucket snapping, streaming downloadToFile with a 16 KiB
// caller buffer, Content-Length rejection before body write, five-slot fill
// and id dedupe, 304/If-Modified-Since, UA/Accept, and backoff transitions.
//
// `fetch_test selftest [DIR]` runs the assertions (default cwd).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const state_mod = @import("std_state.zig");
const time_mod = @import("std_time.zig");
const http = @import("std_http.zig");
const cache = @import("../cache.zig");
const fetch = @import("../fetch.zig");

extern "c" fn mkdir(path: [*]const u8, mode: u32) i32;
extern "c" fn rmdir(path: [*]const u8) i32;

const ARENA_BYTES: usize = 8 * 1024 * 1024;
const RESP_BYTES: usize = 512 * 1024;
const DL_BYTES: usize = 16 * 1024;
const BIG_BYTES: usize = 20000;
const MAX_RESP: usize = 24;

var g_arena_buf: [ARENA_BYTES]u8 = undefined;
var g_resp_buf: [RESP_BYTES]u8 = undefined;
var g_dl_buf: [DL_BYTES]u8 = undefined;
var g_read_buf: [65536]u8 = undefined;
var g_big_body: [BIG_BYTES]u8 = undefined;
var g_dummy: u8 = 0;
var g_fail: u32 = 0;

const Mock = struct {
    resp: []const u8,
    pos: usize,
    req: [8192]u8,
    req_len: usize,
    url: [1024]u8,
    url_len: usize,
    closed: bool,
};

var g_responses: [MAX_RESP][]const u8 = undefined;
var g_resp_count: usize = 0;
var g_resp_next: usize = 0;
var g_mocks: [MAX_RESP]Mock = undefined;
var g_resp_arena: arena_mod.Arena = undefined;
var g_factory: fetch.TransportFactory = undefined;

fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) {
        std.io.write(" 1\n");
    } else {
        std.io.write(" 0\n");
        g_fail += 1;
    }
}

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn hasBytes(hay: []const u8, needle: []const u8) bool {
    if (std.str.indexOf(hay, needle)) |_| return true;
    return false;
}

fn copyInto(dst: []u8, src: []const u8) usize {
    var n: usize = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

fn argAt(argv: [*][*]u8, i: usize) []const u8 {
    const p: [*]const u8 = @ptrCast([*]const u8, argv[i]);
    var n: usize = 0;
    while (p[n] != 0) : (n += 1) {}
    return p[0..n];
}

fn resetMock() void {
    g_resp_count = 0;
    g_resp_next = 0;
}

fn addResponse(r: []const u8) void {
    if (g_resp_count < MAX_RESP) {
        g_responses[g_resp_count] = r;
        g_resp_count += 1;
    }
}

fn mockRead(state: *void, buf: []u8) !usize {
    const m: *Mock = @ptrCast(*Mock, state);
    if (m.pos >= m.resp.len) return 0;
    if (buf.len == 0) return 0;
    var take: usize = m.resp.len - m.pos;
    if (take > 64) take = 64;
    if (take > buf.len) take = buf.len;
    var i: usize = 0;
    while (i < take) : (i += 1) buf[i] = m.resp[m.pos + i];
    m.pos += take;
    return take;
}

fn mockWrite(state: *void, data: []const u8) !usize {
    const m: *Mock = @ptrCast(*Mock, state);
    var i: usize = 0;
    while (i < data.len and m.req_len < m.req.len) : (i += 1) {
        m.req[m.req_len] = data[i];
        m.req_len += 1;
    }
    return data.len;
}

fn mockClose(state: *void) void {
    const m: *Mock = @ptrCast(*Mock, state);
    m.closed = true;
}

fn mockOpen(state: *void, url: []const u8) fetch.OpenError!http.HttpTransport {
    _ = state;
    if (g_resp_next >= g_resp_count) return error.Transport;
    const m: *Mock = &g_mocks[g_resp_next];
    m.resp = g_responses[g_resp_next];
    m.pos = 0;
    m.req_len = 0;
    m.url_len = copyInto(m.url[0..], url);
    m.closed = false;
    g_resp_next += 1;
    return http.HttpTransport{
        .state = @ptrCast(*void, m),
        .read_fn = mockRead,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };
}

fn initFactory() void {
    g_factory = fetch.TransportFactory{
        .state = @ptrCast(*void, &g_dummy),
        .open_fn = mockOpen,
    };
}

fn mkClient(ar: *arena_mod.Arena, contact: []const u8) fetch.Client {
    return fetch.Client{ .arena = ar, .factory = &g_factory, .contact = contact };
}

fn reqAt(i: usize) []const u8 {
    return g_mocks[i].req[0..g_mocks[i].req_len];
}

fn urlAt(i: usize) []const u8 {
    return g_mocks[i].url[0..g_mocks[i].url_len];
}

fn appendDec(b: *std.buf.Buf, v0: usize) void {
    var tmp: [20]u8 = undefined;
    var n: usize = 0;
    var v = v0;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (v > 0) : (v = v / 10) {
            tmp[n] = @intCast(u8, (v % 10) + 48);
            n += 1;
        }
    }
    var i: usize = 0;
    while (i < n) : (i += 1) std.buf.appendByte(b, tmp[n - 1 - i]) catch {};
}

fn makeRespFull(status: u16, body: []const u8, last_modified: []const u8,
    content_type: []const u8, cl_override: i64) []const u8 {
    var b = std.buf.init(&g_resp_arena);
    std.buf.append(&b, "HTTP/1.1 ") catch return "";
    appendDec(&b, @intCast(usize, status));
    std.buf.append(&b, " OK\r\nContent-Length: ") catch return "";
    if (cl_override >= 0) {
        appendDec(&b, @intCast(usize, cl_override));
    } else {
        appendDec(&b, body.len);
    }
    std.buf.append(&b, "\r\n") catch return "";
    if (content_type.len > 0) {
        std.buf.append(&b, "Content-Type: ") catch return "";
        std.buf.append(&b, content_type) catch return "";
        std.buf.append(&b, "\r\n") catch return "";
    }
    if (last_modified.len > 0) {
        std.buf.append(&b, "Last-Modified: ") catch return "";
        std.buf.append(&b, last_modified) catch return "";
        std.buf.append(&b, "\r\n") catch return "";
    }
    std.buf.append(&b, "\r\n") catch return "";
    std.buf.append(&b, body) catch return "";
    return std.buf.slice(&b);
}

fn makeResp(status: u16, body: []const u8, last_modified: []const u8) []const u8 {
    return makeRespFull(status, body, last_modified, "", -1);
}

fn makeImageResp(body: []const u8, content_type: []const u8) []const u8 {
    return makeRespFull(200, body, "", content_type, -1);
}

fn newList(ar: *arena_mod.Arena) fetch.FetchList {
    return fetch.initList(ar, fetch.MAX_ITEMS) catch fetch.FetchList{
        .items = @intToPtr([*]fetch.FetchItem, 0),
        .len = 0,
        .cap = 0,
    };
}

fn makeCfg(cfg: *cache.Config) void {
    cache.defaultConfig(cfg);
    cache.parseConfig("source=static\nmanifest_url=https://m/x.json\nkeep=5\nhttp_contact=ops@example.com\n", cfg);
}

fn cleanManifest(dir: []const u8) void {
    var pb: [cache.MAX_PATH]u8 = undefined;
    if (cache.manifestPath(dir, pb[0..])) |p| file_mod.remove(p) catch {};
}

fn slotPathOf(dir: []const u8, name: []const u8, out: []u8) ?[]const u8 {
    return cache.slotPath(dir, name, out);
}

fn fileEq(dir: []const u8, name: []const u8, want: []const u8) bool {
    var pb: [cache.MAX_PATH]u8 = undefined;
    const p = slotPathOf(dir, name, pb[0..]) orelse return false;
    var tmp: [4096]u8 = undefined;
    var ar = arena_mod.init(tmp[0..]);
    const data = file_mod.readAll(&ar, p) catch return false;
    return eq(data, want);
}

fn writeSlot(dir: []const u8, name: []const u8, data: []const u8) bool {
    var pb: [cache.MAX_PATH]u8 = undefined;
    const p = slotPathOf(dir, name, pb[0..]) orelse return false;
    file_mod.writeAll(p, data) catch return false;
    return true;
}

fn fileExists(dir: []const u8, name: []const u8) bool {
    var pb: [cache.MAX_PATH]u8 = undefined;
    const p = slotPathOf(dir, name, pb[0..]) orelse return false;
    return file_mod.exists(p);
}

fn makeDir(path: []const u8) bool {
    var buf: [cache.MAX_PATH + 1]u8 = undefined;
    if (path.len >= buf.len) return false;
    var i: usize = 0;
    while (i < path.len) : (i += 1) buf[i] = path[i];
    buf[path.len] = 0;
    return mkdir(@ptrCast([*]const u8, &buf[0]), 493) == 0;
}

fn removeDir(path: []const u8) bool {
    var buf: [cache.MAX_PATH + 1]u8 = undefined;
    if (path.len >= buf.len) return false;
    var i: usize = 0;
    while (i < path.len) : (i += 1) buf[i] = path[i];
    buf[path.len] = 0;
    return rmdir(@ptrCast([*]const u8, &buf[0])) == 0;
}

fn testConfig() void {
    var cfg: cache.Config = undefined;
    cache.defaultConfig(&cfg);
    ck("cfg_default_source", cache.sourceValue(&cfg) == .static);
    ck("cfg_default_api_key", eq(cache.apiKeySlice(&cfg), "DEMO_KEY"));
    ck("cfg_default_contact_empty", cache.httpContactSlice(&cfg).len == 0);

    cache.parseConfig("source=nasa\napi_key=KEY123\nhttp_contact=ops@example.com\n", &cfg);
    ck("cfg_source_nasa", cache.sourceValue(&cfg) == .nasa);
    ck("cfg_api_key_value", eq(cache.apiKeySlice(&cfg), "KEY123"));
    ck("cfg_contact_value", eq(cache.httpContactSlice(&cfg), "ops@example.com"));

    cache.defaultConfig(&cfg);
    cache.parseConfig("source=wikimedia\n", &cfg);
    ck("cfg_source_wikimedia", cache.sourceValue(&cfg) == .wikimedia);

    cache.defaultConfig(&cfg);
    cache.parseConfig("source=custom\n", &cfg);
    ck("cfg_source_custom", cache.sourceValue(&cfg) == .custom);

    cache.defaultConfig(&cfg);
    cache.parseConfig("source=bogus\n", &cfg);
    ck("cfg_source_invalid_static", cache.sourceValue(&cfg) == .static);
}

fn testStaticParsers(ar: *arena_mod.Arena) void {
    arena_mod.reset(ar);
    var list = newList(ar);
    const stat = "{\"images\":[{\"id\":\"a\",\"url\":\"https://x/a.png\",\"title\":\"A\",\"credit\":\"C\",\"width\":800,\"height\":600,\"bytes\":1234,\"mime\":\"image/png\",\"unknown\":{\"k\":1}},{\"id\":\"b\",\"url\":\"https://x/b.jpg\"}],\"extra\":[1,2]}";
    fetch.parseStatic(ar, stat, &list) catch {
        list.len = 0;
    };
    ck("static_len2", list.len == 2);
    if (list.len == 2) {
        const i0 = list.items[0];
        const i1 = list.items[1];
        ck("static_first_id", eq(i0.id[0..i0.id_len], "a"));
        ck("static_first_url", eq(i0.url[0..i0.url_len], "https://x/a.png"));
        ck("static_first_title", eq(i0.title[0..i0.title_len], "A"));
        ck("static_first_credit", eq(i0.credit[0..i0.credit_len], "C"));
        ck("static_first_width", i0.width == 800 and i0.height == 600);
        ck("static_first_bytes", i0.bytes == 1234);
        ck("static_first_mime", i0.mime == fetch.Mime.png);
        ck("static_second_defaults", i1.width == 0 and i1.height == 0 and i1.bytes == 0 and i1.mime == fetch.Mime.unknown);
        ck("static_second_optional", eq(i1.id[0..i1.id_len], "b") and i1.title_len == 0 and i1.credit_len == 0);
    } else {
        ck("static_first_id", false);
        ck("static_first_url", false);
        ck("static_first_title", false);
        ck("static_first_credit", false);
        ck("static_first_width", false);
        ck("static_first_bytes", false);
        ck("static_first_mime", false);
        ck("static_second_defaults", false);
        ck("static_second_optional", false);
    }

    arena_mod.reset(ar);
    list = newList(ar);
    fetch.parseManifest(ar, .custom, stat, &list) catch {
        list.len = 0;
    };
    ck("custom_static_schema", list.len == 2);

    arena_mod.reset(ar);
    list = newList(ar);
    const bad_mime = "{\"images\":[{\"id\":\"a\",\"url\":\"https://x/a.svg\",\"mime\":\"image/svg+xml\"}]}";
    fetch.parseStatic(ar, bad_mime, &list) catch {
        list.len = 0;
    };
    ck("static_bad_mime_marked", list.len == 1 and list.items[0].mime == fetch.Mime.unsupported);

    arena_mod.reset(ar);
    list = newList(ar);
    var missing_url = false;
    fetch.parseStatic(ar, "{\"images\":[{\"id\":\"a\"}]}", &list) catch {
        missing_url = true;
    };
    ck("missing_url_rejected", missing_url);

    arena_mod.reset(ar);
    list = newList(ar);
    var missing_id = false;
    fetch.parseStatic(ar, "{\"images\":[{\"url\":\"https://x/a.png\"}]}", &list) catch {
        missing_id = true;
    };
    ck("missing_id_rejected", missing_id);

    arena_mod.reset(ar);
    list = newList(ar);
    var truncated = false;
    fetch.parseStatic(ar, "{\"images\":[{\"id\":\"a\",\"url\":\"https://x/a", &list) catch {
        truncated = true;
    };
    ck("truncated_rejected", truncated);
}

fn nasaNow() i64 {
    return time_mod.systemTimeToUnix(time_mod.SystemTime{
        .year = 2026,
        .month = 12,
        .day = 6,
        .hour = 0,
        .minute = 0,
        .second = 0,
        .millis = 0,
    }) catch 0;
}

fn testNasa(ar: *arena_mod.Arena) void {
    var cfg: cache.Config = undefined;
    const now = nasaNow();
    cache.defaultConfig(&cfg);
    cache.parseConfig("source=nasa\napi_key=ABC\nhttp_contact=ops@example.com\n", &cfg);
    arena_mod.reset(ar);
    const nasa = fetch.buildUrl(ar, &cfg, now) catch "";
    ck("url_nasa_count_thumbs", eq(nasa, "https://api.nasa.gov/planetary/apod?api_key=ABC&count=5&thumbs=true"));

    arena_mod.reset(ar);
    var list = newList(ar);
    const apod = "{\"date\":\"2026-12-06\",\"url\":\"https://x/std.jpg\",\"hdurl\":\"https://x/hd.jpg\",\"title\":\"T\",\"copyright\":\"C\",\"media_type\":\"image\"}";
    fetch.parseNasa(ar, apod, &list) catch {
        list.len = 0;
    };
    ck("nasa_len1", list.len == 1);
    if (list.len == 1) {
        const it = list.items[0];
        ck("nasa_id_date", eq(it.id[0..it.id_len], "2026-12-06"));
        ck("nasa_never_hdurl", eq(it.url[0..it.url_len], "https://x/std.jpg"));
        ck("nasa_title", eq(it.title[0..it.title_len], "T"));
        ck("nasa_credit", eq(it.credit[0..it.credit_len], "C"));
        ck("nasa_mime_from_url", it.mime == fetch.Mime.jpeg);
        ck("nasa_metadata_url_only", it.width == 0 and it.height == 0 and it.bytes == 0);
    } else {
        ck("nasa_id_date", false);
        ck("nasa_never_hdurl", false);
        ck("nasa_title", false);
        ck("nasa_credit", false);
        ck("nasa_mime_from_url", false);
        ck("nasa_metadata_url_only", false);
    }

    arena_mod.reset(ar);
    list = newList(ar);
    const arr = "[{\"date\":\"2026-12-01\",\"url\":\"https://x/1.jpg\",\"title\":\"A\",\"media_type\":\"image\"},{\"date\":\"2026-12-02\",\"url\":\"https://x/2.jpg\",\"title\":\"B\",\"media_type\":\"image\"},{\"date\":\"2026-12-03\",\"url\":\"https://x/3.png\",\"title\":\"C\",\"media_type\":\"image\"},{\"date\":\"2026-12-04\",\"url\":\"https://x/4.jpg\",\"title\":\"D\",\"media_type\":\"image\"},{\"date\":\"2026-12-05\",\"url\":\"https://x/5.jpg\",\"title\":\"E\",\"media_type\":\"image\"}]";
    fetch.parseNasa(ar, arr, &list) catch {
        list.len = 0;
    };
    ck("nasa_array_five", list.len == 5);
    ck("nasa_array_first", list.len == 5 and eq(list.items[0].id[0..list.items[0].id_len], "2026-12-01"));
    ck("nasa_array_last_png", list.len == 5 and list.items[4].mime == fetch.Mime.jpeg);

    arena_mod.reset(ar);
    list = newList(ar);
    const mixed = "[{\"date\":\"2026-12-01\",\"url\":\"https://x/1.jpg\",\"media_type\":\"image\"},{\"date\":\"2026-12-02\",\"url\":\"https://x/2.mp4\",\"media_type\":\"video\"},{\"date\":\"2026-12-03\",\"url\":\"https://x/3.png\",\"media_type\":\"image\"}]";
    fetch.parseNasa(ar, mixed, &list) catch {
        list.len = 0;
    };
    ck("nasa_array_skips_video", list.len == 2);

    arena_mod.reset(ar);
    list = newList(ar);
    const null_cr = "{\"date\":\"2026-12-06\",\"url\":\"https://x/a.jpg\",\"title\":\"T\",\"copyright\":null,\"media_type\":\"image\"}";
    fetch.parseNasa(ar, null_cr, &list) catch {
        list.len = 0;
    };
    ck("nasa_null_credit", list.len == 1 and list.items[0].credit_len == 0);
}

fn testWikimedia(ar: *arena_mod.Arena) void {
    ck("snap_0", fetch.snapBucket(0) == 320);
    ck("snap_320", fetch.snapBucket(320) == 320);
    ck("snap_321", fetch.snapBucket(321) == 640);
    ck("snap_500", fetch.snapBucket(500) == 640);
    ck("snap_700", fetch.snapBucket(700) == 800);
    ck("snap_900", fetch.snapBucket(900) == 1024);
    ck("snap_1100", fetch.snapBucket(1100) == 1280);
    ck("snap_2000", fetch.snapBucket(2000) == 2560);
    ck("snap_cap", fetch.snapBucket(9999) == 2560);
    ck("buckets_exact", fetch.WIKI_BUCKETS[0] == 320 and fetch.WIKI_BUCKETS[1] == 640 and
        fetch.WIKI_BUCKETS[2] == 800 and fetch.WIKI_BUCKETS[3] == 1024 and
        fetch.WIKI_BUCKETS[4] == 1280 and fetch.WIKI_BUCKETS[5] == 2560);

    var cfg: cache.Config = undefined;
    const now = nasaNow();
    cache.defaultConfig(&cfg);
    cache.parseConfig("source=wikimedia\nhttp_contact=ops@example.com\n", &cfg);
    ck("wikimedia_supported_with_contact", fetch.supported(&cfg, now));
    cache.defaultConfig(&cfg);
    cache.parseConfig("source=wikimedia\n", &cfg);
    ck("wikimedia_requires_contact", !fetch.supported(&cfg, now));

    cache.defaultConfig(&cfg);
    cache.parseConfig("source=wikimedia\nhttp_contact=ops@example.com\n", &cfg);
    arena_mod.reset(ar);
    const wm = fetch.buildUrl(ar, &cfg, now) catch "";
    ck("url_wikimedia_date", eq(wm, "https://api.wikimedia.org/feed/v1/wikipedia/en/featured/2026/12/06"));

    arena_mod.reset(ar);
    resetMock();
    const feed = "{\"image\":{\"title\":\"File:Moon.jpg\",\"thumbnail\":{\"source\":\"https://x/thumb.jpg\"},\"image\":{\"source\":\"https://x/full.jpg\"}}}";
    addResponse(makeRespFull(200, feed, "", "application/json", -1));
    var st: fetch.FetchState = undefined;
    fetch.initState(&st);
    var client = mkClient(ar, "ops@example.com");
    const body = fetch.wikimediaFeatured(&client, &cfg, &st, now) catch "";
    ck("wikimedia_featured_body", body.len > 0);
    ck("wikimedia_featured_url", hasBytes(urlAt(0), "/featured/2026/12/06"));
    ck("wikimedia_featured_ua", hasBytes(reqAt(0), "User-Agent: Z98Wall/1.0 (ops@example.com)"));

    arena_mod.reset(ar);
    resetMock();
    const info = "{\"batchcomplete\":\"\",\"query\":{\"pages\":{\"42\":{\"pageid\":42,\"title\":\"File:Moon.jpg\",\"imageinfo\":[{\"size\":12345,\"width\":2000,\"height\":1000,\"url\":\"https://x/full.jpg\",\"thumburl\":\"https://x/thumb.jpg\",\"thumbwidth\":1024,\"thumbheight\":512,\"mime\":\"image/jpeg\"}]}}}}";
    addResponse(makeRespFull(200, info, "", "application/json", -1));
    client = mkClient(ar, "ops@example.com");
    const item = fetch.wikimediaImageInfo(&client, &cfg, "File:Moon.jpg", 500) catch fetch.FetchItem{
        .id = undefined,
        .id_len = 0,
        .url = undefined,
        .url_len = 0,
        .title = undefined,
        .title_len = 0,
        .credit = undefined,
        .credit_len = 0,
        .width = 0,
        .height = 0,
        .bytes = 0,
        .mime = fetch.Mime.unknown,
        .source = .wikimedia,
    };
    ck("wikimedia_imageinfo_url", eq(item.url[0..item.url_len], "https://x/thumb.jpg"));
    ck("wikimedia_imageinfo_id", eq(item.id[0..item.id_len], "File:Moon.jpg"));
    ck("wikimedia_imageinfo_dim", item.width == 1024 and item.height == 512);
    ck("wikimedia_imageinfo_bytes", item.bytes == 0);
    ck("wikimedia_imageinfo_mime", item.mime == fetch.Mime.jpeg);
    ck("wikimedia_imageinfo_request", hasBytes(urlAt(0), "iiprop=url|size|mime") and
        hasBytes(urlAt(0), "iiurlwidth=640"));
}

fn testDownload(ar: *arena_mod.Arena, dir: []const u8) void {
    var i: usize = 0;
    while (i < BIG_BYTES) : (i += 1) g_big_body[i] = @intCast(u8, (i * 7) & 0xFF);

    var pbuf: [cache.MAX_PATH]u8 = undefined;
    const path = cache.join(dir, "DLTEST.BIN", pbuf[0..]) orelse pbuf[0..0];
    file_mod.remove(path) catch {};

    arena_mod.reset(ar);
    resetMock();
    addResponse(makeImageResp(g_big_body[0..BIG_BYTES], "image/jpeg"));
    var client = mkClient(ar, "ops@example.com");
    var out_bytes: u32 = 0;
    var out_mime: fetch.Mime = fetch.Mime.unknown;
    var ok = true;
    fetch.downloadToFile(&client, "https://x/a.jpg", path, g_dl_buf[0..], &out_bytes, &out_mime) catch {
        ok = false;
    };
    ck("download_ok", ok);
    ck("download_bytes", out_bytes == BIG_BYTES);
    ck("download_mime", out_mime == fetch.Mime.jpeg);
    ck("download_ua_contact", hasBytes(reqAt(0), "User-Agent: Z98Wall/1.0 (ops@example.com)"));
    ck("download_accept", hasBytes(reqAt(0), "Accept: image/jpeg,image/png"));

    var rar = arena_mod.init(g_read_buf[0..]);
    const data = file_mod.readAll(&rar, path) catch "";
    ck("download_exact_file", data.len == BIG_BYTES and eq(data, g_big_body[0..BIG_BYTES]));

    file_mod.remove(path) catch {};
    arena_mod.reset(ar);
    resetMock();
    addResponse(makeRespFull(200, "ABCD", "", "image/jpeg", 10000001));
    client = mkClient(ar, "ops@example.com");
    var cap_fail = false;
    fetch.downloadToFile(&client, "https://x/a.jpg", path, g_dl_buf[0..], &out_bytes, &out_mime) catch {
        cap_fail = true;
    };
    ck("download_cl_rejected", cap_fail);
    ck("download_cl_no_file", !file_mod.exists(path));

    arena_mod.reset(ar);
    resetMock();
    addResponse(makeImageResp("AB", "image/png"));
    client = mkClient(ar, "ops@example.com");
    var zero_fail = false;
    fetch.downloadToFile(&client, "https://x/a.png", path, g_dl_buf[0..0], &out_bytes, &out_mime) catch {
        zero_fail = true;
    };
    ck("download_zero_buffer_rejected", zero_fail);
}

fn testHttp(ar: *arena_mod.Arena, dir: []const u8) void {
    var cfg: cache.Config = undefined;
    makeCfg(&cfg);
    const now = nasaNow();
    var client = mkClient(ar, "ops@example.com");

    arena_mod.reset(ar);
    resetMock();
    addResponse(makeResp(304, "", ""));
    var st: fetch.FetchState = undefined;
    fetch.initState(&st);
    const ims: []const u8 = "Wed, 06 Dec 2026 00:00:00 GMT";
    var li: usize = 0;
    while (li < ims.len) : (li += 1) st.last_modified[li] = ims[li];
    st.last_modified_len = ims.len;
    var body: []const u8 = "";
    const mf = fetch.fetchManifest(&client, &cfg, &st, now, &body) catch fetch.ManifestFetch.fetched;
    ck("http_304", mf == .not_modified);
    ck("http_ims_header", hasBytes(reqAt(0), "If-Modified-Since: Wed, 06 Dec 2026 00:00:00 GMT"));
    ck("http_user_agent_contact", hasBytes(reqAt(0), "User-Agent: Z98Wall/1.0 (ops@example.com)"));

    cleanManifest(dir);
    arena_mod.reset(ar);
    resetMock();
    const man5 = "{\"images\":[{\"id\":\"u0\",\"url\":\"https://x/0.png\",\"title\":\"T0\",\"credit\":\"C0\",\"width\":800,\"height\":600,\"bytes\":100,\"mime\":\"image/png\"},{\"id\":\"u1\",\"url\":\"https://x/1.png\",\"title\":\"T1\",\"width\":800,\"height\":600,\"bytes\":100,\"mime\":\"image/png\"},{\"id\":\"u2\",\"url\":\"https://x/2.png\",\"title\":\"T2\",\"width\":800,\"height\":600,\"bytes\":100,\"mime\":\"image/png\"},{\"id\":\"u3\",\"url\":\"https://x/3.png\",\"title\":\"T3\",\"width\":800,\"height\":600,\"bytes\":100,\"mime\":\"image/png\"},{\"id\":\"u4\",\"url\":\"https://x/4.png\",\"title\":\"T4\",\"width\":800,\"height\":600,\"bytes\":100,\"mime\":\"image/png\"},{\"id\":\"u0\",\"url\":\"https://x/dup.png\",\"title\":\"DUP\",\"width\":800,\"height\":600,\"bytes\":100,\"mime\":\"image/png\"}]}";
    addResponse(makeRespFull(200, man5, "", "application/json", -1));
    addResponse(makeImageResp("IMG0DATA", "image/png"));
    addResponse(makeImageResp("IMG1DATA", "image/png"));
    addResponse(makeImageResp("IMG2DATA", "image/png"));
    addResponse(makeImageResp("IMG3DATA", "image/png"));
    addResponse(makeImageResp("IMG4DATA", "image/png"));
    client = mkClient(ar, "ops@example.com");
    var st2: fetch.FetchState = undefined;
    fetch.initState(&st2);
    var list = newList(ar);
    const out = fetch.fetchOnce(ar, &g_factory, &cfg, dir, &st2, now, g_dl_buf[0..], &list);
    ck("fetch_five_status", out.status == fetch.FetchStatus.updated);
    ck("fetch_five_filled", out.filled == 5);
    ck("fetch_five_slot_newest", out.slot == 4);
    ck("fetch_five_dedup_gets", g_resp_next == 6);
    var m: cache.Manifest = undefined;
    const loaded = cache.loadManifest(dir, 5, &m);
    ck("fetch_five_manifest", loaded);
    if (loaded) {
        var used: usize = 0;
        var k: u32 = 0;
        while (k < 5) : (k += 1) {
            if (cache.slotUsed(&m, k)) used += 1;
        }
        ck("fetch_five_used", used == 5);
        ck("fetch_five_dup_absent", cache.findId(&m, "u0") != null);
        if (cache.findId(&m, "u0")) |idx| {
            ck("fetch_five_meta_width", cache.slotWidth(&m, idx) == 800);
            ck("fetch_five_meta_height", cache.slotHeight(&m, idx) == 600);
            ck("fetch_five_meta_bytes", cache.slotBytes(&m, idx) == 100);
            ck("fetch_five_meta_mime", cache.slotMime(&m, idx) == @intCast(u8, fetch.Mime.png));
            ck("fetch_five_file", fileEq(dir, cache.slotFile(&m, idx), "IMG0DATA"));
        } else {
            ck("fetch_five_meta_width", false);
            ck("fetch_five_meta_height", false);
            ck("fetch_five_meta_bytes", false);
            ck("fetch_five_meta_mime", false);
            ck("fetch_five_file", false);
        }
    } else {
        ck("fetch_five_used", false);
        ck("fetch_five_dup_absent", false);
        ck("fetch_five_meta_width", false);
        ck("fetch_five_meta_height", false);
        ck("fetch_five_meta_bytes", false);
        ck("fetch_five_meta_mime", false);
        ck("fetch_five_file", false);
    }

    cleanManifest(dir);
    arena_mod.reset(ar);
    resetMock();
    const gated = "{\"images\":[{\"id\":\"b0\",\"url\":\"https://x/a.svg\",\"mime\":\"image/svg+xml\"},{\"id\":\"b1\",\"url\":\"https://x/b.png\",\"bytes\":10000001,\"mime\":\"image/png\"},{\"id\":\"b2\",\"url\":\"https://x/c.png\",\"width\":3000,\"height\":3000,\"mime\":\"image/png\"},{\"id\":\"g0\",\"url\":\"https://x/g.png\",\"width\":800,\"height\":600,\"bytes\":100,\"mime\":\"image/png\"}]}";
    addResponse(makeRespFull(200, gated, "", "application/json", -1));
    addResponse(makeImageResp("GOOD", "image/png"));
    client = mkClient(ar, "ops@example.com");
    var st3: fetch.FetchState = undefined;
    fetch.initState(&st3);
    list = newList(ar);
    const outg = fetch.fetchOnce(ar, &g_factory, &cfg, dir, &st3, now, g_dl_buf[0..], &list);
    ck("gate_filled_one", outg.status == fetch.FetchStatus.updated and outg.filled == 1);
    ck("gate_no_extra_get", g_resp_next == 2);
    var mg: cache.Manifest = undefined;
    const lg = cache.loadManifest(dir, 5, &mg);
    ck("gate_good_present", lg and cache.findId(&mg, "g0") != null);
    ck("gate_bad_mime_absent", lg and cache.findId(&mg, "b0") == null);
    ck("gate_over_bytes_absent", lg and cache.findId(&mg, "b1") == null);
    ck("gate_over_pixels_absent", lg and cache.findId(&mg, "b2") == null);

    cleanManifest(dir);
    var mm: cache.Manifest = undefined;
    cache.emptyManifest(5, &mm);
    _ = cache.addSlotMeta(&mm, "dup", "IMG001.PNG", state_mod.crc32("OLD"), "D", "Z", 800, 600, 100, @intCast(u8, fetch.Mime.png));
    _ = cache.saveManifest(dir, &mm);
    _ = writeSlot(dir, "IMG001.PNG", "OLD");
    arena_mod.reset(ar);
    resetMock();
    addResponse(makeRespFull(200, "{\"images\":[{\"id\":\"dup\",\"url\":\"https://x/b.png\",\"width\":800,\"height\":600,\"bytes\":100,\"mime\":\"image/png\"}]}", "", "application/json", -1));
    client = mkClient(ar, "ops@example.com");
    var st4: fetch.FetchState = undefined;
    fetch.initState(&st4);
    list = newList(ar);
    const outd = fetch.fetchOnce(ar, &g_factory, &cfg, dir, &st4, now, g_dl_buf[0..], &list);
    ck("fetch_existing_dup_keep", outd.status == fetch.FetchStatus.keep and outd.filled == 0);
    ck("fetch_existing_dup_no_get", g_resp_next == 1);

    cleanManifest(dir);
    arena_mod.reset(ar);
    resetMock();
    addResponse(makeResp(304, "", ""));
    client = mkClient(ar, "ops@example.com");
    var st5: fetch.FetchState = undefined;
    fetch.initState(&st5);
    list = newList(ar);
    const out5 = fetch.fetchOnce(ar, &g_factory, &cfg, dir, &st5, now, g_dl_buf[0..], &list);
    ck("fetch_304_outcome", out5.status == fetch.FetchStatus.not_modified and out5.filled == 0);

    cleanManifest(dir);
    arena_mod.reset(ar);
    resetMock();
    addResponse(makeRespFull(200, "{\"images\":[]}", "", "application/json", -1));
    client = mkClient(ar, "ops@example.com");
    var st6: fetch.FetchState = undefined;
    fetch.initState(&st6);
    list = newList(ar);
    const out6 = fetch.fetchOnce(ar, &g_factory, &cfg, dir, &st6, now, g_dl_buf[0..], &list);
    ck("fetch_empty_keep", out6.status == fetch.FetchStatus.keep);

    cleanManifest(dir);
    arena_mod.reset(ar);
    resetMock();
    addResponse(makeRespFull(200, "{\"images\":[{\"id\":\"t\",\"url\":\"https://x/a", "", "application/json", -1));
    client = mkClient(ar, "ops@example.com");
    var st7: fetch.FetchState = undefined;
    fetch.initState(&st7);
    list = newList(ar);
    const out7 = fetch.fetchOnce(ar, &g_factory, &cfg, dir, &st7, now, g_dl_buf[0..], &list);
    ck("fetch_truncated_error", out7.status == fetch.FetchStatus.err);
    ck("fetch_truncated_backoff", st7.backoff.failures == 1);
}

fn testFetchEviction(ar: *arena_mod.Arena, dir: []const u8) void {
    var cfg: cache.Config = undefined;
    cache.defaultConfig(&cfg);
    cache.parseConfig("source=static\nmanifest_url=https://m/x.json\nkeep=2\nhttp_contact=ops@example.com\n", &cfg);
    const now = nasaNow();

    cleanManifest(dir);
    var mm: cache.Manifest = undefined;
    cache.emptyManifest(2, &mm);
    _ = cache.addSlotMeta(&mm, "old-a", "IMG000.PNG", state_mod.crc32("AAAA"), "A", "C", 100, 100, 4, @intCast(u8, fetch.Mime.png));
    _ = cache.addSlotMeta(&mm, "old-b", "IMG001.PNG", state_mod.crc32("BBBB"), "B", "C", 100, 100, 4, @intCast(u8, fetch.Mime.png));
    ck("evict_seed_manifest", cache.saveManifest(dir, &mm));
    ck("evict_seed_a", writeSlot(dir, "IMG000.PNG", "AAAA"));
    ck("evict_seed_b", writeSlot(dir, "IMG001.PNG", "BBBB"));

    arena_mod.reset(ar);
    resetMock();
    addResponse(makeRespFull(200, "{\"images\":[{\"id\":\"new-c\",\"url\":\"https://x/new.jpg\",\"title\":\"New\",\"credit\":\"C2\",\"width\":640,\"height\":480,\"bytes\":7,\"mime\":\"image/jpeg\"}]}", "", "application/json", -1));
    addResponse(makeImageResp("NEWDATA", "image/jpeg"));
    var st: fetch.FetchState = undefined;
    fetch.initState(&st);
    var list = newList(ar);
    const out = fetch.fetchOnce(ar, &g_factory, &cfg, dir, &st, now, g_dl_buf[0..], &list);
    ck("evict_updated", out.status == fetch.FetchStatus.updated and out.filled == 1);
    ck("evict_slot_oldest", out.slot == 0);
    ck("evict_two_gets", g_resp_next == 2);
    var lm: cache.Manifest = undefined;
    const loaded = cache.loadManifest(dir, 2, &lm);
    ck("evict_manifest", loaded);
    if (loaded) {
        ck("evict_old_gone", cache.findId(&lm, "old-a") == null);
        ck("evict_keep_present", cache.findId(&lm, "old-b") != null);
        if (cache.findId(&lm, "new-c")) |idx| {
            ck("evict_new_idx", idx == 0);
            ck("evict_new_file", eq(cache.slotFile(&lm, idx), "IMG000.JPG"));
            ck("evict_new_fetched", cache.slotFetched(&lm, idx) == 3);
            ck("evict_new_width", cache.slotWidth(&lm, idx) == 640);
            ck("evict_new_height", cache.slotHeight(&lm, idx) == 480);
            ck("evict_new_bytes", cache.slotBytes(&lm, idx) == 7);
            ck("evict_new_mime", cache.slotMime(&lm, idx) == @intCast(u8, fetch.Mime.jpeg));
        } else {
            ck("evict_new_idx", false);
            ck("evict_new_file", false);
            ck("evict_new_fetched", false);
            ck("evict_new_width", false);
            ck("evict_new_height", false);
            ck("evict_new_bytes", false);
            ck("evict_new_mime", false);
        }
    } else {
        ck("evict_old_gone", false);
        ck("evict_keep_present", false);
        ck("evict_new_idx", false);
        ck("evict_new_file", false);
        ck("evict_new_fetched", false);
        ck("evict_new_width", false);
        ck("evict_new_height", false);
        ck("evict_new_bytes", false);
        ck("evict_new_mime", false);
    }
    ck("evict_new_file_data", fileEq(dir, "IMG000.JPG", "NEWDATA"));
    ck("evict_old_file_removed", !fileExists(dir, "IMG000.PNG"));
    ck("evict_keep_file_intact", fileEq(dir, "IMG001.PNG", "BBBB"));

    arena_mod.reset(ar);
    resetMock();
    addResponse(makeRespFull(200, "{\"images\":[{\"id\":\"old-b\",\"url\":\"https://x/dup.jpg\",\"width\":640,\"height\":480,\"bytes\":7,\"mime\":\"image/jpeg\"}]}", "", "application/json", -1));
    var st2: fetch.FetchState = undefined;
    fetch.initState(&st2);
    list = newList(ar);
    const outd = fetch.fetchOnce(ar, &g_factory, &cfg, dir, &st2, now, g_dl_buf[0..], &list);
    ck("evict_dup_keep", outd.status == fetch.FetchStatus.keep and outd.filled == 0);
    ck("evict_dup_no_get", g_resp_next == 1);
    var md: cache.Manifest = undefined;
    const ld = cache.loadManifest(dir, 2, &md);
    ck("evict_dup_old_intact", ld and cache.findId(&md, "old-b") != null and
        fileEq(dir, "IMG001.PNG", "BBBB"));

    arena_mod.reset(ar);
    resetMock();
    addResponse(makeRespFull(200, "{\"images\":[{\"id\":\"fail-d\",\"url\":\"https://x/fail.jpg\",\"width\":640,\"height\":480,\"bytes\":7,\"mime\":\"image/jpeg\"}]}", "", "application/json", -1));
    addResponse(makeRespFull(500, "NOPE", "", "image/jpeg", -1));
    var st3: fetch.FetchState = undefined;
    fetch.initState(&st3);
    list = newList(ar);
    const outf = fetch.fetchOnce(ar, &g_factory, &cfg, dir, &st3, now, g_dl_buf[0..], &list);
    ck("evict_fail_err", outf.status == fetch.FetchStatus.err and st3.backoff.failures == 1);
    var mf: cache.Manifest = undefined;
    const lf = cache.loadManifest(dir, 2, &mf);
    ck("evict_fail_manifest_intact", lf and cache.findId(&mf, "old-b") != null and
        cache.slotFetched(&mf, 1) == 2);
    ck("evict_fail_new_absent", lf and cache.findId(&mf, "fail-d") == null);
    ck("evict_fail_old_file_intact", fileEq(dir, "IMG001.PNG", "BBBB"));
    ck("evict_fail_no_new_file", !fileExists(dir, "IMG001.JPG"));

    cleanManifest(dir);
    var sm: cache.Manifest = undefined;
    cache.emptyManifest(2, &sm);
    _ = cache.addSlotMeta(&sm, "same-a", "IMG000.PNG", state_mod.crc32("OLDPNG"), "A", "C", 100, 100, 6, @intCast(u8, fetch.Mime.png));
    _ = cache.addSlotMeta(&sm, "same-b", "IMG001.PNG", state_mod.crc32("KEEPPNG"), "B", "C", 100, 100, 7, @intCast(u8, fetch.Mime.png));
    ck("same_ext_seed_manifest", cache.saveManifest(dir, &sm));
    ck("same_ext_seed_a", writeSlot(dir, "IMG000.PNG", "OLDPNG"));
    ck("same_ext_seed_b", writeSlot(dir, "IMG001.PNG", "KEEPPNG"));

    var tp_buf: [cache.MAX_PATH]u8 = undefined;
    const tp_path = cache.join(dir, "MANIFEST.tp", tp_buf[0..]) orelse tp_buf[0..0];
    _ = removeDir(tp_path);
    file_mod.remove(tp_path) catch {};
    ck("same_ext_fail_mkdir", makeDir(tp_path));

    arena_mod.reset(ar);
    resetMock();
    addResponse(makeRespFull(200, "{\"images\":[{\"id\":\"same-fail\",\"url\":\"https://x/fail.png\",\"title\":\"Fail\",\"credit\":\"C3\",\"width\":320,\"height\":240,\"bytes\":7,\"mime\":\"image/png\"}]}", "", "application/json", -1));
    addResponse(makeImageResp("FAILNEW", "image/png"));
    var fst: fetch.FetchState = undefined;
    fetch.initState(&fst);
    list = newList(ar);
    const fo = fetch.fetchOnce(ar, &g_factory, &cfg, dir, &fst, now, g_dl_buf[0..], &list);
    ck("same_ext_fail_err", fo.status == fetch.FetchStatus.err and fst.backoff.failures == 1);
    var fml: cache.Manifest = undefined;
    const fl = cache.loadManifest(dir, 2, &fml);
    ck("same_ext_fail_manifest_intact", fl and cache.findId(&fml, "same-a") != null and
        cache.slotFetched(&fml, 0) == 1 and cache.findId(&fml, "same-b") != null and
        cache.slotFetched(&fml, 1) == 2);
    ck("same_ext_fail_new_absent", fl and cache.findId(&fml, "same-fail") == null);
    ck("same_ext_fail_target_old_intact", fileEq(dir, "IMG000.PNG", "OLDPNG"));
    ck("same_ext_fail_keep_intact", fileEq(dir, "IMG001.PNG", "KEEPPNG"));
    ck("same_ext_fail_no_backup", !fileExists(dir, "IMG000.BAK") and
        !fileExists(dir, "IMG001.BAK"));
    _ = removeDir(tp_path);
    file_mod.remove(tp_path) catch {};

    arena_mod.reset(ar);
    resetMock();
    addResponse(makeRespFull(200, "{\"images\":[{\"id\":\"same-c\",\"url\":\"https://x/same.png\",\"title\":\"Same\",\"credit\":\"C3\",\"width\":320,\"height\":240,\"bytes\":6,\"mime\":\"image/png\"}]}", "", "application/json", -1));
    addResponse(makeImageResp("NEWPNG", "image/png"));
    var sst: fetch.FetchState = undefined;
    fetch.initState(&sst);
    list = newList(ar);
    const so = fetch.fetchOnce(ar, &g_factory, &cfg, dir, &sst, now, g_dl_buf[0..], &list);
    ck("same_ext_updated", so.status == fetch.FetchStatus.updated and so.filled == 1);
    ck("same_ext_slot_oldest", so.slot == 0);
    ck("same_ext_two_gets", g_resp_next == 2);
    var sml: cache.Manifest = undefined;
    const sl = cache.loadManifest(dir, 2, &sml);
    ck("same_ext_manifest", sl);
    if (sl) {
        ck("same_ext_old_gone", cache.findId(&sml, "same-a") == null);
        ck("same_ext_keep_present", cache.findId(&sml, "same-b") != null);
        if (cache.findId(&sml, "same-c")) |idx| {
            ck("same_ext_new_file", eq(cache.slotFile(&sml, idx), "IMG000.PNG"));
            ck("same_ext_new_fetched", cache.slotFetched(&sml, idx) == 3);
        } else {
            ck("same_ext_new_file", false);
            ck("same_ext_new_fetched", false);
        }
    } else {
        ck("same_ext_old_gone", false);
        ck("same_ext_keep_present", false);
        ck("same_ext_new_file", false);
        ck("same_ext_new_fetched", false);
    }
    ck("same_ext_new_data", fileEq(dir, "IMG000.PNG", "NEWPNG"));
    ck("same_ext_no_backup", !fileExists(dir, "IMG000.BAK"));
    ck("same_ext_keep_intact", fileEq(dir, "IMG001.PNG", "KEEPPNG"));
}

fn testWikimediaFetch(ar: *arena_mod.Arena, dir: []const u8) void {
    var cfg: cache.Config = undefined;
    const now = nasaNow();
    cache.defaultConfig(&cfg);
    cache.parseConfig("source=wikimedia\nkeep=5\nhttp_contact=ops@example.com\n", &cfg);

    cleanManifest(dir);
    arena_mod.reset(ar);
    resetMock();
    const feed = "{\"image\":{\"title\":\"File:Moon.jpg\",\"thumbnail\":{\"source\":\"https://x/thumb.jpg\"}}}";
    const info = "{\"query\":{\"pages\":{\"42\":{\"title\":\"File:Moon.jpg\",\"imageinfo\":[{\"size\":12345,\"width\":2000,\"height\":1000,\"url\":\"https://x/full.jpg\",\"thumburl\":\"https://x/thumb.jpg\",\"thumbwidth\":1024,\"thumbheight\":512,\"mime\":\"image/jpeg\"}]}}}}";
    addResponse(makeRespFull(200, feed, "", "application/json", -1));
    addResponse(makeRespFull(200, info, "", "application/json", -1));
    addResponse(makeImageResp("JPEGDATA", "image/jpeg"));
    var st: fetch.FetchState = undefined;
    fetch.initState(&st);
    var list = newList(ar);
    const out = fetch.fetchOnce(ar, &g_factory, &cfg, dir, &st, now, g_dl_buf[0..], &list);
    ck("wm_fetch_updated", out.status == fetch.FetchStatus.updated and out.filled == 1);
    ck("wm_fetch_three_requests", g_resp_next == 3);
    ck("wm_fetch_featured_first", hasBytes(urlAt(0), "/featured/2026/12/06"));
    ck("wm_fetch_imageinfo_second", hasBytes(urlAt(1), "iiprop=url|size|mime") and
        hasBytes(urlAt(1), "iiurlwidth=1024"));
    ck("wm_fetch_image_third", eq(urlAt(2), "https://x/thumb.jpg"));
    var m: cache.Manifest = undefined;
    const loaded = cache.loadManifest(dir, 5, &m);
    ck("wm_fetch_manifest", loaded);
    if (loaded) {
        if (cache.findId(&m, "File:Moon.jpg")) |idx| {
            ck("wm_fetch_meta_dim", cache.slotWidth(&m, idx) == 1024 and cache.slotHeight(&m, idx) == 512);
            ck("wm_fetch_meta_bytes", cache.slotBytes(&m, idx) == 8);
            ck("wm_fetch_meta_mime", cache.slotMime(&m, idx) == @intCast(u8, fetch.Mime.jpeg));
        } else {
            ck("wm_fetch_meta_dim", false);
            ck("wm_fetch_meta_bytes", false);
            ck("wm_fetch_meta_mime", false);
        }
    } else {
        ck("wm_fetch_meta_dim", false);
        ck("wm_fetch_meta_bytes", false);
        ck("wm_fetch_meta_mime", false);
    }

    // A featured image whose original file exceeds the 10,000,000 B download
    // cap must still fetch its small requested thumbnail, and the manifest
    // slot records the actual downloaded byte count, not the original size.
    cleanManifest(dir);
    arena_mod.reset(ar);
    resetMock();
    const bigfeed = "{\"image\":{\"title\":\"File:Big.jpg\",\"thumbnail\":{\"source\":\"https://x/bigthumb.jpg\"}}}";
    const biginfo = "{\"query\":{\"pages\":{\"7\":{\"title\":\"File:Big.jpg\",\"imageinfo\":[{\"size\":12000000,\"width\":4000,\"height\":3000,\"url\":\"https://x/bigfull.jpg\",\"thumburl\":\"https://x/bigthumb.jpg\",\"thumbwidth\":800,\"thumbheight\":600,\"mime\":\"image/jpeg\"}]}}}}";
    addResponse(makeRespFull(200, bigfeed, "", "application/json", -1));
    addResponse(makeRespFull(200, biginfo, "", "application/json", -1));
    addResponse(makeImageResp("SMALLTHUMB", "image/jpeg"));
    var bigst: fetch.FetchState = undefined;
    fetch.initState(&bigst);
    var biglist = newList(ar);
    const bigout = fetch.fetchOnce(ar, &g_factory, &cfg, dir, &bigst, now, g_dl_buf[0..], &biglist);
    ck("wm_big_original_thumb_updated", bigout.status == fetch.FetchStatus.updated and bigout.filled == 1);
    ck("wm_big_original_thumb_get", g_resp_next == 3 and eq(urlAt(2), "https://x/bigthumb.jpg"));
    var bigm: cache.Manifest = undefined;
    const bigloaded = cache.loadManifest(dir, 5, &bigm);
    ck("wm_big_original_thumb_manifest", bigloaded);
    if (bigloaded) {
        if (cache.findId(&bigm, "File:Big.jpg")) |idx| {
            ck("wm_big_original_thumb_bytes", cache.slotBytes(&bigm, idx) == 10);
            ck("wm_big_original_thumb_dim", cache.slotWidth(&bigm, idx) == 800 and cache.slotHeight(&bigm, idx) == 600);
        } else {
            ck("wm_big_original_thumb_bytes", false);
            ck("wm_big_original_thumb_dim", false);
        }
    } else {
        ck("wm_big_original_thumb_bytes", false);
        ck("wm_big_original_thumb_dim", false);
    }
}

fn testBackoff() void {
    ck("backoff_0", fetch.backoffDelay(0) == 0);
    ck("backoff_1h", fetch.backoffDelay(1) == 3600);
    ck("backoff_3h", fetch.backoffDelay(2) == 10800);
    ck("backoff_6h", fetch.backoffDelay(3) == 21600);
    ck("backoff_12h", fetch.backoffDelay(4) == 43200);
    ck("backoff_cap", fetch.backoffDelay(9) == 43200);
    var b = fetch.Backoff{ .failures = 0 };
    _ = fetch.recordFailure(&b);
    _ = fetch.recordFailure(&b);
    ck("backoff_record", b.failures == 2 and fetch.backoffDelay(b.failures) == 10800);
    fetch.recordSuccess(&b);
    ck("backoff_reset", b.failures == 0);
}

fn runSelftest(dir: []const u8) void {
    g_resp_arena = arena_mod.init(g_resp_buf[0..]);
    var ar = arena_mod.init(g_arena_buf[0..]);
    initFactory();
    testConfig();
    testStaticParsers(&ar);
    testNasa(&ar);
    testWikimedia(&ar);
    testDownload(&ar, dir);
    testHttp(&ar, dir);
    testFetchEviction(&ar, dir);
    testWikimediaFetch(&ar, dir);
    testBackoff();

    if (g_fail != 0) {
        std.io.write("fetch_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("fetch_test ok\n");
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    var dir: []const u8 = ".";
    if (argc >= 3) {
        const cmd = argAt(argv, 1);
        if (eq(cmd, "selftest")) dir = argAt(argv, 2);
    }
    runSelftest(dir);
}
