// std_epub.zig — Z98 std lib L5: EPUB container/OPF/spine/TOC reader model.
//
// Consumes std_zip (central-directory list + entry extract), std_xml (pull
// parser), std_html/std_flow (chapter document), and std_arena. Flat
// arena-owned results: EpubBook/EpubChapter/EpubToc/EpubLink. The module is
// import-time extraction friendly: open() reads only container.xml, the OPF,
// and TOC resources; extractChapterRaw() materializes one requested chapter
// (<= 1 MiB) and parseChapterDoc() wraps it into std_flow.Doc via std_html.
//
// Caps: archive <= 2 MiB, chapters <= 1 MiB, ZIP entries <= 2048, entry/path
// names <= 256, TOC depth <= 8 levels (top level depth 0; deeper entries are
// dropped). Paths are decoded/normalized; traversal, absolute, backslash, drive
// and '..' archive paths are rejected. ZIP/XML corruption maps to BadArchive/
// BadManifest (MissingContainer/MissingOpf where a required resource is absent);
// archive/chapter caps map to ArchiveTooLarge/ChapterTooLarge.
//
// resolveLink returns null for external/malformed/unresolvable hrefs (the app
// detects external schemes from the raw href); EpubLink.fragment aliases the
// raw input href after '#', while EpubLink.href aliases the target chapter's
// arena-owned href.

const std = @import("std");
const std_arena = @import("std_arena.zig");
const std_zip = @import("std_zip.zig");
const std_xml = @import("std_xml.zig");
const std_html = @import("std_html.zig");
const std_flow = @import("std_flow.zig");

pub const EpubError = error{
    OutOfMemory,
    BadArchive,
    MissingContainer,
    MissingOpf,
    UnsupportedVersion,
    BadManifest,
    BadSpine,
    TooManyEntries,
    ArchiveTooLarge,
    ChapterTooLarge,
    InvalidLink,
};

pub const EpubChapter = struct {
    id: []const u8,
    href: []const u8,
    media_type: []const u8,
};

pub const EpubToc = struct {
    title: []const u8,
    href: []const u8,
    chapter: u32,
    depth: u16,
};

pub const EpubLink = struct {
    chapter: u32,
    href: []const u8,
    fragment: []const u8,
};

pub const EpubBook = struct {
    title: []const u8,
    author: []const u8,
    chapters: []const EpubChapter,
    spine_order: []const u32,
    toc: []const EpubToc,
};

pub const EpubEntry = struct {
    name: []const u8,
    raw_name: []const u8,
    method: u16,
    crc32: u32,
    compressed: u32,
    uncompressed: u32,
    local_offset: u32,
};

pub const EpubOpened = struct {
    book: EpubBook,
    entries: []const EpubEntry,
    chapter_entries: []const u32,
};

pub const HtmlError = std_html.HtmlError;

pub const EPUB_ARCHIVE_MAX: usize = 2 * 1024 * 1024;
pub const EPUB_CHAPTER_MAX: usize = 1024 * 1024;
pub const EPUB_MAX_ENTRIES: usize = 2048;
pub const EPUB_MAX_NAME: usize = 256;
pub const EPUB_TOC_MAX_DEPTH: u16 = 8;
pub const NO_CHAPTER: u32 = 0xFFFFFFFF;
pub const NO_ENTRY: u32 = 0xFFFFFFFF;

const NO_INDEX: u32 = 0xFFFFFFFF;
const PATH_CAP: usize = 2048;
const TEXT_CAP: usize = 4096;
const AUTHOR_CAP: usize = 8192;
const ID_CAP: usize = 512;
const EPUB_OPS_NS: []const u8 = "http://www.idpf.org/2007/ops";
const OPF_MEDIA: []const u8 = "application/oebps-package+xml";
const XHTML_MEDIA: []const u8 = "application/xhtml+xml";
const NCX_MEDIA: []const u8 = "application/x-dtbncx+xml";
const CONTAINER_PATH: []const u8 = "META-INF/container.xml";
// Event-count guard for XML within EPUB_ARCHIVE_MAX (5x cap bytes; valid XML
// within the archive cap emits far fewer events).
const MAX_XML_EVENTS: u32 = 10000000;

const XmlHandler = fn (*void, *std_xml.Parser, std_xml.EventKind, *const std_xml.Node) EpubError!void;

// --- byte helpers -----------------------------------------------------------

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn eqIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        var x = a[i];
        var y = b[i];
        if (x >= 'A' and x <= 'Z') x = x + @intCast(u8, 32);
        if (y >= 'A' and y <= 'Z') y = y + @intCast(u8, 32);
        if (x != y) return false;
    }
    return true;
}

fn isSpaceByte(b: u8) bool {
    return b == ' ' or b == '\t' or b == '\r' or b == '\n';
}

fn isAlphaByte(b: u8) bool {
    return (b >= 'a' and b <= 'z') or (b >= 'A' and b <= 'Z');
}

fn isDigitByte(b: u8) bool {
    return b >= '0' and b <= '9';
}

fn trimSpan(s: []const u8) []const u8 {
    var a: usize = 0;
    var e: usize = s.len;
    while (a < e and isSpaceByte(s[a])) : (a += 1) {}
    while (e > a and isSpaceByte(s[e - 1])) : (e -= 1) {}
    return s[a..e];
}

fn tokenContains(s: []const u8, want: []const u8) bool {
    var i: usize = 0;
    while (i < s.len) {
        while (i < s.len and isSpaceByte(s[i])) : (i += 1) {}
        const start = i;
        while (i < s.len and !isSpaceByte(s[i])) : (i += 1) {}
        if (i > start and eqBytes(s[start..i], want)) return true;
    }
    return false;
}

fn startsWith(s: []const u8, p: []const u8) bool {
    if (p.len > s.len) return false;
    var i: usize = 0;
    while (i < p.len) : (i += 1) {
        if (s[i] != p[i]) return false;
    }
    return true;
}

fn alignArena(arena: *std_arena.Arena, align: usize) EpubError!void {
    if (arena.used > arena.capacity) return error.OutOfMemory;
    const addr: usize = @ptrToInt(arena.data) + arena.used;
    const mod = addr % align;
    var pad: usize = 0;
    if (mod != 0) pad = align - mod;
    if (pad > arena.capacity - arena.used) return error.OutOfMemory;
    arena.used += pad;
    return;
}

fn copyStr(arena: *std_arena.Arena, s: []const u8) EpubError![]const u8 {
    if (s.len == 0) return "";
    const raw = std_arena.alloc(arena, s.len) catch return error.OutOfMemory;
    var i: usize = 0;
    while (i < s.len) : (i += 1) raw[i] = s[i];
    return raw[0..s.len];
}


fn allocChapters(arena: *std_arena.Arena, n: usize) EpubError![]EpubChapter {
    if (n == 0) {
        const raw = std_arena.alloc(arena, 0) catch return error.OutOfMemory;
        return @ptrCast([*]EpubChapter, raw)[0..0];
    }
    try alignArena(arena, 8);
    const raw = std_arena.alloc(arena, n * @sizeOf(EpubChapter)) catch return error.OutOfMemory;
    return @ptrCast([*]EpubChapter, raw)[0..n];
}

fn allocSpineRefs(arena: *std_arena.Arena, n: usize) EpubError![]SpineRef {
    if (n == 0) {
        const raw = std_arena.alloc(arena, 0) catch return error.OutOfMemory;
        return @ptrCast([*]SpineRef, raw)[0..0];
    }
    try alignArena(arena, 8);
    const raw = std_arena.alloc(arena, n * @sizeOf(SpineRef)) catch return error.OutOfMemory;
    return @ptrCast([*]SpineRef, raw)[0..n];
}

fn allocU32(arena: *std_arena.Arena, n: usize) EpubError![]u32 {
    if (n == 0) {
        const raw = std_arena.alloc(arena, 0) catch return error.OutOfMemory;
        return @ptrCast([*]u32, raw)[0..0];
    }
    try alignArena(arena, 8);
    const raw = std_arena.alloc(arena, n * @sizeOf(u32)) catch return error.OutOfMemory;
    return @ptrCast([*]u32, raw)[0..n];
}

fn allocToc(arena: *std_arena.Arena, n: usize) EpubError![]EpubToc {
    if (n == 0) {
        const raw = std_arena.alloc(arena, 0) catch return error.OutOfMemory;
        return @ptrCast([*]EpubToc, raw)[0..0];
    }
    try alignArena(arena, 8);
    const raw = std_arena.alloc(arena, n * @sizeOf(EpubToc)) catch return error.OutOfMemory;
    return @ptrCast([*]EpubToc, raw)[0..n];
}

// --- path helpers -----------------------------------------------------------

fn hexVal(c: u8) i32 {
    if (c >= '0' and c <= '9') return @intCast(i32, c - '0');
    if (c >= 'a' and c <= 'f') return @intCast(i32, c - 'a' + 10);
    if (c >= 'A' and c <= 'F') return @intCast(i32, c - 'A' + 10);
    return -1;
}

fn percentDecode(src: []const u8, out: []u8, out_len: *usize) bool {
    if (src.len > out.len) return false;
    var i: usize = 0;
    var n: usize = 0;
    while (i < src.len) {
        const c = src[i];
        if (c == '%') {
            if (i + 2 >= src.len) return false;
            const hi = hexVal(src[i + 1]);
            const lo = hexVal(src[i + 2]);
            if (hi < 0 or lo < 0) return false;
            const v: u8 = @intCast(u8, hi * 16 + lo);
            if (v == 0) return false;
            out[n] = v;
            n += 1;
            i += 3;
        } else {
            if (c == 0) return false;
            out[n] = c;
            n += 1;
            i += 1;
        }
    }
    out_len.* = n;
    return true;
}

fn hasBackslash(s: []const u8) bool {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == '\\') return true;
    }
    return false;
}

fn popSegment(out: []u8, len: *usize) bool {
    if (len.* == 0) return false;
    var i: usize = len.*;
    while (i > 0) {
        i -= 1;
        if (out[i] == '/') {
            len.* = i;
            return true;
        }
    }
    len.* = 0;
    return true;
}

fn appendSegment(out: []u8, len: *usize, seg: []const u8) bool {
    if (seg.len == 0) return true;
    var need: usize = seg.len;
    if (len.* > 0) need += 1;
    if (len.* > out.len or need > out.len - len.*) return false;
    if (len.* > 0) {
        out[len.*] = '/';
        len.* += 1;
    }
    var i: usize = 0;
    while (i < seg.len) : (i += 1) {
        out[len.*] = seg[i];
        len.* += 1;
    }
    return true;
}

fn segmentHasColon(seg: []const u8) bool {
    var i: usize = 0;
    while (i < seg.len) : (i += 1) {
        if (seg[i] == ':') return true;
    }
    return false;
}

fn isDriveSegment(seg: []const u8) bool {
    return seg.len >= 2 and seg[1] == ':' and isAlphaByte(seg[0]);
}

fn normalizeRelative(base_file: []const u8, raw_rel: []const u8, allow_dotdot: bool, out: []u8, out_len: *usize) bool {
    if (raw_rel.len == 0) return false;
    if (raw_rel[0] == '/') return false;
    if (hasBackslash(raw_rel)) return false;
    var dec: [PATH_CAP]u8 = undefined;
    var dlen: usize = 0;
    if (!percentDecode(raw_rel, dec[0..], &dlen)) return false;
    if (dlen == 0) return false;
    if (dec[0] == '/') return false;
    if (hasBackslash(dec[0..dlen])) return false;
    var len: usize = 0;
    // Base directory (not the basename of base_file).
    if (base_file.len > 0) {
        var last: usize = base_file.len;
        while (last > 0) {
            last -= 1;
            if (base_file[last] == '/') break;
        }
        if (last > 0) {
            if (last > out.len) return false;
            var bi: usize = 0;
            while (bi < last) : (bi += 1) out[bi] = base_file[bi];
            len = last;
        } else if (base_file[0] == '/') {
            return false;
        }
    }
    var first_rel_seg: bool = true;
    var p: usize = 0;
    while (p < dlen) {
        while (p < dlen and dec[p] == '/') : (p += 1) {}
        if (p >= dlen) break;
        const sstart = p;
        while (p < dlen and dec[p] != '/') : (p += 1) {}
        const seg = dec[sstart..p];
        if (seg.len == 1 and seg[0] == '.') {
            continue;
        }
        if (seg.len == 2 and seg[0] == '.' and seg[1] == '.') {
            if (!allow_dotdot) return false;
            if (len == 0) return false;
            _ = popSegment(out, &len);
            first_rel_seg = false;
            continue;
        }
        if (isDriveSegment(seg)) return false;
        if (first_rel_seg) {
            first_rel_seg = false;
            if (segmentHasColon(seg)) return false;
        }
        if (len == 0 and segmentHasColon(seg)) return false;
        if (!appendSegment(out, &len, seg)) return false;
    }
    if (len == 0) return false;
    out_len.* = len;
    return true;
}

fn splitHref(raw: []const u8, path_part: *[]const u8, frag_part: *[]const u8, has_hash: *bool) void {
    var i: usize = 0;
    while (i < raw.len and raw[i] != '#') : (i += 1) {}
    if (i < raw.len) {
        path_part.* = raw[0..i];
        frag_part.* = raw[i + 1 ..];
        has_hash.* = true;
    } else {
        path_part.* = raw;
        frag_part.* = "";
        has_hash.* = false;
    }
}

// Resolve a TOC href relative to base_file. path_out is the normalized target
// path; full_out is path[#decoded-fragment] (stored in EpubToc.href).
fn resolveTocHref(base_file: []const u8, raw_href: []const u8, path_out: []u8, path_len: *usize, full_out: []u8, full_len: *usize) bool {
    if (raw_href.len == 0) return false;
    if (hasBackslash(raw_href)) return false;
    var pp: []const u8 = "";
    var fp: []const u8 = "";
    var has_hash = false;
    splitHref(raw_href, &pp, &fp, &has_hash);
    var plen: usize = 0;
    if (pp.len == 0) {
        if (base_file.len == 0 or base_file.len > path_out.len) return false;
        var i: usize = 0;
        while (i < base_file.len) : (i += 1) path_out[i] = base_file[i];
        plen = base_file.len;
    } else {
        if (!normalizeRelative(base_file, pp, true, path_out, &plen)) return false;
    }
    var frag: [PATH_CAP]u8 = undefined;
    var flen: usize = 0;
    if (has_hash) {
        if (!percentDecode(fp, frag[0..], &flen)) return false;
    }
    var n: usize = 0;
    if (plen > full_out.len) return false;
    var i: usize = 0;
    while (i < plen) : (i += 1) {
        full_out[n] = path_out[i];
        n += 1;
    }
    if (has_hash) {
        if (n + 1 + flen > full_out.len) return false;
        full_out[n] = '#';
        n += 1;
        i = 0;
        while (i < flen) : (i += 1) {
            full_out[n] = frag[i];
            n += 1;
        }
    }
    path_len.* = plen;
    full_len.* = n;
    return true;
}

// --- archive validation / lookup -------------------------------------------

fn preR16(src: []const u8, p: usize, out: *u16) bool {
    if (p > src.len or src.len - p < 2) return false;
    out.* = @intCast(u16, src[p]) | (@intCast(u16, src[p + 1]) << 8);
    return true;
}

fn preR32(src: []const u8, p: usize, out: *u32) bool {
    if (p > src.len or src.len - p < 4) return false;
    var v: u32 = @intCast(u32, src[p]);
    v |= @intCast(u32, src[p + 1]) << 8;
    v |= @intCast(u32, src[p + 2]) << 16;
    v |= @intCast(u32, src[p + 3]) << 24;
    out.* = v;
    return true;
}

// GC5: check entry count/name caps from the EOCD/central directory before
// std_zip.list allocates its entry table and raw name copies into the arena.
fn prescanZipCaps(src: []const u8) EpubError!void {
    if (src.len < 22) return error.BadArchive;
    const last: usize = src.len - 22;
    const min: usize = if (src.len >= 22 + 65535) src.len - 22 - 65535 else 0;
    var idx: usize = last;
    var eocd: usize = 0;
    var found = false;
    while (true) {
        if (src[idx] == 0x50 and src[idx + 1] == 0x4B and
            src[idx + 2] == 0x05 and src[idx + 3] == 0x06)
        {
            var clen: u16 = 0;
            if (!preR16(src, idx + 20, &clen)) clen = 0xFFFF;
            if (idx + 22 + @intCast(usize, clen) == src.len) {
                eocd = idx;
                found = true;
                break;
            }
        }
        if (idx == min) break;
        idx -= 1;
    }
    if (!found) return error.BadArchive;

    var disk: u16 = 0;
    var cd_disk: u16 = 0;
    var on_disk: u16 = 0;
    var total16: u16 = 0;
    var cd_size32: u32 = 0;
    var cd_off32: u32 = 0;
    if (!preR16(src, eocd + 4, &disk)) return error.BadArchive;
    if (!preR16(src, eocd + 6, &cd_disk)) return error.BadArchive;
    if (!preR16(src, eocd + 8, &on_disk)) return error.BadArchive;
    if (!preR16(src, eocd + 10, &total16)) return error.BadArchive;
    if (!preR32(src, eocd + 12, &cd_size32)) return error.BadArchive;
    if (!preR32(src, eocd + 16, &cd_off32)) return error.BadArchive;

    if (disk != 0 or cd_disk != 0 or on_disk != total16) return error.BadArchive;
    if (total16 == 0xFFFF or cd_size32 == 0xFFFFFFFF or cd_off32 == 0xFFFFFFFF) {
        return error.BadArchive;
    }

    const total: usize = @intCast(usize, total16);
    const cd_start: usize = @intCast(usize, cd_off32);
    const cd_size: usize = @intCast(usize, cd_size32);
    if (cd_start > src.len or cd_size > src.len - cd_start) return error.BadArchive;
    const cd_end: usize = cd_start + cd_size;
    if (cd_end > eocd) return error.BadArchive;
    if (total > cd_size / 46) return error.BadArchive;
    if (total > EPUB_MAX_ENTRIES) return error.TooManyEntries;

    var off: usize = cd_start;
    var i: usize = 0;
    while (i < total) : (i += 1) {
        if (off > cd_end or cd_end - off < 46) return error.BadArchive;
        var sig: u32 = 0;
        if (!preR32(src, off, &sig)) return error.BadArchive;
        if (sig != 0x02014B50) return error.BadArchive;
        var nlen: u16 = 0;
        var elen: u16 = 0;
        var clen2: u16 = 0;
        if (!preR16(src, off + 28, &nlen)) return error.BadArchive;
        if (!preR16(src, off + 30, &elen)) return error.BadArchive;
        if (!preR16(src, off + 32, &clen2)) return error.BadArchive;
        const nl: usize = @intCast(usize, nlen);
        if (nl > EPUB_MAX_NAME) return error.TooManyEntries;
        const rec_end: usize = off + 46 + nl + @intCast(usize, elen) + @intCast(usize, clen2);
        if (rec_end > cd_end) return error.BadArchive;
        off = rec_end;
    }
    return;
}

fn mapZipListError(e: std_zip.ZipError) EpubError {
    if (e == error.OutOfMemory) return error.OutOfMemory;
    if (e == error.TooLarge) return error.ArchiveTooLarge;
    return error.BadArchive;
}

fn hashName(s: []const u8) u32 {
    var h: u32 = 2166136261;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        h = h ^ @intCast(u32, s[i]);
        h = h *% 16777619;
    }
    return h;
}

fn mapOverError(over_kind: u8) EpubError {
    if (over_kind == 1) return error.ArchiveTooLarge;
    if (over_kind == 2) return error.ChapterTooLarge;
    return error.BadArchive;
}

fn listValidated(arena: *std_arena.Arena, archive_bytes: []const u8) EpubError![]EpubEntry {
    if (archive_bytes.len > EPUB_ARCHIVE_MAX) return error.ArchiveTooLarge;
    try prescanZipCaps(archive_bytes);
    const entries = std_zip.list(archive_bytes, arena) catch |e| {
        return mapZipListError(e);
    };

    if (entries.len > EPUB_MAX_ENTRIES) return error.TooManyEntries;
    var total: usize = 0;
    var i: usize = 0;
    while (i < entries.len) : (i += 1) {
        if (entries[i].name.len > EPUB_MAX_NAME) return error.TooManyEntries;
        if (total > EPUB_ARCHIVE_MAX) return error.TooManyEntries;
        total += entries[i].name.len;
    }
    if (total > EPUB_ARCHIVE_MAX) return error.TooManyEntries;
    var out: []EpubEntry = @ptrCast([*]EpubEntry, @intToPtr(*EpubEntry, 1))[0..0];
    if (entries.len > 0) {
        try alignArena(arena, 8);
        const raw = std_arena.alloc(arena, entries.len * @sizeOf(EpubEntry)) catch return error.OutOfMemory;
        out = @ptrCast([*]EpubEntry, raw)[0..entries.len];
    }
    const name_buf = std_arena.alloc(arena, total) catch return error.OutOfMemory;
    var slots: [4096]u16 = undefined;
    var si: usize = 0;
    while (si < slots.len) : (si += 1) slots[si] = 0xFFFF;
    var off: usize = 0;
    i = 0;
    while (i < entries.len) : (i += 1) {
        const rawlen = entries[i].name.len;
        var nlen: usize = 0;
        if (!normalizeRelative("", entries[i].name, false, name_buf[off .. off + rawlen], &nlen)) {
            return error.BadArchive;
        }
        out[i] = EpubEntry{
            .name = name_buf[off .. off + nlen],
            .raw_name = entries[i].name,
            .method = entries[i].method,
            .crc32 = entries[i].crc32,
            .compressed = entries[i].compressed,
            .uncompressed = entries[i].uncompressed,
            .local_offset = entries[i].local_offset,
        };
        var slot: usize = @intCast(usize, hashName(out[i].name) & 4095);
        while (slots[slot] != 0xFFFF) : (slot = (slot + 1) & 4095) {
            const prev: usize = @intCast(usize, slots[slot]);
            if (eqBytes(out[i].name, out[prev].name)) return error.BadArchive;
        }
        slots[slot] = @intCast(u16, i);
        off += rawlen;
    }
    return out;
}

fn findEntry(list: []const EpubEntry, path: []const u8) ?usize {
    var i: usize = 0;
    while (i < list.len) : (i += 1) {
        if (eqBytes(list[i].name, path)) return i;
    }
    return null;
}

fn mapZipExtractError(e: std_zip.ZipError, over_kind: u8) EpubError {
    if (e == error.OutOfMemory) return error.OutOfMemory;
    if (e == error.TooLarge) return mapOverError(over_kind);
    return error.BadArchive;
}

fn toZipEntry(e: EpubEntry) std_zip.Entry {
    return std_zip.Entry{
        .name = e.raw_name,
        .method = e.method,
        .crc32 = e.crc32,
        .compressed = e.compressed,
        .uncompressed = e.uncompressed,
        .local_offset = e.local_offset,
    };
}

fn extractEntry(arena: *std_arena.Arena, archive_bytes: []const u8, list: []const EpubEntry, idx: usize, max_len: usize, over_kind: u8) EpubError![]u8 {
    const ent = toZipEntry(list[idx]);
    const ulen: usize = @intCast(usize, ent.uncompressed);
    if (ulen > max_len) return mapOverError(over_kind);
    const raw = std_arena.alloc(arena, ulen) catch return error.OutOfMemory;
    const dst = raw[0..ulen];
    const got = std_zip.extract(archive_bytes, ent, dst) catch |e| {
        return mapZipExtractError(e, over_kind);
    };
    if (got != ulen) return error.BadArchive;
    return dst;
}

const Scratch = struct {
    out: *std_arena.Arena,
    given: *std_arena.Arena,
    tail_mode: bool,
    active: bool,
    saved_cap: usize,
    tmp: std_arena.Arena,
};

fn scratchInitTail(s: *Scratch, out: *std_arena.Arena) void {
    s.out = out;
    s.given = out;
    s.tail_mode = true;
    s.active = false;
    s.saved_cap = 0;
    s.tmp = std_arena.Arena{ .data = out.data, .capacity = 0, .used = 0 };
}

fn scratchInitGiven(s: *Scratch, out: *std_arena.Arena, given: *std_arena.Arena) void {
    s.out = out;
    s.given = given;
    s.tail_mode = false;
    s.active = false;
    s.saved_cap = 0;
    s.tmp = std_arena.Arena{ .data = given.data, .capacity = 0, .used = 0 };
}

fn scratchPrepare(s: *Scratch, need: usize) EpubError!*std_arena.Arena {
    var n = need;
    if (n == 0) n = 1;
    if (!s.tail_mode) {
        std_arena.reset(s.given);
        return s.given;
    }
    const cap = s.out.capacity;
    if (cap < n) return error.OutOfMemory;
    if (s.out.used > cap - n) return error.OutOfMemory;
    s.saved_cap = cap;
    const start = cap - n;
    s.out.capacity = start;
    s.tmp.data = s.out.data + start;
    s.tmp.capacity = n;
    s.tmp.used = 0;
    s.active = true;
    return &s.tmp;
}

fn scratchFinish(s: *Scratch) void {
    if (s.tail_mode and s.active) {
        s.out.capacity = s.saved_cap;
        s.active = false;
    }
}

fn scratchExtract(s: *Scratch, archive_bytes: []const u8, list: []const EpubEntry, idx: usize, max_len: usize, over_kind: u8, out: *[]u8) EpubError!void {
    const ulen: usize = @intCast(usize, list[idx].uncompressed);
    if (ulen > max_len) return mapOverError(over_kind);
    const ar = try scratchPrepare(s, ulen);
    const res = extractEntry(ar, archive_bytes, list, idx, max_len, over_kind);
    const dst = res catch |e| {
        scratchFinish(s);
        return e;
    };
    out.* = dst;
    return;
}

// --- XML event walker -------------------------------------------------------

fn mapXmlInternal(e: std_xml.XmlError) EpubError {
    if (e == error.OutOfMemory) return error.OutOfMemory;
    return error.BadManifest;
}

fn walkXml(src: []const u8, ctx: *void, handler: XmlHandler) EpubError!void {
    var xp = std_xml.parserInit(.utf8);
    var node: std_xml.Node = undefined;
    node.kind = 0;
    var ev = std_xml.feed(&xp, src, &node);
    var finishing = false;
    var guard: u32 = 0;
    while (guard < MAX_XML_EVENTS) : (guard += 1) {
        if (ev == .malformed) return mapXmlInternal(std_xml.errorCode(&xp));
        if (ev == .eof) return;
        if (ev == .need_more) {
            if (!finishing) finishing = true;
            ev = std_xml.finish(&xp, &node);
            continue;
        }
        if (ev != .none) try handler(ctx, &xp, ev, &node);
        ev = std_xml.feed(&xp, "", &node);
        if (ev == .need_more and !finishing) {
            finishing = true;
            ev = std_xml.finish(&xp, &node);
        }
    }
    return error.BadManifest;
}

fn findAttr(xp: *std_xml.Parser, local: []const u8, ns: []const u8) ?[]const u8 {
    const at = std_xml.attrs(xp);
    var i: usize = 0;
    while (i < at.len) : (i += 1) {
        if (eqBytes(at[i].local, local) and eqBytes(at[i].ns, ns)) return at[i].value;
    }
    return null;
}

fn findAttrAny(xp: *std_xml.Parser, local: []const u8) ?[]const u8 {
    const at = std_xml.attrs(xp);
    var i: usize = 0;
    while (i < at.len) : (i += 1) {
        if (eqBytes(at[i].local, local)) return at[i].value;
    }
    return null;
}

// --- container.xml ----------------------------------------------------------

const ContainerState = struct {
    found: bool,
    invalid: bool,
    path_buf: [PATH_CAP]u8,
    path_len: usize,
};

fn containerEvent(ctx: *void, xp: *std_xml.Parser, ev: std_xml.EventKind, node: *const std_xml.Node) EpubError!void {
    var st: *ContainerState = @ptrCast(*ContainerState, ctx);
    if (ev != .start_elem) return;
    if (!eqBytes(node.local, "rootfile")) return;
    if (st.found) return;
    const mt = findAttrAny(xp, "media-type") orelse return;
    if (!eqBytes(mt, OPF_MEDIA)) return;
    const fp = findAttrAny(xp, "full-path") orelse return;
    if (fp.len == 0 or fp.len > PATH_CAP) {
        st.invalid = true;
        return;
    }
    var plen: usize = 0;
    if (!normalizeRelative("", fp, false, st.path_buf[0..], &plen)) {
        st.invalid = true;
        return;
    }
    st.found = true;
    st.path_len = plen;
    return;
}

// --- OPF parse --------------------------------------------------------------

const SpineRef = struct {
    id: []const u8,
};

const OpfState = struct {
    arena: *std_arena.Arena,
    fill: bool,
    opf_path: []const u8,
    chapters: []EpubChapter,
    spine_refs: []SpineRef,
    chapter_count: u32,
    spine_count: u32,
    metadata_depth: u16,
    manifest_depth: u16,
    spine_depth: u16,
    capture: u8,
    capture_depth: u16,
    cap_buf: [TEXT_CAP]u8,
    cap_len: usize,
    title_buf: [TEXT_CAP]u8,
    title_len: usize,
    author_buf: [AUTHOR_CAP]u8,
    author_len: usize,
    nav_idx: u32,
    toc_id_buf: [ID_CAP]u8,
    toc_id_len: usize,
    toc_id_set: bool,
    root_seen: bool,
};

fn resetOpfMutable(st: *OpfState) void {
    st.chapter_count = 0;
    st.spine_count = 0;
    st.metadata_depth = 0xFFFF;
    st.manifest_depth = 0xFFFF;
    st.spine_depth = 0xFFFF;
    st.capture = 0;
    st.capture_depth = 0;
    st.cap_len = 0;
    st.title_len = 0;
    st.author_len = 0;
    st.nav_idx = NO_INDEX;
    st.toc_id_len = 0;
    st.toc_id_set = false;
    st.root_seen = false;
}

fn finishCapture(st: *OpfState) EpubError!void {
    const t = trimSpan(st.cap_buf[0..st.cap_len]);
    if (st.capture == 1) {
        if (t.len > 0 and st.title_len == 0) {
            if (t.len > TEXT_CAP) return error.BadManifest;
            var i: usize = 0;
            while (i < t.len) : (i += 1) st.title_buf[i] = t[i];
            st.title_len = t.len;
        }
    } else if (st.capture == 2) {
        if (t.len > 0) {
            const sep: usize = if (st.author_len > 0) 2 else 0;
            if (st.author_len + sep + t.len > AUTHOR_CAP) return error.BadManifest;
            if (sep == 2) {
                st.author_buf[st.author_len] = ',';
                st.author_buf[st.author_len + 1] = ' ';
                st.author_len += 2;
            }
            var i: usize = 0;
            while (i < t.len) : (i += 1) {
                st.author_buf[st.author_len] = t[i];
                st.author_len += 1;
            }
        }
    }
    st.capture = 0;
    st.cap_len = 0;
    return;
}

fn appendCapture(st: *OpfState, text: []const u8) EpubError!void {
    if (st.capture == 0 or text.len == 0) return;
    if (st.cap_len > TEXT_CAP or text.len > TEXT_CAP - st.cap_len) return error.BadManifest;
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        st.cap_buf[st.cap_len + i] = text[i];
    }
    st.cap_len += text.len;
    return;
}

fn opfEvent(ctx: *void, xp: *std_xml.Parser, ev: std_xml.EventKind, node: *const std_xml.Node) EpubError!void {
    var st: *OpfState = @ptrCast(*OpfState, ctx);
    if (ev == .start_elem) {
        if (node.depth == 0) {
            if (!eqBytes(node.local, "package")) return error.BadManifest;
            const ver = findAttrAny(xp, "version") orelse return error.UnsupportedVersion;
            if (!eqBytes(ver, "2.0") and !eqBytes(ver, "3.0")) return error.UnsupportedVersion;
            st.root_seen = true;
        }
        if (eqBytes(node.local, "metadata")) {
            if (st.metadata_depth == 0xFFFF) st.metadata_depth = node.depth;
        } else if (eqBytes(node.local, "manifest")) {
            if (st.manifest_depth == 0xFFFF) st.manifest_depth = node.depth;
        } else if (eqBytes(node.local, "spine")) {
            if (st.spine_depth == 0xFFFF) {
                st.spine_depth = node.depth;
                if (findAttrAny(xp, "toc")) |tid| {
                    if (!st.toc_id_set) {
                        if (tid.len > ID_CAP) return error.BadSpine;
                        var ti: usize = 0;
                        while (ti < tid.len) : (ti += 1) st.toc_id_buf[ti] = tid[ti];
                        st.toc_id_len = tid.len;
                        st.toc_id_set = true;
                    }
                }
            }
        }
        if (st.metadata_depth != 0xFFFF and node.depth > st.metadata_depth and st.capture == 0) {
            if (eqBytes(node.local, "title")) {
                st.capture = 1;
                st.capture_depth = node.depth;
                st.cap_len = 0;
                if (node.self_close) try finishCapture(st);
            } else if (eqBytes(node.local, "creator")) {
                st.capture = 2;
                st.capture_depth = node.depth;
                st.cap_len = 0;
                if (node.self_close) try finishCapture(st);
            }
        }
        if (st.manifest_depth != 0xFFFF and node.depth == st.manifest_depth + 1 and eqBytes(node.local, "item")) {
            if (!st.fill) {
                st.chapter_count += 1;
            } else {
                const id = findAttrAny(xp, "id") orelse return error.BadManifest;
                const href = findAttrAny(xp, "href") orelse return error.BadManifest;
                if (id.len == 0 or href.len == 0) return error.BadManifest;
                var pbuf: [PATH_CAP]u8 = undefined;
                var plen: usize = 0;
                if (!normalizeRelative(st.opf_path, href, false, pbuf[0..], &plen)) return error.BadManifest;
                const mt0 = findAttrAny(xp, "media-type");
                const media_type: []const u8 = if (mt0) |m| m else "";
                const props = findAttrAny(xp, "properties");
                const cidx = st.chapter_count;
                if (cidx >= st.chapters.len) return error.BadManifest;
                if (cidx > 0) {
                    var j: usize = 0;
                    while (j < cidx) : (j += 1) {
                        if (eqBytes(st.chapters[j].id, id)) return error.BadManifest;
                    }
                }
                const idc = try copyStr(st.arena, id);
                const hc = try copyStr(st.arena, pbuf[0..plen]);
                const mc = try copyStr(st.arena, media_type);
                st.chapters[cidx] = EpubChapter{ .id = idc, .href = hc, .media_type = mc };
                if (props) |pr| {
                    if (tokenContains(pr, "nav") and st.nav_idx == NO_INDEX) st.nav_idx = cidx;
                }
                st.chapter_count = cidx + 1;
            }
        }
        if (st.spine_depth != 0xFFFF and node.depth == st.spine_depth + 1 and eqBytes(node.local, "itemref")) {
            const lin = findAttrAny(xp, "linear");
            var skip = false;
            if (lin) |lv| {
                if (eqIgnoreCase(lv, "no")) skip = true;
            }
            if (!skip) {
                if (!st.fill) {
                    st.spine_count += 1;
                } else {
                    const idref = findAttrAny(xp, "idref") orelse return error.BadSpine;
                    if (idref.len == 0) return error.BadSpine;
                    const sidx = st.spine_count;
                    if (sidx >= st.spine_refs.len) return error.BadSpine;
                    const idc = try copyStr(st.arena, idref);
                    st.spine_refs[sidx] = SpineRef{ .id = idc };
                    st.spine_count = sidx + 1;
                }
            }
        }
        return;
    }
    if (ev == .end_elem) {
        if (st.capture != 0 and node.depth == st.capture_depth) {
            try finishCapture(st);
        }
        if (eqBytes(node.local, "metadata") and node.depth == st.metadata_depth) st.metadata_depth = 0xFFFF;
        if (eqBytes(node.local, "manifest") and node.depth == st.manifest_depth) st.manifest_depth = 0xFFFF;
        if (eqBytes(node.local, "spine") and node.depth == st.spine_depth) st.spine_depth = 0xFFFF;
        return;
    }
    if (ev == .text or ev == .cdata) {
        if (st.capture != 0) try appendCapture(st, node.text);
        return;
    }
    return;
}

fn parseOpfPass(arena: *std_arena.Arena, opf_src: []const u8, opf_path: []const u8, fill: bool, chapters: []EpubChapter, spine_refs: []SpineRef, out: *OpfState) EpubError!void {
    out.arena = arena;
    out.fill = fill;
    out.opf_path = opf_path;
    out.chapters = chapters;
    out.spine_refs = spine_refs;
    resetOpfMutable(out);
    try walkXml(opf_src, @ptrCast(*void, out), opfEvent);
    if (!out.root_seen) return error.BadManifest;
    return;
}

// --- TOC helpers ------------------------------------------------------------

fn mapPathToSpine(chapters: []const EpubChapter, spine_order: []const u32, path: []const u8) u32 {
    var ci: u32 = NO_INDEX;
    var i: usize = 0;
    while (i < chapters.len) : (i += 1) {
        if (eqBytes(chapters[i].href, path)) {
            ci = @intCast(u32, i);
            break;
        }
    }
    if (ci == NO_INDEX) return NO_CHAPTER;
    i = 0;
    while (i < spine_order.len) : (i += 1) {
        if (spine_order[i] == ci) return @intCast(u32, i);
    }
    return NO_CHAPTER;
}

const NavState = struct {
    arena: *std_arena.Arena,
    fill: bool,
    toc_file: []const u8,
    chapters: []const EpubChapter,
    spine_order: []const u32,
    out: []EpubToc,
    count: u32,
    nav_active: bool,
    nav_done: bool,
    nav_depth: u16,
    li_open: u16,
    in_a: bool,
    a_depth: u16,
    a_has_href: bool,
    a_href_buf: [PATH_CAP]u8,
    a_href_len: usize,
    cap_buf: [TEXT_CAP]u8,
    cap_len: usize,
};

fn navReset(st: *NavState, fill: bool, out: []EpubToc) void {
    st.fill = fill;
    st.out = out;
    st.count = 0;
    st.nav_active = false;
    st.nav_done = false;
    st.nav_depth = 0;
    st.li_open = 0;
    st.in_a = false;
    st.a_depth = 0;
    st.a_has_href = false;
    st.a_href_len = 0;
    st.cap_len = 0;
}

fn navFinishA(st: *NavState) EpubError!void {
    st.in_a = false;
    if (!st.a_has_href) return;
    if (st.a_depth > EPUB_TOC_MAX_DEPTH) return;
    var pbuf: [PATH_CAP]u8 = undefined;
    var plen: usize = 0;
    var fbuf: [PATH_CAP * 2]u8 = undefined;
    var flen: usize = 0;
    if (!resolveTocHref(st.toc_file, st.a_href_buf[0..st.a_href_len], pbuf[0..], &plen, fbuf[0..], &flen)) return;
    const title = trimSpan(st.cap_buf[0..st.cap_len]);
    const ch = mapPathToSpine(st.chapters, st.spine_order, pbuf[0..plen]);
    const idx = st.count;
    if (st.fill) {
        if (idx >= st.out.len) return error.BadManifest;
        st.out[idx].title = try copyStr(st.arena, title);
        st.out[idx].href = try copyStr(st.arena, fbuf[0..flen]);
        st.out[idx].chapter = ch;
        st.out[idx].depth = st.a_depth;
    }
    st.count = idx + 1;
    return;
}

fn navEvent(ctx: *void, xp: *std_xml.Parser, ev: std_xml.EventKind, node: *const std_xml.Node) EpubError!void {
    var st: *NavState = @ptrCast(*NavState, ctx);
    if (ev == .start_elem) {
        if (!st.nav_active and !st.nav_done and eqBytes(node.local, "nav")) {
            var is_toc = false;
            if (findAttr(xp, "type", EPUB_OPS_NS)) |tv| {
                if (tokenContains(tv, "toc")) is_toc = true;
            } else if (findAttr(xp, "type", "")) |tv2| {
                if (tokenContains(tv2, "toc")) is_toc = true;
            }
            if (is_toc) {
                st.nav_active = true;
                st.nav_depth = node.depth;
                st.li_open = 0;
                if (node.self_close) {
                    st.nav_active = false;
                    st.nav_done = true;
                }
            }
        }
        if (!st.nav_active) return;
        if (eqBytes(node.local, "li")) {
            if (!node.self_close) st.li_open += 1;
        } else if (eqBytes(node.local, "a")) {
            if (!st.in_a) {
                st.in_a = true;
                st.a_depth = if (st.li_open > 0) st.li_open - 1 else 0;
                st.a_has_href = false;
                st.a_href_len = 0;
                st.cap_len = 0;
                if (findAttrAny(xp, "href")) |hv| {
                    if (hv.len > 0 and hv.len <= PATH_CAP) {
                        var i: usize = 0;
                        while (i < hv.len) : (i += 1) st.a_href_buf[i] = hv[i];
                        st.a_href_len = hv.len;
                        st.a_has_href = true;
                    }
                }
                if (node.self_close) try navFinishA(st);
            }
        }
        return;
    }
    if (ev == .end_elem) {
        if (!st.nav_active) return;
        if (eqBytes(node.local, "a") and st.in_a) {
            try navFinishA(st);
        } else if (eqBytes(node.local, "li")) {
            if (st.li_open > 0) st.li_open -= 1;
        } else if (eqBytes(node.local, "nav") and node.depth == st.nav_depth) {
            st.nav_active = false;
            st.nav_done = true;
            st.li_open = 0;
            st.in_a = false;
        }
        return;
    }
    if (ev == .text or ev == .cdata) {
        if (!st.nav_active or !st.in_a) return;
        if (st.cap_len > TEXT_CAP or node.text.len > TEXT_CAP - st.cap_len) return error.BadManifest;
        var i: usize = 0;
        while (i < node.text.len) : (i += 1) st.cap_buf[st.cap_len + i] = node.text[i];
        st.cap_len += node.text.len;
        return;
    }
    return;
}

fn parseNav(arena: *std_arena.Arena, toc_file: []const u8, src: []const u8, chapters: []const EpubChapter, spine_order: []const u32) EpubError![]EpubToc {
    var st = NavState{
        .arena = arena,
        .fill = false,
        .toc_file = toc_file,
        .chapters = chapters,
        .spine_order = spine_order,
        .out = allocToc(arena, 0) catch return error.OutOfMemory,
        .count = 0,
        .nav_active = false,
        .nav_done = false,
        .nav_depth = 0,
        .li_open = 0,
        .in_a = false,
        .a_depth = 0,
        .a_has_href = false,
        .a_href_buf = undefined,
        .a_href_len = 0,
        .cap_buf = undefined,
        .cap_len = 0,
    };
    navReset(&st, false, st.out);
    try walkXml(src, @ptrCast(*void, &st), navEvent);
    const count: usize = @intCast(usize, st.count);
    if (count == 0) return allocToc(arena, 0);
    const out = try allocToc(arena, count);
    navReset(&st, true, out);
    try walkXml(src, @ptrCast(*void, &st), navEvent);
    if (@intCast(usize, st.count) != count) return error.BadManifest;
    return out[0..count];
}

const NcxState = struct {
    arena: *std_arena.Arena,
    fill: bool,
    ncx_file: []const u8,
    chapters: []const EpubChapter,
    spine_order: []const u32,
    out: []EpubToc,
    count: u32,
    navmap_depth: u16,
    np_depth: u16,
    frame_idx: [70]u32,
    in_navlabel_depth: u16,
    capturing: bool,
    capture_depth: u16,
    cap_buf: [TEXT_CAP]u8,
    cap_len: usize,
};

fn ncxReset(st: *NcxState, fill: bool, out: []EpubToc) void {
    st.fill = fill;
    st.out = out;
    st.count = 0;
    st.navmap_depth = 0xFFFF;
    st.np_depth = 0;
    var i: usize = 0;
    while (i < st.frame_idx.len) : (i += 1) st.frame_idx[i] = NO_INDEX;
    st.in_navlabel_depth = 0xFFFF;
    st.capturing = false;
    st.capture_depth = 0;
    st.cap_len = 0;
}

fn ncxCurrentIdx(st: *NcxState) u32 {
    if (st.np_depth == 0) return NO_INDEX;
    return st.frame_idx[st.np_depth - 1];
}

fn ncxEvent(ctx: *void, xp: *std_xml.Parser, ev: std_xml.EventKind, node: *const std_xml.Node) EpubError!void {
    var st: *NcxState = @ptrCast(*NcxState, ctx);
    if (ev == .start_elem) {
        if (eqBytes(node.local, "navMap")) {
            if (st.navmap_depth == 0xFFFF) st.navmap_depth = node.depth;
            return;
        }
        if (eqBytes(node.local, "navPoint") and st.navmap_depth != 0xFFFF) {
            if (!node.self_close) {
                const depth: u16 = st.np_depth;
                if (depth < st.frame_idx.len) {
                    if (depth <= EPUB_TOC_MAX_DEPTH) {
                        const idx = st.count;
                        if (st.fill) {
                            if (@intCast(usize, idx) >= st.out.len) return error.BadManifest;
                            st.out[idx].title = "";
                            st.out[idx].href = "";
                            st.out[idx].chapter = NO_CHAPTER;
                            st.out[idx].depth = depth;
                        }
                        st.frame_idx[depth] = idx;
                        st.count = idx + 1;
                    } else {
                        st.frame_idx[depth] = NO_INDEX;
                    }
                    st.np_depth += 1;
                }
            }
            return;
        }
        if (eqBytes(node.local, "navLabel") and st.np_depth > 0) {
            if (!node.self_close and st.in_navlabel_depth == 0xFFFF) st.in_navlabel_depth = node.depth;
            return;
        }
        if (eqBytes(node.local, "text") and st.in_navlabel_depth != 0xFFFF) {
            if (!node.self_close) {
                st.capturing = true;
                st.capture_depth = node.depth;
                st.cap_len = 0;
            }
            return;
        }
        if (eqBytes(node.local, "content") and st.np_depth > 0) {
            if (findAttrAny(xp, "src")) |src| {
                const idx = ncxCurrentIdx(st);
                if (idx != NO_INDEX) {
                    var pbuf: [PATH_CAP]u8 = undefined;
                    var plen: usize = 0;
                    var fbuf: [PATH_CAP * 2]u8 = undefined;
                    var flen: usize = 0;
                    if (resolveTocHref(st.ncx_file, src, pbuf[0..], &plen, fbuf[0..], &flen)) {
                        const ch = mapPathToSpine(st.chapters, st.spine_order, pbuf[0..plen]);
                        if (st.fill) {
                            st.out[idx].href = try copyStr(st.arena, fbuf[0..flen]);
                            st.out[idx].chapter = ch;
                        }
                    }
                }
            }
            return;
        }
        return;
    }
    if (ev == .end_elem) {
        if (eqBytes(node.local, "navPoint") and st.np_depth > 0) {
            st.np_depth -= 1;
            if (st.np_depth < st.frame_idx.len) st.frame_idx[st.np_depth] = NO_INDEX;
            return;
        }
        if (eqBytes(node.local, "navLabel") and node.depth == st.in_navlabel_depth) {
            st.in_navlabel_depth = 0xFFFF;
            return;
        }
        if (eqBytes(node.local, "text") and st.capturing and node.depth == st.capture_depth) {
            st.capturing = false;
            const idx = ncxCurrentIdx(st);
            if (st.fill and idx != NO_INDEX) {
                const t = trimSpan(st.cap_buf[0..st.cap_len]);
                st.out[idx].title = try copyStr(st.arena, t);
            }
            return;
        }
        if (eqBytes(node.local, "navMap") and node.depth == st.navmap_depth) {
            st.navmap_depth = 0xFFFF;
            return;
        }
        return;
    }
    if (ev == .text or ev == .cdata) {
        if (!st.capturing) return;
        if (st.cap_len > TEXT_CAP or node.text.len > TEXT_CAP - st.cap_len) return error.BadManifest;
        var i: usize = 0;
        while (i < node.text.len) : (i += 1) st.cap_buf[st.cap_len + i] = node.text[i];
        st.cap_len += node.text.len;
        return;
    }
    return;
}

fn parseNcx(arena: *std_arena.Arena, ncx_file: []const u8, src: []const u8, chapters: []const EpubChapter, spine_order: []const u32) EpubError![]EpubToc {
    const empty = allocToc(arena, 0) catch return error.OutOfMemory;
    var st = NcxState{
        .arena = arena,
        .fill = false,
        .ncx_file = ncx_file,
        .chapters = chapters,
        .spine_order = spine_order,
        .out = empty,
        .count = 0,
        .navmap_depth = 0xFFFF,
        .np_depth = 0,
        .frame_idx = undefined,
        .in_navlabel_depth = 0xFFFF,
        .capturing = false,
        .capture_depth = 0,
        .cap_buf = undefined,
        .cap_len = 0,
    };
    ncxReset(&st, false, empty);
    try walkXml(src, @ptrCast(*void, &st), ncxEvent);
    const count: usize = @intCast(usize, st.count);
    if (count == 0) return allocToc(arena, 0);
    const out = try allocToc(arena, count);
    ncxReset(&st, true, out);
    try walkXml(src, @ptrCast(*void, &st), ncxEvent);
    if (@intCast(usize, st.count) != count) return error.BadManifest;
    return out[0..count];
}

// --- public API -------------------------------------------------------------

fn openBuild(arena: *std_arena.Arena, given: *std_arena.Arena, tail_mode: bool, archive_bytes: []const u8, want_index: bool) EpubError!EpubOpened {
    const list = try listValidated(arena, archive_bytes);
    var scr: Scratch = undefined;
    if (tail_mode) {
        scratchInitTail(&scr, arena);
    } else {
        scratchInitGiven(&scr, arena, given);
    }
    errdefer scratchFinish(&scr);

    // container.xml (transient; scratch reused between resources).
    const cidx = findEntry(list, CONTAINER_PATH) orelse return error.MissingContainer;
    var csrc: []u8 = undefined;
    try scratchExtract(&scr, archive_bytes, list, cidx, EPUB_ARCHIVE_MAX, 1, &csrc);
    var cst = ContainerState{
        .found = false,
        .invalid = false,
        .path_buf = undefined,
        .path_len = 0,
    };
    walkXml(csrc, @ptrCast(*void, &cst), containerEvent) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.MissingContainer;
    };
    scratchFinish(&scr);
    if (!cst.found or cst.invalid or cst.path_len == 0) return error.MissingContainer;
    const opf_path = cst.path_buf[0..cst.path_len];

    // OPF entry.
    const oidx = findEntry(list, opf_path) orelse return error.MissingOpf;
    var osrc: []u8 = undefined;
    try scratchExtract(&scr, archive_bytes, list, oidx, EPUB_ARCHIVE_MAX, 1, &osrc);

    // Pass 1: validate/count.
    var st = OpfState{
        .arena = arena,
        .fill = false,
        .opf_path = opf_path,
        .chapters = allocChapters(arena, 0) catch return error.OutOfMemory,
        .spine_refs = allocSpineRefs(arena, 0) catch return error.OutOfMemory,
        .chapter_count = 0,
        .spine_count = 0,
        .metadata_depth = 0xFFFF,
        .manifest_depth = 0xFFFF,
        .spine_depth = 0xFFFF,
        .capture = 0,
        .capture_depth = 0,
        .cap_buf = undefined,
        .cap_len = 0,
        .title_buf = undefined,
        .title_len = 0,
        .author_buf = undefined,
        .author_len = 0,
        .nav_idx = NO_INDEX,
        .toc_id_buf = undefined,
        .toc_id_len = 0,
        .toc_id_set = false,
        .root_seen = false,
    };
    try parseOpfPass(arena, osrc, opf_path, false, st.chapters, st.spine_refs, &st);
    const nmanifest: usize = @intCast(usize, st.chapter_count);
    const nspine: usize = @intCast(usize, st.spine_count);

    const chapters = try allocChapters(arena, nmanifest);
    const spine_refs = try allocSpineRefs(arena, nspine);
    try parseOpfPass(arena, osrc, opf_path, true, chapters, spine_refs, &st);
    scratchFinish(&scr);
    if (@intCast(usize, st.chapter_count) != nmanifest) return error.BadManifest;
    if (@intCast(usize, st.spine_count) != nspine) return error.BadSpine;

    // Resolve spine order.
    const spine_order = try allocU32(arena, nspine);
    var si: usize = 0;
    while (si < nspine) : (si += 1) {
        const ref_id = spine_refs[si].id;
        var found: u32 = NO_INDEX;
        var ci: usize = 0;
        while (ci < nmanifest) : (ci += 1) {
            if (eqBytes(chapters[ci].id, ref_id)) {
                found = @intCast(u32, ci);
                break;
            }
        }
        if (found == NO_INDEX) return error.BadSpine;
        spine_order[si] = found;
    }

    // Optional reusable chapter-entry index (spine position -> archive entry).
    var chapter_entries: []u32 = allocU32(arena, 0) catch return error.OutOfMemory;
    if (want_index) {
        chapter_entries = try allocU32(arena, nspine);
        si = 0;
        while (si < nspine) : (si += 1) {
            const ci_s: usize = @intCast(usize, spine_order[si]);
            const href = chapters[ci_s].href;
            if (findEntry(list, href)) |ei| {
                chapter_entries[si] = @intCast(u32, ei);
            } else {
                chapter_entries[si] = NO_ENTRY;
            }
        }
    }

    // Locate NCX (spine toc id if present, else first NCX media-type).
    var ncx_idx: u32 = NO_INDEX;
    if (st.toc_id_set) {
        var ci: usize = 0;
        while (ci < nmanifest) : (ci += 1) {
            if (eqBytes(chapters[ci].id, st.toc_id_buf[0..st.toc_id_len])) {
                ncx_idx = @intCast(u32, ci);
                break;
            }
        }
        if (ncx_idx == NO_INDEX) return error.BadSpine;
    } else {
        var ci: usize = 0;
        while (ci < nmanifest) : (ci += 1) {
            if (eqBytes(chapters[ci].media_type, NCX_MEDIA)) {
                ncx_idx = @intCast(u32, ci);
                break;
            }
        }
    }

    // Metadata copies.
    const title = try copyStr(arena, st.title_buf[0..st.title_len]);
    const author = try copyStr(arena, st.author_buf[0..st.author_len]);

    // TOC: nav over NCX fallback when no nav manifest item.
    var toc: []const EpubToc = allocToc(arena, 0) catch return error.OutOfMemory;
    if (st.nav_idx != NO_INDEX) {
        const nav_ci: usize = @intCast(usize, st.nav_idx);
        if (nav_ci >= nmanifest) return error.BadManifest;
        const nav_path = chapters[nav_ci].href;
        const nidx = findEntry(list, nav_path) orelse return error.BadArchive;
        var nsrc: []u8 = undefined;
        try scratchExtract(&scr, archive_bytes, list, nidx, EPUB_ARCHIVE_MAX, 1, &nsrc);
        toc = try parseNav(arena, nav_path, nsrc, chapters[0..nmanifest], spine_order);
        scratchFinish(&scr);
    } else if (ncx_idx != NO_INDEX) {
        const ncx_ci: usize = @intCast(usize, ncx_idx);
        if (ncx_ci >= nmanifest) return error.BadManifest;
        const ncx_path = chapters[ncx_ci].href;
        const xidx = findEntry(list, ncx_path) orelse return error.BadArchive;
        var xsrc: []u8 = undefined;
        try scratchExtract(&scr, archive_bytes, list, xidx, EPUB_ARCHIVE_MAX, 1, &xsrc);
        toc = try parseNcx(arena, ncx_path, xsrc, chapters[0..nmanifest], spine_order);
        scratchFinish(&scr);
    }

    return EpubOpened{
        .book = EpubBook{
            .title = title,
            .author = author,
            .chapters = chapters[0..nmanifest],
            .spine_order = spine_order,
            .toc = toc,
        },
        .entries = list,
        .chapter_entries = chapter_entries,
    };
}

pub fn open(arena: *std_arena.Arena, archive_bytes: []const u8) EpubError!EpubBook {
    const opened = try openBuild(arena, arena, true, archive_bytes, false);
    return opened.book;
}

pub fn openScratch(arena: *std_arena.Arena, scratch: *std_arena.Arena, archive_bytes: []const u8) EpubError!EpubBook {
    const opened = try openBuild(arena, scratch, false, archive_bytes, false);
    return opened.book;
}

pub fn openIndexed(arena: *std_arena.Arena, scratch: *std_arena.Arena, archive_bytes: []const u8) EpubError!EpubOpened {
    return try openBuild(arena, scratch, false, archive_bytes, true);
}

pub fn extractChapterRaw(arena: *std_arena.Arena, archive_bytes: []const u8, book: EpubBook, spine_index: u32) EpubError![]u8 {
    if (spine_index >= @intCast(u32, book.spine_order.len)) return error.BadSpine;
    const ci = book.spine_order[@intCast(usize, spine_index)];
    if (ci >= @intCast(u32, book.chapters.len)) return error.BadSpine;
    const ch = book.chapters[@intCast(usize, ci)];
    if (!eqBytes(ch.media_type, XHTML_MEDIA)) return error.BadSpine;
    const list = try listValidated(arena, archive_bytes);
    const idx = findEntry(list, ch.href) orelse return error.BadArchive;
    return try extractEntry(arena, archive_bytes, list, idx, EPUB_CHAPTER_MAX, 2);
}

pub fn extractChapterRawIndexed(arena: *std_arena.Arena, archive_bytes: []const u8, opened: *const EpubOpened, spine_index: u32) EpubError![]u8 {
    if (spine_index >= @intCast(u32, opened.book.spine_order.len)) return error.BadSpine;
    if (@intCast(usize, spine_index) >= opened.chapter_entries.len) return error.BadArchive;
    const ci = opened.book.spine_order[@intCast(usize, spine_index)];
    if (ci >= @intCast(u32, opened.book.chapters.len)) return error.BadSpine;
    const ch = opened.book.chapters[@intCast(usize, ci)];
    if (!eqBytes(ch.media_type, XHTML_MEDIA)) return error.BadSpine;
    const ei32 = opened.chapter_entries[@intCast(usize, spine_index)];
    if (ei32 == NO_ENTRY) return error.BadArchive;
    const ei: usize = @intCast(usize, ei32);
    if (ei >= opened.entries.len) return error.BadArchive;
    if (!eqBytes(opened.entries[ei].name, ch.href)) return error.BadArchive;
    return try extractEntry(arena, archive_bytes, opened.entries, ei, EPUB_CHAPTER_MAX, 2);
}

pub fn parseChapterDoc(arena: *std_arena.Arena, chapter_bytes: []const u8) HtmlError!std_flow.Doc {
    return std_html.parse(arena, chapter_bytes);
}

fn hasScheme(raw: []const u8) bool {
    if (raw.len >= 2 and raw[0] == '/' and raw[1] == '/') return true;
    var i: usize = 0;
    while (i < raw.len) : (i += 1) {
        const c = raw[i];
        if (c == '/' or c == '?' or c == '#') return false;
        if (c == ':') {
            if (i == 0) return false;
            if (!isAlphaByte(raw[0])) return false;
            var k: usize = 1;
            while (k < i) : (k += 1) {
                const x = raw[k];
                if (!(isAlphaByte(x) or isDigitByte(x) or x == '+' or x == '-' or x == '.')) return false;
            }
            return true;
        }
    }
    return false;
}

pub fn resolveLink(book: EpubBook, from_chapter: u32, href: []const u8) ?EpubLink {
    if (from_chapter >= @intCast(u32, book.spine_order.len)) return null;
    const from_ci = book.spine_order[@intCast(usize, from_chapter)];
    if (from_ci >= @intCast(u32, book.chapters.len)) return null;
    if (href.len == 0) return null;
    if (hasScheme(href)) return null;

    var pp: []const u8 = "";
    var fp: []const u8 = "";
    var has_hash = false;
    splitHref(href, &pp, &fp, &has_hash);

    if (pp.len == 0) {
        if (!has_hash) return null;
        const from_href = book.chapters[@intCast(usize, from_ci)].href;
        return EpubLink{ .chapter = from_chapter, .href = from_href, .fragment = fp };
    }

    const from_href = book.chapters[@intCast(usize, from_ci)].href;
    var pbuf: [PATH_CAP]u8 = undefined;
    var plen: usize = 0;
    if (!normalizeRelative(from_href, pp, true, pbuf[0..], &plen)) return null;
    const target_path = pbuf[0..plen];

    var target_ci: u32 = NO_INDEX;
    var ci: usize = 0;
    while (ci < book.chapters.len) : (ci += 1) {
        if (eqBytes(book.chapters[ci].href, target_path)) {
            target_ci = @intCast(u32, ci);
            break;
        }
    }
    if (target_ci == NO_INDEX) return null;
    var target_spine: u32 = NO_CHAPTER;
    var si: usize = 0;
    while (si < book.spine_order.len) : (si += 1) {
        if (book.spine_order[si] == target_ci) {
            target_spine = @intCast(u32, si);
            break;
        }
    }
    if (target_spine == NO_CHAPTER) return null;
    return EpubLink{
        .chapter = target_spine,
        .href = book.chapters[@intCast(usize, target_ci)].href,
        .fragment = fp,
    };
}
