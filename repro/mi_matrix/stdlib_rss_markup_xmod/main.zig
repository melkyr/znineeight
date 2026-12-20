// stdlib_rss_markup_xmod — STDLIB std_rss retained markup subset fixture.
//
// Locally authored. Covers RSS escaped HTML decoded once, RSS nested markup
// serialization, Atom content type=xhtml canonical re-serialization (local
// names only, prefixes/xmlns dropped, namespace-qualified attrs dropped,
// unprefixed attrs double-quoted in source order, entities decoded once, no
// whitespace insertion/collapse, nesting preserved), and passing the retained
// description to std_html (rendering boundary). Expected stdout
// `rss markup ok\n`, rc 0.
const std = @import("std");
const flow = @import("std_flow.zig");
const html = @import("std_html.zig");
const rss = @import("std_rss.zig");

var g_arena_buf: [262144]u8 = undefined;
var g_doc: [4096]u8 = undefined;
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

fn docHasText(doc: flow.Doc, want: []const u8) bool {
    var bi: usize = 0;
    while (bi < doc.blocks.len) : (bi += 1) {
        var si: usize = 0;
        while (si < doc.blocks[bi].spans.len) : (si += 1) {
            if (contains(doc.blocks[bi].spans[si].text, want)) return true;
        }
    }
    return false;
}

fn docHasStrong(doc: flow.Doc, want: []const u8) bool {
    var bi: usize = 0;
    while (bi < doc.blocks.len) : (bi += 1) {
        var si: usize = 0;
        while (si < doc.blocks[bi].spans.len) : (si += 1) {
            if (doc.blocks[bi].spans[si].style == .strong and contains(doc.blocks[bi].spans[si].text, want)) return true;
        }
    }
    return false;
}

pub fn main() void {
    // Atom content type=xhtml canonical serialization.
    resetDoc();
    put("<feed xmlns=\"http://www.w3.org/2005/Atom\" xmlns:x=\"http://www.w3.org/1999/xhtml\" xmlns:bad=\"urn:bad\">");
    put("<title>T</title><entry><title>E</title><id>urn:m1</id><content type=\"xhtml\">");
    put("<x:div class=\"outer\" bad:drop=\"x\" xml:lang=\"en\" data-z=\"1\" title='a &amp; &quot;q&quot;'>\n");
    put("    <x:p>Hello <x:b>world</x:b> &amp; &lt;tag&gt;</x:p>\n    <x:br/>\n  </x:div></content></entry>");
    put("<entry><title>E2</title><id>urn:m2</id><content type=\"xhtml\">");
    put("<x:div data-a='1' data-b=\"2\"><x:span>  spaced  </x:span></x:div></content></entry></feed>");
    var ar = std.arena.init(g_arena_buf[0..]);
    const xf = rss.parse(&ar, g_doc[0..g_len]) catch @panic("xhtml parse");
    ck(xf.items.len == 2, "xhtml item count");
    const want0: []const u8 = "<div class=\"outer\" data-z=\"1\" title=\"a &amp; &quot;q&quot;\">\n    <p>Hello <b>world</b> &amp; &lt;tag&gt;</p>\n    <br/>\n  </div>";
    ck(eq(xf.items[0].description, want0), "xhtml canonical markup");
    ck(!contains(xf.items[0].description, "xmlns"), "no xmlns emitted");
    ck(!contains(xf.items[0].description, "bad:drop"), "ns-qualified attr dropped");
    ck(!contains(xf.items[0].description, "xml:lang"), "xml attr dropped");
    ck(!contains(xf.items[0].description, "x:div"), "prefix dropped");
    ck(eq(xf.items[1].description, "<div data-a=\"1\" data-b=\"2\"><span>  spaced  </span></div>"), "attr order/quotes/whitespace");
    const xdoc = html.parse(&ar, xf.items[0].description) catch @panic("xhtml html boundary");
    ck(docHasText(xdoc, "Hello ") and docHasStrong(xdoc, "world") and docHasText(xdoc, "& <tag>"), "xhtml description parses via std_html");

    // RSS escaped HTML description decoded once and retained as markup.
    const rsrc: []const u8 = "<rss version=\"2.0\"><channel><title>R</title><description>&lt;p&gt;Hello &amp;amp; &lt;b&gt;bold&lt;/b&gt;&lt;/p&gt;</description><item><title>I</title><description>&lt;p&gt;Hello &amp;amp; &lt;b&gt;bold&lt;/b&gt;&lt;/p&gt;</description></item><item><title>J</title><description><b>Raw</b> nested</description></item></channel></rss>";
    ar = std.arena.init(g_arena_buf[0..]);
    const rf = rss.parse(&ar, rsrc) catch @panic("rss markup parse");
    const wantr: []const u8 = "<p>Hello &amp; <b>bold</b></p>";
    ck(eq(rf.description, wantr), "rss channel escaped description decoded once");
    ck(rf.items.len == 2, "rss markup items");
    ck(eq(rf.items[0].description, wantr), "rss item escaped description decoded once");
    ck(eq(rf.items[1].description, "<b>Raw</b> nested"), "rss nested markup retained");
    const rdoc = html.parse(&ar, rf.items[0].description) catch @panic("rss html boundary");
    ck(docHasText(rdoc, "Hello & ") and docHasStrong(rdoc, "bold"), "rss description parses via std_html");

    if (g_fail == 0) {
        std.io.write("rss markup ok\n");
    } else {
        std.io.write("rss markup FAIL\n");
    }
}
