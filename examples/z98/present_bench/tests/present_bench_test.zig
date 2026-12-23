// present_bench_test.zig — native pure gate for present_metrics schema v2,
// deterministic benchmark scenario models, and the D3D7 pixel host contract.
//
// Host-only: builds and runs on Linux with the normal target, asserting exact
// schema-v2 format/parse, malformed rejection, scenario name/order/expansion,
// deterministic model outcomes/hashes, non-vacuous active counts, zero presents
// for idle/mouse-move, D3D7 pixel presenter info/caps/filter/geometry, and the
// host-inert D3D7 pixel leaf API.

const std = @import("std");
const metrics = @import("../../common/present_metrics.zig");
const pxcore = @import("std_gfx_px_core.zig");
const present = @import("std_present.zig");
const d3d7 = @import("std_gfx_d3d7_pal.zig");
var g_fail: u32 = 0;
var g_cells: [1280]metrics.ModelCell = undefined;

fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) {
        std.io.write(" 1\n");
    } else {
        std.io.write(" 0\n");
        g_fail += 1;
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

fn copyBytes(dst: []u8, src: []const u8) usize {
    var i: usize = 0;
    while (i < src.len and i < dst.len) : (i += 1) dst[i] = src[i];
    return i;
}

fn findSub(hay: []const u8, needle: []const u8) ?usize {
    if (needle.len == 0) return 0;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len and hay[i + j] == needle[j]) : (j += 1) {}
        if (j == needle.len) return i;
    }
    return null;
}

// Replace the first occurrence of `find` in `src` with `repl`; test helper.
fn mutate(src: []const u8, find: []const u8, repl: []const u8, out: []u8) ?[]const u8 {
    const at = findSub(src, find) orelse return null;
    const tail = at + find.len;
    const new_len = at + repl.len + (src.len - tail);
    if (new_len > out.len) return null;
    var p: usize = 0;
    var i: usize = 0;
    while (i < at) : (i += 1) {
        out[p] = src[i];
        p += 1;
    }
    i = 0;
    while (i < repl.len) : (i += 1) {
        out[p] = repl[i];
        p += 1;
    }
    i = tail;
    while (i < src.len) : (i += 1) {
        out[p] = src[i];
        p += 1;
    }
    return out[0..p];
}

fn sampleEq(a: *const metrics.Sample, b: *const metrics.Sample) bool {
    return eq(a.mode, b.mode) and eq(a.scenario, b.scenario) and
        eq(a.app, b.app) and eq(a.hardware, b.hardware) and
        eq(a.presenter, b.presenter) and a.fallback == b.fallback and
        a.cells == b.cells and a.runs == b.runs and
        a.presents == b.presents and a.skips == b.skips and
        a.glyph_blits == b.glyph_blits and a.glyph_hits == b.glyph_hits and
        a.glyph_misses == b.glyph_misses and a.fills == b.fills and
        a.scroll_us == b.scroll_us and a.paint_us == b.paint_us and
        a.present_us == b.present_us and a.total_us == b.total_us and
        a.mem_bytes == b.mem_bytes;
}

fn baseSample() metrics.Sample {
    return metrics.Sample{
        .mode = "legacy",
        .scenario = "cell_typing",
        .app = "present_bench",
        .hardware = "host-test",
        .presenter = "memory",
        .fallback = false,
        .cells = 12,
        .runs = 3,
        .presents = 4,
        .skips = 5,
        .glyph_blits = 6,
        .glyph_hits = 7,
        .glyph_misses = 8,
        .fills = 9,
        .scroll_us = 10,
        .paint_us = 11,
        .present_us = 12,
        .total_us = 13,
        .mem_bytes = 14,
    };
}

const EXPECTED_BASE_LINE: []const u8 =
    "PRESENT_METRIC\tversion=2\tmode=legacy\tscenario=cell_typing\tapp=present_bench\thardware=host-test\tpresenter=memory\tfallback=0\tcells=12\truns=3\tpresents=4\tskips=5\tglyph_blits=6\tglyph_hits=7\tglyph_misses=8\tfills=9\tscroll_us=10\tpaint_us=11\tpresent_us=12\ttotal_us=13\tmem_bytes=14";

const EXPECTED_SHARED_LINE: []const u8 =
    "PRESENT_METRIC\tversion=2\tmode=shared\tscenario=cell_typing\tapp=present_bench\thardware=host-test\tpresenter=glyph\tfallback=0\tcells=12\truns=3\tpresents=4\tskips=5\tglyph_blits=6\tglyph_hits=7\tglyph_misses=8\tfills=9\tscroll_us=10\tpaint_us=11\tpresent_us=12\ttotal_us=13\tmem_bytes=14";

fn testFormatParse() void {
    var base_buf: [1024]u8 = undefined;
    var buf: [1024]u8 = undefined;
    const s = baseSample();
    const line = metrics.formatLine(&s, base_buf[0..]) orelse {
        ck("format_line", false);
        return;
    };
    ck("exact_v2_line", eq(line, EXPECTED_BASE_LINE));

    var p: metrics.Sample = undefined;
    ck("parse_roundtrip", metrics.parseLine(line, &p) and sampleEq(&s, &p));

    // Shared mode and 64-bit maxima are legal schema-v2 values.
    var big = baseSample();
    big.mode = "shared";
    big.scenario = "pixel_scale";
    big.presenter = "d3d7";
    big.fallback = true;
    big.cells = 4294967295;
    big.total_us = 18446744073709551615;
    big.mem_bytes = 18446744073709551615;
    const bline = metrics.formatLine(&big, buf[0..]) orelse {
        ck("format_big", false);
        return;
    };
    var bp: metrics.Sample = undefined;
    ck("parse_big_roundtrip", metrics.parseLine(bline, &bp) and sampleEq(&big, &bp));

    // Buffer-too-small and invalid sample fields must be refused.
    var tiny: [16]u8 = undefined;
    ck("format_tiny_null", metrics.formatLine(&s, tiny[0..]) == null);
    var bad = baseSample();
    bad.scenario = "all";
    ck("format_reject_all", metrics.formatLine(&bad, buf[0..]) == null);
    bad = baseSample();
    bad.mode = "fast";
    ck("format_reject_mode", metrics.formatLine(&bad, buf[0..]) == null);
    bad = baseSample();
    bad.presenter = "cpu";
    ck("format_reject_presenter", metrics.formatLine(&bad, buf[0..]) == null);
    bad = baseSample();
    bad.hardware = "has space";
    ck("format_reject_space", metrics.formatLine(&bad, buf[0..]) == null);
    bad = baseSample();
    bad.app = "";
    ck("format_reject_empty_app", metrics.formatLine(&bad, buf[0..]) == null);

    // Malformed line rejection.
    var mb: [1024]u8 = undefined;
    ck("reject_empty", !metrics.parseLine("", &p));
    ck("reject_short", !metrics.parseLine("PRESENT_METRIC\tversion=2", &p));
    if (mutate(line, "PRESENT_METRIC", "BAD_METRIC", mb[0..])) |m| {
        ck("reject_prefix", !metrics.parseLine(m, &p));
    } else {
        ck("reject_prefix", false);
    }
    if (mutate(line, "version=2", "version=1", mb[0..])) |m| {
        ck("reject_version", !metrics.parseLine(m, &p));
    } else {
        ck("reject_version", false);
    }
    if (mutate(line, "mode=legacy", "mode=fast", mb[0..])) |m| {
        ck("reject_mode", !metrics.parseLine(m, &p));
    } else {
        ck("reject_mode", false);
    }
    if (mutate(line, "scenario=cell_typing", "scenario=all", mb[0..])) |m| {
        ck("reject_scenario_all", !metrics.parseLine(m, &p));
    } else {
        ck("reject_scenario_all", false);
    }
    if (mutate(line, "scenario=cell_typing", "scenario=bogus", mb[0..])) |m| {
        ck("reject_scenario_bogus", !metrics.parseLine(m, &p));
    } else {
        ck("reject_scenario_bogus", false);
    }
    if (mutate(line, "presenter=memory", "presenter=cpu", mb[0..])) |m| {
        ck("reject_presenter", !metrics.parseLine(m, &p));
    } else {
        ck("reject_presenter", false);
    }
    if (mutate(line, "fallback=0", "fallback=2", mb[0..])) |m| {
        ck("reject_fallback", !metrics.parseLine(m, &p));
    } else {
        ck("reject_fallback", false);
    }
    if (mutate(line, "cells=12", "cells=01", mb[0..])) |m| {
        ck("reject_leading_zero", !metrics.parseLine(m, &p));
    } else {
        ck("reject_leading_zero", false);
    }
    if (mutate(line, "cells=12", "cells=x", mb[0..])) |m| {
        ck("reject_non_digit", !metrics.parseLine(m, &p));
    } else {
        ck("reject_non_digit", false);
    }
    if (mutate(line, "cells=12", "cells=4294967296", mb[0..])) |m| {
        ck("reject_u32_overflow", !metrics.parseLine(m, &p));
    } else {
        ck("reject_u32_overflow", false);
    }
    if (mutate(line, "mem_bytes=14", "mem_bytes=18446744073709551616", mb[0..])) |m| {
        ck("reject_u64_overflow", !metrics.parseLine(m, &p));
    } else {
        ck("reject_u64_overflow", false);
    }
    if (mutate(line, "mode=legacy\tscenario=cell_typing", "scenario=cell_typing\tmode=legacy", mb[0..])) |m| {
        ck("reject_order", !metrics.parseLine(m, &p));
    } else {
        ck("reject_order", false);
    }
    if (mutate(line, "mem_bytes=14", "", mb[0..])) |m| {
        ck("reject_missing_field", !metrics.parseLine(m, &p));
    } else {
        ck("reject_missing_field", false);
    }
    if (mutate(line, "hardware=host-test", "hardware=has space", mb[0..])) |m| {
        ck("reject_value_space", !metrics.parseLine(m, &p));
    } else {
        ck("reject_value_space", false);
    }
    var nbuf: [1024]u8 = undefined;
    const n = copyBytes(nbuf[0..], line);
    nbuf[n] = '\n';
    ck("reject_trailing_nl", !metrics.parseLine(nbuf[0 .. n + 1], &p));
}

fn testSharedSchema() void {
    var s = baseSample();
    s.mode = "shared";
    s.presenter = "glyph";
    var buf: [1024]u8 = undefined;
    const line = metrics.formatLine(&s, buf[0..]) orelse {
        ck("shared_format_line", false);
        return;
    };
    ck("shared_exact_v2_line", eq(line, EXPECTED_SHARED_LINE));

    var p: metrics.Sample = undefined;
    ck("shared_parse_roundtrip", metrics.parseLine(line, &p) and sampleEq(&s, &p));
    ck("shared_glyph_fields_present",
        findSub(line, "\tglyph_blits=6\t") != null and
        findSub(line, "\tglyph_hits=7\t") != null and
        findSub(line, "\tglyph_misses=8\t") != null);
    ck("shared_memory_field_present", findSub(line, "\tmem_bytes=14") != null);

    const names = [_][]const u8{
        "cell_typing", "cell_mouse_move", "cell_scroll", "cell_full",
        "cell_theme", "cell_idle", "pixel_pan", "pixel_scale",
    };
    var lbuf: [1024]u8 = undefined;
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        s = baseSample();
        s.mode = "shared";
        s.scenario = names[i];
        if (i >= 6) {
            s.cells = 0;
            s.runs = 0;
            s.fills = 0;
            s.skips = 0;
            s.glyph_blits = 0;
            s.glyph_hits = 0;
            s.glyph_misses = 0;
        } else if (i == 1 or i == 5) {
            s.cells = 0;
            s.runs = 0;
            s.presents = 0;
            s.skips = 30;
            s.fills = 0;
        }
        const l2 = metrics.formatLine(&s, lbuf[0..]) orelse {
            ck("shared_scenario_format", false);
            continue;
        };
        var p2: metrics.Sample = undefined;
        const ok = metrics.parseLine(l2, &p2) and eq(p2.mode, "shared")
            and eq(p2.scenario, names[i]);
        ck("shared_scenario_roundtrip", ok);
    }

    var mb: [1024]u8 = undefined;
    if (mutate(line, "\tglyph_hits=7", "", mb[0..])) |m| {
        ck("shared_reject_missing_glyph", !metrics.parseLine(m, &p));
    } else {
        ck("shared_reject_missing_glyph", false);
    }
    if (mutate(line, "mem_bytes=14", "mem_bytes=", mb[0..])) |m| {
        ck("shared_reject_missing_memory", !metrics.parseLine(m, &p));
    } else {
        ck("shared_reject_missing_memory", false);
    }
}

fn testScenarios() void {
    const names = [_][]const u8{
        "cell_typing", "cell_mouse_move", "cell_scroll", "cell_full",
        "cell_theme", "cell_idle", "pixel_pan", "pixel_scale",
    };
    var dummy: metrics.Scenario = undefined;
    ck("scenario_count", !metrics.scenarioAt(8, &dummy));
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        var s: metrics.Scenario = undefined;
        if (metrics.scenarioAt(i, &s)) {
            ck("scenario_order", eq(metrics.scenarioName(s), names[i]));
            var s2: metrics.Scenario = undefined;
            if (metrics.scenarioFromName(names[i], &s2)) {
                ck("scenario_roundtrip", s == s2);
            } else {
                ck("scenario_roundtrip", false);
            }
            if (i < 6) {
                ck("scenario_cell", metrics.scenarioIsCell(s) and !metrics.scenarioIsPixel(s));
            } else {
                ck("scenario_pixel", metrics.scenarioIsPixel(s) and !metrics.scenarioIsCell(s));
            }
        } else {
            ck("scenario_order", false);
        }
    }
    ck("scenario_alias", eq(metrics.allScenarioAlias(), "all"));
    ck("scenario_from_all_null", !metrics.scenarioFromName("all", &dummy));
    var out: [8]metrics.Scenario = undefined;
    ck("expand_single", metrics.expandScenario("cell_scroll", &out) == 1 and
        out[0] == metrics.Scenario.cell_scroll);
    ck("expand_all_count", metrics.expandScenario("all", &out) == 8);
    i = 0;
    while (i < 8) : (i += 1) {
        var s: metrics.Scenario = undefined;
        if (metrics.scenarioAt(i, &s)) {
            ck("expand_all_order", out[i] == s);
        } else {
            ck("expand_all_order", false);
        }
    }
    ck("expand_bogus", metrics.expandScenario("nope", &out) == 0);
    ck("ticks_to_us_zero", metrics.ticksToUs(5, 0) == 0);
    ck("ticks_to_us", metrics.ticksToUs(1000, 1000000) == 1000);
    ck("hash_empty", metrics.hashBytes("") == 0x811c9dc5);
    ck("hash_a", metrics.hashBytes("a") == 0xe40c292c);
}

fn outcomeEq(a: *const metrics.ModelOutcome, b: *const metrics.ModelOutcome) bool {
    return a.cells == b.cells and a.runs == b.runs and
        a.presents == b.presents and a.skips == b.skips and
        a.fills == b.fills and a.hash == b.hash;
}

fn testMouseMotion() void {
    var prev_x: u32 = 0;
    var prev_y: u32 = 0;
    var moved: u32 = 0;
    var in_grid = true;
    var first_x: u32 = 0;
    var first_y: u32 = 0;
    var last_x: u32 = 0;
    var last_y: u32 = 0;
    var i: u32 = 0;
    while (i < 30) : (i += 1) {
        var x: u32 = 0;
        var y: u32 = 0;
        metrics.mouseMoveCell(i, &x, &y);
        if (x >= metrics.MODEL_COLS or y >= metrics.MODEL_ROWS) in_grid = false;
        if (i == 0) {
            first_x = x;
            first_y = y;
        } else if (x != prev_x or y != prev_y) {
            moved += 1;
        }
        prev_x = x;
        prev_y = y;
        last_x = x;
        last_y = y;
    }
    ck("mouse_motion_in_grid", in_grid);
    ck("mouse_motion_moves", moved == 29);
    ck("mouse_motion_path", first_x == 4 and first_y == 3 and
        last_x == 33 and last_y == 8);
}

fn testModelOutcomes() void {
    const cell_sc = [_]metrics.Scenario{
        .cell_typing, .cell_mouse_move, .cell_scroll,
        .cell_full, .cell_theme, .cell_idle,
    };
    const cell_cells = [_]u32{ 30, 0, 5400, 38400, 38400, 0 };
    const cell_runs = [_]u32{ 30, 0, 90, 360, 360, 0 };
    const cell_presents = [_]u32{ 30, 0, 30, 30, 30, 0 };
    const cell_skips = [_]u32{ 0, 30, 0, 0, 0, 30 };
    const cell_fills = [_]u32{ 0, 0, 90, 330, 330, 0 };
    const cell_hash = [_]u32{
        0x18a417ab, 0x93beb294, 0x361dc4b1,
        0xb539d958, 0x93beb294, 0x93beb294,
    };
    var i: usize = 0;
    while (i < cell_sc.len) : (i += 1) {
        const a = metrics.modelCellOutcome(cell_sc[i], 30, g_cells[0..]);
        const b = metrics.modelCellOutcome(cell_sc[i], 30, g_cells[0..]);
        ck("cell_outcome_deterministic", outcomeEq(&a, &b));
        ck("cell_outcome_counts", a.cells == cell_cells[i] and
            a.runs == cell_runs[i] and a.presents == cell_presents[i] and
            a.skips == cell_skips[i] and a.fills == cell_fills[i]);
        ck("cell_outcome_hash", a.hash == cell_hash[i]);
        if (cell_sc[i] == .cell_mouse_move or cell_sc[i] == .cell_idle) {
            ck("cell_idle_zero_presents", a.presents == 0 and a.cells == 0 and a.runs == 0);
        } else {
            ck("cell_active_nonzero", a.presents > 0 and a.runs > 0 and a.cells > 0);
        }
        if (cell_sc[i] == .cell_typing) {
            ck("cell_typing_bound", a.cells <= 20 * 30);
        }
    }

    const pan = metrics.modelPixelOutcome(.pixel_pan, 30);
    const pan2 = metrics.modelPixelOutcome(.pixel_pan, 30);
    ck("pixel_pan_deterministic", outcomeEq(&pan, &pan2));
    ck("pixel_pan_counts", pan.cells == 0 and pan.runs == 0 and
        pan.presents == 30 and pan.skips == 0 and pan.hash == 0x96b45275);
    const scale = metrics.modelPixelOutcome(.pixel_scale, 30);
    const scale2 = metrics.modelPixelOutcome(.pixel_scale, 30);
    ck("pixel_scale_deterministic", outcomeEq(&scale, &scale2));
    ck("pixel_scale_counts", scale.presents == 30 and scale.cells == 0 and
        scale.hash == 0x44c6e255);
    ck("pixel_hashes_distinct", pan.hash != scale.hash);

    // Dump formatting matches the production gfxDumpGrid contract.
    metrics.modelBase(g_cells[0..], metrics.MODEL_COLS, metrics.MODEL_ROWS);
    var dump: [1408]u8 = undefined;
    const d = metrics.modelCellDumpGrid(g_cells[0..], metrics.MODEL_COLS,
        metrics.MODEL_ROWS, dump[0..]) orelse {
        ck("model_dump", false);
        return;
    };
    ck("model_dump_hash", metrics.hashBytes(d) == 0x93beb294);
}
fn testD3d7PixelContract() void {
    ck("d3d7_format_565",
        pxcore.pxCorePixelFormatOk(@enumToInt(pxcore.PixelFormat.rgb565)));
    ck("d3d7_format_rgb32",
        pxcore.pxCorePixelFormatOk(@enumToInt(pxcore.PixelFormat.rgb32)));
    ck("d3d7_format_reject", !pxcore.pxCorePixelFormatOk(2));
    ck("d3d7_bpp", pxcore.pxCorePixelFormatBpp(0) == 2 and
        pxcore.pxCorePixelFormatBpp(1) == 4 and pxcore.pxCorePixelFormatBpp(2) == 0);
    ck("d3d7_filter_nearest", pxcore.pxCoreD3d7PixelFilterOk(0) and
        !pxcore.pxCoreD3d7PixelFilterOk(1) and !pxcore.pxCoreD3d7PixelFilterOk(2));
    ck("d3d7_present_1to1",
        pxcore.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 8, 4, 0, 0, 8, 4, 0));
    ck("d3d7_damage_rect",
        pxcore.pxCoreD3d7PresentRectOk(8, 4, 2, 1, 3, 2, 2, 1, 3, 2, 0));
    ck("d3d7_scaled_dest",
        pxcore.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 32, 16, 0, 0, 8, 4, 0));
    ck("d3d7_reject_bilinear",
        !pxcore.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 8, 4, 0, 0, 8, 4, 1));
    ck("d3d7_reject_source_bounds",
        !pxcore.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 8, 4, 1, 0, 8, 4, 0) and
        !pxcore.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 8, 4, 0, 1, 8, 4, 0));

    var s: u8 = 1;
    while (s <= 4) : (s += 1) {
        ck("d3d7_scale_valid", pxcore.pxCoreScaleValid(s, 0) and
            !pxcore.pxCoreScaleValid(s, 1));
        const sz = pxcore.pxCoreScaledSize(8, 4, s);
        ck("d3d7_scale_size", sz.w == 8 * @intCast(u32, s) and
            sz.h == 4 * @intCast(u32, s));
        ck("d3d7_scale_map", pxcore.pxCoreScaleMap(@intCast(i32, s), s) == 1);
    }

    var canvas: [16 * 16 * 4]u8 = undefined;
    const g = pxcore.gfxPxOpenRgb32Memory(16, 16, canvas[0..]) catch {
        ck("d3d7_info_open", false);
        return;
    };
    const info0 = pxcore.gfxPxPresenterInfo(g);
    ck("d3d7_info_memory", @enumToInt(info0.kind) == 0 and
        info0.name.len == 6 and !pxcore.pxCoreD3d7Active(g.opaque));
    pxcore.pxCoreSetD3d7(g.opaque, true);
    const info1 = pxcore.gfxPxPresenterInfo(g);
    ck("d3d7_info_kind", @enumToInt(info1.kind) == 3 and
        info1.name.len == 4 and info1.name[0] == 'd' and info1.name[1] == '3' and
        info1.name[2] == 'd' and info1.name[3] == '7');
    ck("d3d7_info_caps", info1.caps.hardware_scale and
        !info1.caps.hardware_scroll and !info1.caps.glyph_cache);
    pxcore.pxCoreSetD3d7(g.opaque, false);
    const info2 = pxcore.gfxPxPresenterInfo(g);
    ck("d3d7_info_back", @enumToInt(info2.kind) == 0 and
        !pxcore.pxCoreD3d7Active(g.opaque));

    var st: d3d7.D3d7State = undefined;
    const d = d3d7.D3d7{ .opaque = &st };
    ck("d3d7_host_opened_false", !d3d7.d3d7Opened());
    ck("d3d7_host_create_false", !d3d7.d3d7PixelCreate(d, 0, 8, 8));
    ck("d3d7_host_create_rgb32_false", !d3d7.d3d7PixelCreate(d, 1, 8, 8));
    ck("d3d7_host_create_bad_format", !d3d7.d3d7PixelCreate(d, 2, 8, 8));
    var pixbuf: [64]u8 = undefined;
    ck("d3d7_host_update_false", !d3d7.d3d7PixelUpdate(d, pixbuf[0..], 16));
    ck("d3d7_host_present_false",
        !d3d7.d3d7PixelPresent(d, 0, 0, 8, 8, 0, 0, 8, 8, 0));
    var readbuf: [256]u8 = undefined;
    ck("d3d7_host_read32_false",
        !d3d7.d3d7ReadTarget32(d, 0, 0, 8, 4, readbuf[0..], 32));
    ck("d3d7_host_scroll_false", !d3d7.d3d7CellScroll(d, 0, 0, 8, 4, -1));
    ck("d3d7_host_scroll_zero_false", !d3d7.d3d7CellScroll(d, 0, 0, 8, 4, 0));
    d3d7.d3d7PixelDestroy(d);
}

fn testD3d7CompatContract() void {
    ck("d3d7_metrics_8x16", present.d3d7CellMetricsOk(8, 16));
    ck("d3d7_metrics_8x15", present.d3d7CellMetricsOk(8, 15));
    ck("d3d7_metrics_edges", present.d3d7CellMetricsOk(1, 1) and
        present.d3d7CellMetricsOk(8, 1) and present.d3d7CellMetricsOk(1, 16));
    ck("d3d7_metrics_reject", !present.d3d7CellMetricsOk(0, 16) and
        !present.d3d7CellMetricsOk(8, 0) and
        !present.d3d7CellMetricsOk(9, 16) and
        !present.d3d7CellMetricsOk(8, 17));

    const a815 = present.d3d7AtlasGlyphActiveRect('A', 8, 15);
    ck("d3d7_active_rect_8x15", a815.x == 264 and a815.w == 8 and
        a815.h == 15);
    var q: present.D3d7Quad = undefined;
    ck("d3d7_glyph_quad_8x15",
        present.d3d7GlyphQuadMetrics(&q, 'A', 8, 15, 8, 15, 8, 15, 0xFFFFFFFF) and
        q.v[0].y == 14.5 and q.v[2].y == 29.5 and q.v[2].v == 0.46875);
    ck("d3d7_glyph_quad_reject",
        !present.d3d7GlyphQuadMetrics(&q, 'A', 0, 0, 8, 16, 9, 16, 0));

    ck("d3d7_pow2_caps_target", present.d3d7TextureRequiresPow2(0x34C8F));
    ck("d3d7_pow2_caps_conditional",
        !present.d3d7TextureRequiresPow2(0x2 | 0x100));
    var tw: u32 = 0;
    var th: u32 = 0;
    ck("d3d7_pot_160x144",
        present.d3d7TextureAllocDims(160, 144, 2048, 2048, true, &tw, &th) and
        tw == 256 and th == 256);
    ck("d3d7_pot_1600x1200",
        present.d3d7TextureAllocDims(1600, 1200, 2048, 2048, true, &tw, &th) and
        tw == 2048 and th == 2048);
    ck("d3d7_pot_limit",
        !present.d3d7TextureAllocDims(2049, 1200, 2048, 2048, true, &tw, &th));
    ck("d3d7_atlas_caps", present.d3d7AtlasCapsOk(2048, 2048) and
        !present.d3d7AtlasCapsOk(512, 2048));
    ck("d3d7_render_depth", present.d3d7RenderDepthOk(0x500, 16) and
        present.d3d7RenderDepthOk(0x500, 32) and
        !present.d3d7RenderDepthOk(0x400, 32));
    ck("d3d7_acquire_ex",
        present.d3d7DdrawPath(true, true, true) == .create_ex);
    ck("d3d7_acquire_legacy_fallbacks",
        present.d3d7DdrawPath(false, true, true) == .create_legacy and
        present.d3d7DdrawPath(true, false, true) == .create_legacy and
        present.d3d7DdrawPath(true, true, false) == .create_legacy);

    var plan: present.D3d7ScrollPlan = undefined;
    ck("d3d7_scroll_plan_8x15",
        present.d3d7CellScrollPlan(1, 1, 4, 3, 1, 8, 15, 64, 60, &plan) and
        plan.needs_shift and plan.src_y == 15 and plan.src_h == 30 and
        plan.dst_y == 30 and plan.dst_h == 30);
    ck("d3d7_scroll_plan_reject_metrics",
        !present.d3d7CellScrollPlan(0, 0, 8, 4, 1, 9, 16, 64, 64, &plan));

    var st: d3d7.D3d7State = undefined;
    const d = d3d7.D3d7{ .opaque = &st };
    d3d7.d3d7PixelDestroy(d);
}

fn testPresenterKeys() void {
    const names = [_][]const u8{ "memory", "glyph", "gdi", "d3d7" };
    var buf: [1024]u8 = undefined;
    var i: usize = 0;
    while (i < names.len) : (i += 1) {
        var s = baseSample();
        s.mode = "shared";
        s.scenario = "cell_scroll";
        s.presenter = names[i];
        s.fallback = i == 2 or i == 3;
        const line = metrics.formatLine(&s, buf[0..]) orelse {
            ck("presenter_key_format", false);
            continue;
        };
        var p: metrics.Sample = undefined;
        ck("presenter_key_roundtrip", metrics.parseLine(line, &p) and
            eq(p.presenter, names[i]) and p.fallback == s.fallback);
    }
}

fn run() void {
    testFormatParse();
    testSharedSchema();
    testScenarios();
    testMouseMotion();
    testModelOutcomes();
    testPresenterKeys();
    testD3d7PixelContract();
    testD3d7CompatContract();
    if (g_fail != 0) {
        std.io.write("present_bench_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("present_bench_test ok\n");
}

pub fn main() void {
    run();
}
