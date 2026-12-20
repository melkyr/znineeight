// epub_test.zig — recorded native gate for z98epub import/library store (Task A5).
//
// Drives production book.zig/library.zig over deterministic locally authored
// EPUB fixtures (no live network/UI). Covers valid import metadata/TOC/spine
// extraction, index-based chapter files, library path/schema, duplicate policy
// (same-hash metadata update preserving progress/bookmarks; different-content
// same-title id ~1 suffix), remove record+dir, missing/corrupt container/OPF,
// traversal entries/hrefs, archive/chapter caps, runtime one-chapter reads,
// progress/bookmark i64 persistence, record CRC rejection, record/chapter
// rollback fault injection, list/open/search/listBookmarks API, and memory/cap
// metrics.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const state_mod = @import("std_state.zig");
const store_big = @import("../../common/store_big.zig");
const std_epub = @import("std_epub.zig");
const book = @import("../book.zig");
const library = @import("../library.zig");
const zgen = @import("../../../../repro/mi_matrix/stdlib_epub_zipgen.zig");
@cInclude("<std_os_prelude.h>");
@cInclude("<sys/stat.h>");
extern "c" fn rmdir(path: [*]const u8) i32;

const VALID_HASH: []const u8 = "56deecefe6fb257b2143043081b261c4d99d4b3cf73388ae61d8d3c095fa43c8";
const VALID_ID: []const u8 = "56deecef";
const DIFF_HASH: []const u8 = "cc163e9b75bac7aca0eb0ed9e1971ef2985178bd02545a55d934c3061ad7d665";
const DIFF_ID: []const u8 = "cc163e9b~1";
const VALID_SIZE: usize = 2709;

var g_fail: u32 = 0;
var g_fixture_dir: []const u8 = "";
var g_gpa: std.gpa.Gpa = undefined;
var g_work_ptr: [*]u8 = undefined;
var g_work_slice: []u8 = undefined;
var g_arena: arena_mod.Arena = undefined;
var g_clean_buf: [65536]u8 = undefined;
var g_clean_arena = arena_mod.init(g_clean_buf[0..]);
var g_file_buf: [65536]u8 = undefined;
var g_file_len: usize = 0;
var g_raw_a: [65536]u8 = undefined;
var g_raw_a_len: usize = 0;
var g_raw_b: [65536]u8 = undefined;
var g_raw_b_len: usize = 0;
var g_old_buf: [8192]u8 = undefined;
var g_old_len: usize = 0;
var g_peak: usize = 0;
var g_peak_cap_sized: usize = 0;
var g_peak_metadata_heavy: usize = 0;
var g_peak_worst_case: usize = 0;
var g_fail_rename_tp: bool = false;
var g_rem_fail_contains: []const u8 = "";
var g_rem_fail_rename_contains: []const u8 = "";
var g_rem_leave_contains: []const u8 = "";
var g_rem_fail_xhtml_at: u32 = 0;
var g_rem_xhtml_seen: u32 = 0;
var g_rem_fail_persist: bool = true;
var g_rem_fail_once: bool = false;
var g_big_title: [4096]u8 = undefined;
var g_big_author: [8192]u8 = undefined;
var g_empty_toc: [0]book.TocEntry = undefined;
var g_empty_bm: [0]book.Bookmark = undefined;
const BIG_HASH: []const u8 = "0000000000000000000000000000000000000000000000000000000000000000";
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

fn startsWith(s: []const u8, p: []const u8) bool {
    if (p.len > s.len) return false;
    return eq(s[0..p.len], p);
}

fn endsWith(s: []const u8, suffix: []const u8) bool {
    if (suffix.len > s.len) return false;
    return eq(s[s.len - suffix.len ..], suffix);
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
        if (@isWindows()) buf[at] = '\\';
        at += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        buf[at] = name[i];
        at += 1;
    }
    return buf[0..need];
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

fn emitMetric(name: []const u8, value: usize, threshold: usize) bool {
    out("METRIC ");
    out(name);
    out(" value=");
    printU64(@intCast(u64, value));
    out(" unit=bytes threshold=");
    printU64(@intCast(u64, threshold));
    if (value < threshold) out(" PASS\n") else out(" FAIL\n");
    return value < threshold;
}

fn gpaLive() usize {
    const s = std.gpa.gpaStats(&g_gpa);
    return s.small_bytes + s.medium_bytes + s.large_bytes;
}

fn samplePeak() usize {
    const l = gpaLive();
    if (l > g_peak) g_peak = l;
    return l;
}

fn trackPeak() void {
    _ = samplePeak();
}

fn readFixture(name: []const u8) []u8 {
    var pbuf: [512]u8 = undefined;
    const path = joinPath(g_fixture_dir, name, pbuf[0..]) orelse @panic("fixture path");
    var tiny: [1]u8 = undefined;
    var ta = arena_mod.init(tiny[0..]);
    var f = file_mod.open(&ta, path, file_mod.Mode.Read) catch @panic("fixture open");
    const sz = file_mod.size(&f) catch {
        file_mod.close(&f);
        @panic("fixture size");
    };
    if (sz < 0) {
        file_mod.close(&f);
        @panic("fixture size");
    }
    const n: usize = @intCast(usize, sz);
    const alloc_len: usize = if (n == 0) 1 else n;
    const p = std.gpa.gpaAlloc(&g_gpa, alloc_len, 8) orelse @panic("fixture alloc");
    var got: usize = 0;
    while (got < n) {
        const r = file_mod.read(&f, p[got..n]) catch {
            file_mod.close(&f);
            @panic("fixture read");
        };
        if (r == 0) break;
        got += r;
    }
    file_mod.close(&f);
    if (got != n) @panic("fixture short read");
    trackPeak();
    return p[0..n];
}

fn freeBuf(s: []u8) void {
    _ = std.gpa.gpaFree(&g_gpa, s);
}

fn readFileRaw(path: []const u8, dst: []u8, out_len: *usize) bool {
    const fd = std.io.fileOpen(path, false) orelse return false;
    var n: usize = 0;
    while (n < dst.len) {
        const r = std.io.fileRead(fd, dst[n..]);
        if (r == 0) break;
        n += r;
    }
    var extra: [1]u8 = undefined;
    const e = std.io.fileRead(fd, extra[0..]);
    std.io.fileClose(fd);
    if (e != 0) return false;
    out_len.* = n;
    return true;
}

fn fileContains(path: []const u8, needle: []const u8) bool {
    if (!readFileRaw(path, g_file_buf[0..], &g_file_len)) return false;
    return contains(g_file_buf[0..g_file_len], needle);
}

fn readWhole(path: []const u8) []const u8 {
    if (!readFileRaw(path, g_file_buf[0..], &g_file_len)) return "";
    return g_file_buf[0..g_file_len];
}

fn testWrite(path: []const u8, data: []const u8) file_mod.FileError!void {
    return file_mod.writeAll(path, data);
}

fn testRemove(path: []const u8) file_mod.FileError!void {
    return file_mod.remove(path);
}

fn testRename(old_path: []const u8, new_path: []const u8) file_mod.FileError!void {
    if (g_fail_rename_tp and endsWith(old_path, ".tp")) return error.RenameFailed;
    return file_mod.rename(old_path, new_path);
}

fn testIo() state_mod.StateIo {
    return state_mod.StateIo{
        .write_fn = testWrite,
        .remove_fn = testRemove,
        .rename_fn = testRename,
    };
}

fn rmdirBest(path: []const u8) void {
    var b: [512]u8 = undefined;
    if (path.len + 1 > b.len) return;
    var i: usize = 0;
    while (i < path.len) : (i += 1) b[i] = path[i];
    b[path.len] = 0;
    if (@isWindows()) {
        _ = path;
    } else {
        _ = rmdir(@ptrCast([*]const u8, &b[0]));
    }
}

fn removeTreeInner(dir: []const u8) void {
    if (!file_mod.exists(dir)) return;
    var d = file_mod.openDir(&g_clean_arena, dir) catch {
        file_mod.remove(dir) catch {};
        return;
    };
    while (file_mod.readDir(&g_clean_arena, &d) catch null) |e| {
        if (eq(e.name, ".") or eq(e.name, "..")) continue;
        var pbuf: [512]u8 = undefined;
        const p = joinPath(dir, e.name, pbuf[0..]) orelse continue;
        if (e.is_dir) {
            removeTreeInner(p);
        } else {
            file_mod.remove(p) catch {};
        }
    }
    file_mod.closeDir(&d);
    rmdirBest(dir);
}

fn cleanLibrary() void {
    arena_mod.reset(&g_clean_arena);
    var root: [64]u8 = undefined;
    var n: usize = 0;
    while (n < library.LIBRARY_DIR.len) : (n += 1) root[n] = library.LIBRARY_DIR[n];
    removeTreeInner(root[0..n]);
}

fn fileExistsForBase(base: []const u8, name: []const u8) bool {
    var pbuf: [512]u8 = undefined;
    const p = joinPath(base, name, pbuf[0..]) orelse return false;
    return file_mod.exists(p);
}

fn pathRecord(base: []const u8, slot: u32) bool {
    var b: [512]u8 = undefined;
    const p = library.recordPath(base, slot, b[0..]) orelse return false;
    return file_mod.exists(p);
}

fn pathBookDir(base: []const u8, slot: u32) bool {
    var b: [512]u8 = undefined;
    const p = library.bookDirPath(base, slot, b[0..]) orelse return false;
    return file_mod.exists(p);
}

fn importErrorCode(archive: []const u8) u8 {
    _ = library.importBytes(&g_arena, ".", archive) catch |e| {
        if (e == error.BadEpub) return 1;
        if (e == error.OutOfMemory) return 2;
        return 3;
    };
    return 0;
}

fn openErrorCode(slot: u32) u8 {
    _ = library.open(&g_arena, ".", slot) catch |e| {
        if (e == error.CrcMismatch) return 2;
        if (e == error.NotFound) return 3;
        return 1;
    };
    return 0;
}

fn updateProgressErrorCode(slot: u32, offset: i64) u8 {
    library.updateProgress(&g_arena, ".", slot, offset) catch |e| {
        if (e == error.CrcMismatch) return 2;
        if (e == error.NotFound) return 3;
        if (e == error.RenameFailed) return 4;
        return 1;
    };
    return 0;
}

fn updateProgressWithErrorCode(slot: u32, offset: i64, io: *const state_mod.StateIo) u8 {
    library.updateProgressWith(&g_arena, ".", slot, offset, io) catch |e| {
        if (e == error.RenameFailed) return 4;
        if (e == error.CrcMismatch) return 2;
        return 1;
    };
    return 0;
}

fn addBookmarkWithErrorCode(slot: u32, offset: i64, label: []const u8, io: *const state_mod.StateIo) u8 {
    library.addBookmarkWith(&g_arena, ".", slot, offset, label, io) catch |e| {
        if (e == error.RenameFailed) return 4;
        if (e == error.CrcMismatch) return 2;
        return 1;
    };
    return 0;
}

fn writeChapterWithErrorCode(io: *const state_mod.StateIo, path: []const u8, data: []const u8) u8 {
    library.writeChapterWith(io, path, data) catch |e| {
        if (e == error.RenameFailed) return 4;
        if (e == error.WriteFailed) return 2;
        return 1;
    };
    return 0;
}

fn doImport(archive: []const u8, out_res: *library.ImportResult) bool {
    const r = library.importBytes(&g_arena, ".", archive) catch return false;
    out_res.* = r;
    return true;
}

fn doOpen(slot: u32, out_rec: *book.BookRecord) bool {
    const r = library.open(&g_arena, ".", slot) catch return false;
    out_rec.* = r;
    return true;
}

fn doList(out_items: *[]book.BookSummary) bool {
    const r = library.list(&g_arena, ".") catch return false;
    out_items.* = r;
    return true;
}

fn doSearch(query: []const u8, out_items: *[]book.BookSummary) bool {
    const r = library.search(&g_arena, ".", query) catch return false;
    out_items.* = r;
    return true;
}

fn doListBookmarks(slot: u32, out_items: *[]const book.Bookmark) bool {
    const r = library.listBookmarks(&g_arena, ".", slot) catch return false;
    out_items.* = r;
    return true;
}

fn readChapterStr(slot: u32, idx: u32, out_len: *usize) ?[]const u8 {
    const raw = library.readChapter(&g_arena, ".", slot, idx) catch return null;
    out_len.* = raw.len;
    return raw;
}

fn testPathSchemaAndValidImport() void {
    cleanLibrary();
    var res = library.ImportResult{ .slot = 99, .id = "", .updated = false };
    const archive = readFixture("valid.epub");
    arena_mod.reset(&g_arena);
    const imported = doImport(archive, &res);
    ck("valid import succeeds", imported);
    ck("valid import slot 0 not updated", imported and res.slot == 0 and !res.updated);
    ck("valid import id first 8 sha256", imported and eq(res.id, VALID_ID));

    var rbuf: [512]u8 = undefined;
    var bbuf: [512]u8 = undefined;
    var cbuf0: [512]u8 = undefined;
    var cbuf1: [512]u8 = undefined;
    const recp = library.recordPath(".", 0, rbuf[0..]) orelse "";
    const bdir = library.bookDirPath(".", 0, bbuf[0..]) orelse "";
    const ch0p = library.chapterPath(".", 0, 0, cbuf0[0..]) orelse "";
    const ch1p = library.chapterPath(".", 0, 1, cbuf1[0..]) orelse "";
    if (@isWindows()) {
        ck("path schema record book000.ini under LIBRARY", endsWith(recp, "LIBRARY\\book000.ini"));
        ck("path schema book dir LIBRARY\\book000", endsWith(bdir, "LIBRARY\\book000"));
        ck("path schema chapter index-based chNNN.xhtml", endsWith(ch0p, "LIBRARY\\book000\\ch000.xhtml"));
    } else {
        ck("path schema record book000.ini under LIBRARY", eq(recp, "LIBRARY/book000.ini"));
        ck("path schema book dir LIBRARY/book000", eq(bdir, "LIBRARY/book000"));
        ck("path schema chapter index-based chNNN.xhtml", eq(ch0p, "LIBRARY/book000/ch000.xhtml") and eq(ch1p, "LIBRARY/book000/ch001.xhtml"));
    }
    ck("record file created", file_mod.exists(recp));
    ck("chapter dir created", file_mod.exists(bdir));
    ck("chapters extracted in spine order and linear=no skipped",
        file_mod.exists(ch0p) and file_mod.exists(ch1p) and !fileExistsForBase(bdir, "ch002.xhtml"));
    ck("chapter 0 is spine first (ch1)", contains(readWhole(ch0p), "Alpha chapter one."));
    ck("chapter 1 is spine second (ch2)", contains(readWhole(ch1p), "Beta chapter two."));
    ck("no archive copy stored in library",
        !fileExistsForBase("LIBRARY", "valid.epub") and !fileExistsForBase(bdir, "book.epub"));

    const raw_record = readWhole(recp);
    ck("record has std_state CRC tail", contains(raw_record, "[crc32]\nhash=0x"));
    ck("record schema id/hash/title/author/size/chapter_count/toc/progress",
        contains(raw_record, "id=56deecef\n") and
        contains(raw_record, "hash=56deecefe6fb257b2143043081b261c4d99d4b3cf73388ae61d8d3c095fa43c8\n") and
        contains(raw_record, "title=Test Book\n") and
        contains(raw_record, "author=Alice Author, Bob Writer\n") and
        contains(raw_record, "size=2709\n") and
        contains(raw_record, "chapter_count=2\n") and
        contains(raw_record, "toc_count=2\n") and
        contains(raw_record, "toc.0.title=Chapter One\n") and
        contains(raw_record, "toc.1.chapter=1\n") and
        contains(raw_record, "[progress]\noffset=0\n") and
        !contains(raw_record, "ch002"));

    var rec: book.BookRecord = undefined;
    const opened = doOpen(0, &rec);
    ck("library open record", opened and eq(rec.id, VALID_ID) and eq(rec.hash, VALID_HASH));
    ck("open metadata/title/author/size/count",
        opened and eq(rec.title, "Test Book") and eq(rec.author, "Alice Author, Bob Writer") and
        rec.size == VALID_SIZE and rec.chapter_count == 2);
    ck("open toc persisted", opened and rec.toc.len == 2 and eq(rec.toc[0].title, "Chapter One") and
        eq(rec.toc[1].title, "Chapter Two") and rec.toc[0].chapter == 0 and rec.toc[1].chapter == 1 and
        rec.toc[0].depth == 0);
    ck("open default progress/bookmarks", opened and rec.progress == 0 and rec.bookmarks.len == 0);

    arena_mod.reset(&g_arena);
    var items: []book.BookSummary = undefined;
    const listed = doList(&items);
    ck("library list returns one book", listed and items.len == 1 and items[0].slot == 0 and
        eq(items[0].title, "Test Book") and eq(items[0].author, "Alice Author, Bob Writer") and
        items[0].size == VALID_SIZE and items[0].chapter_count == 2 and items[0].progress == 0 and
        items[0].bookmark_count == 0);
    arena_mod.reset(&g_arena);
    var s1: []book.BookSummary = undefined;
    if (doSearch("test", &s1)) {
        ck("search case-insensitive title", s1.len == 1 and eq(s1[0].id, VALID_ID));
    } else {
        ck("search case-insensitive title", false);
    }
    arena_mod.reset(&g_arena);
    var s2: []book.BookSummary = undefined;
    if (doSearch("WRITER", &s2)) {
        ck("search author", s2.len == 1 and s2[0].slot == 0);
    } else {
        ck("search author", false);
    }
    arena_mod.reset(&g_arena);
    var s3: []book.BookSummary = undefined;
    if (doSearch("no-such-book", &s3)) {
        ck("search miss returns empty", s3.len == 0);
    } else {
        ck("search miss returns empty", false);
    }

    arena_mod.reset(&g_arena);
    var clen: usize = 0;
    const c0 = readChapterStr(0, 0, &clen);
    ck("readChapter 0 one chapter file", c0 != null and contains(c0 orelse "", "Alpha chapter one."));
    arena_mod.reset(&g_arena);
    const c1 = readChapterStr(0, 1, &clen);
    ck("readChapter 1 second chapter", c1 != null and contains(c1 orelse "", "Beta chapter two."));
    arena_mod.reset(&g_arena);
    const c2 = readChapterStr(0, 2, &clen);
    ck("readChapter missing -> null", c2 == null);

    freeBuf(archive);
    cleanLibrary();
    arena_mod.reset(&g_arena);
}

fn tamperTitleExpected() void {
    var rbuf: [512]u8 = undefined;
    const recp = library.recordPath(".", 0, rbuf[0..]) orelse return;
    const body = store_big.readBig(&g_arena, recp) catch return;
    if (body.len > 32768) return;
    const repl: []const u8 = "title=Bad Title";
    var tmp: [32768]u8 = undefined;
    var n: usize = 0;
    var i: usize = 0;
    while (i < body.len) : (i += 1) {
        if (i + 15 <= body.len and eq(body[i .. i + 15], "title=Test Book")) {
            var k: usize = 0;
            while (k < repl.len) : (k += 1) {
                tmp[n] = repl[k];
                n += 1;
            }
            i += 14;
        } else {
            tmp[n] = body[i];
            n += 1;
        }
    }
    store_big.writeBig(recp, tmp[0..n]) catch {};
}

fn testDuplicateAndRemovePolicy() void {
    cleanLibrary();
    var res = library.ImportResult{ .slot = 99, .id = "", .updated = false };
    var archive = readFixture("valid.epub");
    arena_mod.reset(&g_arena);
    ck("duplicate setup import valid", doImport(archive, &res));
    arena_mod.reset(&g_arena);
    library.updateProgress(&g_arena, ".", 0, 123) catch {};
    arena_mod.reset(&g_arena);
    library.addBookmark(&g_arena, ".", 0, 45, "Marker") catch {};
    freeBuf(archive);

    // Tamper record metadata; same-hash re-import must refresh metadata while
    // preserving progress/bookmarks and the existing slot/id.
    arena_mod.reset(&g_arena);
    tamperTitleExpected();
    arena_mod.reset(&g_arena);
    archive = readFixture("valid.epub");
    var res2 = library.ImportResult{ .slot = 99, .id = "", .updated = false };
    const imp2 = doImport(archive, &res2);
    ck("same-hash reimport updated same slot/id", imp2 and res2.slot == 0 and res2.updated and eq(res2.id, VALID_ID));
    ck("same-hash reimport does not duplicate record", doListWrapCount() == 1 and !pathRecord(".", 1));
    arena_mod.reset(&g_arena);
    var rec: book.BookRecord = undefined;
    const opened = doOpen(0, &rec);
    ck("same-hash metadata refreshed", opened and eq(rec.title, "Test Book"));
    ck("same-hash preserves progress and bookmarks", opened and rec.progress == 123 and
        rec.bookmarks.len == 1 and rec.bookmarks[0].offset == 45 and eq(rec.bookmarks[0].label, "Marker"));
    freeBuf(archive);

    archive = readFixture("same_title_diff.epub");
    arena_mod.reset(&g_arena);
    var res3 = library.ImportResult{ .slot = 99, .id = "", .updated = false };
    ck("different-content same-title import succeeds", doImport(archive, &res3));
    ck("different-content same-title gets slot 1", res3.slot == 1 and !res3.updated);
    ck("different-content same-title id suffix ~1", eq(res3.id, DIFF_ID));
    var rbuf1: [512]u8 = undefined;
    const rec1p = library.recordPath(".", 1, rbuf1[0..]) orelse "";
    ck("different-content hash", contains(readWhole(rec1p), DIFF_HASH));
    ck("record book001.ini created", pathRecord(".", 1) and fileExistsForBase("LIBRARY", "book001.ini"));
    ck("second book dir/chapter created", pathBookDir(".", 1) and chapterExists(1, 0));
    arena_mod.reset(&g_arena);
    var rec1: book.BookRecord = undefined;
    const opened1 = doOpen(1, &rec1);
    ck("second book metadata", opened1 and eq(rec1.title, "Test Book") and eq(rec1.author, "Carol Other") and rec1.chapter_count == 1);
    arena_mod.reset(&g_arena);
    var both: []book.BookSummary = undefined;
    if (doSearch("Test Book", &both)) {
        ck("search returns both same-title books", both.len == 2);
    } else {
        ck("search returns both same-title books", false);
    }
    arena_mod.reset(&g_arena);
    var res4 = library.ImportResult{ .slot = 99, .id = "", .updated = false };
    const imp4 = doImport(archive, &res4);
    ck("same-title same-hash reimport updates", imp4 and res4.slot == 1 and res4.updated and eq(res4.id, DIFF_ID) and doListWrapCount() == 2);
    freeBuf(archive);

    // Remove deletes record (plus siblings) and chapter directory.
    var rbuf: [512]u8 = undefined;
    var bbuf: [512]u8 = undefined;
    const rec0 = library.recordPath(".", 0, rbuf[0..]) orelse "";
    const dir0 = library.bookDirPath(".", 0, bbuf[0..]) orelse "";
    arena_mod.reset(&g_arena);
    var removed = false;
    library.remove(&g_arena, ".", 0) catch {};
    removed = !file_mod.exists(rec0) and !file_mod.exists(dir0);
    ck("remove deletes record and dir", removed and !fileExistsForBase("LIBRARY", "book000.bk") and
        !fileExistsForBase("LIBRARY", "book000.tp"));
    ck("remove leaves other book listed", doListWrapCount() == 1);
    arena_mod.reset(&g_arena);
    library.remove(&g_arena, ".", 1) catch {};
    ck("remove second book leaves empty list", doListWrapCount() == 0);

    // Slot 0 is reusable once freed.
    archive = readFixture("valid.epub");
    arena_mod.reset(&g_arena);
    var res5 = library.ImportResult{ .slot = 99, .id = "", .updated = false };
    ck("reimport after remove reuses slot 0", doImport(archive, &res5) and res5.slot == 0 and eq(res5.id, VALID_ID));
    freeBuf(archive);
    cleanLibrary();
    arena_mod.reset(&g_arena);
}


fn chapterExists(slot: u32, idx: u32) bool {
    var cbuf: [512]u8 = undefined;
    const p = library.chapterPath(".", slot, idx, cbuf[0..]) orelse return false;
    return file_mod.exists(p);
}

fn doListWrapCount() usize {
    arena_mod.reset(&g_arena);
    var items: []book.BookSummary = undefined;
    if (!doList(&items)) return 9999;
    const n = items.len;
    arena_mod.reset(&g_arena);
    return n;
}

fn testCorruptContainerOpfAndTraversal() void {
    cleanLibrary();
    const names = [_][]const u8{
        "missing_container.epub",
        "corrupt_container.epub",
        "missing_opf.epub",
        "corrupt_opf.epub",
        "traversal_entry.epub",
        "traversal_href.epub",
    };
    const labels = [_][]const u8{
        "missing container rejected BadEpub",
        "corrupt container rejected BadEpub",
        "missing OPF rejected BadEpub",
        "corrupt OPF rejected BadEpub",
        "traversal entry rejected BadEpub",
        "traversal href rejected BadEpub",
    };
    var i: usize = 0;
    while (i < names.len) : (i += 1) {
        const archive = readFixture(names[i]);
        arena_mod.reset(&g_arena);
        const code = importErrorCode(archive);
        ck(labels[i], code == 1);
        ck("rejected import leaves no record/dir", !pathRecord(".", 0) and !pathBookDir(".", 0));
        freeBuf(archive);
    }
    ck("traversal wrote no external file", !file_mod.exists("evil.xhtml") and !file_mod.exists("../evil.xhtml"));
    cleanLibrary();
    arena_mod.reset(&g_arena);
}

fn testCapsAndRuntimeOneChapter() void {
    cleanLibrary();
    ck("archive cap 2 MiB constant", std_epub.EPUB_ARCHIVE_MAX == 2 * 1024 * 1024);
    ck("chapter cap 1 MiB constant", std_epub.EPUB_CHAPTER_MAX == 1024 * 1024);

    const over_len = std_epub.EPUB_ARCHIVE_MAX + 1;
    const p = std.gpa.gpaAlloc(&g_gpa, over_len, 8) orelse @panic("oversize alloc");
    trackPeak();
    p[0] = 0;
    p[1] = 0;
    const over_slice = p[0..over_len];
    arena_mod.reset(&g_arena);
    ck("archive over 2 MiB rejected BadEpub", importErrorCode(over_slice) == 1);
    ck("archive cap rejection writes nothing", !pathRecord(".", 0) and !pathBookDir(".", 0));
    _ = std.gpa.gpaFree(&g_gpa, p);

    const big = readFixture("chapter_too_big.epub");
    arena_mod.reset(&g_arena);
    ck("chapter over 1 MiB rejected BadEpub", importErrorCode(big) == 1);
    ck("chapter cap rejection rolls back record/dir", !pathRecord(".", 0) and !pathBookDir(".", 0));
    freeBuf(big);

    const archive = readFixture("valid.epub");
    arena_mod.reset(&g_arena);
    var res = library.ImportResult{ .slot = 99, .id = "", .updated = false };
    ck("cap setup valid import", doImport(archive, &res));
    freeBuf(archive);
    arena_mod.reset(&g_arena);
    var clen: usize = 0;
    const c0 = readChapterStr(0, 0, &clen);
    const used = g_arena.used;
    ck("runtime read loads one chapter only", c0 != null and used < 8192 and contains(c0 orelse "", "Alpha chapter one."));
    arena_mod.reset(&g_arena);
    const bad_idx = readChapterStr(0, library.MAX_CHAPTERS, &clen);
    ck("chapter index over 3-digit cap rejected", bad_idx == null);
    cleanLibrary();
    arena_mod.reset(&g_arena);
}

fn testCapSizedAndMetadataHeavy() void {
    cleanLibrary();
    ck("workspace + 2 MiB archive <5MiB import budget",
        library.WORK_ARENA_BYTES + std_epub.EPUB_ARCHIVE_MAX < 5242880);

    // Valid cap-sized archive (~2 MiB) with a 1,000,000-byte chapter.
    const cap = readFixture("cap_sized.epub");
    g_peak_cap_sized = samplePeak();
    ck("cap-sized fixture near 2 MiB cap", cap.len > 2 * 1024 * 1024 - 65536 and cap.len <= std_epub.EPUB_ARCHIVE_MAX);
    arena_mod.reset(&g_arena);
    var cap_res = library.ImportResult{ .slot = 99, .id = "", .updated = false };
    const cap_ok = doImport(cap, &cap_res);
    const cap_after = samplePeak();
    if (cap_after > g_peak_cap_sized) g_peak_cap_sized = cap_after;
    ck("cap-sized valid archive import succeeds", cap_ok and cap_res.slot == 0 and eq(cap_res.id, "d4199148"));
    ck("cap-sized record/chapter created", pathRecord(".", 0) and chapterExists(0, 0));
    ck("cap-sized honest import peak <5MiB", g_peak_cap_sized < 5242880);
    arena_mod.reset(&g_arena);
    var cap_len: usize = 0;
    const cap_ch = readChapterStr(0, 0, &cap_len);
    const runtime_used = g_arena.used;
    ck("cap-sized chapter extracted full length", cap_ch != null and cap_len == 1000000 and contains(cap_ch orelse "", "Cap Sized Chapter"));
    ck("runtime chapter read peak <3MiB", runtime_used < 3145728);
    freeBuf(cap);
    cleanLibrary();
    arena_mod.reset(&g_arena);

    // Valid metadata-heavy archive (large manifest/entry names/OPF; small TOC).
    const heavy = readFixture("metadata_heavy.epub");
    g_peak_metadata_heavy = samplePeak();
    arena_mod.reset(&g_arena);
    var heavy_res = library.ImportResult{ .slot = 99, .id = "", .updated = false };
    const heavy_ok = doImport(heavy, &heavy_res);
    const heavy_after = samplePeak();
    if (heavy_after > g_peak_metadata_heavy) g_peak_metadata_heavy = heavy_after;
    ck("metadata-heavy valid archive import succeeds", heavy_ok and heavy_res.slot == 0 and eq(heavy_res.id, "7fbe5ae4"));
    ck("metadata-heavy record/chapters created", pathRecord(".", 0) and chapterExists(0, 0) and chapterExists(0, 3));
    ck("metadata-heavy honest import peak <5MiB", g_peak_metadata_heavy < 5242880);
    arena_mod.reset(&g_arena);
    var heavy_rec: book.BookRecord = undefined;
    const heavy_opened = doOpen(0, &heavy_rec);
    ck("metadata-heavy metadata/toc persisted", heavy_opened and eq(heavy_rec.title, "Metadata Heavy Book") and
        heavy_rec.chapter_count == 4 and heavy_rec.toc.len == 64);
    freeBuf(heavy);
    cleanLibrary();
    arena_mod.reset(&g_arena);
}

fn testWorstCaseValidImport() void {
    cleanLibrary();
    const worst = readFixture("worst_case.epub");
    g_peak_worst_case = samplePeak();
    ck("worst-case 2MiB-resource fixture compressed under archive cap",
        worst.len == 7380 and worst.len <= std_epub.EPUB_ARCHIVE_MAX);
    arena_mod.reset(&g_arena);
    var worst_res = library.ImportResult{ .slot = 99, .id = "", .updated = false };
    const worst_ok = doImport(worst, &worst_res);
    const worst_after = samplePeak();
    if (worst_after > g_peak_worst_case) g_peak_worst_case = worst_after;
    ck("worst-case valid archive import succeeds", worst_ok and worst_res.slot == 0 and eq(worst_res.id, "5d650652"));
    ck("worst-case record/chapter created", pathRecord(".", 0) and chapterExists(0, 0));
    ck("worst-case honest import peak <5MiB", g_peak_worst_case < 5242880);
    var rbuf: [512]u8 = undefined;
    const rp = library.recordPath(".", 0, rbuf[0..]) orelse "";
    const raw_record = readWhole(rp);
    ck("worst-case schema/metadata persisted",
        contains(raw_record, "hash=5d650652d9ec23cf138c79c2f6fbf1d70f3dcb4370aac40c3b32e2918737bf55\n") and
        contains(raw_record, "title=Worst Case\n") and
        contains(raw_record, "author=Cap Author\n") and
        contains(raw_record, "size=7380\n") and
        contains(raw_record, "chapter_count=1\n") and
        contains(raw_record, "toc_count=1\n") and
        contains(raw_record, "toc.0.title=Start\n"));
    arena_mod.reset(&g_arena);
    var rec: book.BookRecord = undefined;
    const opened = doOpen(0, &rec);
    ck("worst-case open metadata/toc", opened and eq(rec.title, "Worst Case") and eq(rec.author, "Cap Author") and
        rec.chapter_count == 1 and rec.toc.len == 1 and eq(rec.toc[0].title, "Start"));
    arena_mod.reset(&g_arena);
    var clen: usize = 0;
    const ch = readChapterStr(0, 0, &clen);
    const runtime_used = g_arena.used;
    ck("worst-case chapter extracted", ch != null and contains(ch orelse "", "Worst chapter"));
    ck("worst-case runtime chapter read <3MiB", runtime_used < 3145728);
    freeBuf(worst);
    cleanLibrary();
    arena_mod.reset(&g_arena);
}

fn testProgressBookmarkCrcRollback() void {
    cleanLibrary();
    var res = library.ImportResult{ .slot = 99, .id = "", .updated = false };
    const archive = readFixture("valid.epub");
    arena_mod.reset(&g_arena);
    ck("progress setup valid import", doImport(archive, &res));
    freeBuf(archive);

    arena_mod.reset(&g_arena);
    const large_off: i64 = 4294967297;
    library.updateProgress(&g_arena, ".", 0, large_off) catch {};
    arena_mod.reset(&g_arena);
    library.addBookmark(&g_arena, ".", 0, 123, "Chapter One") catch {};
    arena_mod.reset(&g_arena);
    library.addBookmark(&g_arena, ".", 0, large_off, "Later, with spaces") catch {};
    arena_mod.reset(&g_arena);
    var rec: book.BookRecord = undefined;
    const opened = doOpen(0, &rec);
    ck("progress offset i64 roundtrip", opened and rec.progress == large_off);
    ck("bookmarks list offset+label", opened and rec.bookmarks.len == 2 and
        rec.bookmarks[0].offset == 123 and eq(rec.bookmarks[0].label, "Chapter One") and
        rec.bookmarks[1].offset == large_off and eq(rec.bookmarks[1].label, "Later, with spaces"));
    arena_mod.reset(&g_arena);
    var bms: []const book.Bookmark = undefined;
    if (doListBookmarks(0, &bms)) {
        ck("listBookmarks API returns stored list", bms.len == 2 and bms[1].offset == large_off and
            eq(bms[1].label, "Later, with spaces"));
    } else {
        ck("listBookmarks API returns stored list", false);
    }
    var rbuf: [512]u8 = undefined;
    const recp = library.recordPath(".", 0, rbuf[0..]) orelse "";
    ck("record schema stores progress/bookmarks with CRC",
        fileContains(recp, "offset=4294967297\n") and
        fileContains(recp, "[bookmark.0]\noffset=123\nlabel=Chapter One\n") and
        fileContains(recp, "[bookmark.1]\noffset=4294967297\nlabel=Later, with spaces\n") and
        fileContains(recp, "[crc32]\nhash=0x"));

    // CRC rejection: corrupt body byte; open/update must report CrcMismatch
    // and leave the corrupt record untouched.
    if (readFileRaw(recp, g_raw_a[0..], &g_raw_a_len)) {
        var i: usize = 0;
        while (i < g_raw_a_len) : (i += 1) g_raw_b[i] = g_raw_a[i];
        g_raw_b_len = g_raw_a_len;
        if (g_raw_b_len > 2) {
            g_raw_b[2] = if (g_raw_b[2] == 'x') 'y' else 'x';
        }
        file_mod.writeAll(recp, g_raw_b[0..g_raw_b_len]) catch {};
        arena_mod.reset(&g_arena);
        ck("corrupt record CRC rejected by open", openErrorCode(0) == 2);
        arena_mod.reset(&g_arena);
        ck("corrupt record CRC rejected by updateProgress", updateProgressErrorCode(0, 456) == 2);
        const after = readWhole(recp);
        ck("corrupt record not overwritten", after.len == g_raw_b_len and eq(after, g_raw_b[0..g_raw_b_len]));
        file_mod.writeAll(recp, g_raw_a[0..g_raw_a_len]) catch {};
    } else {
        ck("corrupt record setup read", false);
        ck("corrupt record CRC rejected by open", false);
        ck("corrupt record CRC rejected by updateProgress", false);
        ck("corrupt record not overwritten", false);
    }

    // Rollback fault injection: fail commit rename `.tp` -> current after the
    // old current was moved to `.bk`; old record must be restored intact.
    arena_mod.reset(&g_arena);
    library.updateProgress(&g_arena, ".", 0, 111) catch {};
    arena_mod.reset(&g_arena);
    library.addBookmark(&g_arena, ".", 0, 50, "Keep") catch {};
    var io = testIo();
    g_fail_rename_tp = true;
    arena_mod.reset(&g_arena);
    ck("record update rename failure reported", updateProgressWithErrorCode(0, 999, &io) == 4);
    arena_mod.reset(&g_arena);
    ck("failed bookmark update reported", addBookmarkWithErrorCode(0, 600, "Nope", &io) == 4);
    g_fail_rename_tp = false;
    arena_mod.reset(&g_arena);
    var rec2: book.BookRecord = undefined;
    const opened2 = doOpen(0, &rec2);
    ck("record rollback preserves old progress", opened2 and rec2.progress == 111);
    ck("record rollback preserves bookmark list", opened2 and rec2.bookmarks.len == 3 and
        eq(rec2.bookmarks[2].label, "Keep"));

    // Chapter temp+rename rollback.
    var cbuf: [512]u8 = undefined;
    const chp = library.chapterPath(".", 0, 0, cbuf[0..]) orelse "";
    const old_read = readWhole(chp);
    if (old_read.len > 0) {
        g_old_len = g_file_len;
        var k: usize = 0;
        while (k < g_old_len) : (k += 1) g_old_buf[k] = g_file_buf[k];
    } else {
        g_old_len = 0;
    }
    const tmp_note: []const u8 = "NEW CHAPTER CONTENT";
    g_fail_rename_tp = true;
    ck("chapter rename failure reported", writeChapterWithErrorCode(&io, chp, tmp_note) == 4);
    g_fail_rename_tp = false;
    const after_fail = readWhole(chp);
    ck("chapter rollback preserves old chapter", after_fail.len == g_old_len and eq(after_fail, g_old_buf[0..g_old_len]));
    // sibling temp replaces .xhtml extension with .tp
    // sibling temp replaces .xhtml extension with .tp
    var dot: usize = chp.len;
    var j: usize = chp.len;
    while (j > 0) {
        j -= 1;
        const c = chp[j];
        if (c == '/' or c == '\\') break;
        if (c == '.') dot = j;
    }
    var sib: [512]u8 = undefined;
    var sn: usize = 0;
    while (sn < dot) : (sn += 1) sib[sn] = chp[sn];
    sib[sn] = '.';
    sib[sn + 1] = 't';
    sib[sn + 2] = 'p';
    const temp_path = sib[0 .. sn + 3];
    ck("chapter failed commit removes temp", !file_mod.exists(temp_path));
    ck("normal chapter write succeeds", writeChapterWithErrorCode(&io, chp, tmp_note) == 0);
    ck("normal chapter content updated", contains(readWhole(chp), "NEW CHAPTER CONTENT"));
    ck("chapter normal commit has no temp/backup siblings",
        !file_mod.exists(temp_path) and !fileExistsForBase(dirOfPath(chp), "ch000.bk"));

    cleanLibrary();
    arena_mod.reset(&g_arena);
}

fn dirOfPath(path: []const u8) []const u8 {
    var i: usize = path.len;
    while (i > 0) {
        i -= 1;
        if (path[i] == '/' or path[i] == '\\') return path[0..i];
    }
    return "";
}

fn checkedChapterCode(sz: i64) u8 {
    _ = library.checkedChapterLen(sz) catch |e| {
        if (e == error.TooLarge) return 2;
        if (e == error.ReadFailed) return 3;
        return 1;
    };
    return 0;
}

fn checkedArchiveCode(sz: i64) u8 {
    _ = library.checkedArchiveLen(sz) catch |e| {
        if (e == error.TooLarge) return 2;
        if (e == error.ReadFailed) return 3;
        return 1;
    };
    return 0;
}

fn putAll(buf: []u8, at: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and at.* < buf.len) : (i += 1) {
        buf[at.*] = s[i];
        at.* += 1;
    }
}

fn putRun(buf: []u8, at: *usize, ch: u8, n: usize) void {
    var i: usize = 0;
    while (i < n and at.* < buf.len) : (i += 1) {
        buf[at.*] = ch;
        at.* += 1;
    }
}

fn putSlotId(slot: usize, out_buf: []u8) []const u8 {
    out_buf[0] = 'b';
    out_buf[1] = @intCast(u8, '0' + (slot / 100) % 10);
    out_buf[2] = @intCast(u8, '0' + (slot / 10) % 10);
    out_buf[3] = @intCast(u8, '0' + slot % 10);
    return out_buf[0..4];
}

fn testRecordCapAndWorstToc() void {
    cleanLibrary();
    const nav_cap: usize = 900 * 1024;
    const arch_cap: usize = 512 * 1024;
    const nav_ptr = std.gpa.gpaAlloc(&g_gpa, nav_cap, 8) orelse @panic("nav alloc");
    const arch_ptr = std.gpa.gpaAlloc(&g_gpa, arch_cap, 8) orelse @panic("arch alloc");
    var nn: usize = 0;
    putAll(nav_ptr[0..nav_cap], &nn, "<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\"><body><nav epub:type=\"toc\"><ol>");
    var ti: usize = 0;
    while (ti < 1500) : (ti += 1) {
        putAll(nav_ptr[0..nav_cap], &nn, "<li><a href=\"Text/ch.xhtml\">");
        putRun(nav_ptr[0..nav_cap], &nn, 'T', 400);
        putAll(nav_ptr[0..nav_cap], &nn, "</a></li>");
    }
    putAll(nav_ptr[0..nav_cap], &nn, "</ol></nav></body></html>");
    const container = "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>";
    const opf = "<package xmlns=\"http://www.idpf.org/2007/opf\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" version=\"3.0\"><metadata><dc:title>Huge TOC</dc:title><dc:creator>A</dc:creator></metadata><manifest><item id=\"c0\" href=\"Text/ch.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/></manifest><spine><itemref idref=\"c0\"/></spine></package>";
    const ch = "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><p>Hi</p></body></html>";
    var specs: [4]zgen.Entry = undefined;
    specs[0] = .{ .name = "META-INF/container.xml", .data = container, .method = 0 };
    specs[1] = .{ .name = "OEBPS/content.opf", .data = opf, .method = 0 };
    specs[2] = .{ .name = "OEBPS/nav.xhtml", .data = nav_ptr[0..nn], .method = 9 };
    specs[3] = .{ .name = "OEBPS/Text/ch.xhtml", .data = ch, .method = 8 };
    const alen = zgen.build(arch_ptr[0..arch_cap], specs[0..4]);
    ck("huge TOC archive fits archive cap", alen > 0 and alen <= std_epub.EPUB_ARCHIVE_MAX);
    arena_mod.reset(&g_arena);
    var too_large = false;
    var oom = false;
    _ = library.importBytes(&g_arena, ".", arch_ptr[0..alen]) catch |e| {
        if (e == error.TooLarge) too_large = true;
        if (e == error.OutOfMemory) oom = true;
    };
    ck("record cap checked before compact copy -> TooLarge", too_large and !oom);
    ck("huge TOC rejection writes no record/dir", !pathRecord(".", 0) and !pathBookDir(".", 0));
    _ = std.gpa.gpaFree(&g_gpa, arch_ptr);
    _ = std.gpa.gpaFree(&g_gpa, nav_ptr);
    cleanLibrary();
    arena_mod.reset(&g_arena);
}

fn testListSearchMemoryBound() void {
    cleanLibrary();
    const seed_archive = readFixture("valid.epub");
    arena_mod.reset(&g_arena);
    var seed_res = library.ImportResult{ .slot = 99, .id = "", .updated = false };
    if (!doImport(seed_archive, &seed_res)) @panic("list seed import");
    freeBuf(seed_archive);
    arena_mod.reset(&g_arena);
    library.remove(&g_arena, ".", 0) catch @panic("list seed remove");
    arena_mod.reset(&g_arena);
    var i: usize = 0;
    while (i < g_big_title.len) : (i += 1) g_big_title[i] = 'T';
    i = 0;
    while (i < g_big_author.len) : (i += 1) g_big_author[i] = 'A';
    var s: usize = 0;
    while (s < 1000) : (s += 1) {
        var idbuf: [8]u8 = undefined;
        const id = putSlotId(s, idbuf[0..]);
        arena_mod.reset(&g_arena);
        const rec = book.BookRecord{
            .id = id,
            .hash = BIG_HASH,
            .title = g_big_title[0..],
            .author = g_big_author[0..],
            .size = 1,
            .chapter_count = 0,
            .progress = 0,
            .toc = g_empty_toc[0..0],
            .bookmarks = g_empty_bm[0..0],
        };
        const body = book.encodeRecord(&g_arena, rec) catch @panic("encode big record");
        var rbuf: [512]u8 = undefined;
        const rp = library.recordPath(".", @intCast(u32, s), rbuf[0..]) orelse @panic("record path");
        store_big.writeBig(rp, body) catch @panic("write big record");
    }
    arena_mod.reset(&g_arena);
    var items: []book.BookSummary = undefined;
    const listed = doList(&items);
    const list_used = g_arena.used;
    ck("list 1000 max-metadata records succeeds", listed and items.len == 1000);
    ck("list memory bounded <2MiB", listed and list_used < 2 * 1024 * 1024);
    ck("list summaries truncate long fields", listed and items[0].title.len == library.SUMMARY_FIELD_MAX and items[0].author.len == library.SUMMARY_FIELD_MAX);

    arena_mod.reset(&g_arena);
    var rec: book.BookRecord = undefined;
    const opened = doOpen(999, &rec);
    ck("open still returns full record metadata", opened and rec.title.len == g_big_title.len and rec.author.len == g_big_author.len);

    arena_mod.reset(&g_arena);
    var found: []book.BookSummary = undefined;
    const searched = doSearch("TTTT", &found);
    const search_used = g_arena.used;
    ck("search 1000 max-metadata matches bounded <2MiB", searched and found.len == 1000 and search_used < 2 * 1024 * 1024);
    arena_mod.reset(&g_arena);
    var miss: []book.BookSummary = undefined;
    const searched_miss = doSearch("ZZZZZZZZ", &miss);
    const miss_used = g_arena.used;
    ck("search miss does not amplify list allocation", searched_miss and miss.len == 0 and miss_used < 512 * 1024);
    cleanLibrary();
    arena_mod.reset(&g_arena);
}

fn removeFaultWrite(path: []const u8, data: []const u8) file_mod.FileError!void {
    return file_mod.writeAll(path, data);
}

fn removeFaultRemove(path: []const u8) file_mod.FileError!void {
    if (endsWith(path, ".xhtml")) {
        g_rem_xhtml_seen += 1;
        if (g_rem_fail_xhtml_at != 0 and g_rem_xhtml_seen == g_rem_fail_xhtml_at) return error.RemoveFailed;
    }
    if (g_rem_leave_contains.len > 0 and contains(path, g_rem_leave_contains)) return;
    if (g_rem_fail_contains.len > 0 and contains(path, g_rem_fail_contains)) {
        if (g_rem_fail_once) {
            g_rem_fail_once = false;
            return error.RemoveFailed;
        }
        if (g_rem_fail_persist) return error.RemoveFailed;
    }
    return file_mod.remove(path);
}

fn removeFaultRename(old_path: []const u8, new_path: []const u8) file_mod.FileError!void {
    if (g_rem_fail_rename_contains.len > 0 and contains(old_path, g_rem_fail_rename_contains)) return error.RenameFailed;
    return file_mod.rename(old_path, new_path);
}

fn testRemoveRollbackFaults() void {
    var io = state_mod.StateIo{ .write_fn = removeFaultWrite, .remove_fn = removeFaultRemove, .rename_fn = removeFaultRename };
    var rbuf: [512]u8 = undefined;
    var bbuf: [512]u8 = undefined;
    var cbuf0: [512]u8 = undefined;
    var cbuf1: [512]u8 = undefined;

    cleanLibrary();
    const archive = readFixture("valid.epub");
    arena_mod.reset(&g_arena);
    var res = library.ImportResult{ .slot = 99, .id = "", .updated = false };
    ck("remove fault setup import", doImport(archive, &res));
    freeBuf(archive);
    const rp = library.recordPath(".", 0, rbuf[0..]) orelse "";
    const dir = library.bookDirPath(".", 0, bbuf[0..]) orelse "";
    const ch0 = library.chapterPath(".", 0, 0, cbuf0[0..]) orelse "";
    const ch1 = library.chapterPath(".", 0, 1, cbuf1[0..]) orelse "";

    // Pre-commit record failure: rollback restores record+siblings+dir.
    g_rem_fail_contains = "book000.ini";
    g_rem_fail_persist = true;
    g_rem_fail_once = false;
    arena_mod.reset(&g_arena);
    var rec_err = false;
    library.removeWithIo(&g_arena, ".", 0, &io) catch |e| {
        if (e == error.WriteFailed) rec_err = true;
    };
    g_rem_fail_contains = "";
    g_rem_fail_persist = true;
    g_rem_fail_once = false;
    ck("remove record failure reported", rec_err);
    ck("remove record failure preserves record+dir+chapters",
        file_mod.exists(rp) and file_mod.exists(dir) and file_mod.exists(ch0) and file_mod.exists(ch1) and
        doListWrapCount() == 1 and !fileExistsForBase("LIBRARY", "book000.del"));

    // Rollback rename failure: do not leave a record pointing at the .del tree.
    g_rem_fail_contains = "book000.ini";
    g_rem_fail_persist = false;
    g_rem_fail_once = true;
    g_rem_fail_rename_contains = ".del";
    arena_mod.reset(&g_arena);
    var rollback_rename_err = false;
    library.removeWithIo(&g_arena, ".", 0, &io) catch |e| {
        if (e == error.RenameFailed) rollback_rename_err = true;
    };
    g_rem_fail_contains = "";
    g_rem_fail_persist = true;
    g_rem_fail_once = false;
    g_rem_fail_rename_contains = "";
    ck("remove rollback rename failure reported", rollback_rename_err);
    ck("remove rollback rename failure leaves no dangling record",
        !file_mod.exists(rp) and !file_mod.exists(dir) and fileExistsForBase("LIBRARY", "book000.del") and
        doListWrapCount() == 0);

    // Mid-tree cleanup failure after the first chapter was deleted: record
    // deletion is already committed and the .del tree is left for retry.
    cleanLibrary();
    const arch_mid = readFixture("valid.epub");
    arena_mod.reset(&g_arena);
    var res_mid = library.ImportResult{ .slot = 99, .id = "", .updated = false };
    ck("remove mid-tree setup import", doImport(arch_mid, &res_mid));
    freeBuf(arch_mid);
    g_rem_fail_xhtml_at = 2;
    g_rem_xhtml_seen = 0;
    arena_mod.reset(&g_arena);
    var mid_err = false;
    library.removeWithIo(&g_arena, ".", 0, &io) catch |e| {
        if (e == error.WriteFailed) mid_err = true;
    };
    g_rem_fail_xhtml_at = 0;
    g_rem_xhtml_seen = 0;
    ck("remove mid-tree cleanup failure reported", mid_err);
    ck("remove mid-tree failure leaves no dangling record",
        !file_mod.exists(rp) and !file_mod.exists(dir) and fileExistsForBase("LIBRARY", "book000.del") and
        doListWrapCount() == 0);

    // Final rmdir failure (holding dir left non-empty): no stale record.
    cleanLibrary();
    const arch_rmdir = readFixture("valid.epub");
    arena_mod.reset(&g_arena);
    var res_rmdir = library.ImportResult{ .slot = 99, .id = "", .updated = false };
    ck("remove rmdir setup import", doImport(arch_rmdir, &res_rmdir));
    freeBuf(arch_rmdir);
    g_rem_leave_contains = "ch001.xhtml";
    arena_mod.reset(&g_arena);
    var rmdir_err = false;
    library.removeWithIo(&g_arena, ".", 0, &io) catch |e| {
        if (e == error.WriteFailed) rmdir_err = true;
    };
    g_rem_leave_contains = "";
    ck("remove final rmdir failure reported", rmdir_err);
    ck("remove final rmdir failure leaves no dangling record",
        !file_mod.exists(rp) and !file_mod.exists(dir) and fileExistsForBase("LIBRARY", "book000.del") and
        doListWrapCount() == 0);
    cleanLibrary();
    arena_mod.reset(&g_arena);
}

fn testChapterSizeCapsAndOpenCap() void {
    const ch_ok = library.checkedChapterLen(1048576) catch 0;
    ck("chapter size cap exact accepted", ch_ok == 1048576);
    ck("chapter size >cap rejected before cast", checkedChapterCode(1048577) == 2);
    ck("chapter size >4GiB rejected TooLarge no trap", checkedChapterCode(4294967296) == 2);
    ck("chapter negative size rejected ReadFailed", checkedChapterCode(-1) == 3);
    const arc_ok = library.checkedArchiveLen(2097152) catch 0;
    ck("archive size cap exact accepted", arc_ok == 2097152);
    ck("archive size >cap rejected before cast", checkedArchiveCode(2097153) == 2);
    ck("archive size >4GiB rejected TooLarge no trap", checkedArchiveCode(4294967296) == 2);
    ck("open cap bounded by declared workspace cap",
        library.MAX_OPEN_ARENA_BYTES == library.WORK_ARENA_BYTES - library.COMPACT_ARENA_BYTES and
        library.boundedOpenCap(8 * 1024 * 1024) == library.MAX_OPEN_ARENA_BYTES and
        library.boundedOpenCap(12345) == 12345);
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    std.os.initArgs(argc, argv);
    if (std.os.argc() < 2) {
        out("usage: epub_test <fixtures_dir>\n");
        std.os.exit(2);
    }
    g_fixture_dir = std.os.argv(1);
    var cfg = std.gpa.gpaConfigTarget64();
    g_gpa = std.gpa.gpaInit(cfg) catch @panic("epub_test: gpa init failed");
    g_work_ptr = std.gpa.gpaAlloc(&g_gpa, library.WORK_ARENA_BYTES, 8) orelse @panic("epub_test: work arena alloc failed");
    g_work_slice = g_work_ptr[0..library.WORK_ARENA_BYTES];
    g_arena = arena_mod.init(g_work_slice);
    trackPeak();

    testPathSchemaAndValidImport();
    testDuplicateAndRemovePolicy();
    testCorruptContainerOpfAndTraversal();
    testCapsAndRuntimeOneChapter();
    testCapSizedAndMetadataHeavy();
    testWorstCaseValidImport();
    testProgressBookmarkCrcRollback();
    testRecordCapAndWorstToc();
    testListSearchMemoryBound();
    testRemoveRollbackFaults();
    testChapterSizeCapsAndOpenCap();
    _ = emitMetric("z98epub_peak", g_peak, 5242880);
    ck("import peak <5MiB", g_peak < 5242880);
    _ = emitMetric("z98epub_peak_cap_sized", g_peak_cap_sized, 5242880);
    _ = emitMetric("z98epub_peak_metadata_heavy", g_peak_metadata_heavy, 5242880);
    _ = emitMetric("z98epub_peak_worst_case", g_peak_worst_case, 5242880);

    out("METRIC z98epub_import_cap_bytes value=");
    printU64(@intCast(u64, std_epub.EPUB_ARCHIVE_MAX));
    out(" unit=bytes threshold=2097152");
    if (std_epub.EPUB_ARCHIVE_MAX == 2097152) out(" PASS\n") else out(" FAIL\n");

    out("METRIC z98epub_chapter_cap_bytes value=");
    printU64(@intCast(u64, std_epub.EPUB_CHAPTER_MAX));
    out(" unit=bytes threshold=1048576");
    if (std_epub.EPUB_CHAPTER_MAX == 1048576) out(" PASS\n") else out(" FAIL\n");

    _ = std.gpa.gpaFree(&g_gpa, g_work_ptr);
    if (g_fail != 0) {
        out("epub_test FAIL\n");
        std.os.exit(1);
    }
    out("epub_test ok\n");
}
