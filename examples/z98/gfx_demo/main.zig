// gfx_demo/main.zig — Phase 2 P4-M1 standalone proof for std_gfx.
//
// Windowed mode: title `z98 gfx demo`, a retained cell surface painted with
// std_cell operations and presented through the shared std_gfx cell presenter,
// plus a software mouse cursor and events through the real gfxPollEvent pump.
// `--smoke N` feeds the scripted sequence (click at a cell, wheel +3, resize,
// key q) through the SAME handleEvent the pump uses, paints N frames (paced
// ~100 ms in a real window so Xvfb can screenshot), prints a flushed READY
// once, then gfxClose + exit 0.

//
// Headless mode: `--smoke N --dump-grid` uses gfxOpenMemory (no window, no X),
// paints the same frames, and writes `grid.txt` (row-major ASCII) for the
// byte-for-byte golden gate.
//
// Direct imports only (no std barrel): the compile graph stays small (<16 MB).

const gfx = @import("std_gfx");
const std_cell = @import("std_cell.zig");
const std_present = @import("std_present.zig");
const io = @import("std_io");
const metrics = @import("../common/present_metrics.zig");
@cInclude("<windows.h>");
extern "stdcall" fn GetTickCount() u32;
extern "stdcall" fn GetEnvironmentVariableA(name: [*]const u8, buf: [*]u8, size: u32) u32;
extern "stdcall" fn QueryPerformanceCounter(lp: *i64) i32;
extern "stdcall" fn QueryPerformanceFrequency(lp: *i64) i32;

var g_bench_hw_buf: [128]u8 = undefined;
var g_bench_name: [17]u8 = undefined;

fn benchHardware() []const u8 {
    const lit: []const u8 = "PRESENT_HARDWARE";
    var i: usize = 0;
    while (i < lit.len) : (i += 1) g_bench_name[i] = lit[i];
    g_bench_name[lit.len] = 0;
    const n = GetEnvironmentVariableA(@ptrCast([*]const u8, &g_bench_name[0]),
        @ptrCast([*]u8, &g_bench_hw_buf[0]), 128);
    if (n == 0 or n >= 128) return "unspecified";
    return g_bench_hw_buf[0..@intCast(usize, n)];
}

fn benchFreq() u64 {
    var f: i64 = 1;
    _ = QueryPerformanceFrequency(&f);
    if (f <= 0) f = 1;
    return @intCast(u64, f);
}

fn benchNow() u64 {
    var c: i64 = 0;
    _ = QueryPerformanceCounter(&c);
    if (c < 0) c = 0;
    return @intCast(u64, c);
}

const COLS: u32 = 64;
const ROWS: u32 = 20;
const TITLE: []const u8 = "z98 gfx demo | DirectDraw7 + GDI";
// Retained surface capacity matches std_gfx's 200x100 grid ceiling. The fixed
// front/back buffers are initialized once per surface binding and reused across
// frames/resizes.
const DEMO_MAX_COLS: u32 = 200;
const DEMO_MAX_ROWS: u32 = 100;
const DEMO_MAX_CELLS: usize = @intCast(usize, DEMO_MAX_COLS * DEMO_MAX_ROWS);
var g_demo_front: [DEMO_MAX_CELLS]std_cell.Cell = undefined;
var g_demo_back: [DEMO_MAX_CELLS]std_cell.Cell = undefined;

const App = struct {
    cx: u32,
    cy: u32,
    clicks: u32,
    wheel: i32,
    frames: u32,
    quit: bool,
    resized: bool,
    disp_cols: u32,
    disp_rows: u32,
    last_ch: u8,
};

fn evBase(kind: gfx.EventKind) gfx.Event {
    return gfx.Event{
        .kind = kind,
        .ch = 0,
        .code = 0,
        .x = 0,
        .y = 0,
        .px = 0,
        .py = 0,
        .button = 0,
        .wheel = 0,
        .cols = 0,
        .rows = 0,
        .mods = 0,
    };
}

// The app-side event handler. The real pump and --smoke both call this.
fn handleEvent(app: *App, ev: *const gfx.Event) bool {
    if (ev.kind == .close) {
        app.quit = true;
        return false;
    }
    if (ev.kind == .key_down) {
        app.last_ch = ev.ch;
        if (ev.ch == 'q' or ev.ch == 'Q') {
            app.quit = true;
        }
    }
    if (ev.kind == .mouse_move or ev.kind == .mouse_down or ev.kind == .mouse_up) {
        app.cx = ev.x;
        app.cy = ev.y;
        if (ev.kind == .mouse_down) app.clicks += 1;
    }
    if (ev.kind == .wheel) {
        app.wheel += ev.wheel;
    }
    if (ev.kind == .resize) {
        app.resized = true;
        app.disp_cols = ev.cols;
        app.disp_rows = ev.rows;
        io.write("RESIZE ");
        io.printInt(@intCast(i32, ev.cols));
        io.write("x");
        io.printInt(@intCast(i32, ev.rows));
        io.write(" px=");
        io.printInt(@intCast(i32, ev.x));
        io.write("x");
        io.printInt(@intCast(i32, ev.y));
        io.write("\n");
    }
    return true;
}

fn putStr(buf: []u8, pos_in: usize, s: []const u8) usize {
    var pos = pos_in;
    var i: usize = 0;
    while (i < s.len and pos < buf.len) : (i += 1) {
        buf[pos] = s[i];
        pos += 1;
    }
    return pos;
}

fn putInt(buf: []u8, pos_in: usize, v_in: i32) usize {
    var pos = pos_in;
    var v = v_in;
    if (v < 0) {
        if (pos < buf.len) buf[pos] = '-';
        pos += 1;
        v = 0 - v;
    }
    var tmp: [12]u8 = undefined;
    var n: usize = 0;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        var u: u32 = @intCast(u32, v);
        while (u > 0) : (u = u / 10) {
            tmp[n] = @intCast(u8, 48 + (u % 10));
            n += 1;
        }
    }
    while (n > 0) {
        n -= 1;
        if (pos < buf.len) buf[pos] = tmp[n];
        pos += 1;
    }
    return pos;
}

fn initDemoSurface(surf: *std_cell.Surface, cols: u16, rows: u16) bool {
    const need: usize = @intCast(usize, @intCast(u32, cols) * @intCast(u32, rows));
    if (need > DEMO_MAX_CELLS) return false;
    return std_cell.surfaceInit(surf, g_demo_front[0..need], g_demo_back[0..need], cols, rows);
}

fn prepareSurface(g: *gfx.Gfx, surf: *std_cell.Surface, ready: *bool) bool {
    var bw: u32 = 0;
    var bh: u32 = 0;
    var cw: u32 = 0;
    var ch: u32 = 0;
    gfx.gfxBufferSize(g, &bw, &bh);
    gfx.gfxCharSize(g, &cw, &ch);
    if (cw == 0 or ch == 0) return false;
    const cols = bw / cw;
    const rows = bh / ch;
    if (cols == 0 or rows == 0) return false;
    if (cols > DEMO_MAX_COLS or rows > DEMO_MAX_ROWS) return false;
    const cu: u16 = @intCast(u16, cols);
    const ru: u16 = @intCast(u16, rows);
    if (!ready.* or surf.cols != cu or surf.rows != ru) {
        if (!initDemoSurface(surf, cu, ru)) return false;
        std_cell.surfaceInvalidateAll(surf);
        gfx.gfxInvalidateAll(g);
        ready.* = true;
    }
    return true;
}

fn paint(surf: *std_cell.Surface, app: *App) void {
    std_cell.surfaceClear(surf, 8);

    std_cell.surfaceFillRect(surf, 0, 0, @intCast(i32, COLS), 1, 15, 1);
    std_cell.surfaceDrawText(surf, 1, 0, TITLE, 0, 1);

    std_cell.surfaceFillRect(surf, 0, 1, @intCast(i32, COLS), 1, 8, 7);
    std_cell.surfaceDrawText(surf, 1, 1, "ESC quit | wheel=3 lines | click moves cursor", 0, 7);

    std_cell.surfaceDrawText(surf, 2, 3, "std_gfx: cell grid + GDI text + DDraw7 Blt", 14, 0);
    std_cell.surfaceDrawText(surf, 2, 4, "ABCDEFGHIJKLMNOPQRSTUVWXYZ", 10, 0);
    std_cell.surfaceDrawText(surf, 2, 5, "abcdefghijklmnopqrstuvwxyz", 11, 0);
    std_cell.surfaceDrawText(surf, 2, 6, "0123456789 !\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~", 12, 0);

    std_cell.surfaceFillRect(surf, 2, 8, 26, 3, 14, 4);
    std_cell.surfaceDrawText(surf, 3, 9, "fill-rect exercised", 15, 4);

    std_cell.surfaceDrawText(surf, 2, 12, "scripted: click, wheel +3, resize, q", 13, 0);

    var status: [80]u8 = undefined;
    var p: usize = 0;
    p = putStr(status[0..], p, "click=(");
    p = putInt(status[0..], p, @intCast(i32, app.cx));
    p = putStr(status[0..], p, ",");
    p = putInt(status[0..], p, @intCast(i32, app.cy));
    p = putStr(status[0..], p, ") clicks=");
    p = putInt(status[0..], p, @intCast(i32, app.clicks));
    p = putStr(status[0..], p, " wheel=");
    p = putInt(status[0..], p, app.wheel);
    p = putStr(status[0..], p, " frame=");
    p = putInt(status[0..], p, @intCast(i32, app.frames));
    if (app.resized) {
        p = putStr(status[0..], p, " resize=");
        p = putInt(status[0..], p, @intCast(i32, app.disp_cols));
        p = putStr(status[0..], p, "x");
        p = putInt(status[0..], p, @intCast(i32, app.disp_rows));
    }
    std_cell.surfaceFillRect(surf, 0, @intCast(i32, ROWS - 1), @intCast(i32, COLS), 1, 0, 7);
    std_cell.surfaceDrawText(surf, 1, @intCast(i32, ROWS - 1), status[0..p], 0, 7);

    var cx = app.cx;
    var cy = app.cy;
    if (cx >= COLS) cx = COLS - 1;
    if (cy > ROWS - 3) cy = ROWS - 3;
    std_cell.surfaceFillRect(surf, @intCast(i32, cx), @intCast(i32, cy), 1, 1, 15, 13);
    std_cell.surfaceDrawText(surf, @intCast(i32, cx), @intCast(i32, cy), "X", 0, 13);
}

fn paintBack(g: *gfx.Gfx, surf: *std_cell.Surface, ready: *bool, app: *App) bool {
    if (!prepareSurface(g, surf, ready)) return false;
    paint(surf, app);
    return true;
}

fn paintFrame(g: *gfx.Gfx, surf: *std_cell.Surface, ready: *bool, app: *App) bool {
    if (!paintBack(g, surf, ready, app)) return false;
    return gfx.gfxPresentCells(g, surf);
}

fn scripted(app: *App, g: *gfx.Gfx, idx: u32, total: u32, mem_only: bool) void {
    if (idx == 1) {
        var ev = evBase(.mouse_down);
        ev.x = 20;
        ev.y = 8;
        ev.button = 0;
        _ = handleEvent(app, &ev);
        return;
    }
    if (idx == 2) {
        var ev = evBase(.wheel);
        ev.wheel = gfx.gfxWheelLines(120);
        _ = handleEvent(app, &ev);
        return;
    }
    if (idx == 3) {
        if (mem_only) {
            var ev = evBase(.resize);
            ev.cols = COLS;
            ev.rows = ROWS;
            ev.x = COLS * 8;
            ev.y = ROWS * 16;
            _ = handleEvent(app, &ev);
        } else {
            // Real window resize: Windows SENDs WM_SIZE to the WndProc; the
            // PAL poll loop then resizes the offscreen surface and grid.
            _ = gfx.gfxTestResize(g, 70, 22);
        }
        return;
    }
    if (idx == 8) {
        if (!mem_only) {
            _ = gfx.gfxTestResize(g, 100, 37);
        }
        return;
    }
    if (total > 4 and idx + 1 == total) {
        var ev = evBase(.key_down);
        ev.ch = 'q';
        ev.code = 0x51;
        _ = handleEvent(app, &ev);
    }
}

fn parseU32(s: []const u8) u32 {
    var v: u32 = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] < '0' or s[i] > '9') return v;
        v = v * 10 + @intCast(u32, s[i] - '0');
    }
    return v;
}

fn strEq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn argAt(argv: [*][*]u8, i: i32) []const u8 {
    const p: [*]const u8 = @ptrCast([*]const u8, argv[@intCast(usize, i)]);
    var n: usize = 0;
    while (p[n] != 0) : (n += 1) {}
    return p[0..n];
}

fn dumpGrid(g: *gfx.Gfx) bool {
    const grid = gfx.gfxDumpGrid(g);
    const fd = io.fileOpen("grid.txt", true) orelse return false;
    io.fileWrite(fd, grid);
    io.fileClose(fd);
    return true;
}

fn themeName(t: gfx.Theme) []const u8 {
    if (t == .solarized) return "solarized";
    if (t == .dark) return "dark";
    return "white";
}

// Headless theme evidence for std_gfx: default white, all three themes, and
// memory-mode safety (no window/atlas; the grid is unchanged).
fn runThemeTest() void {
    const g = gfx.gfxOpenMemory(4, 1) catch {
        io.write("gfx_demo: theme-test gfxOpenMemory failed\n");
        @exit(@intCast(u8, 1));
        return;
    };
    io.write("THEME default ");
    io.write(themeName(gfx.gfxGetTheme(g)));
    io.write("\n");
    if (!gfx.gfxSetTheme(g, .solarized)) {
        gfx.gfxClose(g);
        io.write("THEME solarized FAIL\n");
        @exit(@intCast(u8, 1));
        return;
    }
    io.write("THEME solarized ");
    io.write(themeName(gfx.gfxGetTheme(g)));
    io.write("\n");
    if (!gfx.gfxSetTheme(g, .dark)) {
        gfx.gfxClose(g);
        io.write("THEME dark FAIL\n");
        @exit(@intCast(u8, 1));
        return;
    }
    io.write("THEME dark ");
    io.write(themeName(gfx.gfxGetTheme(g)));
    io.write("\n");
    if (!gfx.gfxSetTheme(g, .white)) {
        gfx.gfxClose(g);
        io.write("THEME white FAIL\n");
        @exit(@intCast(u8, 1));
        return;
    }
    io.write("THEME white ");
    io.write(themeName(gfx.gfxGetTheme(g)));
    io.write("\n");
    gfx.gfxClose(g);
    io.write("THEMETEST OK\n");
}

// Live-pump event selftest (real window only): scripted mouse/focus injection
// through the same PAL pump, then an idle wait that must time out.
fn runEventSelftest(g: *gfx.Gfx) bool {
    var all_ok = true;
    var ev: gfx.Event = undefined;
    // Drop startup events (e.g. an initial focus transition) so each case is
    // measured against its own injection.
    while (gfx.gfxPollEvent(g, &ev)) {}

    // (1) injected mouse move -> mouse_move with client-pixel px/py
    var ok_mouse = false;
    if (gfx.gfxTestMouse(g, 200, 120)) {
        var guard: u32 = 0;
        while (guard < 8 and !ok_mouse) : (guard += 1) {
            if (!gfx.gfxWaitEvent(g, 1000)) break;
            while (gfx.gfxPollEvent(g, &ev)) {
                if (ev.kind == .mouse_move) {
                    ok_mouse = (ev.px == 200 and ev.py == 120);
                }
            }
        }
    }
    if (ok_mouse) {
        io.write("ok - mouse_move px=200 py=120\n");
    } else {
        io.write("FAIL - mouse_move px=200 py=120\n");
        all_ok = false;
    }

    // (2) focus lost then gained (synthetic override through pollFocus)
    var ok_lost = false;
    gfx.gfxTestFocus(g, false);
    var guard: u32 = 0;
    while (guard < 8 and !ok_lost) : (guard += 1) {
        if (!gfx.gfxWaitEvent(g, 1000)) break;
        while (gfx.gfxPollEvent(g, &ev)) {
            if (ev.kind == .focus_lost) ok_lost = true;
        }
    }
    if (ok_lost) {
        io.write("ok - focus_lost\n");
    } else {
        io.write("FAIL - focus_lost\n");
        all_ok = false;
    }

    var ok_gained = false;
    gfx.gfxTestFocus(g, true);
    guard = 0;
    while (guard < 8 and !ok_gained) : (guard += 1) {
        if (!gfx.gfxWaitEvent(g, 1000)) break;
        while (gfx.gfxPollEvent(g, &ev)) {
            if (ev.kind == .focus_gained) ok_gained = true;
        }
    }
    if (ok_gained) {
        io.write("ok - focus_gained\n");
    } else {
        io.write("FAIL - focus_gained\n");
        all_ok = false;
    }

    // (3) no events -> the wait must time out, report false, and actually
    // spend the timeout (not return false immediately).
    while (gfx.gfxPollEvent(g, &ev)) {}
    const t0 = GetTickCount();
    const woke = gfx.gfxWaitEvent(g, 60);
    const t1 = GetTickCount();
    const elapsed = t1 - t0;
    if (!woke and elapsed >= 40) {
        io.write("ok - idle_wait_timeout\n");
    } else {
        io.write("FAIL - idle_wait_timeout\n");
        all_ok = false;
    }
    return all_ok;
}

// Frozen Task 2 present/clear cost gate (windowed only). Drains startup/focus
// events, resets the cell work counters, then asserts the exact cumulative
// spec §10.6 sequence through the shared retained surface/presenter. Every
// step also asserts the documented C4 GfxWork mirror mapping via shWorkMap.
fn reportPresent(g: *gfx.Gfx, label: []const u8, p: u32, cs: u32, fp: u32, fc: u32) bool {
    var w: gfx.GfxWork = undefined;
    gfx.gfxTestWork(g, &w);
    const ok = w.presents == p and w.clean_skips == cs and
        w.forced_presents == fp and w.fill_calls == fc and shWorkMap(g);
    if (ok) {
        io.write("ok - present ");
    } else {
        io.write("FAIL - present ");
    }
    io.write(label);
    io.write(" presents=");
    io.printInt(@intCast(i32, w.presents));
    io.write(" clean_skips=");
    io.printInt(@intCast(i32, w.clean_skips));
    io.write(" forced_presents=");
    io.printInt(@intCast(i32, w.forced_presents));
    io.write(" fill_calls=");
    io.printInt(@intCast(i32, w.fill_calls));
    io.write("\n");
    return ok;
}

fn runPresentTest(g: *gfx.Gfx) bool {
    var ev: gfx.Event = undefined;
    // Drain startup/focus events so they cannot perturb the measured sequence.
    while (gfx.gfxPollEvent(g, &ev)) {}
    gfx.gfxTestWorkReset(g);
    var ok = true;
    var surf: std_cell.Surface = undefined;
    if (!initDemoSurface(&surf, @intCast(u16, COLS), @intCast(u16, ROWS))) {
        io.write("FAIL - present surface init\n");
        return false;
    }

    if (!gfx.gfxPresentCells(g, &surf)) {
        io.write("FAIL - present first\n");
        return false;
    }
    if (!reportPresent(g, "first", 1, 0, 0, 0)) ok = false;

    if (!gfx.gfxPresentCells(g, &surf)) {
        io.write("FAIL - present clean\n");
        return false;
    }
    if (!reportPresent(g, "clean", 1, 1, 0, 0)) ok = false;

    gfx.gfxRequestPresent(g);
    if (!gfx.gfxPresentCells(g, &surf)) {
        io.write("FAIL - present request\n");
        return false;
    }
    if (!reportPresent(g, "request", 2, 1, 1, 0)) ok = false;

    std_cell.surfaceClear(&surf, 8);
    if (!gfx.gfxPresentCells(g, &surf)) {
        io.write("FAIL - present clear\n");
        return false;
    }
    if (!reportPresent(g, "clear", 3, 1, 1, 20)) ok = false;

    _ = gfx.gfxCellRestore(g);
    if (!gfx.gfxPresentCells(g, &surf)) {
        io.write("FAIL - present restore\n");
        return false;
    }
    if (!reportPresent(g, "restore", 4, 1, 2, 40)) ok = false;

    std_cell.surfaceFillRect(&surf, 2, 2, 10, 4, 8, 8);
    if (!gfx.gfxPresentCells(g, &surf)) {
        io.write("FAIL - present fill_same\n");
        return false;
    }
    if (!reportPresent(g, "fill_same", 5, 1, 2, 44)) ok = false;

    std_cell.surfaceFillRect(&surf, 2, 2, 10, 4, 15, 4);
    if (!gfx.gfxPresentCells(g, &surf)) {
        io.write("FAIL - present fill_border\n");
        return false;
    }
    if (!reportPresent(g, "fill_border", 6, 1, 2, 48)) ok = false;

    return ok;
}

// Frozen Task 3 cell run-text gate (windowed only). After a 40-character
// gfxDrawText the run compositor must report exactly one run/upload and no
// per-glyph blits or background fills. The grid is compared byte-for-byte with
// the same drawing through the memory (atlas-less) fallback path.
const TEXT_TEST_STR: []const u8 = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcd";
const GRID_BUF_MAX: usize = @intCast(usize, ROWS * (COLS + 1));

// Test-only expectation follows the same exact "1" switch read by pal.open.
fn forceTextFallback() bool {
    const lit: []const u8 = "Z98_GFX_FORCE_TEXT_FALLBACK";
    var name: [32]u8 = undefined;
    var i: usize = 0;
    while (i < lit.len) : (i += 1) name[i] = lit[i];
    name[lit.len] = 0;
    var buf: [8]u8 = undefined;
    const n = GetEnvironmentVariableA(@ptrCast([*]const u8, &name[0]),
        @ptrCast([*]u8, &buf[0]), 8);
    return n == 1 and buf[0] == 49; // "1"
}

fn reportText(g: *gfx.Gfx, label: []const u8, w: *const gfx.GfxWork,
    runs: u32, uploads: u32, blits: u32) bool {
    const ok = w.text_runs == runs and w.text_uploads == uploads
        and w.text_glyph_blits == blits and w.text_bg_fills == 0
        and shWorkMap(g);
    if (ok) {
        io.write("ok - text ");
    } else {
        io.write("FAIL - text ");
    }
    io.write(label);
    io.write(" text_runs=");
    io.printInt(@intCast(i32, w.text_runs));
    io.write(" text_uploads=");
    io.printInt(@intCast(i32, w.text_uploads));
    io.write(" text_glyph_blits=");
    io.printInt(@intCast(i32, w.text_glyph_blits));
    io.write(" text_bg_fills=");
    io.printInt(@intCast(i32, w.text_bg_fills));
    io.write("\n");
    return ok;
}

fn gridEq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn runTextTest(g: *gfx.Gfx) bool {
    var ev: gfx.Event = undefined;
    while (gfx.gfxPollEvent(g, &ev)) {}
    gfx.gfxTestWorkReset(g);
    var ok = true;
    var surf: std_cell.Surface = undefined;
    if (!initDemoSurface(&surf, @intCast(u16, COLS), @intCast(u16, ROWS))) {
        io.write("FAIL - text surface init\n");
        return false;
    }
    std_cell.surfaceDrawText(&surf, 0, 0, TEXT_TEST_STR, 14, 0);
    if (!gfx.gfxPresentCells(g, &surf)) {
        io.write("FAIL - text present\n");
        return false;
    }
    var w: gfx.GfxWork = undefined;
    gfx.gfxTestWork(g, &w);
    const info = gfx.gfxPresenterInfo(g);
    const cache_active = info.kind == .glyph and info.caps.glyph_cache;
    const text_len: u32 = @intCast(u32, TEXT_TEST_STR.len);
    if (forceTextFallback()) {
        if (!reportText(g, "fallback", &w, 0, 0, text_len * 2)) ok = false;
    } else if (cache_active) {
        if (!reportText(g, "run", &w, 1, text_len, text_len)) ok = false;
    } else if (info.kind == .memory) {
        if (!reportText(g, "run", &w, 1, 0, 0)) ok = false;
    } else {
        if (!reportText(g, "run", &w, 1, 1, 0)) ok = false;
    }

    // Snapshot the windowed grid before the single global Gfx is reused.
    // Refuse a dump larger than this fixed grid instead of comparing a prefix.
    var wgrid: [GRID_BUF_MAX]u8 = undefined;
    const wsrc = gfx.gfxDumpGrid(g);
    if (wsrc.len > wgrid.len) {
        io.write("FAIL - text grid dump exceeds compare buffer\n");
        return false;
    }
    const wlen: usize = wsrc.len;
    var i: usize = 0;
    while (i < wlen) : (i += 1) wgrid[i] = wsrc[i];

    // Existing atlas-less fallback path: the memory Gfx writes the same cells
    // without any glyph/atlas GDI. Its grid must match the windowed run.
    gfx.gfxClose(g);
    var fallback_ok = true;
    const mg = gfx.gfxOpenMemory(COLS, ROWS) catch {
        io.write("FAIL - text fallback open\n");
        return false;
    };
    gfx.gfxDrawText(mg, 0, 0, TEXT_TEST_STR, 14, 0);
    const mgrid = gfx.gfxDumpGrid(mg);
    if (!gridEq(wgrid[0..wlen], mgrid)) fallback_ok = false;
    gfx.gfxClose(mg);
    if (fallback_ok) {
        io.write("ok - text fallback grid identical\n");
    } else {
        io.write("FAIL - text fallback grid identical\n");
        ok = false;
    }
    return ok;
}

// Shared CPU cell presenter/glyph-cache/bridge gate (Task C4).
const SH_COLS: u16 = 12;
const SH_ROWS: u16 = 5;
const SH_CELLS: usize = 60;
var g_sh_front: [SH_CELLS]std_cell.Cell = undefined;
var g_sh_back: [SH_CELLS]std_cell.Cell = undefined;

fn shRequire(cond: bool, what: []const u8) void {
    if (!cond) {
        io.write("FAIL - shared ");
        io.write(what);
        io.write("\n");
        @exit(@intCast(u8, 1));
    }
}

fn shStatsGet(g: *gfx.Gfx, out: *std_present.PresenterStats) void {
    gfx.gfxPresenterStats(g, out);
}

fn shContains(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len and hay[i + j] == needle[j]) : (j += 1) {}
        if (j == needle.len) return true;
    }
    return false;
}

fn shCell(surf: *const std_cell.Surface, x: u16, y: u16) u8 {
    const idx: usize = @intCast(usize, y) * @intCast(usize, surf.cols) + @intCast(usize, x);
    return surf.front[idx].ch;
}

fn shWriteHex32(v: u32) void {
    const digits: []const u8 = "0123456789abcdef";
    var i: u32 = 0;
    while (i < 8) : (i += 1) {
        const sh: u5 = @intCast(u5, (7 - i) * 4);
        const n: usize = @intCast(usize, (v >> sh) & 15);
        io.writeByte(digits[n]);
    }
}

fn shWorkMap(g: *gfx.Gfx) bool {
    var w: gfx.GfxWork = undefined;
    var p: std_present.PresenterStats = undefined;
    gfx.gfxTestWork(g, &w);
    gfx.gfxPresenterStats(g, &p);
    if (w.presents != p.presents) return false;
    if (w.clean_skips != p.clean_skips) return false;
    if (w.forced_presents != p.forced_presents) return false;
    if (w.fill_calls != p.fill_calls) return false;
    if (w.text_runs != p.cell_runs) return false;
    if (w.text_uploads != p.glyph_cache_misses) return false;
    if (w.text_glyph_blits != p.glyph_blits) return false;
    if (w.text_bg_fills != 0) return false;
    return true;
}

fn shInitSurface(out: *std_cell.Surface) void {
    shRequire(std_cell.surfaceInit(out, g_sh_front[0..], g_sh_back[0..], SH_COLS, SH_ROWS),
        "surface init");
}

const SH_INITIAL_ROWS = [_][]const u8{
    "abcdefghi", "jklmnopqr", "stuvwxyz0", "123456789", "!@#$%^&*(",
};
const SH_FINAL_ROWS = [_][]const u8{
    "stuvwxyz0", "123456789", "!@#$%^&*(", "new3abcde", "new4fghij",
};
const SH_GUTTER = [_][]const u8{ " 1|", " 2|", " 3|", " 4|", " 5|" };

fn shPaintGutter(surf: *std_cell.Surface) void {
    var y: u16 = 0;
    while (y < SH_ROWS) : (y += 1) {
        std_cell.surfaceDrawText(surf, 0, @intCast(i32, y),
            SH_GUTTER[@intCast(usize, y)], 7, 1);
    }
}

fn shPaintOverlays(surf: *std_cell.Surface) void {
    std_cell.surfaceDrawText(surf, 9, 0, "OVR", 0, 4);
    std_cell.surfaceDrawText(surf, 5, 1, "SEL", 0, 6);
}

fn shPaintInitial(surf: *std_cell.Surface) void {
    std_cell.surfaceClear(surf, 0);
    var y: u16 = 0;
    while (y < SH_ROWS) : (y += 1) {
        std_cell.surfaceDrawText(surf, 3, @intCast(i32, y),
            SH_INITIAL_ROWS[@intCast(usize, y)], 14, 0);
    }
    shPaintGutter(surf);
    shPaintOverlays(surf);
}

fn shPaintExpected(surf: *std_cell.Surface) void {
    std_cell.surfaceClear(surf, 0);
    var y: u16 = 0;
    while (y < SH_ROWS) : (y += 1) {
        std_cell.surfaceDrawText(surf, 3, @intCast(i32, y),
            SH_FINAL_ROWS[@intCast(usize, y)], 14, 0);
    }
    shPaintGutter(surf);
    shPaintOverlays(surf);
}

fn shPaintScrollOverlays(surf: *std_cell.Surface) void {
    var y: u16 = 3;
    while (y < SH_ROWS) : (y += 1) {
        std_cell.surfaceDrawText(surf, 3, @intCast(i32, y),
            SH_FINAL_ROWS[@intCast(usize, y)], 14, 0);
    }
    shPaintGutter(surf);
    shPaintOverlays(surf);
}

fn shCellsMatch(a: *const std_cell.Surface, b: *const std_cell.Surface) bool {
    if (a.cols != b.cols or a.rows != b.rows) return false;
    const n: usize = @intCast(usize, a.cols) * @intCast(usize, a.rows);
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const ca = a.front[i];
        const cb = b.front[i];
        if (ca.ch != cb.ch or ca.fg != cb.fg or ca.bg != cb.bg or
            ca.attr != cb.attr) return false;
    }
    return true;
}

fn runSharedMemoryTest() void {
    const g = gfx.gfxOpenMemory(SH_COLS, SH_ROWS) catch {
        shRequire(false, "memory open");
        return;
    };
    const info = gfx.gfxPresenterInfo(g);
    shRequire(info.kind == .memory, "memory presenter kind");
    shRequire(strEq(info.name, "memory"), "memory presenter name");
    shRequire(!info.caps.hardware_scroll and !info.caps.hardware_scale and !info.caps.glyph_cache,
        "memory presenter caps");
    var st: std_present.PresenterStats = undefined;
    shStatsGet(g, &st);
    shRequire(st.presents == 0 and st.clean_skips == 0 and st.glyph_cache_hits == 0
        and st.glyph_cache_misses == 0 and st.glyph_blits == 0 and st.present_ticks == 0,
        "memory stats defaults");
    io.write("ok - shared mem info\n");

    var surf: std_cell.Surface = undefined;
    shInitSurface(&surf);
    std_cell.surfaceClear(&surf, 0);
    std_cell.surfaceDrawText(&surf, 0, 0, "MEM", 14, 0);
    shRequire(gfx.gfxPresentCells(g, &surf), "memory present");
    shStatsGet(g, &st);
    shRequire(st.presents == 1 and st.changed_cells == 3 and st.cell_runs == 1,
        "memory first present stats");
    shRequire(shContains(gfx.gfxDumpGrid(g), "MEM"), "memory dump mirror");
    shRequire(shWorkMap(g), "memory work map");
    io.write("ok - shared mem present\n");

    shRequire(gfx.gfxPresentCells(g, &surf), "memory idle present");
    shStatsGet(g, &st);
    shRequire(st.presents == 1 and st.clean_skips == 1, "memory idle clean skip");
    io.write("ok - shared mem idle\n");

    gfx.gfxInvalidateAll(g);
    shRequire(gfx.gfxPresentCells(g, &surf), "memory invalidated present");
    shStatsGet(g, &st);
    shRequire(st.presents == 2 and st.forced_presents == 1
        and st.changed_cells == 63, "memory invalidation stats");
    io.write("ok - shared mem invalidation\n");

    std_cell.surfaceClear(&surf, 0);
    std_cell.surfaceDrawText(&surf, 0, 0, "TOP", 14, 0);
    std_cell.surfaceDrawText(&surf, 0, 1, "MID", 14, 0);
    std_cell.surfaceDrawText(&surf, 0, 2, "LOW", 14, 0);
    shRequire(gfx.gfxPresentCells(g, &surf), "memory rows present");
    shRequire(gfx.gfxScrollCells(g, &surf, 0, 0, SH_COLS, SH_ROWS, 1), "memory scroll +1");
    shStatsGet(g, &st);
    shRequire(st.scroll_calls == 1 and st.scroll_ok == 1, "memory scroll stats");
    shRequire(shCell(&surf, 0, 0) == ' ' and shCell(&surf, 0, 1) == 'T'
        and shCell(&surf, 0, 2) == 'M' and shCell(&surf, 0, 3) == 'L'
        and shCell(&surf, 0, 4) == ' ', "memory single shift");
    shRequire(shWorkMap(g), "memory scroll work map");
    io.write("ok - shared mem scroll\n");

    var sink: std_present.CellSink = undefined;
    gfx.gfxCellSink(g, &sink);
    shRequire(sink.scroll_fn(sink.ctx, &surf, 0, 0, @intCast(i32, SH_COLS),
        @intCast(i32, SH_ROWS), -1), "memory sink scroll");
    shRequire(shCell(&surf, 0, 0) == 'T' and shCell(&surf, 0, 1) == 'M'
        and shCell(&surf, 0, 2) == 'L', "memory sink single shift");
    shRequire(sink.present_fn(sink.ctx, &surf), "memory sink present");
    shStatsGet(g, &st);
    shRequire(st.scroll_calls == 2 and st.scroll_ok == 2, "memory sink scroll stats");
    shRequire(shWorkMap(g), "memory sink work map");
    io.write("ok - shared mem sink\n");

    shRequire(shWorkMap(g), "memory final work map");
    gfx.gfxClose(g);
}

fn runSharedWindowTest() bool {
    const g = gfx.gfxOpen("z98 shared cell presenter", SH_COLS, SH_ROWS) catch {
        shRequire(false, "window open");
        return false;
    };
    var ev: gfx.Event = undefined;
    while (gfx.gfxPollEvent(g, &ev)) {}
    gfx.gfxTestWorkReset(g);

    var info = gfx.gfxPresenterInfo(g);
    shRequire(info.kind != .memory, "window presenter not memory");
    shRequire(strEq(info.name, std_present.presenterName(info.kind)), "presenter name");
    shRequire(!info.caps.hardware_scale, "presenter caps hardware_scale false");
    if (info.kind == .d3d7) {
        shRequire(info.caps.hardware_scroll, "d3d7 hardware_scroll cap");
    } else {
        shRequire(!info.caps.hardware_scroll, "cpu presenter hardware_scroll off");
    }
    if (info.kind == .gdi or info.kind == .memory) {
        shRequire(!info.caps.glyph_cache, "gdi/memory glyph cache off");
    }
    io.write("shared info kind=");
    io.write(info.name);
    io.write(" glyph_cache=");
    var gc: i32 = 0;
    if (info.caps.glyph_cache) gc = 1;
    io.printInt(gc);
    io.write("\n");
    io.write("shared fallback=");
    var fb: i32 = 0;
    if (gfx.gfxPresenterFallback(g)) fb = 1;
    io.printInt(fb);
    io.write("\n");

    var surf: std_cell.Surface = undefined;
    shInitSurface(&surf);
    std_cell.surfaceClear(&surf, 0);
    std_cell.surfaceDrawText(&surf, 0, 0, "HELLO", 14, 0);
    shRequire(gfx.gfxPresentCells(g, &surf), "window present");
    var st: std_present.PresenterStats = undefined;
    shStatsGet(g, &st);
    shRequire(st.presents == 1 and st.changed_cells >= 5 and st.cell_runs >= 1,
        "window first present stats");
    shRequire(shContains(gfx.gfxDumpGrid(g), "HELLO"), "window dump mirror");
    const cache_active = info.kind == .glyph and info.caps.glyph_cache;
    if (cache_active) {
        shRequire(st.glyph_cache_misses >= 4 and st.glyph_cache_hits >= 1
            and st.glyph_blits >= 5, "window first glyph cache stats");
    }
    shRequire(shWorkMap(g), "window first work map");
    io.write("ok - shared window present\n");

    var before: std_present.PresenterStats = undefined;
    shStatsGet(g, &before);
    shRequire(gfx.gfxPresentCells(g, &surf), "window idle present");
    shStatsGet(g, &st);
    shRequire(st.presents == before.presents and st.clean_skips == before.clean_skips + 1,
        "window idle zero presents");
    io.write("ok - shared idle zero presents\n");

    gfx.gfxInvalidateAll(g);
    shStatsGet(g, &before);
    shRequire(gfx.gfxPresentCells(g, &surf), "window invalidated present");
    shStatsGet(g, &st);
    shRequire(st.presents == before.presents + 1
        and st.forced_presents == before.forced_presents + 1
        and st.changed_cells >= before.changed_cells + @intCast(u32, SH_CELLS),
        "window generation invalidation");
    if (cache_active) {
        shRequire(st.glyph_cache_hits > before.glyph_cache_hits
            and st.glyph_cache_misses == before.glyph_cache_misses,
            "window glyph cache hits on forced repaint");
    }
    shRequire(shContains(gfx.gfxDumpGrid(g), "HELLO"), "window invalidated dump");
    shRequire(shWorkMap(g), "window invalidation work map");
    io.write("ok - shared generation cache\n");

    shRequire(gfx.gfxSetTheme(g, .dark), "window theme set");
    shStatsGet(g, &before);
    shRequire(gfx.gfxPresentCells(g, &surf), "window theme present");
    shStatsGet(g, &st);
    shRequire(st.presents == before.presents + 1
        and st.forced_presents == before.forced_presents + 1
        and st.changed_cells >= before.changed_cells + @intCast(u32, SH_CELLS),
        "window theme invalidation");
    if (cache_active) {
        shRequire(st.glyph_cache_misses >= before.glyph_cache_misses + 4,
            "window theme cache invalidation");
    }
    shRequire(shContains(gfx.gfxDumpGrid(g), "HELLO"), "window theme dump");
    shRequire(shWorkMap(g), "window theme work map");
    io.write("ok - shared theme invalidation\n");

    var sink: std_present.CellSink = undefined;
    gfx.gfxCellSink(g, &sink);
    shRequire(sink.present_fn(sink.ctx, &surf), "window sink present");
    io.write("ok - shared sink\n");

    std_cell.surfaceClear(&surf, 0);
    std_cell.surfaceDrawText(&surf, 0, 0, "TOP", 14, 0);
    std_cell.surfaceDrawText(&surf, 0, 1, "MID", 14, 0);
    std_cell.surfaceDrawText(&surf, 0, 2, "LOW", 14, 0);
    shRequire(gfx.gfxPresentCells(g, &surf), "window rows present");
    const stn = gfx.gfxNativeState(g);
    const is_gdi = stn.backend == 2;
    shStatsGet(g, &before);
    const scrolled = gfx.gfxScrollCells(g, &surf, 0, 0, SH_COLS, SH_ROWS, 1);
    shStatsGet(g, &st);
    shRequire(st.scroll_calls == before.scroll_calls + 1, "window scroll call count");
    if (is_gdi) shRequire(scrolled, "gdi shared scroll succeeds");
    if (scrolled) {
        shRequire(st.scroll_ok == before.scroll_ok + 1, "scroll_ok increments");
        shRequire(shCell(&surf, 0, 0) == ' ' and shCell(&surf, 0, 1) == 'T'
            and shCell(&surf, 0, 2) == 'M' and shCell(&surf, 0, 3) == 'L'
            and shCell(&surf, 0, 4) == ' ', "scroll single shift");
        std_cell.surfaceDrawText(&surf, 0, 0, "NEW", 14, 0);
        shRequire(gfx.gfxPresentCells(g, &surf), "scroll present");
        shRequire(shContains(gfx.gfxDumpGrid(g), "NEW\nTOP\nMID\nLOW\n"),
            "scroll equivalence");
    } else {
        shRequire(st.scroll_ok == before.scroll_ok, "fallback scroll_ok unchanged");
        shRequire(shCell(&surf, 0, 0) == 'T' and shCell(&surf, 0, 1) == 'M'
            and shCell(&surf, 0, 2) == 'L', "fallback no shift");
        shRequire(gfx.gfxPresentCells(g, &surf), "fallback scroll present");
        shStatsGet(g, &st);
        shRequire(st.changed_cells >= before.changed_cells + @intCast(u32, SH_CELLS),
            "fallback full rect repaint");
        shRequire(st.forced_presents == before.forced_presents + 1,
            "fallback forced present");
        shRequire(shContains(gfx.gfxDumpGrid(g), "TOP\nMID\nLOW\n"),
            "fallback scroll grid");
    }
    shRequire(shWorkMap(g), "window scroll work map");
    io.write("ok - shared scroll\n");

    // Overlays/gutter/selection stay absolute across a scroll and must equal a
    // fresh full repaint. Successful backend scrolls shift the target once and
    // repaint only the exposed/overlay cells; failed scrolls repaint the whole
    // requested rect without shifting (presenter-interchangeable result).
    shInitSurface(&surf);
    shPaintInitial(&surf);
    std_cell.surfaceInvalidateAll(&surf);
    shRequire(gfx.gfxPresentCells(g, &surf), "overlay initial present");
    shStatsGet(g, &before);
    const scrolled2 = gfx.gfxScrollCells(g, &surf, 0, 0, SH_COLS, SH_ROWS, -2);
    shStatsGet(g, &st);
    shRequire(st.scroll_calls == before.scroll_calls + 1, "overlay scroll call count");
    if (scrolled2) {
        shRequire(st.scroll_ok == before.scroll_ok + 1, "overlay scroll_ok");
        shPaintScrollOverlays(&surf);
    } else {
        shRequire(st.scroll_ok == before.scroll_ok, "overlay fallback scroll_ok");
        shPaintExpected(&surf);
    }
    shRequire(gfx.gfxPresentCells(g, &surf), "overlay scroll present");
    var ref_front: [SH_CELLS]std_cell.Cell = undefined;
    var ref_back: [SH_CELLS]std_cell.Cell = undefined;
    var ref: std_cell.Surface = undefined;
    shRequire(std_cell.surfaceInit(&ref, ref_front[0..], ref_back[0..], SH_COLS, SH_ROWS),
        "overlay reference init");
    shPaintExpected(&ref);
    std_cell.surfaceCommit(&ref);
    shRequire(shCellsMatch(&surf, &ref), "overlay scroll equals full repaint");
    var dump_a: [256]u8 = undefined;
    var dump_b: [256]u8 = undefined;
    const na = std_cell.surfaceDumpCells(&surf, dump_a[0..]);
    const nb = std_cell.surfaceDumpCells(&ref, dump_b[0..]);
    shRequire(na == nb, "overlay dump length");
    var di: usize = 0;
    while (di < na) : (di += 1) {
        shRequire(dump_a[di] == dump_b[di], "overlay dump bytes");
    }
    const scroll_dump = gfx.gfxDumpGrid(g);
    shRequire(scroll_dump.len == na, "overlay grid mirror length");
    di = 0;
    while (di < na) : (di += 1) {
        shRequire(scroll_dump[di] == dump_a[di], "overlay grid mirror bytes");
    }
    const shash = metrics.hashBytes(dump_a[0..na]);
    io.write("shared scroll hash=");
    shWriteHex32(shash);
    io.write("\n");
    shRequire(shWorkMap(g), "overlay scroll work map");
    io.write("ok - shared scroll overlays-gutter-selection\n");

    shStatsGet(g, &before);
    _ = gfx.gfxCellRestore(g);
    shRequire(gfx.gfxPresentCells(g, &surf), "restore present");
    shStatsGet(g, &st);
    shRequire(st.presents == before.presents + 1
        and st.forced_presents == before.forced_presents + 1
        and st.changed_cells >= before.changed_cells + @intCast(u32, SH_CELLS),
        "restore full repaint");
    shRequire(shCellsMatch(&surf, &ref), "restore cells preserved");
    shRequire(shWorkMap(g), "restore work map");
    io.write("ok - shared restore full repaint\n");

    shRequire(gfx.gfxTestResize(g, 14, 6), "window resize request");
    var saw_resize = false;
    var guard: u32 = 0;
    while (guard < 64 and !saw_resize) : (guard += 1) {
        if (!gfx.gfxPollEvent(g, &ev)) break;
        if (ev.kind == .resize) {
            shRequire(ev.cols == 14 and ev.rows == 6, "resize dims");
            saw_resize = true;
        }
    }
    shRequire(saw_resize, "resize event");
    shStatsGet(g, &before);
    shRequire(gfx.gfxPresentCells(g, &surf), "window resize present");
    shStatsGet(g, &st);
    shRequire(st.presents == before.presents + 1
        and st.forced_presents == before.forced_presents + 1
        and st.changed_cells >= before.changed_cells + @intCast(u32, SH_CELLS),
        "window resize generation invalidation");
    shRequire(shWorkMap(g), "window resize work map");
    io.write("ok - shared resize invalidation\n");

    shRequire(shWorkMap(g), "window final work map");
    gfx.gfxClose(g);

    const g2 = gfx.gfxOpen("z98 shared cell presenter reopen", SH_COLS, SH_ROWS) catch {
        shRequire(false, "window reopen");
        return false;
    };
    while (gfx.gfxPollEvent(g2, &ev)) {}
    gfx.gfxTestWorkReset(g2);
    var surf2: std_cell.Surface = undefined;
    shRequire(std_cell.surfaceInit(&surf2, g_sh_front[0..], g_sh_back[0..], SH_COLS, SH_ROWS),
        "reopen surface init");
    std_cell.surfaceClear(&surf2, 0);
    std_cell.surfaceDrawText(&surf2, 0, 0, "Z", 14, 0);
    shRequire(gfx.gfxPresentCells(g2, &surf2), "reopen present");
    var st2: std_present.PresenterStats = undefined;
    shStatsGet(g2, &st2);
    const info2 = gfx.gfxPresenterInfo(g2);
    if (info2.kind == .glyph and info2.caps.glyph_cache) {
        shRequire(st2.glyph_cache_misses >= 1, "reopen cache fresh");
    }
    shRequire(shWorkMap(g2), "reopen work map");
    gfx.gfxClose(g2);
    io.write("ok - shared reopen\n");
    return true;
}

fn runSharedTest() void {
    runSharedMemoryTest();
    _ = runSharedWindowTest();
    io.write("SHARED_TEST OK\n");
}

const GFX_DEMO_BENCH_HASH_FULL: u32 = 1124745569;

const BenchOpts = struct {
    mode: []const u8,
    scenario: []const u8,
    frames: u32,
    windowed: bool,
    verify: bool,
    presenter: []const u8,
    hardware: []const u8,
};

fn benchFail(msg: []const u8) noreturn {
    io.write("gfx_demo: ");
    io.write(msg);
    io.write("\n");
    @exit(@intCast(u8, 2));
    while (true) {}
}

fn benchPresenterValid(s: []const u8) bool {
    return strEq(s, "auto") or strEq(s, "gdi") or strEq(s, "glyph") or
        strEq(s, "memory") or strEq(s, "d3d7");
}

fn benchInitSample(opt: *const BenchOpts, sc: metrics.Scenario,
    presenter: []const u8, fallback: bool) metrics.Sample {
    return metrics.Sample{
        .mode = opt.mode,
        .scenario = metrics.scenarioName(sc),
        .app = "gfx_demo",
        .hardware = opt.hardware,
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

fn benchOpen(windowed: bool) *gfx.Gfx {
    if (windowed) {
        var title: []const u8 = "z98 gfx demo bench";
        return gfx.gfxOpen(title, COLS, ROWS) catch {
            io.write("gfx_demo: bench gfxOpen failed\n");
            @exit(@intCast(u8, 1));
            return undefined;
        };
    }
    return gfx.gfxOpenMemory(COLS, ROWS) catch {
        io.write("gfx_demo: bench gfxOpenMemory failed\n");
        @exit(@intCast(u8, 1));
        return undefined;
    };
}

fn runBenchScenario(sc: metrics.Scenario, opt: *const BenchOpts,
    out: *metrics.Sample) bool {
    var app = App{
        .cx = 4,
        .cy = 10,
        .clicks = 0,
        .wheel = 0,
        .frames = 0,
        .quit = false,
        .resized = false,
        .disp_cols = COLS,
        .disp_rows = ROWS,
        .last_ch = 0,
    };
    const g = benchOpen(opt.windowed);
    var ev: gfx.Event = undefined;
    while (gfx.gfxPollEvent(g, &ev)) {}
    var surf: std_cell.Surface = undefined;
    var surf_ready: bool = false;

    // Prime the first present once with the production paint path so idle
    // frames measure clean skips rather than the initial window present.
    if (!paintFrame(g, &surf, &surf_ready, &app)) {
        io.write("gfx_demo: bench prime present failed\n");
        gfx.gfxClose(g);
        return false;
    }
    const prime_hash = metrics.hashBytes(gfx.gfxDumpGrid(g));
    gfx.gfxTestWorkReset(g);

    var presenter: []const u8 = "memory";
    var fallback = false;
    if (opt.windowed) {
        const info = gfx.gfxPresenterInfo(g);
        presenter = info.name;
        fallback = gfx.gfxPresenterFallback(g);
    }
    var sample = benchInitSample(opt, sc, presenter, fallback);

    const freq = benchFreq();
    const total_start = benchNow();
    var paint_us: u64 = 0;
    var present_us: u64 = 0;

    var f: u32 = 0;
    while (f < opt.frames) : (f += 1) {
        if (sc == .cell_full) {
            app.frames = f + 1;
            const t0 = benchNow();
            var ok = paintBack(g, &surf, &surf_ready, &app);
            const t1 = benchNow();
            paint_us += metrics.ticksToUs(t1 - t0, freq);
            const tp0 = benchNow();
            if (ok) ok = gfx.gfxPresentCells(g, &surf);
            const tp1 = benchNow();
            present_us += metrics.ticksToUs(tp1 - tp0, freq);
            if (!ok) {
                io.write("gfx_demo: bench full frame failed\n");
                gfx.gfxClose(g);
                return false;
            }
        } else {
            const tp0 = benchNow();
            const ok = gfx.gfxPresentCells(g, &surf);
            const tp1 = benchNow();
            present_us += metrics.ticksToUs(tp1 - tp0, freq);
            if (!ok) {
                io.write("gfx_demo: bench idle frame failed\n");
                gfx.gfxClose(g);
                return false;
            }
        }
    }
    const total_end = benchNow();
    sample.total_us = metrics.ticksToUs(total_end - total_start, freq);

    if (opt.verify) {
        const h = metrics.hashBytes(gfx.gfxDumpGrid(g));
        if (sc == .cell_idle) {
            if (h != prime_hash) {
                io.write("gfx_demo: VERIFY FAIL scenario=cell_idle hash=");
                io.printInt(@intCast(i32, h));
                io.write("\n");
                gfx.gfxClose(g);
                return false;
            }
        } else if (opt.frames == 30) {
            if (h != GFX_DEMO_BENCH_HASH_FULL) {
                io.write("gfx_demo: VERIFY FAIL scenario=cell_full hash=");
                io.printInt(@intCast(i32, h));
                io.write("\n");
                gfx.gfxClose(g);
                return false;
            }
        } else if (h == 0) {
            io.write("gfx_demo: VERIFY FAIL scenario=cell_full empty hash\n");
            gfx.gfxClose(g);
            return false;
        }
    }

    var pst: std_present.PresenterStats = undefined;
    gfx.gfxPresenterStats(g, &pst);
    sample.cells = pst.changed_cells;
    sample.runs = pst.cell_runs;
    sample.presents = pst.presents;
    sample.skips = pst.clean_skips;
    sample.glyph_blits = pst.glyph_blits;
    sample.glyph_hits = pst.glyph_cache_hits;
    sample.glyph_misses = pst.glyph_cache_misses;
    sample.fills = pst.fill_calls;
    sample.paint_us = paint_us;
    sample.present_us = present_us;
    gfx.gfxClose(g);
    out.* = sample;
    return true;
}

fn runPresentBench(opt: *const BenchOpts) void {
    if (!strEq(opt.mode, "legacy") and !strEq(opt.mode, "shared")) {
        benchFail("--mode must be legacy or shared");
    }
    if (!benchPresenterValid(opt.presenter)) {
        benchFail("--presenter must be auto|gdi|glyph|memory|d3d7");
    }
    var scenarios: [2]metrics.Scenario = undefined;
    var n: usize = 0;
    if (strEq(opt.scenario, "all")) {
        scenarios[0] = .cell_full;
        scenarios[1] = .cell_idle;
        n = 2;
    } else if (strEq(opt.scenario, "cell_full")) {
        scenarios[0] = .cell_full;
        n = 1;
    } else if (strEq(opt.scenario, "cell_idle")) {
        scenarios[0] = .cell_idle;
        n = 1;
    } else {
        benchFail("unsupported --scenario for gfx_demo (use cell_full, cell_idle, all)");
    }
    var idx: usize = 0;
    while (idx < n) : (idx += 1) {
        var sample: metrics.Sample = undefined;
        if (!runBenchScenario(scenarios[idx], opt, &sample)) {
            io.write("gfx_demo: scenario failed: ");
            io.write(metrics.scenarioName(scenarios[idx]));
            io.write("\n");
            @exit(@intCast(u8, 1));
            return;
        }
        if (opt.verify) {
            if (scenarios[idx] == .cell_idle and
                (sample.presents != 0 or sample.cells != 0 or sample.runs != 0)) {
                io.write("gfx_demo: VERIFY FAIL idle non-zero presents/cells\n");
                @exit(@intCast(u8, 1));
                return;
            }
            if (scenarios[idx] == .cell_full and sample.presents == 0) {
                io.write("gfx_demo: VERIFY FAIL active zero presents\n");
                @exit(@intCast(u8, 1));
                return;
            }
        }
        var lbuf: [1024]u8 = undefined;
        const line = metrics.formatLine(&sample, lbuf[0..]) orelse {
            io.write("gfx_demo: formatLine failed\n");
            @exit(@intCast(u8, 1));
            return;
        };
        io.write(line);
        io.write("\n");
    }
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    var smoke: bool = false;
    var dump: bool = false;
    var selftest: bool = false;
    var theme_test: bool = false;
    var live_smoke: bool = false;
    var event_selftest: bool = false;
    var present_test: bool = false;
    var text_test: bool = false;
    var shared_test: bool = false;
    var smoke_n: u32 = 0;
    var present_bench: bool = false;
    var bench_mode: []const u8 = "legacy";
    var bench_scenario: []const u8 = "all";
    var bench_frames: u32 = 30;
    var bench_windowed: bool = false;
    var bench_headless: bool = false;
    var bench_verify: bool = false;
    var bench_presenter: []const u8 = "auto";
    var i: i32 = 1;
    while (i < argc) : (i += 1) {
        const a = argAt(argv, i);
        if (strEq(a, "--smoke")) {
            smoke = true;
            if (i + 1 < argc) {
                i += 1;
                smoke_n = parseU32(argAt(argv, i));
            }
            if (smoke_n == 0) smoke_n = 1;
        } else if (strEq(a, "--dump-grid")) {
            dump = true;
        } else if (strEq(a, "--selftest")) {
            selftest = true;
        } else if (strEq(a, "--theme-test")) {
            theme_test = true;
        } else if (strEq(a, "--live-smoke")) {
            live_smoke = true;
        } else if (strEq(a, "--event-selftest")) {
            event_selftest = true;
        } else if (strEq(a, "--present-test")) {
            present_test = true;
        } else if (strEq(a, "--text-test")) {
            text_test = true;
        } else if (strEq(a, "--shared-test")) {
            shared_test = true;
        } else if (strEq(a, "--present-bench")) {
            present_bench = true;
        } else if (strEq(a, "--mode")) {
            if (i + 1 >= argc) benchFail("--mode requires a value");
            i += 1;
            bench_mode = argAt(argv, i);
        } else if (strEq(a, "--scenario")) {
            if (i + 1 >= argc) benchFail("--scenario requires a value");
            i += 1;
            bench_scenario = argAt(argv, i);
        } else if (strEq(a, "--frames")) {
            if (i + 1 >= argc) benchFail("--frames requires a value");
            i += 1;
            const parsed = parseU32(argAt(argv, i));
            if (parsed == 0) benchFail("--frames must be a positive integer");
            bench_frames = parsed;
        } else if (strEq(a, "--headless")) {
            bench_headless = true;
        } else if (strEq(a, "--windowed")) {
            bench_windowed = true;
        } else if (strEq(a, "--verify")) {
            bench_verify = true;
        } else if (strEq(a, "--presenter")) {
            if (i + 1 >= argc) benchFail("--presenter requires a value");
            i += 1;
            bench_presenter = argAt(argv, i);
        }
    }
    if (present_bench) {
        if (bench_headless and bench_windowed) {
            benchFail("choose only one of --headless or --windowed");
        }
        const hw = benchHardware();
        const bopt = BenchOpts{
            .mode = bench_mode,
            .scenario = bench_scenario,
            .frames = bench_frames,
            .windowed = bench_windowed,
            .verify = bench_verify,
            .presenter = bench_presenter,
            .hardware = hw,
        };
        runPresentBench(&bopt);
        return;
    }

    if (theme_test) {
        runThemeTest();
        return;
    }

    if (shared_test) {
        runSharedTest();
        return;
    }

    if (selftest) {
        const w1 = gfx.gfxWheelLines(120);
        const w2 = gfx.gfxWheelLines(-240);
        io.write("WHEELMAP 120=");
        io.printInt(w1);
        io.write(" -240=");
        io.printInt(w2);
        io.write("\n");
        if (w1 == 3 and w2 == -6) {
            io.write("WHEELMAP OK\n");
        } else {
            io.write("WHEELMAP FAIL\n");
            @exit(@intCast(u8, 1));
        }
        return;
    }

    var app = App{
        .cx = 4,
        .cy = 10,
        .clicks = 0,
        .wheel = 0,
        .frames = 0,
        .quit = false,
        .resized = false,
        .disp_cols = COLS,
        .disp_rows = ROWS,
        .last_ch = 0,
    };
    var surf: std_cell.Surface = undefined;
    var surf_ready: bool = false;

    var g: *gfx.Gfx = undefined;
    if (dump) {
        g = gfx.gfxOpenMemory(COLS, ROWS) catch {
            io.write("gfx_demo: gfxOpenMemory failed\n");
            @exit(@intCast(u8, 1));
            return;
        };
    } else {
        var title: []const u8 = "z98 gfx demo";
        g = gfx.gfxOpen(title, COLS, ROWS) catch {
            if (smoke) {
                io.write("gfx_demo: gfxOpen failed\n");
            } else {
                gfx.gfxShowError("z98 gfx demo", "gfxOpen failed");
            }
            @exit(@intCast(u8, 1));
            return;
        };
    }

    if (present_test) {
        const ok = runPresentTest(g);
        gfx.gfxClose(g);
        if (ok) {
            io.write("PRESENT_TEST OK\n");
            return;
        }
        io.write("PRESENT_TEST FAIL\n");
        @exit(@intCast(u8, 1));
        return;
    }

    if (text_test) {
        const ok = runTextTest(g);
        if (ok) {
            io.write("TEXT_TEST OK\n");
            return;
        }
        io.write("TEXT_TEST FAIL\n");
        @exit(@intCast(u8, 1));
        return;
    }

    if (event_selftest) {
        const ok = runEventSelftest(g);
        gfx.gfxClose(g);
        if (ok) {
            io.write("EVENT_SELFTEST OK\n");
            return;
        }
        io.write("EVENT_SELFTEST FAIL\n");
        @exit(@intCast(u8, 1));
        return;
    }

    if (!smoke and !dump) {
        if (live_smoke) {
            // Direct C1 regression: a 0x0/minimized client is a no-op present.
            _ = gfx.gfxTestMinimize(g);
            if (!paintFrame(g, &surf, &surf_ready, &app)) {
                gfx.gfxClose(g);
                io.write("gfx_demo: minimized frame was not a no-op\n");
                @exit(@intCast(u8, 1));
                return;
            }
            _ = gfx.gfxTestRestore(g);
            io.write("READY\n");
            var live_frames: u32 = 0;
            while (!app.quit) {
                var lev: gfx.Event = undefined;
                while (gfx.gfxPollEvent(g, &lev)) {
                    if (!handleEvent(&app, &lev)) break;
                }
                if (app.quit) break;
                if (!paintFrame(g, &surf, &surf_ready, &app)) {
                    io.sleepMs(16);
                    continue;
                }
                app.frames += 1;
                live_frames += 1;
                if (live_frames == 20) {
                    _ = gfx.gfxTestMinimize(g);
                    io.write("LIVE minimize\n");
                }
                if (live_frames == 40) {
                    _ = gfx.gfxTestRestore(g);
                    io.write("LIVE restore\n");
                }
                if (live_frames == 60) {
                    _ = gfx.gfxTestClose(g);
                    io.write("LIVE close\n");
                }
                io.sleepMs(16);
            }
            io.write("LIVE OK\n");
            gfx.gfxClose(g);
            return;
        }
        // Interactive window loop: the real pump drives the same handler.
        // A transient present failure (minimize/0x0) is retried, not fatal.
        while (!app.quit) {
            var ev: gfx.Event = undefined;
            while (gfx.gfxPollEvent(g, &ev)) {
                if (!handleEvent(&app, &ev)) break;
            }
            if (app.quit) break;
            if (!paintFrame(g, &surf, &surf_ready, &app)) {
                io.sleepMs(16);
                continue;
            }
            app.frames += 1;
            io.sleepMs(16);
        }
        gfx.gfxClose(g);
        return;
    }

    var ready: bool = false;
    var f: u32 = 0;
    while (f < smoke_n) : (f += 1) {
        scripted(&app, g, f, smoke_n, dump);
        if (!app.quit) {
            var ev: gfx.Event = undefined;
            while (gfx.gfxPollEvent(g, &ev)) {
                _ = handleEvent(&app, &ev);
            }
        }
        if (!paintFrame(g, &surf, &surf_ready, &app)) {
            gfx.gfxClose(g);
            io.write("gfx_demo: paint frame failed\n");
            @exit(@intCast(u8, 1));
            return;
        }
        app.frames += 1;
        if (!ready) {
            io.write("READY\n");
            ready = true;
        }
        if (!dump) io.sleepMs(100);
    }

    if (dump) {
        if (!dumpGrid(g)) {
            gfx.gfxClose(g);
            io.write("gfx_demo: grid.txt write failed\n");
            @exit(@intCast(u8, 1));
            return;
        }
    }
    gfx.gfxClose(g);
}
