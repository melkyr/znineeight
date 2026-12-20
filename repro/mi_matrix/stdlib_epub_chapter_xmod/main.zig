// stdlib_epub_chapter_xmod — STDLIB std_epub chapter doc/memory fixture.
//
// Locally authored deterministic generated archive. Covers parseChapterDoc
// full XHTML and fragment input via std_html/std_flow, image alt/missing,
// table rows, MathML/SVG/ruby placeholders, display:none drop, pre preserved,
// link numbering, empty doc, invalid UTF-8 -> Malformed, and one-chapter
// extraction memory (only the requested chapter is materialized).
// Expected stdout: `epub chapter ok\n`, rc 0.
const std = @import("std");
const epub = @import("std_epub.zig");
const flow = @import("std_flow.zig");
const zgen = @import("../stdlib_epub_zipgen.zig");

var g_arch: [65536]u8 = undefined;
var g_arena_buf: [131072]u8 = undefined;
var g_ch0: [8192]u8 = undefined;
var g_ch1: [8192]u8 = undefined;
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

fn put(buf: []u8, at: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        buf[at.*] = s[i];
        at.* += 1;
    }
}

fn rep(buf: []u8, at: *usize, ch: u8, n: usize) void {
    var i: usize = 0;
    while (i < n) : (i += 1) {
        buf[at.*] = ch;
        at.* += 1;
    }
}

const container_c = "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>";

const opf_c = "<package xmlns=\"http://www.idpf.org/2007/opf\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" version=\"3.0\"><metadata><dc:title>Chapter Book</dc:title></metadata><manifest><item id=\"c0\" href=\"Text/ch0.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"c1\" href=\"Text/ch1.xhtml\" media-type=\"application/xhtml+xml\"/></manifest><spine><itemref idref=\"c0\"/><itemref idref=\"c1\"/></spine></package>";

fn badMalformed(ar: *std.arena.Arena, bytes: []const u8) bool {
    const d = epub.parseChapterDoc(ar, bytes) catch |e| {
        return e == error.Malformed;
    };
    _ = d;
    return false;
}

pub fn main() void {
    var n0: usize = 0;
    put(g_ch0[0..], &n0, "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE html>\n");
    put(g_ch0[0..], &n0, "<html xmlns=\"http://www.w3.org/1999/xhtml\"><head><title>t</title></head><body>\n");
    put(g_ch0[0..], &n0, "<h1>Ch One</h1>\n<p>Read <a href=\"#n\">note</a> and <strong>bold</strong>.</p>\n");
    put(g_ch0[0..], &n0, "<p><img src=\"p.png\" alt=\"Pic\"/> <img src=\"q.png\"/></p>\n");
    put(g_ch0[0..], &n0, "<table><tr><td>a</td><td>b</td></tr><tr><td>c</td><td>d</td></tr></table>\n");
    put(g_ch0[0..], &n0, "<p><math><mi>x</mi></math></p><p><svg></svg></p><p><ruby>r</ruby></p>\n");
    put(g_ch0[0..], &n0, "<p style=\"display:none\">hidden</p>\n<pre>pre  line</pre>\n");
    put(g_ch0[0..], &n0, "<p>");
    rep(g_ch0[0..], &n0, 'a', 4000);
    put(g_ch0[0..], &n0, "</p>\n</body></html>");

    var n1: usize = 0;
    put(g_ch1[0..], &n1, "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><p>");
    rep(g_ch1[0..], &n1, 'b', 4000);
    put(g_ch1[0..], &n1, "</p></body></html>");

    var specs: [4]zgen.Entry = undefined;
    specs[0] = .{ .name = "META-INF/container.xml", .data = container_c, .method = 0 };
    specs[1] = .{ .name = "OEBPS/content.opf", .data = opf_c, .method = 0 };
    specs[2] = .{ .name = "OEBPS/Text/ch0.xhtml", .data = g_ch0[0..n0], .method = 8 };
    specs[3] = .{ .name = "OEBPS/Text/ch1.xhtml", .data = g_ch1[0..n1], .method = 8 };
    const arch_len = zgen.build(g_arch[0..], specs[0..4]);

    var ar = std.arena.init(g_arena_buf[0..]);
    const book = epub.open(&ar, g_arch[0..arch_len]) catch {
        @panic("open chapter book");
    };
    const before = ar.used;
    const raw0 = epub.extractChapterRaw(&ar, g_arch[0..arch_len], book, 0) catch {
        @panic("extract ch0");
    };
    const delta = ar.used - before;
    ck(eq(raw0, g_ch0[0..n0]), "ch0 raw exact");
    ck(delta < raw0.len + 2048, "one chapter memory delta");
    const raw1 = epub.extractChapterRaw(&ar, g_arch[0..arch_len], book, 1) catch {
        @panic("extract ch1");
    };
    ck(eq(raw1, g_ch1[0..n1]), "ch1 raw exact");

    const doc = epub.parseChapterDoc(&ar, raw0) catch {
        @panic("parse ch0 doc");
    };
    const lines = flow.layout(doc, 40, &ar) catch {
        @panic("layout ch0 doc");
    };
    ck(hasLine(lines, "Ch One"), "doc heading");
    ck(hasLineContains(lines, "[1] note"), "doc link marker");
    ck(hasLineContains(lines, "bold"), "doc strong text");
    ck(hasLine(lines, "[image: Pic]"), "doc image alt");
    ck(hasLine(lines, "[image]"), "doc image bare");
    ck(hasLine(lines, "a | b"), "doc table row1");
    ck(hasLine(lines, "c | d"), "doc table row2");
    ck(hasLineContains(lines, "[unsupported: math]"), "doc math placeholder");
    ck(hasLineContains(lines, "[unsupported: svg]"), "doc svg placeholder");
    ck(hasLineContains(lines, "[unsupported: ruby]"), "doc ruby placeholder");
    ck(hasLineContains(lines, "pre  line"), "doc pre preserved");
    var li: usize = 0;
    while (li < lines.len) : (li += 1) {
        var tbuf: [512]u8 = undefined;
        ck(!contains(lineText(lines[li], tbuf[0..]), "hidden"), "doc display none dropped");
    }

    const frag = epub.parseChapterDoc(&ar, "<p>frag only</p>") catch {
        @panic("parse fragment");
    };
    ck(frag.blocks.len == 1, "fragment block count");
    const flines = flow.layout(frag, 40, &ar) catch {
        @panic("layout fragment");
    };
    ck(hasLine(flines, "frag only"), "fragment layout line");

    const empty = epub.parseChapterDoc(&ar, "") catch {
        @panic("parse empty");
    };
    ck(empty.blocks.len == 0 and empty.links.len == 0, "empty doc");

    var bad: [2]u8 = undefined;
    bad[0] = 0xFF;
    bad[1] = 0xFE;
    ck(badMalformed(&ar, bad[0..]), "invalid utf8 -> Malformed");

    if (g_fail == 0) {
        std.io.write("epub chapter ok\n");
    } else {
        std.io.write("epub chapter FAIL\n");
    }
}
