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

const CLIP_MAX: usize = 16384;

pub const Adapter = struct {
    g: *gfx.Gfx,
    theme: gfx.Theme,
    fold: text_fold.Session,
    clip_buf: [CLIP_MAX]u8,
};

pub fn init(adapter: *Adapter, g: *gfx.Gfx) void {
    adapter.g = g;
    adapter.fold = text_fold.initSession();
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
    return gfx.gfxBeginFrame(a.g);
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

// Apply a theme and keep the adapter's token map in sync. The caller must
// call `std_ui.uiThemeChanged` before the next draw so the semantic cell grid
// is fully repainted (a palette-only switch cannot rely on the dirty diff).
pub fn setTheme(adapter: *Adapter, theme: gfx.Theme) bool {
    if (!gfx.gfxSetTheme(adapter.g, theme)) return false;
    adapter.theme = gfx.gfxGetTheme(adapter.g);
    return true;
}

// Theme switch that also forces the full token-grid repaint. Returns false
// when the palette rebuild fails (the old theme stays active).
pub fn applyTheme(adapter: *Adapter, ui: *std_ui.Ui, theme: gfx.Theme) bool {
    if (!setTheme(adapter, theme)) return false;
    std_ui.uiThemeChanged(ui);
    return true;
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
