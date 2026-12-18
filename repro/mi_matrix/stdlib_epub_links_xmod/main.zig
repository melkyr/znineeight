// stdlib_epub_links_xmod — STDLIB std_epub resolveLink fixture.
//
// Locally authored deterministic generated archive. Covers fragment-only same
// chapter, relative chapter hrefs, percent-decoded paths/fragments, ../ path
// resolution, external href rejection (raw href stays app-level), invalid
// path/drive/backslash/absolute/traversal/malformed-percent rejection, missing
// and non-spine targets, and invalid from_chapter.
// Expected stdout: `epub links ok\n`, rc 0.
const std = @import("std");
const epub = @import("std_epub.zig");
const zgen = @import("../stdlib_epub_zipgen.zig");

var g_arch: [32768]u8 = undefined;
var g_arena_buf: [131072]u8 = undefined;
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

fn expectNull(book: epub.EpubBook, from: u32, href: []const u8, what: []const u8) void {
    if (epub.resolveLink(book, from, href)) |_| {
        ck(false, what);
    }
}

fn getLink(book: epub.EpubBook, from: u32, href: []const u8, what: []const u8) epub.EpubLink {
    if (epub.resolveLink(book, from, href)) |l| {
        return l;
    }
    @panic(what);
    return epub.EpubLink{ .chapter = 0, .href = "", .fragment = "" };
}

var g_opf_x: [1024]u8 = undefined;

fn putBuf(dst: []u8, at: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        dst[at.*] = s[i];
        at.* += 1;
    }
}

const container_x = "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>";

const opf_x1 = "<package xmlns=\"http://www.idpf.org/2007/opf\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" version=\"3.0\"><metadata><dc:title>Links</dc:title></metadata><manifest>";
const opf_x2 = "<item id=\"ch1\" href=\"Text/ch1.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"ch2\" href=\"Text/ch%20two.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"app\" href=\"Text/App/app.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"cover\" href=\"Images/cover.jpg\" media-type=\"image/jpeg\"/>";
const opf_x3 = "</manifest><spine><itemref idref=\"ch1\"/><itemref idref=\"ch2\"/><itemref idref=\"app\"/></spine></package>";

pub fn main() void {
    var oplen: usize = 0;
    putBuf(g_opf_x[0..], &oplen, opf_x1);
    putBuf(g_opf_x[0..], &oplen, opf_x2);
    putBuf(g_opf_x[0..], &oplen, opf_x3);
    var specs: [8]zgen.Entry = undefined;
    var sn: usize = 0;
    specs[sn] = .{ .name = "META-INF/container.xml", .data = container_x, .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/content.opf", .data = g_opf_x[0..oplen], .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/Text/ch1.xhtml", .data = "<p>one</p>", .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/Text/ch two.xhtml", .data = "<p>two</p>", .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/Text/App/app.xhtml", .data = "<p>app</p>", .method = 0 };
    sn += 1;
    specs[sn] = .{ .name = "OEBPS/Images/cover.jpg", .data = "jpg", .method = 0 };
    sn += 1;
    const arch_len = zgen.build(g_arch[0..], specs[0..sn]);

    var ar = std.arena.init(g_arena_buf[0..]);
    const book = epub.open(&ar, g_arch[0..arch_len]) catch {
        @panic("open links book");
    };
    ck(book.spine_order.len == 3, "links spine count");
    ck(eq(book.chapters[1].href, "OEBPS/Text/ch two.xhtml"), "links decoded href");

    var l = getLink(book, 0, "#note", "fragment link");
    ck(l.chapter == 0, "fragment same chapter");
    ck(eq(l.href, "OEBPS/Text/ch1.xhtml"), "fragment target href");
    ck(eq(l.fragment, "note"), "fragment value");

    l = getLink(book, 0, "ch1.xhtml#again", "explicit same chapter");
    ck(l.chapter == 0 and eq(l.fragment, "again"), "explicit same chapter/frag");
    ck(eq(l.href, "OEBPS/Text/ch1.xhtml"), "explicit same href");

    l = getLink(book, 0, "ch%20two.xhtml#sec%202", "percent decoded target");
    ck(l.chapter == 1, "percent decoded chapter");
    ck(eq(l.href, "OEBPS/Text/ch two.xhtml"), "percent decoded href");
    ck(eq(l.fragment, "sec%202"), "raw fragment alias");

    l = getLink(book, 2, "../ch1.xhtml#up", "parent relative link");
    ck(l.chapter == 0 and eq(l.fragment, "up"), "parent relative chapter/frag");

    l = getLink(book, 2, "../ch%20two.xhtml", "parent percent link");
    ck(l.chapter == 1 and eq(l.fragment, ""), "parent percent chapter/no frag");

    l = getLink(book, 0, "ch1.xhtml#", "empty fragment");
    ck(l.chapter == 0 and eq(l.fragment, ""), "empty fragment value");

    expectNull(book, 0, "http://example.com/x#y", "external http null");
    expectNull(book, 0, "https://example.com/x", "external https null");
    expectNull(book, 0, "mailto:a@b.example", "external mailto null");
    expectNull(book, 0, "//example.com/x", "protocol relative null");
    expectNull(book, 0, "/OEBPS/Text/ch1.xhtml", "absolute path null");
    expectNull(book, 0, "..\\ch1.xhtml", "backslash null");
    expectNull(book, 0, "C:/evil.xhtml", "drive null");
    expectNull(book, 0, "%2e%2e/%2e%2e/%2e%2e/x.xhtml", "traversal above root null");
    expectNull(book, 0, "ch1.xhtml%ZZ", "bad percent null");
    expectNull(book, 0, "missing.xhtml", "missing target null");
    expectNull(book, 0, "../Images/cover.jpg", "non-spine target null");
    expectNull(book, 0, "", "empty href null");
    expectNull(book, 9, "#x", "invalid from_chapter null");
    expectNull(book, 0, "../../../outside.xhtml", "root escape null");

    if (g_fail == 0) {
        std.io.write("epub links ok\n");
    } else {
        std.io.write("epub links FAIL\n");
    }
}
