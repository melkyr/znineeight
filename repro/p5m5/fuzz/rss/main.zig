// p5m5_fuzz rss — 10000-seed deterministic malformed/randomized RSS/Atom fuzz
// under -fsafe (P5M5 S10 G4/R16). Locally authored LCG corpus; parse errors
// are expected and caught. Pass = no trap/crash, exit 0.
const std = @import("std");
const rss = @import("std_rss.zig");
const file = @import("std_file.zig");

var g_src: [1024]u8 = undefined;
var g_arena_buf: [262144]u8 = undefined;
var g_rng: u32 = 0x52535318;
var g_seed_buf: [4096]u8 = undefined;
var g_seed_arena_buf: [16384]u8 = undefined;
var g_seed_len: usize = 0;

fn nextRand() u32 {
    g_rng = g_rng *% 1664525 +% 1013904223;
    return g_rng;
}

fn loadSeeds() void {
    var ar = std.arena.init(g_seed_arena_buf[0..]);
    const data = file.readAll(&ar, "repro/p5m5/fuzz/rss/seeds.list") catch return;
    var i: usize = 0;
    while (i < data.len and i < g_seed_buf.len) : (i += 1) g_seed_buf[i] = data[i];
    g_seed_len = i;
}

fn prefixFor(k: u32) []const u8 {
    const i = k % 8;
    if (i == 0) return "<rss version=\"2.0\"><channel>";
    if (i == 1) return "<feed xmlns=\"http://www.w3.org/2005/Atom\">";
    if (i == 2) return "<rss><channel><item><title>";
    if (i == 3) return "<feed><entry><content type=\"xhtml\"><div>";
    if (i == 4) return "<?xml version=\"1.0\"?><rss><channel>";
    if (i == 5) return "<rss><channel><item><description>&lt;p&gt;";
    if (i == 6) return "<feed xmlns=\"http://www.w3.org/2005/Atom\"><entry><link href=\"";
    return "<rss><channel><item><pubDate>";
}

fn buildCase(case_id: u32) []const u8 {
    var len: usize = 0;
    const mode = nextRand() % 4;
    if (mode == 3 and g_seed_len > 0) {
        const start: usize = @intCast(usize, nextRand() % @intCast(u32, g_seed_len));
        var n: usize = @intCast(usize, nextRand() % 120 + 1);
        var i: usize = 0;
        while (i < n and start + i < g_seed_len and len < g_src.len) : (i += 1) {
            g_src[len] = g_seed_buf[start + i];
            len += 1;
        }
        return g_src[0..len];
    }
    if (mode == 0) {
        const n: usize = @intCast(usize, nextRand() % 300);
        var i: usize = 0;
        while (i < n) : (i += 1) {
            g_src[len] = @intCast(u8, nextRand() & 255);
            len += 1;
        }
        return g_src[0..len];
    }
    const pre = prefixFor(case_id + (nextRand() % 8));
    var i: usize = 0;
    while (i < pre.len and len < g_src.len) : (i += 1) {
        g_src[len] = pre[i];
        len += 1;
    }
    var alpha: []const u8 = "<>/!?=\\\"'&;[]-#0123456789abcXYZ: \t\n\r";
    const n: usize = @intCast(usize, nextRand() % 240);
    i = 0;
    while (i < n and len < g_src.len) : (i += 1) {
        const ai: usize = @intCast(usize, nextRand() % @intCast(u32, alpha.len));
        g_src[len] = alpha[ai];
        len += 1;
    }
    return g_src[0..len];
}

pub fn main() void {
    loadSeeds();
    var case_id: u32 = 0;
    while (case_id < 10000) : (case_id += 1) {
        const src = buildCase(case_id);
        var ar = std.arena.init(g_arena_buf[0..]);
        _ = rss.parse(&ar, src) catch {};
    }
    std.io.write("FUZZ rss seeds=10000 ok\n");
}
