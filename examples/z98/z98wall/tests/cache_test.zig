// cache_test.zig — native collection/cache/config gate for z98wall.
//
// Headless Linux gate for examples/z98/z98wall/cache.zig. It covers:
//   * wall.ini defaults, exact keys, unknown-key ignore, keep clamp 1..50;
//   * MANIFEST.INI exact schema round-trip (version/next/keep and slot keys);
//   * new slot, duplicate id rejection, eviction by smallest fetched with a
//     tie at the lowest slot, next rotation, empty collection;
//   * corrupt/truncated manifest rejection (keeps the last wallpaper);
//   * CRC match/mismatch helper and the IMG000.* slot name helper.
//
// `cache_test selftest [DIR]` runs the assertions (default cwd).
// Fixture helpers used by tier_wall_collection.sh:
//   cache_test addslot DIR FILE ID       add a slot with the file's real CRC
//   cache_test addbadcrc DIR FILE ID     add a slot with a deliberately bad CRC
//   cache_test emptymanifest DIR         write an empty version=1 manifest
//   cache_test corrupt DIR               append an invalid [crc32] guard
//   cache_test shownext DIR              print `next=N`
//
// GREEN: prints `cache_test ok`, exits 0.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const parse_mod = @import("std_parse.zig");
const state_mod = @import("std_state.zig");
const cache = @import("../cache.zig");

const WORK_BYTES: usize = 65536;

var g_fail: u32 = 0;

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

fn has(body: []const u8, needle: []const u8) bool {
    if (std.str.indexOf(body, needle)) |_| return true;
    return false;
}


fn argAt(argv: [*][*]u8, i: usize) []const u8 {
    const p: [*]const u8 = @ptrCast([*]const u8, argv[i]);
    var n: usize = 0;
    while (p[n] != 0) : (n += 1) {}
    return p[0..n];
}

fn workPath(work: []const u8, name: []const u8, out: []u8) []const u8 {
    if (cache.join(work, name, out)) |p| return p;
    var i: usize = 0;
    while (i < name.len and i < out.len) : (i += 1) out[i] = name[i];
    return out[0..i];
}

fn runSelftest(work: []const u8) void {
    var cfg: cache.Config = undefined;
    cache.defaultConfig(&cfg);
    ck("cfg_default_mode", cfg.mode == cache.Mode.folder);
    ck("cfg_default_keep", cfg.keep == 5);
    ck("cfg_default_folder", eq(cache.folderSlice(&cfg), "C:\\PICS"));
    ck("cfg_default_collection", eq(cache.collectionSlice(&cfg), "COLLECT"));
    ck("cfg_default_url_empty", cache.manifestUrlSlice(&cfg).len == 0);
    ck("cfg_default_contact_empty", cache.httpContactSlice(&cfg).len == 0);

    const sample = "mode=collection\nfolder=C:\\PICS\ncollection=COLLECT\nkeep=5\nmanifest_url=\nhttp_contact=ops@example.com\nunknown=1\n";
    cache.parseConfig(sample, &cfg);
    ck("cfg_mode_collection", cfg.mode == cache.Mode.collection);
    ck("cfg_keep_5", cfg.keep == 5);
    ck("cfg_ignore_unknown", cfg.keep == 5);
    ck("cfg_url_empty", cache.manifestUrlSlice(&cfg).len == 0);
    ck("cfg_contact_value", eq(cache.httpContactSlice(&cfg), "ops@example.com"));

    cache.defaultConfig(&cfg);
    cache.parseConfig("mode=fetch\nkeep=0\n", &cfg);
    ck("cfg_mode_fetch", cfg.mode == cache.Mode.fetch);
    ck("cfg_keep_clamp_low", cfg.keep == 1);

    cache.defaultConfig(&cfg);
    cache.parseConfig("keep=99\n", &cfg);
    ck("cfg_keep_clamp_high", cfg.keep == 50);

    cache.defaultConfig(&cfg);
    cache.parseConfig("keep=abc\n", &cfg);
    ck("cfg_keep_bad_default", cfg.keep == 5);

    cache.defaultConfig(&cfg);
    cache.parseConfig("mode=folder\nfolder=C:\\PICS2\ncollection=COL2\nkeep=7\nmanifest_url=http://x/\n", &cfg);
    ck("cfg_mode_folder", cfg.mode == cache.Mode.folder);
    ck("cfg_keep_7", cfg.keep == 7);
    ck("cfg_folder_value", eq(cache.folderSlice(&cfg), "C:\\PICS2"));
    ck("cfg_collection_value", eq(cache.collectionSlice(&cfg), "COL2"));
    ck("cfg_url_value", eq(cache.manifestUrlSlice(&cfg), "http://x/"));

    var m: cache.Manifest = undefined;
    cache.emptyManifest(5, &m);
    ck("empty_next", m.next == 0);
    ck("empty_keep", m.keep == 5);
    if (cache.selectNext(&m)) |_| {
        ck("empty_select_none", false);
    } else {
        ck("empty_select_none", true);
    }

    if (cache.addSlotMeta(&m, "id-a", "IMG000.PNG", 0xDEADBEEF, "Title A", "Credit A", 800, 600, 1234, 2)) |s0| {
        ck("new_slot0", s0 == 0);
    } else {
        ck("new_slot0", false);
    }
    ck("new_fetched1", cache.slotFetched(&m, 0) == 1);
    ck("new_id", eq(cache.slotId(&m, 0), "id-a"));
    ck("new_file", eq(cache.slotFile(&m, 0), "IMG000.PNG"));
    ck("new_crc", cache.slotCrc(&m, 0) == 0xDEADBEEF);
    ck("new_title", eq(cache.slotTitle(&m, 0), "Title A"));
    ck("new_credit", eq(cache.slotCredit(&m, 0), "Credit A"));
    ck("new_width", cache.slotWidth(&m, 0) == 800);
    ck("new_height", cache.slotHeight(&m, 0) == 600);
    ck("new_bytes", cache.slotBytes(&m, 0) == 1234);
    ck("new_mime", cache.slotMime(&m, 0) == 2);

    if (cache.addSlot(&m, "id-b", "IMG001.JPG", 0x12345678, "Title B", "Credit B")) |s1| {
        ck("new_slot1", s1 == 1);
    } else {
        ck("new_slot1", false);
    }
    ck("new_fetched2", cache.slotFetched(&m, 1) == 2);
    ck("new_defaults", cache.slotWidth(&m, 1) == 0 and cache.slotHeight(&m, 1) == 0 and
        cache.slotBytes(&m, 1) == 0 and cache.slotMime(&m, 1) == 0);

    if (cache.addSlot(&m, "id-a", "IMG999.PNG", 0, "", "")) |_| {
        ck("dup_id_rejected", false);
    } else {
        ck("dup_id_rejected", true);
    }

    var body_store: [cache.MAX_MANIFEST_BYTES]u8 = undefined;
    if (cache.formatManifest(&m, body_store[0..])) |blen| {
        const body = body_store[0..blen];
        ck("schema_version", has(body, "version=1\n"));
        ck("schema_next", has(body, "next=0\n"));
        ck("schema_keep", has(body, "keep=5\n"));
        ck("schema_slot0", has(body, "[0]\n"));
        ck("schema_slot1", has(body, "[1]\n"));
        ck("schema_id", has(body, "id=id-a\n"));
        ck("schema_file", has(body, "file=IMG000.PNG\n"));
        ck("schema_crc", has(body, "crc=DEADBEEF\n"));
        ck("schema_fetched", has(body, "fetched=1\n"));
        ck("schema_title", has(body, "title=Title A\n"));
        ck("schema_credit", has(body, "credit=Credit A\n"));
        ck("schema_width", has(body, "width=800\n"));
        ck("schema_height", has(body, "height=600\n"));
        ck("schema_bytes", has(body, "bytes=1234\n"));
        ck("schema_mime", has(body, "mime=2\n"));
    } else {
        ck("schema_format", false);
    }

    ck("save_roundtrip", cache.saveManifest(work, &m));
    var m2: cache.Manifest = undefined;
    ck("load_roundtrip", cache.loadManifest(work, 5, &m2));
    ck("roundtrip_keep", m2.keep == 5);
    ck("roundtrip_next", m2.next == 0);
    ck("roundtrip_id1", eq(cache.slotId(&m2, 1), "id-b"));
    ck("roundtrip_crc1", cache.slotCrc(&m2, 1) == 0x12345678);
    ck("roundtrip_fetched1", cache.slotFetched(&m2, 1) == 2);
    ck("roundtrip_title1", eq(cache.slotTitle(&m2, 1), "Title B"));
    ck("roundtrip_width0", cache.slotWidth(&m2, 0) == 800);
    ck("roundtrip_height0", cache.slotHeight(&m2, 0) == 600);
    ck("roundtrip_bytes0", cache.slotBytes(&m2, 0) == 1234);
    ck("roundtrip_mime0", cache.slotMime(&m2, 0) == 2);
    ck("roundtrip_defaults1", cache.slotWidth(&m2, 1) == 0 and cache.slotMime(&m2, 1) == 0);

    var mpath: [cache.MAX_PATH]u8 = undefined;
    const mp = cache.manifestPath(work, mpath[0..]) orelse mpath[0..0];
    file_mod.writeAll(mp, "version=1\nnext=0\nkeep=5\n[crc32]\nhash=0x00000000\n") catch {};
    var mc: cache.Manifest = undefined;
    if (cache.loadManifest(work, 5, &mc)) {
        ck("corrupt_rejected", false);
    } else {
        ck("corrupt_rejected", true);
    }

    file_mod.writeAll(mp, "version=1\nnext=0\n") catch {};
    if (cache.loadManifest(work, 5, &mc)) {
        ck("truncated_rejected", false);
    } else {
        ck("truncated_rejected", true);
    }
    file_mod.remove(mp) catch {};

    var rot: cache.Manifest = undefined;
    cache.emptyManifest(5, &rot);
    _ = cache.addSlot(&rot, "r0", "IMG000.PNG", 0, "", "");
    _ = cache.addSlot(&rot, "r1", "IMG001.PNG", 0, "", "");
    if (cache.selectNext(&rot)) |a| ck("rotate0", a == 0 and rot.next == 1) else ck("rotate0", false);
    if (cache.selectNext(&rot)) |b| ck("rotate1", b == 1 and rot.next == 2) else ck("rotate1", false);
    if (cache.selectNext(&rot)) |c| ck("rotate_wrap", c == 0 and rot.next == 1) else ck("rotate_wrap", false);

    var ev: cache.Manifest = undefined;
    cache.emptyManifest(2, &ev);
    _ = cache.addSlot(&ev, "e0", "IMG000.PNG", 0, "", "");
    _ = cache.addSlot(&ev, "e1", "IMG001.PNG", 0, "", "");
    if (cache.addSlot(&ev, "e2", "IMG002.PNG", 0, "", "")) |slot| {
        ck("evict_min", slot == 0);
    } else {
        ck("evict_min", false);
    }
    ck("evict_id", eq(cache.slotId(&ev, 0), "e2"));
    ck("evict_kept1", eq(cache.slotId(&ev, 1), "e1"));

    var tie: cache.Manifest = undefined;
    cache.emptyManifest(2, &tie);
    _ = cache.addSlot(&tie, "t0", "IMG000.PNG", 0, "", "");
    _ = cache.addSlot(&tie, "t1", "IMG001.PNG", 0, "", "");
    tie.slots[0].fetched = 3;
    tie.slots[1].fetched = 3;
    if (cache.addSlot(&tie, "t2", "IMG002.PNG", 0, "", "")) |slot| {
        ck("evict_tie_lowest", slot == 0);
    } else {
        ck("evict_tie_lowest", false);
    }
    var pick: cache.Manifest = undefined;
    cache.emptyManifest(3, &pick);
    if (cache.nextFetchSlot(&pick)) |f0| {
        ck("fetch_slot_free0", f0 == 0);
    } else {
        ck("fetch_slot_free0", false);
    }
    _ = cache.addSlot(&pick, "p0", "IMG000.PNG", 0, "", "");
    _ = cache.addSlot(&pick, "p1", "IMG001.PNG", 0, "", "");
    if (cache.nextFetchSlot(&pick)) |f2| {
        ck("fetch_slot_free2", f2 == 2);
    } else {
        ck("fetch_slot_free2", false);
    }
    _ = cache.addSlot(&pick, "p2", "IMG002.PNG", 0, "", "");
    pick.slots[0].fetched = 9;
    pick.slots[1].fetched = 3;
    pick.slots[2].fetched = 7;
    if (cache.nextFetchSlot(&pick)) |old| {
        ck("fetch_slot_oldest", old == 1);
    } else {
        ck("fetch_slot_oldest", false);
    }

    var fm: cache.Manifest = undefined;
    cache.emptyManifest(2, &fm);
    _ = cache.addSlotMeta(&fm, "m0", "IMG000.PNG", 0xAA, "old", "c0", 1, 2, 3, 1);
    _ = cache.addSlotMeta(&fm, "m1", "IMG001.JPG", 0xBB, "keep", "c1", 4, 5, 6, 2);
    fm.slots[0].fetched = 5;
    fm.slots[1].fetched = 9;
    if (cache.addSlotMeta(&fm, "m2", "IMG000.JPG", 0xCC, "new", "c2", 10, 20, 30, 2)) |es| {
        ck("fetch_evict_oldest", es == 0);
    } else {
        ck("fetch_evict_oldest", false);
    }
    ck("fetch_evict_id", eq(cache.slotId(&fm, 0), "m2"));
    ck("fetch_evict_file", eq(cache.slotFile(&fm, 0), "IMG000.JPG"));
    ck("fetch_evict_crc", cache.slotCrc(&fm, 0) == 0xCC);
    ck("fetch_evict_title", eq(cache.slotTitle(&fm, 0), "new"));
    ck("fetch_evict_credit", eq(cache.slotCredit(&fm, 0), "c2"));
    ck("fetch_evict_width", cache.slotWidth(&fm, 0) == 10);
    ck("fetch_evict_height", cache.slotHeight(&fm, 0) == 20);
    ck("fetch_evict_bytes", cache.slotBytes(&fm, 0) == 30);
    ck("fetch_evict_mime", cache.slotMime(&fm, 0) == 2);
    ck("fetch_evict_fetched", cache.slotFetched(&fm, 0) == 10);
    ck("fetch_evict_kept", eq(cache.slotId(&fm, 1), "m1"));
    if (cache.addSlotMeta(&fm, "m1", "IMG999.PNG", 0, "", "", 0, 0, 0, 0)) |_| {
        ck("fetch_full_dup_rejected", false);
    } else {
        ck("fetch_full_dup_rejected", true);
    }

    var big: cache.Manifest = undefined;
    cache.emptyManifest(50, &big);
    var i: u32 = 0;
    while (i < 50) : (i += 1) {
        var nb: [16]u8 = undefined;
        const ids = parse_mod.utoa(nb[0..], i);
        _ = cache.addSlot(&big, ids, "IMG000.PNG", 0, "", "");
    }
    var used: u32 = 0;
    var k: u32 = 0;
    while (k < 50) : (k += 1) {
        if (cache.slotUsed(&big, k)) used += 1;
    }
    ck("keep_max_50", used == 50);
    if (cache.addSlot(&big, "overflow", "IMG049.PNG", 0, "", "")) |slot| {
        ck("keep_50_evict", slot == 0);
    } else {
        ck("keep_50_evict", false);
    }

    // >4 KB body exercises the non-std_state guard path: it must still
    // round-trip and a truncated file must be rejected, not partially parsed.
    const lt = "0123456789abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ";
    var large: cache.Manifest = undefined;
    cache.emptyManifest(50, &large);
    var j: u32 = 0;
    while (j < 50) : (j += 1) {
        var nb: [16]u8 = undefined;
        const ids = parse_mod.utoa(nb[0..], j);
        _ = cache.addSlot(&large, ids, "IMG000.PNG", 0, lt, lt);
    }
    var lpathbuf: [cache.MAX_PATH]u8 = undefined;
    const lpath = cache.manifestPath(work, lpathbuf[0..]) orelse lpathbuf[0..0];
    ck("large_save", cache.saveManifest(work, &large));
    var lstore: [32768]u8 = undefined;
    var lar = arena_mod.init(lstore[0..]);
    const lraw = file_mod.readAll(&lar, lpath) catch {
        std.io.write("cache_test: read failed\n");
        @exit(1);
    };
    ck("large_gt_4k", lraw.len > 4096);
    ck("large_guard", std.str.indexOf(lraw, "[crc32]") != null);
    var lm: cache.Manifest = undefined;
    ck("large_load", cache.loadManifest(work, 50, &lm));
    ck("large_keep", lm.keep == 50);
    ck("large_title49", eq(cache.slotTitle(&lm, 49), lt));

    var trunc: [5000]u8 = undefined;
    var t: usize = 0;
    while (t < 5000 and t < lraw.len) : (t += 1) trunc[t] = lraw[t];
    file_mod.writeAll(lpath, trunc[0..t]) catch {};
    ck("large_truncated_len", t == 5000);
    if (cache.loadManifest(work, 50, &lm)) {
        ck("large_truncated_rejected", false);
    } else {
        ck("large_truncated_rejected", true);
    }

    const bytes = "hello crc";
    const want = state_mod.crc32(bytes);
    ck("crc_match", cache.crcMatches(bytes, want));
    ck("crc_mismatch", !cache.crcMatches(bytes, want ^ 1));

    var fname: [24]u8 = undefined;
    if (cache.slotFileName(0, "PNG", fname[0..])) |n0| {
        ck("slotname0", eq(fname[0..n0], "IMG000.PNG"));
    } else {
        ck("slotname0", false);
    }
    if (cache.slotFileName(49, "JPG", fname[0..])) |n49| {
        ck("slotname49", eq(fname[0..n49], "IMG049.JPG"));
    } else {
        ck("slotname49", false);
    }

    var cleanup: [cache.MAX_PATH]u8 = undefined;
    const mpc = cache.manifestPath(work, cleanup[0..]) orelse cleanup[0..0];
    file_mod.remove(mpc) catch {};

    if (g_fail != 0) {
        std.io.write("cache_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("cache_test ok\n");
}

fn doAddslot(argc: i32, argv: [*][*]u8, bad_crc: bool) void {
    if (argc < 5) {
        std.io.write("usage: cache_test addslot DIR FILE ID\n");
        std.os.exit(2);
    }
    const dir = argAt(argv, 2);
    const name = argAt(argv, 3);
    const id = argAt(argv, 4);

    var store: [WORK_BYTES]u8 = undefined;
    var ar = arena_mod.init(store[0..]);
    var pathbuf: [cache.MAX_PATH]u8 = undefined;
    var path: []const u8 = pathbuf[0..0];
    if (cache.join(dir, name, pathbuf[0..])) |p| {
        path = p;
    } else {
        std.io.write("cache_test: path failed\n");
        std.os.exit(1);
    }
    const bytes = file_mod.readAll(&ar, path) catch {
        std.io.write("cache_test: read failed\n");
        @exit(1);
    };
    var crc = state_mod.crc32(bytes);
    if (bad_crc) crc = crc ^ 0xFFFFFFFF;

    var m: cache.Manifest = undefined;
    if (!cache.loadManifest(dir, 5, &m)) cache.emptyManifest(5, &m);
    if (cache.addSlot(&m, id, name, crc, "test", "z98")) |slot| {
        if (!cache.saveManifest(dir, &m)) {
            std.io.write("cache_test: save failed\n");
            std.os.exit(1);
        }
        std.io.write("slot=");
        std.io.printInt(@intCast(i32, slot));
        std.io.write("\n");
        std.os.exit(0);
    }
    std.io.write("cache_test: addslot failed\n");
    std.os.exit(1);
}

fn doEmptymanifest(argc: i32, argv: [*][*]u8) void {
    if (argc < 3) std.os.exit(2);
    const dir = argAt(argv, 2);
    var m: cache.Manifest = undefined;
    cache.emptyManifest(5, &m);
    if (!cache.saveManifest(dir, &m)) {
        std.io.write("cache_test: save failed\n");
        std.os.exit(1);
    }
    std.io.write("empty ok\n");
    std.os.exit(0);
}

fn doCorrupt(argc: i32, argv: [*][*]u8) void {
    if (argc < 3) std.os.exit(2);
    const dir = argAt(argv, 2);
    var pathbuf: [cache.MAX_PATH]u8 = undefined;
    var path: []const u8 = pathbuf[0..0];
    if (cache.manifestPath(dir, pathbuf[0..])) |p| {
        path = p;
    } else {
        std.os.exit(1);
    }
    file_mod.writeAll(path, "version=1\nnext=0\nkeep=5\n[crc32]\nhash=0x00000000\n") catch {
        std.os.exit(1);
    };
    std.io.write("corrupt ok\n");
    std.os.exit(0);
}

fn doShownext(argc: i32, argv: [*][*]u8) void {
    if (argc < 3) std.os.exit(2);
    const dir = argAt(argv, 2);
    var m: cache.Manifest = undefined;
    if (!cache.loadManifest(dir, 5, &m)) {
        std.io.write("next=ERR\n");
        std.os.exit(1);
    }
    std.io.write("next=");
    std.io.printInt(@intCast(i32, m.next));
    std.io.write("\n");
    std.os.exit(0);
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    if (argc >= 2) {
        const cmd = argAt(argv, 1);
        if (eq(cmd, "selftest")) {
            if (argc >= 3) runSelftest(argAt(argv, 2)) else runSelftest(".");
            return;
        }
        if (eq(cmd, "addslot")) {
            doAddslot(argc, argv, false);
            return;
        }
        if (eq(cmd, "addbadcrc")) {
            doAddslot(argc, argv, true);
            return;
        }
        if (eq(cmd, "emptymanifest")) {
            doEmptymanifest(argc, argv);
            return;
        }
        if (eq(cmd, "corrupt")) {
            doCorrupt(argc, argv);
            return;
        }
        if (eq(cmd, "shownext")) {
            doShownext(argc, argv);
            return;
        }
        std.io.write("usage: cache_test [selftest [DIR]|addslot DIR FILE ID|addbadcrc DIR FILE ID|emptymanifest DIR|corrupt DIR|shownext DIR]\n");
        std.os.exit(2);
    }
    runSelftest(".");
}
