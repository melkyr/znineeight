// stdlib_rss_stream_xmod — STDLIB std_rss chunked streaming/materialization.
//
// Locally authored. Feeds one RSS document in 1/2/3/7/64-byte chunks across
// tag and entity boundaries, checks incremental materialization during feed
// and allocation-free finish sealing, fixed parser size, and feed-after-finish
// terminal behavior. Expected stdout `rss stream ok\n`, rc 0.
const std = @import("std");
const rss = @import("std_rss.zig");

var g_arena_buf: [131072]u8 = undefined;
var g_doc: [4096]u8 = undefined;
var g_len: usize = 0;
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

fn alignedOffset(buf: []u8) usize {
    const base: usize = @ptrToInt(buf.ptr);
    const mod = base % 8;
    if (mod == 0) return 0;
    return 8 - mod;
}

fn put(s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        g_doc[g_len] = s[i];
        g_len += 1;
    }
}

fn buildDoc() void {
    g_len = 0;
    put("<rss version=\"2.0\"><channel><title>Stream &amp; Feed</title><link>https://example.com/s</link><description>Desc</description><item><title>One</title><link>https://example.com/1</link><guid>g1</guid><description>&lt;p&gt;Hello&lt;/p&gt;</description><pubDate>Sun, 06 Nov 1994 08:49:37 GMT</pubDate></item><item><title>Two</title><link>https://example.com/2</link><description><![CDATA[<b>Bold</b> &amp; text]]></description></item></channel></rss>");
}

fn checkFeed(f: rss.Feed) void {
    ck(f.format == .rss2, "chunked format");
    ck(eq(f.title, "Stream & Feed"), "chunked title");
    ck(eq(f.link, "https://example.com/s"), "chunked link");
    ck(eq(f.description, "Desc"), "chunked desc");
    ck(f.items.len == 2, "chunked items");
    ck(eq(f.items[0].title, "One") and eq(f.items[0].link, "https://example.com/1"), "chunked item0 links");
    ck(eq(f.items[0].guid, "g1") and eq(f.items[0].description, "<p>Hello</p>"), "chunked item0 guid/desc");
    ck(f.items[0].published_unix == 784111777, "chunked item0 date");
    ck(eq(f.items[1].title, "Two") and eq(f.items[1].description, "<b>Bold</b> &amp; text"), "chunked item1 fields");
}

fn checkChunked(chunk: usize) void {
    const off = alignedOffset(g_arena_buf[0..]);
    var ar = std.arena.init(g_arena_buf[off..g_arena_buf.len]);
    var p = rss.init(&ar) catch @panic("chunk init");
    rss.feed(&p, "") catch @panic("empty chunk feed");
    var pos: usize = 0;
    while (pos < g_len) {
        var end = pos + chunk;
        if (end > g_len) end = g_len;
        rss.feed(&p, g_doc[pos..end]) catch @panic("chunk feed");
        pos = end;
    }
    const f = rss.finish(&p) catch @panic("chunk finish");
    checkFeed(f);
}

pub fn main() void {
    buildDoc();
    ck(@sizeOf(rss.FeedParser) <= 32768, "parser fixed storage <=32 KiB");
    checkChunked(1);
    checkChunked(2);
    checkChunked(3);
    checkChunked(7);
    checkChunked(64);

    // Incremental materialization during feed; finish seals without allocating.
    const off = alignedOffset(g_arena_buf[0..]);
    var ar = std.arena.init(g_arena_buf[off..g_arena_buf.len]);
    var p = rss.init(&ar) catch @panic("inc init");
    ck(ar.used == 24576, "init allocation size");
    rss.feed(&p, g_doc[0..g_len]) catch @panic("inc feed");
    ck(p.count == 2 and p.kind == 1 and !p.finished, "feed materialized state");
    ck(eq(p.meta.title, "Stream & Feed") and p.meta.title.len > 0, "meta title materialized during feed");
    ck(ar.used > 24576, "field materialization allocated during feed");
    const used_before = ar.used;
    const f = rss.finish(&p) catch @panic("inc finish");
    ck(ar.used == used_before, "finish sealing no allocation");
    ck(p.finished and f.items.len == 2 and p.meta.items.len == 2, "finish sealed items");
    ck(f.format == .rss2, "finish sealed rss2");
    const used_after = ar.used;
    var got = false;
    rss.feed(&p, "<rss/>") catch |e| {
        if (e == error.Malformed) got = true;
    };
    ck(got, "feed after finish malformed");
    ck(ar.used == used_after and p.count == 2 and p.items.len == 512, "feed after finish consumes nothing");
    checkFeed(f);

    if (g_fail == 0) {
        std.io.write("rss stream ok\n");
    } else {
        std.io.write("rss stream FAIL\n");
    }
}
