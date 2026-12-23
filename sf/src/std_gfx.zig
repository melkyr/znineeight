// std_gfx.zig — Z98 std lib L2: minimal DirectDraw GUI layer.
//
// Contract (P4-M1): backend-free Color/EventKind/Event/GfxError/Gfx + the
// drawing surface: gfxOpen/gfxOpenMemory/gfxPollEvent/gfxBeginFrame/
// gfxEndFrame/gfxClear/gfxFillRect/gfxDrawText/gfxCharSize/gfxBufferSize/
// gfxDumpGrid/gfxClipboardSet/gfxClipboardGet/gfxClose. All coordinates are
// CELLS. Colors are 16-color palette indices 0..15 (see
// std_gfx_pal.paletteRgb; the DirectDraw surface itself is 32-bit).
//
// The Win9x backend (window class/pump, glyph atlas, DirectDraw7, clipboard)
// lives in std_gfx_pal.zig; this module owns the cell grid, the font metrics,
// the ASCII sanitisation (32..126, otherwise '?'), resize bookkeeping, and the
// headless gfxOpenMemory path. A memory Gfx never creates a window and its
// grid is the deterministic `--dump-grid` payload; a windowed Gfx mirrors the
// same cells while painting the real offscreen surface.
//
// Gfx is opaque: the public type is one pointer to the private GfxState, so no
// cell buffer or raw COM pointer is reachable through the app-facing type.

const pal = @import("std_gfx_pal.zig");
const std_cell = @import("std_cell.zig");
const std_present = @import("std_present.zig");
const arena_mod = @import("std_arena.zig");

pub const Color = u8;

// Phase 2 P4-M4: the three shipped 16-color palettes. The layer stays
// cell-based; a theme change rebuilds the PAL glyph atlas + brushes so the
// baked colors follow the palette. White is the default.
pub const Theme = enum(u8) { white, solarized, dark };

pub const EventKind = enum {
    key_down,
    key_up,
    mouse_move,
    mouse_down,
    mouse_up,
    wheel,
    resize,
    close,
    focus_lost,
    focus_gained,
};

pub const Event = struct {
    kind: EventKind,
    ch: u8,
    code: u16,
    x: u32,
    y: u32,
    px: u32,
    py: u32,
    button: u8,
    wheel: i32,
    cols: u32,
    rows: u32,
    mods: u8,
};

pub const GfxError = error{ OpenFailed, OutOfMemory, SurfaceFailed, ClipboardFailed };

const MAX_COLS: u32 = 200;
const MAX_ROWS: u32 = 100;
const GFX_MAX_CELLS: usize = 200 * 100;
const MAX_DUMP: usize = GFX_MAX_CELLS + 100 + 2;
const MEM_CW: u32 = 8;
const MEM_CH: u32 = 16;
const TEXT_CHUNK: usize = 256;
const EK_RESIZE: u8 = 6;

const GfxState = struct {
    cells: [GFX_MAX_CELLS]u8,
    dump: [MAX_DUMP]u8,
    cols: u32,
    rows: u32,
    cw: u32,
    ch: u32,
    mem_only: bool,
    theme: u8,
    present_gen: u32,
    presenter_first: bool,
    st: pal.State,
};

pub const Gfx = struct { opaque: *GfxState };

// Read-only access to the shared window/pump state. The px tier borrows the
// open cell window through this accessor; the cell contract is unchanged.
pub fn gfxNativeState(g: *Gfx) *pal.State {
    return &g.opaque.st;
}

// M16/P45 cell-backend lost-surface restore. Focus regain/minimize restore can
// drop the cell primary/back surfaces; restore each only when IsLost says so.
// A remaining failure is non-fatal (the next frame simply redraws).
fn bumpPresenterGen(s: *GfxState) void {
    if (s.present_gen == 0xFFFFFFFF) {
        s.present_gen = 1;
    } else {
        s.present_gen += 1;
    }
}

pub fn gfxCellRestore(g: *Gfx) bool {
    const s = g.opaque;
    if (s.mem_only) return true;
    pal.requestPresent(&s.st);
    var ok = true;
    if (pal.surfaceIsLost(s.st.primary)) {
        if (!pal.surfaceRestore(s.st.primary)) ok = false;
    }
    if (pal.surfaceIsLost(s.st.back)) {
        if (!pal.surfaceRestore(s.st.back)) ok = false;
    }
    if (!pal.presenterRestore(&s.st)) ok = false;
    bumpPresenterGen(s);
    return ok;
}

var g_state: GfxState = undefined;
var g_gfx: Gfx = undefined;
var g_opened: bool = false;
var g_mem_only: bool = false;

fn initGrid(s: *GfxState, cols: u32, rows: u32) void {
    s.cols = cols;
    s.rows = rows;
    var i: usize = 0;
    while (i < GFX_MAX_CELLS) : (i += 1) {
        s.cells[i] = 32;
    }
}

fn resizeGrid(s: *GfxState, cols: u32, rows: u32) void {
    if (cols == 0 or rows == 0 or cols > MAX_COLS or rows > MAX_ROWS) return;
    initGrid(s, cols, rows);
    bumpPresenterGen(s);
}

fn shiftCellRow(s: *GfxState, cols: usize, x0: usize, x1: usize, dest_y: usize, src_y: i32, y0: i32, y1: i32) void {
    const dest_base: usize = dest_y * cols;
    const exposed = src_y < y0 or src_y >= y1;
    var src_base: usize = 0;
    if (!exposed) src_base = @intCast(usize, src_y) * cols;
    var xi: usize = x0;
    while (xi < x1) : (xi += 1) {
        if (exposed) {
            s.cells[dest_base + xi] = 32;
        } else {
            s.cells[dest_base + xi] = s.cells[src_base + xi];
        }
    }
}

// Shift one cell rectangle in place. Iteration order avoids reading a row that
// was already overwritten: down (dy > 0) walks dest bottom-up, up top-down.
fn shiftCells(s: *GfxState, x: u32, y: u32, w: u32, h: u32, dy: i32) void {
    var ddy: i32 = dy;
    const hh: i32 = @intCast(i32, h);
    if (ddy > hh) ddy = hh;
    if (ddy < -hh) ddy = -hh;
    if (ddy == 0) return;
    const cols: usize = @intCast(usize, s.cols);
    const x0: usize = @intCast(usize, x);
    const x1: usize = @intCast(usize, x + w);
    const y0: i32 = @intCast(i32, y);
    const y1: i32 = @intCast(i32, y + h);
    if (ddy > 0) {
        var dest: i32 = y1 - 1;
        while (dest >= y0) {
            shiftCellRow(s, cols, x0, x1, @intCast(usize, dest), dest - ddy, y0, y1);
            if (dest == y0) break;
            dest -= 1;
        }
    } else {
        var dest: i32 = y0;
        while (dest < y1) : (dest += 1) {
            shiftCellRow(s, cols, x0, x1, @intCast(usize, dest), dest - ddy, y0, y1);
        }
    }
}

fn sanitize(b: u8) u8 {
    if (b < 32 or b > 126) return 63; // '?'
    return b;
}

pub fn gfxOpen(title: []const u8, cols: u32, rows: u32) GfxError!*Gfx {
    if (cols == 0 or rows == 0 or cols > MAX_COLS or rows > MAX_ROWS) {
        return error.OpenFailed;
    }
    const s = &g_state;
    initGrid(s, cols, rows);
    s.cw = MEM_CW;
    s.ch = MEM_CH;
    s.mem_only = false;
    s.theme = 0;
    s.present_gen = 0;
    s.presenter_first = false;
    if (!pal.open(title, cols, rows, &s.st)) {
        return error.OpenFailed;
    }
    s.cw = s.st.cw;
    s.ch = s.st.ch;
    g_opened = true;
    g_mem_only = false;
    g_gfx.opaque = s;
    return &g_gfx;
}

pub fn gfxOpenMemory(cols: u32, rows: u32) GfxError!*Gfx {
    if (cols == 0 or rows == 0 or cols > MAX_COLS or rows > MAX_ROWS) {
        return error.OpenFailed;
    }
    const s = &g_state;
    initGrid(s, cols, rows);
    s.cw = MEM_CW;
    s.ch = MEM_CH;
    s.mem_only = true;
    s.theme = 0;
    s.present_gen = 0;
    s.presenter_first = true;
    pal.clearState(&s.st);
    g_opened = true;
    g_mem_only = true;
    g_gfx.opaque = s;
    return &g_gfx;
}

// Raw wheel delta -> app lines (3 lines/notch, spec §7.1/§7.2). Exposed so the
// demo/tier exercises the real mapping instead of injecting a pre-mapped 3.
pub fn gfxWheelLines(raw_delta: i32) i32 {
    return pal.wheelLines(raw_delta);
}

fn kindFromU8(k: u8) EventKind {
    if (k == 0) return .key_down;
    if (k == 1) return .key_up;
    if (k == 2) return .mouse_move;
    if (k == 3) return .mouse_down;
    if (k == 4) return .mouse_up;
    if (k == 5) return .wheel;
    if (k == 6) return .resize;
    if (k == 8) return .focus_lost;
    if (k == 9) return .focus_gained;
    return .close;
}

// One raw->Event mapping shared by the cell pump and the px pump, so both
// tiers deliver the same kind/ch/x/y/px/py/focus data.
pub fn gfxEventFromRaw(raw: pal.RawEvent) Event {
    var ev: Event = undefined;
    ev.kind = kindFromU8(raw.kind);
    ev.ch = raw.ch;
    ev.code = raw.code;
    ev.x = raw.x;
    ev.y = raw.y;
    ev.px = 0;
    ev.py = 0;
    if (ev.kind == .mouse_move or ev.kind == .mouse_down or ev.kind == .mouse_up) {
        ev.px = raw.px;
        ev.py = raw.py;
    }
    ev.button = raw.button;
    ev.wheel = raw.wheel;
    ev.cols = raw.cols;
    ev.rows = raw.rows;
    ev.mods = raw.mods;
    return ev;
}

pub fn gfxPollEvent(g: *Gfx, ev: *Event) bool {
    const s = g.opaque;
    if (s.mem_only) return false;
    var raw: pal.RawEvent = undefined;
    if (!pal.pollEvent(&s.st, &raw)) return false;
    if (raw.kind == EK_RESIZE) {
        resizeGrid(s, raw.cols, raw.rows);
        if (s.cols != 0 and s.rows != 0) {
            raw.cols = s.cols;
            raw.rows = s.rows;
        }
    }
    ev.* = gfxEventFromRaw(raw);
    return true;
}

// Block until input arrives or timeout_ms elapses. An event that wakes the
// wait is saved and returned by the next gfxPollEvent; this function itself
// only reports arrival. A memory Gfx has no message queue and returns false.
pub fn gfxWaitEvent(g: *Gfx, timeout_ms: u32) bool {
    const s = g.opaque;
    if (s.mem_only) return false;
    var raw: pal.RawEvent = undefined;
    if (!pal.waitEvent(&s.st, timeout_ms, &raw)) return false;
    const ev = gfxEventFromRaw(raw);
    _ = ev;
    return true;
}

// Size the window so its client area is exactly w x h pixels (AdjustWindowRect
// + SetWindowPos). Windowed Gfx only; the headless memory target has no window.
pub fn gfxSetClientSize(g: *Gfx, w: u32, h: u32) bool {
    const s = g.opaque;
    if (s.mem_only) return false;
    return pal.setClientSize(&s.st, w, h);
}

// Test affordance: resize the real window (window mode) so Windows SENDs
// WM_SIZE to the WndProc, or resize the headless grid directly. Used by
// --smoke to exercise the actual WM_SIZE surface+grid resize path.
pub fn gfxTestResize(g: *Gfx, cols: u32, rows: u32) bool {
    const s = g.opaque;
    if (cols == 0 or rows == 0 or cols > MAX_COLS or rows > MAX_ROWS) return false;
    if (s.mem_only) {
        resizeGrid(s, cols, rows);
        return true;
    }
    return pal.testResizeClient(&s.st, cols, rows);
}

// Test-only drivers for the live-pump regressions (no-op in memory mode).
pub fn gfxTestMinimize(g: *Gfx) bool {
    const s = g.opaque;
    if (s.mem_only) return false;
    return pal.testMinimize(&s.st);
}

pub fn gfxTestRestore(g: *Gfx) bool {
    const s = g.opaque;
    if (s.mem_only) return false;
    return pal.testRestore(&s.st);
}

pub fn gfxTestClose(g: *Gfx) bool {
    const s = g.opaque;
    if (s.mem_only) return false;
    return pal.testClose(&s.st);
}

pub fn gfxTestKey(g: *Gfx, vk: u16) bool {
    const s = g.opaque;
    if (s.mem_only) return false;
    return pal.testKey(&s.st, vk);
}

// Test-only mouse driver: posts a WM_MOUSEMOVE at client pixel (px, py), the
// analogue of gfxTestKey. A memory Gfx has no window and returns false.
pub fn gfxTestMouse(g: *Gfx, px: u32, py: u32) bool {
    const s = g.opaque;
    if (s.mem_only) return false;
    return pal.testMouse(&s.st, px, py);
}

// Test-only focus driver: forces a synthetic transition through the same
// polling logic (no posted window message). A memory Gfx has no window.
pub fn gfxTestFocus(g: *Gfx, focused: bool) void {
    const s = g.opaque;
    if (s.mem_only) return;
    pal.testFocus(&s.st, focused);
}

pub fn gfxBeginFrame(g: *Gfx) bool {
    const s = g.opaque;
    if (s.mem_only) return true;
    return pal.beginFrame(&s.st);
}

pub fn gfxEndFrame(g: *Gfx) bool {
    const s = g.opaque;
    if (s.mem_only) return true;
    return pal.endFrame(&s.st);
}

// Cell work counters (frozen spec §10.1). The counters themselves live in
// std_gfx_pal module globals; this copies them out for the direct-consumer
// tier. Text counters stay zero until the run-text task.
pub const GfxWork = struct {
    presents: u32,
    clean_skips: u32,
    forced_presents: u32,
    fill_calls: u32,
    text_runs: u32,
    text_uploads: u32,
    text_glyph_blits: u32,
    text_bg_fills: u32,
};

pub fn gfxTestWork(g: *Gfx, out: *GfxWork) void {
    const s = g.opaque;
    var p: std_present.PresenterStats = undefined;
    pal.presenterStats(&s.st, &p);
    out.presents = p.presents;
    out.clean_skips = p.clean_skips;
    out.forced_presents = p.forced_presents;
    out.fill_calls = p.fill_calls;
    out.text_runs = p.cell_runs;
    out.text_uploads = p.glyph_cache_misses;
    out.text_glyph_blits = p.glyph_blits;
    out.text_bg_fills = 0;
}

pub fn gfxTestWorkReset(g: *Gfx) void {
    const s = g.opaque;
    pal.presenterStatsReset(&s.st);
}

// --- Additive shared CPU cell presenter bridge (Task C4) -------------------
pub fn gfxPresenterInfo(g: *Gfx) std_present.PresenterInfo {
    const s = g.opaque;
    return pal.presenterInfo(&s.st);
}

pub fn gfxPresenterStats(g: *Gfx, out: *std_present.PresenterStats) void {
    const s = g.opaque;
    pal.presenterStats(&s.st, out);
}

pub fn gfxPresenterFallback(g: *Gfx) bool {
    const s = g.opaque;
    if (s.mem_only) return false;
    return pal.presenterFallback(&s.st);
}

pub fn gfxInvalidateAll(g: *Gfx) void {
    bumpPresenterGen(g.opaque);
}

const SharedCtx = struct {
    s: *GfxState,
    started: bool,
    failed: bool,
};

const MemCtx = struct {
    runs: u32,
    changed: u32,
};

fn sharedRunFn(ctx_arg: *void, run: *const std_cell.Run) bool {
    var ctx: *SharedCtx = @ptrCast(*SharedCtx, ctx_arg);
    if (!ctx.started) {
        if (!pal.beginSharedFrame(&ctx.s.st)) {
            ctx.failed = true;
            return false;
        }
        ctx.started = true;
    }
    if (!pal.drawCellRun(&ctx.s.st, run)) {
        ctx.failed = true;
        return false;
    }
    pal.markDirty(&ctx.s.st);
    ctx.s.st.stats.changed_cells += @intCast(u32, run.len);
    ctx.s.st.stats.fill_calls += 1;
    return true;
}

fn sharedRectFn(ctx_arg: *void, rect: *const std_cell.Rect) bool {
    _ = ctx_arg;
    _ = rect;
    return true;
}

fn memRunFn(ctx_arg: *void, run: *const std_cell.Run) bool {
    var ctx: *MemCtx = @ptrCast(*MemCtx, ctx_arg);
    ctx.runs += 1;
    ctx.changed += @intCast(u32, run.len);
    return true;
}

fn memRectFn(ctx_arg: *void, rect: *const std_cell.Rect) bool {
    _ = ctx_arg;
    _ = rect;
    return true;
}

fn mirrorCells(s: *GfxState, surface: *const std_cell.Surface) void {
    var y: u32 = 0;
    while (y < s.rows and y < @intCast(u32, surface.rows)) : (y += 1) {
        var x: u32 = 0;
        while (x < s.cols and x < @intCast(u32, surface.cols)) : (x += 1) {
            const si: usize = @intCast(usize, y) * @intCast(usize, surface.cols) +
                @intCast(usize, x);
            s.cells[@intCast(usize, y * s.cols + x)] = surface.front[si].ch;
        }
    }
}

fn presentCellsMemory(s: *GfxState, surface: *std_cell.Surface) bool {
    var ctx = MemCtx{ .runs = 0, .changed = 0 };
    const sink = std_cell.DiffSink{
        .ctx = @ptrCast(*void, &ctx),
        .run_fn = memRunFn,
        .rect_fn = memRectFn,
    };
    if (!std_cell.surfaceDiffEmit(surface, &sink)) return false;
    const forced = surface.force_all or surface.force_count != 0;
    if (ctx.runs == 0 and !forced and !s.presenter_first) {
        s.st.stats.clean_skips += 1;
        mirrorCells(s, surface);
        return true;
    }
    s.st.stats.presents += 1;
    if (forced) s.st.stats.forced_presents += 1;
    s.st.stats.changed_cells += ctx.changed;
    s.st.stats.cell_runs += ctx.runs;
    s.st.stats.fill_calls += ctx.runs;
    s.presenter_first = false;
    std_cell.surfaceCommit(surface);
    mirrorCells(s, surface);
    return true;
}

const D3D7_RUN_BATCH: usize = 512;

const D3d7PresentCtx = struct {
    s: *GfxState,
    surface: *std_cell.Surface,
    started: bool,
    failed: bool,
    runs: [D3D7_RUN_BATCH]std_cell.Run,
    n: usize,
    changed: u32,
    runs_count: u32,
    fills: u32,
    glyphs: u32,
};

fn d3d7CountAndFlush(ctx: *D3d7PresentCtx) bool {
    if (ctx.n == 0) return true;
    const slice = ctx.runs[0..ctx.n];
    var counts: std_present.D3d7RunQuadCounts = undefined;
    if (!std_present.d3d7CountRunQuads(slice, ctx.surface.cols,
        ctx.surface.rows, &counts)) {
        ctx.failed = true;
        return false;
    }
    if (!pal.d3d7Runs(&ctx.s.st, slice, ctx.surface.cols,
        ctx.surface.rows)) {
        ctx.failed = true;
        return false;
    }
    ctx.changed += counts.cells;
    ctx.runs_count += counts.runs;
    ctx.fills += counts.fills;
    ctx.glyphs += counts.glyphs;
    ctx.n = 0;
    return true;
}

fn d3d7RunFn(ctx_arg: *void, run: *const std_cell.Run) bool {
    var ctx: *D3d7PresentCtx = @ptrCast(*D3d7PresentCtx, ctx_arg);
    if (!ctx.started) {
        if (!pal.d3d7Begin(&ctx.s.st)) {
            ctx.failed = true;
            return false;
        }
        ctx.started = true;
    }
    ctx.runs[ctx.n] = run.*;
    ctx.n += 1;
    if (ctx.n >= D3D7_RUN_BATCH) {
        if (!d3d7CountAndFlush(ctx)) return false;
    }
    return true;
}

fn d3d7RectFn(ctx_arg: *void, rect: *const std_cell.Rect) bool {
    _ = ctx_arg;
    _ = rect;
    return true;
}

fn presentCellsD3d7(s: *GfxState, surface: *std_cell.Surface) bool {
    var ctx = D3d7PresentCtx{
        .s = s,
        .surface = surface,
        .started = false,
        .failed = false,
        .runs = undefined,
        .n = 0,
        .changed = 0,
        .runs_count = 0,
        .fills = 0,
        .glyphs = 0,
    };
    const sink = std_cell.DiffSink{
        .ctx = @ptrCast(*void, &ctx),
        .run_fn = d3d7RunFn,
        .rect_fn = d3d7RectFn,
    };
    const emitted = std_cell.surfaceDiffEmit(surface, &sink);
    if (!emitted or ctx.failed) return false;
    if (!d3d7CountAndFlush(&ctx)) return false;
    const needs = ctx.started or pal.frameNeedsPresent(&s.st);
    if (!needs) {
        pal.frameCleanSkip(&s.st);
        return true;
    }
    if (!ctx.started) {
        if (!pal.d3d7Begin(&s.st)) return false;
    }
    if (!pal.d3d7End(&s.st)) return false;
    s.st.stats.changed_cells += ctx.changed;
    s.st.stats.cell_runs += ctx.runs_count;
    s.st.stats.fill_calls += ctx.fills;
    s.st.stats.glyph_blits += ctx.glyphs;
    pal.framePresentDone(&s.st);
    return true;
}

fn releaseD3d7FrameDc(s: *GfxState) void {
    if (pal.presenterInfo(&s.st).kind == .d3d7) pal.abortFrame(&s.st);
}

pub fn gfxPresentCells(g: *Gfx, surface: *std_cell.Surface) bool {
    const s = g.opaque;
    if (surface.cols == 0 or surface.rows == 0) {
        releaseD3d7FrameDc(s);
        return false;
    }
    const need: usize = @intCast(usize, surface.cols) * @intCast(usize, surface.rows);
    if (surface.front.len < need or surface.back.len < need) {
        releaseD3d7FrameDc(s);
        return false;
    }
    if (surface.generation != s.present_gen) {
        std_cell.surfaceInvalidateAll(surface);
        s.present_gen = surface.generation;
    }
    if (s.mem_only) return presentCellsMemory(s, surface);
    if (pal.presenterInfo(&s.st).kind == .d3d7) {
        if (surface.force_all or surface.force_count != 0) {
            pal.requestPresent(&s.st);
        }
        pal.abortFrame(&s.st);
        if (presentCellsD3d7(s, surface)) {
            std_cell.surfaceCommit(surface);
            mirrorCells(s, surface);
            return true;
        }
        // Transparent runtime fallback: drop D3D7, select glyph/GDI/memory,
        // and force a full repaint because the CPU back surface is stale.
        pal.d3d7Fallback(&s.st);
        std_cell.surfaceInvalidateAll(surface);
        s.present_gen = surface.generation;
    }
    if (surface.force_all or surface.force_count != 0) pal.requestPresent(&s.st);
    var ctx = SharedCtx{ .s = s, .started = false, .failed = false };
    const sink = std_cell.DiffSink{
        .ctx = @ptrCast(*void, &ctx),
        .run_fn = sharedRunFn,
        .rect_fn = sharedRectFn,
    };
    const emitted = std_cell.surfaceDiffEmit(surface, &sink);
    if (!emitted or ctx.failed) {
        if (ctx.started) pal.abortFrame(&s.st);
        return false;
    }
    if (!pal.endFrame(&s.st)) return false;
    std_cell.surfaceCommit(surface);
    mirrorCells(s, surface);
    return true;
}

pub fn gfxScrollCells(g: *Gfx, surface: *std_cell.Surface,
    x: i32, y: i32, w: i32, h: i32, dy: i32) bool {
    const s = g.opaque;
    if (surface.cols == 0 or surface.rows == 0) {
        releaseD3d7FrameDc(s);
        return false;
    }
    if (w <= 0 or h <= 0) {
        releaseD3d7FrameDc(s);
        return false;
    }
    const cols_i: i32 = @intCast(i32, surface.cols);
    const rows_i: i32 = @intCast(i32, surface.rows);
    var x0: i32 = x;
    var y0: i32 = y;
    var x1: i32 = x + w;
    var y1: i32 = y + h;
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x0 > cols_i) x0 = cols_i;
    if (y0 > rows_i) y0 = rows_i;
    if (x1 > cols_i) x1 = cols_i;
    if (y1 > rows_i) y1 = rows_i;
    if (x1 <= x0 or y1 <= y0) {
        releaseD3d7FrameDc(s);
        return false;
    }
    const cw: i32 = x1 - x0;
    const ch: i32 = y1 - y0;
    var ok = false;
    if (s.mem_only) {
        ok = true;
    } else {
        releaseD3d7FrameDc(s);
        ok = pal.scrollBackend(&s.st, @intCast(u32, x0), @intCast(u32, y0),
            @intCast(u32, cw), @intCast(u32, ch), dy);
    }
    s.st.stats.scroll_calls += 1;
    if (ok) {
        if (!std_cell.surfaceScroll(surface, x0, y0, cw, ch, dy, 0)) {
            std_cell.surfaceInvalidate(surface, x0, y0, cw, ch);
            return false;
        }
        s.st.stats.scroll_ok += 1;
        if (!s.mem_only) pal.markDirty(&s.st);
        mirrorCells(s, surface);
        return true;
    }
    std_cell.surfaceInvalidate(surface, x0, y0, cw, ch);
    return false;
}

fn cellSinkPresent(ctx_arg: *void, surface: *std_cell.Surface) bool {
    const g: *Gfx = @ptrCast(*Gfx, ctx_arg);
    return gfxPresentCells(g, surface);
}

fn cellSinkScroll(ctx_arg: *void, surface: *std_cell.Surface,
    x: i32, y: i32, w: i32, h: i32, dy: i32) bool {
    const g: *Gfx = @ptrCast(*Gfx, ctx_arg);
    return gfxScrollCells(g, surface, x, y, w, h, dy);
}

pub fn gfxCellSink(g: *Gfx, out: *std_present.CellSink) void {
    out.* = std_present.CellSink{
        .ctx = @ptrCast(*void, g),
        .scroll_fn = cellSinkScroll,
        .present_fn = cellSinkPresent,
    };
}

// The only explicit force path: the next gfxEndFrame presents even when the
// frame is clean. A memory Gfx has no backend and ignores it.
pub fn gfxRequestPresent(g: *Gfx) void {
    const s = g.opaque;
    if (s.mem_only) return;
    pal.requestPresent(&s.st);
}

pub fn gfxClear(g: *Gfx, bg: Color) void {
    const s = g.opaque;
    var i: usize = 0;
    const n: usize = @intCast(usize, s.cols * s.rows);
    while (i < n) : (i += 1) {
        s.cells[i] = 32;
    }
    if (s.mem_only) return;
    // Clear the whole offscreen/back bitmap, not only the cols x rows cell
    // area: after a resize the client/back buffer can include a sub-cell or
    // letterbox remainder, and stale pixels there must not survive a clear.
    var fw: u32 = s.st.bufw;
    var fh: u32 = s.st.bufh;
    if (fw == 0) fw = s.cols * s.cw;
    if (fh == 0) fh = s.rows * s.ch;
    pal.fillRect(&s.st, 0, 0, @intCast(i32, fw), @intCast(i32, fh), bg, bg);
    pal.markDirty(&s.st);
}

pub fn gfxFillRect(g: *Gfx, x: u32, y: u32, w: u32, h: u32, fg: Color, bg: Color) void {
    const s = g.opaque;
    if (x >= s.cols or y >= s.rows) return;
    var x1: u32 = x + w;
    if (x1 > s.cols) x1 = s.cols;
    var y1: u32 = y + h;
    if (y1 > s.rows) y1 = s.rows;
    if (x1 <= x or y1 <= y) return;
    var yy: u32 = y;
    while (yy < y1) : (yy += 1) {
        var xx: u32 = x;
        while (xx < x1) : (xx += 1) {
            s.cells[@intCast(usize, yy * s.cols + xx)] = 32;
        }
    }
    if (!s.mem_only) {
        pal.fillRect(&s.st,
            @intCast(i32, x * s.cw), @intCast(i32, y * s.ch),
            @intCast(i32, (x1 - x) * s.cw), @intCast(i32, (y1 - y) * s.ch),
            fg, bg);
        pal.markDirty(&s.st);
    }
}

// Vertical scroll of a cell rectangle. Positive dy moves content down. Memory
// mode and the GDI windowed backend shift cells; DirectDraw returns false so
// std_ui falls back to a full diff. The rectangle is clipped to the grid; an
// empty rectangle or zero dimension is not a successful scroll.
pub fn gfxScroll(g: *Gfx, x: u32, y: u32, w: u32, h: u32, dy: i32) bool {
    const s = g.opaque;
    if (s.cols == 0 or s.rows == 0) return false;
    if (w == 0 or h == 0) return false;
    if (x >= s.cols or y >= s.rows) return false;
    var x1: u32 = x + w;
    if (x1 < x or x1 > s.cols) x1 = s.cols;
    var y1: u32 = y + h;
    if (y1 < y or y1 > s.rows) y1 = s.rows;
    if (x1 <= x or y1 <= y) return false;
    const cw: u32 = x1 - x;
    const ch: u32 = y1 - y;
    if (!s.mem_only) {
        if (!pal.scrollGdi(&s.st, x, y, cw, ch, dy)) return false;
        pal.markDirty(&s.st);
    }
    shiftCells(s, x, y, cw, ch, dy);
    return true;
}

pub fn gfxDrawText(g: *Gfx, x: u32, y: u32, s_in: []const u8, fg: Color, bg: Color) void {
    const s = g.opaque;
    if (y >= s.rows or x >= s.cols) return;
    var maxn: usize = s_in.len;
    const room: usize = @intCast(usize, s.cols - x);
    if (maxn > room) maxn = room;
    var i: usize = 0;
    while (i < maxn) : (i += 1) {
        s.cells[@intCast(usize, y * s.cols + x + @intCast(u32, i))] = sanitize(s_in[i]);
    }
    if (s.mem_only) return;
    if (maxn == 0) return;
    pal.markDirty(&s.st);
    var off: usize = 0;
    var buf: [TEXT_CHUNK]u8 = undefined;
    while (off < maxn) {
        var n: usize = maxn - off;
        if (n > TEXT_CHUNK) n = TEXT_CHUNK;
        var j: usize = 0;
        while (j < n) : (j += 1) buf[j] = sanitize(s_in[off + j]);
        pal.drawText(&s.st,
            @intCast(i32, (x + @intCast(u32, off)) * s.cw), @intCast(i32, y * s.ch),
            buf[0..n], fg, bg, s.cw, s.ch);
        off += n;
    }
}

// Per-cell pixel size (fixed font metrics on a window, 8x16 in memory mode).
pub fn gfxCharSize(g: *Gfx, w: *u32, h: *u32) void {
    const s = g.opaque;
    w.* = s.cw;
    h.* = s.ch;
}

// Pixel size of the cols x rows cell area.
pub fn gfxBufferSize(g: *Gfx, w: *u32, h: *u32) void {
    const s = g.opaque;
    w.* = s.cols * s.cw;
    h.* = s.rows * s.ch;
}

// Row-major ASCII snapshot: one line per row, '\n' after each row (including
// the last). Trailing padding spaces are trimmed so the golden has no trailing
// whitespace; leading spaces keep cell columns. Non-printable drawn bytes are
// already '?'.
pub fn gfxDumpGrid(g: *Gfx) []u8 {
    const s = g.opaque;
    var p: usize = 0;
    var y: u32 = 0;
    while (y < s.rows) : (y += 1) {
        const row_start = p;
        var x: u32 = 0;
        while (x < s.cols) : (x += 1) {
            s.dump[p] = s.cells[@intCast(usize, y * s.cols + x)];
            p += 1;
        }
        while (p > row_start and s.dump[p - 1] == 32) {
            p -= 1;
        }
        s.dump[p] = 10;
        p += 1;
    }
    return s.dump[0..p];
}

pub fn gfxClipboardSet(g: *Gfx, s_in: []const u8) bool {
    const s = g.opaque;
    if (s.mem_only) return false;
    return pal.clipboardSet(&s.st, s_in);
}

pub fn gfxClipboardGet(g: *Gfx, arena: *arena_mod.Arena) ?[]u8 {
    const s = g.opaque;
    if (s.mem_only) return null;
    return pal.clipboardGet(&s.st, arena);
}

pub fn gfxClose(g: *Gfx) void {
    const s = g.opaque;
    if (!s.mem_only) {
        pal.close(&s.st);
    }
    s.mem_only = true;
    g_mem_only = true;
}

// Additive Phase 2.5 helper: make a fatal GUI-build error visible. A live
// window uses MessageBoxA. Before the window opens, a GUI-subsystem process
// (no stderr handle) still uses MessageBoxA; console/memory mode writes the
// message to stderr and the caller keeps its existing exit code.
pub fn gfxShowError(title: []const u8, msg: []const u8) void {
    if (!g_mem_only and g_opened and pal.isWindowOpen(&g_state.st)) {
        pal.showError(g_state.st.hwnd, title, msg);
        return;
    }
    if (!g_mem_only and pal.guiProcess()) {
        pal.showError(pal.nullHandle(), title, msg);
        return;
    }
    @stderrWrite(msg.ptr, msg.len);
    var nl: [1]u8 = undefined;
    nl[0] = 10;
    @stderrWrite(&nl[0], 1);
}

// Additive P4-M3 helper: refresh the real window title (dirty `*`). A memory
// Gfx has no window, so it returns false and the cell grid is unchanged.
pub fn gfxSetTitle(g: *Gfx, title: []const u8) bool {
    const s = g.opaque;
    if (s.mem_only) return false;
    return pal.setTitle(&s.st, title);
}

// Phase 2 P4-M4 theme API. A windowed Gfx rebuilds the PAL brushes + glyph
// atlas and keeps the old theme if the rebuild fails. A memory Gfx has no
// window or atlas: the call succeeds, records the requested theme for
// gfxGetTheme, and leaves the cell grid unchanged (theme is purely a color
// concern and cells carry no color).
pub fn gfxSetTheme(g: *Gfx, theme: Theme) bool {
    const s = g.opaque;
    const ti: u8 = @intCast(u8, @enumToInt(theme));
    if (s.mem_only) {
        s.theme = ti;
        bumpPresenterGen(s);
        return true;
    }
    if (!pal.setTheme(&s.st, ti)) return false;
    s.theme = ti;
    bumpPresenterGen(s);
    return true;
}

pub fn gfxGetTheme(g: *Gfx) Theme {
    const s = g.opaque;
    if (s.theme == 1) return .solarized;
    if (s.theme == 2) return .dark;
    return .white;
}
