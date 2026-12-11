// ui_gfx.zig — app-common std_ui UiBackend over std_gfx.
//
// This adapter is not a stdlib module. It maps the 16 `std_ui.ThemeToken`
// values to the fixed 16-entry std_gfx palette (the semantic order matches the
// palette order), paints changed cell runs, forwards vertical scroll, folds
// clipboard text to CP1252, and forwards title/theme changes. No Win32 symbol
// is referenced here; std_gfx owns the platform layer.

// Import std_gfx before std_ui: both stdlib modules declare a private
// MAX_CELLS, and the frozen v175 compiler resolves that shared identifier from
// the first imported module. std_gfx's grid is the larger 20000-cell value, so
// this order keeps the emitted GfxState and Ui grids consistent.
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
    adapter.theme = gfx.gfxGetTheme(g);
    adapter.fold = text_fold.initSession();
}

// Semantic token 0..15 -> std_gfx palette 0..15. Unknown tokens are rejected.
pub fn tokenToPalette(token: u8) ?u8 {
    if (token > 15) return null;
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
    const fg = tokenToPalette(fg_token) orelse return;
    const bg = tokenToPalette(bg_token) orelse return;
    gfx.gfxFillRect(a.g, @intCast(u32, x), @intCast(u32, y), @intCast(u32, w), @intCast(u32, h), fg, bg);
}

fn draw(ctx: *void, x: u32, y: u32, cells: []const std_ui.Cell) void {
    const a = adapterOf(ctx);
    var i: usize = 0;
    while (i < cells.len) : (i += 1) {
        const cell = cells[i];
        const fg = tokenToPalette(cell.fg) orelse continue;
        const bg = tokenToPalette(cell.bg) orelse continue;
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

pub fn setTheme(adapter: *Adapter, theme: gfx.Theme) bool {
    if (!gfx.gfxSetTheme(adapter.g, theme)) return false;
    adapter.theme = gfx.gfxGetTheme(adapter.g);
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
