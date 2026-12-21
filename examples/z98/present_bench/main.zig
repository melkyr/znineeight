// present_bench/main.zig — schema-v2 presentation metrics benchmark harness.
//
// Legacy (seed v183) baseline path only: drives the production std_gfx cell
// APIs and std_gfx_px pixel APIs with deterministic scripted scenarios, then
// emits one PRESENT_METRIC schema-v2 line per scenario. Shared mode is
// intentionally not implemented until C6. Headless uses the legacy memory
// backends (deterministic counts/hashes); windowed uses the real window/present
// path when a display/backend exists. --verify checks scripted content hashes
// and scenario invariants.

const gfx = @import("std_gfx.zig");
const px = @import("std_gfx_px.zig");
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

fn argAt(argv: [*][*]u8, i: i32) []const u8 {
    return cli.argAt(argv, @intCast(usize, i));
}

fn usage() void {
    io.write("usage: present_bench [--mode legacy|shared] [--scenario <name|all>]\n");
    io.write("                     [--frames N] [--headless|--windowed] [--verify]\n");
    io.write("                     [--presenter auto|gdi|glyph|memory|d3d7]\n");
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
        px_presenter = "gdi";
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

fn verifySample(sc: metrics.Scenario, s: *const metrics.Sample) bool {
    if (sc == .cell_mouse_move or sc == .cell_idle) {
        return s.presents == 0 and s.cells == 0 and s.runs == 0 and s.skips > 0;
    }
    if (metrics.scenarioIsCell(sc)) {
        return s.presents > 0 and s.cells > 0;
    }
    return s.presents > 0;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);

    var mode_s: []const u8 = "legacy";
    var scenario_s: []const u8 = "all";
    var frames: u32 = 30;
    var windowed = false;
    var headless = false;
    var verify = false;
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

    var scenarios: [metrics.SCENARIO_COUNT]metrics.Scenario = undefined;
    const n = metrics.expandScenario(scenario_s, &scenarios);
    if (n == 0) failUsage("unknown --scenario (use a scenario name or all)");

    if (cli.eq(mode_s, "shared")) {
        io.write("present_bench: shared mode not implemented until C6\n");
        os.exit(2);
        return;
    }

    var hw: []const u8 = "unspecified";
    if (os.env("PRESENT_HARDWARE")) |v| {
        if (v.len != 0) hw = v;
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
        if (metrics.scenarioIsCell(sc)) {
            ok = runCellScenario(sc, &opts, &sample);
        } else {
            ok = runPixelScenario(sc, &opts, &sample);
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
