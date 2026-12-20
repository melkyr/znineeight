// p5m5_perf flow — 50 KB chapter layout/paginate metrics (G4/R16).
//
// Thresholds: layout <= 60 ms; resident arena+GPA high-water <= 200 KB.
// Timing uses std.time.highRes()/highResFreq().
const std = @import("std");
const time = @import("std_time.zig");
const flow = @import("std_flow.zig");

var g_text: [51200]u8 = undefined;
var g_spans: [512]flow.Span = undefined;
var g_blocks: [512]flow.Block = undefined;
var g_empty_links: [0]flow.Link = undefined;
var g_arena_buf: [262144]u8 = undefined;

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

fn buildDoc() flow.Doc {
    var bi: usize = 0;
    while (bi < 512) : (bi += 1) {
        var j: usize = 0;
        while (j < 100) : (j += 1) {
            const k = j % 10;
            if (k == 4) {
                g_text[bi * 100 + j] = ' ';
            } else {
                g_text[bi * 100 + j] = @intCast(u8, 97 + @intCast(u32, k));
            }
        }
        g_spans[bi] = flow.Span{
            .text = g_text[bi * 100 .. bi * 100 + 100],
            .style = .normal,
            .link_idx = flow.NO_LINK,
        };
        g_blocks[bi] = flow.Block{ .kind = .para, .spans = g_spans[bi .. bi + 1], .indent = 0, .ordinal = 0 };
    }
    return flow.Doc{ .blocks = g_blocks[0..], .links = g_empty_links[0..] };
}

pub fn main() void {
    const doc = buildDoc();
    var max_used: usize = 0;
    var max_ticks: u64 = 0;
    var pass_time = true;

    var ar = std.arena.init(g_arena_buf[0..]);
    var t0 = time.highRes();
    const lines1 = flow.layout(doc, 76, &ar) catch @panic("layout 76");
    const pages1 = flow.paginate(lines1, 24, &ar) catch @panic("paginate 24");
    var t1 = time.highRes();
    var freq = time.highResFreq();
    if (lines1.len == 0 or pages1.len == 0) @panic("empty layout");
    if (ar.used > max_used) max_used = ar.used;
    if (t1 >= t0) {
        const d = t1 - t0;
        if (d > max_ticks) max_ticks = d;
        if (d * 1000 > 60 * freq) pass_time = false;
    }

    ar = std.arena.init(g_arena_buf[0..]);
    var t2 = time.highRes();
    const lines2 = flow.layout(doc, 40, &ar) catch @panic("layout 40");
    const pages2 = flow.paginate(lines2, 20, &ar) catch @panic("paginate 20");
    var t3 = time.highRes();
    freq = time.highResFreq();
    if (lines2.len == 0 or pages2.len == 0) @panic("empty layout2");
    if (ar.used > max_used) max_used = ar.used;
    if (t3 >= t2) {
        const d = t3 - t2;
        if (d > max_ticks) max_ticks = d;
        if (d * 1000 > 60 * freq) pass_time = false;
    }

    if (freq == 0) @panic("freq");
    var ms: u64 = (max_ticks * 1000 + freq - 1) / freq;
    if (ms == 0) ms = 1;
    const pass_mem = max_used <= 204800;

    std.io.write("METRIC flow_layout_ms value=");
    writeUnsigned(ms);
    std.io.write(" unit=ms threshold=60 ");
    if (pass_time) {
        std.io.write("PASS\n");
    } else {
        std.io.write("FAIL\n");
    }
    std.io.write("METRIC flow_resident_bytes value=");
    writeUnsigned(@intCast(u64, max_used));
    std.io.write(" unit=bytes threshold=204800 ");
    if (pass_mem) {
        std.io.write("PASS\n");
    } else {
        std.io.write("FAIL\n");
    }
    if (!pass_time or !pass_mem) std.os.exit(1);
}
