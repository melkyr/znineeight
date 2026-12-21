// stdlib_present_contract_xmod — std_present shared presenter contract.
//
// Covers presenter enum/name stability, caps/info/stats field contracts and
// reset, fallback selection chains over the documented mask bits
// (1=memory, 2=gdi, 4=glyph, 8=d3d7), glyph-cache constants and deterministic
// palette-key slot math for ASCII 32..126 and palette 0..15, plus CellSink
// callback signatures/callability against std_cell.Surface.
//
// GREEN: deterministic stdout `present contract ok\n` (RUNRC=0).
const std = @import("std");
const std_cell = @import("std_cell.zig");
const std_present = @import("std_present.zig");

var g_front: [8]std_cell.Cell = undefined;
var g_back: [8]std_cell.Cell = undefined;

const SinkCtx = struct {
    scroll_n: u32,
    present_n: u32,
    last_dy: i32,
};

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn strEq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn kindEq(a: std_present.PresenterKind, b: std_present.PresenterKind) bool {
    return @enumToInt(a) == @enumToInt(b);
}

fn sinkScroll(ctx_arg: *void, surface: *std_cell.Surface, x: i32, y: i32, w: i32, h: i32, dy: i32) bool {
    var ctx: *SinkCtx = @ptrCast(*SinkCtx, ctx_arg);
    ctx.scroll_n += 1;
    ctx.last_dy = dy;
    return surface.cols == 2 and surface.rows == 2 and x == 0 and y == 0 and w == 2 and h == 2;
}

fn sinkPresent(ctx_arg: *void, surface: *std_cell.Surface) bool {
    var ctx: *SinkCtx = @ptrCast(*SinkCtx, ctx_arg);
    ctx.present_n += 1;
    return surface.cols == 2 and surface.rows == 2 and surface.back.len == 4;
}

pub fn main() void {
    ck(std_present.GLYPH_CACHE_SLOTS == 8192, "glyph slots constant");
    ck(std_present.GLYPH_ENTRY_BYTES == 256, "glyph entry bytes constant");
    ck(std_present.GLYPH_CACHE_BYTES == 2097152, "glyph cache bytes constant");
    ck(std_present.GLYPH_CACHE_BYTES ==
        std_present.GLYPH_CACHE_SLOTS * std_present.GLYPH_ENTRY_BYTES, "glyph cache product");

    ck(@enumToInt(std_present.PresenterKind.memory) == 0, "enum memory value");
    ck(@enumToInt(std_present.PresenterKind.glyph) == 1, "enum glyph value");
    ck(@enumToInt(std_present.PresenterKind.gdi) == 2, "enum gdi value");
    ck(@enumToInt(std_present.PresenterKind.d3d7) == 3, "enum d3d7 value");

    const name_mem: []const u8 = std_present.presenterName(.memory);
    const name_glyph: []const u8 = std_present.presenterName(.glyph);
    const name_gdi: []const u8 = std_present.presenterName(.gdi);
    const name_d3d7: []const u8 = std_present.presenterName(.d3d7);
    ck(strEq(name_mem, "memory"), "name memory");
    ck(strEq(name_glyph, "glyph"), "name glyph");
    ck(strEq(name_gdi, "gdi"), "name gdi");
    ck(strEq(name_d3d7, "d3d7"), "name d3d7");

    const caps = std_present.PresenterCaps{
        .hardware_scroll = false,
        .hardware_scale = true,
        .glyph_cache = true,
    };
    const info = std_present.PresenterInfo{
        .kind = .glyph,
        .caps = caps,
        .name = name_glyph,
    };
    ck(kindEq(info.kind, .glyph), "info kind");
    ck(!info.caps.hardware_scroll and info.caps.hardware_scale and info.caps.glyph_cache, "info caps");
    ck(strEq(info.name, "glyph"), "info name");

    var stats: std_present.PresenterStats = undefined;
    stats.presents = 1;
    stats.clean_skips = 2;
    stats.forced_presents = 3;
    stats.changed_cells = 4;
    stats.cell_runs = 5;
    stats.glyph_blits = 6;
    stats.glyph_cache_hits = 7;
    stats.glyph_cache_misses = 8;
    stats.fill_calls = 9;
    stats.scroll_calls = 10;
    stats.scroll_ok = 11;
    stats.pixel_rects = 12;
    stats.present_ticks = 4294967297;
    ck(stats.presents == 1 and stats.clean_skips == 2 and stats.forced_presents == 3, "stats counters 0");
    ck(stats.changed_cells == 4 and stats.cell_runs == 5 and stats.glyph_blits == 6, "stats counters 1");
    ck(stats.glyph_cache_hits == 7 and stats.glyph_cache_misses == 8, "stats cache counters");
    ck(stats.fill_calls == 9 and stats.scroll_calls == 10 and stats.scroll_ok == 11, "stats paint/scroll counters");
    ck(stats.pixel_rects == 12 and stats.present_ticks == 4294967297, "stats pixel/ticks");
    std_present.PresenterStatsReset(&stats);
    ck(stats.presents == 0 and stats.clean_skips == 0 and stats.forced_presents == 0, "reset counters 0");
    ck(stats.changed_cells == 0 and stats.cell_runs == 0 and stats.glyph_blits == 0, "reset counters 1");
    ck(stats.glyph_cache_hits == 0 and stats.glyph_cache_misses == 0, "reset cache counters");
    ck(stats.fill_calls == 0 and stats.scroll_calls == 0 and stats.scroll_ok == 0, "reset paint/scroll counters");
    ck(stats.pixel_rects == 0 and stats.present_ticks == 0, "reset pixel/ticks");

    ck(kindEq(std_present.choosePresenter(.memory, 0), .memory), "memory preferred always memory");
    ck(kindEq(std_present.choosePresenter(.memory, 15), .memory), "memory mask ignored");
    ck(kindEq(std_present.choosePresenter(.gdi, 2), .gdi), "gdi available");
    ck(kindEq(std_present.choosePresenter(.gdi, 15), .gdi), "gdi preferred over others");
    ck(kindEq(std_present.choosePresenter(.gdi, 1), .memory), "gdi fallback memory");
    ck(kindEq(std_present.choosePresenter(.gdi, 4), .memory), "gdi no upgrade to glyph");
    ck(kindEq(std_present.choosePresenter(.gdi, 0), .memory), "gdi empty mask memory");
    ck(kindEq(std_present.choosePresenter(.glyph, 4), .glyph), "glyph available");
    ck(kindEq(std_present.choosePresenter(.glyph, 6), .glyph), "glyph preferred over gdi");
    ck(kindEq(std_present.choosePresenter(.glyph, 15), .glyph), "glyph preferred over all");
    ck(kindEq(std_present.choosePresenter(.glyph, 2), .gdi), "glyph fallback gdi");
    ck(kindEq(std_present.choosePresenter(.glyph, 3), .gdi), "glyph fallback gdi over memory");
    ck(kindEq(std_present.choosePresenter(.glyph, 1), .memory), "glyph fallback memory");
    ck(kindEq(std_present.choosePresenter(.glyph, 8), .memory), "glyph no upgrade to d3d7");
    ck(kindEq(std_present.choosePresenter(.glyph, 0), .memory), "glyph empty mask memory");
    ck(kindEq(std_present.choosePresenter(.d3d7, 8), .d3d7), "d3d7 available");
    ck(kindEq(std_present.choosePresenter(.d3d7, 12), .d3d7), "d3d7 preferred over glyph");
    ck(kindEq(std_present.choosePresenter(.d3d7, 15), .d3d7), "d3d7 preferred over all");
    ck(kindEq(std_present.choosePresenter(.d3d7, 4), .glyph), "d3d7 fallback glyph");
    ck(kindEq(std_present.choosePresenter(.d3d7, 6), .glyph), "d3d7 fallback glyph over gdi");
    ck(kindEq(std_present.choosePresenter(.d3d7, 2), .gdi), "d3d7 fallback gdi");
    ck(kindEq(std_present.choosePresenter(.d3d7, 1), .memory), "d3d7 fallback memory");
    ck(kindEq(std_present.choosePresenter(.d3d7, 0), .memory), "d3d7 empty mask memory");

    ck(std_present.glyphSlot(' ', 0, 0) == 0, "glyph slot zero key");
    ck(std_present.glyphSlot('A', 15, 0) == 3926, "glyph slot A 15 0");
    ck(std_present.glyphSlot('~', 15, 15) == 7934, "glyph slot tilde 15 15");
    ck(std_present.glyphSlot('?', 1, 2) == 6900, "glyph slot question 1 2");
    ck(std_present.glyphSlot('A', 1, 2) != std_present.glyphSlot('A', 2, 1), "glyph slot swaps fg/bg");
    ck(std_present.glyphSlot('A', 1, 2) != std_present.glyphSlot('B', 1, 2), "glyph slot char key");
    ck(std_present.glyphSlot('A', 1, 2) == std_present.glyphSlot('A', 1, 2), "glyph slot deterministic");
    ck(std_present.glyphSlot(0, 1, 2) == 6900, "glyph slot low ch normalizes");
    ck(std_present.glyphSlot(31, 1, 2) == 6900, "glyph slot ch 31 normalizes");
    ck(std_present.glyphSlot(127, 1, 2) == 6900, "glyph slot ch 127 normalizes");
    ck(std_present.glyphSlot(255, 1, 2) == 6900, "glyph slot high ch normalizes");
    ck(std_present.glyphSlot('A', 17, 2) == std_present.glyphSlot('A', 1, 2), "glyph slot fg masks low nibble");
    ck(std_present.glyphSlot('A', 1, 18) == std_present.glyphSlot('A', 1, 2), "glyph slot bg masks low nibble");
    ck(std_present.glyphSlot('A', 255, 255) == std_present.glyphSlot('A', 15, 15), "glyph slot palette high mask");

    var ch: u16 = 32;
    while (ch <= 126) : (ch += 1) {
        var fg: u8 = 0;
        while (fg < 16) : (fg += 1) {
            var bg: u8 = 0;
            while (bg < 16) : (bg += 1) {
                const slot = std_present.glyphSlot(@intCast(u8, ch), fg, bg);
                ck(slot < std_present.GLYPH_CACHE_SLOTS, "glyph slot range");
                ck(slot == std_present.glyphSlot(@intCast(u8, ch), fg, bg), "glyph slot stable");
            }
        }
    }

    var surface: std_cell.Surface = undefined;
    ck(std_cell.surfaceInit(&surface, g_front[0..], g_back[0..], 2, 2), "surface init");
    var ctx = SinkCtx{ .scroll_n = 0, .present_n = 0, .last_dy = 0 };
    const sink = std_present.CellSink{
        .ctx = @ptrCast(*void, &ctx),
        .scroll_fn = sinkScroll,
        .present_fn = sinkPresent,
    };
    ck(sink.scroll_fn(sink.ctx, &surface, 0, 0, 2, 2, 1), "sink scroll callable");
    ck(ctx.scroll_n == 1 and ctx.last_dy == 1, "sink scroll ctx");
    ck(sink.present_fn(sink.ctx, &surface), "sink present callable");
    ck(ctx.present_n == 1, "sink present ctx");

    std.io.write("present contract ok\n");
}
