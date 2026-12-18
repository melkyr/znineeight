// stdlib_epub_limits_xmod — STDLIB std_epub caps/errors/traversal/fuzz fixture.
//
// Locally authored deterministic generated archives. Covers missing/malformed
// container/OPF, unsupported versions, duplicate manifest ids, missing idref,
// path traversal/absolute/drive/backslash/percent-dotdot entries, duplicate
// entries, entry count/name/archive/chapter caps, media-type extraction check,
// missing chapter entry, corrupt ZIP CRC mapping, allowed './' and '//'
// normalization, OOM mapping, archive-too-large before ZIP parse, and a
// deterministic random mutation fuzz loop under -fsafe.
// Expected stdout: `epub limits ok\n`, rc 0.
const std = @import("std");
const epub = @import("std_epub.zig");
const zgen = @import("../stdlib_epub_zipgen.zig");

var g_arch: [2100000]u8 = undefined;
var g_chdata: [1048577]u8 = undefined;
var g_open_buf: [131072]u8 = undefined;
var g_extract_buf: [131072]u8 = undefined;
var g_tiny_buf: [64]u8 = undefined;
var g_fuzz_buf: [4096]u8 = undefined;
var g_fail: u32 = 0;
var g_rng: u32 = 0x51E9C0DE;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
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

fn errTag(e: epub.EpubError) []const u8 {
    if (e == error.OutOfMemory) return "OutOfMemory";
    if (e == error.BadArchive) return "BadArchive";
    if (e == error.MissingContainer) return "MissingContainer";
    if (e == error.MissingOpf) return "MissingOpf";
    if (e == error.UnsupportedVersion) return "UnsupportedVersion";
    if (e == error.BadManifest) return "BadManifest";
    if (e == error.BadSpine) return "BadSpine";
    if (e == error.TooManyEntries) return "TooManyEntries";
    if (e == error.ArchiveTooLarge) return "ArchiveTooLarge";
    if (e == error.ChapterTooLarge) return "ChapterTooLarge";
    if (e == error.InvalidLink) return "InvalidLink";
    return "Other";
}

fn openTag(archive: []const u8) []const u8 {
    var ar = std.arena.init(g_open_buf[0..]);
    const book = epub.open(&ar, archive) catch |e| return errTag(e);
    _ = book;
    return "OK";
}

fn expectOpenErr(archive: []const u8, want: epub.EpubError, what: []const u8) void {
    const got = openTag(archive);
    ck(eq(got, errTag(want)), what);
}

fn expectOpenOk(archive: []const u8, what: []const u8) void {
    const got = openTag(archive);
    ck(eq(got, "OK"), what);
}

fn tinyTag(archive: []const u8) []const u8 {
    var ar = std.arena.init(g_tiny_buf[0..]);
    const book = epub.open(&ar, archive) catch |e| return errTag(e);
    _ = book;
    return "OK";
}

fn openBook(archive: []const u8, what: []const u8) epub.EpubBook {
    var ar = std.arena.init(g_open_buf[0..]);
    const book = epub.open(&ar, archive) catch {
        @panic(what);
    };
    return book;
}

fn extractErr(archive: []const u8, book: epub.EpubBook, idx: u32, want: epub.EpubError, what: []const u8) void {
    var ar = std.arena.init(g_extract_buf[0..]);
    const raw = epub.extractChapterRaw(&ar, archive, book, idx) catch |e| {
        ck(e == want, what);
        return;
    };
    _ = raw;
    ck(false, what);
}

fn extractOk(archive: []const u8, book: epub.EpubBook, idx: u32, want: []const u8, what: []const u8) void {
    var ar = std.arena.init(g_extract_buf[0..]);
    const raw = epub.extractChapterRaw(&ar, archive, book, idx) catch {
        @panic(what);
    };
    ck(eq(raw, want), what);
}

fn indexOf(hay: []const u8, needle: []const u8) usize {
    if (needle.len == 0) return 0;
    if (needle.len > hay.len) return hay.len;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len) : (j += 1) {
            if (hay[i + j] != needle[j]) break;
        }
        if (j == needle.len) return i;
    }
    return hay.len;
}

fn nextRand() u32 {
    g_rng = g_rng *% 1664525 +% 1013904223;
    return g_rng;
}

const container_good = "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>";

const container_missing_opf = "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/missing.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>";

const container_nomatch = "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"text/plain\"/></rootfiles></container>";

const opf_ch = "<package xmlns=\"http://www.idpf.org/2007/opf\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" version=\"3.0\"><metadata><dc:title>T</dc:title></metadata><manifest><item id=\"c0\" href=\"Text/ch.xhtml\" media-type=\"application/xhtml+xml\"/></manifest><spine><itemref idref=\"c0\"/></spine></package>";

const opf_bad_ver = "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"1.0\"><metadata/><manifest><item id=\"c0\" href=\"Text/ch.xhtml\" media-type=\"application/xhtml+xml\"/></manifest><spine><itemref idref=\"c0\"/></spine></package>";

const opf_wrong_media = "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\"><metadata/><manifest><item id=\"c0\" href=\"Text/ch.xhtml\" media-type=\"text/html\"/></manifest><spine><itemref idref=\"c0\"/></spine></package>";

const opf_dup_id = "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\"><metadata/><manifest><item id=\"dup\" href=\"Text/ch.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"dup\" href=\"Text/ch2.xhtml\" media-type=\"application/xhtml+xml\"/></manifest><spine><itemref idref=\"dup\"/></spine></package>";

const opf_missing_idref = "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\"><metadata/><manifest><item id=\"c0\" href=\"Text/ch.xhtml\" media-type=\"application/xhtml+xml\"/></manifest><spine><itemref idref=\"nope\"/></spine></package>";

const opf_missing_id = "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\"><metadata/><manifest><item href=\"Text/ch.xhtml\" media-type=\"application/xhtml+xml\"/></manifest><spine/></package>";

const opf_traversal_href = "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\"><metadata/><manifest><item id=\"c0\" href=\"../evil.xhtml\" media-type=\"application/xhtml+xml\"/></manifest><spine><itemref idref=\"c0\"/></spine></package>";

const opf_wrong_root = "<notpackage version=\"3.0\"><metadata/></notpackage>";

fn buildBase(opf: []const u8, ch_data: []const u8, include_ch: bool) usize {
    var specs: [4]zgen.Entry = undefined;
    var sn: usize = 0;
    specs[sn] = .{ .name = "META-INF/container.xml", .data = container_good, .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/content.opf", .data = opf, .method = 0 };
    sn += 1;
    if (include_ch) {
        specs[sn] = .{ .name = "OEBPS/Text/ch.xhtml", .data = ch_data, .method = 0 };
        sn += 1;
    }
    return zgen.build(g_arch[0..], specs[0..sn]);
}

fn buildOne(name: []const u8, data: []const u8) usize {
    var specs: [1]zgen.Entry = undefined;
    specs[0] = .{ .name = name, .data = data, .method = 0 };
    return zgen.build(g_arch[0..], specs[0..1]);
}

pub fn main() void {
    // Missing / malformed container / missing OPF / malformed OPF.
    var specs: [4]zgen.Entry = undefined;
    specs[0] = .{ .name = "mimetype", .data = "application/epub+zip", .method = 0 };
    var len = zgen.build(g_arch[0..], specs[0..1]);
    expectOpenErr(g_arch[0..len], error.MissingContainer, "missing container");

    specs[0] = .{ .name = "META-INF/container.xml", .data = "<container", .method = 0 };
    len = zgen.build(g_arch[0..], specs[0..1]);
    expectOpenErr(g_arch[0..len], error.MissingContainer, "malformed container");

    specs[0] = .{ .name = "META-INF/container.xml", .data = container_nomatch, .method = 0 };
    len = zgen.build(g_arch[0..], specs[0..1]);
    expectOpenErr(g_arch[0..len], error.MissingContainer, "container no matching rootfile");

    specs[0] = .{ .name = "META-INF/container.xml", .data = container_missing_opf, .method = 0 };
    len = zgen.build(g_arch[0..], specs[0..1]);
    expectOpenErr(g_arch[0..len], error.MissingOpf, "missing opf");

    specs[0] = .{ .name = "META-INF/container.xml", .data = container_good, .method = 0 };
    specs[1] = .{ .name = "OEBPS/content.opf", .data = "<package", .method = 0 };
    len = zgen.build(g_arch[0..], specs[0..2]);
    expectOpenErr(g_arch[0..len], error.BadManifest, "malformed opf");

    specs[1] = .{ .name = "OEBPS/content.opf", .data = opf_wrong_root, .method = 0 };
    len = zgen.build(g_arch[0..], specs[0..2]);
    expectOpenErr(g_arch[0..len], error.BadManifest, "wrong opf root");

    len = buildBase(opf_bad_ver, "<p>x</p>", false);
    expectOpenErr(g_arch[0..len], error.UnsupportedVersion, "unsupported version");
    len = buildBase(opf_dup_id, "<p>x</p>", false);
    expectOpenErr(g_arch[0..len], error.BadManifest, "duplicate manifest id");
    len = buildBase(opf_missing_idref, "<p>x</p>", true);
    expectOpenErr(g_arch[0..len], error.BadSpine, "missing spine idref");
    len = buildBase(opf_missing_id, "<p>x</p>", true);
    expectOpenErr(g_arch[0..len], error.BadManifest, "missing manifest id");
    len = buildBase(opf_traversal_href, "<p>x</p>", false);
    expectOpenErr(g_arch[0..len], error.BadManifest, "manifest traversal href");

    // Entry path traversal / absolute / drive / backslash / decoded dotdot.
    len = buildBase(opf_ch, "<p>x</p>", true);
    specs[0] = .{ .name = "META-INF/container.xml", .data = container_good, .method = 0 };
    specs[1] = .{ .name = "OEBPS/content.opf", .data = opf_ch, .method = 0 };
    specs[2] = .{ .name = "OEBPS/Text/ch.xhtml", .data = "<p>x</p>", .method = 0 };
    specs[3] = .{ .name = "../evil.txt", .data = "x", .method = 0 };
    len = zgen.build(g_arch[0..], specs[0..4]);
    expectOpenErr(g_arch[0..len], error.BadArchive, "entry dotdot traversal");
    specs[3] = .{ .name = "/evil.txt", .data = "x", .method = 0 };
    len = zgen.build(g_arch[0..], specs[0..4]);
    expectOpenErr(g_arch[0..len], error.BadArchive, "entry absolute path");
    specs[3] = .{ .name = "C:/evil.txt", .data = "x", .method = 0 };
    len = zgen.build(g_arch[0..], specs[0..4]);
    expectOpenErr(g_arch[0..len], error.BadArchive, "entry drive path");
    specs[3] = .{ .name = "./C:/evil.txt", .data = "x", .method = 0 };
    len = zgen.build(g_arch[0..], specs[0..4]);
    expectOpenErr(g_arch[0..len], error.BadArchive, "entry dot-slash drive path");
    specs[3] = .{ .name = ".//C:/evil.txt", .data = "x", .method = 0 };
    len = zgen.build(g_arch[0..], specs[0..4]);
    expectOpenErr(g_arch[0..len], error.BadArchive, "entry dot-slash-double drive path");
    specs[3] = .{ .name = "OEBPS\\evil.txt", .data = "x", .method = 0 };
    len = zgen.build(g_arch[0..], specs[0..4]);
    expectOpenErr(g_arch[0..len], error.BadArchive, "entry backslash path");
    specs[3] = .{ .name = "OEBPS/%2e%2e/evil.txt", .data = "x", .method = 0 };
    len = zgen.build(g_arch[0..], specs[0..4]);
    expectOpenErr(g_arch[0..len], error.BadArchive, "entry decoded dotdot");
    specs[3] = .{ .name = "OEBPS/Text/ch.xhtml", .data = "<p>x</p>", .method = 0 };
    len = zgen.build(g_arch[0..], specs[0..4]);
    expectOpenErr(g_arch[0..len], error.BadArchive, "duplicate entries");

    // Allowed './' and collapsed '//' entry path normalization.
    specs[2] = .{ .name = "OEBPS//Text/./ch.xhtml", .data = "<p>ok</p>", .method = 0 };
    len = zgen.build(g_arch[0..], specs[0..3]);
    expectOpenOk(g_arch[0..len], "allowed ./ and // entry");
    const norm_book = openBook(g_arch[0..len], "open normalized entry book");
    ck(eq(norm_book.chapters[0].href, "OEBPS/Text/ch.xhtml"), "normalized manifest href");
    extractOk(g_arch[0..len], norm_book, 0, "<p>ok</p>", "extract normalized entry");

    // Entry caps (and GC5: checked before arena allocation).
    len = zgen.buildMany(g_arch[0..], 2049);
    expectOpenErr(g_arch[0..len], error.TooManyEntries, "entry count cap");
    ck(eq(tinyTag(g_arch[0..len]), "TooManyEntries"), "entry count cap before allocation");
    var longname: [300]u8 = undefined;
    var li: usize = 0;
    while (li < 257) : (li += 1) longname[li] = 'a';
    len = buildOne(longname[0..257], "x");
    expectOpenErr(g_arch[0..len], error.TooManyEntries, "entry name cap");
    ck(eq(tinyTag(g_arch[0..len]), "TooManyEntries"), "entry name cap before allocation");
    // Archive size cap checked before ZIP parse.
    expectOpenErr(g_arch[0..epub.EPUB_ARCHIVE_MAX + 1], error.ArchiveTooLarge, "archive cap");

    // Chapter cap plus media-type/missing/corrupt extraction errors.
    var ci: usize = 0;
    while (ci < g_chdata.len) : (ci += 1) g_chdata[ci] = 'x';
    len = buildBase(opf_ch, g_chdata[0..], true);
    const big_book = openBook(g_arch[0..len], "open big chapter book");
    extractErr(g_arch[0..len], big_book, 0, error.ChapterTooLarge, "chapter cap");

    len = buildBase(opf_wrong_media, "<p>x</p>", true);
    const media_book = openBook(g_arch[0..len], "open wrong media book");
    extractErr(g_arch[0..len], media_book, 0, error.BadSpine, "extract wrong media type");

    len = buildBase(opf_ch, "<p>x</p>", false);
    const miss_book = openBook(g_arch[0..len], "open missing chapter entry");
    extractErr(g_arch[0..len], miss_book, 0, error.BadArchive, "extract missing chapter entry");

    len = buildBase(opf_ch, "chapter-crc-payload", true);
    const crc_book = openBook(g_arch[0..len], "open crc chapter book");
    const pos = indexOf(g_arch[0..len], "chapter-crc-payload");
    ck(pos < len, "find crc payload");
    g_arch[pos] = 'C';
    extractErr(g_arch[0..len], crc_book, 0, error.BadArchive, "extract corrupt zip crc");

    // Junk non-ZIP input and OOM.
    var junk: [8]u8 = undefined;
    junk[0] = 1; junk[1] = 2; junk[2] = 3; junk[3] = 4;
    junk[4] = 5; junk[5] = 6; junk[6] = 7; junk[7] = 8;
    expectOpenErr(junk[0..], error.BadArchive, "junk archive");
    ck(eq(tinyTag(g_arch[0..len]), "OutOfMemory"), "tiny arena OOM");

    // Deterministic fuzz: random bytes and single-byte mutations of a valid
    // archive must never trap; open may return any error (or Ok).
    len = buildBase(opf_ch, "<p>x</p>", true);
    var copy_len: usize = len;
    if (copy_len > g_fuzz_buf.len) copy_len = g_fuzz_buf.len;
    var k: usize = 0;
    while (k < copy_len) : (k += 1) g_fuzz_buf[k] = g_arch[k];
    var fi: u32 = 0;
    while (fi < 120) : (fi += 1) {
        const n: usize = @intCast(usize, nextRand() % 96);
        var j: usize = 0;
        while (j < n) : (j += 1) {
            g_arch[j] = @intCast(u8, nextRand() & 0xFF);
        }
        _ = openTag(g_arch[0..n]);
    }
    fi = 0;
    while (fi < 80) : (fi += 1) {
        const p: usize = @intCast(usize, nextRand() % @intCast(u32, copy_len));
        const oldb = g_fuzz_buf[p];
        g_fuzz_buf[p] = @intCast(u8, nextRand() & 0xFF);
        _ = openTag(g_fuzz_buf[0..copy_len]);
        g_fuzz_buf[p] = oldb;
    }

    if (g_fail == 0) {
        std.io.write("epub limits ok\n");
    } else {
        std.io.write("epub limits FAIL\n");
    }
}
