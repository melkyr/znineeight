// stdlib_epub_spine_xmod — STDLIB std_epub spine/manifest/metadata fixture.
//
// Locally authored deterministic generated archive (via stdlib_epub_zipgen).
// Covers container first matching rootfile (multiple -> first), OPF path
// relative archive root, version 3.0, title first non-empty, creators joined
// ", ", manifest order vs spine order, linear="no" skip, percent-decoded
// manifest href, case-sensitive lookup, deflate extraction, chapter doc via
// std_html/std_flow, image/table/MathML placeholders, hidden text ignored.
// Expected stdout: `epub spine ok\n`, rc 0.
const std = @import("std");
const epub = @import("std_epub.zig");
const flow = @import("std_flow.zig");
const zgen = @import("../stdlib_epub_zipgen.zig");

var g_arch: [65536]u8 = undefined;
var g_arena_buf: [262144]u8 = undefined;
var g_fail: u32 = 0;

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

fn lineText(l: flow.Line, out: []u8) []const u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < l.runs.len) : (i += 1) {
        const t = l.runs[i].text;
        var j: usize = 0;
        while (j < t.len) : (j += 1) {
            if (n < out.len) {
                out[n] = t[j];
                n += 1;
            }
        }
    }
    return out[0..n];
}

fn hasLine(lines: []const flow.Line, want: []const u8) bool {
    var tbuf: [512]u8 = undefined;
    var i: usize = 0;
    while (i < lines.len) : (i += 1) {
        if (eq(lineText(lines[i], tbuf[0..]), want)) return true;
    }
    return false;
}

fn hasLineContains(lines: []const flow.Line, want: []const u8) bool {
    var tbuf: [512]u8 = undefined;
    var i: usize = 0;
    while (i < lines.len) : (i += 1) {
        if (contains(lineText(lines[i], tbuf[0..]), want)) return true;
    }
    return false;
}

var g_opf_a: [2048]u8 = undefined;

fn putBuf(dst: []u8, at: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        dst[at.*] = s[i];
        at.* += 1;
    }
}

const container_a = "<?xml version=\"1.0\"?><container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"Other/bad.opf\" media-type=\"text/plain\"/><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/><rootfile full-path=\"OEBPS/second.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>";

const opf_a1 = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><package xmlns=\"http://www.idpf.org/2007/opf\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" version=\"3.0\"><metadata><dc:title></dc:title><dc:title>  Book &amp; One  </dc:title><dc:creator>Alice</dc:creator><dc:creator>   </dc:creator><dc:creator>Bob</dc:creator></metadata><manifest>";
const opf_a2 = "<item id=\"chA\" href=\"Text/ch%20one.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"chB\" href=\"Text/ch2.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"cover\" href=\"Images/cover.jpg\" media-type=\"image/jpeg\" properties=\"cover-image\"/><item id=\"chC\" href=\"Text/ch3.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"lin\" href=\"Text/skip.xhtml\" media-type=\"application/xhtml+xml\"/></manifest>";
const opf_a3 = "<spine><itemref idref=\"chB\"/><itemref idref=\"lin\" linear=\"no\"/><itemref idref=\"chA\"/><itemref idref=\"chC\"/></spine></package>";

const opf_second = "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:title>Wrong</dc:title></metadata><manifest><item id=\"x\" href=\"Text/ch2.xhtml\" media-type=\"application/xhtml+xml\"/></manifest><spine><itemref idref=\"x\"/></spine></package>";

const ch2 = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><!DOCTYPE html><html xmlns=\"http://www.w3.org/1999/xhtml\"><head><title>skip</title><style>p{}</style></head><body><h1>Chapter Two</h1><p>Hello <a href=\"ch%20one.xhtml#n\">next</a>.</p><img src=\"x.png\" alt=\"Pic\"/><img src=\"y.png\"/><table><tr><td>a</td><td>b</td></tr></table><math><mi>x</mi></math><p style=\"display:none\">secret</p></body></html>";

const ch_one = "<p>Chapter one body.</p>";
const ch3 = "<p>Chapter three body.</p>";
const skip = "<p>skipped</p>";

pub fn main() void {
    var oplen: usize = 0;
    putBuf(g_opf_a[0..], &oplen, opf_a1);
    putBuf(g_opf_a[0..], &oplen, opf_a2);
    putBuf(g_opf_a[0..], &oplen, opf_a3);
    var specs: [10]zgen.Entry = undefined;
    var sn: usize = 0;
    specs[sn] = .{ .name = "mimetype", .data = "application/epub+zip", .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "META-INF/container.xml", .data = container_a, .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/content.opf", .data = g_opf_a[0..oplen], .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/second.opf", .data = opf_second, .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/Text/ch one.xhtml", .data = ch_one, .method = 8 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/Text/ch2.xhtml", .data = ch2, .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/Text/ch3.xhtml", .data = ch3, .method = 8 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/Text/skip.xhtml", .data = skip, .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/Images/cover.jpg", .data = "jpeg", .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "Other/bad.opf", .data = "not opf", .method = 0 };
    sn += 1;
    const arch_len = zgen.build(g_arch[0..], specs[0..sn]);

    var ar = std.arena.init(g_arena_buf[0..]);
    const book = epub.open(&ar, g_arch[0..arch_len]) catch {
        @panic("open spine book");
    };
    ck(eq(book.title, "Book & One"), "title first non-empty trimmed");
    ck(eq(book.author, "Alice, Bob"), "authors joined");
    ck(book.chapters.len == 5, "manifest chapter count");
    ck(eq(book.chapters[0].id, "chA"), "manifest id0");
    ck(eq(book.chapters[0].href, "OEBPS/Text/ch one.xhtml"), "manifest href decoded");
    ck(eq(book.chapters[0].media_type, "application/xhtml+xml"), "manifest media0");
    ck(eq(book.chapters[2].id, "cover"), "cover manifest retained ignored");
    ck(eq(book.chapters[2].media_type, "image/jpeg"), "cover media type");
    ck(book.spine_order.len == 3, "spine linear count");
    ck(book.spine_order[0] == 1, "spine0 is chB manifest idx");
    ck(book.spine_order[1] == 0, "spine1 is chA manifest idx");
    ck(book.spine_order[2] == 3, "spine2 is chC manifest idx");

    const raw0 = epub.extractChapterRaw(&ar, g_arch[0..arch_len], book, 0) catch {
        @panic("extract spine0");
    };
    ck(contains(raw0, "Chapter Two"), "spine0 raw content");
    const raw1 = epub.extractChapterRaw(&ar, g_arch[0..arch_len], book, 1) catch {
        @panic("extract spine1");
    };
    ck(eq(raw1, ch_one), "spine1 deflate content");
    const raw2 = epub.extractChapterRaw(&ar, g_arch[0..arch_len], book, 2) catch {
        @panic("extract spine2");
    };
    ck(eq(raw2, ch3), "spine2 deflate content");

    const doc = epub.parseChapterDoc(&ar, raw0) catch {
        @panic("parse chapter doc");
    };
    const lines = flow.layout(doc, 60, &ar) catch {
        @panic("layout chapter doc");
    };
    ck(hasLine(lines, "Chapter Two"), "chapter heading");
    ck(hasLineContains(lines, "[1] next"), "chapter link marker");
    ck(hasLine(lines, "[image: Pic]"), "chapter image alt placeholder");
    ck(hasLine(lines, "[image]"), "chapter image placeholder");
    ck(hasLine(lines, "a | b"), "chapter table row");
    ck(hasLine(lines, "[unsupported: math]"), "chapter math placeholder");
    var hidden_len: usize = 0;
    _ = hidden_len;
    var li: usize = 0;
    while (li < lines.len) : (li += 1) {
        var tbuf: [512]u8 = undefined;
        ck(!contains(lineText(lines[li], tbuf[0..]), "secret"), "display none hidden");
    }

    if (g_fail == 0) {
        std.io.write("epub spine ok\n");
    } else {
        std.io.write("epub spine FAIL\n");
    }
}
