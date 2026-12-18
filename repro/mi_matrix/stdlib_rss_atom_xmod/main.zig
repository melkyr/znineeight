// stdlib_rss_atom_xmod — STDLIB std_rss Atom field/link/precedence fixture.
//
// Locally authored. Covers Atom feed metadata, entry title/id/updated,
// summary/content precedence (including empty content and summary after
// content), case-insensitive link rel/type selection, defaults, prefixed Atom
// namespace root/fields, and empty Atom feed. Expected stdout `rss atom ok\n`,
// rc 0.
const std = @import("std");
const rss = @import("std_rss.zig");

var g_arena_buf: [131072]u8 = undefined;
var g_doc: [8192]u8 = undefined;
var g_len: usize = 0;
var g_fail: u32 = 0;

fn resetDoc() void {
    g_len = 0;
}

fn put(s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        g_doc[g_len] = s[i];
        g_len += 1;
    }
}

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

fn parseOrPanic(ar: *std.arena.Arena, src: []const u8) rss.Feed {
    return rss.parse(ar, src) catch @panic("atom parse failed");
}

pub fn main() void {
    resetDoc();
    put("<feed xmlns=\"http://www.w3.org/2005/Atom\">\n<title>Atom Feed</title>\n");
    put("<link rel=\"self\" href=\"https://example.com/self\"/>\n<link rel=\"alternate\" type=\"text/html\" href=\"https://example.com/home\"/>\n");
    put("<subtitle>Sub &amp; title</subtitle>\n<entry>\n<title>Entry 1</title>\n");
    put("<link rel=\"self\" href=\"https://example.com/e1-self\"/>\n<link rel=\"ALTERNATE\" type=\"text/plain\" href=\"https://example.com/e1-alt\"/>\n");
    put("<link rel=\"alternate\" type=\"TEXT/HTML\" href=\"https://example.com/e1-html\"/>\n<id>urn:e1</id>\n");
    put("<updated>2006-01-02T15:04:05Z</updated>\n<summary>Summary text</summary>\n");
    put("<content type=\"html\">&lt;p&gt;Content &amp;amp; more&lt;/p&gt;</content>\n</entry>\n");
    put("<entry>\n<title>Entry 2</title>\n<link rel=\"self\" href=\"https://example.com/e2-self\"/>\n");
    put("<link rel=\"alternate\" href=\"https://example.com/e2-alt\"/>\n<link href=\"https://example.com/e2-none\"/>\n");
    put("<id>urn:e2</id>\n<updated>2006-01-02T15:04:05+02:00</updated>\n<summary>Only summary</summary>\n</entry>\n");
    put("<entry>\n<title>Entry 3</title>\n<link rel=\"enclosure\" href=\"https://example.com/e3-enclosure\"/>\n");
    put("<link rel=\"alternate\" type=\"text/html; charset=utf-8\" href=\"https://example.com/e3-html\"/>\n");
    put("<id>urn:e3</id>\n<updated>not-a-date</updated>\n<content type=\"html\"></content>\n");
    put("<summary>Late summary must not win</summary>\n</entry>\n<entry/>\n</feed>");

    var ar = std.arena.init(g_arena_buf[0..]);
    const f = parseOrPanic(&ar, g_doc[0..g_len]);
    ck(f.format == .atom, "format atom");
    ck(eq(f.title, "Atom Feed"), "feed title");
    ck(eq(f.link, "https://example.com/home"), "feed link alt/html preference");
    ck(eq(f.description, "Sub & title"), "feed subtitle/description");
    ck(f.items.len == 4, "entry count");
    ck(eq(f.items[0].title, "Entry 1"), "entry0 title");
    ck(eq(f.items[0].link, "https://example.com/e1-html"), "entry0 link alt/html preference");
    ck(eq(f.items[0].guid, "urn:e1"), "entry0 id->guid");
    ck(eq(f.items[0].published_raw, "2006-01-02T15:04:05Z"), "entry0 updated raw");
    ck(f.items[0].published_unix == 1136214245, "entry0 updated unix");
    ck(eq(f.items[0].description, "<p>Content &amp; more</p>"), "entry0 content precedence over summary");
    ck(eq(f.items[1].title, "Entry 2"), "entry1 title");
    ck(eq(f.items[1].link, "https://example.com/e2-alt"), "entry1 first alternate beats self/none");
    ck(eq(f.items[1].guid, "urn:e2"), "entry1 guid");
    ck(eq(f.items[1].published_raw, "2006-01-02T15:04:05+02:00"), "entry1 updated raw");
    ck(f.items[1].published_unix == 1136207045, "entry1 updated offset unix");
    ck(eq(f.items[1].description, "Only summary"), "entry1 summary fallback");
    ck(eq(f.items[2].title, "Entry 3"), "entry2 title");
    ck(eq(f.items[2].link, "https://example.com/e3-html"), "entry2 alt html params");
    ck(f.items[2].published_unix == -1, "entry2 malformed date unix -1");
    ck(eq(f.items[2].published_raw, "not-a-date"), "entry2 malformed date raw retained");
    ck(eq(f.items[2].description, ""), "entry2 empty content overrides late summary");
    ck(eq(f.items[3].title, ""), "entry3 defaults title");
    ck(eq(f.items[3].link, ""), "entry3 defaults link");
    ck(eq(f.items[3].guid, ""), "entry3 defaults guid");
    ck(eq(f.items[3].description, ""), "entry3 defaults description");
    ck(eq(f.items[3].published_raw, ""), "entry3 defaults updated raw");
    ck(f.items[3].published_unix == -1, "entry3 defaults unix");

    // Prefixed Atom root/fields and link default rel.
    ar = std.arena.init(g_arena_buf[0..]);
    const src2: []const u8 = "<a:feed xmlns:a=\"http://www.w3.org/2005/Atom\"><a:title>P</a:title><a:link href=\"https://example.com/pref\"/><a:entry><a:title>T</a:title><a:id>urn:p</a:id><a:updated>2000-01-01T00:00:00Z</a:updated></a:entry></a:feed>";
    const fp = parseOrPanic(&ar, src2);
    ck(fp.format == .atom and eq(fp.title, "P") and eq(fp.link, "https://example.com/pref"), "prefixed atom feed");
    ck(fp.items.len == 1 and eq(fp.items[0].title, "T") and eq(fp.items[0].link, "") and eq(fp.items[0].guid, "urn:p"), "prefixed atom entry");
    ck(fp.items[0].published_unix == 946684800, "prefixed atom updated");

    // Empty Atom feed.
    ar = std.arena.init(g_arena_buf[0..]);
    const fe = parseOrPanic(&ar, "<feed xmlns=\"http://www.w3.org/2005/Atom\"/>");
    ck(fe.format == .atom and fe.items.len == 0, "empty atom feed");
    ck(eq(fe.title, "") and eq(fe.link, "") and eq(fe.description, ""), "empty atom defaults");

    if (g_fail == 0) {
        std.io.write("rss atom ok\n");
    } else {
        std.io.write("rss atom FAIL\n");
    }
}
