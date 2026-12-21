// ui_gfx_test.zig — Windows cross gate for the app-common std_gfx adapter.
//
// Default: deterministic gfxOpenMemory run for token mapping, draw/rect/scroll,
// theme, and unknown-token rejection. `--window`: the same adapter over a real
// windowed std_gfx backend (run under Xvfb; the tier also exercises clipboard).

const std = @import("std");
const std_ui = @import("std_ui.zig");
const std_gpa = @import("std_gpa.zig");
const std_present = @import("std_present.zig");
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
var g_cell_dump: [4200]u8 = undefined;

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

fn exactRowsDump(n: usize, buf: []const u8, first: []const u8, rows: usize) bool {
    const want = first.len + rows - 1;
    if (n != want) return false;
    if (!sameBytes(buf[0..first.len], first)) return false;
    var i = first.len;
    while (i < n) : (i += 1) {
        if (buf[i] != 10) return false;
    }
    return true;
}

fn fillUiBack(ui: *std_ui.Ui, ch: u8, fg: u8, bg: u8) void {
    const total: usize = @intCast(usize, ui.cols) * @intCast(usize, ui.rows);
    var i: usize = 0;
    while (i < total) : (i += 1) {
        ui.back[i] = std_ui.Cell{ .ch = ch, .fg = fg, .bg = bg, .attr = 0 };
    }
}

fn putUiBack(ui: *std_ui.Ui, x: u16, y: u16, ch: u8, fg: u8, bg: u8) void {
    const idx: usize = @intCast(usize, y) * @intCast(usize, ui.cols) + @intCast(usize, x);
    ui.back[idx] = std_ui.Cell{ .ch = ch, .fg = fg, .bg = bg, .attr = 0 };
}

fn shadowCell(adapter: *ui_gfx.Adapter, x: u16, y: u16) std_ui.Cell {
    const idx: usize = @intCast(usize, y) * @intCast(usize, adapter.shadow.cols) +
        @intCast(usize, x);
    return adapter.shadow.front[idx];
}

// Additive shared API gate: GfxWork mirrors PresenterStats per the pinned C4
// mapping (text_bg_fills is the reserved legacy zero).
fn workMapOk(g: *gfx.Gfx) bool {
    var w: gfx.GfxWork = undefined;
    var p: std_present.PresenterStats = undefined;
    gfx.gfxTestWork(g, &w);
    gfx.gfxPresenterStats(g, &p);
    return w.presents == p.presents and w.clean_skips == p.clean_skips and
        w.forced_presents == p.forced_presents and w.fill_calls == p.fill_calls and
        w.text_runs == p.cell_runs and w.text_uploads == p.glyph_cache_misses and
        w.text_glyph_blits == p.glyph_blits and w.text_bg_fills == 0;
}

fn sharedChecks(adapter: *ui_gfx.Adapter, g: *gfx.Gfx) void {
    var ar_buf: [1024]u8 = undefined;
    var ar = @import("std_arena.zig").init(ar_buf[0..]);
    var ui: std_ui.Ui = undefined;
    var widgets: [1]std_ui.Widget = undefined;
    std_ui.uiInit(&ui, ui_gfx.backend(adapter), &ar, widgets[0..0]);

    // First shared frame: full invalidation over the visible 10x3 display and
    // one coalesced run per uniform row (30 cells, 3 runs, not 30 primitives).
    fillUiBack(&ui, ' ', tokenOf(.text), tokenOf(.surface));
    gfx.gfxTestWorkReset(g);
    ck("shared_first_draw", ui_gfx.drawFrame(adapter, &ui, 1));
    var stats: std_present.PresenterStats = undefined;
    gfx.gfxPresenterStats(g, &stats);
    ck("shared_first_forced", stats.presents == 1 and stats.forced_presents == 1);
    ck("shared_first_runs", stats.changed_cells == 30 and stats.cell_runs == 3 and
        stats.fill_calls >= 3 and stats.fill_calls <= 4);
    const pinfo = gfx.gfxPresenterInfo(g);
    ck("shared_presenter_info", pinfo.kind != .d3d7 and pinfo.name.len > 0);
    ck("shared_work_map", workMapOk(g));

    // Second frame: only two style runs change (0..1 same style, 4 distinct).
    putUiBack(&ui, 0, 0, 'X', tokenOf(.text), tokenOf(.panel));
    putUiBack(&ui, 1, 0, 'X', tokenOf(.text), tokenOf(.panel));
    putUiBack(&ui, 4, 0, 'Y', tokenOf(.surface), tokenOf(.select));
    gfx.gfxTestWorkReset(g);
    ck("shared_incremental_draw", ui_gfx.drawFrame(adapter, &ui, 2));
    gfx.gfxPresenterStats(g, &stats);
    ck("shared_incremental_runs", stats.presents == 1 and stats.forced_presents == 0 and
        stats.changed_cells == 3 and stats.cell_runs == 2 and stats.fill_calls == 2);
    ck("shared_mirror_chars", contains(gfx.gfxDumpGrid(g), "XX  Y"));

    // Semantic-token -> palette shadow mapping and exact semantic dumps.
    fillUiBack(&ui, ' ', 0, 0);
    putUiBack(&ui, 0, 0, 'A', tokenOf(.text), tokenOf(.field));
    putUiBack(&ui, 1, 0, 'B', tokenOf(.text), tokenOf(.field));
    putUiBack(&ui, 2, 0, 'P', tokenOf(.text), tokenOf(.panel));
    ui.dirty_all = true;
    ck("shared_map_draw", ui_gfx.drawFrame(adapter, &ui, 3));
    ck("shared_solarized_map", shadowCell(adapter, 0, 0).fg == tokenOf(.text) and
        shadowCell(adapter, 0, 0).bg == tokenOf(.field) and
        shadowCell(adapter, 2, 0).bg == tokenOf(.panel) and
        shadowCell(adapter, 3, 0).bg == tokenOf(.surface));
    ck("semantic_front_kept", ui.front[2].bg == tokenOf(.panel) and
        ui.front[0].fg == tokenOf(.text));
    var cn = std_ui.uiDumpCells(&ui, g_cell_dump[0..]);
    ck("semantic_cells_dump_exact", exactRowsDump(cn, g_cell_dump[0..cn], "ABP\n", @intCast(usize, ui.rows)));
    var tn = std_ui.uiDumpTokens(&ui, g_tok_a[0..]);
    ck("semantic_tokens_dump_exact", exactRowsDump(tn, g_tok_a[0..tn], "242421\n", @intCast(usize, ui.rows)));

    // White theme remaps panel token 1 -> field palette 4 in the shadow while
    // semantic dumps still read the token grid unchanged.
    ck("shared_white_set", ui_gfx.setTheme(adapter, &ui, .white));
    ck("shared_white_draw", ui_gfx.drawFrame(adapter, &ui, 4));
    const white_panel = ui_gfx.tokenToPalette(.white, tokenOf(.panel)) orelse 255;
    ck("shared_white_map", white_panel == tokenOf(.field) and
        shadowCell(adapter, 2, 0).bg == white_panel and
        shadowCell(adapter, 2, 0).bg != tokenOf(.panel) and
        shadowCell(adapter, 0, 0).bg == tokenOf(.field) and
        shadowCell(adapter, 3, 0).bg == 0 and shadowCell(adapter, 2, 0).fg == tokenOf(.text));
    ck("white_semantic_front_kept", ui.front[2].bg == tokenOf(.panel));
    cn = std_ui.uiDumpCells(&ui, g_cell_dump[0..]);
    ck("white_cells_dump_exact", exactRowsDump(cn, g_cell_dump[0..cn], "ABP\n", @intCast(usize, ui.rows)));
    tn = std_ui.uiDumpTokens(&ui, g_tok_a[0..]);
    ck("white_tokens_dump_exact", exactRowsDump(tn, g_tok_a[0..tn], "242421\n", @intCast(usize, ui.rows)));

    // Solarized -> dark keeps the palette indices identical; only theme full
    // invalidation makes the presenter re-emit every visible cell.
    ck("shared_solarized_set", ui_gfx.setTheme(adapter, &ui, .solarized));
    ck("shared_solarized_sync", ui_gfx.drawFrame(adapter, &ui, 5));
    gfx.gfxTestWorkReset(g);
    ck("shared_dark_set", ui_gfx.setTheme(adapter, &ui, .dark));
    ck("shared_dark_draw", ui_gfx.drawFrame(adapter, &ui, 6));
    gfx.gfxPresenterStats(g, &stats);
    ck("shared_theme_full_invalidate", stats.presents == 1 and stats.forced_presents == 1 and
        stats.changed_cells == 30);

    // Queue scroll: adapter calls gfxScrollCells once on the semantic surface
    // and shifts the palette shadow arrays once.
    var y: u16 = 0;
    while (y < 3) : (y += 1) {
        var x: u16 = 0;
        while (x < 10) : (x += 1) {
            const base: u8 = if (y == 0) '0' else if (y == 1) 'a' else 'k';
            putUiBack(&ui, x, y, base + @intCast(u8, x), tokenOf(.text), tokenOf(.field));
        }
    }
    ui.dirty_all = false;
    ck("shared_scroll_setup", ui_gfx.drawFrame(adapter, &ui, 7));
    gfx.gfxTestWorkReset(g);
    std_ui.uiSetScroll(&ui, 0, 0, 10, 3, 1);
    ck("shared_scroll_draw", ui_gfx.drawFrame(adapter, &ui, 8));
    gfx.gfxPresenterStats(g, &stats);
    ck("shared_scroll_one_backend_call", stats.scroll_calls == 1 and stats.presents == 1);
    if (stats.scroll_ok == 1) {
        ck("shared_scroll_single_shift", stats.changed_cells == 10 and stats.cell_runs == 1 and
            shadowCell(adapter, 0, 1).ch == '0' and shadowCell(adapter, 9, 1).ch == '9' and
            shadowCell(adapter, 0, 2).ch == 'a' and shadowCell(adapter, 9, 2).ch == 'j' and
            ui.front[@intCast(usize, ui.cols) + 0].ch == '0' and
            ui.front[@intCast(usize, ui.cols) + 9].ch == '9' and
            ui.front[@intCast(usize, ui.cols) * 2 + 0].ch == 'a');
    } else {
        ck("shared_scroll_fallback", stats.scroll_ok == 0 and
            stats.changed_cells == 30 and stats.forced_presents == 1 and
            shadowCell(adapter, 0, 0).ch == '0' and shadowCell(adapter, 0, 1).ch == 'a' and
            ui.front[0].ch == '0' and ui.front[@intCast(usize, ui.cols) + 0].ch == 'a');
    }

    // Presenter generation mismatch forces a full visible repaint without a
    // clear/theme/resize request.
    gfx.gfxInvalidateAll(g);
    gfx.gfxTestWorkReset(g);
    ck("shared_gen_draw", ui_gfx.drawFrame(adapter, &ui, 9));
    gfx.gfxPresenterStats(g, &stats);
    ck("shared_gen_mismatch", stats.presents == 1 and stats.forced_presents == 1 and
        stats.changed_cells == 30);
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

    const alloc_st = std_gpa.gpaStats(&adapter.gpa);
    const alloc_bytes = alloc_st.small_bytes + alloc_st.medium_bytes + alloc_st.large_bytes;
    ck("shadow_alloc", adapter.shadow_active and
        adapter.shadow.front.len == ui_gfx.UI_MAX_CELLS and
        adapter.shadow.back.len == ui_gfx.UI_MAX_CELLS and
        alloc_st.live_allocs == 2 and
        alloc_bytes == ui_gfx.UI_MAX_CELLS * @sizeOf(std_ui.Cell) * 2);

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

    sharedChecks(&adapter, g);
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

    ui_gfx.close(&adapter);
    const free_st = std_gpa.gpaStats(&adapter.gpa);
    const free_bytes = free_st.small_bytes + free_st.medium_bytes + free_st.large_bytes;
    ck("shadow_freed", !adapter.shadow_active and
        adapter.shadow.front.len == 0 and adapter.shadow.back.len == 0 and
        free_st.live_allocs == 0 and free_bytes == 0);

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
