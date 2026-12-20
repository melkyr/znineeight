// stdlib_rss_rss_xmod — STDLIB std_rss RSS 2.0 field/model fixture.
//
// Locally authored. Covers channel title/link/description and item
// title/link/guid/description/pubDate, XML entity decoding once, escaped HTML
// and CDATA markup retained verbatim, defaults for missing/empty elements,
// self-closing item, ignored comments/PIs, prefix-invariant rss root, and an
// empty channel. Expected stdout `rss rss ok\n`, rc 0.
const std = @import("std");
const rss = @import("std_rss.zig");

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

fn parseOrPanic(ar: *std.arena.Arena, src: []const u8) rss.Feed {
    return rss.parse(ar, src) catch @panic("rss parse failed");
}

var g_doc: [8192]u8 = undefined;
var g_len: usize = 0;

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

pub fn main() void {
    ck(@sizeOf(rss.FeedItem) == 48, "FeedItem is 48 bytes");

    var ar = std.arena.init(g_arena_buf[0..]);
    resetDoc();
    put("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<rss version=\"2.0\"><channel>\n<title>Feed &amp; Title</title>\n");
    put("<link>https://example.com/feed</link>\n<description>Channel &lt;b&gt;desc&lt;/b&gt;</description>\n<item>\n");
    put("<title>Item &lt;One&gt;</title>\n<link>https://example.com/1</link>\n<guid isPermaLink=\"false\">guid-1</guid>\n");
    put("<description>&lt;p&gt;Hello &amp;amp; bye&lt;/p&gt;</description>\n<pubDate>Sun, 06 Nov 1994 08:49:37 GMT</pubDate>\n");
    put("<!-- skip --><?skip me?>\n</item>\n<item>\n<title>Second</title>\n<link>https://example.com/2</link>\n");
    put("<description><![CDATA[<p>CDATA <b>markup</b></p>]]></description>\n</item>\n");
    put("<item>\n<description></description>\n</item>\n<item/>\n</channel></rss>");
    const f = parseOrPanic(&ar, g_doc[0..g_len]);
    ck(f.format == .rss2, "format rss2");
    ck(eq(f.title, "Feed & Title"), "feed title entity");
    ck(eq(f.link, "https://example.com/feed"), "feed link");
    ck(eq(f.description, "Channel <b>desc</b>"), "feed description decoded once");
    ck(f.items.len == 4, "item count");
    ck(eq(f.items[0].title, "Item <One>"), "item title");
    ck(eq(f.items[0].link, "https://example.com/1"), "item link");
    ck(eq(f.items[0].guid, "guid-1"), "item guid");
    ck(eq(f.items[0].description, "<p>Hello &amp; bye</p>"), "item escaped markup decoded once");
    ck(eq(f.items[0].published_raw, "Sun, 06 Nov 1994 08:49:37 GMT"), "item pubDate raw");
    ck(f.items[0].published_unix == 784111777, "item pubDate unix");
    ck(eq(f.items[1].title, "Second"), "item1 title");
    ck(eq(f.items[1].link, "https://example.com/2"), "item1 link");
    ck(eq(f.items[1].guid, ""), "item1 guid default");
    ck(eq(f.items[1].description, "<p>CDATA <b>markup</b></p>"), "item1 cdata markup");
    ck(eq(f.items[1].published_raw, ""), "item1 pubDate default raw");
    ck(f.items[1].published_unix == -1, "item1 pubDate default unix");
    ck(eq(f.items[2].title, ""), "item2 title default");
    ck(eq(f.items[2].link, ""), "item2 link default");
    ck(eq(f.items[2].guid, ""), "item2 guid default");
    ck(eq(f.items[2].description, ""), "item2 empty description");
    ck(eq(f.items[2].published_raw, ""), "item2 pub raw default");
    ck(f.items[2].published_unix == -1, "item2 pub unix default");
    ck(eq(f.items[3].title, ""), "item3 self-close title");
    ck(eq(f.items[3].guid, ""), "item3 self-close guid");
    ck(f.items[3].published_unix == -1, "item3 self-close unix");

    // Prefix-invariant root/field local-name matching.
    ar = std.arena.init(g_arena_buf[0..]);
    resetDoc();
    put("<r:rss xmlns:r=\"urn:rss\"><r:channel><r:title>P</r:title><r:item><r:title>T</r:title><r:link>L</r:link></r:item></r:channel></r:rss>");
    const fp = parseOrPanic(&ar, g_doc[0..g_len]);
    ck(fp.format == .rss2 and eq(fp.title, "P"), "prefixed rss metadata");
    ck(fp.items.len == 1 and eq(fp.items[0].title, "T") and eq(fp.items[0].link, "L"), "prefixed rss item");

    // Empty channel: supported root with defaults.
    ar = std.arena.init(g_arena_buf[0..]);
    const fe = parseOrPanic(&ar, "<rss version=\"2.0\"><channel/></rss>");
    ck(fe.format == .rss2 and fe.items.len == 0, "empty channel format/items");
    ck(eq(fe.title, "") and eq(fe.link, "") and eq(fe.description, ""), "empty channel meta defaults");

    if (g_fail == 0) {
        std.io.write("rss rss ok\n");
    } else {
        std.io.write("rss rss FAIL\n");
    }
}
