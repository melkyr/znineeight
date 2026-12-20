// ui_gfx.zig — app-common std_ui UiBackend over std_gfx.
//
// This adapter is not a stdlib module. It maps the 16 `std_ui.ThemeToken`
// values to the fixed 16-entry std_gfx palette, paints changed cell runs,
// forwards vertical scroll, folds clipboard text to CP1252, and forwards
// title/theme changes. The map is theme-aware: solarized/dark keep the
// semantic order; white remaps the navy `panel` entry onto a light fill so
// normal text stays legible. Token 15 (`bright`) stays range-valid but is
// reserved and never emitted by app chrome. Unknown tokens are rejected before
// the palette. No Win32 symbol is referenced here; std_gfx owns the platform
// layer.

const gfx = @import("std_gfx.zig");
const std_ui = @import("std_ui.zig");
const arena_mod = @import("std_arena.zig");
const text_fold = @import("text_fold.zig");
const ui_geom = @import("ui_geom.zig");
const ui_settings = @import("ui_settings.zig");

const CLIP_MAX: usize = 16384;

// Theme/grid persistence file. Every app stores it in its writable working
// directory so a run from the install (or a test case directory) keeps its own
// solarized/grid choice.
pub const SETTINGS_PATH: []const u8 = "ui_settings.ini";

// SPI_GETWORKAREA (winuser.h), declared locally like z98view so the adapter
// stays independent of the shell PAL; user32 is already in every UI link line.
const SPI_GETWORKAREA: u32 = 0x0030;

const WinRect = struct { left: i32, top: i32, right: i32, bottom: i32 };

pub extern "stdcall" fn SystemParametersInfoA(uiAction: u32, uiParam: u32,
    pvParam: *void, fWinIni: u32) i32;

pub const WorkArea = struct { w: u32, h: u32 };

pub const Settings = ui_settings.Settings;
pub const defaultSettings = ui_settings.defaultSettings;

pub fn loadSettings(path: []const u8, out: *Settings) bool {
    return ui_settings.load(path, out);
}

pub fn saveSettings(path: []const u8, s: *const Settings) bool {
    return ui_settings.save(path, s);
}

// Clamp a stored/open grid to the shared 80x25..100x40 range without any pixel
// metrics. uiGeomFit with 1x1 cells treats the grid itself as the area.
pub fn clampGrid(cols: u32, rows: u32) ui_geom.Geom {
    return ui_geom.uiGeomFit(cols, rows, 1, 1);
}

// Fit a resize's client-pixel grid through the same helper the PAL grid uses,
// so the app, std_ui, and hit-testing agree on the effective cols/rows.
pub fn fitGrid(g: *gfx.Gfx, cols: u32, rows: u32) ui_geom.Geom {
    var cw: u32 = 0;
    var ch: u32 = 0;
    gfx.gfxCharSize(g, &cw, &ch);
    return ui_geom.uiGeomFit(cols * cw, rows * ch, cw, ch);
}

// Desktop work area in pixels, or {0,0} when the OS query is unavailable. The
// caller falls back to the persisted grid rather than guessing.
pub fn workArea() WorkArea {
    if (!@isWindows()) return WorkArea{ .w = 0, .h = 0 };
    var rc = WinRect{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
    if (SystemParametersInfoA(SPI_GETWORKAREA, 0, @ptrCast(*void, &rc), 0) == 0) {
        return WorkArea{ .w = 0, .h = 0 };
    }
    const w = rc.right - rc.left;
    const h = rc.bottom - rc.top;
    if (w <= 0 or h <= 0) return WorkArea{ .w = 0, .h = 0 };
    return WorkArea{ .w = @intCast(u32, w), .h = @intCast(u32, h) };
}

// Pre-open startup grid: the work area is known before the window, and the
// stock fixed font is 8x16, so this avoids opening larger than the work area.
// A post-open startupGeom with the measured metrics corrects any mismatch.
pub fn startupGrid(saved_cols: u32, saved_rows: u32) ui_geom.Geom {
    const wa = workArea();
    if (wa.w == 0 or wa.h == 0) return clampGrid(saved_cols, saved_rows);
    return ui_geom.uiGeomFitSaved(wa.w, wa.h, 8, 16, saved_cols, saved_rows);
}

// Post-open startup grid using the real measured cell metrics. The result is
// the saved grid capped to the work-area fit; callers snap the client to
// cols*cw by rows*ch so the startup frame has no unpainted remainder.
pub fn startupGeom(g: *gfx.Gfx, saved_cols: u32, saved_rows: u32) ui_geom.Geom {
    var cw: u32 = 0;
    var ch: u32 = 0;
    gfx.gfxCharSize(g, &cw, &ch);
    const wa = workArea();
    if (wa.w == 0 or wa.h == 0) return clampGrid(saved_cols, saved_rows);
    return ui_geom.uiGeomFitSaved(wa.w, wa.h, cw, ch, saved_cols, saved_rows);
}

// Apply persisted settings to a freshly initialized Ui: solarized (or the saved
// theme) through setTheme so the grid repaints, then the clamped grid. Returns
// the effective geometry; callers persist only after a later real change.
pub fn applySettings(adapter: *Adapter, ui: *std_ui.Ui, s: *const Settings) ui_geom.Geom {
    const geom = clampGrid(s.cols, s.rows);
    _ = setTheme(adapter, ui, s.theme);
    std_ui.uiResize(ui, geom.cols, geom.rows);
    return geom;
}

pub const Adapter = struct {
    g: *gfx.Gfx,
    theme: gfx.Theme,
    fold: text_fold.Session,
    clip_buf: [CLIP_MAX]u8,
    clear_pending: bool,
    clear_count: u32,
};

pub fn init(adapter: *Adapter, g: *gfx.Gfx) void {
    adapter.g = g;
    adapter.fold = text_fold.initSession();
    adapter.clear_pending = false;
    adapter.clear_count = 0;
    // Solarized is the default theme and must be selected before the first
    // draw. White remains optional: callers can switch after init.
    adapter.theme = gfx.gfxGetTheme(g);
    _ = gfx.gfxSetTheme(g, .solarized);
    adapter.theme = gfx.gfxGetTheme(g);
}

// Semantic token 0..15 -> std_gfx palette 0..15 for `theme`. Solarized and dark
// keep the identity mapping (their palettes use the same semantic role order).
// White palette entry 1 is navy, so the `panel` token remaps to the light
// `field` fill entry to keep normal text legible on panel/field/alt/surface.
// Unknown tokens are rejected; `bright` (15) stays range-valid but reserved.
pub fn tokenToPalette(theme: gfx.Theme, token: u8) ?u8 {
    if (!std_ui.themeTokenValid(token)) return null;
    const panel: u8 = @intCast(u8, @enumToInt(std_ui.ThemeToken.panel));
    const field: u8 = @intCast(u8, @enumToInt(std_ui.ThemeToken.field));
    if (theme == .white and token == panel) return field;
    return token;
}

pub const paletteForToken = tokenToPalette;

fn adapterOf(ctx: *void) *Adapter {
    return @ptrCast(*Adapter, ctx);
}

fn metrics(ctx: *void, w: *u32, h: *u32) void {
    const a = adapterOf(ctx);
    gfx.gfxCharSize(a.g, w, h);
}

fn begin(ctx: *void) bool {
    const a = adapterOf(ctx);
    if (!gfx.gfxBeginFrame(a.g)) return false;
    if (a.clear_pending) {
        a.clear_pending = false;
        const surface = tokenToPalette(a.theme, @intCast(u8, @enumToInt(std_ui.ThemeToken.surface))) orelse 0;
        // gfxClear fills the whole client-sized back surface (including any
        // sub-cell/capped-grid remainder), not just the logical grid.
        gfx.gfxClear(a.g, surface);
        a.clear_count += 1;
    }
    return true;
}

fn end(ctx: *void) bool {
    const a = adapterOf(ctx);
    return gfx.gfxEndFrame(a.g);
}

fn rect(ctx: *void, x: i32, y: i32, w: i32, h: i32, fg_token: u8, bg_token: u8) void {
    const a = adapterOf(ctx);
    if (x < 0 or y < 0 or w <= 0 or h <= 0) return;
    const fg = tokenToPalette(a.theme, fg_token) orelse return;
    const bg = tokenToPalette(a.theme, bg_token) orelse return;
    gfx.gfxFillRect(a.g, @intCast(u32, x), @intCast(u32, y), @intCast(u32, w), @intCast(u32, h), fg, bg);
}

fn draw(ctx: *void, x: u32, y: u32, cells: []const std_ui.Cell) void {
    const a = adapterOf(ctx);
    var i: usize = 0;
    while (i < cells.len) : (i += 1) {
        const cell = cells[i];
        const fg = tokenToPalette(a.theme, cell.fg) orelse continue;
        const bg = tokenToPalette(a.theme, cell.bg) orelse continue;
        var one: [1]u8 = undefined;
        one[0] = if (cell.ch == 0) ' ' else cell.ch;
        gfx.gfxDrawText(a.g, x + @intCast(u32, i), y, one[0..], fg, bg);
    }
}

fn scroll(ctx: *void, x: i32, y: i32, w: i32, h: i32, dy: i32) bool {
    const a = adapterOf(ctx);
    if (x < 0 or y < 0 or w <= 0 or h <= 0) return false;
    return gfx.gfxScroll(a.g, @intCast(u32, x), @intCast(u32, y), @intCast(u32, w), @intCast(u32, h), dy);
}

fn clipSet(ctx: *void, s: []const u8) bool {
    const a = adapterOf(ctx);
    const folded = text_fold.clipboardFold(s, a.clip_buf[0..], &a.fold) orelse return false;
    return gfx.gfxClipboardSet(a.g, folded);
}

fn clipGet(ctx: *void, arena: *arena_mod.Arena) ?[]u8 {
    const a = adapterOf(ctx);
    return gfx.gfxClipboardGet(a.g, arena);
}

fn title(ctx: *void, s: []const u8) bool {
    const a = adapterOf(ctx);
    return gfx.gfxSetTitle(a.g, s);
}

pub fn backend(adapter: *Adapter) std_ui.UiBackend {
    return std_ui.UiBackend{
        .ctx = @ptrCast(*void, adapter),
        .metrics = metrics,
        .begin = begin,
        .rect = rect,
        .draw = draw,
        .scroll = scroll,
        .end = end,
        .clip_set = clipSet,
        .clip_get = clipGet,
        .title = title,
    };
}

// std_ui.uiDraw with full-surface clearing on the frames that repaint every
// cell: the first frame and any dirty_all frame (resize/theme/layout reset).
// That paints a capped-grid or non-exact-client remainder instead of leaving
// stale pixels; incremental frames keep their normal diff-only emission.
pub fn drawFrame(adapter: *Adapter, ui: *std_ui.Ui, now_ms: u32) bool {
    if (!ui.drawn or ui.dirty_all) adapter.clear_pending = true;
    return std_ui.uiDraw(ui, now_ms);
}

pub fn requestClear(adapter: *Adapter) void {
    adapter.clear_pending = true;
}

// Apply a theme, keep the adapter's token map in sync, and force the full
// token-grid repaint. A palette-only switch cannot rely on the dirty diff, so
// every successful change marks the Ui dirty. Returns false when the palette
// rebuild fails (the old theme stays active).
pub fn setTheme(adapter: *Adapter, ui: *std_ui.Ui, theme: gfx.Theme) bool {
    if (!gfx.gfxSetTheme(adapter.g, theme)) return false;
    adapter.theme = gfx.gfxGetTheme(adapter.g);
    std_ui.uiThemeChanged(ui);
    return true;
}

// Repaint-safe alias kept for callers that prefer the explicit name.
pub fn applyTheme(adapter: *Adapter, ui: *std_ui.Ui, theme: gfx.Theme) bool {
    return setTheme(adapter, ui, theme);
}

pub fn getTheme(adapter: *Adapter) gfx.Theme {
    return adapter.theme;
}

pub fn clipboardSet(adapter: *Adapter, s: []const u8) bool {
    return clipSet(@ptrCast(*void, adapter), s);
}

pub fn clipboardGet(adapter: *Adapter, arena: *arena_mod.Arena) ?[]u8 {
    return clipGet(@ptrCast(*void, adapter), arena);
}
