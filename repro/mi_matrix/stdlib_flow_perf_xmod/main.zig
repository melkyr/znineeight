// stdlib_flow_perf_xmod — std_flow 50 KB chapter layout/paginate budget gate.
//
// Builds a ~50 KB chapter (512 paragraph blocks x 100 bytes), lays it out at
// measure 76, paginates rows=24, then resets the arena and re-lays at measure
// 60 / rows=20. Each layout+paginate must finish in <=60 ms via
// std.time.highRes()/highResFreq(), and resident arena high-water must stay
// <=200 KB. Timing is asserted internally (not printed), so stdout is fixed.
//
// GREEN: deterministic stdout `flow perf ok\n` (RUNRC=0).
const std = @import("std");
const time = @import("std_time.zig");
const flow = @import("std_flow.zig");

var g_text: [51200]u8 = undefined;
var g_spans: [512]flow.Span = undefined;
var g_blocks: [512]flow.Block = undefined;
var g_empty_links: [0]flow.Link = undefined;
var g_arena_buf: [262144]u8 = undefined;
var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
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

    var ar = std.arena.init(g_arena_buf[0..]);
    var t0 = time.highRes();
    const lines1 = flow.layout(doc, 76, &ar) catch |e| {
        @panic("layout 76 failed");
    };
    const pages1 = flow.paginate(lines1, 24, &ar) catch |e| {
        @panic("paginate 24 failed");
    };
    var t1 = time.highRes();
    var freq = time.highResFreq();
    ck(lines1.len > 900 and lines1.len < 16384, "layout 76 line count");
    ck(pages1.len > 10, "paginate 24 page count");
    ck(ar.used <= 204800, "resident layout memory <=200 KiB");
    if (t1 > t0) {
        ck((t1 - t0) * 1000 <= 60 * freq, "layout+paginate <=60 ms");
    } else {
        ck(freq > 0, "freq positive");
    }

    // Repaginate at a narrower measure after resetting the arena.
    ar = std.arena.init(g_arena_buf[0..]);
    var t2 = time.highRes();
    const lines2 = flow.layout(doc, 40, &ar) catch |e| {
        @panic("layout 40 failed");
    };
    const pages2 = flow.paginate(lines2, 20, &ar) catch |e| {
        @panic("paginate 20 failed");
    };
    var t3 = time.highRes();
    freq = time.highResFreq();
    ck(lines2.len > lines1.len, "narrow measure yields more lines");
    ck(pages2.len > 10, "repaginate 20 page count");
    ck(ar.used <= 204800, "repaginate resident memory <=200 KiB");
    if (t3 > t2) {
        ck((t3 - t2) * 1000 <= 60 * freq, "repaginate <=60 ms");
    } else {
        ck(freq > 0, "freq positive second");
    }

    if (g_fail == 0) {
        std.io.write("flow perf ok\n");
    } else {
        std.io.write("flow perf FAIL\n");
    }
}
