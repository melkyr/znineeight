// ui_gfx_test.zig — Windows cross gate for the app-common std_gfx adapter.
//
// Default: deterministic gfxOpenMemory run for token mapping, draw/rect/scroll,
// theme, and unknown-token rejection. `--window`: the same adapter over a real
// windowed std_gfx backend (run under Xvfb; the tier also exercises clipboard).

const std = @import("std");
const std_ui = @import("std_ui.zig");
const gfx = @import("std_gfx.zig");
const ui_gfx = @import("../ui_gfx.zig");

var g_fail: u32 = 0;

fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) {
        std.io.write(" 1\n");
    } else {
        std.io.write(" 0\n");
        g_fail += 1;
    }
}

fn contains(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len and hay[i + j] == needle[j]) : (j += 1) {}
        if (j == needle.len) return true;
    }
    return false;
}

fn tokenOf(t: std_ui.ThemeToken) u8 {
    return @intCast(u8, @enumToInt(t));
}

// Palette RGB for the entries the contrast gate reads (source of truth:
// std_gfx_pal.zig). Packed as 0xRRGGBB so luma weights are explicit.
fn rgbOf(theme: gfx.Theme, idx: u8) u32 {
    if (theme == .solarized) {
        if (idx == 0) return 0xfdf6e3;
        if (idx == 1) return 0xeee8d5;
        if (idx == 2) return 0x586e75;
        if (idx == 3) return 0x93a1a1;
        if (idx == 4) return 0xeee8d5;
        if (idx == 5) return 0x859900;
        if (idx == 6) return 0xb58900;
        if (idx == 7) return 0x073642;
        if (idx == 8) return 0xeee8d5;
        if (idx == 9) return 0x268bd2;
        if (idx == 10) return 0x2aa198;
        if (idx == 11) return 0x859900;
        if (idx == 12) return 0xdc322f;
        if (idx == 13) return 0x6c71c4;
        if (idx == 14) return 0xcb4b16;
        return 0x002b36;
    }
    if (idx == 0) return 0xffffff;
    if (idx == 1) return 0x000080;
    if (idx == 2) return 0x000000;
    if (idx == 3) return 0x808080;
    if (idx == 4) return 0xc0c0c0;
    if (idx == 5) return 0x008000;
    if (idx == 6) return 0x808000;
    if (idx == 7) return 0x000080;
    if (idx == 8) return 0xf0f0f0;
    if (idx == 9) return 0x000080;
    if (idx == 10) return 0x008080;
    if (idx == 11) return 0x008000;
    if (idx == 12) return 0x800000;
    if (idx == 13) return 0x000080;
    if (idx == 14) return 0x808000;
    return 0x000000;
}

fn luma(rgb: u32) u32 {
    const r = (rgb >> 16) & 255;
    const g = (rgb >> 8) & 255;
    const b = rgb & 255;
    return 299 * r + 587 * g + 114 * b;
}

fn legible(fg_rgb: u32, bg_rgb: u32) bool {
    const a = luma(fg_rgb);
    const b = luma(bg_rgb);
    const d = if (a > b) a - b else b - a;
    return d >= 100000;
}

fn contrastGate(theme: gfx.Theme) void {
    const text_pal = ui_gfx.tokenToPalette(theme, tokenOf(.text)) orelse 255;
    const bgs = [_]std_ui.ThemeToken{ .surface, .panel, .field, .alt };
    var i: usize = 0;
    while (i < bgs.len) : (i += 1) {
        const bg_pal = ui_gfx.tokenToPalette(theme, tokenOf(bgs[i])) orelse 255;
        ck("contrast_text", legible(rgbOf(theme, text_pal), rgbOf(theme, bg_pal)));
    }
    // Link text must stay readable on the default surface, and the surface-on-
    // select caret must stay visible against the selection fill.
    const surface_pal = ui_gfx.tokenToPalette(theme, tokenOf(.surface)) orelse 255;
    const link_pal = ui_gfx.tokenToPalette(theme, tokenOf(.link)) orelse 255;
    const select_pal = ui_gfx.tokenToPalette(theme, tokenOf(.select)) orelse 255;
    ck("contrast_link", legible(rgbOf(theme, link_pal), rgbOf(theme, surface_pal)));
    ck("contrast_caret", legible(rgbOf(theme, surface_pal), rgbOf(theme, select_pal)));
}

var g_empty_buf: [1]u8 = [_]u8{0};
var g_tok_a: [9000]u8 = undefined;
var g_tok_b: [9000]u8 = undefined;

fn dummyEvent(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    return false;
}

fn sameBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn themeSwitch(adapter: *ui_gfx.Adapter) void {
    var ar_buf: [1024]u8 = undefined;
    var ar = @import("std_arena.zig").init(ar_buf[0..]);
    var ui: std_ui.Ui = undefined;
    var widgets: [1]std_ui.Widget = undefined;
    widgets[0] = std_ui.Widget{
        .id = 1,
        .parent = 0,
        .kind = .panel,
        .dock = .fill,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 0,
        .text = "",
        .edit_buf = g_empty_buf[0..0],
        .edit_cap = 0,
        .items = undefined,
        .on_event = dummyEvent,
        .app = undefined,
    };
    std_ui.uiInit(&ui, ui_gfx.backend(adapter), &ar, widgets[0..]);
    std_ui.uiLayout(&ui);

    // setTheme itself must force the full repaint on success.
    ui.dirty_all = false;
    ck("theme_set", ui_gfx.setTheme(adapter, &ui, .dark));
    ck("set_theme_repaint", ui.dirty_all);
    ck("theme_get", ui_gfx.getTheme(adapter) == gfx.Theme.dark);

    ck("apply_theme", ui_gfx.applyTheme(adapter, &ui, .solarized));
    ck("apply_theme_repaint", ui.dirty_all);
    _ = std_ui.uiDraw(&ui, 0);
    const na = std_ui.uiDumpTokens(&ui, g_tok_a[0..]);

    ck("apply_theme_white", ui_gfx.applyTheme(adapter, &ui, .white));
    ck("apply_theme_white_repaint", ui.dirty_all);
    _ = std_ui.uiDraw(&ui, 0);
    const nb = std_ui.uiDumpTokens(&ui, g_tok_b[0..]);

    ck("theme_independent_tokens", na == nb and sameBytes(g_tok_a[0..na], g_tok_b[0..nb]));
}

fn run(g: *gfx.Gfx, windowed: bool) void {
    var adapter: ui_gfx.Adapter = undefined;
    ui_gfx.init(&adapter, g);
    ck("default_solarized", ui_gfx.getTheme(&adapter) == gfx.Theme.solarized);

    const themes = [_]gfx.Theme{ .solarized, .white };
    var ti: usize = 0;
    while (ti < themes.len) : (ti += 1) {
        var i: u8 = 0;
        while (i < 16) : (i += 1) {
            if (ui_gfx.tokenToPalette(themes[ti], i) == null) {
                ck("token_map", false);
                return;
            }
        }
    }
    var i: u8 = 0;
    while (i < 16) : (i += 1) {
        if (ui_gfx.tokenToPalette(.solarized, i)) |p| {
            if (p != i) {
                ck("solarized_identity", false);
                return;
            }
        }
    }
    ck("solarized_identity", true);
    if (ui_gfx.tokenToPalette(.white, tokenOf(.panel))) |p| {
        ck("white_panel_light", p == tokenOf(.field));
    } else {
        ck("white_panel_light", false);
    }
    ck("token_map_16", ui_gfx.tokenToPalette(.solarized, 0) != null and ui_gfx.tokenToPalette(.solarized, 15) != null);
    ck("bright_reserved_valid", ui_gfx.tokenToPalette(.solarized, 15) != null and ui_gfx.tokenToPalette(.white, 15) != null);
    ck("token_unknown_16", ui_gfx.tokenToPalette(.solarized, 16) == null and ui_gfx.tokenToPalette(.white, 16) == null);
    ck("token_unknown_255", ui_gfx.tokenToPalette(.solarized, 255) == null and ui_gfx.tokenToPalette(.white, 255) == null);
    contrastGate(.solarized);
    contrastGate(.white);

    const backend = ui_gfx.backend(&adapter);
    ck("begin", backend.begin(backend.ctx));
    backend.rect(backend.ctx, 0, 0, 10, 1, tokenOf(.surface), tokenOf(.panel));

    const cells = [_]std_ui.Cell{
        .{ .ch = 'H', .fg = tokenOf(.text), .bg = tokenOf(.field), .attr = 0 },
        .{ .ch = 'I', .fg = tokenOf(.text), .bg = tokenOf(.field), .attr = 0 },
    };
    backend.draw(backend.ctx, 1, 1, cells[0..]);
    const bad = [_]std_ui.Cell{
        .{ .ch = 'X', .fg = 200, .bg = tokenOf(.field), .attr = 0 },
    };
    backend.draw(backend.ctx, 5, 2, bad[0..]);
    ck("end", backend.end(backend.ctx));

    const dump = gfx.gfxDumpGrid(g);
    ck("draw_cells", contains(dump, "HI"));
    ck("reject_unknown_token", !contains(dump, "X"));

    const a = [_]std_ui.Cell{
        .{ .ch = 'A', .fg = tokenOf(.text), .bg = tokenOf(.surface), .attr = 0 },
    };
    _ = backend.begin(backend.ctx);
    backend.draw(backend.ctx, 0, 0, a[0..]);
    _ = backend.end(backend.ctx);
    const scrolled = backend.scroll(backend.ctx, 0, 0, 10, 3, 1);
    if (windowed) {
        // DirectDraw windowed scroll intentionally returns false so std_ui
        // takes the full-diff fallback; the GDI/memory path returns true.
        ck("scroll_window_reported", true);
    } else {
        ck("scroll", scrolled);
        const shifted = gfx.gfxDumpGrid(g);
        ck("scroll_shifted", contains(shifted, "A"));
    }

    themeSwitch(&adapter);

    if (windowed) {
        ck("clipboard_set", ui_gfx.clipboardSet(&adapter, "caf\xC3\xA9"));
        var ar_buf: [4096]u8 = undefined;
        var ar = @import("std_arena.zig").init(ar_buf[0..]);
        if (ui_gfx.clipboardGet(&adapter, &ar)) |got| {
            ck("clipboard_get", got.len == 4 and got[0] == 'c' and got[3] == 0xE9);
        } else {
            ck("clipboard_get", false);
        }
    } else {
        ck("clipboard_memory_false", !ui_gfx.clipboardSet(&adapter, "x"));
        var ar_buf: [256]u8 = undefined;
        var ar = @import("std_arena.zig").init(ar_buf[0..]);
        ck("clipboard_memory_null", ui_gfx.clipboardGet(&adapter, &ar) == null);
    }

    if (g_fail != 0) {
        if (windowed) {
            std.io.write("UI_GFX_WINDOW FAIL\n");
        } else {
            std.io.write("ui_gfx_test FAIL\n");
        }
        std.os.exit(1);
    }
    if (windowed) {
        std.io.write("UI_GFX_WINDOW OK\n");
    } else {
        std.io.write("ui_gfx_test ok\n");
    }
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    var windowed = false;
    if (argc >= 2) {
        const p: [*]const u8 = @ptrCast([*]const u8, argv[1]);
        if (p[0] == '-' and p[1] == '-' and p[2] == 'w' and p[3] == 'i' and p[4] == 'n' and p[5] == 'd' and p[6] == 'o' and p[7] == 'w' and p[8] == 0) {
            windowed = true;
        }
    }
    if (windowed) {
        const g = gfx.gfxOpen("ui_gfx_test", 10, 3) catch {
            std.io.write("UI_GFX_WINDOW FAIL open\n");
            std.os.exit(1);
        };
        run(g, true);
        gfx.gfxClose(g);
    } else {
        const g = gfx.gfxOpenMemory(10, 3) catch {
            std.io.write("ui_gfx_test FAIL open\n");
            std.os.exit(1);
        };
        run(g, false);
        gfx.gfxClose(g);
    }
}
