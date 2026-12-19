const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const state_mod = @import("std_state.zig");
const http = @import("std_http.zig");
const os = @import("std_os.zig");
const resident = @import("std_resident.zig");
const mock_http = @import("../../common/mock_http.zig");
const cred = @import("../../common/cred.zig");
const store_big = @import("../../common/store_big.zig");
const store = @import("../store.zig");
const refresh = @import("../refresh.zig");
const plain_http = @import("../../common/plain_http.zig");
const tls_http = @import("../../common/tls_http.zig");

const FIX_BUF: usize = 262144;
const MOCK_BUF: usize = 512 * 1024;
const WORK_BUF: usize = 2 * 1024 * 1024;
const READ_BUF: usize = 128 * 1024;
const MAX_BODY: usize = 65536;

const URL_FEED: []const u8 = "http://example.test/feed.xml";
const URL_ATOM: []const u8 = "http://example.test/atom.xml";
const URL_THIRD: []const u8 = "http://example.test/third.xml";
const ID_FEED: []const u8 = "7a963b63c3ec26ef";
const ID_ATOM: []const u8 = "3dfd1b3fde2e7592";
const ID_THIRD: []const u8 = "d8e04725db410dc2";
const ACCEPT: []const u8 = "application/rss+xml, application/atom+xml, application/xml, text/xml, */*";
const REQ_FEED: []const u8 = "GET /feed.xml HTTP/1.1\r\nHost: example.test\r\nConnection: close\r\nUser-Agent: z98feed/1.0\r\nAccept: application/rss+xml, application/atom+xml, application/xml, text/xml, */*\r\nContent-Length: 0\r\n\r\n";
const PASS: []const u8 = "s3cr3tPW";

var g_fail: u32 = 0;
var g_fixture_dir: []const u8 = "";
var g_fix_buf: [FIX_BUF]u8 = undefined;
var g_fix_arena = arena_mod.init(g_fix_buf[0..]);
var g_mock_buf: [MOCK_BUF]u8 = undefined;
var g_mock_arena = arena_mod.init(g_mock_buf[0..]);
var g_gpa: std.gpa.Gpa = undefined;
var g_work_slice: []u8 = undefined;
var g_work_arena: arena_mod.Arena = undefined;
var g_read_buf: [READ_BUF]u8 = undefined;
var g_read_arena = arena_mod.init(g_read_buf[0..]);
const RING_SLOTS: usize = 8;
const RING_BYTES: usize = MAX_BODY + 64;
var g_ring: [RING_SLOTS][RING_BYTES]u8 = undefined;
var g_ring_next: usize = 0;
var g_empty: [1]u8 = undefined;
var g_out_buf: [65536]u8 = undefined;
var g_out_len: usize = 0;
var g_err_buf: [32768]u8 = undefined;
var g_err_len: usize = 0;
var g_mock: mock_http.MockHttp = undefined;
var g_factory: http.TransportFactory = undefined;
const FakeProcInfo = struct { hProcess: *void, hThread: *void, dwProcessId: u32, dwThreadId: u32 };

var g_rename_mode: u8 = 0;
var g_corrupt_tp: bool = false;
var g_fake_spawn_count: u32 = 0;
var g_fake_cmd: [512]u8 = undefined;
var g_fake_cmd_len: usize = 0;
var g_fake_handle: u8 = 0;
var g_fake_thread: u8 = 0;
var g_timed_calls: u32 = 0;
var g_timed_start0: u32 = 0;
var g_timed_same_start: bool = true;
var g_timed_connect_ok: bool = true;
var g_timed_total_ok: bool = true;
var g_timed_force_timeout: bool = false;
var g_rf_fail_write: []const u8 = "";
var g_rf_fail_rename: []const u8 = "";

fn out(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn ck(label: []const u8, cond: bool) void {
    if (cond) {
        out("ok   - ");
        out(label);
        out("\n");
    } else {
        g_fail += 1;
        out("FAIL - ");
        out(label);
        out("\n");
    }
}

fn eq(a: []const u8, b: []const u8) bool {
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
        if (eq(hay[i .. i + needle.len], needle)) return true;
    }
    return false;
}

fn endsWith(s: []const u8, suffix: []const u8) bool {
    if (suffix.len > s.len) return false;
    return eq(s[s.len - suffix.len ..], suffix);
}

fn joinPath(dir: []const u8, name: []const u8, buf: []u8) ?[]const u8 {
    var sep = false;
    if (dir.len > 0) {
        const last = dir[dir.len - 1];
        if (last != '/' and last != '\\') sep = true;
    }
    var need = dir.len + name.len;
    if (sep) need += 1;
    if (need > buf.len) return null;
    var at: usize = 0;
    var i: usize = 0;
    while (i < dir.len) : (i += 1) {
        buf[at] = dir[i];
        at += 1;
    }
    if (sep) {
        buf[at] = '/';
        at += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        buf[at] = name[i];
        at += 1;
    }
    return buf[0..need];
}

fn app(buf: []u8, at: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and at.* < buf.len) : (i += 1) {
        buf[at.*] = s[i];
        at.* += 1;
    }
}

fn appByte(buf: []u8, at: *usize, c: u8) void {
    if (at.* < buf.len) {
        buf[at.*] = c;
        at.* += 1;
    }
}

fn printU64(v: u64) void {
    var tmp: [24]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (x > 0) : (x /= 10) {
            tmp[n] = @intCast(u8, '0' + x % 10);
            n += 1;
        }
    }
    var b: [24]u8 = undefined;
    var i: usize = 0;
    while (i < n) : (i += 1) b[i] = tmp[n - 1 - i];
    out(b[0..n]);
}

fn fixture(name: []const u8) []const u8 {
    var pbuf: [512]u8 = undefined;
    const path = joinPath(g_fixture_dir, name, pbuf[0..]) orelse @panic("fixture path");
    const fd = std.io.fileOpen(path, false) orelse @panic("fixture open");
    var raw: [8192]u8 = undefined;
    var n: usize = 0;
    while (n < raw.len) {
        const r = std.io.fileRead(fd, raw[n..]);
        if (r == 0) break;
        n += r;
    }
    std.io.fileClose(fd);
    var cap = n;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        if (raw[i] == '\n') cap += 1;
    }
    const p = arena_mod.alloc(&g_fix_arena, cap) catch @panic("fixture alloc");
    var o: usize = 0;
    i = 0;
    while (i < n) : (i += 1) {
        if (raw[i] == '\n') {
            p[o] = '\r';
            o += 1;
            p[o] = '\n';
            o += 1;
        } else {
            p[o] = raw[i];
            o += 1;
        }
    }
    return p[0..o];
}

fn resetFix() void {
    arena_mod.reset(&g_fix_arena);
}

fn resetWork() void {
    arena_mod.reset(&g_work_arena);
}

fn resetRead() void {
    arena_mod.reset(&g_read_arena);
}

fn rmBest(path: []const u8) void {
    file_mod.remove(path) catch {};
}

fn genCacheNames() void {
    var i: usize = 0;
    while (i < 65) : (i += 1) {
        var name: [12]u8 = undefined;
        name[0] = 'f';
        name[1] = 'e';
        name[2] = 'e';
        name[3] = 'd';
        name[4] = @intCast(u8, '0' + (i / 100) % 10);
        name[5] = @intCast(u8, '0' + ((i / 10) % 10));
        name[6] = @intCast(u8, '0' + i % 10);
        name[7] = '.';
        name[8] = 'd';
        name[9] = 'a';
        name[10] = 't';
        name[11] = 0;
        rmBest(name[0..11]);
        name[8] = 't';
        name[9] = 'p';
        rmBest(name[0..10]);
        name[8] = 'b';
        name[9] = 'k';
        rmBest(name[0..10]);
    }
}

fn resetStore() void {
    rmBest("feeds.ini");
    rmBest("feeds.tp");
    rmBest("feeds.bk");
    rmBest("refresh.state");
    rmBest("refresh.tp");
    rmBest("refresh.bk");
    rmBest("resident.log");
    rmBest("z98feed.cred");
    rmBest("z98feed.tp");
    rmBest("z98feed.bk");
    rmBest("max.ini");
    rmBest("max.tp");
    rmBest("max.bk");
    rmBest("crc.ini");
    genCacheNames();
}

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn capOut(ctx: *void, data: []const u8) void {
    _ = ctx;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        if (g_out_len < g_out_buf.len) {
            g_out_buf[g_out_len] = data[i];
            g_out_len += 1;
        }
    }
}

fn capErr(ctx: *void, data: []const u8) void {
    _ = ctx;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        if (g_err_len < g_err_buf.len) {
            g_err_buf[g_err_len] = data[i];
            g_err_len += 1;
        }
    }
}

fn mockSetup(exchanges: []const mock_http.Exchange) void {
    arena_mod.reset(&g_mock_arena);
    mock_http.init(&g_mock, &g_mock_arena, exchanges) catch @panic("mock init");
    g_factory = mock_http.factory(&g_mock);
}

fn runRefresh(filter: i32, quiet: bool, now: i64, auth_value: []const u8) i32 {
    resetWork();
    g_out_len = 0;
    g_err_len = 0;
    var o = refresh.Output{
        .ctx = nullVoid(),
        .out_fn = capOut,
        .err_fn = capErr,
    };
    return refresh.run(&g_work_arena, ".", filter, quiet, now, auth_value, &g_factory, &o);
}

fn addOne(url: []const u8, title: []const u8) usize {
    resetWork();
    return store.addFeed(&g_work_arena, ".", url, title) catch @panic("add feed");
}

fn ringSlot() []u8 {
    const idx = g_ring_next % RING_SLOTS;
    g_ring_next += 1;
    return g_ring[idx][0..];
}

fn readBody(path: []const u8) []u8 {
    const slot = ringSlot();
    var ar = arena_mod.init(slot);
    return store_big.readBig(&ar, path) catch g_empty[0..0];
}

fn rawSize(path: []const u8) usize {
    resetRead();
    var f = file_mod.open(&g_read_arena, path, file_mod.Mode.Read) catch return 0;
    const sz = file_mod.size(&f) catch {
        file_mod.close(&f);
        return 0;
    };
    file_mod.close(&f);
    if (sz < 0) return 0;
    return @intCast(usize, sz);
}

fn writeTestFn(path: []const u8, data: []const u8) file_mod.FileError!void {
    if (g_corrupt_tp and endsWith(path, ".tp")) {
        return file_mod.writeAll(path, "CORRUPT");
    }
    return file_mod.writeAll(path, data);
}

fn renameTestFn(old_path: []const u8, new_path: []const u8) file_mod.FileError!void {
    if (g_rename_mode == 1 and endsWith(old_path, ".tp")) {
        return error.RenameFailed;
    }
    return file_mod.rename(old_path, new_path);
}

fn rfWrite(path: []const u8, data: []const u8) file_mod.FileError!void {
    if (g_rf_fail_write.len > 0 and contains(path, g_rf_fail_write)) return error.WriteFailed;
    return file_mod.writeAll(path, data);
}

fn rfRemove(path: []const u8) file_mod.FileError!void {
    return file_mod.remove(path);
}

fn rfRename(old_path: []const u8, new_path: []const u8) file_mod.FileError!void {
    if (g_rf_fail_rename.len > 0 and contains(old_path, g_rf_fail_rename)) return error.RenameFailed;
    return file_mod.rename(old_path, new_path);
}


fn readBigErr(path: []const u8) u8 {
    resetRead();
    store_big.readBig(&g_read_arena, path) catch |e| {
        if (e == error.TooLarge) return 1;
        if (e == error.CrcMismatch) return 2;
        if (e == error.ReadFailed) return 3;
        if (e == error.WriteFailed) return 4;
        if (e == error.RenameFailed) return 5;
        return 6;
    };
    return 0;
}

fn testStoreBig() void {
    resetStore();
    resetWork();
    g_rename_mode = 0;
    g_corrupt_tp = false;
    var io = store_big.StoreIo{
        .write_fn = writeTestFn,
        .remove_fn = file_mod.remove,
        .rename_fn = renameTestFn,
    };

    store_big.writeBig("feeds.ini", "hello") catch @panic("writeBig1");
    const b1 = store_big.readBig(&g_work_arena, "feeds.ini") catch @panic("readBig1");
    ck("store_big: roundtrip", eq(b1, "hello"));
    ck("store_big: .ini sibling replaced not appended", !file_mod.exists("feeds.ini.tp") and !file_mod.exists("feeds.dat.tp"));
    ck("store_big: .tp consumed", !file_mod.exists("feeds.tp"));

    store_big.writeBig("feeds.ini", "world") catch @panic("writeBig2");
    const bk = store_big.readBig(&g_work_arena, "feeds.bk") catch g_read_buf[0..0];
    const cur = store_big.readBig(&g_work_arena, "feeds.ini") catch @panic("readBig2");
    ck("store_big: backup old body", eq(bk, "hello"));
    ck("store_big: current new body", eq(cur, "world"));
    ck("store_big: frame matches std_state format tail", contains(file_raw("feeds.ini"), "[crc32]\nhash=0x"));

    const body_max = arena_mod.alloc(&g_work_arena, MAX_BODY) catch @panic("alloc max");
    var i: usize = 0;
    while (i < MAX_BODY) : (i += 1) body_max[i] = 'A';
    store_big.writeBig("max.ini", body_max[0..MAX_BODY]) catch {
        ck("store_big: max body accepted", false);
    };
    const got_max = store_big.readBig(&g_work_arena, "max.ini") catch g_read_buf[0..0];
    ck("store_big: max body accepted", got_max.len == MAX_BODY);

    const body_over = arena_mod.alloc(&g_work_arena, MAX_BODY + 1) catch @panic("alloc over");
    i = 0;
    while (i <= MAX_BODY) : (i += 1) body_over[i] = 'B';
    var too_big = false;
    store_big.writeBig("over.ini", body_over[0 .. MAX_BODY + 1]) catch |e| {
        if (e == error.TooLarge) too_big = true;
    };
    ck("store_big: max+1 TooLarge", too_big);
    ck("store_big: TooLarge before file creation", !file_mod.exists("over.ini") and !file_mod.exists("over.tp"));

    var raw_big: [MAX_BODY + 40]u8 = undefined;
    i = 0;
    while (i < raw_big.len) : (i += 1) raw_big[i] = 'C';
    file_mod.writeAll("crc.ini", raw_big[0..]) catch @panic("write raw big");
    ck("store_big: bounded read TooLarge", readBigErr("crc.ini") == 1);
    file_mod.remove("crc.ini") catch {};

    file_mod.writeAll("crc.ini", "hello[crc32]\nhash=0x00000000\n") catch @panic("write bad crc");
    ck("store_big: CRC mismatch rejected", readBigErr("crc.ini") == 2);
    file_mod.remove("crc.ini") catch {};

    store_big.writeBig("feeds.ini", "old") catch @panic("write old");
    g_rename_mode = 1;
    var rename_err = false;
    store_big.writeBigWith(&io, "feeds.ini", "new") catch |e| {
        if (e == error.RenameFailed) rename_err = true;
    };
    g_rename_mode = 0;
    const restored = store_big.readBig(&g_work_arena, "feeds.ini") catch g_read_buf[0..0];
    ck("store_big: rename failure inject -> RenameFailed", rename_err);
    ck("store_big: rollback restores old current", eq(restored, "old"));

    g_corrupt_tp = true;
    var verify_err = false;
    store_big.writeBigWith(&io, "feeds.ini", "again") catch |e| {
        if (e == error.WriteFailed) verify_err = true;
    };
    g_corrupt_tp = false;
    const after_verify = store_big.readBig(&g_work_arena, "feeds.ini") catch g_read_buf[0..0];
    ck("store_big: rewrite verify CRC failure -> WriteFailed", verify_err);
    ck("store_big: failed verify leaves current", eq(after_verify, "old"));
    resetStore();
}

fn testFeedsIni() void {
    resetStore();
    resetWork();
    var list: store.FeedList = undefined;
    store.loadFeeds(&g_work_arena, ".", &list) catch {};
    ck("feeds.ini: missing file -> empty", list.len == 0);

    const i0 = addOne(URL_FEED, "Caf\xC3\xA9 Feed");
    ck("feeds.ini: add feed 0", i0 == 0);
    const raw = readBody("feeds.ini");
    var exp: [512]u8 = undefined;
    var n: usize = 0;
    app(exp[0..], &n, "[feed.0]\nid=");
    app(exp[0..], &n, ID_FEED);
    app(exp[0..], &n, "\nurl=");
    app(exp[0..], &n, URL_FEED);
    app(exp[0..], &n, "\ntitle=Caf\xC3\xA9 Feed\n");
    ck("feeds.ini: exact body UTF-8 section", eq(raw, exp[0..n]));

    resetWork();
    var dup = false;
    store.addFeed(&g_work_arena, ".", URL_FEED, "Dup") catch |e| {
        if (e == error.DuplicateUrl) dup = true;
    };
    ck("feeds.ini: duplicate URL rejected", dup);

    resetWork();
    var nl = false;
    store.addFeed(&g_work_arena, ".", "http://example.test/\nbad", "x") catch |e| {
        if (e == error.BadValue) nl = true;
    };
    ck("feeds.ini: literal newline rejected", nl);
    resetWork();
    var utfbad = false;
    var bad_title: [4]u8 = undefined;
    bad_title[0] = 'b';
    bad_title[1] = 'a';
    bad_title[2] = 'd';
    bad_title[3] = 0xFF;
    store.addFeed(&g_work_arena, ".", "http://example.test/bad.xml", bad_title[0..]) catch |e| {
        if (e == error.BadUtf8) utfbad = true;
    };
    ck("feeds.ini: invalid UTF-8 rejected", utfbad);

    ck("feeds.ini: add feed 1", addOne(URL_ATOM, "Atom Feed") == 1);
    ck("feeds.ini: add feed 2", addOne(URL_THIRD, "Third") == 2);
    resetWork();
    store.loadFeeds(&g_work_arena, ".", &list) catch @panic("load feeds");
    ck("feeds.ini: load 3 contiguous", list.len == 3 and eq(list.feeds[0].id, ID_FEED) and eq(list.feeds[2].id, ID_THIRD));

    resetWork();
    store.removeFeed(&g_work_arena, ".", 1) catch @panic("remove");
    resetWork();
    store.loadFeeds(&g_work_arena, ".", &list) catch @panic("load after remove");
    ck("feeds.ini: remove renumbers", list.len == 2 and eq(list.feeds[0].url, URL_FEED) and eq(list.feeds[1].url, URL_THIRD) and eq(list.feeds[1].id, ID_THIRD));
    resetStore();

    resetWork();
    var body: [512]u8 = undefined;
    var bn: usize = 0;
    app(body[0..], &bn, "[feed.0]\nid=");
    app(body[0..], &bn, ID_FEED);
    app(body[0..], &bn, "\nurl=");
    app(body[0..], &bn, URL_FEED);
    app(body[0..], &bn, "\ntitle=x\n[feed.1]\nid=");
    app(body[0..], &bn, ID_ATOM);
    app(body[0..], &bn, "\nurl=");
    app(body[0..], &bn, URL_FEED);
    app(body[0..], &bn, "\ntitle=y\n");
    store_big.writeBig("feeds.ini", body[0..bn]) catch @panic("write dup");
    var dup_load = false;
    store.loadFeeds(&g_work_arena, ".", &list) catch |e| {
        if (e == error.DuplicateUrl) dup_load = true;
    };
    ck("feeds.ini: duplicate URL rejected on load", dup_load);
    resetStore();

    resetWork();
    var max_ok = true;
    var k: usize = 0;
    while (k < store.MAX_FEEDS) : (k += 1) {
        var ubuf: [64]u8 = undefined;
        var un: usize = 0;
        app(ubuf[0..], &un, "http://example.test/f");
        printU32To(ubuf[0..], &un, @intCast(u32, k));
        app(ubuf[0..], &un, ".xml");
        resetWork();
        const rc_idx = store.addFeed(&g_work_arena, ".", ubuf[0..un], "t") catch {
            max_ok = false;
            break;
        };
        if (rc_idx != k) max_ok = false;
    }
    ck("feeds.ini: 64 contiguous feeds", max_ok);
    resetWork();
    var over = false;
    store.addFeed(&g_work_arena, ".", "http://example.test/over.xml", "t") catch |e| {
        if (e == error.TooManyFeeds) over = true;
    };
    ck("feeds.ini: 65th feed TooManyFeeds", over);
    resetStore();
}

fn printU32To(buf: []u8, at: *usize, v: u32) void {
    var tmp: [12]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (x > 0) : (x /= 10) {
            tmp[n] = @intCast(u8, '0' + x % 10);
            n += 1;
        }
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        appByte(buf, at, tmp[n - 1 - i]);
    }
}

fn testCacheFormatAndId() void {
    resetStore();
    resetWork();
    var summary_buf: [64]u8 = undefined;
    var sn: usize = 0;
    app(summary_buf[0..], &sn, "a");
    appByte(summary_buf[0..], &sn, '\\');
    app(summary_buf[0..], &sn, "b");
    appByte(summary_buf[0..], &sn, '\t');
    app(summary_buf[0..], &sn, "c");
    appByte(summary_buf[0..], &sn, '\n');
    app(summary_buf[0..], &sn, "d");
    appByte(summary_buf[0..], &sn, '\r');
    app(summary_buf[0..], &sn, "e");
    appByte(summary_buf[0..], &sn, 0x01);
    app(summary_buf[0..], &sn, "f");
    appByte(summary_buf[0..], &sn, 0x7F);
    app(summary_buf[0..], &sn, "g caf\xC3\xA9");

    var items: [2]store.Item = undefined;
    items[0] = store.Item{
        .id = "id1",
        .published_unix = -1,
        .flags = 1,
        .title = "T\tX",
        .link = "http://example.test/l",
        .summary = summary_buf[0..sn],
    };
    items[1] = store.Item{
        .id = "id2",
        .published_unix = 1704067200,
        .flags = 0,
        .title = "Empty",
        .link = "",
        .summary = "",
    };
    const kept = store.saveCacheFitted(&g_work_arena, ".", 0, items[0..2]) catch @panic("save cache");
    ck("cache: save keeps 2", kept == 2);

    const raw = readBody("feed000.dat");
    var exp: [512]u8 = undefined;
    var en: usize = 0;
    app(exp[0..], &en, "id1\t-1\t1\tT\\tX\thttp://example.test/l\ta\\\\b\\tc\\nd\\re\\x01f\\x7fg caf\xC3\xA9\n");
    app(exp[0..], &en, "id2\t1704067200\t0\tEmpty\t\t\n");
    ck("cache: LF TSV escaping exact", eq(raw, exp[0..en]));
    ck("cache: missing summary empty field", contains(raw, "Empty\t\t\n"));

    resetWork();
    var loaded: []store.Item = undefined;
    store.loadCache(&g_work_arena, ".", 0, &loaded) catch @panic("load cache");
    ck("cache: roundtrip count", loaded.len == 2);
    ck("cache: roundtrip flags bit0", loaded[0].flags == 1 and loaded[1].flags == 0);
    ck("cache: roundtrip summary bytes", eq(loaded[0].summary, summary_buf[0..sn]));
    ck("cache: roundtrip title tab", eq(loaded[0].title, "T\tX"));
    ck("cache: roundtrip unix", loaded[0].published_unix == -1 and loaded[1].published_unix == 1704067200);

    resetWork();
    const id_guid = store.computeItemId(&g_work_arena, "Title", "http://link", "guid-x", "raw") catch @panic("id guid");
    const id_link = store.computeItemId(&g_work_arena, "Title", "http://link", "", "raw") catch @panic("id link");
    const id_fn = store.computeItemId(&g_work_arena, "Hello", "", "", "Mon, 01 Jan 2024 00:00:00 GMT") catch @panic("id fnv");
    ck("id: guid preferred", eq(id_guid, "guid-x"));
    ck("id: link fallback", eq(id_link, "http://link"));
    ck("id: FNV-1a-64 title NUL pub hex16", eq(id_fn, "75ab52831ff6fe23"));
    resetWork();
    const id_empty = store.computeItemId(&g_work_arena, "", "", "", "") catch @panic("id empty");
    ck("id: FNV empty vector", eq(id_empty, "af63bd4c8601b7df"));

    resetRead();
    store_big.writeBig("feed001.dat", "bad\\q\n") catch @panic("write bad cache");
    resetWork();
    var bad_cache = false;
    store.loadCache(&g_work_arena, ".", 1, &loaded) catch |e| {
        if (e == error.Malformed) bad_cache = true;
    };
    ck("cache: malformed escape rejected", bad_cache);
    resetStore();
}

fn testMergeAndEviction() void {
    resetStore();
    resetWork();
    var old: [2]store.Item = undefined;
    old[0] = store.Item{ .id = "a", .published_unix = -1, .flags = 1, .title = "old a", .link = "l1", .summary = "s1" };
    old[1] = store.Item{ .id = "b", .published_unix = -1, .flags = 0, .title = "old b", .link = "l2", .summary = "s2" };
    var inc: [3]store.NewItem = undefined;
    inc[0] = store.NewItem{ .id = "c", .published_unix = 10, .title = "C", .link = "lc", .summary = "sc" };
    inc[1] = store.NewItem{ .id = "a", .published_unix = 20, .title = "new a", .link = "la2", .summary = "sa2" };
    inc[2] = store.NewItem{ .id = "d", .published_unix = 30, .title = "D", .link = "ld", .summary = "sd" };
    const merged = store.mergeItems(&g_work_arena, old[0..2], inc[0..3]) catch @panic("merge");
    ck("merge: dedupe preserves order", merged.len == 4 and eq(merged[0].id, "a") and eq(merged[1].id, "b") and eq(merged[2].id, "c") and eq(merged[3].id, "d"));
    ck("merge: dedupe updates fields in place", eq(merged[0].title, "new a") and merged[0].published_unix == 20);
    ck("merge: existing read flag preserved", (merged[0].flags & 1) == 1 and (merged[2].flags & 1) == 0);
    resetWork();

    var cap_items: [202]store.Item = undefined;
    var ids: [202][12]u8 = undefined;
    var k: usize = 0;
    while (k < 200) : (k += 1) {
        var b: [12]u8 = undefined;
        var n: usize = 0;
        app(b[0..], &n, "i");
        printU32To(b[0..], &n, @intCast(u32, k));
        var j: usize = 0;
        while (j < n) : (j += 1) ids[k][j] = b[j];
        cap_items[k] = store.Item{
            .id = ids[k][0..n],
            .published_unix = if (k == 0) 9999999999 else @intCast(i64, k),
            .flags = if (k == 7) 1 else 0,
            .title = "t",
            .link = "l",
            .summary = "s",
        };
    }
    cap_items[200] = store.Item{ .id = "new0", .published_unix = -1, .flags = 0, .title = "t", .link = "l", .summary = "s" };
    cap_items[201] = store.Item{ .id = "new1", .published_unix = -1, .flags = 0, .title = "t", .link = "l", .summary = "s" };
    const kept = store.saveCacheFitted(&g_work_arena, ".", 0, cap_items[0..202]) catch @panic("cap save");
    ck("cap: per-feed 200", kept == 200);
    resetWork();
    var loaded: []store.Item = undefined;
    store.loadCache(&g_work_arena, ".", 0, &loaded) catch @panic("cap load");
    var has_i7 = false;
    var has_i0 = false;
    var has_new = false;
    k = 0;
    while (k < loaded.len) : (k += 1) {
        if (eq(loaded[k].id, "i7")) has_i7 = true;
        if (eq(loaded[k].id, "i0")) has_i0 = true;
        if (eq(loaded[k].id, "new1")) has_new = true;
    }
    ck("cap: evict read-first then unread ascending", loaded.len == 200 and !has_i7 and !has_i0 and has_new);
    ck("cap: published_unix not eviction age", !has_i0);
    resetWork();

    var big_sum: [8000]u8 = undefined;
    k = 0;
    while (k < big_sum.len) : (k += 1) big_sum[k] = 'Z';
    var over_items: [20]store.Item = undefined;
    var oids: [20][12]u8 = undefined;
    k = 0;
    while (k < 20) : (k += 1) {
        var b: [12]u8 = undefined;
        var n: usize = 0;
        app(b[0..], &n, "b");
        printU32To(b[0..], &n, @intCast(u32, k));
        var j: usize = 0;
        while (j < n) : (j += 1) oids[k][j] = b[j];
        over_items[k] = store.Item{ .id = oids[k][0..n], .published_unix = -1, .flags = 0, .title = "T", .link = "L", .summary = big_sum[0..] };
    }
    const kept2 = store.saveCacheFitted(&g_work_arena, ".", 1, over_items[0..20]) catch @panic("over save");
    const raw_body = readBody("feed001.dat");
    ck("oversize: many fields evict to <=64KB", kept2 < 20 and kept2 > 0 and raw_body.len <= MAX_BODY);
    resetWork();
    store.loadCache(&g_work_arena, ".", 1, &loaded) catch @panic("over load");
    var no_trunc = loaded.len == kept2;
    k = 0;
    while (k < loaded.len) : (k += 1) {
        if (loaded[k].summary.len != 8000) no_trunc = false;
        if (loaded[k].summary[7999] != 'Z') no_trunc = false;
    }
    ck("oversize: no field truncation", no_trunc);
    resetWork();

    var huge: [70000]u8 = undefined;
    k = 0;
    while (k < huge.len) : (k += 1) huge[k] = 'H';
    var one: [1]store.Item = undefined;
    one[0] = store.Item{ .id = "huge", .published_unix = -1, .flags = 0, .title = "T", .link = "L", .summary = huge[0..] };
    const kept3 = store.saveCacheFitted(&g_work_arena, ".", 2, one[0..1]) catch @panic("huge save");
    const empty_body = readBody("feed002.dat");
    ck("oversize: single oversized item skipped not truncated", kept3 == 0 and empty_body.len == 0);
    resetStore();
}

fn testRefreshRecordedAndState() void {
    resetStore();
    resetFix();
    addOne(URL_FEED, "Example RSS");
    addOne(URL_ATOM, "Atom Feed");
    const rss = fixture("rss_two_items.http");
    const atom = fixture("atom_two_entries.http");
    var ex: [2]mock_http.Exchange = undefined;
    ex[0] = mock_http.Exchange{ .request = "", .response = rss };
    ex[1] = mock_http.Exchange{ .request = "", .response = atom };
    mockSetup(ex[0..2]);
    const rc = runRefresh(-1, false, 1760000000, "");
    ck("refresh rss/atom: exit 0", rc == 0);
    ck("refresh rss/atom: two requests", mock_http.openCount(&g_mock) == 2);
    ck("refresh rss: exact raw request bytes", eq(mock_http.requestAt(&g_mock, 0), REQ_FEED));
    ck("refresh atom: URL path", eq(mock_http.urlAt(&g_mock, 1), URL_ATOM));
    ck("refresh: non-quiet status lines", contains(g_out_buf[0..g_out_len], "feed 0 ok") and contains(g_out_buf[0..g_out_len], "feed 1 ok"));

    resetWork();
    var items0: []store.Item = undefined;
    store.loadCache(&g_work_arena, ".", 0, &items0) catch @panic("load feed0");
    ck("refresh rss: item order/id", items0.len == 2 and eq(items0[0].id, "guid-alpha") and eq(items0[1].id, "http://example.test/b"));
    ck("refresh rss: title/link/summary", eq(items0[0].title, "Alpha & One") and eq(items0[0].link, "http://example.test/a") and eq(items0[0].summary, "Hello <b>world</b>"));
    ck("refresh rss: missing summary empty", eq(items0[1].summary, ""));
    ck("refresh rss: published_unix parsed", items0[0].published_unix == 1704067200 and items0[1].published_unix == 1704153600);
    ck("refresh rss: new items unread", items0[0].flags == 0 and items0[1].flags == 0);
    resetWork();
    var items1: []store.Item = undefined;
    store.loadCache(&g_work_arena, ".", 1, &items1) catch @panic("load feed1");
    ck("refresh atom: item ids", items1.len == 2 and eq(items1[0].id, "atom-1") and eq(items1[1].id, "http://example.test/atom2"));
    ck("refresh atom: summary/content", eq(items1[0].summary, "Summary A") and eq(items1[1].summary, "Content B"));
    ck("refresh atom: link alternate/fallback", eq(items1[0].link, "http://example.test/atom1") and eq(items1[1].link, "http://example.test/atom2"));
    ck("refresh atom: RFC3339 unix", items1[0].published_unix == 1704254706 and items1[1].published_unix == 1704341106);

    const raw_state = readBody("refresh.state");
    const expected_state = "version=1\nlast_attempt_unix=1760000000\nlast_success_unix=1760000000\nfeed.0.last_status=ok\nfeed.0.failures=0\nfeed.1.last_status=ok\nfeed.1.failures=0\n";
    ck("refresh.state: ordered exact body", eq(raw_state, expected_state));
    ck("refresh.state: CRC wrapper", contains(file_raw("refresh.state"), "[crc32]"));
    resetWork();
    var st: store.RefreshState = undefined;
    store.loadRefreshState(&g_work_arena, ".", &st) catch @panic("load state");
    ck("refresh.state: parsed struct", st.version == 1 and st.last_attempt_unix == 1760000000 and st.last_success_unix == 1760000000 and st.count == 2 and st.feeds[1].failures == 0);

    const before0 = readBody("feed000.dat");
    resetFix();
    const atom2 = fixture("atom_two_entries.http");
    var ex1: [1]mock_http.Exchange = undefined;
    ex1[0] = mock_http.Exchange{ .request = "", .response = atom2 };
    mockSetup(ex1[0..1]);
    const rc2 = runRefresh(1, true, 1760000100, "");
    ck("refresh --feed 1: exit 0 quiet", rc2 == 0 and g_out_len == 0 and g_err_len == 0);
    ck("refresh --feed 1: one request", mock_http.openCount(&g_mock) == 1 and contains(mock_http.requestAt(&g_mock, 0), "GET /atom.xml HTTP/1.1\r\n"));
    resetWork();
    const after0 = readBody("feed000.dat");
    ck("refresh --feed 1: feed0 cache untouched", eq(before0, after0));
    store.loadRefreshState(&g_work_arena, ".", &st) catch @panic("load state2");
    ck("refresh --feed 1: state attempt updated", st.last_attempt_unix == 1760000100 and st.last_success_unix == 1760000100 and st.count == 2);

    mockSetup(ex1[0..0]);
    const rc3 = runRefresh(5, false, 1760000200, "");
    ck("refresh --feed out of range: exit 2", rc3 == 2 and mock_http.openCount(&g_mock) == 0);
    resetStore();
}

fn file_raw(path: []const u8) []u8 {
    const slot = ringSlot();
    var ar = arena_mod.init(slot);
    return file_mod.readAll(&ar, path) catch g_empty[0..0];
}

fn testUnreadAndPartialRetention() void {
    resetStore();
    resetFix();
    addOne(URL_FEED, "Example RSS");
    addOne(URL_ATOM, "Atom Feed");
    const rss = fixture("rss_two_items.http");
    const atom = fixture("atom_two_entries.http");
    var ex: [2]mock_http.Exchange = undefined;
    ex[0] = mock_http.Exchange{ .request = "", .response = rss };
    ex[1] = mock_http.Exchange{ .request = "", .response = atom };
    mockSetup(ex[0..2]);
    ck("unread: initial refresh", runRefresh(-1, true, 1760000000, "") == 0);

    resetWork();
    store.markRead(&g_work_arena, ".", 0, 0, true) catch @panic("mark read");
    resetWork();
    var items: []store.Item = undefined;
    store.loadCache(&g_work_arena, ".", 0, &items) catch @panic("load marked");
    ck("unread: mark read persists in place", items.len == 2 and (items[0].flags & 1) == 1 and (items[1].flags & 1) == 0);
    ck("unread: unread count", store.unreadCount(items) == 1);

    resetFix();
    const upd = fixture("rss_update.http");
    var exu: [1]mock_http.Exchange = undefined;
    exu[0] = mock_http.Exchange{ .request = "", .response = upd };
    mockSetup(exu[0..1]);
    ck("unread: refresh update ok", runRefresh(0, true, 1760000050, "") == 0);
    resetWork();
    store.loadCache(&g_work_arena, ".", 0, &items) catch @panic("load updated");
    ck("unread: dedupe updates in place keeps read flag", items.len == 3 and eq(items[0].id, "guid-alpha") and eq(items[0].title, "Alpha Changed") and (items[0].flags & 1) == 1);
    ck("unread: new item appended unread", eq(items[2].id, "http://example.test/g") and items[2].flags == 0);
    resetWork();
    store.markAllRead(&g_work_arena, ".", 0) catch @panic("mark all");
    resetWork();
    store.loadCache(&g_work_arena, ".", 0, &items) catch @panic("load all read");
    ck("unread: mark all read", store.unreadCount(items) == 0);

    const old_feed0 = readBody("feed000.dat");
    resetFix();
    const malformed = fixture("malformed.http");
    const atom2 = fixture("atom_two_entries.http");
    var exm: [2]mock_http.Exchange = undefined;
    exm[0] = mock_http.Exchange{ .request = "", .response = malformed };
    exm[1] = mock_http.Exchange{ .request = "", .response = atom2 };
    mockSetup(exm[0..2]);
    const rc_part = runRefresh(-1, true, 1760000060, "");
    ck("partial: malformed retained + other success -> 4", rc_part == 4);
    const after_feed0 = readBody("feed000.dat");
    ck("partial: malformed feed cache retained", eq(old_feed0, after_feed0));
    resetWork();
    var st: store.RefreshState = undefined;
    store.loadRefreshState(&g_work_arena, ".", &st) catch @panic("state partial");
    ck("partial: state marks malformed/failures", eq(st.feeds[0].status[0..st.feeds[0].status_len], "malformed") and st.feeds[0].failures == 1 and eq(st.feeds[1].status[0..st.feeds[1].status_len], "ok") and st.feeds[1].failures == 0);
    ck("partial: last_success retained on partial", st.last_attempt_unix == 1760000060 and st.last_success_unix == 1760000050);

    resetFix();
    const mal2 = fixture("malformed.http");
    var exm2: [1]mock_http.Exchange = undefined;
    exm2[0] = mock_http.Exchange{ .request = "", .response = mal2 };
    mockSetup(exm2[0..1]);
    ck("malformed single: exit 4", runRefresh(0, true, 1760000070, "") == 4);
    resetWork();
    store.loadRefreshState(&g_work_arena, ".", &st) catch @panic("state mal2");
    ck("malformed: failures increments", st.feeds[0].failures == 2);
    resetFix();
    const rss3 = fixture("rss_two_items.http");
    var exr: [1]mock_http.Exchange = undefined;
    exr[0] = mock_http.Exchange{ .request = "", .response = rss3 };
    mockSetup(exr[0..1]);
    ck("malformed: later success resets failures", runRefresh(0, true, 1760000080, "") == 0);
    resetWork();
    store.loadRefreshState(&g_work_arena, ".", &st) catch @panic("state reset");
    ck("malformed: failures reset 0", st.feeds[0].failures == 0 and st.last_success_unix == 1760000080);

    const before_net = readBody("feed000.dat");
    mockSetup(exm2[0..0]);
    ck("network: failure only feed -> 3", runRefresh(0, true, 1760000090, "") == 3);
    resetWork();
    store.loadRefreshState(&g_work_arena, ".", &st) catch @panic("state net");
    ck("network: status transport failures 1", eq(st.feeds[0].status[0..st.feeds[0].status_len], "transport") and st.feeds[0].failures == 1);
    const after_net = readBody("feed000.dat");
    ck("network: cache retained", eq(before_net, after_net));

    resetFix();
    const h500 = fixture("http_500.http");
    var ex500: [1]mock_http.Exchange = undefined;
    ex500[0] = mock_http.Exchange{ .request = "", .response = h500 };
    mockSetup(ex500[0..1]);
    ck("http 500: exit 3", runRefresh(0, true, 1760000091, "") == 3);
    resetWork();
    store.loadRefreshState(&g_work_arena, ".", &st) catch @panic("state 500");
    ck("http 500: status http", eq(st.feeds[0].status[0..st.feeds[0].status_len], "http"));

    resetFix();
    const h401 = fixture("http_401.http");
    var ex401: [1]mock_http.Exchange = undefined;
    ex401[0] = mock_http.Exchange{ .request = "", .response = h401 };
    mockSetup(ex401[0..1]);
    ck("http 401: exit 3", runRefresh(0, true, 1760000092, "") == 3);
    resetWork();
    store.loadRefreshState(&g_work_arena, ".", &st) catch @panic("state 401");
    ck("http 401: status auth", eq(st.feeds[0].status[0..st.feeds[0].status_len], "auth"));
    ck("http: cache retained", eq(before_net, readBody("feed000.dat")));

    resetStore();
}

fn testRedirectsAndAuth() void {
    resetStore();
    resetFix();
    addOne(URL_FEED, "Example RSS");
    const redir = fixture("redirect_301.http");
    const rss = fixture("rss_two_items.http");
    var ex: [2]mock_http.Exchange = undefined;
    ex[0] = mock_http.Exchange{ .request = "", .response = redir };
    ex[1] = mock_http.Exchange{ .request = "", .response = rss };
    mockSetup(ex[0..2]);
    ck("redirect: 301 followed to final 200", runRefresh(-1, true, 1760000000, "") == 0);
    ck("redirect: two hops", mock_http.openCount(&g_mock) == 2 and contains(mock_http.requestAt(&g_mock, 1), "GET /new.xml HTTP/1.1\r\n"));

    resetStore();
    addOne(URL_FEED, "Loop");
    resetFix();
    const r302 = fixture("redirect_302.http");
    var exl: [6]mock_http.Exchange = undefined;
    var i: usize = 0;
    while (i < 6) : (i += 1) exl[i] = mock_http.Exchange{ .request = "", .response = r302 };
    mockSetup(exl[0..6]);
    ck("redirect: cap 5 -> exit 3", runRefresh(-1, true, 1760000000, "") == 3);
    ck("redirect: stops after 6th response", mock_http.openCount(&g_mock) == 6);
    resetWork();
    var st: store.RefreshState = undefined;
    store.loadRefreshState(&g_work_arena, ".", &st) catch @panic("state redir");
    ck("redirect: status transport", eq(st.feeds[0].status[0..st.feeds[0].status_len], "transport"));

    resetStore();
    addOne(URL_FEED, "Auth");
    resetFix();
    const rss2 = fixture("rss_two_items.http");
    var exa: [1]mock_http.Exchange = undefined;
    exa[0] = mock_http.Exchange{ .request = "", .response = rss2 };
    mockSetup(exa[0..1]);
    cred.installCrashRedaction();
    cred.registerRedactionSecret(PASS);
    var zi: usize = 0;
    while (zi < g_work_slice.len) : (zi += 1) g_work_slice[zi] = 0;
    const rc = runRefresh(-1, true, 1760000000, "Basic dXNlcjpzM2NyM3RQdw==");
    ck("auth: credential header sent / success", rc == 0 and contains(mock_http.requestAt(&g_mock, 0), "Authorization: Basic dXNlcjpzM2NyM3RQdw==\r\n"));
    ck("auth: secret absent stdout/stderr", !contains(g_out_buf[0..g_out_len], PASS) and !contains(g_err_buf[0..g_err_len], PASS));
    ck("auth: secret absent state/cache", !contains(readBody("refresh.state"), PASS) and !contains(readBody("feed000.dat"), PASS));
    ck("auth: work arena secret bytes wiped", !contains(g_work_slice, PASS) and !contains(g_work_slice, "Basic dXNlcjpzM2NyM3RQdw=="));
    resetStore();
}

fn testGlobalBudgetAndCRCRefresh() void {
    resetStore();
    var f: usize = 0;
    while (f < 10) : (f += 1) {
        var ubuf: [64]u8 = undefined;
        var un: usize = 0;
        app(ubuf[0..], &un, "http://example.test/g");
        printU32To(ubuf[0..], &un, @intCast(u32, f));
        addOne(ubuf[0..un], "G");
    }
    var big_sum: [7000]u8 = undefined;
    var k: usize = 0;
    while (k < big_sum.len) : (k += 1) big_sum[k] = 'S';
    var items: [8]store.Item = undefined;
    var idbuf: [8][16]u8 = undefined;
    f = 0;
    while (f < 10) : (f += 1) {
        k = 0;
        while (k < 8) : (k += 1) {
            var b: [16]u8 = undefined;
            var n: usize = 0;
            app(b[0..], &n, "f");
            printU32To(b[0..], &n, @intCast(u32, f));
            app(b[0..], &n, "i");
            printU32To(b[0..], &n, @intCast(u32, k));
            var j: usize = 0;
            while (j < n) : (j += 1) idbuf[k][j] = b[j];
            const id_slice = idbuf[k][0..n];
            var pubv: i64 = @intCast(i64, k);
            if (f == 0 and k == 0) pubv = 9999999999;
            if (f == 0 and k == 1) pubv = 0;
            items[k] = store.Item{ .id = id_slice, .published_unix = pubv, .flags = 0, .title = "T", .link = "L", .summary = big_sum[0..] };
        }

        if (f == 2) {
            items[3].flags = 1;
            items[3].id = "READ-ME";
        }
        resetWork();
        _ = store.saveCacheFitted(&g_work_arena, ".", @intCast(u32, f), items[0..8]) catch @panic("global save");
    }
    var before_total: usize = 0;
    var i: usize = 0;
    while (i < 10) : (i += 1) {
        var name: [12]u8 = undefined;
        cacheName(i, &name);
        before_total += rawSize(name[0..11]);
    }
    ck("global: setup exceeds 512KB", before_total > store.CACHE_BUDGET_BYTES);
    resetWork();
    store.enforceGlobalBudget(&g_work_arena, ".", 10) catch @panic("enforce");
    var after_total: usize = 0;
    i = 0;
    while (i < 10) : (i += 1) {
        var name: [12]u8 = undefined;
        cacheName(i, &name);
        after_total += rawSize(name[0..11]);
    }
    ck("global: resident cache <=512KB", after_total <= store.CACHE_BUDGET_BYTES);

    resetWork();
    var c2: []store.Item = undefined;
    store.loadCache(&g_work_arena, ".", 2, &c2) catch @panic("load c2");
    var read_gone = true;
    k = 0;
    while (k < c2.len) : (k += 1) {
        if (eq(c2[k].id, "READ-ME")) read_gone = false;
    }
    resetWork();
    var c0: []store.Item = undefined;
    store.loadCache(&g_work_arena, ".", 0, &c0) catch @panic("load c0");
    var f0i0_gone = true;
    var fields_ok = true;
    k = 0;
    while (k < c0.len) : (k += 1) {
        if (eq(c0[k].id, "f0i0")) f0i0_gone = false;
        if (c0[k].summary.len != 7000 or c0[k].summary[6999] != 'S') fields_ok = false;
    }
    ck("global: read item evicted first globally", read_gone);
    ck("global: unread ascending feed/line evicted; published_unix ignored", f0i0_gone);
    ck("global: retained fields untruncated", fields_ok);

    out("METRIC z98feed_cache_bytes value=");
    printU64(@intCast(u64, after_total));
    out(" unit=bytes threshold=");
    printU64(@intCast(u64, store.CACHE_BUDGET_BYTES));
    if (after_total <= store.CACHE_BUDGET_BYTES) out(" PASS\n") else out(" FAIL\n");

    resetStore();
    addOne(URL_FEED, "RSS");
    resetFix();
    const rss = fixture("rss_two_items.http");
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = mock_http.Exchange{ .request = "", .response = rss };
    mockSetup(ex[0..1]);
    ck("corrupt cache: setup refresh", runRefresh(-1, true, 1760000000, "") == 0);
    file_mod.writeAll("feed000.dat", "bad-cache") catch @panic("corrupt cache");
    resetFix();
    const rss2 = fixture("rss_two_items.http");
    ex[0] = mock_http.Exchange{ .request = "", .response = rss2 };
    mockSetup(ex[0..1]);
    const rc = runRefresh(-1, true, 1760000100, "");
    ck("corrupt cache: local/store failure -> 1", rc == 1);
    ck("corrupt cache: not overwritten", eq(file_raw("feed000.dat"), "bad-cache"));
    resetWork();
    var st: store.RefreshState = undefined;
    store.loadRefreshState(&g_work_arena, ".", &st) catch @panic("state store");
    ck("corrupt cache: status store", eq(st.feeds[0].status[0..st.feeds[0].status_len], "store"));

    resetStore();
    file_mod.writeAll("feeds.ini", "not a frame") catch @panic("corrupt feeds");
    mockSetup(ex[0..0]);
    ck("corrupt feeds.ini: exit 1", runRefresh(-1, true, 1760000000, "") == 1);
    resetStore();
}

fn cacheName(index: usize, out_name: *[12]u8) void {
    out_name[0] = 'f';
    out_name[1] = 'e';
    out_name[2] = 'e';
    out_name[3] = 'd';
    out_name[4] = @intCast(u8, '0' + (index / 100) % 10);
    out_name[5] = @intCast(u8, '0' + ((index / 10) % 10));
    out_name[6] = @intCast(u8, '0' + index % 10);
    out_name[7] = '.';
    out_name[8] = 'd';
    out_name[9] = 'a';
    out_name[10] = 't';
    out_name[11] = 0;
}

fn testRemoveCacheAndStateTxn() void {
    resetStore();
    addOne(URL_FEED, "A");
    addOne(URL_ATOM, "B");
    addOne(URL_THIRD, "C");
    var i: usize = 0;
    while (i < 3) : (i += 1) {
        var its: [1]store.Item = undefined;
        var idb: [8]u8 = undefined;
        var idn: usize = 0;
        app(idb[0..], &idn, "old");
        printU32To(idb[0..], &idn, @intCast(u32, i));
        its[0] = store.Item{ .id = idb[0..idn], .published_unix = -1, .flags = 0, .title = "T", .link = "L", .summary = "S" };
        resetWork();
        _ = store.saveCacheFitted(&g_work_arena, ".", @intCast(u32, i), its[0..1]) catch @panic("save txn cache");
    }
    resetWork();
    var st: store.RefreshState = undefined;
    store.stateInit(&st, 3);
    store.setFeedStatus(&st, 0, "ok", 0) catch @panic("st0");
    store.setFeedStatus(&st, 1, "malformed", 3) catch @panic("st1");
    store.setFeedStatus(&st, 2, "http", 2) catch @panic("st2");
    st.last_attempt_unix = 100;
    st.last_success_unix = 90;
    store.saveRefreshState(&g_work_arena, ".", &st) catch @panic("save state");

    resetWork();
    store.removeFeed(&g_work_arena, ".", 1) catch @panic("remove txn");
    resetWork();
    var list: store.FeedList = undefined;
    store.loadFeeds(&g_work_arena, ".", &list) catch @panic("load after rm");
    ck("remove: feeds renumbered", list.len == 2 and eq(list.feeds[0].url, URL_FEED) and eq(list.feeds[1].url, URL_THIRD));
    resetWork();
    var c0: []store.Item = undefined;
    var c1: []store.Item = undefined;
    var c2: []store.Item = undefined;
    store.loadCache(&g_work_arena, ".", 0, &c0) catch @panic("c0");
    store.loadCache(&g_work_arena, ".", 1, &c1) catch @panic("c1");
    store.loadCache(&g_work_arena, ".", 2, &c2) catch @panic("c2");
    ck("remove: cache renamed down", c0.len == 1 and eq(c0[0].id, "old0") and c1.len == 1 and eq(c1[0].id, "old2"));
    ck("remove: old last cache removed", c2.len == 0 and !file_mod.exists("feed002.dat"));
    resetWork();
    store.loadRefreshState(&g_work_arena, ".", &st) catch @panic("load state txn");
    ck("remove: refresh.state renumbered", st.count == 2 and eq(st.feeds[0].status[0..st.feeds[0].status_len], "ok") and eq(st.feeds[1].status[0..st.feeds[1].status_len], "http") and st.feeds[1].failures == 2);
    resetStore();
}

fn fakeSpawn(appv: *const void, cmd: [*]u8, cwd: *const void, startup: *void, info: *void, flags: u32) i32 {
    _ = appv;
    _ = cwd;
    _ = startup;
    _ = flags;
    var n: usize = 0;
    while (cmd[n] != 0 and n < g_fake_cmd.len) : (n += 1) {
        g_fake_cmd[n] = cmd[n];
    }
    g_fake_cmd_len = n;
    g_fake_spawn_count += 1;
    const pi: *FakeProcInfo = @ptrCast(*FakeProcInfo, info);
    pi.hProcess = @ptrCast(*void, &g_fake_handle);
    pi.hThread = @ptrCast(*void, &g_fake_thread);
    pi.dwProcessId = 4000 + g_fake_spawn_count;
    pi.dwThreadId = 1;
    return 1;
}

fn fakeWait(info: *void, timeout_ms: u32) i32 {
    _ = info;
    _ = timeout_ms;
    return os.WAIT_OBJECT_0;
}

fn fakeExitCode(info: *void) u32 {
    _ = info;
    return 0;
}

fn fakeTerminate(info: *void) void {
    _ = info;
}

fn fakeClose(info: *void) void {
    _ = info;
}

fn testServiceSpawn() void {
    resetStore();
    var io = resident.LaunchIo{
        .spawn = fakeSpawn,
        .wait = fakeWait,
        .exit_code = fakeExitCode,
        .terminate = fakeTerminate,
        .close = fakeClose,
    };
    g_fake_spawn_count = 0;
    g_fake_cmd_len = 0;
    refresh.serviceConfigure(".", &io);
    var ctxs: [1]resident.Ctx = undefined;
    const r = resident.openTest(refresh.SERVICE_TASKS[0..], ctxs[0..]);
    resident.dispatchMessage(r, resident.WM_TIMER, 0, 0);
    var cmd_buf: [512]u8 = undefined;
    var k: usize = 0;
    while (k < g_fake_cmd_len) : (k += 1) cmd_buf[k] = g_fake_cmd[k];
    const cmd = cmd_buf[0..g_fake_cmd_len];
    ck("service: timer 3600s spawns worker", g_fake_spawn_count == 1 and refresh.RESIDENT_TIMER_MS == 3600000);
    ck("service: worker argv --refresh", contains(cmd, "z98feed") and contains(cmd, "--refresh"));
    const log1 = file_raw("resident.log");
    ck("service: resident log records timer+spawn", contains(log1, "feed timer 3600000") and contains(log1, "feed spawn 4001"));
    resident.dispatchMessage(r, resident.WM_TIMER, 0, 0);
    ck("service: tick respawns/rearms", g_fake_spawn_count == 2 and contains(file_raw("resident.log"), "feed spawn 4002"));
    resetStore();
}

fn timedMockOpen(state: *void, url: []const u8, start_ms: u32, connect_ms: u32, total_ms: u32) http.HttpError!http.HttpTransport {
    _ = state;
    g_timed_calls += 1;
    if (g_timed_calls == 1) g_timed_start0 = start_ms;
    if (start_ms != g_timed_start0) g_timed_same_start = false;
    if (connect_ms != 10000) g_timed_connect_ok = false;
    if (total_ms != 30000) g_timed_total_ok = false;
    if (g_timed_force_timeout) return error.Timeout;
    return mock_http.open(&g_mock, url) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.ConnectFailed;
    };
}

fn resetTimed() void {
    g_timed_calls = 0;
    g_timed_start0 = 0;
    g_timed_same_start = true;
    g_timed_connect_ok = true;
    g_timed_total_ok = true;
    g_timed_force_timeout = false;
}

fn runRefreshTimed(filter: i32, quiet: bool, now: i64) i32 {
    resetWork();
    g_out_len = 0;
    g_err_len = 0;
    var o = refresh.Output{
        .ctx = nullVoid(),
        .out_fn = capOut,
        .err_fn = capErr,
    };
    var tf = refresh.TimedFactory{ .state = nullVoid(), .open_fn = timedMockOpen };
    return refresh.runTimed(&g_work_arena, ".", filter, quiet, now, "", &tf, &o);
}

fn testTimeoutContract() void {
    ck("timeout: plain connect cap 10s", plain_http.deadlineConnectMs(1000, 1000, 10000, 30000) == 10000);
    ck("timeout: plain remaining total tighter", plain_http.deadlineConnectMs(1000, 26000, 10000, 30000) == 5000);
    ck("timeout: plain total expired", plain_http.deadlineRemainingMs(1000, 31000, 30000) == 0);
    ck("timeout: tls connect cap 10s", tls_http.deadlineConnectMs(1000, 1000, 10000, 30000) == 10000);
    ck("timeout: tls remaining total tighter", tls_http.deadlineConnectMs(1000, 26000, 10000, 30000) == 5000);
    ck("timeout: tls total expired", tls_http.deadlineRemainingMs(1000, 31000, 30000) == 0);
    ck("timeout: constants 10s/30s", refresh.CONNECT_TIMEOUT_MS == 10000 and refresh.TOTAL_TIMEOUT_MS == 30000);

    var ts: plain_http.TimedState = undefined;
    plain_http.timedInit(&ts, &g_work_arena);
    var expired = false;
    plain_http.openTimed(&ts, "http://example.invalid/feed", 1, 10000, 30000) catch |e| {
        if (e == error.Timeout) expired = true;
    };
    ck("timeout: expired deadline stops before connect", expired);

    resetStore();
    addOne(URL_FEED, "RSS");
    resetFix();
    const redir = fixture("redirect_301.http");
    const rss = fixture("rss_two_items.http");
    var ex: [2]mock_http.Exchange = undefined;
    ex[0] = mock_http.Exchange{ .request = "", .response = redir };
    ex[1] = mock_http.Exchange{ .request = "", .response = rss };
    mockSetup(ex[0..2]);
    resetTimed();
    const rc = runRefreshTimed(-1, true, 1760000000);
    ck("timeout: timed redirect refresh ok", rc == 0);
    ck("timeout: timed open called per hop", g_timed_calls == 2);
    ck("timeout: connect cap 10s passed to timed open", g_timed_connect_ok);
    ck("timeout: total budget 30s passed to timed open", g_timed_total_ok);
    ck("timeout: same deadline start across redirect hops", g_timed_same_start);

    resetStore();
    addOne(URL_FEED, "RSS");
    mockSetup(ex[0..0]);
    resetTimed();
    g_timed_force_timeout = true;
    const rc2 = runRefreshTimed(-1, true, 1760000100);
    g_timed_force_timeout = false;
    ck("timeout: timed open Timeout -> exit 3", rc2 == 3);
    resetWork();
    var st: store.RefreshState = undefined;
    store.loadRefreshState(&g_work_arena, ".", &st) catch @panic("timeout state");
    ck("timeout: status transport", eq(st.feeds[0].status[0..st.feeds[0].status_len], "transport"));
    resetStore();
}
fn setupThreeFeedCaches() void {
    resetStore();
    addOne(URL_FEED, "A");
    addOne(URL_ATOM, "B");
    addOne(URL_THIRD, "C");
    var i: usize = 0;
    while (i < 3) : (i += 1) {
        var its: [1]store.Item = undefined;
        var idb: [8]u8 = undefined;
        var idn: usize = 0;
        app(idb[0..], &idn, "old");
        printU32To(idb[0..], &idn, @intCast(u32, i));
        its[0] = store.Item{ .id = idb[0..idn], .published_unix = -1, .flags = 0, .title = "T", .link = "L", .summary = "S" };
        resetWork();
        _ = store.saveCacheFitted(&g_work_arena, ".", @intCast(u32, i), its[0..1]) catch @panic("save txn cache");
    }
    resetWork();
    var st: store.RefreshState = undefined;
    store.stateInit(&st, 3);
    store.setFeedStatus(&st, 0, "ok", 0) catch @panic("st0");
    store.setFeedStatus(&st, 1, "malformed", 3) catch @panic("st1");
    store.setFeedStatus(&st, 2, "http", 2) catch @panic("st2");
    st.last_attempt_unix = 100;
    st.last_success_unix = 90;
    store.saveRefreshState(&g_work_arena, ".", &st) catch @panic("save state");
}

fn testIndexOverflow() void {
    resetStore();
    resetWork();
    var list: store.FeedList = undefined;
    const feeds_bad = "[feed.4294967296]\nid=x\nurl=http://example.test/x\ntitle=t\n";
    store_big.writeBig("feeds.ini", feeds_bad) catch @panic("write overflow feeds");
    var bad = false;
    store.loadFeeds(&g_work_arena, ".", &list) catch |e| {
        if (e == error.Malformed) bad = true;
    };
    ck("feeds.ini: overflowing feed index -> Malformed", bad);
    resetStore();
    resetWork();
    const feeds_bad2 = "[feed.999999999999999999999999]\nid=x\nurl=http://example.test/x\ntitle=t\n";
    store_big.writeBig("feeds.ini", feeds_bad2) catch @panic("write long overflow feeds");
    bad = false;
    store.loadFeeds(&g_work_arena, ".", &list) catch |e| {
        if (e == error.Malformed) bad = true;
    };
    ck("feeds.ini: huge digit index -> Malformed", bad);
    resetStore();
    resetWork();
    const state_bad = "version=1\nlast_attempt_unix=1\nlast_success_unix=1\nfeed.4294967296.last_status=ok\nfeed.4294967296.failures=0\n";
    store_big.writeBig("refresh.state", state_bad) catch @panic("write overflow state");
    var st: store.RefreshState = undefined;
    bad = false;
    store.loadRefreshState(&g_work_arena, ".", &st) catch |e| {
        if (e == error.Malformed) bad = true;
    };
    ck("refresh.state: overflowing feed index -> Malformed", bad);
    resetStore();
}

fn testRemoveFeedRollbackFailures() void {
    // Backup read failure aborts before any mutation.
    setupThreeFeedCaches();
    file_mod.writeAll("feed001.dat", "CORRUPT[crc32]\nhash=0x00000000\n") catch @panic("corrupt cache");
    resetWork();
    var read_err = false;
    store.removeFeed(&g_work_arena, ".", 0) catch |e| {
        if (e == error.CrcMismatch or e == error.ReadFailed) read_err = true;
    };
    ck("remove: cache backup read failure aborts", read_err);
    var list: store.FeedList = undefined;
    resetWork();
    store.loadFeeds(&g_work_arena, ".", &list) catch @panic("load feeds after read failure");
    ck("remove: read failure leaves feeds list intact", list.len == 3 and eq(list.feeds[0].url, URL_FEED) and eq(list.feeds[2].url, URL_THIRD));
    ck("remove: read failure leaves other caches intact", contains(readBody("feed000.dat"), "old0") and contains(readBody("feed002.dat"), "old2"));
    ck("remove: read failure leaves corrupt cache untouched", contains(file_raw("feed001.dat"), "CORRUPT"));
    resetStore();

    // Siblings shift with the cache set and last-set siblings are removed.
    setupThreeFeedCaches();
    file_mod.writeAll("feed000.bk", "BK0") catch @panic("bk0");
    file_mod.writeAll("feed001.bk", "BK1") catch @panic("bk1");
    file_mod.writeAll("feed002.bk", "BK2") catch @panic("bk2");
    file_mod.writeAll("feed002.tp", "TP2") catch @panic("tp2");
    resetWork();
    store.removeFeed(&g_work_arena, ".", 0) catch @panic("remove siblings");
    const bk0 = file_raw("feed000.bk");
    const bk1 = file_raw("feed001.bk");
    const tp1 = file_raw("feed001.tp");
    ck("remove: cache siblings renamed with shift", eq(bk0, "BK1") and eq(bk1, "BK2") and eq(tp1, "TP2"));
    ck("remove: last cache siblings removed", !file_mod.exists("feed002.bk") and !file_mod.exists("feed002.tp"));
    resetStore();

    // Rollback write failure is propagated, not swallowed.
    setupThreeFeedCaches();
    var io = store_big.StoreIo{ .write_fn = rfWrite, .remove_fn = rfRemove, .rename_fn = rfRename };
    g_rf_fail_rename = "feeds.tp";
    g_rf_fail_write = "feed000.tp";
    resetWork();
    var rollback_err = false;
    store.removeFeedWithIo(&g_work_arena, ".", 0, &io) catch |e| {
        if (e == error.WriteFailed) rollback_err = true;
    };
    g_rf_fail_rename = "";
    g_rf_fail_write = "";
    ck("remove: rollback write failure propagated", rollback_err);
    resetStore();
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    std.os.initArgs(argc, argv);
    if (std.os.argc() < 2) {
        out("usage: feed_test <fixtures_dir>\n");
        std.os.exit(2);
    }
    g_fixture_dir = std.os.argv(1);
    var cfg = std.gpa.gpaConfigTarget64();
    g_gpa = std.gpa.gpaInit(cfg) catch @panic("feed_test: gpa init failed");
    const work_ptr = std.gpa.gpaAlloc(&g_gpa, WORK_BUF, 8) orelse @panic("feed_test: work arena alloc failed");
    g_work_slice = work_ptr[0..WORK_BUF];
    g_work_arena = arena_mod.init(g_work_slice);

    testStoreBig();
    testFeedsIni();
    testCacheFormatAndId();
    testMergeAndEviction();
    testRefreshRecordedAndState();
    testUnreadAndPartialRetention();
    testRedirectsAndAuth();
    testGlobalBudgetAndCRCRefresh();
    testRemoveCacheAndStateTxn();
    testIndexOverflow();
    testRemoveFeedRollbackFailures();
    testServiceSpawn();
    testTimeoutContract();
    resetStore();
    _ = std.gpa.gpaFree(&g_gpa, work_ptr);
    if (g_fail != 0) {
        out("feed_test FAIL\n");
        std.os.exit(1);
    }
    out("feed_test ok\n");
}
