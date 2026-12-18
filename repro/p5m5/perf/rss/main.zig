// p5m5_perf rss — 100-item parser metrics (G4/R16).
//
// Thresholds: <= 60 ms; resident arena+GPA high-water <= 64 KiB.
// Timing uses std.time.highRes()/highResFreq().
const std = @import("std");
const time = @import("std_time.zig");
const rss = @import("std_rss.zig");

var g_arena_buf: [131072]u8 = undefined;
var g_doc: [131072]u8 = undefined;
var g_len: usize = 0;

fn writeUnsigned(v: u64) void {
    if (v == 0) {
        std.io.writeByte('0');
        return;
    }
    var buf: [20]u8 = undefined;
    var n: usize = 0;
    var x = v;
    while (x > 0) {
        buf[n] = '0' + @intCast(u8, x % 10);
        n += 1;
        x = x / 10;
    }
    while (n > 0) {
        n -= 1;
        std.io.writeByte(buf[n]);
    }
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
    const off = alignedOffset(g_arena_buf[0..]);
    var warm = std.arena.init(g_arena_buf[off..g_arena_buf.len]);
    const wf = rss.parse(&warm, g_doc[0..g_len]) catch @panic("warm parse");
    if (wf.items.len != 100) @panic("warm items");

    var ar = std.arena.init(g_arena_buf[off..g_arena_buf.len]);
    var t0 = time.highRes();
    const f = rss.parse(&ar, g_doc[0..g_len]) catch @panic("timed parse");
    var t1 = time.highRes();
    var freq = time.highResFreq();
    if (f.items.len != 100) @panic("items");
    if (freq == 0) @panic("freq");
    var elapsed: u64 = t1 - t0;
    var ms: u64 = (elapsed * 1000 + freq - 1) / freq;
    if (ms == 0) ms = 1;
    const pass_time = elapsed * 1000 <= 60 * freq;
    const used: u64 = @intCast(u64, ar.used);
    const pass_mem = ar.used <= 65536;

    std.io.write("METRIC rss_parse_ms value=");
    writeUnsigned(ms);
    std.io.write(" unit=ms threshold=60 ");
    if (pass_time) {
        std.io.write("PASS\n");
    } else {
        std.io.write("FAIL\n");
    }
    std.io.write("METRIC rss_resident_bytes value=");
    writeUnsigned(used);
    std.io.write(" unit=bytes threshold=65536 ");
    if (pass_mem) {
        std.io.write("PASS\n");
    } else {
        std.io.write("FAIL\n");
    }
    if (!pass_time or !pass_mem) std.os.exit(1);
}
