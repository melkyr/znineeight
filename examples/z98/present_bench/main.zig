// present_bench/main.zig — schema-v2 presentation metrics benchmark harness.
//
// Legacy (seed v183) baseline path drives the legacy std_gfx cell APIs and
// std_gfx_px pixel APIs with deterministic scripted scenarios and emits one
// PRESENT_METRIC schema-v2 line per scenario. Shared mode drives the shared
// cell surface/presenter (std_cell/std_present/gfxPresentCells/gfxScrollCells)
// and shared RGB32 pixel presenter with the same keys, scenario names, and
// order. Headless uses the memory backends (deterministic counts/hashes);
// windowed uses the real window/present path when a display/backend exists.
// --verify checks scripted content hashes and scenario invariants.

const gfx = @import("std_gfx.zig");
const px = @import("std_gfx_px.zig");
const scell = @import("std_cell.zig");
const present = @import("std_present.zig");
const gfx_d3d7 = @import("std_gfx_d3d7_pal.zig");
const time = @import("std_time.zig");
const gpa_mod = @import("std_gpa.zig");
const io = @import("std_io.zig");
const os = @import("std_os.zig");
const cli = @import("../common/cli.zig");
const metrics = @import("../common/present_metrics.zig");

const COLS: u32 = metrics.MODEL_COLS;
const ROWS: u32 = metrics.MODEL_ROWS;
const PX_W: u32 = metrics.MODEL_PX_W;
const PX_H: u32 = metrics.MODEL_PX_H;
const IMG_W: u32 = metrics.MODEL_IMG_W;
const IMG_H: u32 = metrics.MODEL_IMG_H;
const CELL_N: usize = @intCast(usize, COLS * ROWS);
const PX_CELLS: u32 = metrics.SCROLL_W * metrics.SCROLL_DY;

const BenchOpts = struct {
    mode: []const u8,
    scenario: []const u8,
    frames: u32,
    windowed: bool,
    verify: bool,
    presenter: []const u8,
    hardware: []const u8,
};

var g_bench_hw_buf: [128]u8 = undefined;

fn argAt(argv: [*][*]u8, i: i32) []const u8 {
    return cli.argAt(argv, @intCast(usize, i));
}

fn usage() void {
    io.write("usage: present_bench [--mode legacy|shared] [--scenario <name|all>]\n");
    io.write("                     [--frames N] [--headless|--windowed] [--verify]\n");
    io.write("                     [--presenter auto|gdi|glyph|memory|d3d7]\n");
    io.write("                     [--d3d7-align] [--d3d7-cell-check] [--d3d7-pixel-check]\n");
    io.write("                     [--d3d7-px-wrapper-check] [--d3d7-scroll-check]\n");
    io.write("scenarios: cell_typing cell_mouse_move cell_scroll cell_full cell_theme cell_idle pixel_pan pixel_scale all\n");
}

fn failUsage(msg: []const u8) void {
    io.write("present_bench: ");
    io.write(msg);
    io.write("\n");
    usage();
    os.exit(2);
}

fn validPresenter(s: []const u8) bool {
    return cli.eq(s, "auto") or cli.eq(s, "gdi") or cli.eq(s, "glyph") or
        cli.eq(s, "memory") or cli.eq(s, "d3d7");
}

// Shared mode honors a non-auto --presenter by setting the documented
// std_gfx startup selector before opening the cell Gfx. Kernel32 is already a
// Win9x target import (no new DLL dependency); headless always stays memory.
extern "stdcall" fn SetEnvironmentVariableA(name: [*]const u8, value: [*]const u8) i32;

fn copyCStr(src: []const u8, dst: []u8) void {
    var n: usize = src.len;
    if (n >= dst.len) n = dst.len - 1;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    dst[n] = 0;
}

fn setGfxPresenterEnv(kind: []const u8) void {
    var name: [32]u8 = undefined;
    copyCStr("Z98_GFX_PRESENTER", name[0..]);
    var val: [16]u8 = undefined;
    copyCStr(kind, val[0..]);
    _ = SetEnvironmentVariableA(@ptrCast([*]const u8, &name[0]),
        @ptrCast([*]const u8, &val[0]));
}

fn setD3d7DiagEnv() void {
    var name: [24]u8 = undefined;
    copyCStr("Z98_GFX_D3D7_DIAG", name[0..]);
    var val: [8]u8 = undefined;
    copyCStr("1", val[0..]);
    _ = SetEnvironmentVariableA(@ptrCast([*]const u8, &name[0]),
        @ptrCast([*]const u8, &val[0]));
}

fn failGpa() gpa_mod.Gpa {
    io.write("present_bench: gpa init failed\n");
    os.exit(1);
    return undefined;
}

fn allocOrFail(g: *gpa_mod.Gpa, size: usize) [*]u8 {
    const p = gpa_mod.gpaAlloc(g, size, 8) orelse {
        io.write("present_bench: gpa alloc failed\n");
        gpa_mod.gpaDeinit(g);
        os.exit(1);
        return undefined;
    };
    return p;
}

fn gpaHighWater(g: *gpa_mod.Gpa) u64 {
    const st = gpa_mod.gpaStats(g);
    const total: usize = st.small_bytes + st.medium_bytes + st.large_bytes;
    return @intCast(u64, total);
}

fn sameBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn gfxThemeFromCode(code: u8) gfx.Theme {
    if (code == 1) return gfx.Theme.solarized;
    if (code == 2) return gfx.Theme.dark;
    return gfx.Theme.white;
}

fn initSample(opts: *const BenchOpts, sc: metrics.Scenario,
    presenter: []const u8, fallback: bool) metrics.Sample {
    return metrics.Sample{
        .mode = opts.mode,
        .scenario = metrics.scenarioName(sc),
        .app = "present_bench",
        .hardware = opts.hardware,
        .presenter = presenter,
        .fallback = fallback,
        .cells = 0,
        .runs = 0,
        .presents = 0,
        .skips = 0,
        .glyph_blits = 0,
        .glyph_hits = 0,
        .glyph_misses = 0,
        .fills = 0,
        .scroll_us = 0,
        .paint_us = 0,
        .present_us = 0,
        .total_us = 0,
        .mem_bytes = 0,
    };
}

// --- Legacy cell painting (matches present_metrics model operations) ------

fn paintBase(g: *gfx.Gfx) void {
    gfx.gfxClear(g, 0);
    gfx.gfxFillRect(g, 0, 0, COLS, 1, 0, 1);
    gfx.gfxDrawText(g, 1, 0, metrics.headerText(), 0, 1);
    var row: u32 = 2;
    while (row <= 11) : (row += 1) {
        gfx.gfxDrawText(g, 2, row, metrics.docLine(row), 7, 0);
    }
    gfx.gfxFillRect(g, 0, 19, COLS, 1, 0, 7);
    gfx.gfxDrawText(g, 1, 19, metrics.statusBaseText(), 0, 7);
}

fn paintFullFrame(g: *gfx.Gfx, frame: u32) void {
    gfx.gfxClear(g, 0);
    gfx.gfxFillRect(g, 0, 0, COLS, 1, 0, 1);
    gfx.gfxDrawText(g, 1, 0, metrics.headerText(), 0, 1);
    var row: u32 = 2;
    while (row <= 11) : (row += 1) {
        gfx.gfxDrawText(g, 2, row, metrics.docLine(row), 7, 0);
    }
    gfx.gfxFillRect(g, 0, 19, COLS, 1, 0, 7);
    var sbuf: [80]u8 = undefined;
    const st = metrics.fullStatusText(frame, sbuf[0..]);
    gfx.gfxDrawText(g, 1, 19, st, 0, 7);
}

fn paintScrollExposed(g: *gfx.Gfx, frame: u32) void {
    var slot: u32 = 0;
    while (slot < metrics.SCROLL_DY) : (slot += 1) {
        var lbuf: [80]u8 = undefined;
        const line = metrics.scrollLineText(frame, slot, lbuf[0..]);
        const row = metrics.SCROLL_Y + metrics.SCROLL_H - metrics.SCROLL_DY + slot;
        gfx.gfxFillRect(g, metrics.SCROLL_X, row, metrics.SCROLL_W, 1, 0, 0);
        gfx.gfxDrawText(g, metrics.SCROLL_X, row, line, 14, 0);
    }
}

fn paintFullFromModel(g: *gfx.Gfx, cells: []const metrics.ModelCell) void {
    gfx.gfxClear(g, 0);
    gfx.gfxFillRect(g, 0, 0, COLS, 1, 0, 1);
    gfx.gfxDrawText(g, 1, 0, metrics.headerText(), 0, 1);
    var row: u32 = 2;
    while (row <= 11) : (row += 1) {
        var x0: u32 = COLS;
        var x1: u32 = 0;
        var found = false;
        var x: u32 = 0;
        while (x < COLS) : (x += 1) {
            const cell = cells[@intCast(usize, row * COLS + x)];
            if (cell.ch != ' ') {
                if (!found) {
                    x0 = x;
                    found = true;
                }
                x1 = x;
            }
        }
        if (found) {
            var lbuf: [80]u8 = undefined;
            var n: usize = 0;
            x = x0;
            while (x <= x1) : (x += 1) {
                if (n < lbuf.len) {
                    lbuf[n] = cells[@intCast(usize, row * COLS + x)].ch;
                    n += 1;
                }
            }
            const fg = cells[@intCast(usize, row * COLS + x0)].fg;
            gfx.gfxDrawText(g, x0, row, lbuf[0..n], fg, 0);
        }
    }
    gfx.gfxFillRect(g, 0, 19, COLS, 1, 0, 7);
    gfx.gfxDrawText(g, 1, 19, metrics.statusBaseText(), 0, 7);
}

fn dispatchMouseMove(g: *gfx.Gfx, cell_x: u32, cell_y: u32,
    cw: u32, ch: u32) bool {
    if (cw == 0 or ch == 0) return false;
    if (cell_x >= COLS or cell_y >= ROWS) return false;
    const move_px: u32 = cell_x * cw + cw / 2;
    const move_py: u32 = cell_y * ch + ch / 2;
    if (!gfx.gfxTestMouse(g, move_px, move_py)) return false;
    var ev: gfx.Event = undefined;
    var saw = false;
    var guard: u32 = 0;
    while (guard < 64) : (guard += 1) {
        if (!gfx.gfxPollEvent(g, &ev)) break;
        if (ev.kind == .mouse_move) {
            if (ev.x != cell_x or ev.y != cell_y) return false;
            if (ev.px != move_px or ev.py != move_py) return false;
            saw = true;
        }
    }
    return saw;
}

fn verifyCellGrid(model: []const metrics.ModelCell, g: *gfx.Gfx) bool {
    var expbuf: [1408]u8 = undefined;
    const exp = metrics.modelCellDumpGrid(model, COLS, ROWS, expbuf[0..]) orelse return false;
    const act = gfx.gfxDumpGrid(g);
    if (!sameBytes(exp, act)) return false;
    return metrics.hashBytes(exp) == metrics.hashBytes(act);
}

fn cellPresenterWindowed(g: *gfx.Gfx, presenter: *[]const u8, fallback: *bool) void {
    const st = gfx.gfxNativeState(g);
    const has_dd = @ptrToInt(st.primary) != 0;
    if (has_dd) {
        presenter.* = "glyph";
        fallback.* = false;
    } else {
        presenter.* = "gdi";
        fallback.* = true;
    }
}

fn workspaceCleanup(gpa: *gpa_mod.Gpa, raw: [*]u8) void {
    _ = gpa_mod.gpaFree(gpa, raw);
    gpa_mod.gpaDeinit(gpa);
}

fn cellCleanup(g: *gfx.Gfx, gpa: *gpa_mod.Gpa, raw: [*]u8) void {
    gfx.gfxClose(g);
    workspaceCleanup(gpa, raw);
}

fn runCellScenario(sc: metrics.Scenario, opts: *const BenchOpts, out: *metrics.Sample) bool {
    const cfg = gpa_mod.gpaConfigTarget32();
    var gpa = gpa_mod.gpaInit(cfg) catch failGpa();
    const raw = allocOrFail(&gpa, CELL_N * @sizeOf(metrics.ModelCell));
    const model = @ptrCast([*]metrics.ModelCell, raw)[0..CELL_N];
    metrics.modelBase(model, COLS, ROWS);
    const mem_bytes = gpaHighWater(&gpa);

    var g: *gfx.Gfx = undefined;
    if (opts.windowed) {
        g = gfx.gfxOpen("z98 present_bench cell", COLS, ROWS) catch {
            io.write("present_bench: gfxOpen failed\n");
            workspaceCleanup(&gpa, raw);
            return false;
        };
    } else {
        g = gfx.gfxOpenMemory(COLS, ROWS) catch {
            io.write("present_bench: gfxOpenMemory failed\n");
            workspaceCleanup(&gpa, raw);
            return false;
        };
    }

    // Drain startup/focus events and consume the first-present flag with the
    // base frame; measured work starts from clean counters.
    var ev: gfx.Event = undefined;
    while (gfx.gfxPollEvent(g, &ev)) {}
    if (!gfx.gfxBeginFrame(g)) {
        io.write("present_bench: priming begin failed\n");
        cellCleanup(g, &gpa, raw);
        return false;
    }
    paintBase(g);
    if (!gfx.gfxEndFrame(g)) {
        io.write("present_bench: priming end failed\n");
        cellCleanup(g, &gpa, raw);
        return false;
    }
    gfx.gfxTestWorkReset(g);
    var cell_cw: u32 = 0;
    var cell_ch: u32 = 0;
    gfx.gfxCharSize(g, &cell_cw, &cell_ch);

    var presenter: []const u8 = "memory";
    var fallback = false;
    if (opts.windowed) cellPresenterWindowed(g, &presenter, &fallback);

    var sample = initSample(opts, sc, presenter, fallback);
    sample.mem_bytes = mem_bytes;

    var lcells: u32 = 0;
    var lruns: u32 = 0;
    var lfills: u32 = 0;
    var lpresents: u32 = 0;
    var lskips: u32 = 0;

    const freq = time.highResFreq();
    const total_start = time.highRes();
    var scroll_us: u64 = 0;
    var paint_us: u64 = 0;
    var present_us: u64 = 0;

    var f: u32 = 0;
    while (f < opts.frames) : (f += 1) {
        if (sc == .cell_typing) {
            const changed = metrics.modelTypingFrame(model, COLS, ROWS, f);
            if (changed) {
                const col = metrics.typingCol(f);
                const ch = metrics.typingChar(f);
                var one: [1]u8 = undefined;
                one[0] = ch;
                const t0 = time.highRes();
                var frame_ok = gfx.gfxBeginFrame(g);
                if (frame_ok) gfx.gfxDrawText(g, col, metrics.EDIT_ROW, one[0..], 14, 0);
                const t1 = time.highRes();
                paint_us += metrics.ticksToUs(t1 - t0, freq);
                if (!frame_ok) {
                    io.write("present_bench: typing begin failed\n");
                    cellCleanup(g, &gpa, raw);
                    return false;
                }
                const tp0 = time.highRes();
                frame_ok = gfx.gfxEndFrame(g);
                const tp1 = time.highRes();
                present_us += metrics.ticksToUs(tp1 - tp0, freq);
                if (!frame_ok) {
                    io.write("present_bench: typing end failed\n");
                    cellCleanup(g, &gpa, raw);
                    return false;
                }
                lcells += 1;
                lruns += 1;
                lpresents += 1;
            } else {
                const t0 = time.highRes();
                var frame_ok = gfx.gfxBeginFrame(g);
                const tp0 = time.highRes();
                if (frame_ok) frame_ok = gfx.gfxEndFrame(g);
                const tp1 = time.highRes();
                paint_us += metrics.ticksToUs(tp0 - t0, freq);
                present_us += metrics.ticksToUs(tp1 - tp0, freq);
                if (!frame_ok) {
                    io.write("present_bench: typing skip frame failed\n");
                    cellCleanup(g, &gpa, raw);
                    return false;
                }
                lskips += 1;
            }
        } else if (sc == .cell_mouse_move) {
            // Deterministic non-drag mouse path over cells; windowed posts the
            // scripted WM_MOUSEMOVE and dispatches the polled event, while
            // headless models the same cell path without drawing.
            var mx: u32 = 0;
            var my: u32 = 0;
            metrics.mouseMoveCell(f, &mx, &my);
            const t0 = time.highRes();
            var frame_ok = true;
            if (opts.windowed) {
                frame_ok = dispatchMouseMove(g, mx, my, cell_cw, cell_ch);
            }
            if (frame_ok) frame_ok = gfx.gfxBeginFrame(g);
            const tp0 = time.highRes();
            if (frame_ok) frame_ok = gfx.gfxEndFrame(g);
            const tp1 = time.highRes();
            paint_us += metrics.ticksToUs(tp0 - t0, freq);
            present_us += metrics.ticksToUs(tp1 - tp0, freq);
            if (!frame_ok) {
                io.write("present_bench: mouse-move frame failed\n");
                cellCleanup(g, &gpa, raw);
                return false;
            }
            lskips += 1;
        } else if (sc == .cell_idle) {
            const t0 = time.highRes();
            var frame_ok = gfx.gfxBeginFrame(g);
            const tp0 = time.highRes();
            if (frame_ok) frame_ok = gfx.gfxEndFrame(g);
            const tp1 = time.highRes();
            paint_us += metrics.ticksToUs(tp0 - t0, freq);
            present_us += metrics.ticksToUs(tp1 - tp0, freq);
            if (!frame_ok) {
                io.write("present_bench: idle frame failed\n");
                cellCleanup(g, &gpa, raw);
                return false;
            }
            lskips += 1;
        } else if (sc == .cell_scroll) {
            metrics.modelScrollFrame(model, COLS, ROWS, f);
            const t0 = time.highRes();
            var frame_ok = gfx.gfxBeginFrame(g);
            const t1 = time.highRes();
            paint_us += metrics.ticksToUs(t1 - t0, freq);
            if (!frame_ok) {
                io.write("present_bench: scroll begin failed\n");
                cellCleanup(g, &gpa, raw);
                return false;
            }
            const ts0 = time.highRes();
            const scrolled = gfx.gfxScroll(g, metrics.SCROLL_X, metrics.SCROLL_Y,
                metrics.SCROLL_W, metrics.SCROLL_H, -@intCast(i32, metrics.SCROLL_DY));
            const ts1 = time.highRes();
            scroll_us += metrics.ticksToUs(ts1 - ts0, freq);
            const t2 = time.highRes();
            if (scrolled) {
                paintScrollExposed(g, f);
                lcells += PX_CELLS;
                lruns += metrics.SCROLL_DY;
                lfills += metrics.SCROLL_DY;
            } else {
                paintFullFromModel(g, model);
                lcells += COLS * ROWS;
                lruns += 12;
                lfills += 11;
            }
            const t3 = time.highRes();
            paint_us += metrics.ticksToUs(t3 - t2, freq);
            const tp0 = time.highRes();
            frame_ok = gfx.gfxEndFrame(g);
            const tp1 = time.highRes();
            present_us += metrics.ticksToUs(tp1 - tp0, freq);
            if (!frame_ok) {
                io.write("present_bench: scroll end failed\n");
                cellCleanup(g, &gpa, raw);
                return false;
            }
            lpresents += 1;
        } else if (sc == .cell_full) {
            metrics.modelFullFrame(model, COLS, ROWS, f);
            const t0 = time.highRes();
            var frame_ok = gfx.gfxBeginFrame(g);
            if (frame_ok) paintFullFrame(g, f);
            const t1 = time.highRes();
            paint_us += metrics.ticksToUs(t1 - t0, freq);
            if (!frame_ok) {
                io.write("present_bench: full begin failed\n");
                cellCleanup(g, &gpa, raw);
                return false;
            }
            const tp0 = time.highRes();
            frame_ok = gfx.gfxEndFrame(g);
            const tp1 = time.highRes();
            present_us += metrics.ticksToUs(tp1 - tp0, freq);
            if (!frame_ok) {
                io.write("present_bench: full end failed\n");
                cellCleanup(g, &gpa, raw);
                return false;
            }
            lcells += COLS * ROWS;
            lruns += 12;
            lfills += 11;
            lpresents += 1;
        } else if (sc == .cell_theme) {
            metrics.modelBase(model, COLS, ROWS);
            const theme_code = metrics.themeForFrame(f);
            const t0 = time.highRes();
            var frame_ok = gfx.gfxSetTheme(g, gfxThemeFromCode(theme_code));
            if (frame_ok) frame_ok = gfx.gfxBeginFrame(g);
            if (frame_ok) paintBase(g);
            const t1 = time.highRes();
            paint_us += metrics.ticksToUs(t1 - t0, freq);
            if (!frame_ok) {
                io.write("present_bench: theme paint failed\n");
                cellCleanup(g, &gpa, raw);
                return false;
            }
            const tp0 = time.highRes();
            frame_ok = gfx.gfxEndFrame(g);
            const tp1 = time.highRes();
            present_us += metrics.ticksToUs(tp1 - tp0, freq);
            if (!frame_ok) {
                io.write("present_bench: theme end failed\n");
                cellCleanup(g, &gpa, raw);
                return false;
            }
            lcells += COLS * ROWS;
            lruns += 12;
            lfills += 11;
            lpresents += 1;
        }
    }
    const total_end = time.highRes();
    sample.total_us = metrics.ticksToUs(total_end - total_start, freq);

    if (opts.verify) {
        if (!verifyCellGrid(model, g)) {
            io.write("present_bench: VERIFY FAIL scenario=");
            io.write(metrics.scenarioName(sc));
            io.write("\n");
            cellCleanup(g, &gpa, raw);
            return false;
        }
    }

    if (opts.windowed) {
        var w: gfx.GfxWork = undefined;
        gfx.gfxTestWork(g, &w);
        sample.cells = lcells;
        sample.runs = w.text_runs;
        sample.presents = w.presents;
        sample.skips = w.clean_skips;
        sample.glyph_blits = w.text_glyph_blits;
        sample.glyph_hits = 0;
        sample.glyph_misses = w.text_uploads;
        sample.fills = w.fill_calls;
    } else {
        sample.cells = lcells;
        sample.runs = lruns;
        sample.presents = lpresents;
        sample.skips = lskips;
        sample.glyph_blits = 0;
        sample.glyph_hits = 0;
        sample.glyph_misses = 0;
        sample.fills = lfills;
    }
    sample.scroll_us = scroll_us;
    sample.paint_us = paint_us;
    sample.present_us = present_us;

    cellCleanup(g, &gpa, raw);
    out.* = sample;
    return true;
}

// --- Legacy pixel scenarios ------------------------------------------------

fn lockPx(g: *px.Gfx) ?px.Surface {
    return px.gfxPxLock(g) catch return null;
}

fn pixelWorkspaceCleanup(gpa: *gpa_mod.Gpa,
    img_ptr: [*]u8, lut_ptr: [*]u8) void {
    _ = gpa_mod.gpaFree(gpa, img_ptr);
    _ = gpa_mod.gpaFree(gpa, lut_ptr);
    gpa_mod.gpaDeinit(gpa);
}

fn pixelCleanup(pgx: *px.Gfx, gpa: *gpa_mod.Gpa,
    img_ptr: [*]u8, lut_ptr: [*]u8) void {
    px.gfxPxClose(pgx);
    pixelWorkspaceCleanup(gpa, img_ptr, lut_ptr);
}

fn runPixelScenario(sc: metrics.Scenario, opts: *const BenchOpts, out: *metrics.Sample) bool {
    const cfg = gpa_mod.gpaConfigTarget32();
    var gpa = gpa_mod.gpaInit(cfg) catch failGpa();
    const img_n: usize = @intCast(usize, IMG_W * IMG_H);
    const img_ptr = allocOrFail(&gpa, img_n);
    const lut_bytes: usize = 256 * @sizeOf(u16);
    const lut_ptr = allocOrFail(&gpa, lut_bytes);

    var y: u32 = 0;
    while (y < IMG_H) : (y += 1) {
        var x: u32 = 0;
        while (x < IMG_W) : (x += 1) {
            img_ptr[@intCast(usize, y * IMG_W + x)] =
                metrics.pixelImageIndex(x, y);
        }
    }
    const lut: [*]u16 = @ptrCast([*]u16, lut_ptr);
    var k: u32 = 0;
    while (k < 256) : (k += 1) {
        lut[@intCast(usize, k)] =
            metrics.pixelLutColor(@intCast(u8, k & 15));
    }
    const mem_bytes = gpaHighWater(&gpa);
    const sprite = px.Sprite{
        .w = IMG_W,
        .h = IMG_H,
        .idx = @ptrCast([*]const u8, img_ptr),
        .lut = @ptrCast([*]const u16, lut_ptr),
        .key = 255,
    };

    var pgx: *px.Gfx = undefined;
    if (opts.windowed) {
        pgx = px.gfxPxOpen("z98 present_bench px", PX_W, PX_H) catch {
            io.write("present_bench: gfxPxOpen failed\n");
            pixelWorkspaceCleanup(&gpa, img_ptr, lut_ptr);
            return false;
        };
    } else {
        pgx = px.gfxPxOpenMemory(PX_W, PX_H) catch {
            io.write("present_bench: gfxPxOpenMemory failed\n");
            pixelWorkspaceCleanup(&gpa, img_ptr, lut_ptr);
            return false;
        };
    }

    var px_presenter: []const u8 = "memory";
    var px_fallback = false;
    if (opts.windowed) {
        const info = px.gfxPxPresenterInfo(pgx);
        px_presenter = info.name;
        px_fallback = pgx.opaque.fallback;
    }
    var sample = initSample(opts, sc, px_presenter, px_fallback);
    sample.mem_bytes = mem_bytes;

    const freq = time.highResFreq();
    const total_start = time.highRes();
    var paint_us: u64 = 0;
    var present_us: u64 = 0;

    var frame: u32 = 0;
    while (frame < opts.frames) : (frame += 1) {
        const paint_start = time.highRes();
        const sf_opt = lockPx(pgx);
        if (sf_opt) |sf0| {
            var sf = sf0;
            if (sc == .pixel_pan) {
                var ox: u32 = 0;
                var oy: u32 = 0;
                metrics.pixelPanOffsets(frame, &ox, &oy);
                px.gfxPxBlitPart(pgx, 0, 0, &sprite,
                    @intCast(i32, ox), @intCast(i32, oy),
                    @intCast(i32, PX_W), @intCast(i32, PX_H));
            } else {
                var scale: u32 = 1;
                var ox: u32 = 0;
                var oy: u32 = 0;
                metrics.pixelScaleParams(frame, &scale, &ox, &oy);
                var dy: u32 = 0;
                while (dy < PX_H) : (dy += 1) {
                    const sy = oy + dy / scale;
                    const row_base: usize = @intCast(usize, dy) * @intCast(usize, sf.pitch);
                    var dx: u32 = 0;
                    while (dx < PX_W) : (dx += 1) {
                        const sx = ox + dx / scale;
                        const color = metrics.pixelLutColor(metrics.pixelImageIndex(sx, sy));
                        const off = row_base + @intCast(usize, dx * 2);
                        sf.pixels[off] = @intCast(u8, color & 255);
                        sf.pixels[off + 1] = @intCast(u8, (color >> 8) & 255);
                    }
                }
            }
            px.gfxPxUnlock(pgx);
        } else {
            io.write("present_bench: gfxPxLock failed\n");
            pixelCleanup(pgx, &gpa, img_ptr, lut_ptr);
            return false;
        }
        px.gfxPxUnlock(pgx);
        const paint_end = time.highRes();
        paint_us += metrics.ticksToUs(paint_end - paint_start, freq);

        const present_start = time.highRes();
        px.gfxPxPresent(pgx, 0, 0, @intCast(i32, PX_W), @intCast(i32, PX_H));
        const present_end = time.highRes();
        present_us += metrics.ticksToUs(present_end - present_start, freq);
    }
    const total_end = time.highRes();
    sample.total_us = metrics.ticksToUs(total_end - total_start, freq);
    sample.paint_us = paint_us;
    sample.present_us = present_us;
    sample.presents = opts.frames;
    if (opts.windowed) sample.fallback = pgx.opaque.fallback;

    if (opts.verify and !opts.windowed) {
        const expected = metrics.modelPixelOutcome(sc, opts.frames);
        const dump = px.gfxPxDump(pgx);
        if (dump.len != @intCast(usize, PX_W * PX_H * 2) or
            metrics.hashBytes(dump) != expected.hash) {
            io.write("present_bench: VERIFY FAIL scenario=");
            io.write(metrics.scenarioName(sc));
            io.write("\n");
            pixelCleanup(pgx, &gpa, img_ptr, lut_ptr);
            return false;
        }
    }

    pixelCleanup(pgx, &gpa, img_ptr, lut_ptr);
    out.* = sample;
    return true;
}

// --- Shared cell scenarios (std_cell + shared std_gfx presenter) -----------

fn sharedCellWorkspaceCleanup(gpa: *gpa_mod.Gpa, raw_model: [*]u8,
    raw_front: [*]u8, raw_back: [*]u8) void {
    _ = gpa_mod.gpaFree(gpa, raw_model);
    _ = gpa_mod.gpaFree(gpa, raw_front);
    _ = gpa_mod.gpaFree(gpa, raw_back);
    gpa_mod.gpaDeinit(gpa);
}

fn sharedCellCleanup(g: *gfx.Gfx, gpa: *gpa_mod.Gpa, raw_model: [*]u8,
    raw_front: [*]u8, raw_back: [*]u8) void {
    gfx.gfxClose(g);
    sharedCellWorkspaceCleanup(gpa, raw_model, raw_front, raw_back);
}

fn sharedPaintBase(surface: *scell.Surface) void {
    scell.surfaceClear(surface, 0);
    scell.surfaceFillRect(surface, 0, 0, @intCast(i32, COLS), 1, 0, 1);
    scell.surfaceDrawText(surface, 1, 0, metrics.headerText(), 0, 1);
    var row: u32 = 2;
    while (row <= 11) : (row += 1) {
        scell.surfaceDrawText(surface, 2, @intCast(i32, row),
            metrics.docLine(row), 7, 0);
    }
    scell.surfaceFillRect(surface, 0, 19, @intCast(i32, COLS), 1, 0, 7);
    scell.surfaceDrawText(surface, 1, 19, metrics.statusBaseText(), 0, 7);
}

fn sharedPaintFullFrame(surface: *scell.Surface, frame: u32) void {
    scell.surfaceClear(surface, 0);
    scell.surfaceFillRect(surface, 0, 0, @intCast(i32, COLS), 1, 0, 1);
    scell.surfaceDrawText(surface, 1, 0, metrics.headerText(), 0, 1);
    var row: u32 = 2;
    while (row <= 11) : (row += 1) {
        scell.surfaceDrawText(surface, 2, @intCast(i32, row),
            metrics.docLine(row), 7, 0);
    }
    scell.surfaceFillRect(surface, 0, 19, @intCast(i32, COLS), 1, 0, 7);
    var sbuf: [80]u8 = undefined;
    const st = metrics.fullStatusText(frame, sbuf[0..]);
    scell.surfaceDrawText(surface, 1, 19, st, 0, 7);
}

fn sharedPaintScrollExposed(surface: *scell.Surface, frame: u32) void {
    var slot: u32 = 0;
    while (slot < metrics.SCROLL_DY) : (slot += 1) {
        var lbuf: [80]u8 = undefined;
        const line = metrics.scrollLineText(frame, slot, lbuf[0..]);
        const row = metrics.SCROLL_Y + metrics.SCROLL_H -
            metrics.SCROLL_DY + slot;
        scell.surfaceFillRect(surface, @intCast(i32, metrics.SCROLL_X),
            @intCast(i32, row), @intCast(i32, metrics.SCROLL_W), 1, 0, 0);
        scell.surfaceDrawText(surface, @intCast(i32, metrics.SCROLL_X),
            @intCast(i32, row), line, 14, 0);
    }
}

fn sharedPaintModelScrollRect(surface: *scell.Surface,
    cells: []const metrics.ModelCell) void {
    const y1: u32 = metrics.SCROLL_Y + metrics.SCROLL_H;
    const x1: u32 = metrics.SCROLL_X + metrics.SCROLL_W;
    const cols: u32 = @intCast(u32, surface.cols);
    var yy: u32 = metrics.SCROLL_Y;
    while (yy < y1) : (yy += 1) {
        var xx: u32 = metrics.SCROLL_X;
        while (xx < x1) : (xx += 1) {
            const mi: usize = @intCast(usize, yy * COLS + xx);
            const si: usize = @intCast(usize, yy * cols + xx);
            if (mi < cells.len and si < surface.back.len) {
                surface.back[si] = scell.Cell{
                    .ch = cells[mi].ch,
                    .fg = cells[mi].fg,
                    .bg = cells[mi].bg,
                    .attr = 0,
                };
            }
        }
    }
}

fn verifySharedCellGrid(model: []const metrics.ModelCell,
    surface: *scell.Surface, g: *gfx.Gfx) bool {
    var expbuf: [1408]u8 = undefined;
    const exp = metrics.modelCellDumpGrid(model, COLS, ROWS, expbuf[0..]) orelse return false;
    var actbuf: [1408]u8 = undefined;
    const n = scell.surfaceDumpCells(surface, actbuf[0..]);
    const act = actbuf[0..n];
    if (!sameBytes(exp, act)) return false;
    if (metrics.hashBytes(exp) != metrics.hashBytes(act)) return false;
    const gact = gfx.gfxDumpGrid(g);
    if (!sameBytes(exp, gact)) return false;
    return metrics.hashBytes(exp) == metrics.hashBytes(gact);
}

fn sharedCellPresenter(g: *gfx.Gfx, windowed: bool,
    presenter: *[]const u8, fallback: *bool) void {
    const info = gfx.gfxPresenterInfo(g);
    presenter.* = info.name;
    if (windowed) {
        fallback.* = gfx.gfxPresenterFallback(g);
    } else {
        fallback.* = false;
    }
}

fn runSharedCellScenario(sc: metrics.Scenario, opts: *const BenchOpts,
    out: *metrics.Sample) bool {
    const cfg = gpa_mod.gpaConfigTarget32();
    var gpa = gpa_mod.gpaInit(cfg) catch failGpa();
    const raw_model = allocOrFail(&gpa, CELL_N * @sizeOf(metrics.ModelCell));
    const model = @ptrCast([*]metrics.ModelCell, raw_model)[0..CELL_N];
    metrics.modelBase(model, COLS, ROWS);
    const raw_front = allocOrFail(&gpa, CELL_N * @sizeOf(scell.Cell));
    const raw_back = allocOrFail(&gpa, CELL_N * @sizeOf(scell.Cell));
    const front = @ptrCast([*]scell.Cell, raw_front)[0..CELL_N];
    const back = @ptrCast([*]scell.Cell, raw_back)[0..CELL_N];
    var surface: scell.Surface = undefined;
    if (!scell.surfaceInit(&surface, front, back,
        @intCast(u16, COLS), @intCast(u16, ROWS))) {
        io.write("present_bench: surfaceInit failed\n");
        sharedCellWorkspaceCleanup(&gpa, raw_model, raw_front, raw_back);
        return false;
    }
    const mem_bytes = gpaHighWater(&gpa);

    if (opts.windowed and !cli.eq(opts.presenter, "auto")) {
        setGfxPresenterEnv(opts.presenter);
    }

    var g: *gfx.Gfx = undefined;
    if (opts.windowed) {
        g = gfx.gfxOpen("z98 present_bench shared cell", COLS, ROWS) catch {
            io.write("present_bench: shared gfxOpen failed\n");
            sharedCellWorkspaceCleanup(&gpa, raw_model, raw_front, raw_back);
            return false;
        };
    } else {
        g = gfx.gfxOpenMemory(COLS, ROWS) catch {
            io.write("present_bench: shared gfxOpenMemory failed\n");
            sharedCellWorkspaceCleanup(&gpa, raw_model, raw_front, raw_back);
            return false;
        };
    }

    // Drain startup/focus events; prime through the shared CellSink and
    // consume the first-present flag, then reset presenter counters.
    var ev: gfx.Event = undefined;
    while (gfx.gfxPollEvent(g, &ev)) {}
    var sink: present.CellSink = undefined;
    gfx.gfxCellSink(g, &sink);
    sharedPaintBase(&surface);
    scell.surfaceInvalidateAll(&surface);
    if (!sink.present_fn(sink.ctx, &surface)) {
        io.write("present_bench: shared priming present failed\n");
        sharedCellCleanup(g, &gpa, raw_model, raw_front, raw_back);
        return false;
    }
    gfx.gfxTestWorkReset(g);
    var cell_cw: u32 = 0;
    var cell_ch: u32 = 0;
    gfx.gfxCharSize(g, &cell_cw, &cell_ch);

    var presenter: []const u8 = "memory";
    var fallback = false;
    sharedCellPresenter(g, opts.windowed, &presenter, &fallback);

    var sample = initSample(opts, sc, presenter, fallback);
    sample.mem_bytes = mem_bytes;

    const freq = time.highResFreq();
    const total_start = time.highRes();
    var scroll_us: u64 = 0;
    var paint_us: u64 = 0;
    var present_us: u64 = 0;

    var f: u32 = 0;
    while (f < opts.frames) : (f += 1) {
        if (sc == .cell_typing) {
            const changed = metrics.modelTypingFrame(model, COLS, ROWS, f);
            if (changed) {
                const col = metrics.typingCol(f);
                const ch = metrics.typingChar(f);
                var one: [1]u8 = undefined;
                one[0] = ch;
                const t0 = time.highRes();
                scell.surfaceDrawText(&surface, @intCast(i32, col),
                    @intCast(i32, metrics.EDIT_ROW), one[0..], 14, 0);
                const t1 = time.highRes();
                paint_us += metrics.ticksToUs(t1 - t0, freq);
                const tp0 = time.highRes();
                const ok = sink.present_fn(sink.ctx, &surface);
                const tp1 = time.highRes();
                present_us += metrics.ticksToUs(tp1 - tp0, freq);
                if (!ok) {
                    io.write("present_bench: shared typing present failed\n");
                    sharedCellCleanup(g, &gpa, raw_model, raw_front, raw_back);
                    return false;
                }
            } else {
                const tp0 = time.highRes();
                const ok = sink.present_fn(sink.ctx, &surface);
                const tp1 = time.highRes();
                present_us += metrics.ticksToUs(tp1 - tp0, freq);
                if (!ok) {
                    io.write("present_bench: shared typing skip failed\n");
                    sharedCellCleanup(g, &gpa, raw_model, raw_front, raw_back);
                    return false;
                }
            }
        } else if (sc == .cell_mouse_move) {
            var mx: u32 = 0;
            var my: u32 = 0;
            metrics.mouseMoveCell(f, &mx, &my);
            const t0 = time.highRes();
            var ok = true;
            if (opts.windowed) {
                ok = dispatchMouseMove(g, mx, my, cell_cw, cell_ch);
            }
            const t1 = time.highRes();
            paint_us += metrics.ticksToUs(t1 - t0, freq);
            if (!ok) {
                io.write("present_bench: shared mouse-move dispatch failed\n");
                sharedCellCleanup(g, &gpa, raw_model, raw_front, raw_back);
                return false;
            }
            const tp0 = time.highRes();
            ok = sink.present_fn(sink.ctx, &surface);
            const tp1 = time.highRes();
            present_us += metrics.ticksToUs(tp1 - tp0, freq);
            if (!ok) {
                io.write("present_bench: shared mouse-move present failed\n");
                sharedCellCleanup(g, &gpa, raw_model, raw_front, raw_back);
                return false;
            }
        } else if (sc == .cell_idle) {
            const tp0 = time.highRes();
            const ok = sink.present_fn(sink.ctx, &surface);
            const tp1 = time.highRes();
            present_us += metrics.ticksToUs(tp1 - tp0, freq);
            if (!ok) {
                io.write("present_bench: shared idle present failed\n");
                sharedCellCleanup(g, &gpa, raw_model, raw_front, raw_back);
                return false;
            }
        } else if (sc == .cell_scroll) {
            metrics.modelScrollFrame(model, COLS, ROWS, f);
            const ts0 = time.highRes();
            const scrolled = sink.scroll_fn(sink.ctx, &surface,
                @intCast(i32, metrics.SCROLL_X), @intCast(i32, metrics.SCROLL_Y),
                @intCast(i32, metrics.SCROLL_W), @intCast(i32, metrics.SCROLL_H),
                -@intCast(i32, metrics.SCROLL_DY));
            const ts1 = time.highRes();
            scroll_us += metrics.ticksToUs(ts1 - ts0, freq);
            const t0 = time.highRes();
            if (scrolled) {
                sharedPaintScrollExposed(&surface, f);
            } else {
                sharedPaintBase(&surface);
                sharedPaintModelScrollRect(&surface, model);
            }
            const t1 = time.highRes();
            paint_us += metrics.ticksToUs(t1 - t0, freq);
            const tp0 = time.highRes();
            const ok = sink.present_fn(sink.ctx, &surface);
            const tp1 = time.highRes();
            present_us += metrics.ticksToUs(tp1 - tp0, freq);
            if (!ok) {
                io.write("present_bench: shared scroll present failed\n");
                sharedCellCleanup(g, &gpa, raw_model, raw_front, raw_back);
                return false;
            }
        } else if (sc == .cell_full) {
            metrics.modelFullFrame(model, COLS, ROWS, f);
            const t0 = time.highRes();
            sharedPaintFullFrame(&surface, f);
            scell.surfaceInvalidateAll(&surface);
            const t1 = time.highRes();
            paint_us += metrics.ticksToUs(t1 - t0, freq);
            const tp0 = time.highRes();
            const ok = sink.present_fn(sink.ctx, &surface);
            const tp1 = time.highRes();
            present_us += metrics.ticksToUs(tp1 - tp0, freq);
            if (!ok) {
                io.write("present_bench: shared full present failed\n");
                sharedCellCleanup(g, &gpa, raw_model, raw_front, raw_back);
                return false;
            }
        } else if (sc == .cell_theme) {
            metrics.modelBase(model, COLS, ROWS);
            const theme_code = metrics.themeForFrame(f);
            const t0 = time.highRes();
            var ok = gfx.gfxSetTheme(g, gfxThemeFromCode(theme_code));
            if (ok) sharedPaintBase(&surface);
            const t1 = time.highRes();
            paint_us += metrics.ticksToUs(t1 - t0, freq);
            if (!ok) {
                io.write("present_bench: shared theme paint failed\n");
                sharedCellCleanup(g, &gpa, raw_model, raw_front, raw_back);
                return false;
            }
            const tp0 = time.highRes();
            ok = sink.present_fn(sink.ctx, &surface);
            const tp1 = time.highRes();
            present_us += metrics.ticksToUs(tp1 - tp0, freq);
            if (!ok) {
                io.write("present_bench: shared theme present failed\n");
                sharedCellCleanup(g, &gpa, raw_model, raw_front, raw_back);
                return false;
            }
        }
    }
    const total_end = time.highRes();
    sample.total_us = metrics.ticksToUs(total_end - total_start, freq);

    if (opts.verify) {
        if (!verifySharedCellGrid(model, &surface, g)) {
            io.write("present_bench: VERIFY FAIL scenario=");
            io.write(metrics.scenarioName(sc));
            io.write("\n");
            sharedCellCleanup(g, &gpa, raw_model, raw_front, raw_back);
            return false;
        }
    }

    var pst: present.PresenterStats = undefined;
    gfx.gfxPresenterStats(g, &pst);
    sample.cells = pst.changed_cells;
    sample.runs = pst.cell_runs;
    sample.presents = pst.presents;
    sample.skips = pst.clean_skips;
    sample.glyph_blits = pst.glyph_blits;
    sample.glyph_hits = pst.glyph_cache_hits;
    sample.glyph_misses = pst.glyph_cache_misses;
    sample.fills = pst.fill_calls;
    sample.scroll_us = scroll_us;
    sample.paint_us = paint_us;
    sample.present_us = present_us;

    sharedCellCleanup(g, &gpa, raw_model, raw_front, raw_back);
    out.* = sample;
    return true;
}

// --- Shared pixel scenarios (RGB32 + shared damage/stats/scaled present) ---

fn rgb32From565(c: u16) u32 {
    const r5: u32 = @intCast(u32, (c >> 11) & 31);
    const g6: u32 = @intCast(u32, (c >> 5) & 63);
    const b5: u32 = @intCast(u32, c & 31);
    const r8: u32 = (r5 << 3) | (r5 >> 2);
    const g8: u32 = (g6 << 2) | (g6 >> 4);
    const b8: u32 = (b5 << 3) | (b5 >> 2);
    return (r8 << 16) | (g8 << 8) | b8;
}

fn rgb565FromRgb32(v: u32) u16 {
    const r8: u32 = (v >> 16) & 255;
    const g8: u32 = (v >> 8) & 255;
    const b8: u32 = v & 255;
    const r5: u32 = r8 >> 3;
    const g6: u32 = g8 >> 2;
    const b5: u32 = b8 >> 3;
    return @intCast(u16, (r5 << 11) | (g6 << 5) | b5);
}

fn hashPixel565(color: u16, h_in: u32) u32 {
    var h = h_in;
    h = (h ^ @intCast(u32, color & 255)) *% 16777619;
    h = (h ^ @intCast(u32, (color >> 8) & 255)) *% 16777619;
    return h;
}

fn sharedPixelWorkspaceCleanup(gpa: *gpa_mod.Gpa, raw_lut: [*]u8) void {
    _ = gpa_mod.gpaFree(gpa, raw_lut);
    gpa_mod.gpaDeinit(gpa);
}

fn sharedPixelCleanup(pgx: *px.Gfx, gpa: *gpa_mod.Gpa,
    raw_lut: [*]u8) void {
    px.gfxPxClose(pgx);
    sharedPixelWorkspaceCleanup(gpa, raw_lut);
}

fn sharedPixelVerify(sc: metrics.Scenario, frames: u32,
    pgx: *px.Gfx) bool {
    const dump = px.gfxPxDump(pgx);
    const need: usize = @intCast(usize, PX_W * PX_H * 4);
    if (dump.len != need) return false;
    const expected = metrics.modelPixelOutcome(sc, frames);

    var last_scale: u32 = 1;
    var last_ox: u32 = 0;
    var last_oy: u32 = 0;
    if (sc == .pixel_scale and frames > 0) {
        metrics.pixelScaleParams(frames - 1, &last_scale, &last_ox, &last_oy);
    }
    _ = last_ox;
    _ = last_oy;

    var h: u32 = 2166136261;
    var y: u32 = 0;
    while (y < PX_H) : (y += 1) {
        var x: u32 = 0;
        while (x < PX_W) : (x += 1) {
            var sx: u32 = x;
            var sy: u32 = y;
            if (sc == .pixel_scale) {
                sx = x / last_scale;
                sy = y / last_scale;
            }
            const off: usize = @intCast(usize, (sy * PX_W + sx) * 4);
            const v: u32 = @intCast(u32, dump[off]) |
                (@intCast(u32, dump[off + 1]) << 8) |
                (@intCast(u32, dump[off + 2]) << 16) |
                (@intCast(u32, dump[off + 3]) << 24);
            h = hashPixel565(rgb565FromRgb32(v), h);
        }
    }
    return h == expected.hash;
}

fn runSharedPixelScenario(sc: metrics.Scenario, opts: *const BenchOpts,
    out: *metrics.Sample) bool {
    const cfg = gpa_mod.gpaConfigTarget32();
    var gpa = gpa_mod.gpaInit(cfg) catch failGpa();
    const lut_n: usize = 256;
    const raw_lut = allocOrFail(&gpa, lut_n * @sizeOf(u32));
    const lut32: [*]u32 = @ptrCast([*]u32, raw_lut);
    var k: u32 = 0;
    while (k < 256) : (k += 1) {
        lut32[@intCast(usize, k)] =
            rgb32From565(metrics.pixelLutColor(@intCast(u8, k & 15)));
    }
    const mem_bytes = gpaHighWater(&gpa);

    if (opts.windowed and !cli.eq(opts.presenter, "auto")) {
        setGfxPresenterEnv(opts.presenter);
    }

    var pgx: *px.Gfx = undefined;
    if (opts.windowed) {
        pgx = px.gfxPxOpenRgb32("z98 present_bench shared px", PX_W, PX_H) catch {
            io.write("present_bench: shared gfxPxOpenRgb32 failed\n");
            sharedPixelWorkspaceCleanup(&gpa, raw_lut);
            return false;
        };
    } else {
        pgx = px.gfxPxOpenRgb32Memory(PX_W, PX_H) catch {
            io.write("present_bench: shared gfxPxOpenRgb32Memory failed\n");
            sharedPixelWorkspaceCleanup(&gpa, raw_lut);
            return false;
        };
    }

    const info = px.gfxPxPresenterInfo(pgx);
    var px_fallback = false;
    if (opts.windowed) px_fallback = pgx.opaque.fallback;
    var sample = initSample(opts, sc, info.name, px_fallback);
    sample.mem_bytes = mem_bytes;

    const freq = time.highResFreq();
    const total_start = time.highRes();
    var paint_us: u64 = 0;
    var present_us: u64 = 0;

    var frame: u32 = 0;
    while (frame < opts.frames) : (frame += 1) {
        var scale: u32 = 1;
        var ox: u32 = 0;
        var oy: u32 = 0;
        if (sc == .pixel_pan) {
            metrics.pixelPanOffsets(frame, &ox, &oy);
        } else {
            metrics.pixelScaleParams(frame, &scale, &ox, &oy);
        }

        const paint_start = time.highRes();
        const lock_opt = px.gfxPxRgb32Lock(pgx);
        if (lock_opt) |slice0| {
            var slice = slice0;
            var y: u32 = 0;
            while (y < PX_H) : (y += 1) {
                var x: u32 = 0;
                while (x < PX_W) : (x += 1) {
                    const idx: usize = @intCast(usize,
                        metrics.pixelImageIndex(ox + x, oy + y));
                    slice[@intCast(usize, y * PX_W + x)] = lut32[idx];
                }
            }
            px.gfxPxDamage(pgx, 0, 0, @intCast(i32, PX_W), @intCast(i32, PX_H));
            px.gfxPxRgb32Unlock(pgx);
        } else {
            io.write("present_bench: shared gfxPxRgb32Lock failed\n");
            sharedPixelCleanup(pgx, &gpa, raw_lut);
            return false;
        }
        const paint_end = time.highRes();
        paint_us += metrics.ticksToUs(paint_end - paint_start, freq);

        const present_start = time.highRes();
        var present_ok = false;
        if (sc == .pixel_pan) {
            present_ok = px.gfxPxPresentScaled(pgx, 1, 0);
        } else {
            present_ok = px.gfxPxPresentScaled(pgx,
                @intCast(u8, scale), 0);
        }
        const present_end = time.highRes();
        present_us += metrics.ticksToUs(present_end - present_start, freq);
        if (!present_ok) {
            io.write("present_bench: shared gfxPxPresentScaled failed\n");
            sharedPixelCleanup(pgx, &gpa, raw_lut);
            return false;
        }
    }
    const total_end = time.highRes();
    sample.total_us = metrics.ticksToUs(total_end - total_start, freq);
    sample.paint_us = paint_us;
    sample.present_us = present_us;

    var pst: present.PresenterStats = undefined;
    px.gfxPxPresenterStats(pgx, &pst);
    sample.presents = pst.presents;
    sample.skips = pst.clean_skips;
    if (opts.windowed) sample.fallback = pgx.opaque.fallback;

    if (opts.verify and !opts.windowed) {
        if (!sharedPixelVerify(sc, opts.frames, pgx)) {
            io.write("present_bench: VERIFY FAIL scenario=");
            io.write(metrics.scenarioName(sc));
            io.write("\n");
            sharedPixelCleanup(pgx, &gpa, raw_lut);
            return false;
        }
    }

    sharedPixelCleanup(pgx, &gpa, raw_lut);
    out.* = sample;
    return true;
}

fn verifySample(sc: metrics.Scenario, s: *const metrics.Sample) bool {
    if (sc == .cell_mouse_move or sc == .cell_idle) {
        return s.presents == 0 and s.cells == 0 and s.runs == 0 and s.skips > 0;
    }
    if (metrics.scenarioIsCell(sc)) {
        return s.presents > 0 and s.cells > 0;
    }
    return s.presents > 0;
}

// --- D3D7 single-glyph alignment harness (Task D1) -------------------------

fn printCellMetrics(prefix: []const u8, g: *gfx.Gfx) void {
    var cw: u32 = 0;
    var ch: u32 = 0;
    var bw: u32 = 0;
    var bh: u32 = 0;
    gfx.gfxCharSize(g, &cw, &ch);
    gfx.gfxBufferSize(g, &bw, &bh);
    io.write(prefix);
    io.write(" metrics cw=");
    io.printInt(@intCast(i32, cw));
    io.write(" ch=");
    io.printInt(@intCast(i32, ch));
    io.write(" buffer=");
    io.printInt(@intCast(i32, bw));
    io.write("x");
    io.printInt(@intCast(i32, bh));
    io.write(" cell_range=1..8x1..16 atlas_metrics_ok=");
    if (present.d3d7CellMetricsOk(cw, ch)) {
        io.write("1\n");
    } else {
        io.write("0\n");
    }
}

fn writeHex4(v: u16) void {
    const digits: []const u8 = "0123456789abcdef";
    var buf: [4]u8 = undefined;
    var i: u32 = 0;
    while (i < 4) : (i += 1) {
        const shift: u5 = @intCast(u5, (3 - i) * 4);
        const nib: usize = @intCast(usize,
            (@intCast(u32, v) >> shift) & 15);
        buf[@intCast(usize, i)] = digits[nib];
    }
    io.write(buf[0..]);
}

fn writeHex16(v: u16) void {
    io.write("0x");
    writeHex4(v);
}

fn writeHexByte(v: u8) void {
    const digits: []const u8 = "0123456789abcdef";
    const v32: u32 = @intCast(u32, v);
    var buf: [2]u8 = undefined;
    buf[0] = digits[@intCast(usize, (v32 >> @intCast(u5, 4)) & 15)];
    buf[1] = digits[@intCast(usize, v32 & 15)];
    io.write("0x");
    io.write(buf[0..]);
}

fn alignFail(msg: []const u8) void {
    io.write("present_bench d3d7-align: ");
    io.write(msg);
    io.write("\n");
    os.exit(1);
}

fn runD3d7Align() void {
    const cols: u32 = 4;
    const rows: u32 = 2;
    setGfxPresenterEnv("glyph");
    const g = gfx.gfxOpen("z98 present_bench d3d7 align", cols, rows) catch {
        alignFail("unavailable (gfxOpen)");
        return;
    };
    printCellMetrics("present_bench d3d7-align:", g);
    var cw: u32 = 0;
    var ch: u32 = 0;
    gfx.gfxCharSize(g, &cw, &ch);
    if (!present.d3d7CellMetricsOk(cw, ch)) {
        gfx.gfxClose(g);
        alignFail("failed (cell metrics)");
        return;
    }
    const st = gfx.gfxNativeState(g);
    if (@ptrToInt(st.hwnd) == 0 or @ptrToInt(st.dd7) == 0 or
        @ptrToInt(st.primary) == 0) {
        gfx.gfxClose(g);
        alignFail("unavailable (no DirectDraw7 window)");
        return;
    }
    var bw: u32 = 0;
    var bh: u32 = 0;
    gfx.gfxBufferSize(g, &bw, &bh);
    const glyph_x: i32 = 8;
    const glyph_y: i32 = 8;
    if (bw < @intCast(u32, glyph_x + @intCast(i32, cw)) or
        bh < @intCast(u32, glyph_y + @intCast(i32, ch))) {
        gfx.gfxClose(g);
        alignFail("failed (client too small)");
        return;
    }
    const cfg = gfx_d3d7.D3d7Config{
        .hwnd = st.hwnd,
        .ddraw7 = st.dd7,
        .primary = st.primary,
        .client_w = bw,
        .client_h = bh,
        .atlas_w = 1024,
        .atlas_h = 32,
        .cell_w = @intCast(u16, cw),
        .cell_h = @intCast(u16, ch),
    };
    const d = gfx_d3d7.d3d7Open(&cfg) catch |err| {
        gfx.gfxClose(g);
        if (err == error.Unavailable) {
            alignFail("unavailable (d3d7Open)");
        } else if (err == error.DeviceFailed) {
            alignFail("failed (device)");
        } else if (err == error.SurfaceFailed) {
            alignFail("failed (surface/atlas)");
        } else {
            alignFail("failed (out of memory)");
        }
        return;
    };
    if (gfx_d3d7.d3d7Lost(d)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        alignFail("failed (device lost on open)");
        return;
    }
    const mask = gfx_d3d7.d3d7AtlasMask(d);
    if (mask.len != 4096) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        alignFail("failed (atlas mask unavailable)");
        return;
    }
    const glyph: u8 = 'A';
    const rect = present.d3d7AtlasGlyphActiveRect(glyph, cw, ch);
    if (!present.d3d7MaskRectHasContrast(mask, 128, rect)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        alignFail("failed (degenerate atlas mask)");
        return;
    }
    const fg_ref: u32 = 0x0000FFFF;
    const bg_ref: u32 = 0x00000000;
    var out: [256]u8 = undefined;
    if (!gfx_d3d7.d3d7AlignGlyph(d, glyph, fg_ref, bg_ref, glyph_x, glyph_y,
        out[0..], 16)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        alignFail("failed (render/present/readback)");
        return;
    }
    const fg565 = present.d3d7Rgb565(fg_ref);
    const bg565 = present.d3d7Rgb565(bg_ref);
    var mismatches: u32 = 0;
    var mask_on: u32 = 0;
    var mask_off: u32 = 0;
    var got_fg565: u32 = 0;
    var got_bg565: u32 = 0;
    var got_other: u32 = 0;
    var first_x: u32 = 0;
    var first_y: u32 = 0;
    var first_want: u16 = 0;
    var first_got: u16 = 0;
    var y: u32 = 0;
    while (y < ch) : (y += 1) {
        const my: usize = @intCast(usize, rect.y + y);
        const mbase: usize = my * 128;
        var x: u32 = 0;
        while (x < cw) : (x += 1) {
            const mx: usize = @intCast(usize, rect.x + x);
            const mbyte: u8 = mask[mbase + (mx >> 3)];
            const on: bool = (@intCast(u32, mbyte) &
                (0x80 >> @intCast(u32, mx & 7))) != 0;
            if (on) {
                mask_on += 1;
            } else {
                mask_off += 1;
            }
            const want: u16 = if (on) fg565 else bg565;
            const off: usize = @intCast(usize, y * 16 + x * 2);
            const got: u16 = @intCast(u16,
                @intCast(u32, out[off]) | (@intCast(u32, out[off + 1]) << 8));
            if (got == fg565) {
                got_fg565 += 1;
            } else if (got == bg565) {
                got_bg565 += 1;
            } else {
                got_other += 1;
            }
            if (got != want) {
                if (mismatches == 0) {
                    first_x = x;
                    first_y = y;
                    first_want = want;
                    first_got = got;
                }
                mismatches += 1;
            }
        }
    }
    if (mismatches != 0) {
        io.write("present_bench d3d7-align: FAIL glyph=A mismatches=");
        io.printInt(@intCast(i32, mismatches));
        io.write(" first=");
        io.printInt(@intCast(i32, first_x));
        io.write(",");
        io.printInt(@intCast(i32, first_y));
        io.write(" mask_on=");
        io.printInt(@intCast(i32, mask_on));
        io.write(" mask_off=");
        io.printInt(@intCast(i32, mask_off));
        io.write(" got_fg565=");
        io.printInt(@intCast(i32, got_fg565));
        io.write(" got_bg565=");
        io.printInt(@intCast(i32, got_bg565));
        io.write(" got_other=");
        io.printInt(@intCast(i32, got_other));
        io.write(" first_expected=");
        writeHex16(first_want);
        io.write(" first_got=");
        writeHex16(first_got);
        io.write(" fg565=");
        writeHex16(fg565);
        io.write(" bg565=");
        writeHex16(bg565);
        io.write("\n");
        var dy: u32 = 0;
        while (dy < ch) : (dy += 1) {
            io.write("present_bench d3d7-align: diag row=");
            io.printInt(@intCast(i32, dy));
            io.write(" mask=");
            var dmask: [8]u8 = undefined;
            const dmy: usize = @intCast(usize, rect.y + dy);
            const dmbase: usize = dmy * 128;
            var dx: u32 = 0;
            while (dx < cw) : (dx += 1) {
                const dmx: u32 = rect.x + dx;
                const dmbyte: u8 = mask[dmbase + (dmx >> 3)];
                const don = (@intCast(u32, dmbyte) &
                    (0x80 >> (dmx & 7))) != 0;
                dmask[@intCast(usize, dx)] = if (don) '1' else '0';
            }
            io.write(dmask[0..@intCast(usize, cw)]);
            io.write(" got=");
            dx = 0;
            while (dx < cw) : (dx += 1) {
                const doff: usize = @intCast(usize, dy * 16 + dx * 2);
                const dgot: u16 = @intCast(u16,
                    @intCast(u32, out[doff]) |
                    (@intCast(u32, out[doff + 1]) << 8));
                writeHex4(dgot);
            }
            io.write("\n");
        }
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        os.exit(1);
        return;
    }
    gfx_d3d7.d3d7Close(d);
    gfx.gfxClose(g);
    io.write("present_bench d3d7-align: ok glyph=A ");
    io.printInt(@intCast(i32, cw));
    io.write("x");
    io.printInt(@intCast(i32, ch));
    io.write(" pixel-exact\n");
}

// --- D3D7 batched cell pixel-equivalence harness (Task D2) -----------------

var g_cell_check_out: [8192]u8 = undefined;

fn cellCheckFail(msg: []const u8) void {
    io.write("present_bench d3d7-cell-check: ");
    io.write(msg);
    io.write("\n");
    os.exit(1);
}

fn runD3d7CellCheck() void {
    const cols: u32 = 8;
    const rows: u32 = 4;
    setGfxPresenterEnv("glyph");
    const g = gfx.gfxOpen("z98 present_bench d3d7 cell check", cols, rows) catch {
        cellCheckFail("unavailable (gfxOpen)");
        return;
    };
    printCellMetrics("present_bench d3d7-cell-check:", g);
    var cw: u32 = 0;
    var ch: u32 = 0;
    gfx.gfxCharSize(g, &cw, &ch);
    if (!present.d3d7CellMetricsOk(cw, ch)) {
        gfx.gfxClose(g);
        cellCheckFail("failed (cell metrics)");
        return;
    }
    const width: u32 = cols * cw;
    const height: u32 = rows * ch;
    const st = gfx.gfxNativeState(g);
    if (@ptrToInt(st.hwnd) == 0 or @ptrToInt(st.dd7) == 0 or
        @ptrToInt(st.primary) == 0) {
        gfx.gfxClose(g);
        cellCheckFail("unavailable (no DirectDraw7 window)");
        return;
    }
    var bw: u32 = 0;
    var bh: u32 = 0;
    gfx.gfxBufferSize(g, &bw, &bh);
    if (bw < width or bh < height) {
        gfx.gfxClose(g);
        cellCheckFail("failed (client too small)");
        return;
    }
    const cfg = gfx_d3d7.D3d7Config{
        .hwnd = st.hwnd,
        .ddraw7 = st.dd7,
        .primary = st.primary,
        .client_w = bw,
        .client_h = bh,
        .atlas_w = 1024,
        .atlas_h = 32,
        .cell_w = @intCast(u16, cw),
        .cell_h = @intCast(u16, ch),
    };
    const d = gfx_d3d7.d3d7Open(&cfg) catch |err| {
        gfx.gfxClose(g);
        if (err == error.Unavailable) {
            cellCheckFail("unavailable (d3d7Open)");
        } else if (err == error.DeviceFailed) {
            cellCheckFail("failed (device)");
        } else if (err == error.SurfaceFailed) {
            cellCheckFail("failed (surface/atlas)");
        } else {
            cellCheckFail("failed (out of memory)");
        }
        return;
    };
    if (gfx_d3d7.d3d7Lost(d)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        cellCheckFail("failed (device lost on open)");
        return;
    }
    const mask = gfx_d3d7.d3d7AtlasMask(d);
    if (mask.len != 4096) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        cellCheckFail("failed (atlas mask unavailable)");
        return;
    }

    var palette: [16]u32 = undefined;
    var pi: usize = 0;
    while (pi < 16) : (pi += 1) {
        palette[pi] = gfx_d3d7.d3d7CellPaletteRgb(d, @intCast(u8, pi));
    }

    var front: [64]scell.Cell = undefined;
    var back: [64]scell.Cell = undefined;
    var surf: scell.Surface = undefined;
    if (!scell.surfaceInit(&surf, front[0..], back[0..],
        @intCast(u16, cols), @intCast(u16, rows))) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        cellCheckFail("failed (surface init)");
        return;
    }
    scell.surfaceClear(&surf, 0);
    scell.surfaceFillRect(&surf, 0, 0, 8, 1, 0, 1);
    scell.surfaceDrawText(&surf, 0, 0, "A B", 3, 1);
    scell.surfaceFillRect(&surf, 0, 1, 8, 1, 14, 2);
    scell.surfaceDrawText(&surf, 1, 1, "XYZ", 14, 2);
    scell.surfaceFillRect(&surf, 0, 2, 8, 1, 15, 4);
    scell.surfaceDrawText(&surf, 0, 2, "hi!?", 3, 4);
    scell.surfaceFillRect(&surf, 0, 3, 8, 1, 1, 7);
    scell.surfaceDrawText(&surf, 0, 3, "01234567", 1, 7);

    var runs: [32]scell.Run = undefined;
    var rects: [32]scell.Rect = undefined;
    var dmg: scell.Damage = undefined;
    scell.surfaceInvalidateAll(&surf);
    if (!scell.surfaceDiff(&surf, runs[0..], rects[0..], &dmg) or
        dmg.overflow or dmg.run_count == 0 or dmg.rect_count == 0) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        cellCheckFail("failed (surface diff)");
        return;
    }
    if (!gfx_d3d7.d3d7CellBegin(d)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        cellCheckFail("failed (cell begin)");
        return;
    }
    if (!gfx_d3d7.d3d7CellRuns(d, runs[0..dmg.run_count],
        @intCast(u16, cols), @intCast(u16, rows))) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        cellCheckFail("failed (cell runs)");
        return;
    }
    if (!gfx_d3d7.d3d7CellEnd(d)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        cellCheckFail("failed (cell end/present)");
        return;
    }
    if (!gfx_d3d7.d3d7ReadTarget(d, 0, 0, width, height,
        g_cell_check_out[0..], width * 2)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        cellCheckFail("failed (target readback)");
        return;
    }

    var mismatches: u32 = 0;
    var mismatch_fg: u32 = 0;
    var mismatch_bg: u32 = 0;
    var first_cell_x: u32 = 0;
    var first_cell_y: u32 = 0;
    var first_px: u32 = 0;
    var first_py: u32 = 0;
    var first_want: u16 = 0;
    var first_got: u16 = 0;
    var first_ch: u8 = 0;
    var first_bg: u8 = 0;
    var first_fg: u8 = 0;
    var first_bg565: u16 = 0;
    var first_fg565: u16 = 0;
    var cy: u32 = 0;
    while (cy < @intCast(u32, rows)) : (cy += 1) {
        var cx: u32 = 0;
        while (cx < @intCast(u32, cols)) : (cx += 1) {
            const ci: usize = @intCast(usize, cy * @intCast(u32, cols) + cx);
            const cell = surf.back[ci];
            const has_glyph = cell.ch != ' ';
            var rect = present.D3d7AtlasRect{ .x = 0, .y = 0, .w = 0, .h = 0 };
            if (has_glyph) {
                rect = present.d3d7AtlasGlyphActiveRect(cell.ch, cw, ch);
            }
            const bg565 = present.d3d7Rgb565(palette[@intCast(usize, cell.bg & 15)]);
            const fg565 = present.d3d7Rgb565(palette[@intCast(usize, cell.fg & 15)]);
            var cpy: u32 = 0;
            while (cpy < ch) : (cpy += 1) {
                const my: usize = @intCast(usize, rect.y + cpy);
                const mbase: usize = my * 128;
                var cpx: u32 = 0;
                while (cpx < cw) : (cpx += 1) {
                    var on = false;
                    if (has_glyph) {
                        const mx: u32 = rect.x + cpx;
                        const mbyte: u8 = mask[mbase + (mx >> 3)];
                        on = (@intCast(u32, mbyte) &
                            (0x80 >> (mx & 7))) != 0;
                    }
                    const want: u16 = if (on) fg565 else bg565;
                    const pxx: u32 = cx * cw + cpx;
                    const pyy: u32 = cy * ch + cpy;
                    const off: usize = @intCast(usize,
                        (pyy * width + pxx) * 2);
                    const got: u16 = @intCast(u16,
                        @intCast(u32, g_cell_check_out[off]) |
                        (@intCast(u32, g_cell_check_out[off + 1]) << 8));
                    if (got != want) {
                        if (mismatches == 0) {
                            first_cell_x = cx;
                            first_cell_y = cy;
                            first_px = cpx;
                            first_py = cpy;
                            first_want = want;
                            first_got = got;
                            first_ch = cell.ch;
                            first_bg = cell.bg & 15;
                            first_fg = cell.fg & 15;
                            first_bg565 = bg565;
                            first_fg565 = fg565;
                        }
                        if (on) {
                            mismatch_fg += 1;
                        } else {
                            mismatch_bg += 1;
                        }
                        mismatches += 1;
                    }
                }
            }
        }
    }
    if (mismatches != 0) {
        io.write("present_bench d3d7-cell-check: FAIL cells=8x4 mismatches=");
        io.printInt(@intCast(i32, mismatches));
        io.write(" cell=");
        io.printInt(@intCast(i32, first_cell_x));
        io.write(",");
        io.printInt(@intCast(i32, first_cell_y));
        io.write(" pixel=");
        io.printInt(@intCast(i32, first_px));
        io.write(",");
        io.printInt(@intCast(i32, first_py));
        io.write(" mismatch_fg=");
        io.printInt(@intCast(i32, mismatch_fg));
        io.write(" mismatch_bg=");
        io.printInt(@intCast(i32, mismatch_bg));
        io.write(" first_expected=");
        writeHex16(first_want);
        io.write(" first_got=");
        writeHex16(first_got);
        io.write(" first_char=");
        writeHexByte(first_ch);
        io.write(" first_bg=");
        io.printInt(@intCast(i32, first_bg));
        io.write(" first_fg=");
        io.printInt(@intCast(i32, first_fg));
        io.write(" first_bg565=");
        writeHex16(first_bg565);
        io.write(" first_fg565=");
        writeHex16(first_fg565);
        io.write("\n");
        const diag_ci: usize = @intCast(usize,
            first_cell_y * @intCast(u32, cols) + first_cell_x);
        const diag_cell = surf.back[diag_ci];
        const diag_has_glyph = diag_cell.ch != ' ';
        var diag_rect = present.D3d7AtlasRect{ .x = 0, .y = 0, .w = 0, .h = 0 };
        if (diag_has_glyph) {
            diag_rect = present.d3d7AtlasGlyphActiveRect(diag_cell.ch, cw, ch);
        }
        var dcpy: u32 = 0;
        while (dcpy < ch) : (dcpy += 1) {
            io.write("present_bench d3d7-cell-check: diag cell=");
            io.printInt(@intCast(i32, first_cell_x));
            io.write(",");
            io.printInt(@intCast(i32, first_cell_y));
            io.write(" row=");
            io.printInt(@intCast(i32, dcpy));
            io.write(" mask=");
            var dmask: [8]u8 = undefined;
            const dmy: usize = @intCast(usize, diag_rect.y + dcpy);
            const dmbase: usize = dmy * 128;
            var dcpx: u32 = 0;
            while (dcpx < cw) : (dcpx += 1) {
                var don = false;
                if (diag_has_glyph) {
                    const dmx: u32 = diag_rect.x + dcpx;
                    const dmbyte: u8 = mask[dmbase + (dmx >> 3)];
                    don = (@intCast(u32, dmbyte) &
                        (0x80 >> (dmx & 7))) != 0;
                }
                dmask[@intCast(usize, dcpx)] = if (don) '1' else '0';
            }
            io.write(dmask[0..@intCast(usize, cw)]);
            io.write(" got=");
            dcpx = 0;
            while (dcpx < cw) : (dcpx += 1) {
                const dpxx: u32 = first_cell_x * cw + dcpx;
                const dpyy: u32 = first_cell_y * ch + dcpy;
                const doff: usize = @intCast(usize,
                    (dpyy * width + dpxx) * 2);
                const dgot: u16 = @intCast(u16,
                    @intCast(u32, g_cell_check_out[doff]) |
                    (@intCast(u32, g_cell_check_out[doff + 1]) << 8));
                writeHex4(dgot);
            }
            io.write("\n");
        }
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        os.exit(1);
        return;
    }
    gfx_d3d7.d3d7Close(d);
    gfx.gfxClose(g);
    io.write("present_bench d3d7-cell-check: ok cells=8x4 pixel-exact\n");
}

// --- D3D7 GPU scroll / fallback integration diagnostic (Task D4) -----------

const SCC_COLS: u32 = 12;
const SCC_ROWS: u32 = 8;
const SCC_CELLS: usize = 96;
var g_scroll_check_out: [24576]u8 = undefined;
var g_scc_front: [SCC_CELLS]scell.Cell = undefined;
var g_scc_back: [SCC_CELLS]scell.Cell = undefined;
var g_scc_cw: u32 = 8;
var g_scc_ch: u32 = 16;

const SCC_INITIAL = [_][]const u8{
    "init0abcd", "init1efgh", "init2ijkl", "init3mnop",
    "init4qrst", "init5uvwx", "init6yz01", "init72345",
};
const SCC_FINAL1 = [_][]const u8{
    "init3mnop", "init4qrst", "init5uvwx", "init6yz01",
    "init72345", "new5abcde", "new6fghij", "new7klmno",
};
const SCC_FINAL2 = [_][]const u8{
    "init3mnop", "init4qrst", "init5uvwx", "init6yz01",
    "init72345", "top5abcde", "new5abcde", "new6fghij",
};
const SCC_GUTTER = [_][]const u8{
    " 1|", " 2|", " 3|", " 4|", " 5|", " 6|", " 7|", " 8|",
};

fn scrollCheckFail(msg: []const u8) void {
    io.write("present_bench d3d7-scroll-check: ");
    io.write(msg);
    io.write("\n");
    os.exit(1);
}

fn sccPaintGutter(surf: *scell.Surface) void {
    var y: u32 = 0;
    while (y < SCC_ROWS) : (y += 1) {
        scell.surfaceDrawText(surf, 0, @intCast(i32, y),
            SCC_GUTTER[@intCast(usize, y)], 7, 1);
    }
}

fn sccPaintOverlays(surf: *scell.Surface) void {
    scell.surfaceDrawText(surf, 9, 0, "OVR", 0, 4);
    scell.surfaceDrawText(surf, 5, 1, "SEL", 0, 6);
}

fn sccPaintRows(surf: *scell.Surface, rows: []const []const u8) void {
    scell.surfaceClear(surf, 0);
    var y: u32 = 0;
    while (y < SCC_ROWS) : (y += 1) {
        scell.surfaceDrawText(surf, 3, @intCast(i32, y),
            rows[@intCast(usize, y)], 14, 0);
    }
    sccPaintGutter(surf);
    sccPaintOverlays(surf);
}

fn sccBuildRef(surf: *scell.Surface, rows: []const []const u8) bool {
    if (!scell.surfaceInit(surf, g_scc_front[0..], g_scc_back[0..],
        @intCast(u16, SCC_COLS), @intCast(u16, SCC_ROWS))) return false;
    sccPaintRows(surf, rows);
    scell.surfaceCommit(surf);
    return true;
}

fn sccCellsEqual(a: *const scell.Surface, b: *const scell.Surface) bool {
    const n: usize = @intCast(usize, a.cols) * @intCast(usize, a.rows);
    if (n != SCC_CELLS) return false;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const ca = a.front[i];
        const cb = b.front[i];
        if (ca.ch != cb.ch or ca.fg != cb.fg or ca.bg != cb.bg or
            ca.attr != cb.attr) return false;
    }
    return true;
}

fn sccRenderLeaf(d: gfx_d3d7.D3d7, surf: *scell.Surface) bool {
    var runs: [128]scell.Run = undefined;
    var rects: [32]scell.Rect = undefined;
    var dmg: scell.Damage = undefined;
    if (!scell.surfaceDiff(surf, runs[0..], rects[0..], &dmg)) return false;
    if (!gfx_d3d7.d3d7CellBegin(d)) return false;
    if (dmg.run_count != 0) {
        if (!gfx_d3d7.d3d7CellRuns(d, runs[0..dmg.run_count],
            @intCast(u16, SCC_COLS), @intCast(u16, SCC_ROWS))) return false;
    }
    if (!gfx_d3d7.d3d7CellEnd(d)) return false;
    scell.surfaceCommit(surf);
    return true;
}

fn sccVerifyTarget(d: gfx_d3d7.D3d7, surf: *const scell.Surface,
    mask: []const u8, palette: []const u32) bool {
    const width: u32 = SCC_COLS * g_scc_cw;
    const height: u32 = SCC_ROWS * g_scc_ch;
    if (!gfx_d3d7.d3d7ReadTarget(d, 0, 0, width, height,
        g_scroll_check_out[0..], width * 2)) return false;
    var mismatches: u32 = 0;
    var cy: u32 = 0;
    while (cy < SCC_ROWS) : (cy += 1) {
        var cx: u32 = 0;
        while (cx < SCC_COLS) : (cx += 1) {
            const ci: usize = @intCast(usize, cy * SCC_COLS + cx);
            const cell = surf.front[ci];
            const has_glyph = cell.ch != ' ';
            var rect = present.D3d7AtlasRect{ .x = 0, .y = 0, .w = 0, .h = 0 };
            if (has_glyph) {
                rect = present.d3d7AtlasGlyphActiveRect(cell.ch,
                    g_scc_cw, g_scc_ch);
            }
            const bg565 = present.d3d7Rgb565(
                palette[@intCast(usize, cell.bg & 15)]);
            const fg565 = present.d3d7Rgb565(
                palette[@intCast(usize, cell.fg & 15)]);
            var cpy: u32 = 0;
            while (cpy < g_scc_ch) : (cpy += 1) {
                const my: usize = @intCast(usize, rect.y + cpy);
                const mbase: usize = my * 128;
                var cpx: u32 = 0;
                while (cpx < g_scc_cw) : (cpx += 1) {
                    var on = false;
                    if (has_glyph) {
                        const mx: u32 = rect.x + cpx;
                        const mbyte: u8 = mask[mbase + (mx >> 3)];
                        on = (@intCast(u32, mbyte) &
                            (0x80 >> (mx & 7))) != 0;
                    }
                    const want: u16 = if (on) fg565 else bg565;
                    const pxx: u32 = cx * g_scc_cw + cpx;
                    const pyy: u32 = cy * g_scc_ch + cpy;
                    const off: usize = @intCast(usize,
                        (pyy * width + pxx) * 2);
                    const got: u16 = @intCast(u16,
                        @intCast(u32, g_scroll_check_out[off]) |
                        (@intCast(u32, g_scroll_check_out[off + 1]) << 8));
                    if (got != want) mismatches += 1;
                }
            }
        }
    }
    return mismatches == 0;
}

fn sccDrawExposedRows(surf: *scell.Surface, rows: []const []const u8,
    y0: u32, y1: u32) void {
    var y: u32 = y0;
    while (y < y1) : (y += 1) {
        scell.surfaceDrawText(surf, 3, @intCast(i32, y),
            rows[@intCast(usize, y)], 14, 0);
    }
}

fn runD3d7ScrollCheck() void {
    setGfxPresenterEnv("glyph");
    const g = gfx.gfxOpen("z98 present_bench d3d7 scroll check", SCC_COLS,
        SCC_ROWS) catch {
        scrollCheckFail("unavailable (gfxOpen)");
        return;
    };
    printCellMetrics("present_bench d3d7-scroll-check:", g);
    var cw: u32 = 0;
    var ch: u32 = 0;
    gfx.gfxCharSize(g, &cw, &ch);
    if (!present.d3d7CellMetricsOk(cw, ch)) {
        gfx.gfxClose(g);
        scrollCheckFail("failed (cell metrics)");
        return;
    }
    g_scc_cw = cw;
    g_scc_ch = ch;
    const scc_w: u32 = SCC_COLS * cw;
    const scc_h: u32 = SCC_ROWS * ch;
    const st = gfx.gfxNativeState(g);
    if (@ptrToInt(st.hwnd) == 0 or @ptrToInt(st.dd7) == 0 or
        @ptrToInt(st.primary) == 0) {
        gfx.gfxClose(g);
        scrollCheckFail("unavailable (no DirectDraw7 window)");
        return;
    }
    var bw: u32 = 0;
    var bh: u32 = 0;
    gfx.gfxBufferSize(g, &bw, &bh);
    if (bw < scc_w or bh < scc_h) {
        gfx.gfxClose(g);
        scrollCheckFail("failed (client too small)");
        return;
    }
    const cfg = gfx_d3d7.D3d7Config{
        .hwnd = st.hwnd,
        .ddraw7 = st.dd7,
        .primary = st.primary,
        .client_w = bw,
        .client_h = bh,
        .atlas_w = 1024,
        .atlas_h = 32,
        .cell_w = @intCast(u16, cw),
        .cell_h = @intCast(u16, ch),
    };
    const d = gfx_d3d7.d3d7Open(&cfg) catch |err| {
        gfx.gfxClose(g);
        if (err == error.Unavailable) {
            scrollCheckFail("unavailable (d3d7Open)");
        } else if (err == error.DeviceFailed) {
            scrollCheckFail("failed (device)");
        } else if (err == error.SurfaceFailed) {
            scrollCheckFail("failed (surface/atlas)");
        } else {
            scrollCheckFail("failed (out of memory)");
        }
        return;
    };
    if (gfx_d3d7.d3d7Lost(d)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("failed (device lost on open)");
        return;
    }
    const mask = gfx_d3d7.d3d7AtlasMask(d);
    if (mask.len != 4096) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("failed (atlas mask unavailable)");
        return;
    }
    var palette: [16]u32 = undefined;
    var pi: usize = 0;
    while (pi < 16) : (pi += 1) {
        palette[pi] = gfx_d3d7.d3d7CellPaletteRgb(d, @intCast(u8, pi));
    }

    var front: [SCC_CELLS]scell.Cell = undefined;
    var back: [SCC_CELLS]scell.Cell = undefined;
    var surf: scell.Surface = undefined;
    if (!scell.surfaceInit(&surf, front[0..], back[0..],
        @intCast(u16, SCC_COLS), @intCast(u16, SCC_ROWS))) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("failed (surface init)");
        return;
    }
    sccPaintRows(&surf, SCC_INITIAL[0..]);
    scell.surfaceInvalidateAll(&surf);
    if (!sccRenderLeaf(d, &surf)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("failed (initial cell render)");
        return;
    }
    var ref: scell.Surface = undefined;
    if (!sccVerifyTarget(d, &surf, mask, palette[0..])) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("FAIL initial cell frame mismatch");
        return;
    }

    // Scroll up 3 cells; shift the target once via the copy texture and the
    // surface arrays once, repaint exposed rows plus absolute gutter/overlay/
    // selection cells, and require pixel-exact equality with a full repaint.
    if (!gfx_d3d7.d3d7CellScroll(d, 0, 0,
        @intCast(i32, SCC_COLS), @intCast(i32, SCC_ROWS), -3)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("failed (gpu scroll)");
        return;
    }
    if (!scell.surfaceScroll(&surf, 0, 0,
        @intCast(i32, SCC_COLS), @intCast(i32, SCC_ROWS), -3, 0)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("failed (surface scroll)");
        return;
    }
    sccDrawExposedRows(&surf, SCC_FINAL1[0..], 5, 8);
    sccPaintGutter(&surf);
    sccPaintOverlays(&surf);
    if (!sccRenderLeaf(d, &surf)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("failed (scroll diff render)");
        return;
    }
    if (!sccBuildRef(&ref, SCC_FINAL1[0..]) or !sccCellsEqual(&surf, &ref)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("FAIL scroll cells differ from full repaint");
        return;
    }
    if (!sccVerifyTarget(d, &surf, mask, palette[0..])) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("FAIL scroll overlays/gutter/selection mismatch");
        return;
    }

    // Clipped subrect scroll down 1 inside the bottom content rows; rows and
    // columns outside the rect must retain exact pixels while the shifted rows
    // stay pixel-exact.
    if (!gfx_d3d7.d3d7CellScroll(d, 3, 5, 9, 3, 1)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("failed (subrect gpu scroll)");
        return;
    }
    if (!scell.surfaceScroll(&surf, 3, 5, 9, 3, 1, 0)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("failed (subrect surface scroll)");
        return;
    }
    sccDrawExposedRows(&surf, SCC_FINAL2[0..], 5, 6);
    sccPaintGutter(&surf);
    sccPaintOverlays(&surf);
    if (!sccRenderLeaf(d, &surf)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("failed (subrect diff render)");
        return;
    }
    if (!sccBuildRef(&ref, SCC_FINAL2[0..]) or !sccCellsEqual(&surf, &ref)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("FAIL subrect scroll cells differ from full repaint");
        return;
    }
    if (!sccVerifyTarget(d, &surf, mask, palette[0..])) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("FAIL subrect scroll pixel mismatch");
        return;
    }

    // Invalid scroll geometry must fail cleanly and leave no stale pixels after
    // the caller's forced full rect repaint.
    if (gfx_d3d7.d3d7CellScroll(d, -1, 0, 4, 2, 1) or
        gfx_d3d7.d3d7CellScroll(d, 0, 0, 0, 2, 1)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("failed (invalid scroll accepted)");
        return;
    }
    scell.surfaceInvalidateAll(&surf);
    if (!sccRenderLeaf(d, &surf)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("failed (invalid scroll repaint)");
        return;
    }
    if (!sccVerifyTarget(d, &surf, mask, palette[0..])) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        scrollCheckFail("FAIL stale pixels after invalid scroll");
        return;
    }

    gfx_d3d7.d3d7Close(d);
    gfx.gfxClose(g);

    // Wrapper integration: transparent D3D7 cell scroll, restore full repaint,
    // and forced loss fallback to the CPU chain with full repaint equivalence.
    setGfxPresenterEnv("d3d7");
    const wg = gfx.gfxOpen("z98 present_bench d3d7 scroll wrapper", SCC_COLS,
        SCC_ROWS) catch {
        scrollCheckFail("unavailable (wrapper gfxOpen)");
        return;
    };
    var ev: gfx.Event = undefined;
    while (gfx.gfxPollEvent(wg, &ev)) {}
    const winfo = gfx.gfxPresenterInfo(wg);
    if (@enumToInt(winfo.kind) != 3 or gfx.gfxPresenterFallback(wg)) {
        gfx.gfxClose(wg);
        scrollCheckFail("failed (wrapper presenter selection)");
        return;
    }
    var wfront: [SCC_CELLS]scell.Cell = undefined;
    var wback: [SCC_CELLS]scell.Cell = undefined;
    var wsurf: scell.Surface = undefined;
    if (!scell.surfaceInit(&wsurf, wfront[0..], wback[0..],
        @intCast(u16, SCC_COLS), @intCast(u16, SCC_ROWS))) {
        gfx.gfxClose(wg);
        scrollCheckFail("failed (wrapper surface init)");
        return;
    }
    sccPaintRows(&wsurf, SCC_INITIAL[0..]);
    scell.surfaceInvalidateAll(&wsurf);
    if (!gfx.gfxPresentCells(wg, &wsurf)) {
        gfx.gfxClose(wg);
        scrollCheckFail("failed (wrapper initial present)");
        return;
    }
    if (!gfx.gfxScrollCells(wg, &wsurf, 0, 0,
        @intCast(i32, SCC_COLS), @intCast(i32, SCC_ROWS), -3)) {
        gfx.gfxClose(wg);
        scrollCheckFail("failed (wrapper gpu scroll)");
        return;
    }
    sccDrawExposedRows(&wsurf, SCC_FINAL1[0..], 5, 8);
    sccPaintGutter(&wsurf);
    sccPaintOverlays(&wsurf);
    if (!gfx.gfxPresentCells(wg, &wsurf) or
        !sccBuildRef(&ref, SCC_FINAL1[0..]) or !sccCellsEqual(&wsurf, &ref)) {
        gfx.gfxClose(wg);
        scrollCheckFail("FAIL wrapper scroll equivalence");
        return;
    }
    var pst: present.PresenterStats = undefined;
    gfx.gfxPresenterStats(wg, &pst);
    if (pst.scroll_calls == 0 or pst.scroll_ok == 0) {
        gfx.gfxClose(wg);
        scrollCheckFail("failed (wrapper scroll counters)");
        return;
    }
    const wbefore = pst;
    _ = gfx.gfxCellRestore(wg);
    if (!gfx.gfxPresentCells(wg, &wsurf)) {
        gfx.gfxClose(wg);
        scrollCheckFail("failed (wrapper restore present)");
        return;
    }
    gfx.gfxPresenterStats(wg, &pst);
    if (pst.forced_presents != wbefore.forced_presents + 1 or
        !sccCellsEqual(&wsurf, &ref)) {
        gfx.gfxClose(wg);
        scrollCheckFail("failed (wrapper restore full repaint)");
        return;
    }
    const pre_loss = pst;
    const whwnd = gfx.gfxNativeState(wg).hwnd;
    var wbw: u32 = 0;
    var wbh: u32 = 0;
    gfx.gfxBufferSize(wg, &wbw, &wbh);
    const wleaf = gfx_d3d7.d3d7CurrentFor(whwnd, wbw, wbh) orelse {
        gfx.gfxClose(wg);
        scrollCheckFail("failed (wrapper leaf handle)");
        return;
    };
    gfx_d3d7.d3d7Close(wleaf);
    if (gfx.gfxScrollCells(wg, &wsurf, 0, 0,
        @intCast(i32, SCC_COLS), @intCast(i32, SCC_ROWS), -2)) {
        gfx.gfxClose(wg);
        scrollCheckFail("failed (scroll succeeded after forced loss)");
        return;
    }
    if (!sccCellsEqual(&wsurf, &ref)) {
        gfx.gfxClose(wg);
        scrollCheckFail("FAIL failed scroll shifted surface");
        return;
    }
    sccPaintRows(&wsurf, SCC_FINAL2[0..]);
    if (!gfx.gfxPresentCells(wg, &wsurf)) {
        gfx.gfxClose(wg);
        scrollCheckFail("failed (fallback present)");
        return;
    }
    const finfo = gfx.gfxPresenterInfo(wg);
    if (@enumToInt(finfo.kind) == 3 or !gfx.gfxPresenterFallback(wg) or
        !sccBuildRef(&ref, SCC_FINAL2[0..]) or !sccCellsEqual(&wsurf, &ref)) {
        gfx.gfxClose(wg);
        scrollCheckFail("FAIL fallback full repaint equivalence");
        return;
    }
    gfx.gfxPresenterStats(wg, &pst);
    if (pst.presents == 0 or
        pst.forced_presents != pre_loss.forced_presents + 1 or
        pst.changed_cells < pre_loss.changed_cells + @intCast(u32, SCC_CELLS)) {
        gfx.gfxClose(wg);
        scrollCheckFail("failed (fallback full repaint counters)");
        return;
    }
    const fbefore = pst;
    _ = gfx.gfxCellRestore(wg);
    if (!gfx.gfxPresentCells(wg, &wsurf)) {
        gfx.gfxClose(wg);
        scrollCheckFail("failed (fallback restore present)");
        return;
    }
    gfx.gfxPresenterStats(wg, &pst);
    if (pst.forced_presents != fbefore.forced_presents + 1 or
        !sccCellsEqual(&wsurf, &ref)) {
        gfx.gfxClose(wg);
        scrollCheckFail("failed (fallback restore full repaint)");
        return;
    }
    gfx.gfxClose(wg);
    io.write("present_bench d3d7-scroll-check: ok scroll=cell-overlays-gutter-selection pixel-exact fallback=full-repaint\n");
}

// --- D3D7 pixel texture/update/scaling/readback harness (Task D3) ----------

// Non-POT source dimensions force the D3D7 leaf's texture capability path to
// allocate a POT texture and map UVs through the actual texture dimensions.
const D3D7_PIX_W: u32 = 10;
const D3D7_PIX_H: u32 = 5;

var g_px_check_src: [256]u8 = undefined;
var g_px_check_out: [4096]u8 = undefined;
var g_px_primary_out: [128]u8 = undefined;

fn pixelCheckFail(msg: []const u8) void {
    io.write("present_bench d3d7-pixel-check: ");
    io.write(msg);
    io.write("\n");
    os.exit(1);
}

fn pixCheck565(x: u32, y: u32) u16 {
    const r: u32 = (x * 3 + 1) & 31;
    const g: u32 = (y * 5 + 2) & 63;
    const b: u32 = (x + y * 3 + 7) & 31;
    return @intCast(u16, (r << 11) | (g << 5) | b);
}

fn pixCheckAlt565(x: u32, y: u32) u16 {
    const r: u32 = (x * 5 + 9) & 31;
    const g: u32 = (y * 7 + 11) & 63;
    const b: u32 = (x * 2 + y + 3) & 31;
    return @intCast(u16, (r << 11) | (g << 5) | b);
}

// Arbitrary 24-bit RGB32 values intentionally include low bits that a 565
// target would truncate, so exact RGB32 readback proves format matching.
fn pixCheck32(x: u32, y: u32) u32 {
    const r: u32 = (x * 37 + y * 13 + 0x45) & 255;
    const g: u32 = (x * 17 + y * 29 + 0x7B) & 255;
    const b: u32 = (x * 23 + y * 41 + 0xA3) & 255;
    return (r << 16) | (g << 8) | b;
}

fn pixCheckAlt32(x: u32, y: u32) u32 {
    const r: u32 = (x * 53 + y * 19 + 0x1D) & 255;
    const g: u32 = (x * 31 + y * 43 + 0x93) & 255;
    const b: u32 = (x * 11 + y * 59 + 0xC7) & 255;
    return (r << 16) | (g << 8) | b;
}

fn pixCheckRgb32Non565(v: u32) bool {
    const c = rgb565FromRgb32(v);
    return rgb32From565(c) != v;
}

fn pixCheckFill(format: u8, pitch: u32) void {
    var y: u32 = 0;
    while (y < D3D7_PIX_H) : (y += 1) {
        const row: usize = @intCast(usize, y) * @intCast(usize, pitch);
        var x: u32 = 0;
        while (x < D3D7_PIX_W) : (x += 1) {
            if (format == 0) {
                const c = pixCheck565(x, y);
                const off = row + @intCast(usize, x * 2);
                g_px_check_src[off] = @intCast(u8, c & 255);
                g_px_check_src[off + 1] = @intCast(u8, (c >> 8) & 255);
            } else {
                const v = pixCheck32(x, y);
                const off = row + @intCast(usize, x * 4);
                g_px_check_src[off] = @intCast(u8, v & 255);
                g_px_check_src[off + 1] = @intCast(u8, (v >> 8) & 255);
                g_px_check_src[off + 2] = @intCast(u8, (v >> 16) & 255);
                g_px_check_src[off + 3] = 0;
            }
        }
    }
}

fn pixCheckPatchAlt(format: u8, pitch: u32) void {
    var y: u32 = 1;
    while (y < 3) : (y += 1) {
        const row: usize = @intCast(usize, y) * @intCast(usize, pitch);
        var x: u32 = 2;
        while (x < 5) : (x += 1) {
            if (format == 0) {
                const c = pixCheckAlt565(x, y);
                const off = row + @intCast(usize, x * 2);
                g_px_check_src[off] = @intCast(u8, c & 255);
                g_px_check_src[off + 1] = @intCast(u8, (c >> 8) & 255);
            } else {
                const v = pixCheckAlt32(x, y);
                const off = row + @intCast(usize, x * 4);
                g_px_check_src[off] = @intCast(u8, v & 255);
                g_px_check_src[off + 1] = @intCast(u8, (v >> 8) & 255);
                g_px_check_src[off + 2] = @intCast(u8, (v >> 16) & 255);
                g_px_check_src[off + 3] = 0;
            }
        }
    }
}

fn read565At(buf: []const u8, x: u32, y: u32, stride: u32) u16 {
    const off: usize = @intCast(usize, y) * @intCast(usize, stride) +
        @intCast(usize, x * 2);
    return @intCast(u16, @intCast(u32, buf[off]) |
        (@intCast(u32, buf[off + 1]) << 8));
}

fn read32At(buf: []const u8, x: u32, y: u32, stride: u32) u32 {
    const off: usize = @intCast(usize, y) * @intCast(usize, stride) +
        @intCast(usize, x * 4);
    return @intCast(u32, buf[off]) |
        (@intCast(u32, buf[off + 1]) << 8) |
        (@intCast(u32, buf[off + 2]) << 16) |
        (@intCast(u32, buf[off + 3]) << 24);
}

fn primaryExpected565(format: u8, x: u32, y: u32) u16 {
    if (format == 0) return pixCheck565(x, y);
    return rgb565FromRgb32(pixCheck32(x, y));
}

fn diagD3d7Primary(d: gfx_d3d7.D3d7, format: u8) void {
    const stride: u32 = D3D7_PIX_W * 2;
    var w: u32 = 0;
    var h: u32 = 0;
    io.write("present_bench d3d7-primary: fmt=");
    io.write(if (format == 0) "565" else "rgb32");
    if (!gfx_d3d7.d3d7ReadPrimaryClient(d, 0, 0, D3D7_PIX_W, D3D7_PIX_H,
        g_px_primary_out[0..], stride, &w, &h)) {
        io.write(" readback=failed\n");
        return;
    }
    var mismatch: u32 = 0;
    var first_x: u32 = 0;
    var first_y: u32 = 0;
    var first_got: u16 = 0;
    var first_want: u16 = 0;
    var got00: u16 = 0;
    var want00: u16 = 0;
    var got10: u16 = 0;
    var want10: u16 = 0;
    var y: u32 = 0;
    while (y < D3D7_PIX_H and y < h) : (y += 1) {
        var x: u32 = 0;
        while (x < D3D7_PIX_W and x < w) : (x += 1) {
            const got = read565At(g_px_primary_out[0..], x, y, stride);
            const want = primaryExpected565(format, x, y);
            if (x == 0 and y == 0) {
                got00 = got;
                want00 = want;
            }
            if (x == 1 and y == 0) {
                got10 = got;
                want10 = want;
            }
            if (got != want) {
                if (mismatch == 0) {
                    first_x = x;
                    first_y = y;
                    first_got = got;
                    first_want = want;
                }
                mismatch += 1;
            }
        }
    }
    io.write(" w=");
    io.printInt(@intCast(i32, w));
    io.write(" h=");
    io.printInt(@intCast(i32, h));
    io.write(" mismatch=");
    io.printInt(@intCast(i32, mismatch));
    io.write(" first=");
    io.printInt(@intCast(i32, first_x));
    io.write(",");
    io.printInt(@intCast(i32, first_y));
    io.write(" got=");
    writeHex16(first_got);
    io.write(" want=");
    writeHex16(first_want);
    io.write(" p00got=");
    writeHex16(got00);
    io.write(" p00want=");
    writeHex16(want00);
    io.write(" p10got=");
    writeHex16(got10);
    io.write(" p10want=");
    writeHex16(want10);
    io.write("\n");
}

fn runD3d7PixelCheck() void {
    const cols: u32 = 16;
    const rows: u32 = 8;
    setGfxPresenterEnv("glyph");
    const g = gfx.gfxOpen("z98 present_bench d3d7 pixel check", cols, rows) catch {
        pixelCheckFail("unavailable (gfxOpen)");
        return;
    };
    var cw: u32 = 0;
    var ch: u32 = 0;
    gfx.gfxCharSize(g, &cw, &ch);
    if (!present.d3d7CellMetricsOk(cw, ch)) {
        gfx.gfxClose(g);
        pixelCheckFail("failed (cell metrics)");
        return;
    }
    const st = gfx.gfxNativeState(g);
    if (@ptrToInt(st.hwnd) == 0 or @ptrToInt(st.dd7) == 0 or
        @ptrToInt(st.primary) == 0) {
        gfx.gfxClose(g);
        pixelCheckFail("unavailable (no DirectDraw7 window)");
        return;
    }
    var bw: u32 = 0;
    var bh: u32 = 0;
    gfx.gfxBufferSize(g, &bw, &bh);
    if (bw < 32 or bh < 16) {
        gfx.gfxClose(g);
        pixelCheckFail("failed (client too small)");
        return;
    }
    const cfg = gfx_d3d7.D3d7Config{
        .hwnd = st.hwnd,
        .ddraw7 = st.dd7,
        .primary = st.primary,
        .client_w = bw,
        .client_h = bh,
        .atlas_w = 1024,
        .atlas_h = 32,
        .cell_w = @intCast(u16, cw),
        .cell_h = @intCast(u16, ch),
    };
    const d = gfx_d3d7.d3d7Open(&cfg) catch |err| {
        gfx.gfxClose(g);
        if (err == error.Unavailable) {
            pixelCheckFail("unavailable (d3d7Open)");
        } else if (err == error.DeviceFailed) {
            pixelCheckFail("failed (device)");
        } else if (err == error.SurfaceFailed) {
            pixelCheckFail("failed (surface/atlas)");
        } else {
            pixelCheckFail("failed (out of memory)");
        }
        return;
    };
    if (gfx_d3d7.d3d7Lost(d)) {
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        pixelCheckFail("failed (device lost on open)");
        return;
    }
    if (gfx_d3d7.d3d7PixelCreate(d, 2, D3D7_PIX_W, D3D7_PIX_H)) {
        gfx_d3d7.d3d7PixelDestroy(d);
        gfx_d3d7.d3d7Close(d);
        gfx.gfxClose(g);
        pixelCheckFail("failed (invalid format accepted)");
        return;
    }

    // 565 -> RGB32 -> 565 covers target format switching in both directions.
    var pass: u8 = 0;
    while (pass < 3) : (pass += 1) {
        const format: u8 = if (pass == 1) 1 else 0;
        const pitch: u32 = if (format == 0) 20 else 40;
        const need: usize = @intCast(usize, pitch) * D3D7_PIX_H;
        pixCheckFill(format, pitch);
        if (!gfx_d3d7.d3d7PixelCreate(d, format, D3D7_PIX_W, D3D7_PIX_H)) {
            pixelCheckFail(if (format == 0) "failed (create 565)" else "failed (create rgb32)");
            return;
        }
        if (!gfx_d3d7.d3d7PixelUpdate(d, g_px_check_src[0..need], pitch)) {
            pixelCheckFail(if (format == 0) "failed (update 565)" else "failed (update rgb32)");
            return;
        }
        if (!gfx_d3d7.d3d7PixelPresent(d, 0, 0, @intCast(i32, D3D7_PIX_W),
            @intCast(i32, D3D7_PIX_H), 0, 0, @intCast(i32, D3D7_PIX_W),
            @intCast(i32, D3D7_PIX_H), 0)) {
            pixelCheckFail(if (format == 0) "failed (present 1:1 565)" else "failed (present 1:1 rgb32)");
            return;
        }
        diagD3d7Primary(d, format);
        var is32_target = false;
        var stride_full: u32 = D3D7_PIX_W * 2;
        var full_ok = false;
        if (format == 0) {
            full_ok = gfx_d3d7.d3d7ReadTarget(d, 0, 0, D3D7_PIX_W, D3D7_PIX_H,
                g_px_check_out[0..], stride_full);
        } else if (gfx_d3d7.d3d7ReadTarget32(d, 0, 0, D3D7_PIX_W,
            D3D7_PIX_H, g_px_check_out[0..], D3D7_PIX_W * 4)) {
            is32_target = true;
            stride_full = D3D7_PIX_W * 4;
            full_ok = true;
        } else {
            full_ok = gfx_d3d7.d3d7ReadTarget(d, 0, 0, D3D7_PIX_W, D3D7_PIX_H,
                g_px_check_out[0..], stride_full);
        }
        if (!full_ok) {
            pixelCheckFail("failed (readback 1:1)");
            return;
        }
        var saw_non565 = false;
        var y: u32 = 0;
        while (y < D3D7_PIX_H) : (y += 1) {
            var x: u32 = 0;
            while (x < D3D7_PIX_W) : (x += 1) {
                if (format == 0) {
                    const got = read565At(g_px_check_out[0..], x, y, stride_full);
                    if (got != pixCheck565(x, y)) {
                        pixelCheckFail("FAIL 1:1 565 mismatch");
                        return;
                    }
                } else {
                    const want = pixCheck32(x, y);
                    if (pixCheckRgb32Non565(want)) saw_non565 = true;
                    if (is32_target) {
                        const got = read32At(g_px_check_out[0..], x, y, stride_full) &
                            0x00FFFFFF;
                        if (got != want) {
                            pixelCheckFail("FAIL 1:1 rgb32 mismatch");
                            return;
                        }
                    } else {
                        const got = read565At(g_px_check_out[0..], x, y, stride_full);
                        if (got != rgb565FromRgb32(want)) {
                            pixelCheckFail("FAIL 1:1 rgb32 mismatch");
                            return;
                        }
                    }
                }
            }
        }
        if (format == 1 and !saw_non565) {
            pixelCheckFail("FAIL rgb32 pattern was 565-representable");
            return;
        }
        if (format == 1) {
            if (!gfx_d3d7.d3d7PixelReadUnpresented32(d,
                0, 0, D3D7_PIX_W, D3D7_PIX_H,
                0, 0, D3D7_PIX_W, D3D7_PIX_H,
                g_px_check_out[0..], D3D7_PIX_W * 4)) {
                pixelCheckFail("failed (unpresented 1:1 readback)");
                return;
            }
            var exact_non565 = false;
            y = 0;
            while (y < D3D7_PIX_H) : (y += 1) {
                var x: u32 = 0;
                while (x < D3D7_PIX_W) : (x += 1) {
                    const want = pixCheck32(x, y);
                    if (pixCheckRgb32Non565(want)) exact_non565 = true;
                    const got = read32At(g_px_check_out[0..], x, y,
                        D3D7_PIX_W * 4) & 0x00FFFFFF;
                    if (got != want) {
                        pixelCheckFail("FAIL unpresented 1:1 rgb32 mismatch");
                        return;
                    }
                }
            }
            if (!exact_non565) {
                pixelCheckFail("FAIL unpresented rgb32 pattern was 565-representable");
                return;
            }
        }

        pixCheckPatchAlt(format, pitch);
        if (!gfx_d3d7.d3d7PixelUpdate(d, g_px_check_src[0..need], pitch)) {
            pixelCheckFail("failed (damage update)");
            return;
        }
        if (!gfx_d3d7.d3d7PixelPresent(d, 2, 1, 3, 2, 2, 1, 3, 2, 0)) {
            pixelCheckFail("failed (damage present)");
            return;
        }
        const stride_damage: u32 = if (format == 0) D3D7_PIX_W * 2
            else if (is32_target) D3D7_PIX_W * 4 else D3D7_PIX_W * 2;
        var damage_ok = false;
        if (format == 0) {
            damage_ok = gfx_d3d7.d3d7ReadTarget(d, 0, 0, D3D7_PIX_W,
                D3D7_PIX_H, g_px_check_out[0..], stride_damage);
        } else if (is32_target) {
            damage_ok = gfx_d3d7.d3d7ReadTarget32(d, 0, 0, D3D7_PIX_W,
                D3D7_PIX_H, g_px_check_out[0..], stride_damage);
        } else {
            damage_ok = gfx_d3d7.d3d7ReadTarget(d, 0, 0, D3D7_PIX_W,
                D3D7_PIX_H, g_px_check_out[0..], stride_damage);
        }
        if (!damage_ok) {
            pixelCheckFail("failed (damage readback)");
            return;
        }
        y = 0;
        while (y < D3D7_PIX_H) : (y += 1) {
            var x: u32 = 0;
            while (x < D3D7_PIX_W) : (x += 1) {
                const in_rect = x >= 2 and x < 5 and y >= 1 and y < 3;
                if (format == 0) {
                    const want = if (in_rect) pixCheckAlt565(x, y) else pixCheck565(x, y);
                    if (read565At(g_px_check_out[0..], x, y, stride_damage) != want) {
                        pixelCheckFail("FAIL damage rect 565 mismatch");
                        return;
                    }
                } else {
                    const want = if (in_rect) pixCheckAlt32(x, y) else pixCheck32(x, y);
                    if (is32_target) {
                        const got = read32At(g_px_check_out[0..], x, y, stride_damage) &
                            0x00FFFFFF;
                        if (got != want) {
                            pixelCheckFail("FAIL damage rect rgb32 mismatch");
                            return;
                        }
                    } else {
                        const got = read565At(g_px_check_out[0..], x, y, stride_damage);
                        if (got != rgb565FromRgb32(want)) {
                            pixelCheckFail("FAIL damage rect rgb32 mismatch");
                            return;
                        }
                    }
                }
            }
        }
        if (format == 1) {
            if (!gfx_d3d7.d3d7PixelReadUnpresented32(d,
                0, 0, D3D7_PIX_W, D3D7_PIX_H,
                0, 0, D3D7_PIX_W, D3D7_PIX_H,
                g_px_check_out[0..], D3D7_PIX_W * 4)) {
                pixelCheckFail("failed (unpresented damage readback)");
                return;
            }
            y = 0;
            while (y < D3D7_PIX_H) : (y += 1) {
                var x: u32 = 0;
                while (x < D3D7_PIX_W) : (x += 1) {
                    const in_rect = x >= 2 and x < 5 and y >= 1 and y < 3;
                    const want = if (in_rect) pixCheckAlt32(x, y) else pixCheck32(x, y);
                    const got = read32At(g_px_check_out[0..], x, y,
                        D3D7_PIX_W * 4) & 0x00FFFFFF;
                    if (got != want) {
                        pixelCheckFail("FAIL unpresented damage rgb32 mismatch");
                        return;
                    }
                }
            }
        }

        pixCheckFill(format, pitch);
        if (!gfx_d3d7.d3d7PixelUpdate(d, g_px_check_src[0..need], pitch)) {
            pixelCheckFail("failed (scale update)");
            return;
        }
        var scale: u8 = 1;
        while (scale <= 4) : (scale += 1) {
            const dw: u32 = D3D7_PIX_W * @intCast(u32, scale);
            const dh: u32 = D3D7_PIX_H * @intCast(u32, scale);
            if (!gfx_d3d7.d3d7PixelPresent(d, 0, 0, @intCast(i32, dw),
                @intCast(i32, dh), 0, 0, @intCast(i32, D3D7_PIX_W),
                @intCast(i32, D3D7_PIX_H), 0)) {
                pixelCheckFail("failed (scaled present)");
                return;
            }
            const stride: u32 = if (format == 0) dw * 2
                else if (is32_target) dw * 4 else dw * 2;
            var read_ok = false;
            if (format == 0) {
                read_ok = gfx_d3d7.d3d7ReadTarget(d, 0, 0, dw, dh,
                    g_px_check_out[0..], stride);
            } else if (is32_target) {
                read_ok = gfx_d3d7.d3d7ReadTarget32(d, 0, 0, dw, dh,
                    g_px_check_out[0..], stride);
            } else {
                read_ok = gfx_d3d7.d3d7ReadTarget(d, 0, 0, dw, dh,
                    g_px_check_out[0..], stride);
            }
            if (!read_ok) {
                pixelCheckFail("failed (scaled readback)");
                return;
            }
            y = 0;
            while (y < dh) : (y += 1) {
                var x: u32 = 0;
                while (x < dw) : (x += 1) {
                    const sx = x / @intCast(u32, scale);
                    const sy = y / @intCast(u32, scale);
                    if (format == 0) {
                        if (read565At(g_px_check_out[0..], x, y, stride) !=
                            pixCheck565(sx, sy)) {
                            pixelCheckFail("FAIL scaled nearest 565 mismatch");
                            return;
                        }
                    } else if (is32_target) {
                        const got = read32At(g_px_check_out[0..], x, y, stride) &
                            0x00FFFFFF;
                        if (got != pixCheck32(sx, sy)) {
                            pixelCheckFail("FAIL scaled nearest rgb32 mismatch");
                            return;
                        }
                    } else {
                        const got = read565At(g_px_check_out[0..], x, y, stride);
                        if (got != rgb565FromRgb32(pixCheck32(sx, sy))) {
                            pixelCheckFail("FAIL scaled nearest rgb32 mismatch");
                            return;
                        }
                    }
                }
            }
            if (format == 1) {
                if (!gfx_d3d7.d3d7PixelReadUnpresented32(d,
                    0, 0, dw, dh,
                    0, 0, D3D7_PIX_W, D3D7_PIX_H,
                    g_px_check_out[0..], dw * 4)) {
                    pixelCheckFail("failed (unpresented scaled readback)");
                    return;
                }
                y = 0;
                while (y < dh) : (y += 1) {
                    var x: u32 = 0;
                    while (x < dw) : (x += 1) {
                        const sx = x / @intCast(u32, scale);
                        const sy = y / @intCast(u32, scale);
                        const got = read32At(g_px_check_out[0..], x, y,
                            dw * 4) & 0x00FFFFFF;
                        if (got != pixCheck32(sx, sy)) {
                            pixelCheckFail("FAIL unpresented scaled rgb32 mismatch");
                            return;
                        }
                    }
                }
            }
        }
        if (gfx_d3d7.d3d7PixelPresent(d, 0, 0, @intCast(i32, D3D7_PIX_W),
            @intCast(i32, D3D7_PIX_H), 0, 0, @intCast(i32, D3D7_PIX_W),
            @intCast(i32, D3D7_PIX_H), 1) or
            gfx_d3d7.d3d7PixelPresent(d, 0, 0, @intCast(i32, D3D7_PIX_W),
            @intCast(i32, D3D7_PIX_H), 0, 0, @intCast(i32, D3D7_PIX_W),
            @intCast(i32, D3D7_PIX_H), 2)) {
            pixelCheckFail("failed (unapproved filter accepted)");
            return;
        }
        gfx_d3d7.d3d7PixelDestroy(d);
    }
    gfx_d3d7.d3d7Close(d);
    gfx.gfxClose(g);
    io.write("present_bench d3d7-pixel-check: ok formats=565,rgb32 scales=1..4 pixel-exact\n");
}

// --- D3D7 pixel wrapper integration diagnostic (Task D3) -------------------
// Drives the public gfxPx* wrapper against the real D3D7 presenter: presented
// primary-matched RGB32 target (565 conversion on 565 primary or exact 32bpp on
// 32bpp primary), unpresented 32bpp BGRX exactness helper for non-565 values,
// 1:1/damage/scaled present, restore full repaint, forced present/update failure
// fallback, and shared attached cell+pixel reuse with external shared-state
// resize invalidation.

const D3D7_WRAP_W: u32 = 32;
const D3D7_WRAP_H: u32 = 16;
var g_wrap_out: [4096]u8 = undefined;

fn wrapFail(msg: []const u8) void {
    io.write("present_bench d3d7-px-wrapper-check: ");
    io.write(msg);
    io.write("\n");
    os.exit(1);
}

fn wrapFill32(g: *px.Gfx, alt: bool) bool {
    const lock_opt = px.gfxPxRgb32Lock(g);
    if (lock_opt) |slice0| {
        var slice = slice0;
        if (slice.len < @intCast(usize, D3D7_WRAP_W * D3D7_WRAP_H)) {
            px.gfxPxRgb32Unlock(g);
            return false;
        }
        var y: u32 = 0;
        while (y < D3D7_WRAP_H) : (y += 1) {
            var x: u32 = 0;
            while (x < D3D7_WRAP_W) : (x += 1) {
                slice[@intCast(usize, y * D3D7_WRAP_W + x)] =
                    if (alt) pixCheckAlt32(x, y) else pixCheck32(x, y);
            }
        }
        px.gfxPxRgb32Unlock(g);
        return true;
    }
    return false;
}

fn wrapPatchAlt32(g: *px.Gfx) bool {
    const lock_opt = px.gfxPxRgb32Lock(g);
    if (lock_opt) |slice0| {
        var slice = slice0;
        if (slice.len < @intCast(usize, D3D7_WRAP_W * D3D7_WRAP_H)) {
            px.gfxPxRgb32Unlock(g);
            return false;
        }
        var y: u32 = 2;
        while (y < 6) : (y += 1) {
            var x: u32 = 4;
            while (x < 12) : (x += 1) {
                slice[@intCast(usize, y * D3D7_WRAP_W + x)] =
                    pixCheckAlt32(x, y);
            }
        }
        px.gfxPxRgb32Unlock(g);
        return true;
    }
    return false;
}

fn wrapVerify32(d: gfx_d3d7.D3d7, patched: bool, scaled: bool) bool {
    var presented32 = false;
    var presented_ok = false;
    if (gfx_d3d7.d3d7ReadTarget32(d, 0, 0, D3D7_WRAP_W, D3D7_WRAP_H,
        g_wrap_out[0..], D3D7_WRAP_W * 4)) {
        presented32 = true;
        presented_ok = true;
    } else if (gfx_d3d7.d3d7ReadTarget(d, 0, 0, D3D7_WRAP_W, D3D7_WRAP_H,
        g_wrap_out[0..], D3D7_WRAP_W * 2)) {
        presented32 = false;
        presented_ok = true;
    }
    if (!presented_ok) return false;
    var saw_non565 = false;
    var y: u32 = 0;
    while (y < D3D7_WRAP_H) : (y += 1) {
        var x: u32 = 0;
        while (x < D3D7_WRAP_W) : (x += 1) {
            var want: u32 = undefined;
            if (scaled) {
                const sx = x / 2;
                const sy = y / 2;
                want = pixCheck32(sx, sy);
            } else if (patched and x >= 4 and x < 12 and y >= 2 and y < 6) {
                want = pixCheckAlt32(x, y);
            } else {
                want = pixCheck32(x, y);
            }
            if (pixCheckRgb32Non565(want)) saw_non565 = true;
            if (presented32) {
                const got = read32At(g_wrap_out[0..], x, y, D3D7_WRAP_W * 4) &
                    0x00FFFFFF;
                if (got != want) return false;
            } else {
                const got = read565At(g_wrap_out[0..], x, y, D3D7_WRAP_W * 2);
                if (got != rgb565FromRgb32(want)) return false;
            }
        }
    }
    if (!saw_non565) return false;
    if (!gfx_d3d7.d3d7PixelReadUnpresented32(d, 0, 0, D3D7_WRAP_W, D3D7_WRAP_H,
        0, 0, D3D7_WRAP_W, D3D7_WRAP_H, g_wrap_out[0..], D3D7_WRAP_W * 4)) {
        return false;
    }
    var exact_non565 = false;
    y = 0;
    while (y < D3D7_WRAP_H) : (y += 1) {
        var x: u32 = 0;
        while (x < D3D7_WRAP_W) : (x += 1) {
            var want: u32 = undefined;
            if (patched and x >= 4 and x < 12 and y >= 2 and y < 6) {
                want = pixCheckAlt32(x, y);
            } else {
                want = pixCheck32(x, y);
            }
            if (pixCheckRgb32Non565(want)) exact_non565 = true;
            const got = read32At(g_wrap_out[0..], x, y, D3D7_WRAP_W * 4) &
                0x00FFFFFF;
            if (got != want) return false;
        }
    }
    return exact_non565;
}

fn wrapCell565Present(p: *px.Gfx, d: gfx_d3d7.D3d7) bool {
    const sf = px.gfxPxLock(p) catch return false;
    var y: u32 = 0;
    while (y < 4) : (y += 1) {
        const row = sf.pixels + @intCast(usize, y) * @intCast(usize, sf.pitch);
        var x: u32 = 0;
        while (x < 8) : (x += 1) {
            const c = pixCheck565(x, y);
            const off = @intCast(usize, x * 2);
            row[off] = @intCast(u8, c & 255);
            row[off + 1] = @intCast(u8, (c >> 8) & 255);
        }
    }
    px.gfxPxUnlock(p);
    px.gfxPxDamage(p, 0, 0, 8, 4);
    px.gfxPxPresent(p, 0, 0, 8, 4);
    var out: [64]u8 = undefined;
    if (!gfx_d3d7.d3d7ReadTarget(d, 0, 0, 8, 4, out[0..], 16)) return false;
    y = 0;
    while (y < 4) : (y += 1) {
        var x: u32 = 0;
        while (x < 8) : (x += 1) {
            const want = pixCheck565(x, y);
            const off: usize = @intCast(usize, y * 16 + x * 2);
            const got: u16 = @intCast(u16, @intCast(u32, out[off]) |
                (@intCast(u32, out[off + 1]) << 8));
            if (got != want) return false;
        }
    }
    return true;
}

fn runD3d7PxWrapperCheck() void {
    setGfxPresenterEnv("d3d7");
    const g = px.gfxPxOpenRgb32("z98 present_bench d3d7 px wrapper",
        D3D7_WRAP_W, D3D7_WRAP_H) catch {
        wrapFail("unavailable (gfxPxOpenRgb32)");
        return;
    };
    const hwnd = px.gfxPxWindowHandle(g);
    if (@ptrToInt(hwnd) == 0) {
        px.gfxPxClose(g);
        wrapFail("failed (window handle)");
        return;
    }
    const info = px.gfxPxPresenterInfo(g);
    if (@enumToInt(info.kind) != 3 or !cli.eq(info.name, "d3d7") or
        !info.caps.hardware_scale or info.caps.hardware_scroll or
        info.caps.glyph_cache or g.opaque.fallback or !g.opaque.d3d7_active) {
        px.gfxPxClose(g);
        wrapFail("failed (presenter selection/caps)");
        return;
    }
    const d = gfx_d3d7.d3d7CurrentFor(hwnd, D3D7_WRAP_W, D3D7_WRAP_H) orelse {
        px.gfxPxClose(g);
        wrapFail("failed (no d3d7 leaf state)");
        return;
    };
    var st: px.PresenterStats = undefined;
    px.gfxPxPresenterStats(g, &st);
    if (st.presents != 0 or st.pixel_rects != 0 or st.forced_presents != 0) {
        wrapFail("failed (fresh stats)");
        return;
    }

    if (!wrapFill32(g, false)) {
        wrapFail("failed (rgb32 fill)");
        return;
    }
    px.gfxPxDamage(g, 0, 0, @intCast(i32, D3D7_WRAP_W),
        @intCast(i32, D3D7_WRAP_H));
    px.gfxPxPresent(g, 0, 0, @intCast(i32, D3D7_WRAP_W),
        @intCast(i32, D3D7_WRAP_H));
    if (!wrapVerify32(d, false, false)) {
        wrapFail("FAIL wrapper gfxPxPresent rgb32 exact mismatch");
        return;
    }
    px.gfxPxPresenterStats(g, &st);
    if (st.presents != 1 or st.pixel_rects != 1 or st.forced_presents != 0 or
        g.opaque.damage_count != 0) {
        wrapFail("failed (1:1 stats)");
        return;
    }

    if (!wrapPatchAlt32(g)) {
        wrapFail("failed (rgb32 patch)");
        return;
    }
    var rects: [2]px.PxRect = undefined;
    rects[0] = px.PxRect{ .x = 4, .y = 2, .w = 4, .h = 4 };
    rects[1] = px.PxRect{ .x = 8, .y = 2, .w = 4, .h = 4 };
    px.gfxPxDamage(g, 4, 2, 4, 4);
    px.gfxPxDamage(g, 8, 2, 4, 4);
    px.gfxPxPresentRects(g, rects[0..]);
    if (!wrapVerify32(d, true, false)) {
        wrapFail("FAIL wrapper gfxPxPresentRects rgb32 mismatch");
        return;
    }
    px.gfxPxPresenterStats(g, &st);
    if (st.presents != 2 or st.pixel_rects != 2 or g.opaque.damage_count != 0) {
        wrapFail("failed (damage rect stats)");
        return;
    }

    if (!wrapFill32(g, false)) {
        wrapFail("failed (rgb32 scale fill)");
        return;
    }
    if (!px.gfxPxPresentScaled(g, 2, 0)) {
        wrapFail("failed (wrapper scaled present)");
        return;
    }
    if (!wrapVerify32(d, false, true)) {
        wrapFail("FAIL wrapper gfxPxPresentScaled rgb32 mismatch");
        return;
    }
    px.gfxPxPresenterStats(g, &st);
    if (st.presents != 3 or st.pixel_rects != 3) {
        wrapFail("failed (scaled stats)");
        return;
    }
    if (px.gfxPxPresentScaled(g, 2, 1)) {
        wrapFail("failed (unapproved filter accepted)");
        return;
    }

    if (!px.gfxPxTestRestore(g) or !px.gfxPxRestore(g) or
        !px.gfxPxNeedsFullRepaint(g)) {
        wrapFail("failed (restore full repaint arm)");
        return;
    }
    if (!wrapFill32(g, false)) {
        wrapFail("failed (restore fill)");
        return;
    }
    px.gfxPxDamage(g, 0, 0, @intCast(i32, D3D7_WRAP_W),
        @intCast(i32, D3D7_WRAP_H));
    px.gfxPxPresent(g, 0, 0, @intCast(i32, D3D7_WRAP_W),
        @intCast(i32, D3D7_WRAP_H));
    if (!wrapVerify32(d, false, false)) {
        wrapFail("FAIL wrapper restore rgb32 mismatch");
        return;
    }
    px.gfxPxPresenterStats(g, &st);
    if (st.presents != 4 or st.pixel_rects != 4 or st.forced_presents != 1 or
        !px.gfxPxNeedsFullRepaint(g)) {
        wrapFail("failed (restore forced stats)");
        return;
    }
    px.gfxPxClearFullRepaint(g);

    // Forced present failure: replace the leaf texture with an 8x4 texture so
    // update succeeds but the wrapper's 32x16 source rect fails bounds checks.
    if (!gfx_d3d7.d3d7PixelCreate(d, 1, 8, 4)) {
        wrapFail("failed (force present failure setup)");
        return;
    }
    px.gfxPxDamage(g, 0, 0, @intCast(i32, D3D7_WRAP_W),
        @intCast(i32, D3D7_WRAP_H));
    px.gfxPxPresent(g, 0, 0, @intCast(i32, D3D7_WRAP_W),
        @intCast(i32, D3D7_WRAP_H));
    const fail_info = px.gfxPxPresenterInfo(g);
    if (@enumToInt(fail_info.kind) != 2 or
        !cli.eq(fail_info.name, "gdi") or
        fail_info.caps.hardware_scale or
        !g.opaque.fallback or g.opaque.d3d7_active or
        !px.gfxPxNeedsFullRepaint(g) or g.opaque.damage_count != 0) {
        wrapFail("failed (present failure fallback)");
        return;
    }
    px.gfxPxPresenterStats(g, &st);
    if (st.presents != 5 or st.forced_presents != 2) {
        wrapFail("failed (present failure stats)");
        return;
    }
    px.gfxPxClearFullRepaint(g);
    px.gfxPxClose(g);

    // Forced update failure (texture disappeared) on a fresh standalone pixel.
    setGfxPresenterEnv("d3d7");
    const g2 = px.gfxPxOpenRgb32("z98 present_bench d3d7 px wrapper 2",
        D3D7_WRAP_W, D3D7_WRAP_H) catch {
        wrapFail("unavailable (gfxPxOpenRgb32 update)");
        return;
    };
    const hwnd2 = px.gfxPxWindowHandle(g2);
    const d2 = gfx_d3d7.d3d7CurrentFor(hwnd2, D3D7_WRAP_W, D3D7_WRAP_H) orelse {
        px.gfxPxClose(g2);
        wrapFail("failed (no d3d7 leaf state update)");
        return;
    };
    if (!wrapFill32(g2, false)) {
        wrapFail("failed (update fill)");
        return;
    }
    px.gfxPxDamage(g2, 0, 0, @intCast(i32, D3D7_WRAP_W),
        @intCast(i32, D3D7_WRAP_H));
    px.gfxPxPresent(g2, 0, 0, @intCast(i32, D3D7_WRAP_W),
        @intCast(i32, D3D7_WRAP_H));
    gfx_d3d7.d3d7PixelDestroy(d2);
    px.gfxPxDamage(g2, 0, 0, @intCast(i32, D3D7_WRAP_W),
        @intCast(i32, D3D7_WRAP_H));
    px.gfxPxPresent(g2, 0, 0, @intCast(i32, D3D7_WRAP_W),
        @intCast(i32, D3D7_WRAP_H));
    const up_info = px.gfxPxPresenterInfo(g2);
    if (@enumToInt(up_info.kind) != 2 or !cli.eq(up_info.name, "gdi") or
        up_info.caps.hardware_scale or !g2.opaque.fallback or
        g2.opaque.d3d7_active or !px.gfxPxNeedsFullRepaint(g2) or
        g2.opaque.damage_count != 0) {
        wrapFail("failed (update failure fallback)");
        return;
    }
    var st2: px.PresenterStats = undefined;
    px.gfxPxPresenterStats(g2, &st2);
    if (st2.presents != 2 or st2.forced_presents != 1) {
        wrapFail("failed (update failure stats)");
        return;
    }
    px.gfxPxClearFullRepaint(g2);
    px.gfxPxClose(g2);

    // Shared attached cell+pixel reuse, then external cell resize invalidates
    // the shared state and the pixel wrapper must fall back with full repaint.
    setGfxPresenterEnv("d3d7");
    const cell = gfx.gfxOpen("z98 present_bench d3d7 wrapper cell", 80, 30) catch {
        wrapFail("unavailable (cell gfxOpen)");
        return;
    };
    const cinfo = gfx.gfxPresenterInfo(cell);
    if (@enumToInt(cinfo.kind) != 3) {
        gfx.gfxClose(cell);
        wrapFail("failed (cell d3d7 selection)");
        return;
    }
    const p = px.gfxPxAttach(cell) orelse {
        gfx.gfxClose(cell);
        wrapFail("failed (attached pixel open)");
        return;
    };
    const pinfo = px.gfxPxPresenterInfo(p);
    if (@enumToInt(pinfo.kind) != 3 or !cli.eq(pinfo.name, "d3d7") or
        !pinfo.caps.hardware_scale or pinfo.caps.hardware_scroll or
        pinfo.caps.glyph_cache or p.opaque.fallback or !p.opaque.d3d7_active) {
        px.gfxPxClose(p);
        gfx.gfxClose(cell);
        wrapFail("failed (shared attached presenter)");
        return;
    }
    const cst = gfx.gfxNativeState(cell);
    const chwnd = cst.hwnd;
    const cell_w: u32 = if (cst.last_client_w != 0) cst.last_client_w else cst.cols * cst.cw;
    const cell_h: u32 = if (cst.last_client_h != 0) cst.last_client_h else cst.rows * cst.ch;
    const shared = gfx_d3d7.d3d7CurrentFor(chwnd, cell_w, cell_h) orelse {
        px.gfxPxClose(p);
        gfx.gfxClose(cell);
        wrapFail("failed (shared leaf handle)");
        return;
    };
    if (!wrapCell565Present(p, shared)) {
        px.gfxPxClose(p);
        gfx.gfxClose(cell);
        wrapFail("FAIL shared attached 565 present mismatch");
        return;
    }
    if (!gfx.gfxTestResize(cell, 81, 30)) {
        px.gfxPxClose(p);
        gfx.gfxClose(cell);
        wrapFail("failed (cell resize)");
        return;
    }
    var saw_resize = false;
    var guard: u32 = 0;
    while (guard < 64) : (guard += 1) {
        var ev: gfx.Event = undefined;
        if (!gfx.gfxPollEvent(cell, &ev)) break;
        if (ev.kind == .resize) {
            saw_resize = true;
            break;
        }
    }
    if (!saw_resize) {
        px.gfxPxClose(p);
        gfx.gfxClose(cell);
        wrapFail("failed (cell resize event)");
        return;
    }
    if (!px.gfxPxTestRestore(p) or !px.gfxPxRestore(p) or
        !px.gfxPxNeedsFullRepaint(p)) {
        px.gfxPxClose(p);
        gfx.gfxClose(cell);
        wrapFail("failed (shared restore invalidation)");
        return;
    }
    const sp_info = px.gfxPxPresenterInfo(p);
    const c_after = gfx.gfxPresenterInfo(cell);
    if (@enumToInt(sp_info.kind) != 2 or !cli.eq(sp_info.name, "gdi") or
        sp_info.caps.hardware_scale or !p.opaque.fallback or
        p.opaque.d3d7_active or @enumToInt(c_after.kind) != 3) {
        px.gfxPxClose(p);
        gfx.gfxClose(cell);
        wrapFail("failed (shared resize fallback)");
        return;
    }
    px.gfxPxClearFullRepaint(p);
    px.gfxPxClose(p);
    const c_closed = gfx.gfxPresenterInfo(cell);
    if (@enumToInt(c_closed.kind) != 3) {
        gfx.gfxClose(cell);
        wrapFail("failed (pixel close damaged shared cell d3d7)");
        return;
    }
    gfx.gfxClose(cell);
    io.write("present_bench d3d7-px-wrapper-check: ok presenter=d3d7 exact-rgb32 shared-reuse fallback-full-repaint\n");
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    setD3d7DiagEnv();

    var mode_s: []const u8 = "legacy";
    var scenario_s: []const u8 = "all";
    var frames: u32 = 30;
    var windowed = false;
    var headless = false;
    var verify = false;
    var d3d7_align = false;
    var d3d7_cell_check = false;
    var d3d7_pixel_check = false;
    var d3d7_px_wrapper_check = false;
    var d3d7_scroll_check = false;
    var presenter_s: []const u8 = "auto";

    var i: i32 = 1;
    while (i < argc) : (i += 1) {
        const a = argAt(argv, i);
        if (cli.eq(a, "--present-bench")) {
            // Accepted as a no-op for the shared per-app bench grammar.
        } else if (cli.eq(a, "--mode")) {
            if (i + 1 >= argc) failUsage("--mode requires a value");
            i += 1;
            mode_s = argAt(argv, i);
        } else if (cli.eq(a, "--scenario")) {
            if (i + 1 >= argc) failUsage("--scenario requires a value");
            i += 1;
            scenario_s = argAt(argv, i);
        } else if (cli.eq(a, "--frames")) {
            if (i + 1 >= argc) failUsage("--frames requires a value");
            i += 1;
            const parsed = cli.parseU32(argAt(argv, i));
            if (parsed) |v| {
                if (v == 0) failUsage("--frames must be a positive integer");
                frames = v;
            } else {
                failUsage("--frames must be a positive integer");
            }
        } else if (cli.eq(a, "--headless")) {
            headless = true;
        } else if (cli.eq(a, "--windowed")) {
            windowed = true;
        } else if (cli.eq(a, "--verify")) {
            verify = true;
        } else if (cli.eq(a, "--d3d7-align")) {
            d3d7_align = true;
        } else if (cli.eq(a, "--d3d7-cell-check")) {
            d3d7_cell_check = true;
        } else if (cli.eq(a, "--d3d7-pixel-check")) {
            d3d7_pixel_check = true;
        } else if (cli.eq(a, "--d3d7-px-wrapper-check")) {
            d3d7_px_wrapper_check = true;
        } else if (cli.eq(a, "--d3d7-scroll-check")) {
            d3d7_scroll_check = true;
        } else if (cli.eq(a, "--presenter")) {
            if (i + 1 >= argc) failUsage("--presenter requires a value");
            i += 1;
            presenter_s = argAt(argv, i);
        } else {
            failUsage("unknown argument");
        }
    }
    if (!cli.eq(mode_s, "legacy") and !cli.eq(mode_s, "shared")) {
        failUsage("--mode must be legacy or shared");
    }
    if (!validPresenter(presenter_s)) {
        failUsage("--presenter must be auto|gdi|glyph|memory|d3d7");
    }
    if (headless and windowed) failUsage("choose only one of --headless or --windowed");
    var diagnostic_count: u32 = 0;
    if (d3d7_align) diagnostic_count += 1;
    if (d3d7_cell_check) diagnostic_count += 1;
    if (d3d7_pixel_check) diagnostic_count += 1;
    if (d3d7_px_wrapper_check) diagnostic_count += 1;
    if (d3d7_scroll_check) diagnostic_count += 1;
    if (diagnostic_count > 1) {
        failUsage("choose only one of --d3d7-align, --d3d7-cell-check, --d3d7-pixel-check, --d3d7-px-wrapper-check, --d3d7-scroll-check");
    }
    if (d3d7_align) {
        runD3d7Align();
        return;
    }
    if (d3d7_cell_check) {
        runD3d7CellCheck();
        return;
    }
    if (d3d7_pixel_check) {
        runD3d7PixelCheck();
        return;
    }
    if (d3d7_px_wrapper_check) {
        runD3d7PxWrapperCheck();
        return;
    }
    if (d3d7_scroll_check) {
        runD3d7ScrollCheck();
        return;
    }

    var scenarios: [metrics.SCENARIO_COUNT]metrics.Scenario = undefined;
    const n = metrics.expandScenario(scenario_s, &scenarios);
    if (n == 0) failUsage("unknown --scenario (use a scenario name or all)");

    var hw: []const u8 = "unspecified";
    if (os.env("PRESENT_HARDWARE")) |v| {
        if (v.len != 0) {
            var hn: usize = v.len;
            if (hn >= g_bench_hw_buf.len) hn = g_bench_hw_buf.len - 1;
            var hi: usize = 0;
            while (hi < hn) : (hi += 1) g_bench_hw_buf[hi] = v[hi];
            g_bench_hw_buf[hn] = 0;
            hw = g_bench_hw_buf[0..hn];
        }
    }
    const opts = BenchOpts{
        .mode = mode_s,
        .scenario = scenario_s,
        .frames = frames,
        .windowed = windowed,
        .verify = verify,
        .presenter = presenter_s,
        .hardware = hw,
    };

    var idx: usize = 0;
    while (idx < n) : (idx += 1) {
        const sc = scenarios[idx];
        var sample: metrics.Sample = undefined;
        var ok = false;
        const shared = cli.eq(mode_s, "shared");
        if (metrics.scenarioIsCell(sc)) {
            if (shared) {
                ok = runSharedCellScenario(sc, &opts, &sample);
            } else {
                ok = runCellScenario(sc, &opts, &sample);
            }
        } else {
            if (shared) {
                ok = runSharedPixelScenario(sc, &opts, &sample);
            } else {
                ok = runPixelScenario(sc, &opts, &sample);
            }
        }
        if (!ok) {
            io.write("present_bench: scenario failed: ");
            io.write(metrics.scenarioName(sc));
            io.write("\n");
            os.exit(1);
            return;
        }
        if (opts.verify and !verifySample(sc, &sample)) {
            io.write("present_bench: VERIFY FAIL invariant scenario=");
            io.write(metrics.scenarioName(sc));
            io.write("\n");
            os.exit(1);
            return;
        }
        var lbuf: [1024]u8 = undefined;
        const line = metrics.formatLine(&sample, lbuf[0..]) orelse {
            io.write("present_bench: formatLine failed\n");
            os.exit(1);
            return;
        };
        io.write(line);
        io.write("\n");
    }
}
