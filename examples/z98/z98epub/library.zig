// library.zig — z98epub import/library store beside the executable.
//
// Layout (documented in README): LIBRARY/ contains bookNNN.ini CRC-guarded
// records via common/store_big (.tp/.bk rollback siblings) and bookNNN/
// chapter directories with index-based chNNN.xhtml files written through
// temp+rename rollback. Identity is the SHA-256 of the EPUB bytes from
// std_crypto; the library id is its first 8 hex digits, with ~N suffix for a
// different-content same-title import. Import extraction uses std_epub only
// (no direct ZIP/OPF/XML parsing). One chapter file is materialized at a time.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const state_mod = @import("std_state.zig");
const parse_mod = @import("std_parse.zig");
const epub_mod = @import("std_epub.zig");
const common_boot = @import("../common/app_boot.zig");
const store_big = @import("../common/store_big.zig");
const book = @import("book.zig");

@cInclude("<std_os_prelude.h>");
@cInclude("<sys/stat.h>");

pub extern "stdcall" fn CreateDirectoryA(lpPathName: [*]const u8, lpSecurityAttributes: *void) i32;
pub extern "c" fn mkdir(path: [*]const u8, mode: u32) i32;
pub extern "c" fn rmdir(path: [*]const u8) i32;
pub extern "stdcall" fn LoadLibraryA(name: [*]const u8) *void;
pub extern "stdcall" fn GetProcAddress(mod: *void, name: [*]const u8) *void;
const RemoveDirFn = extern "stdcall" fn(lpPathName: [*]const u8) i32;

pub const LIBRARY_DIR: []const u8 = "LIBRARY";
pub const MAX_BOOKS: usize = 1000;
pub const MAX_CHAPTERS: usize = book.MAX_CHAPTERS;
pub const MAX_BOOKMARKS: usize = book.MAX_BOOKMARKS;
pub const PATH_BUF: usize = 1024;
const CSTR_BUF: usize = 4096;
const SCAN_ARENA_BYTES: usize = 192 * 1024;
pub const SUMMARY_FIELD_MAX: usize = 256;
pub const COMPACT_ARENA_BYTES: usize = 512 * 1024;
pub const WORK_ARENA_BYTES: usize = 2944 * 1024;
pub const MAX_OPEN_ARENA_BYTES: usize = WORK_ARENA_BYTES - COMPACT_ARENA_BYTES;
const XHTML_MEDIA: []const u8 = "application/xhtml+xml";
const CHAPTER_MAP_NAME: []const u8 = "chapters.map";
pub const MAX_CHAPTER_HREF: usize = 1024;
pub const LibraryError = error{
    OutOfMemory,
    BadEpub,
    ReadFailed,
    WriteFailed,
    CrcMismatch,
    RenameFailed,
    TooLarge,
    TooManyBooks,
    TooManyBookmarks,
    BadIndex,
    NotFound,
    Malformed,
    BadUtf8,
    BadValue,
};

pub const ImportResult = struct {
    slot: u32,
    id: []const u8,
    updated: bool,
};

pub const Io = state_mod.StateIo;

var g_remove_fn: RemoveDirFn = undefined;
var g_remove_state: u8 = 0;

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
    var i: usize = 0;
    while (i < p.len) : (i += 1) {
        if (s[i] != p[i]) return false;
    }
    return true;
}

fn lowerByte(c: u8) u8 {
    if (c >= 'A' and c <= 'Z') return c + 32;
    return c;
}

fn containsIgnoreCase(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > hay.len) return false;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        var k: usize = 0;
        var ok = true;
        while (k < needle.len) : (k += 1) {
            if (lowerByte(hay[i + k]) != lowerByte(needle[k])) {
                ok = false;
                break;
            }
        }
        if (ok) return true;
    }
    return false;
}

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn isNull(p: *void) bool {
    return @ptrToInt(p) == 0;
}

fn cstr(s: []const u8, out: []u8) bool {
    if (s.len >= out.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) out[i] = s[i];
    out[s.len] = 0;
    return true;
}

fn resolveRemoveDir() void {
    if (g_remove_state != 0) return;
    g_remove_state = 2;
    if (!@isWindows()) return;
    var libbuf: [32]u8 = undefined;
    if (!cstr("kernel32.dll", libbuf[0..])) return;
    const lib = LoadLibraryA(@ptrCast([*]const u8, &libbuf[0]));
    if (isNull(lib)) return;
    var fnbuf: [32]u8 = undefined;
    if (!cstr("RemoveDirectoryA", fnbuf[0..])) return;
    const fnp = GetProcAddress(lib, @ptrCast([*]const u8, &fnbuf[0]));
    if (isNull(fnp)) return;
    g_remove_fn = @ptrCast(RemoveDirFn, fnp);
    g_remove_state = 1;
}

fn ensureDirPath(path: []const u8) bool {
    if (path.len == 0) return false;
    if (file_mod.exists(path)) return true;
    var cbuf: [CSTR_BUF]u8 = undefined;
    if (!cstr(path, cbuf[0..])) return false;
    if (@isWindows()) {
        if (CreateDirectoryA(@ptrCast([*]const u8, &cbuf[0]), nullVoid()) != 0) return true;
        return file_mod.exists(path);
    } else {
        if (mkdir(@ptrCast([*]const u8, &cbuf[0]), @intCast(u32, 493)) != 0) {
            return file_mod.exists(path);
        }
        return true;
    }
}

fn removeDirPath(path: []const u8) bool {
    if (!file_mod.exists(path)) return true;
    var cbuf: [CSTR_BUF]u8 = undefined;
    if (!cstr(path, cbuf[0..])) return false;
    if (@isWindows()) {
        resolveRemoveDir();
        if (g_remove_state != 1) return false;
        return g_remove_fn(@ptrCast([*]const u8, &cbuf[0])) != 0;
    } else {
        return rmdir(@ptrCast([*]const u8, &cbuf[0])) == 0;
    }
}

fn removeTreeDir(arena: *arena_mod.Arena, dir: []const u8, io: *const state_mod.StateIo) LibraryError!void {
    if (!file_mod.exists(dir)) return;
    var d = file_mod.openDir(arena, dir) catch return error.WriteFailed;
    while (true) {
        const maybe = file_mod.readDir(arena, &d) catch {
            file_mod.closeDir(&d);
            return error.ReadFailed;
        };
        if (maybe) |e| {
            if (eq(e.name, ".") or eq(e.name, "..")) continue;
            var pbuf: [PATH_BUF]u8 = undefined;
            const p = common_boot.joinPath(dir, e.name, pbuf[0..]) orelse {
                file_mod.closeDir(&d);
                return error.BadValue;
            };
            if (e.is_dir) {
                removeTreeDir(arena, p, io) catch |err| {
                    file_mod.closeDir(&d);
                    return err;
                };
            } else {
                io.remove_fn(p) catch {
                    file_mod.closeDir(&d);
                    return error.WriteFailed;
                };
            }
        } else {
            break;
        }
    }
    file_mod.closeDir(&d);
    if (!removeDirPath(dir)) return error.WriteFailed;
}

fn normBase(base: []const u8) []const u8 {
    if (base.len == 0 or eq(base, ".")) return "";
    return base;
}

fn joinBase(base: []const u8, name: []const u8, out: []u8) ?[]const u8 {
    return common_boot.joinPath(normBase(base), name, out);
}

pub fn libraryDirPath(base: []const u8, out: []u8) ?[]const u8 {
    return joinBase(base, LIBRARY_DIR, out);
}

fn digit3(v: u32, out: []u8) bool {
    if (v > 999 or out.len < 3) return false;
    out[0] = @intCast(u8, '0' + (v / 100) % 10);
    out[1] = @intCast(u8, '0' + (v / 10) % 10);
    out[2] = @intCast(u8, '0' + v % 10);
    return true;
}

fn recordName(slot: u32, out: []u8) ?[]const u8 {
    if (slot >= MAX_BOOKS or out.len < 11) return null;
    out[0] = 'b';
    out[1] = 'o';
    out[2] = 'o';
    out[3] = 'k';
    if (!digit3(slot, out[4..7])) return null;
    out[7] = '.';
    out[8] = 'i';
    out[9] = 'n';
    out[10] = 'i';
    return out[0..11];
}

fn bookDirName(slot: u32, out: []u8) ?[]const u8 {
    if (slot >= MAX_BOOKS or out.len < 7) return null;
    out[0] = 'b';
    out[1] = 'o';
    out[2] = 'o';
    out[3] = 'k';
    if (!digit3(slot, out[4..7])) return null;
    return out[0..7];
}

fn chapterName(idx: u32, out: []u8) ?[]const u8 {
    if (idx >= MAX_CHAPTERS or out.len < 11) return null;
    out[0] = 'c';
    out[1] = 'h';
    if (!digit3(idx, out[2..5])) return null;
    out[5] = '.';
    out[6] = 'x';
    out[7] = 'h';
    out[8] = 't';
    out[9] = 'm';
    out[10] = 'l';
    return out[0..11];
}

pub fn recordPath(base: []const u8, slot: u32, out: []u8) ?[]const u8 {
    var root_buf: [PATH_BUF]u8 = undefined;
    const root = libraryDirPath(base, root_buf[0..]) orelse return null;
    var nbuf: [16]u8 = undefined;
    const name = recordName(slot, nbuf[0..]) orelse return null;
    return common_boot.joinPath(root, name, out);
}

pub fn bookDirPath(base: []const u8, slot: u32, out: []u8) ?[]const u8 {
    var root_buf: [PATH_BUF]u8 = undefined;
    const root = libraryDirPath(base, root_buf[0..]) orelse return null;
    var nbuf: [16]u8 = undefined;
    const name = bookDirName(slot, nbuf[0..]) orelse return null;
    return common_boot.joinPath(root, name, out);
}

pub fn chapterPath(base: []const u8, slot: u32, chapter: u32, out: []u8) ?[]const u8 {
    var dir_buf: [PATH_BUF]u8 = undefined;
    const dir = bookDirPath(base, slot, dir_buf[0..]) orelse return null;
    var nbuf: [16]u8 = undefined;
    const name = chapterName(chapter, nbuf[0..]) orelse return null;
    return common_boot.joinPath(dir, name, out);
}

pub fn chapterMapPath(base: []const u8, slot: u32, out: []u8) ?[]const u8 {
    var dir_buf: [PATH_BUF]u8 = undefined;
    const dir = bookDirPath(base, slot, dir_buf[0..]) orelse return null;
    return common_boot.joinPath(dir, CHAPTER_MAP_NAME, out);
}

fn siblingPath(path: []const u8, ext: []const u8, out: []u8) ?[]const u8 {
    var dot: usize = path.len;
    var i: usize = path.len;
    while (i > 0) {
        i -= 1;
        const c = path[i];
        if (c == '/' or c == '\\') break;
        if (c == '.') dot = i;
    }
    if (dot + ext.len > out.len) return null;
    var j: usize = 0;
    while (j < dot) : (j += 1) out[j] = path[j];
    j = 0;
    while (j < ext.len) : (j += 1) out[dot + j] = ext[j];
    return out[0 .. dot + ext.len];
}

fn allocAligned(arena: *arena_mod.Arena, size: usize, alignment: usize) ?[*]u8 {
    const extra = alignment - 1;
    const raw = arena_mod.alloc(arena, size + extra) catch return null;
    const addr = @ptrToInt(raw);
    const rem = addr % alignment;
    if (rem == 0) return raw;
    return @intToPtr([*]u8, addr + (alignment - rem));
}

fn copyToArena(arena: *arena_mod.Arena, s: []const u8) LibraryError![]const u8 {
    if (s.len == 0) return "";
    const raw = arena_mod.alloc(arena, s.len) catch return error.OutOfMemory;
    var i: usize = 0;
    while (i < s.len) : (i += 1) raw[i] = s[i];
    return raw[0..s.len];

}

pub fn boundedOpenCap(available: usize) usize {
    if (available > MAX_OPEN_ARENA_BYTES) return MAX_OPEN_ARENA_BYTES;
    return available;
}

pub fn checkedChapterLen(sz: i64) LibraryError!usize {
    if (sz < 0) return error.ReadFailed;
    if (sz > @intCast(i64, epub_mod.EPUB_CHAPTER_MAX)) return error.TooLarge;
    return @intCast(usize, sz);
}

pub fn checkedArchiveLen(sz: i64) LibraryError!usize {
    if (sz < 0) return error.ReadFailed;
    if (sz > @intCast(i64, epub_mod.EPUB_ARCHIVE_MAX)) return error.TooLarge;
    return @intCast(usize, sz);
}

fn mapBig(e: store_big.StoreError) LibraryError {
    if (e == error.OutOfMemory) return error.OutOfMemory;
    if (e == error.TooLarge) return error.TooLarge;
    if (e == error.ReadFailed) return error.ReadFailed;
    if (e == error.WriteFailed) return error.WriteFailed;
    if (e == error.CrcMismatch) return error.CrcMismatch;
    return error.RenameFailed;
}

fn mapBook(e: book.BookError) LibraryError {
    if (e == error.OutOfMemory) return error.OutOfMemory;
    if (e == error.Malformed) return error.Malformed;
    if (e == error.BadUtf8) return error.BadUtf8;
    if (e == error.BadValue) return error.BadValue;
    return error.TooLarge;
}

fn mapEpub(e: epub_mod.EpubError) LibraryError {
    if (e == error.OutOfMemory) return error.OutOfMemory;
    return error.BadEpub;
}

fn loadRecord(arena: *arena_mod.Arena, base: []const u8, slot: u32) LibraryError!book.BookRecord {
    if (slot >= MAX_BOOKS) return error.BadIndex;
    var pbuf: [PATH_BUF]u8 = undefined;
    const path = recordPath(base, slot, pbuf[0..]) orelse return error.BadValue;
    if (!file_mod.exists(path)) return error.NotFound;
    const body = store_big.readBig(arena, path) catch |e| return mapBig(e);
    return book.decodeRecord(arena, body) catch |e| return mapBook(e);
}

pub fn saveRecordWith(io: *const state_mod.StateIo, path: []const u8, body: []const u8) LibraryError!void {
    store_big.writeBigWith(io, path, body) catch |e| return mapBig(e);
}

pub fn writeChapterWith(io: *const state_mod.StateIo, path: []const u8, bytes: []const u8) LibraryError!void {
    var tp_buf: [PATH_BUF]u8 = undefined;
    var bk_buf: [PATH_BUF]u8 = undefined;
    const tp = siblingPath(path, ".tp", tp_buf[0..]) orelse return error.BadValue;
    const bk = siblingPath(path, ".bk", bk_buf[0..]) orelse return error.BadValue;
    io.write_fn(tp, bytes) catch {
        io.remove_fn(tp) catch {};
        return error.WriteFailed;
    };
    if (file_mod.exists(bk)) io.remove_fn(bk) catch return error.WriteFailed;
    var had_backup = false;
    if (file_mod.exists(path)) {
        io.rename_fn(path, bk) catch return error.RenameFailed;
        had_backup = true;
    }
    io.rename_fn(tp, path) catch {
        if (had_backup) io.rename_fn(bk, path) catch {};
        io.remove_fn(tp) catch {};
        return error.RenameFailed;
    };
    if (had_backup) io.remove_fn(bk) catch {};
    return;
}

fn allocBookToc(arena: *arena_mod.Arena, n: usize) LibraryError![]book.TocEntry {
    if (n == 0) {
        const raw = arena_mod.alloc(arena, 0) catch return error.OutOfMemory;
        return @ptrCast([*]book.TocEntry, raw)[0..0];
    }
    const raw = allocAligned(arena, n * @sizeOf(book.TocEntry), 8) orelse return error.OutOfMemory;
    return @ptrCast([*]book.TocEntry, raw)[0..n];
}

fn allocEpubChapters(arena: *arena_mod.Arena, n: usize) LibraryError![]epub_mod.EpubChapter {
    if (n == 0) {
        const raw = arena_mod.alloc(arena, 0) catch return error.OutOfMemory;
        return @ptrCast([*]epub_mod.EpubChapter, raw)[0..0];
    }
    const raw = allocAligned(arena, n * @sizeOf(epub_mod.EpubChapter), 8) orelse return error.OutOfMemory;
    return @ptrCast([*]epub_mod.EpubChapter, raw)[0..n];
}

fn allocSpineOrder(arena: *arena_mod.Arena, n: usize) LibraryError![]u32 {
    if (n == 0) {
        const raw = arena_mod.alloc(arena, 0) catch return error.OutOfMemory;
        return @ptrCast([*]u32, raw)[0..0];
    }
    const raw = allocAligned(arena, n * @sizeOf(u32), 8) orelse return error.OutOfMemory;
    return @ptrCast([*]u32, raw)[0..n];
}

fn emptyEpubToc(arena: *arena_mod.Arena) LibraryError![]const epub_mod.EpubToc {
    const raw = arena_mod.alloc(arena, 0) catch return error.OutOfMemory;
    return @ptrCast([*]epub_mod.EpubToc, raw)[0..0];
}

const CompactMeta = struct {
    title: []const u8,
    author: []const u8,
    toc: []const book.TocEntry,
    book: epub_mod.EpubBook,
};

fn compactRecordMetaNeed(eb: epub_mod.EpubBook) usize {
    const cc: u32 = @intCast(u32, eb.spine_order.len);
    var need = book.metadataBaseBytes(book.ID_MAX, book.HASH_HEX_LEN, eb.title, eb.author, @intCast(u64, epub_mod.EPUB_ARCHIVE_MAX), cc, eb.toc.len, -1234567890123456789);
    var i: usize = 0;
    while (i < eb.toc.len) : (i += 1) {
        need += book.tocEntryBytes(@intCast(u32, i), eb.toc[i].title, eb.toc[i].href, eb.toc[i].chapter, eb.toc[i].depth);
    }
    return need;
}

fn compactCopyNeed(eb: epub_mod.EpubBook) usize {
    var need: usize = eb.title.len + eb.author.len;
    need += eb.toc.len * @sizeOf(book.TocEntry) + 7;
    var i: usize = 0;
    while (i < eb.toc.len) : (i += 1) {
        need += eb.toc[i].title.len + eb.toc[i].href.len;
    }
    const nsp = eb.spine_order.len;
    need += nsp * @sizeOf(epub_mod.EpubChapter) + 7;
    need += nsp * @sizeOf(u32) + 7;
    return need;
}

fn buildCompactMeta(arena: *arena_mod.Arena, eb: epub_mod.EpubBook) LibraryError!CompactMeta {
    if (eb.toc.len > book.MAX_TOC) return error.TooLarge;
    if (eb.spine_order.len > MAX_CHAPTERS) return error.BadEpub;
    if (compactRecordMetaNeed(eb) > book.RECORD_MAX_BYTES) return error.TooLarge;
    const copy_need = compactCopyNeed(eb);
    if (arena.capacity < arena.used or arena.capacity - arena.used < book.RECORD_MAX_BYTES) return error.TooLarge;
    const avail = arena.capacity - arena.used - book.RECORD_MAX_BYTES;
    if (copy_need > avail) return error.TooLarge;
    const title = try copyToArena(arena, eb.title);
    const author = try copyToArena(arena, eb.author);
    const toc = try allocBookToc(arena, eb.toc.len);
    var i: usize = 0;
    while (i < eb.toc.len) : (i += 1) {
        const tt = try copyToArena(arena, eb.toc[i].title);
        const th = try copyToArena(arena, eb.toc[i].href);
        toc[i] = book.TocEntry{
            .title = tt,
            .href = th,
            .chapter = eb.toc[i].chapter,
            .depth = eb.toc[i].depth,
        };
    }
    const nsp = eb.spine_order.len;
    const chapters = try allocEpubChapters(arena, nsp);
    const spine = try allocSpineOrder(arena, nsp);
    i = 0;
    while (i < nsp) : (i += 1) {
        const ci = eb.spine_order[i];
        if (ci >= @intCast(u32, eb.chapters.len)) return error.BadEpub;
        const src = eb.chapters[@intCast(usize, ci)];
        const href = try copyToArena(arena, src.href);
        var mt: []const u8 = "";
        if (eq(src.media_type, XHTML_MEDIA)) mt = XHTML_MEDIA;
        chapters[i] = epub_mod.EpubChapter{ .id = "", .href = href, .media_type = mt };
        spine[i] = @intCast(u32, i);
    }
    const ctoc = try emptyEpubToc(arena);
    return CompactMeta{
        .title = title,
        .author = author,
        .toc = toc,
        .book = epub_mod.EpubBook{
            .title = "",
            .author = "",
            .chapters = chapters,
            .spine_order = spine,
            .toc = ctoc,
        },
    };
}

fn emptyBookmarks(arena: *arena_mod.Arena) LibraryError![]book.Bookmark {
    const raw = arena_mod.alloc(arena, 0) catch return error.OutOfMemory;
    return @ptrCast([*]book.Bookmark, raw)[0..0];
}

pub fn importBytes(arena: *arena_mod.Arena, base: []const u8, archive: []const u8) LibraryError!ImportResult {
    var io = state_mod.stateIoDefault();
    return importBytesWithIo(arena, base, archive, &io);
}

pub fn importBytesWithIo(arena: *arena_mod.Arena, base: []const u8, archive: []const u8, io: *const state_mod.StateIo) LibraryError!ImportResult {
    if (archive.len == 0 or archive.len > epub_mod.EPUB_ARCHIVE_MAX) return error.BadEpub;
    if (base.len > PATH_BUF) return error.BadValue;
    if (arena.used > arena.capacity) return error.OutOfMemory;
    const remaining = arena.capacity - arena.used;
    if (remaining < COMPACT_ARENA_BYTES + 1024) return error.OutOfMemory;
    const compact_raw = arena_mod.alloc(arena, COMPACT_ARENA_BYTES) catch return error.OutOfMemory;
    var compact = arena_mod.init(compact_raw[0..COMPACT_ARENA_BYTES]);
    const open_cap = boundedOpenCap(arena.capacity - arena.used);
    if (open_cap < 1024) return error.OutOfMemory;
    const open_start: [*]u8 = arena.data + arena.used;

    // Measure retained metadata/listing with the bounded compatibility open,
    // then split the same workspace into retained + scratch for openIndexed so
    // repeated chapter extraction uses the cached listing/chapter map (FPE2).
    var probe_ar = arena_mod.init(open_start[0..open_cap]);
    const probe_book = epub_mod.open(&probe_ar, archive) catch |e| return mapEpub(e);
    const spine_n = probe_book.spine_order.len;
    if (spine_n > MAX_CHAPTERS) return error.BadEpub;
    const retained_extra = spine_n * @sizeOf(u32) + 8;
    if (retained_extra > open_cap or probe_ar.used > open_cap - retained_extra) return error.OutOfMemory;
    const retained_cap = probe_ar.used + retained_extra;
    var open_ar = arena_mod.init(open_start[0..retained_cap]);
    var scratch_ar = arena_mod.init(open_start[retained_cap..open_cap]);
    const opened = epub_mod.openIndexed(&open_ar, &scratch_ar, archive) catch |e| return mapEpub(e);
    const eb = opened.book;
    if (eb.spine_order.len > MAX_CHAPTERS) return error.BadEpub;
    const meta = buildCompactMeta(&compact, eb) catch |e| return e;
    arena_mod.reset(&scratch_ar);

    var hash_buf: [book.HASH_HEX_LEN]u8 = undefined;
    book.sha256Hex(archive, &hash_buf);
    const hash: []const u8 = hash_buf[0..book.HASH_HEX_LEN];

    var same_slot: i32 = -1;
    var first_free: i32 = -1;
    var base_used = false;
    var title_collision = false;
    var max_suffix: u32 = 0;
    var s: u32 = 0;
    while (s < MAX_BOOKS) : (s += 1) {
        var pbuf: [PATH_BUF]u8 = undefined;
        const rp = recordPath(base, s, pbuf[0..]) orelse return error.BadValue;
        if (!file_mod.exists(rp)) {
            if (first_free < 0) first_free = @intCast(i32, s);
            continue;
        }
        arena_mod.reset(&scratch_ar);
        const rec_s = loadRecord(&scratch_ar, base, s) catch |e| return e;
        if (eq(rec_s.hash, hash)) {
            same_slot = @intCast(i32, s);
            break;
        }
        if (eq(rec_s.id, hash[0..8])) base_used = true;
        if (eq(rec_s.title, meta.title)) title_collision = true;
        if (startsWith(rec_s.id, hash[0..8]) and rec_s.id.len > 9 and rec_s.id[8] == '~') {
            if (parse_mod.parseUint(rec_s.id[9..])) |sv| {
                if (sv > max_suffix) max_suffix = sv;
            }
        }
    }

    var slot: u32 = 0;
    var updated = false;
    var rec: book.BookRecord = undefined;
    var id_arena: []const u8 = "";
    const chapter_count: u32 = @intCast(u32, meta.book.spine_order.len);
    if (same_slot >= 0) {
        slot = @intCast(u32, same_slot);
        updated = true;
        arena_mod.reset(&scratch_ar);
        const old = loadRecord(&scratch_ar, base, slot) catch |e| return e;
        id_arena = try copyToArena(&compact, old.id);
        rec = book.BookRecord{
            .id = id_arena,
            .hash = hash,
            .title = meta.title,
            .author = meta.author,
            .size = @intCast(u64, archive.len),
            .chapter_count = chapter_count,
            .progress = old.progress,
            .toc = meta.toc,
            .bookmarks = old.bookmarks,
        };
    } else {
        if (first_free < 0) return error.TooManyBooks;
        slot = @intCast(u32, first_free);
        var id_buf: [book.ID_MAX]u8 = undefined;
        var id_len: usize = 0;
        var k: usize = 0;
        while (k < 8) : (k += 1) {
            id_buf[id_len] = hash[k];
            id_len += 1;
        }
        var suffix: u32 = 0;
        if (base_used or title_collision) suffix = max_suffix + 1;
        if (suffix > 0) {
            id_buf[id_len] = '~';
            id_len += 1;
            var tmp: [12]u8 = undefined;
            const sd = parse_mod.utoa(tmp[0..], suffix);
            if (id_len + sd.len > id_buf.len) return error.TooManyBooks;
            k = 0;
            while (k < sd.len) : (k += 1) {
                id_buf[id_len] = sd[k];
                id_len += 1;
            }
        }
        id_arena = try copyToArena(&compact, id_buf[0..id_len]);
        rec = book.BookRecord{
            .id = id_arena,
            .hash = hash,
            .title = meta.title,
            .author = meta.author,
            .size = @intCast(u64, archive.len),
            .chapter_count = chapter_count,
            .progress = 0,
            .toc = meta.toc,
            .bookmarks = try emptyBookmarks(&compact),
        };
    }

    const body = book.encodeRecord(&compact, rec) catch |e| return mapBook(e);
    arena_mod.reset(&scratch_ar);

    var root_buf: [PATH_BUF]u8 = undefined;
    const root = libraryDirPath(base, root_buf[0..]) orelse return error.BadValue;
    if (!ensureDirPath(root)) return error.WriteFailed;
    var dir_buf: [PATH_BUF]u8 = undefined;
    const bdir = bookDirPath(base, slot, dir_buf[0..]) orelse return error.BadValue;
    if (!ensureDirPath(bdir)) return error.WriteFailed;

    var ci: u32 = 0;
    while (ci < rec.chapter_count) : (ci += 1) {
        arena_mod.reset(&scratch_ar);
        const raw = epub_mod.extractChapterRawIndexed(&scratch_ar, archive, &opened, ci) catch |e| {
            if (!updated) {
                arena_mod.reset(&scratch_ar);
                removeTreeDir(&scratch_ar, bdir, io) catch {};
            }
            return mapEpub(e);
        };
        var cbuf: [PATH_BUF]u8 = undefined;
        const cpath = chapterPath(base, slot, ci, cbuf[0..]) orelse {
            if (!updated) {
                arena_mod.reset(&scratch_ar);
                removeTreeDir(&scratch_ar, bdir, io) catch {};
            }
            return error.BadValue;
        };
        writeChapterWith(io, cpath, raw) catch |e| {
            if (!updated) {
                arena_mod.reset(&scratch_ar);
                removeTreeDir(&scratch_ar, bdir, io) catch {};
            }
            return e;
        };
    }

    {
        arena_mod.reset(&scratch_ar);
        var need: usize = 4;
        var k: u32 = 0;
        while (k < rec.chapter_count) : (k += 1) {
            var href: []const u8 = "";
            if (@intCast(usize, k) < meta.book.chapters.len) href = meta.book.chapters[@intCast(usize, k)].href;
            if (href.len > MAX_CHAPTER_HREF) {
                if (!updated) {
                    arena_mod.reset(&scratch_ar);
                    removeTreeDir(&scratch_ar, bdir, io) catch {};
                }
                return error.TooLarge;
            }
            need += 2 + href.len;
        }
        const map_buf = arena_mod.alloc(&scratch_ar, need) catch {
            if (!updated) {
                arena_mod.reset(&scratch_ar);
                removeTreeDir(&scratch_ar, bdir, io) catch {};
            }
            return error.OutOfMemory;
        };
        map_buf[0] = @intCast(u8, rec.chapter_count & 255);
        map_buf[1] = @intCast(u8, (rec.chapter_count >> 8) & 255);
        map_buf[2] = @intCast(u8, (rec.chapter_count >> 16) & 255);
        map_buf[3] = @intCast(u8, (rec.chapter_count >> 24) & 255);
        var mpos: usize = 4;
        k = 0;
        while (k < rec.chapter_count) : (k += 1) {
            var href: []const u8 = "";
            if (@intCast(usize, k) < meta.book.chapters.len) href = meta.book.chapters[@intCast(usize, k)].href;
            map_buf[mpos] = @intCast(u8, href.len & 255);
            map_buf[mpos + 1] = @intCast(u8, (href.len >> 8) & 255);
            mpos += 2;
            var j: usize = 0;
            while (j < href.len) : (j += 1) {
                map_buf[mpos] = href[j];
                mpos += 1;
            }
        }
        var map_path_buf: [PATH_BUF]u8 = undefined;
        const mpath = chapterMapPath(base, slot, map_path_buf[0..]) orelse {
            if (!updated) {
                arena_mod.reset(&scratch_ar);
                removeTreeDir(&scratch_ar, bdir, io) catch {};
            }
            return error.BadValue;
        };
        writeChapterWith(io, mpath, map_buf[0..mpos]) catch |e| {
            if (!updated) {
                arena_mod.reset(&scratch_ar);
                removeTreeDir(&scratch_ar, bdir, io) catch {};
            }
            return e;
        };
        arena_mod.reset(&scratch_ar);
    }

    var rbuf: [PATH_BUF]u8 = undefined;
    const rpath = recordPath(base, slot, rbuf[0..]) orelse {
        if (!updated) {
            arena_mod.reset(&scratch_ar);
            removeTreeDir(&scratch_ar, bdir, io) catch {};
        }
        return error.BadValue;
    };
    store_big.writeBigWith(io, rpath, body) catch |e| {
        if (!updated) {
            arena_mod.reset(&scratch_ar);
            removeTreeDir(&scratch_ar, bdir, io) catch {};
        }
        return mapBig(e);
    };
    return ImportResult{ .slot = slot, .id = id_arena, .updated = updated };
}

pub fn open(arena: *arena_mod.Arena, base: []const u8, slot: u32) LibraryError!book.BookRecord {
    return loadRecord(arena, base, slot);
}

fn boundedFieldCopy(arena: *arena_mod.Arena, s: []const u8) LibraryError![]const u8 {
    if (s.len <= SUMMARY_FIELD_MAX) return copyToArena(arena, s);
    var n: usize = SUMMARY_FIELD_MAX;
    while (n > 0 and (s[n] & 0xC0) == 0x80) : (n -= 1) {}
    return copyToArena(arena, s[0..n]);
}

fn fillSummary(arena: *arena_mod.Arena, slot: u32, rec: book.BookRecord, out: *book.BookSummary) LibraryError!void {
    const idc = try boundedFieldCopy(arena, rec.id);
    const hc = try boundedFieldCopy(arena, rec.hash);
    const tc = try boundedFieldCopy(arena, rec.title);
    const ac = try boundedFieldCopy(arena, rec.author);
    out.* = book.BookSummary{
        .slot = slot,
        .id = idc,
        .hash = hc,
        .title = tc,
        .author = ac,
        .size = rec.size,
        .chapter_count = rec.chapter_count,
        .progress = rec.progress,
        .bookmark_count = @intCast(u32, rec.bookmarks.len),
    };
}

fn countRecords(base: []const u8) LibraryError!usize {
    var count: usize = 0;
    var s: u32 = 0;
    while (s < MAX_BOOKS) : (s += 1) {
        var pbuf: [PATH_BUF]u8 = undefined;
        const rp = recordPath(base, s, pbuf[0..]) orelse return error.BadValue;
        if (file_mod.exists(rp)) count += 1;
    }
    return count;
}

pub fn list(arena: *arena_mod.Arena, base: []const u8) LibraryError![]book.BookSummary {
    if (base.len > PATH_BUF) return error.BadValue;
    const count = try countRecords(base);
    if (count == 0) {
        const raw = arena_mod.alloc(arena, 0) catch return error.OutOfMemory;
        return @ptrCast([*]book.BookSummary, raw)[0..0];
    }
    const raw = allocAligned(arena, count * @sizeOf(book.BookSummary), 8) orelse return error.OutOfMemory;
    const out = @ptrCast([*]book.BookSummary, raw)[0..count];
    const scratch_raw = arena_mod.alloc(arena, SCAN_ARENA_BYTES) catch return error.OutOfMemory;
    var scratch = arena_mod.init(scratch_raw[0..SCAN_ARENA_BYTES]);
    var at: usize = 0;
    var s: u32 = 0;
    while (s < MAX_BOOKS) : (s += 1) {
        var pbuf: [PATH_BUF]u8 = undefined;
        const rp = recordPath(base, s, pbuf[0..]) orelse return error.BadValue;
        if (!file_mod.exists(rp)) continue;
        arena_mod.reset(&scratch);
        const rec = loadRecord(&scratch, base, s) catch |e| return e;
        try fillSummary(arena, s, rec, &out[at]);
        at += 1;
    }
    return out[0..at];
}

pub fn search(arena: *arena_mod.Arena, base: []const u8, query: []const u8) LibraryError![]book.BookSummary {
    if (base.len > PATH_BUF) return error.BadValue;
    const count = try countRecords(base);
    if (count == 0) {
        const raw = arena_mod.alloc(arena, 0) catch return error.OutOfMemory;
        return @ptrCast([*]book.BookSummary, raw)[0..0];
    }
    const raw = allocAligned(arena, count * @sizeOf(book.BookSummary), 8) orelse return error.OutOfMemory;
    const out = @ptrCast([*]book.BookSummary, raw)[0..count];
    const scratch_raw = arena_mod.alloc(arena, SCAN_ARENA_BYTES) catch return error.OutOfMemory;
    var scratch = arena_mod.init(scratch_raw[0..SCAN_ARENA_BYTES]);
    var at: usize = 0;
    var s: u32 = 0;
    while (s < MAX_BOOKS) : (s += 1) {
        var pbuf: [PATH_BUF]u8 = undefined;
        const rp = recordPath(base, s, pbuf[0..]) orelse return error.BadValue;
        if (!file_mod.exists(rp)) continue;
        arena_mod.reset(&scratch);
        const rec = loadRecord(&scratch, base, s) catch |e| return e;
        if (query.len == 0 or containsIgnoreCase(rec.title, query) or containsIgnoreCase(rec.author, query)) {
            try fillSummary(arena, s, rec, &out[at]);
            at += 1;
        }
    }
    return out[0..at];
}

fn readRawFileBounded(arena: *arena_mod.Arena, path: []const u8, max_len: usize) LibraryError![]const u8 {
    var tiny: [1]u8 = undefined;
    var ta = arena_mod.init(tiny[0..]);
    var f = file_mod.open(&ta, path, file_mod.Mode.Read) catch return error.ReadFailed;
    const sz = file_mod.size(&f) catch {
        file_mod.close(&f);
        return error.ReadFailed;
    };
    if (sz < 0) {
        file_mod.close(&f);
        return error.ReadFailed;
    }
    if (sz > @intCast(i64, max_len)) {
        file_mod.close(&f);
        return error.TooLarge;
    }
    const n: usize = @intCast(usize, sz);
    const raw = arena_mod.alloc(arena, n) catch {
        file_mod.close(&f);
        return error.OutOfMemory;
    };
    var got: usize = 0;
    while (got < n) {
        const r = file_mod.read(&f, raw[got..n]) catch {
            file_mod.close(&f);
            return error.ReadFailed;
        };
        if (r == 0) break;
        got += r;
    }
    file_mod.close(&f);
    if (got != n) return error.ReadFailed;
    return raw[0..n];
}

const RemoveBackup = struct {
    rec: []const u8,
    tp_exists: bool,
    tp: []const u8,
    bk_exists: bool,
    bk: []const u8,
};

fn restoreRemoveFiles(io: *const state_mod.StateIo, rp: []const u8, tp_path: []const u8, bk_path: []const u8, b: *const RemoveBackup) LibraryError!void {
    if (b.tp_exists) io.write_fn(tp_path, b.tp) catch return error.WriteFailed;
    if (b.bk_exists) io.write_fn(bk_path, b.bk) catch return error.WriteFailed;
    io.write_fn(rp, b.rec) catch return error.WriteFailed;
}

fn deleteRecordSet(io: *const state_mod.StateIo, rp: []const u8, tp_path: []const u8, bk_path: []const u8) LibraryError!void {
    var ok = true;
    if (file_mod.exists(rp)) io.remove_fn(rp) catch {
        ok = false;
    };
    if (file_mod.exists(tp_path)) io.remove_fn(tp_path) catch {
        ok = false;
    };
    if (file_mod.exists(bk_path)) io.remove_fn(bk_path) catch {
        ok = false;
    };
    if (!ok) return error.WriteFailed;
}

fn rollbackRemove(io: *const state_mod.StateIo, have_dir: bool, dir: []const u8, trash: []const u8, rp: []const u8, tp_path: []const u8, bk_path: []const u8, b: *const RemoveBackup) LibraryError!void {
    if (have_dir) {
        var restored = true;
        io.rename_fn(trash, dir) catch {
            restored = false;
        };
        if (!restored) {
            // Cannot restore the original dir: deterministically remove the
            // record/siblings so no record points at the .del holding tree.
            deleteRecordSet(io, rp, tp_path, bk_path) catch |e| return e;
            return error.RenameFailed;
        }
    }
    restoreRemoveFiles(io, rp, tp_path, bk_path, b) catch |e| return e;
}

pub fn remove(arena: *arena_mod.Arena, base: []const u8, slot: u32) LibraryError!void {
    var io = state_mod.stateIoDefault();
    return removeWithIo(arena, base, slot, &io);
}

pub fn removeWithIo(arena: *arena_mod.Arena, base: []const u8, slot: u32, io: *const state_mod.StateIo) LibraryError!void {
    if (slot >= MAX_BOOKS) return error.BadIndex;
    var rbuf: [PATH_BUF]u8 = undefined;
    const rp = recordPath(base, slot, rbuf[0..]) orelse return error.BadValue;
    if (!file_mod.exists(rp)) return error.NotFound;
    var dbuf: [PATH_BUF]u8 = undefined;
    const dir = bookDirPath(base, slot, dbuf[0..]) orelse return error.BadValue;
    var tpbuf: [PATH_BUF]u8 = undefined;
    const tp_path = siblingPath(rp, ".tp", tpbuf[0..]) orelse return error.BadValue;
    var bkbuf: [PATH_BUF]u8 = undefined;
    const bk_path = siblingPath(rp, ".bk", bkbuf[0..]) orelse return error.BadValue;

    const raw_max = book.RECORD_MAX_BYTES + 128;
    var backup = RemoveBackup{ .rec = "", .tp_exists = false, .tp = "", .bk_exists = false, .bk = "" };
    backup.rec = try readRawFileBounded(arena, rp, raw_max);
    if (file_mod.exists(tp_path)) {
        backup.tp_exists = true;
        backup.tp = try readRawFileBounded(arena, tp_path, raw_max);
    }
    if (file_mod.exists(bk_path)) {
        backup.bk_exists = true;
        backup.bk = try readRawFileBounded(arena, bk_path, raw_max);
    }

    var trash_buf: [PATH_BUF]u8 = undefined;
    const trash = siblingPath(dir, ".del", trash_buf[0..]) orelse return error.BadValue;
    if (file_mod.exists(trash)) try removeTreeDir(arena, trash, io);
    var have_dir = false;
    if (file_mod.exists(dir)) {
        io.rename_fn(dir, trash) catch return error.RenameFailed;
        have_dir = true;
    }

    if (file_mod.exists(tp_path)) {
        io.remove_fn(tp_path) catch {
            rollbackRemove(io, have_dir, dir, trash, rp, tp_path, bk_path, &backup) catch |re| return re;
            return error.WriteFailed;
        };
    }
    if (file_mod.exists(bk_path)) {
        io.remove_fn(bk_path) catch {
            rollbackRemove(io, have_dir, dir, trash, rp, tp_path, bk_path, &backup) catch |re| return re;
            return error.WriteFailed;
        };
    }
    io.remove_fn(rp) catch {
        rollbackRemove(io, have_dir, dir, trash, rp, tp_path, bk_path, &backup) catch |re| return re;
        return error.WriteFailed;
    };
    if (have_dir) {
        // Record deletion is committed. A mid-tree or final rmdir cleanup
        // failure leaves the partial .del holding tree intact and never
        // restores a stale record pointing at missing chapters; the next
        // remove for this slot retries cleanup of the stale .del tree.
        removeTreeDir(arena, trash, io) catch |e| return e;
    }
    return;
}

pub fn updateProgress(arena: *arena_mod.Arena, base: []const u8, slot: u32, offset: i64) LibraryError!void {
    var io = state_mod.stateIoDefault();
    return updateProgressWith(arena, base, slot, offset, &io);
}

pub fn updateProgressWith(arena: *arena_mod.Arena, base: []const u8, slot: u32, offset: i64, io: *const state_mod.StateIo) LibraryError!void {
    const rec = try loadRecord(arena, base, slot);
    var nr = rec;
    nr.progress = offset;
    const body = book.encodeRecord(arena, nr) catch |e| return mapBook(e);
    var rbuf: [PATH_BUF]u8 = undefined;
    const rp = recordPath(base, slot, rbuf[0..]) orelse return error.BadValue;
    return saveRecordWith(io, rp, body);
}

pub fn addBookmark(arena: *arena_mod.Arena, base: []const u8, slot: u32, offset: i64, label: []const u8) LibraryError!void {
    var io = state_mod.stateIoDefault();
    return addBookmarkWith(arena, base, slot, offset, label, &io);
}

pub fn addBookmarkWith(arena: *arena_mod.Arena, base: []const u8, slot: u32, offset: i64, label: []const u8, io: *const state_mod.StateIo) LibraryError!void {
    if (!book.validUtf8(label)) return error.BadUtf8;
    const rec = try loadRecord(arena, base, slot);
    if (rec.bookmarks.len >= MAX_BOOKMARKS) return error.TooManyBookmarks;
    const n = rec.bookmarks.len + 1;
    const raw = allocAligned(arena, n * @sizeOf(book.Bookmark), 8) orelse return error.OutOfMemory;
    const arr = @ptrCast([*]book.Bookmark, raw)[0..n];
    var i: usize = 0;
    while (i < rec.bookmarks.len) : (i += 1) arr[i] = rec.bookmarks[i];
    arr[rec.bookmarks.len] = book.Bookmark{ .offset = offset, .label = label };
    var nr = rec;
    nr.bookmarks = arr;
    const body = book.encodeRecord(arena, nr) catch |e| return mapBook(e);
    var rbuf: [PATH_BUF]u8 = undefined;
    const rp = recordPath(base, slot, rbuf[0..]) orelse return error.BadValue;
    return saveRecordWith(io, rp, body);
}

pub fn listBookmarks(arena: *arena_mod.Arena, base: []const u8, slot: u32) LibraryError![]const book.Bookmark {
    const rec = try loadRecord(arena, base, slot);
    return rec.bookmarks;
}

pub fn readChapter(arena: *arena_mod.Arena, base: []const u8, slot: u32, chapter_index: u32) LibraryError![]u8 {
    if (slot >= MAX_BOOKS or chapter_index >= MAX_CHAPTERS) return error.BadIndex;
    var cbuf: [PATH_BUF]u8 = undefined;
    const path = chapterPath(base, slot, chapter_index, cbuf[0..]) orelse return error.BadValue;
    if (!file_mod.exists(path)) return error.NotFound;
    var tiny: [1]u8 = undefined;
    var ta = arena_mod.init(tiny[0..]);
    var f = file_mod.open(&ta, path, file_mod.Mode.Read) catch return error.ReadFailed;
    const sz = file_mod.size(&f) catch {
        file_mod.close(&f);
        return error.ReadFailed;
    };
    const n = checkedChapterLen(sz) catch |e| {
        file_mod.close(&f);
        return e;
    };
    const raw = arena_mod.alloc(arena, n) catch {
        file_mod.close(&f);
        return error.OutOfMemory;
    };
    var got: usize = 0;
    while (got < n) {
        const r = file_mod.read(&f, raw[got..n]) catch {
            file_mod.close(&f);
            return error.ReadFailed;
        };
        if (r == 0) break;
        got += r;
    }
    file_mod.close(&f);
    if (got != n) return error.ReadFailed;
    return raw[0..n];
}

fn readExactFile(f: *file_mod.File, dst: []u8) bool {
    var got: usize = 0;
    while (got < dst.len) {
        const r = file_mod.read(f, dst[got..]) catch return false;
        if (r == 0) break;
        got += r;
    }
    return got == dst.len;
}

fn u16LE(b: []const u8) u16 {
    return @intCast(u16, @as(u32, b[0]) | (@as(u32, b[1]) << 8));
}

fn u32LE(b: []const u8) u32 {
    return @as(u32, b[0]) | (@as(u32, b[1]) << 8) | (@as(u32, b[2]) << 16) | (@as(u32, b[3]) << 24);
}

pub fn readChapterHref(arena: *arena_mod.Arena, base: []const u8, slot: u32, chapter_index: u32) LibraryError![]const u8 {
    if (slot >= MAX_BOOKS or chapter_index >= MAX_CHAPTERS) return error.BadIndex;
    var mbuf: [PATH_BUF]u8 = undefined;
    const path = chapterMapPath(base, slot, mbuf[0..]) orelse return error.BadValue;
    if (!file_mod.exists(path)) return error.NotFound;
    var tiny: [1]u8 = undefined;
    var ta = arena_mod.init(tiny[0..]);
    var f = file_mod.open(&ta, path, file_mod.Mode.Read) catch return error.ReadFailed;
    var hdr: [4]u8 = undefined;
    if (!readExactFile(&f, hdr[0..])) {
        file_mod.close(&f);
        return error.ReadFailed;
    }
    const count = u32LE(hdr[0..]);
    if (count > MAX_CHAPTERS) {
        file_mod.close(&f);
        return error.Malformed;
    }
    if (chapter_index >= count) {
        file_mod.close(&f);
        return error.NotFound;
    }
    var i: u32 = 0;
    while (i < chapter_index) : (i += 1) {
        var lbuf: [2]u8 = undefined;
        if (!readExactFile(&f, lbuf[0..])) {
            file_mod.close(&f);
            return error.ReadFailed;
        }
        const n = u16LE(lbuf[0..]);
        if (n > MAX_CHAPTER_HREF) {
            file_mod.close(&f);
            return error.Malformed;
        }
        _ = file_mod.seek(&f, @intCast(i64, n), file_mod.SeekWhence.Cur) catch {
            file_mod.close(&f);
            return error.ReadFailed;
        };
    }
    var lbuf2: [2]u8 = undefined;
    if (!readExactFile(&f, lbuf2[0..])) {
        file_mod.close(&f);
        return error.ReadFailed;
    }
    const n2 = u16LE(lbuf2[0..]);
    if (n2 > MAX_CHAPTER_HREF) {
        file_mod.close(&f);
        return error.Malformed;
    }
    if (n2 == 0) {
        file_mod.close(&f);
        return "";
    }
    const raw = arena_mod.alloc(arena, n2) catch {
        file_mod.close(&f);
        return error.OutOfMemory;
    };
    if (!readExactFile(&f, raw[0..n2])) {
        file_mod.close(&f);
        return error.ReadFailed;
    }
    file_mod.close(&f);
    return raw[0..n2];
}

pub fn findChapterByHref(arena: *arena_mod.Arena, base: []const u8, slot: u32, target: []const u8) LibraryError!u32 {
    _ = arena;
    if (slot >= MAX_BOOKS) return error.BadIndex;
    var mbuf: [PATH_BUF]u8 = undefined;
    const path = chapterMapPath(base, slot, mbuf[0..]) orelse return error.BadValue;
    if (!file_mod.exists(path)) return error.NotFound;
    var tiny: [1]u8 = undefined;
    var ta = arena_mod.init(tiny[0..]);
    var f = file_mod.open(&ta, path, file_mod.Mode.Read) catch return error.ReadFailed;
    var hdr: [4]u8 = undefined;
    if (!readExactFile(&f, hdr[0..])) {
        file_mod.close(&f);
        return error.ReadFailed;
    }
    const count = u32LE(hdr[0..]);
    if (count > MAX_CHAPTERS) {
        file_mod.close(&f);
        return error.Malformed;
    }
    var hbuf: [MAX_CHAPTER_HREF]u8 = undefined;
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        var lbuf: [2]u8 = undefined;
        if (!readExactFile(&f, lbuf[0..])) {
            file_mod.close(&f);
            return error.ReadFailed;
        }
        const n = u16LE(lbuf[0..]);
        if (n > MAX_CHAPTER_HREF) {
            file_mod.close(&f);
            return error.Malformed;
        }
        if (!readExactFile(&f, hbuf[0..n])) {
            file_mod.close(&f);
            return error.ReadFailed;
        }
        if (n == target.len and eq(hbuf[0..n], target)) {
            file_mod.close(&f);
            return i;
        }
    }
    file_mod.close(&f);
    return book.NO_CHAPTER;
}
