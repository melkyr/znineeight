// fetch_test.zig — native mock-transport gate for z98wall fetch (Task 15).
//
// No live network. A scripted std_http.HttpTransport factory serves manifest
// and image responses; the assertions cover static/custom, NASA, Wikimedia,
// new/duplicate ids, 304/If-Modified-Since, bad CRC refresh, missing fields,
// truncated JSON, source/api_key config, download cap, and backoff transitions.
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

const ARENA_BYTES: usize = 4 * 1024 * 1024;
const RESP_BYTES: usize = 256 * 1024;
const DL_BYTES: usize = 65536;
const MAX_RESP: usize = 8;

var g_arena_buf: [ARENA_BYTES]u8 = undefined;
var g_resp_buf: [RESP_BYTES]u8 = undefined;
var g_dl_buf: [DL_BYTES]u8 = undefined;
var g_dummy: u8 = 0;
var g_fail: u32 = 0;

const Mock = struct {
    resp: []const u8,
    pos: usize,
    req: [2048]u8,
    req_len: usize,
    closed: bool,
};

var g_responses: [MAX_RESP][]const u8 = undefined;
var g_resp_count: usize = 0;
var g_resp_next: usize = 0;
var g_mocks: [MAX_RESP]Mock = undefined;
var g_resp_arena: arena_mod.Arena = undefined;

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
    if (take > 7) take = 7;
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
    _ = url;
    if (g_resp_next >= g_resp_count) return error.Transport;
    const m: *Mock = &g_mocks[g_resp_next];
    m.resp = g_responses[g_resp_next];
    m.pos = 0;
    m.req_len = 0;
    m.closed = false;
    g_resp_next += 1;
    return http.HttpTransport{
        .state = @ptrCast(*void, m),
        .read_fn = mockRead,
        .write_fn = mockWrite,
        .close_fn = mockClose,
    };
}

fn mockFactory() fetch.TransportFactory {
    return fetch.TransportFactory{
        .state = @ptrCast(*void, &g_dummy),
        .open_fn = mockOpen,
    };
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

fn makeResp(status: u16, body: []const u8, last_modified: []const u8) []const u8 {
    var b = std.buf.init(&g_resp_arena);
    std.buf.append(&b, "HTTP/1.1 ") catch return "";
    appendDec(&b, @intCast(usize, status));
    std.buf.append(&b, " OK\r\nContent-Length: ") catch return "";
    appendDec(&b, body.len);
    std.buf.append(&b, "\r\n") catch return "";
    if (last_modified.len > 0) {
        std.buf.append(&b, "Last-Modified: ") catch return "";
        std.buf.append(&b, last_modified) catch return "";
        std.buf.append(&b, "\r\n") catch return "";
    }
    std.buf.append(&b, "\r\n") catch return "";
    std.buf.append(&b, body) catch return "";
    return std.buf.slice(&b);
}

fn itemAt(list: *const fetch.List, i: usize) fetch.Item {
    if (i < list.len) return list.items[i];
    return fetch.Item{ .id = "", .url = "", .title = "", .credit = "" };
}

fn makeCfg(cfg: *cache.Config) void {
    cache.defaultConfig(cfg);
    cache.parseConfig("source=static\nmanifest_url=https://m/x.json\nkeep=5\n", cfg);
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

fn testConfig() void {
    var cfg: cache.Config = undefined;
    cache.defaultConfig(&cfg);
    ck("cfg_default_source", cache.sourceValue(&cfg) == .static);
    ck("cfg_default_api_key", eq(cache.apiKeySlice(&cfg), "DEMO_KEY"));

    cache.parseConfig("source=nasa\napi_key=KEY123\n", &cfg);
    ck("cfg_source_nasa", cache.sourceValue(&cfg) == .nasa);
    ck("cfg_api_key_value", eq(cache.apiKeySlice(&cfg), "KEY123"));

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
    var list: fetch.List = undefined;
    const stat = "{\"images\":[{\"id\":\"a\",\"url\":\"https://x/a.png\",\"title\":\"A\",\"credit\":\"C\",\"unknown\":{\"k\":1}},{\"id\":\"b\",\"url\":\"https://x/b.jpg\"}],\"extra\":[1,2]}";
    fetch.parseStatic(ar, stat, &list) catch {
        list.len = 0;
    };
    ck("static_len2", list.len == 2);
    const i0 = itemAt(&list, 0);
    const i1 = itemAt(&list, 1);
    ck("static_first_id", eq(i0.id, "a"));
    ck("static_first_url", eq(i0.url, "https://x/a.png"));
    ck("static_first_title", eq(i0.title, "A"));
    ck("static_first_credit", eq(i0.credit, "C"));
    ck("static_second_optional", eq(i1.id, "b") and i1.title.len == 0 and i1.credit.len == 0);

    arena_mod.reset(ar);
    fetch.parseManifest(ar, .custom, stat, &list) catch {
        list.len = 0;
    };
    ck("custom_static_schema", list.len == 2);

    var missing_url = false;
    fetch.parseStatic(ar, "{\"images\":[{\"id\":\"a\"}]}", &list) catch {
        missing_url = true;
    };
    ck("missing_url_rejected", missing_url);

    var missing_id = false;
    fetch.parseStatic(ar, "{\"images\":[{\"url\":\"https://x/a.png\"}]}", &list) catch {
        missing_id = true;
    };
    ck("missing_id_rejected", missing_id);

    var truncated = false;
    fetch.parseStatic(ar, "{\"images\":[{\"id\":\"a\",\"url\":\"https://x/a", &list) catch {
        truncated = true;
    };
    ck("truncated_rejected", truncated);
}

fn testNasa(ar: *arena_mod.Arena) void {
    arena_mod.reset(ar);
    var list: fetch.List = undefined;
    const apod = "{\"date\":\"2026-12-06\",\"url\":\"https://x/std.jpg\",\"hdurl\":\"https://x/hd.jpg\",\"title\":\"T\",\"copyright\":\"C\",\"media_type\":\"image\"}";
    fetch.parseNasa(ar, apod, &list) catch {
        list.len = 0;
    };
    ck("nasa_len1", list.len == 1);
    const it = itemAt(&list, 0);
    ck("nasa_id_date", eq(it.id, "2026-12-06"));
    ck("nasa_prefer_hdurl", eq(it.url, "https://x/hd.jpg"));
    ck("nasa_title", eq(it.title, "T"));
    ck("nasa_credit", eq(it.credit, "C"));

    arena_mod.reset(ar);
    const no_hd = "{\"date\":\"2026-12-06\",\"url\":\"https://x/std.jpg\",\"title\":\"T\",\"media_type\":\"image\"}";
    fetch.parseNasa(ar, no_hd, &list) catch {
        list.len = 0;
    };
    ck("nasa_url_fallback", eq(itemAt(&list, 0).url, "https://x/std.jpg"));

    arena_mod.reset(ar);
    const null_cr = "{\"date\":\"2026-12-06\",\"url\":\"https://x/a.jpg\",\"title\":\"T\",\"copyright\":null,\"media_type\":\"image\"}";
    fetch.parseNasa(ar, null_cr, &list) catch {
        list.len = 0;
    };
    ck("nasa_null_credit", list.len == 1 and itemAt(&list, 0).credit.len == 0);

    arena_mod.reset(ar);
    const video = "{\"date\":\"2026-12-06\",\"url\":\"https://x/a.mp4\",\"title\":\"T\",\"media_type\":\"video\"}";
    fetch.parseNasa(ar, video, &list) catch {
        list.len = 0;
    };
    ck("nasa_skip_video", list.len == 0);
}

fn testWikimedia(ar: *arena_mod.Arena) void {
    arena_mod.reset(ar);
    var list: fetch.List = undefined;
    const feed = "{\"tfa\":{\"title\":\"x\"},\"image\":{\"thumbnail\":{\"source\":\"https://x/thumb.jpg\"},\"image\":{\"source\":\"https://x/full.jpg\"},\"file_page\":\"https://x/f\",\"artist\":{\"text\":\"Someone\"},\"credit\":{\"text\":\"NASA\"},\"title\":\"File:Moon.jpg\"}}";
    fetch.parseWikimedia(ar, feed, &list) catch {
        list.len = 0;
    };
    ck("wikimedia_len1", list.len == 1);
    const it = itemAt(&list, 0);
    ck("wikimedia_url", eq(it.url, "https://x/full.jpg"));
    ck("wikimedia_title", eq(it.title, "File:Moon.jpg"));
    ck("wikimedia_credit", eq(it.credit, "NASA"));
    ck("wikimedia_id_title", eq(it.id, "File:Moon.jpg"));

    arena_mod.reset(ar);
    const no_full = "{\"image\":{\"thumbnail\":{\"source\":\"https://x/thumb.jpg\"},\"artist\":{\"text\":\"Someone\"},\"title\":\"File:M.jpg\"}}";
    fetch.parseWikimedia(ar, no_full, &list) catch {
        list.len = 0;
    };
    ck("wikimedia_thumb_fallback", eq(itemAt(&list, 0).url, "https://x/thumb.jpg"));
    ck("wikimedia_artist_credit", eq(itemAt(&list, 0).credit, "Someone"));

    arena_mod.reset(ar);
    const broken = "{\"image\":{\"title\":\"File:M.jpg\"";
    var truncated = false;
    fetch.parseWikimedia(ar, broken, &list) catch {
        truncated = true;
    };
    ck("wikimedia_truncated", truncated);
}

fn testUrls(ar: *arena_mod.Arena) void {
    var cfg: cache.Config = undefined;
    var now: i64 = 0;
    now = time_mod.systemTimeToUnix(time_mod.SystemTime{
        .year = 2026,
        .month = 12,
        .day = 6,
        .hour = 0,
        .minute = 0,
        .second = 0,
        .millis = 0,
    }) catch 0;

    arena_mod.reset(ar);
    cache.defaultConfig(&cfg);
    var unsupported = false;
    _ = fetch.buildUrl(ar, &cfg, now) catch {
        unsupported = true;
    };
    ck("url_static_no_default", unsupported);

    arena_mod.reset(ar);
    cache.defaultConfig(&cfg);
    cache.parseConfig("source=nasa\napi_key=ABC\n", &cfg);
    const nasa = fetch.buildUrl(ar, &cfg, now) catch "";
    ck("url_nasa_default", eq(nasa, "https://api.nasa.gov/planetary/apod?api_key=ABC"));

    arena_mod.reset(ar);
    cache.defaultConfig(&cfg);
    cache.parseConfig("source=nasa\nmanifest_url=https://m/apod\n", &cfg);
    const nasa_ov = fetch.buildUrl(ar, &cfg, now) catch "";
    ck("url_nasa_override", eq(nasa_ov, "https://m/apod"));

    arena_mod.reset(ar);
    cache.defaultConfig(&cfg);
    cache.parseConfig("source=wikimedia\n", &cfg);
    const wm = fetch.buildUrl(ar, &cfg, now) catch "";
    ck("url_wikimedia_date", eq(wm, "https://api.wikimedia.org/feed/v1/wikipedia/en/featured/2026/12/06"));

    arena_mod.reset(ar);
    cache.defaultConfig(&cfg);
    cache.parseConfig("source=static\nmanifest_url=https://s/x.json\n", &cfg);
    const st = fetch.buildUrl(ar, &cfg, now) catch "";
    ck("url_static_override", eq(st, "https://s/x.json"));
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

fn testHttp(ar: *arena_mod.Arena, dir: []const u8) void {
    var cfg: cache.Config = undefined;
    makeCfg(&cfg);
    var now: i64 = 0;
    now = time_mod.systemTimeToUnix(time_mod.SystemTime{
        .year = 2026,
        .month = 12,
        .day = 6,
        .hour = 0,
        .minute = 0,
        .second = 0,
        .millis = 0,
    }) catch 0;
    const factory = mockFactory();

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
    const mf = fetch.fetchManifest(ar, &factory, &cfg, &st, now, &body) catch fetch.ManifestFetch.fetched;
    ck("http_304", mf == .not_modified);
    ck("http_ims_header", hasBytes(g_mocks[0].req[0..g_mocks[0].req_len], "If-Modified-Since: Wed, 06 Dec 2026 00:00:00 GMT"));
    ck("http_user_agent", hasBytes(g_mocks[0].req[0..g_mocks[0].req_len], "User-Agent: Z98Wall/1.0"));

    arena_mod.reset(ar);
    resetMock();
    const lm2 = "Wed, 06 Dec 2026 01:00:00 GMT";
    addResponse(makeResp(200, "{\"images\":[]}", lm2));
    var st2: fetch.FetchState = undefined;
    fetch.initState(&st2);
    var body2: []const u8 = "";
    const mf2 = fetch.fetchManifest(ar, &factory, &cfg, &st2, now, &body2) catch fetch.ManifestFetch.not_modified;
    ck("http_fetched", mf2 == .fetched and body2.len > 0);
    ck("http_last_modified", st2.last_modified_len == lm2.len);

    arena_mod.reset(ar);
    resetMock();
    addResponse(makeResp(200, "ABCDEFGHIJKLMNOPQRSTUVWXYZ012345", ""));
    var small: [8]u8 = undefined;
    var dlen: usize = 0;
    var too_big = false;
    fetch.downloadOver(ar, &factory, "https://x/a.png", small[0..], &dlen) catch {
        too_big = true;
    };
    ck("download_cap", too_big);

    cleanManifest(dir);
    arena_mod.reset(ar);
    resetMock();
    addResponse(makeResp(200, "{\"images\":[{\"id\":\"new1\",\"url\":\"https://x/a.png\",\"title\":\"N\",\"credit\":\"C\"}]}", ""));
    addResponse(makeResp(200, "PNGDATA", ""));
    var st3: fetch.FetchState = undefined;
    fetch.initState(&st3);
    const out = fetch.fetchOnce(ar, &factory, &cfg, dir, &st3, now, g_dl_buf[0..]);
    ck("fetch_new_status", out.status == fetch.STATUS_SET and !out.duplicate);
    var m: cache.Manifest = undefined;
    const loaded = cache.loadManifest(dir, 5, &m);
    ck("fetch_new_manifest", loaded);
    if (loaded) {
        if (cache.findId(&m, "new1")) |idx| {
            ck("fetch_new_id", true);
            ck("fetch_new_crc", cache.slotCrc(&m, idx) == state_mod.crc32("PNGDATA"));
            ck("fetch_new_file", fileEq(dir, cache.slotFile(&m, idx), "PNGDATA"));
            ck("fetch_new_title", eq(cache.slotTitle(&m, idx), "N"));
            ck("fetch_new_credit", eq(cache.slotCredit(&m, idx), "C"));
        } else {
            ck("fetch_new_id", false);
            ck("fetch_new_crc", false);
            ck("fetch_new_file", false);
            ck("fetch_new_title", false);
            ck("fetch_new_credit", false);
        }
    } else {
        ck("fetch_new_id", false);
        ck("fetch_new_crc", false);
        ck("fetch_new_file", false);
        ck("fetch_new_title", false);
        ck("fetch_new_credit", false);
    }

    cleanManifest(dir);
    var mm: cache.Manifest = undefined;
    cache.emptyManifest(5, &mm);
    _ = cache.addSlot(&mm, "dup", "IMG001.PNG", state_mod.crc32("OLD"), "D", "Z");
    _ = cache.saveManifest(dir, &mm);
    _ = writeSlot(dir, "IMG001.PNG", "OLD");
    arena_mod.reset(ar);
    resetMock();
    addResponse(makeResp(200, "{\"images\":[{\"id\":\"dup\",\"url\":\"https://x/b.png\"}]}", ""));
    var st4: fetch.FetchState = undefined;
    fetch.initState(&st4);
    const out2 = fetch.fetchOnce(ar, &factory, &cfg, dir, &st4, now, g_dl_buf[0..]);
    ck("fetch_dup_status", out2.status == fetch.STATUS_SET and out2.duplicate);
    ck("fetch_dup_no_download", g_resp_next == 1);

    cleanManifest(dir);
    var mb: cache.Manifest = undefined;
    cache.emptyManifest(5, &mb);
    _ = cache.addSlot(&mb, "dup", "IMG001.PNG", state_mod.crc32("OLD") ^ 1, "D", "Z");
    _ = cache.saveManifest(dir, &mb);
    _ = writeSlot(dir, "IMG001.PNG", "OLD");
    arena_mod.reset(ar);
    resetMock();
    addResponse(makeResp(200, "{\"images\":[{\"id\":\"dup\",\"url\":\"https://x/b.png\"}]}", ""));
    addResponse(makeResp(200, "NEWDATA", ""));
    var st5: fetch.FetchState = undefined;
    fetch.initState(&st5);
    const out3 = fetch.fetchOnce(ar, &factory, &cfg, dir, &st5, now, g_dl_buf[0..]);
    ck("fetch_badcrc_status", out3.status == fetch.STATUS_SET);
    ck("fetch_badcrc_download", g_resp_next == 2);
    var m3: cache.Manifest = undefined;
    const l3 = cache.loadManifest(dir, 5, &m3);
    ck("fetch_badcrc_manifest", l3);
    if (l3) {
        if (cache.findId(&m3, "dup")) |idx| {
            ck("fetch_badcrc_crc", cache.slotCrc(&m3, idx) == state_mod.crc32("NEWDATA"));
            ck("fetch_badcrc_file", fileEq(dir, cache.slotFile(&m3, idx), "NEWDATA"));
        } else {
            ck("fetch_badcrc_crc", false);
            ck("fetch_badcrc_file", false);
        }
    } else {
        ck("fetch_badcrc_crc", false);
        ck("fetch_badcrc_file", false);
    }

    cleanManifest(dir);
    arena_mod.reset(ar);
    resetMock();
    addResponse(makeResp(200, "{\"images\":[{\"id\":\"m\"}]}", ""));
    var st6: fetch.FetchState = undefined;
    fetch.initState(&st6);
    const out4 = fetch.fetchOnce(ar, &factory, &cfg, dir, &st6, now, g_dl_buf[0..]);
    ck("fetch_missing_keep", out4.status == fetch.STATUS_KEEP);
    ck("fetch_missing_no_download", g_resp_next == 1);
    ck("fetch_missing_backoff", st6.backoff.failures == 1);

    cleanManifest(dir);
    arena_mod.reset(ar);
    resetMock();
    addResponse(makeResp(200, "{\"images\":[{\"id\":\"t\",\"url\":\"https://x/a", ""));
    var st7: fetch.FetchState = undefined;
    fetch.initState(&st7);
    const out5 = fetch.fetchOnce(ar, &factory, &cfg, dir, &st7, now, g_dl_buf[0..]);
    ck("fetch_truncated_keep", out5.status == fetch.STATUS_KEEP);
    ck("fetch_truncated_backoff", st7.backoff.failures == 1);
}

fn runSelftest(dir: []const u8) void {
    g_resp_arena = arena_mod.init(g_resp_buf[0..]);
    var ar = arena_mod.init(g_arena_buf[0..]);
    testConfig();
    testStaticParsers(&ar);
    testNasa(&ar);
    testWikimedia(&ar);
    testUrls(&ar);
    testBackoff();
    testHttp(&ar, dir);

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
