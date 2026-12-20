// book.zig — z98epub library record model, escaping, SHA-256 identity, and
// deterministic bookNNN.ini encode/decode. Consumes std_crypto for SHA-256 and
// common/store_big only for the 64 KiB record cap. No ZIP/OPF/XML parsing here;
// import extraction is done by std_epub in library.zig.

const arena_mod = @import("std_arena.zig");
const crypto = @import("std_crypto.zig");
const parse_mod = @import("std_parse.zig");
const store_big = @import("../common/store_big.zig");

pub const MAX_CHAPTERS: usize = 1000;
pub const MAX_TOC: usize = 2048;
pub const MAX_BOOKMARKS: usize = 256;
pub const NO_CHAPTER: u32 = 0xFFFFFFFF;
pub const RECORD_MAX_BYTES: usize = store_big.MAX_BIG_BYTES;
pub const HASH_HEX_LEN: usize = 64;
pub const ID_MAX: usize = 32;

pub const BookError = error{
    OutOfMemory,
    Malformed,
    BadUtf8,
    BadValue,
    TooLarge,
};

pub const TocEntry = struct {
    title: []const u8,
    href: []const u8,
    chapter: u32,
    depth: u16,
};

pub const Bookmark = struct {
    offset: i64,
    label: []const u8,
};

pub const BookRecord = struct {
    id: []const u8,
    hash: []const u8,
    title: []const u8,
    author: []const u8,
    size: u64,
    chapter_count: u32,
    progress: i64,
    toc: []const TocEntry,
    bookmarks: []const Bookmark,
};

pub const BookSummary = struct {
    slot: u32,
    id: []const u8,
    hash: []const u8,
    title: []const u8,
    author: []const u8,
    size: u64,
    chapter_count: u32,
    progress: i64,
    bookmark_count: u32,
};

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

fn contByte(b: u8) bool {
    return b >= 0x80 and b <= 0xBF;
}

pub fn validUtf8(s: []const u8) bool {
    var i: usize = 0;
    while (i < s.len) {
        const b = s[i];
        if (b < 0x80) {
            i += 1;
        } else if ((b & 0xE0) == 0xC0) {
            if (b < 0xC2 or i + 1 >= s.len) return false;
            if (!contByte(s[i + 1])) return false;
            i += 2;
        } else if ((b & 0xF0) == 0xE0) {
            if (i + 2 >= s.len) return false;
            const b1 = s[i + 1];
            const b2 = s[i + 2];
            if (!contByte(b1) or !contByte(b2)) return false;
            if (b == 0xE0 and b1 < 0xA0) return false;
            if (b == 0xED and b1 >= 0xA0) return false;
            i += 3;
        } else if ((b & 0xF8) == 0xF0) {
            if (b > 0xF4 or i + 3 >= s.len) return false;
            const b1 = s[i + 1];
            const b2 = s[i + 2];
            const b3 = s[i + 3];
            if (!contByte(b1) or !contByte(b2) or !contByte(b3)) return false;
            if (b == 0xF0 and b1 < 0x90) return false;
            if (b == 0xF4 and b1 > 0x8F) return false;
            i += 4;
        } else {
            return false;
        }
    }
    return true;
}

fn hexNib(v: u8) u8 {
    if (v < 10) return @intCast(u8, '0' + v);
    return @intCast(u8, 'a' + (v - 10));
}

pub fn sha256Hex(bytes: []const u8, out: *[HASH_HEX_LEN]u8) void {
    var st = crypto.sha256Init();
    crypto.sha256Update(&st, bytes);
    var digest: [32]u8 = undefined;
    crypto.sha256Final(&st, &digest);
    var i: usize = 0;
    while (i < 32) : (i += 1) {
        out[i * 2] = hexNib(digest[i] >> 4);
        out[i * 2 + 1] = hexNib(digest[i] & 15);
    }
}

fn isLowerHex(s: []const u8) bool {
    if (s.len != HASH_HEX_LEN) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (!((c >= '0' and c <= '9') or (c >= 'a' and c <= 'f'))) return false;
    }
    return true;
}

fn isIdChar(c: u8) bool {
    return (c >= '0' and c <= '9') or (c >= 'a' and c <= 'z') or
        (c >= 'A' and c <= 'Z') or c == '~' or c == '-' or c == '_';
}

fn validId(s: []const u8) bool {
    if (s.len == 0 or s.len > ID_MAX) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (!isIdChar(s[i])) return false;
    }
    return true;
}

fn allocAligned(arena: *arena_mod.Arena, size: usize, alignment: usize) ?[*]u8 {
    const extra = alignment - 1;
    const raw = arena_mod.alloc(arena, size + extra) catch return null;
    const addr = @ptrToInt(raw);
    const rem = addr % alignment;
    if (rem == 0) return raw;
    return @intToPtr([*]u8, addr + (alignment - rem));
}

fn allocToc(arena: *arena_mod.Arena, n: usize) BookError![]TocEntry {
    if (n == 0) {
        const raw = arena_mod.alloc(arena, 0) catch return error.OutOfMemory;
        return @ptrCast([*]TocEntry, raw)[0..0];
    }
    const raw = allocAligned(arena, n * @sizeOf(TocEntry), 8) orelse return error.OutOfMemory;
    return @ptrCast([*]TocEntry, raw)[0..n];
}

fn allocBookmarks(arena: *arena_mod.Arena, n: usize) BookError![]Bookmark {
    if (n == 0) {
        const raw = arena_mod.alloc(arena, 0) catch return error.OutOfMemory;
        return @ptrCast([*]Bookmark, raw)[0..0];
    }
    const raw = allocAligned(arena, n * @sizeOf(Bookmark), 8) orelse return error.OutOfMemory;
    return @ptrCast([*]Bookmark, raw)[0..n];
}

fn encodedFieldLen(field: []const u8) usize {
    var n: usize = 0;
    var i: usize = 0;
    while (i < field.len) : (i += 1) {
        const c = field[i];
        if (c == '\\' or c == '\t' or c == '\n' or c == '\r') {
            n += 2;
        } else if (c < 0x20 or c == 0x7F) {
            n += 4;
        } else {
            n += 1;
        }
    }
    return n;
}

fn hexVal(c: u8) ?u8 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'f') return c - 'a' + 10;
    if (c >= 'A' and c <= 'F') return c - 'A' + 10;
    return null;
}

fn hexByte(c: u8) u8 {
    if (c < 10) return c + '0';
    return c - 10 + 'a';
}

fn encodeField(field: []const u8, dst: []u8, at: *usize) void {
    var i: usize = 0;
    while (i < field.len) : (i += 1) {
        const c = field[i];
        if (c == '\\') {
            dst[at.*] = '\\';
            dst[at.* + 1] = '\\';
            at.* += 2;
        } else if (c == '\t') {
            dst[at.*] = '\\';
            dst[at.* + 1] = 't';
            at.* += 2;
        } else if (c == '\n') {
            dst[at.*] = '\\';
            dst[at.* + 1] = 'n';
            at.* += 2;
        } else if (c == '\r') {
            dst[at.*] = '\\';
            dst[at.* + 1] = 'r';
            at.* += 2;
        } else if (c < 0x20 or c == 0x7F) {
            dst[at.*] = '\\';
            dst[at.* + 1] = 'x';
            dst[at.* + 2] = hexByte(c >> 4);
            dst[at.* + 3] = hexByte(c & 15);
            at.* += 4;
        } else {
            dst[at.*] = c;
            at.* += 1;
        }
    }
}

fn decodeFieldInPlace(seg: []u8, out_len: *usize) bool {
    var r: usize = 0;
    var w: usize = 0;
    while (r < seg.len) {
        const c = seg[r];
        if (c == '\\') {
            r += 1;
            if (r >= seg.len) return false;
            const e = seg[r];
            if (e == '\\') {
                seg[w] = '\\';
                w += 1;
                r += 1;
            } else if (e == 't') {
                seg[w] = '\t';
                w += 1;
                r += 1;
            } else if (e == 'n') {
                seg[w] = '\n';
                w += 1;
                r += 1;
            } else if (e == 'r') {
                seg[w] = '\r';
                w += 1;
                r += 1;
            } else if (e == 'x') {
                if (r + 2 >= seg.len) return false;
                const hi = hexVal(seg[r + 1]) orelse return false;
                const lo = hexVal(seg[r + 2]) orelse return false;
                seg[w] = (hi << 4) | lo;
                w += 1;
                r += 3;
            } else {
                return false;
            }
        } else {
            if (c < 0x20 or c == 0x7F) return false;
            seg[w] = c;
            w += 1;
            r += 1;
        }
    }
    out_len.* = w;
    return true;
}

fn appendStr(dst: []u8, at: *usize, s: []const u8) bool {
    if (at.* + s.len > dst.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) dst[at.* + i] = s[i];
    at.* += s.len;
    return true;
}

fn appendByte(dst: []u8, at: *usize, c: u8) bool {
    if (at.* >= dst.len) return false;
    dst[at.*] = c;
    at.* += 1;
    return true;
}

fn digitsU32(v: u32) usize {
    var tmp: [12]u8 = undefined;
    return parse_mod.utoa(tmp[0..], v).len;
}

fn digitsU64(v: u64) usize {
    var tmp: [24]u8 = undefined;
    return parse_mod.utoa64(tmp[0..], v).len;
}

fn digitsI64(v: i64) usize {
    var tmp: [24]u8 = undefined;
    return parse_mod.itoa64(tmp[0..], v).len;
}
pub fn tocEntryBytes(idx: u32, title: []const u8, href: []const u8, chapter: u32, depth: u16) usize {
    var need: usize = 0;
    need += 4 + digitsU32(idx) + 7 + encodedFieldLen(title) + 1;
    need += 4 + digitsU32(idx) + 6 + encodedFieldLen(href) + 1;
    need += 4 + digitsU32(idx) + 9 + digitsU32(chapter) + 1;
    need += 4 + digitsU32(idx) + 7 + digitsU32(@intCast(u32, depth)) + 1;
    return need;
}

pub fn metadataBaseBytes(id_len: usize, hash_len: usize, title: []const u8, author: []const u8, size: u64, chapter_count: u32, toc_len: usize, progress: i64) usize {
    var need: usize = 0;
    need += 7 + 3 + id_len + 1;
    need += 5 + hash_len + 1;
    need += 6 + encodedFieldLen(title) + 1;
    need += 7 + encodedFieldLen(author) + 1;
    need += 5 + digitsU64(size) + 1;
    need += 14 + digitsU32(chapter_count) + 1;
    need += 10 + digitsU32(@intCast(u32, toc_len)) + 1;
    need += 11 + 7 + digitsI64(progress) + 1;
    return need;
}

fn appendU32(dst: []u8, at: *usize, v: u32) bool {
    var tmp: [12]u8 = undefined;
    return appendStr(dst, at, parse_mod.utoa(tmp[0..], v));
}

fn appendU64(dst: []u8, at: *usize, v: u64) bool {
    var tmp: [24]u8 = undefined;
    return appendStr(dst, at, parse_mod.utoa64(tmp[0..], v));
}

fn appendI64(dst: []u8, at: *usize, v: i64) bool {
    var tmp: [24]u8 = undefined;
    return appendStr(dst, at, parse_mod.itoa64(tmp[0..], v));
}

pub fn encodeRecord(arena: *arena_mod.Arena, rec: BookRecord) BookError![]u8 {
    if (!validId(rec.id)) return error.BadValue;
    if (!isLowerHex(rec.hash)) return error.BadValue;
    if (!validUtf8(rec.title) or !validUtf8(rec.author)) return error.BadUtf8;
    if (rec.chapter_count > MAX_CHAPTERS) return error.BadValue;
    if (rec.toc.len > MAX_TOC) return error.TooLarge;
    if (rec.bookmarks.len > MAX_BOOKMARKS) return error.TooLarge;
    var ti: usize = 0;
    while (ti < rec.toc.len) : (ti += 1) {
        if (!validUtf8(rec.toc[ti].title) or !validUtf8(rec.toc[ti].href)) return error.BadUtf8;
    }
    var bi: usize = 0;
    while (bi < rec.bookmarks.len) : (bi += 1) {
        if (!validUtf8(rec.bookmarks[bi].label)) return error.BadUtf8;
    }

    var need = metadataBaseBytes(rec.id.len, rec.hash.len, rec.title, rec.author, rec.size, rec.chapter_count, rec.toc.len, rec.progress);
    ti = 0;
    while (ti < rec.toc.len) : (ti += 1) {
        need += tocEntryBytes(@intCast(u32, ti), rec.toc[ti].title, rec.toc[ti].href, rec.toc[ti].chapter, rec.toc[ti].depth);
    }
    bi = 0;
    while (bi < rec.bookmarks.len) : (bi += 1) {
        const bidx: u32 = @intCast(u32, bi);
        need += 1 + 9 + digitsU32(bidx) + 2;
        need += 7 + digitsI64(rec.bookmarks[bi].offset) + 1;
        need += 6 + encodedFieldLen(rec.bookmarks[bi].label) + 1;
    }
    if (need > RECORD_MAX_BYTES) return error.TooLarge;
    const raw = arena_mod.alloc(arena, need) catch return error.OutOfMemory;
    const out = raw[0..need];
    var at: usize = 0;
    if (!appendStr(out, &at, "[book]\n")) return error.TooLarge;
    if (!appendStr(out, &at, "id=")) return error.TooLarge;
    if (!appendStr(out, &at, rec.id)) return error.TooLarge;
    if (!appendByte(out, &at, '\n')) return error.TooLarge;
    if (!appendStr(out, &at, "hash=")) return error.TooLarge;
    if (!appendStr(out, &at, rec.hash)) return error.TooLarge;
    if (!appendByte(out, &at, '\n')) return error.TooLarge;
    if (!appendStr(out, &at, "title=")) return error.TooLarge;
    encodeField(rec.title, out, &at);
    if (!appendByte(out, &at, '\n')) return error.TooLarge;
    if (!appendStr(out, &at, "author=")) return error.TooLarge;
    encodeField(rec.author, out, &at);
    if (!appendByte(out, &at, '\n')) return error.TooLarge;
    if (!appendStr(out, &at, "size=")) return error.TooLarge;
    if (!appendU64(out, &at, rec.size)) return error.TooLarge;
    if (!appendByte(out, &at, '\n')) return error.TooLarge;
    if (!appendStr(out, &at, "chapter_count=")) return error.TooLarge;
    if (!appendU32(out, &at, rec.chapter_count)) return error.TooLarge;
    if (!appendByte(out, &at, '\n')) return error.TooLarge;
    if (!appendStr(out, &at, "toc_count=")) return error.TooLarge;
    if (!appendU32(out, &at, @intCast(u32, rec.toc.len))) return error.TooLarge;
    if (!appendByte(out, &at, '\n')) return error.TooLarge;
    ti = 0;
    while (ti < rec.toc.len) : (ti += 1) {
        const idx: u32 = @intCast(u32, ti);
        const e = &rec.toc[ti];
        if (!appendStr(out, &at, "toc.")) return error.TooLarge;
        if (!appendU32(out, &at, idx)) return error.TooLarge;
        if (!appendStr(out, &at, ".title=")) return error.TooLarge;
        encodeField(e.title, out, &at);
        if (!appendByte(out, &at, '\n')) return error.TooLarge;
        if (!appendStr(out, &at, "toc.")) return error.TooLarge;
        if (!appendU32(out, &at, idx)) return error.TooLarge;
        if (!appendStr(out, &at, ".href=")) return error.TooLarge;
        encodeField(e.href, out, &at);
        if (!appendByte(out, &at, '\n')) return error.TooLarge;
        if (!appendStr(out, &at, "toc.")) return error.TooLarge;
        if (!appendU32(out, &at, idx)) return error.TooLarge;
        if (!appendStr(out, &at, ".chapter=")) return error.TooLarge;
        if (!appendU32(out, &at, e.chapter)) return error.TooLarge;
        if (!appendByte(out, &at, '\n')) return error.TooLarge;
        if (!appendStr(out, &at, "toc.")) return error.TooLarge;
        if (!appendU32(out, &at, idx)) return error.TooLarge;
        if (!appendStr(out, &at, ".depth=")) return error.TooLarge;
        if (!appendU32(out, &at, @intCast(u32, e.depth))) return error.TooLarge;
        if (!appendByte(out, &at, '\n')) return error.TooLarge;
    }
    if (!appendStr(out, &at, "[progress]\n")) return error.TooLarge;
    if (!appendStr(out, &at, "offset=")) return error.TooLarge;
    if (!appendI64(out, &at, rec.progress)) return error.TooLarge;
    if (!appendByte(out, &at, '\n')) return error.TooLarge;
    bi = 0;
    while (bi < rec.bookmarks.len) : (bi += 1) {
        const bidx: u32 = @intCast(u32, bi);
        const bm = &rec.bookmarks[bi];
        if (!appendByte(out, &at, '[')) return error.TooLarge;
        if (!appendStr(out, &at, "bookmark.")) return error.TooLarge;
        if (!appendU32(out, &at, bidx)) return error.TooLarge;
        if (!appendStr(out, &at, "]\n")) return error.TooLarge;
        if (!appendStr(out, &at, "offset=")) return error.TooLarge;
        if (!appendI64(out, &at, bm.offset)) return error.TooLarge;
        if (!appendByte(out, &at, '\n')) return error.TooLarge;
        if (!appendStr(out, &at, "label=")) return error.TooLarge;
        encodeField(bm.label, out, &at);
        if (!appendByte(out, &at, '\n')) return error.TooLarge;
    }
    if (at != need) return error.Malformed;
    return out[0..at];
}

fn lineAtMut(body: []u8, pos: *usize) ?[]u8 {
    if (pos.* >= body.len) return null;
    var end = pos.*;
    while (end < body.len and body[end] != '\n') : (end += 1) {}
    const line = body[pos.*..end];
    if (end < body.len) pos.* = end + 1 else pos.* = end;
    return line;
}

fn hasCr(line: []const u8) bool {
    var i: usize = 0;
    while (i < line.len) : (i += 1) {
        if (line[i] == '\r') return true;
    }
    return false;
}

fn splitKV(line: []u8, key: *[]const u8, val: *[]u8) bool {
    var i: usize = 0;
    while (i < line.len and line[i] != '=') : (i += 1) {}
    if (i == 0 or i >= line.len) return false;
    key.* = line[0..i];
    val.* = line[i + 1 .. line.len];
    return true;
}

fn parseBookmarkSection(sec: []const u8, out_idx: *u32) bool {
    if (!startsWith(sec, "bookmark.")) return false;
    const ds = sec[9..];
    if (ds.len == 0) return false;
    const v = parse_mod.parseUint(ds) orelse return false;
    out_idx.* = v;
    return true;
}

fn parseTocKey(key: []const u8, out_idx: *u32, out_field: *[]const u8) bool {
    if (!startsWith(key, "toc.")) return false;
    var p: usize = 4;
    const start = p;
    while (p < key.len and key[p] >= '0' and key[p] <= '9') : (p += 1) {}
    if (p == start or p >= key.len or key[p] != '.') return false;
    const v = parse_mod.parseUint(key[start..p]) orelse return false;
    out_idx.* = v;
    out_field.* = key[p + 1 .. key.len];
    return true;
}

pub fn decodeRecord(arena: *arena_mod.Arena, body: []u8) BookError!BookRecord {
    if (body.len == 0 or body[body.len - 1] != '\n') return error.Malformed;
    if (!validUtf8(body)) return error.BadUtf8;

    // Pass 1: section structure, toc_count, bookmark count.
    var toc_count: u32 = 0;
    var toc_count_set = false;
    var book_seen = false;
    var progress_seen = false;
    var bm_count: u32 = 0;
    var section: u8 = 0;
    var pos: usize = 0;
    while (lineAtMut(body, &pos)) |line| {
        if (line.len == 0 or hasCr(line)) return error.Malformed;
        if (line[0] == '[') {
            if (line.len < 3 or line[line.len - 1] != ']') return error.Malformed;
            const sec = line[1 .. line.len - 1];
            if (eq(sec, "book")) {
                if (book_seen) return error.Malformed;
                book_seen = true;
                section = 1;
            } else if (eq(sec, "progress")) {
                if (progress_seen) return error.Malformed;
                progress_seen = true;
                section = 2;
            } else {
                var bidx: u32 = 0;
                if (!parseBookmarkSection(sec, &bidx)) return error.Malformed;
                if (bidx != bm_count) return error.Malformed;
                bm_count += 1;
                section = 3;
            }
        } else if (section == 1) {
            var key: []const u8 = "";
            var val: []u8 = line[0..0];
            if (!splitKV(line, &key, &val)) return error.Malformed;
            if (eq(key, "toc_count")) {
                if (toc_count_set) return error.Malformed;
                toc_count = parse_mod.parseUint(val) orelse return error.Malformed;
                toc_count_set = true;
            }
        }
    }
    if (!book_seen or !progress_seen or !toc_count_set) return error.Malformed;
    if (toc_count > MAX_TOC) return error.TooLarge;
    if (bm_count > MAX_BOOKMARKS) return error.TooLarge;

    const toc = try allocToc(arena, @intCast(usize, toc_count));
    const bms = try allocBookmarks(arena, @intCast(usize, bm_count));
    var toc_flags: [MAX_TOC]u8 = undefined;
    var bm_flags: [MAX_BOOKMARKS]u8 = undefined;
    var i: usize = 0;
    while (i < toc.len) : (i += 1) {
        toc[i] = TocEntry{ .title = "", .href = "", .chapter = NO_CHAPTER, .depth = 0 };
        toc_flags[i] = 0;
    }
    i = 0;
    while (i < bms.len) : (i += 1) {
        bms[i] = Bookmark{ .offset = 0, .label = "" };
        bm_flags[i] = 0;
    }

    // Pass 2: fields.
    var bf: u8 = 0;
    var pf: u8 = 0;
    var id_s: []const u8 = "";
    var hash_s: []const u8 = "";
    var title_s: []const u8 = "";
    var author_s: []const u8 = "";
    var size_v: u64 = 0;
    var chapter_count: u32 = 0;
    var progress_v: i64 = 0;
    var bm_seen: u32 = 0;
    var cur_bm: u32 = 0;
    section = 0;
    pos = 0;
    while (lineAtMut(body, &pos)) |line| {
        if (line.len == 0 or hasCr(line)) return error.Malformed;
        if (line[0] == '[') {
            const sec = line[1 .. line.len - 1];
            if (eq(sec, "book")) {
                section = 1;
            } else if (eq(sec, "progress")) {
                section = 2;
            } else {
                var bidx: u32 = 0;
                if (!parseBookmarkSection(sec, &bidx)) return error.Malformed;
                if (bidx != bm_seen) return error.Malformed;
                cur_bm = bidx;
                bm_seen += 1;
                section = 3;
            }
            continue;
        }
        var key: []const u8 = "";
        var val: []u8 = line[0..0];
        if (!splitKV(line, &key, &val)) return error.Malformed;
        if (section == 1) {
            if (eq(key, "id")) {
                if ((bf & 1) != 0) return error.Malformed;
                id_s = val;
                bf = bf | 1;
            } else if (eq(key, "hash")) {
                if ((bf & 2) != 0) return error.Malformed;
                hash_s = val;
                bf = bf | 2;
            } else if (eq(key, "title")) {
                if ((bf & 4) != 0) return error.Malformed;
                var dl: usize = 0;
                if (!decodeFieldInPlace(val, &dl)) return error.Malformed;
                title_s = val[0..dl];
                bf = bf | 4;
            } else if (eq(key, "author")) {
                if ((bf & 8) != 0) return error.Malformed;
                var dl2: usize = 0;
                if (!decodeFieldInPlace(val, &dl2)) return error.Malformed;
                author_s = val[0..dl2];
                bf = bf | 8;
            } else if (eq(key, "size")) {
                if ((bf & 16) != 0) return error.Malformed;
                size_v = parse_mod.parseUint64(val) orelse return error.Malformed;
                bf = bf | 16;
            } else if (eq(key, "chapter_count")) {
                if ((bf & 32) != 0) return error.Malformed;
                chapter_count = parse_mod.parseUint(val) orelse return error.Malformed;
                bf = bf | 32;
            } else if (eq(key, "toc_count")) {
                if ((bf & 64) != 0) return error.Malformed;
                const tc = parse_mod.parseUint(val) orelse return error.Malformed;
                if (tc != toc_count) return error.Malformed;
                bf = bf | 64;
            } else {
                var tidx: u32 = 0;
                var field: []const u8 = "";
                if (!parseTocKey(key, &tidx, &field)) return error.Malformed;
                if (tidx >= toc_count) return error.Malformed;
                const at: usize = @intCast(usize, tidx);
                if (eq(field, "title")) {
                    if ((toc_flags[at] & 1) != 0) return error.Malformed;
                    var dl3: usize = 0;
                    if (!decodeFieldInPlace(val, &dl3)) return error.Malformed;
                    toc[at].title = val[0..dl3];
                    toc_flags[at] = toc_flags[at] | 1;
                } else if (eq(field, "href")) {
                    if ((toc_flags[at] & 2) != 0) return error.Malformed;
                    var dl4: usize = 0;
                    if (!decodeFieldInPlace(val, &dl4)) return error.Malformed;
                    toc[at].href = val[0..dl4];
                    toc_flags[at] = toc_flags[at] | 2;
                } else if (eq(field, "chapter")) {
                    if ((toc_flags[at] & 4) != 0) return error.Malformed;
                    toc[at].chapter = parse_mod.parseUint(val) orelse return error.Malformed;
                    toc_flags[at] = toc_flags[at] | 4;
                } else if (eq(field, "depth")) {
                    if ((toc_flags[at] & 8) != 0) return error.Malformed;
                    const dv = parse_mod.parseUint(val) orelse return error.Malformed;
                    if (dv > 65535) return error.Malformed;
                    toc[at].depth = @intCast(u16, dv);
                    toc_flags[at] = toc_flags[at] | 8;
                } else {
                    return error.Malformed;
                }
            }
        } else if (section == 2) {
            if (!eq(key, "offset") or (pf & 1) != 0) return error.Malformed;
            progress_v = parse_mod.parseInt64(val) orelse return error.Malformed;
            pf = pf | 1;
        } else if (section == 3) {
            const bi: usize = @intCast(usize, cur_bm);
            if (bi >= bms.len) return error.Malformed;
            if (eq(key, "offset")) {
                if ((bm_flags[bi] & 1) != 0) return error.Malformed;
                bms[bi].offset = parse_mod.parseInt64(val) orelse return error.Malformed;
                bm_flags[bi] = bm_flags[bi] | 1;
            } else if (eq(key, "label")) {
                if ((bm_flags[bi] & 2) != 0) return error.Malformed;
                var dl5: usize = 0;
                if (!decodeFieldInPlace(val, &dl5)) return error.Malformed;
                bms[bi].label = val[0..dl5];
                bm_flags[bi] = bm_flags[bi] | 2;
            } else {
                return error.Malformed;
            }
        } else {
            return error.Malformed;
        }
    }
    if (bf != 127 or pf != 1 or bm_seen != bm_count) return error.Malformed;
    i = 0;
    while (i < toc.len) : (i += 1) {
        if (toc_flags[i] != 15) return error.Malformed;
        if (!validUtf8(toc[i].title) or !validUtf8(toc[i].href)) return error.BadUtf8;
    }
    i = 0;
    while (i < bms.len) : (i += 1) {
        if (bm_flags[i] != 3) return error.Malformed;
        if (!validUtf8(bms[i].label)) return error.BadUtf8;
    }
    if (!validId(id_s) or !isLowerHex(hash_s)) return error.BadValue;
    if (!validUtf8(title_s) or !validUtf8(author_s)) return error.BadUtf8;
    if (chapter_count > MAX_CHAPTERS) return error.BadValue;
    return BookRecord{
        .id = id_s,
        .hash = hash_s,
        .title = title_s,
        .author = author_s,
        .size = size_v,
        .chapter_count = chapter_count,
        .progress = progress_v,
        .toc = toc,
        .bookmarks = bms,
    };
}
