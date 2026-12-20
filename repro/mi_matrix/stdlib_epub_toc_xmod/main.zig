// stdlib_epub_toc_xmod — STDLIB std_epub TOC fixture (EPUB3 nav, NCX fallback).
//
// Locally authored deterministic generated archives. Covers EPUB3 nav via
// manifest properties token "nav" and <nav epub:type="toc">, nested ol/li
// depth, depth cap 8, relative ../ hrefs, entities, nav-over-NCX precedence,
// and EPUB2 NCX navPoint document order/titles/depth via spine toc.
// Expected stdout: `epub toc ok\n`, rc 0.
const std = @import("std");
const epub = @import("std_epub.zig");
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

var g_opf_nav: [2048]u8 = undefined;
var g_nav_xhtml: [2048]u8 = undefined;
var g_ncx_doc: [2048]u8 = undefined;

fn putBuf(dst: []u8, at: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        dst[at.*] = s[i];
        at.* += 1;
    }
}

const container_a = "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>";

const opf_nav1 = "<package xmlns=\"http://www.idpf.org/2007/opf\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" version=\"3.0\"><metadata><dc:title>Nav Book</dc:title><dc:creator>N</dc:creator></metadata><manifest>";
const opf_nav2 = "<item id=\"ch1\" href=\"Text/ch1.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"ch2\" href=\"Text/ch2.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"nav\" href=\"nav/toc.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav scripted\"/><item id=\"ncx\" href=\"toc.ncx\" media-type=\"application/x-dtbncx+xml\"/>";
const opf_nav3 = "</manifest><spine toc=\"ncx\"><itemref idref=\"ch1\"/><itemref idref=\"ch2\"/></spine></package>";

const nav1 = "<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\"><body><nav epub:type=\"landmarks\"><ol><li><a href=\"../Text/ch2.xhtml\">Landmark</a></li></ol></nav><nav epub:type=\"toc\"><ol>";
const nav2 = "<li><a href=\"../Text/ch1.xhtml#start\"> Chapter &amp; One </a><ol><li><a href=\"../Text/ch2.xhtml\">Chapter Two</a></li></ol></li><li><a href=\"../Text/ch1.xhtml#deep\">Deep</a><ol>";
const nav3 = "<li><a href=\"../Text/ch1.xhtml\">L1</a><ol><li><a href=\"../Text/ch1.xhtml\">L2</a><ol><li><a href=\"../Text/ch1.xhtml\">L3</a><ol><li><a href=\"../Text/ch1.xhtml\">L4</a><ol><li><a href=\"../Text/ch1.xhtml\">L5</a><ol>";
const nav4 = "<li><a href=\"../Text/ch1.xhtml\">L6</a><ol><li><a href=\"../Text/ch1.xhtml\">L7</a><ol><li><a href=\"../Text/ch1.xhtml\">L8</a><ol><li><a href=\"../Text/ch1.xhtml\">L9</a></li></ol></li></ol></li></ol></li></ol></li></ol></li></ol></li></ol></li></ol></li></ol></li></ol></nav></body></html>";

const ncx_wrong = "<ncx xmlns=\"http://www.daisy.org/z3986/2005/ncx/\"><navMap><navPoint id=\"w\" playOrder=\"1\"><navLabel><text>NCX WRONG</text></navLabel><content src=\"Text/ch1.xhtml\"/></navPoint></navMap></ncx>";

const opf_ncx = "<package xmlns=\"http://www.idpf.org/2007/opf\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" version=\"2.0\"><metadata><dc:title>Old Book</dc:title><dc:creator>Old Author</dc:creator></metadata><manifest><item id=\"ch1\" href=\"Text/ch1.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"ncx\" href=\"toc.ncx\" media-type=\"application/x-dtbncx+xml\"/></manifest><spine toc=\"ncx\"><itemref idref=\"ch1\"/></spine></package>";

const ncx_doc1 = "<ncx xmlns=\"http://www.daisy.org/z3986/2005/ncx/\"><docTitle><text>ignored</text></docTitle><navMap><navPoint id=\"p1\" playOrder=\"2\"><navLabel><text> Part &amp; One </text></navLabel><content src=\"Text/ch1.xhtml#a\"/><navPoint id=\"p1a\" playOrder=\"1\"><navLabel><text>Sub</text></navLabel><content src=\"Text/ch1.xhtml\"/></navPoint></navPoint>";
const ncx_doc2 = "<navPoint id=\"p2\" playOrder=\"3\"><navLabel><text>Part Two</text></navLabel><content src=\"Text/missing.xhtml\"/></navPoint></navMap></ncx>";

pub fn main() void {
    var oplen: usize = 0;
    putBuf(g_opf_nav[0..], &oplen, opf_nav1);
    putBuf(g_opf_nav[0..], &oplen, opf_nav2);
    putBuf(g_opf_nav[0..], &oplen, opf_nav3);
    var navlen: usize = 0;
    putBuf(g_nav_xhtml[0..], &navlen, nav1);
    putBuf(g_nav_xhtml[0..], &navlen, nav2);
    putBuf(g_nav_xhtml[0..], &navlen, nav3);
    putBuf(g_nav_xhtml[0..], &navlen, nav4);
    var specs: [8]zgen.Entry = undefined;
    var sn: usize = 0;
    specs[sn] = .{ .name = "META-INF/container.xml", .data = container_a, .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/content.opf", .data = g_opf_nav[0..oplen], .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/Text/ch1.xhtml", .data = "<p>one</p>", .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/Text/ch2.xhtml", .data = "<p>two</p>", .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/nav/toc.xhtml", .data = g_nav_xhtml[0..navlen], .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/toc.ncx", .data = ncx_wrong, .method = 0 };
    sn += 1;
    const arch_len = zgen.build(g_arch[0..], specs[0..sn]);

    var ar = std.arena.init(g_arena_buf[0..]);
    const book = epub.open(&ar, g_arch[0..arch_len]) catch {
        @panic("open nav book");
    };
    ck(book.toc.len == 11, "nav toc entry count depth cap");
    ck(eq(book.toc[0].title, "Chapter & One"), "nav title decoded/trimmed");
    ck(book.toc[0].depth == 0, "nav top depth");
    ck(book.toc[0].chapter == 0, "nav top chapter");
    ck(eq(book.toc[0].href, "OEBPS/Text/ch1.xhtml#start"), "nav resolved href fragment");
    ck(eq(book.toc[1].title, "Chapter Two"), "nav child title");
    ck(book.toc[1].depth == 1, "nav child depth");
    ck(book.toc[1].chapter == 1, "nav child chapter");
    ck(eq(book.toc[1].href, "OEBPS/Text/ch2.xhtml"), "nav child href");
    ck(eq(book.toc[2].title, "Deep"), "nav second top");
    ck(book.toc[2].depth == 0, "nav second top depth");
    ck(eq(book.toc[10].title, "L8"), "nav depth8 kept");
    ck(book.toc[10].depth == 8, "nav depth8 value");
    ck(!eq(book.toc[10].title, "L9"), "nav depth9 dropped");

    // EPUB2 NCX fallback (version 2.0 accepted; no nav manifest item).
    var xlen: usize = 0;
    putBuf(g_ncx_doc[0..], &xlen, ncx_doc1);
    putBuf(g_ncx_doc[0..], &xlen, ncx_doc2);
    var specs2: [8]zgen.Entry = undefined;
    var sn2: usize = 0;
    specs2[sn2] = .{ .name = "META-INF/container.xml", .data = container_a, .method = 0 };
    sn2 += 1;
    specs2[sn2] = .{ .name = "OEBPS/content.opf", .data = opf_ncx, .method = 0 };
    sn2 += 1;
    specs2[sn2] = .{ .name = "OEBPS/Text/ch1.xhtml", .data = "<p>one</p>", .method = 0 };
    sn2 += 1;
    specs2[sn2] = .{ .name = "OEBPS/toc.ncx", .data = g_ncx_doc[0..xlen], .method = 0 };
    sn2 += 1;
    const arch2_len = zgen.build(g_arch[0..], specs2[0..sn2]);

    ar = std.arena.init(g_arena_buf[0..]);
    const old = epub.open(&ar, g_arch[0..arch2_len]) catch {
        @panic("open ncx book");
    };
    ck(eq(old.title, "Old Book"), "ncx book title");
    ck(old.toc.len == 3, "ncx navpoint count order");
    ck(eq(old.toc[0].title, "Part & One"), "ncx title trimmed/decoded");
    ck(old.toc[0].depth == 0 and old.toc[0].chapter == 0, "ncx top depth/chapter");
    ck(eq(old.toc[0].href, "OEBPS/Text/ch1.xhtml#a"), "ncx href fragment");
    ck(eq(old.toc[1].title, "Sub"), "ncx child title order");
    ck(old.toc[1].depth == 1 and old.toc[1].chapter == 0, "ncx child depth/chapter");
    ck(eq(old.toc[1].href, "OEBPS/Text/ch1.xhtml"), "ncx child href");
    ck(eq(old.toc[2].title, "Part Two"), "ncx third title");
    ck(old.toc[2].chapter == epub.NO_CHAPTER, "ncx unresolved chapter sentinel");
    ck(eq(old.toc[2].href, "OEBPS/Text/missing.xhtml"), "ncx unresolved href");

    if (g_fail == 0) {
        std.io.write("epub toc ok\n");
    } else {
        std.io.write("epub toc FAIL\n");
    }
}
