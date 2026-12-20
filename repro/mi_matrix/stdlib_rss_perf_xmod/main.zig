// stdlib_rss_perf_xmod — STDLIB std_rss 100-item <=60 ms / resident gate.
//
// Locally authored. Builds a 100-item RSS feed (title/link/guid/description/
// pubDate per item), parses with a warm-up then timed run using
// std.time.highRes()/highResFreq(), asserts <=60 ms and arena.used <=64 KiB.
// Timing is not printed; stdout is fixed. Expected stdout `rss perf ok\n`,
// rc 0.
const std = @import("std");
const time = @import("std_time.zig");
const rss = @import("std_rss.zig");

var g_arena_buf: [131072]u8 = undefined;
var g_doc: [131072]u8 = undefined;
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

fn rep(ch: u8, n: usize) void {
    var i: usize = 0;
    while (i < n) : (i += 1) {
        g_doc[g_len] = ch;
        g_len += 1;
    }
}

fn putNum(v: usize) void {
    var buf: [12]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        g_doc[g_len] = '0';
        g_len += 1;
        return;
    }
    while (x > 0) {
        buf[n] = '0' + @intCast(u8, x % 10);
        n += 1;
        x = x / 10;
    }
    while (n > 0) {
        n -= 1;
        g_doc[g_len] = buf[n];
        g_len += 1;
    }
}

fn buildDoc() void {
    g_len = 0;
    put("<rss version=\"2.0\"><channel><title>Perf Feed</title><link>https://example.com/</link><description>Perf</description>");
    var i: usize = 0;
    while (i < 100) : (i += 1) {
        put("<item><title>Item ");
        putNum(i);
        put("</title><link>https://example.com/item/");
        putNum(i);
        put("</link><guid>guid-");
        putNum(i);
        put("</guid><description>&lt;p&gt;");
        rep('x', 200);
        put("&lt;/p&gt;</description><pubDate>Sun, 06 Nov 1994 08:49:37 GMT</pubDate></item>");
    }
    put("</channel></rss>");
}

pub fn main() void {
    buildDoc();

    // Warm-up parse.
    const off = alignedOffset(g_arena_buf[0..]);
    var warm = std.arena.init(g_arena_buf[off..g_arena_buf.len]);
    const wf = rss.parse(&warm, g_doc[0..g_len]) catch @panic("warm parse");
    ck(wf.items.len == 100, "warm 100 items");

    // Timed parse.
    var ar = std.arena.init(g_arena_buf[off..g_arena_buf.len]);
    var t0 = time.highRes();
    const f = rss.parse(&ar, g_doc[0..g_len]) catch @panic("timed parse");
    var t1 = time.highRes();
    const freq = time.highResFreq();
    ck(f.format == .rss2 and f.items.len == 100, "timed feed shape");
    ck(eq(f.title, "Perf Feed"), "timed feed title");
    ck(eq(f.items[0].title, "Item 0") and eq(f.items[0].link, "https://example.com/item/0"), "timed first item");
    ck(eq(f.items[99].title, "Item 99") and eq(f.items[99].guid, "guid-99"), "timed last item");
    ck(f.items[0].published_unix == 784111777, "timed date");
    ck(f.items[0].description.len == 207 and eq(f.items[0].description, "<p>xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx</p>"), "timed description");
    ck(ar.used <= 65536, "100-item resident <=64 KiB");
    ck(freq > 0, "freq positive");
    if (t1 > t0) {
        const lhs: u64 = (t1 - t0) * @intCast(u64, 1000);
        const rhs: u64 = @intCast(u64, 60) * freq;
        ck(lhs <= rhs, "100 items <=60 ms");
    }

    if (g_fail == 0) {
        std.io.write("rss perf ok\n");
    } else {
        std.io.write("rss perf FAIL\n");
    }
}
