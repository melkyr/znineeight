// ui_event_test.zig — Windows cross gate for raw PAL input, wheel, focus,
// resize, splitter/scrollbar drag and the resolution matrix.
//
// Runs windowed under Xvfb+Wine (tier_ui_gfx.sh). Drives the real PAL pump with
// WM_KEYDOWN/WM_SYSKEYDOWN/WM_CHAR/WM_MOUSEWHEEL/WM_LBUTTONDOWN/WM_LBUTTONUP/
// WM_MOUSEMOVE and the focus/resize test affordances, then feeds the
// app-equivalent UiEvent map into std_ui. Asserts: Ctrl/Alt chords stay `.key`
// (no text leakage), an unmodified printable key is `.char`, wheel coordinates
// come from the cursor, real button drags move a splitter and scrollbar, focus
// loss/regain preserves the widget and caret, and 640x480/800x600/1024x768
// resizes use the actual client grid with fit/clamp and no clipped panes.

const std = @import("std");
const std_ui = @import("std_ui.zig");
const gfx = @import("std_gfx.zig");
const pal = @import("std_gfx_pal.zig");
const ui_gfx = @import("../ui_gfx.zig");
const ui_replay = @import("../ui_replay.zig");

const ID_FILL: u16 = 1;
const ID_RIGHT: u16 = 2;
const ID_EDIT: u16 = 3;
const FILL_IDX: usize = 0;
const RIGHT_IDX: usize = 1;
const EDIT_IDX: usize = 2;
// Solarized surface palette index 0 as a GDI COLORREF: rgb(fd,f6,e3).
const SURFACE_SOLARIZED_COLORREF: u32 = 0x00E3F6FD;

pub extern "stdcall" fn GetDC(hwnd: *void) *void;
pub extern "stdcall" fn ReleaseDC(hwnd: *void, hdc: *void) i32;
pub extern "stdcall" fn GetPixel(hdc: *void, x: i32, y: i32) u32;

// std_ui ThemeToken values used by the caret cell.
const TOKEN_SURFACE: u8 = 0;
const TOKEN_SELECT: u8 = 13;

// Real mouse-button messages posted through the live pump (test-only). The PAL
// test surface only exposes move/wheel/resize/key helpers, so the drag gate
// posts the same WM_LBUTTONDOWN/WM_LBUTTONUP pair the pump already handles.
const WM_LBUTTONDOWN: u32 = 0x0201;
const WM_LBUTTONUP: u32 = 0x0202;

var g_fail: u32 = 0;
var g_edit_buf: [64]u8 = undefined;

fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) {
        std.io.write(" 1\n");
    } else {
        std.io.write(" 0\n");
        g_fail += 1;
    }
}

fn dummyEvent(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    return false;
}

fn zeroEditBuf() void {
    var i: usize = 0;
    while (i < g_edit_buf.len) : (i += 1) g_edit_buf[i] = 0;
}

fn makeWidget(id: u16, kind: std_ui.WidgetKind, dock: std_ui.Dock, want_w: i32, want_h: i32, flags: u32) std_ui.Widget {
    return std_ui.Widget{
        .id = id,
        .parent = 0,
        .kind = kind,
        .dock = dock,
        .want_w = want_w,
        .want_h = want_h,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = flags,
        .text = "",
        .edit_buf = if (kind == .edit) g_edit_buf[0..] else g_edit_buf[0..0],
        .edit_cap = if (kind == .edit) g_edit_buf.len else 0,
        .items = undefined,
        .on_event = dummyEvent,
        .app = undefined,
    };
}

fn baseEvent(now_ms: u32) std_ui.UiEvent {
    return std_ui.UiEvent{
        .kind = .timer,
        .target = 0,
        .ch = 0,
        .code = 0,
        .mods = 0,
        .x = 0,
        .y = 0,
        .button = 0,
        .clicks = 1,
        .wheel = 0,
        .cols = 100,
        .rows = 40,
        .cmd = 0,
        .now_ms = now_ms,
    };
}

// App raw -> UiEvent map: use the shared app-common mapping, so the live pump
// exercises exactly the normalization z98gem/irc/print use (including
// VK_DELETE -> std_ui.KEY_DELETE).
fn mapRaw(raw: *const gfx.Event, now_ms: u32) std_ui.UiEvent {
    return ui_replay.mapGfxEvent(raw, now_ms);
}

fn isShortcut(ev: *const std_ui.UiEvent) bool {
    if (ev.kind != .key) return false;
    if (ev.code != 0x53) return false; // 'S'
    return (ev.mods & std_ui.MOD_CTRL) != 0 or (ev.mods & std_ui.MOD_ALT) != 0;
}

fn clientPixelIs(st: *pal.State, x: u32, y: u32, want: u32) bool {
    const hdc = GetDC(st.hwnd);
    if (@ptrToInt(hdc) == 0) return false;
    const got = GetPixel(hdc, @intCast(i32, x), @intCast(i32, y));
    _ = ReleaseDC(st.hwnd, hdc);
    return got == want;
}

// Return the char at cell (x,y) from gfxDumpGrid, or ' ' when the trimmed
// trailing-space row is shorter than x.
fn dumpCellChar(dump: []const u8, x: u32, y: u32) u8 {
    var row: u32 = 0;
    var p: usize = 0;
    while (row < y) : (row += 1) {
        while (p < dump.len and dump[p] != 10) : (p += 1) {}
        if (p < dump.len) p += 1;
    }
    var col: u32 = 0;
    while (p < dump.len and dump[p] != 10 and col < x) : (col += 1) {
        p += 1;
    }
    if (col < x or p >= dump.len or dump[p] == 10) return ' ';
    return dump[p];
}

fn drain(g: *gfx.Gfx) void {
    var ev: gfx.Event = undefined;
    var guard: u32 = 0;
    while (guard < 4) : (guard += 1) {
        if (!gfx.gfxWaitEvent(g, 100)) continue;
        while (gfx.gfxPollEvent(g, &ev)) {}
    }
}

fn nextEvent(g: *gfx.Gfx, want: gfx.EventKind) ?gfx.Event {
    var ev: gfx.Event = undefined;
    var guard: u32 = 0;
    while (guard < 64) : (guard += 1) {
        if (gfx.gfxPollEvent(g, &ev)) {
            if (ev.kind == want) return ev;
        } else {
            _ = gfx.gfxWaitEvent(g, 100);
        }
    }
    return null;
}

// Feed one unmodified printable key: WM_KEYDOWN + WM_CHAR, exactly as Win32
// delivers a typed character. Returns true when the app map yields `.char`.
fn feedPrintable(ui: *std_ui.Ui, g: *gfx.Gfx, st: *pal.State, vk: u16, ch: u8, now_ms: u32) bool {
    pal.testSetMods(st, 0);
    if (!pal.testKeyDown(st, vk, false)) return false;
    if (!pal.testChar(st, ch)) return false;
    const raw = nextEvent(g, .key_down) orelse return false;
    pal.testClearMods(st);
    var ev = mapRaw(&raw, now_ms);
    const was_char = ev.kind == .char and ev.ch == ch;
    _ = std_ui.uiHandle(ui, &ev);
    return was_char;
}

fn withinGrid(ui: *std_ui.Ui) bool {
    const cols: i32 = @intCast(i32, ui.cols);
    const rows: i32 = @intCast(i32, ui.rows);
    var i: usize = 0;
    while (i < ui.widget_count) : (i += 1) {
        const w = &ui.widgets[i];
        if (w.w <= 0 or w.h <= 0) continue;
        if (w.x < 0 or w.y < 0) return false;
        if (w.x + w.w > cols or w.y + w.h > rows) return false;
    }
    return true;
}

// Test-only client -> cell center pixel for a hit point.
fn cellPx(cell: i32, metric: u32) u32 {
    return @intCast(u32, cell) * metric + metric / 2;
}

// Post a real mouse button message at a client pixel (the pump derives the
// event cell from it, exactly like a physical click).
fn postButton(st: *pal.State, px: u32, py: u32, msg: u32) bool {
    const lp_u: u32 = (px & 0xFFFF) | ((py & 0xFFFF) << 16);
    return pal.PostMessageA(st.hwnd, msg, 0, @bitCast(i32, lp_u)) != 0;
}

fn countItems(ctx: *void) u32 {
    _ = ctx;
    return 100;
}

fn renderItem(ctx: *void, idx: u32, cells: []std_ui.Cell) u32 {
    _ = ctx;
    _ = idx;
    _ = cells;
    return 0;
}

fn makeItemWidget(id: u16, kind: std_ui.WidgetKind, dock: std_ui.Dock, want_w: i32, want_h: i32, flags: u32, items: *const std_ui.ItemSource) std_ui.Widget {
    return std_ui.Widget{
        .id = id,
        .parent = 0,
        .kind = kind,
        .dock = dock,
        .want_w = want_w,
        .want_h = want_h,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = flags,
        .text = "",
        .edit_buf = g_edit_buf[0..0],
        .edit_cap = 0,
        .items = items,
        .on_event = dummyEvent,
        .app = undefined,
    };
}

// Real WM_LBUTTONDOWN/WM_MOUSEMOVE/WM_LBUTTONUP drags: the splitter reports the
// cell delta in drag_accum, and the scrollbar maps the pointer row onto
// top_index. Both run through the live window pump, not injected UiEvents.
fn dragLive(g: *gfx.Gfx, adapter: *ui_gfx.Adapter, st: *pal.State, cw: u32, ch: u32, now_start: u32) void {
    var ar_buf: [2048]u8 = undefined;
    var ar = @import("std_arena.zig").init(ar_buf[0..]);
    var items_ctx: u32 = 100;
    var items = std_ui.ItemSource{
        .ctx = @ptrCast(*void, &items_ctx),
        .count = countItems,
        .render = renderItem,
    };
    var widgets: [4]std_ui.Widget = undefined;
    widgets[0] = makeItemWidget(1, .panel, .fill, 0, 0, 0, &items);
    widgets[1] = makeItemWidget(2, .list, .right, 20, 0, 1, &items);
    widgets[2] = makeItemWidget(3, .scrollbar, .right, 1, 0, 0, &items);
    widgets[3] = makeItemWidget(4, .splitter, .right, 1, 0, 0, &items);
    var dui: std_ui.Ui = undefined;
    std_ui.uiInit(&dui, ui_gfx.backend(adapter), &ar, widgets[0..]);
    std_ui.uiResize(&dui, 80, 25);
    std_ui.uiLayout(&dui);

    var now = now_start;

    // --- splitter: press, drag left four cells, release -------------------
    const sp = dui.widgets[3];
    const sx: i32 = sp.x + sp.w / 2;
    const sy: i32 = sp.y + sp.h / 2;
    const spx = cellPx(sx, cw);
    const spy = cellPx(sy, ch);
    var split_ok = false;
    var split_accum: i32 = 0;
    if (postButton(st, spx, spy, WM_LBUTTONDOWN)) {
        if (nextEvent(g, .mouse_down)) |raw| {
            var ev = mapRaw(&raw, now);
            now += 1;
            _ = std_ui.uiHandle(&dui, &ev);
            if (dui.states[3].drag_kind != 0) {
                const tx: i32 = sx - 4;
                if (pal.testMouse(st, cellPx(tx, cw), spy)) {
                    if (nextEvent(g, .mouse_move)) |mraw| {
                        var mev = mapRaw(&mraw, now);
                        now += 1;
                        _ = std_ui.uiHandle(&dui, &mev);
                        split_accum = dui.states[3].drag_accum;
                    }
                }
            }
        }
    }
    if (postButton(st, cellPx(sx - 4, cw), spy, WM_LBUTTONUP)) {
        if (nextEvent(g, .mouse_up)) |raw| {
            var ev = mapRaw(&raw, now);
            now += 1;
            _ = std_ui.uiHandle(&dui, &ev);
        }
    }
    split_ok = split_accum == -4 and dui.states[3].drag_kind == 0;
    ck("splitter_drag", split_ok);

    // --- scrollbar: press near the top, drag to the bottom track ----------
    const sb = dui.widgets[2];
    const sbx = cellPx(sb.x, cw);
    const sb_dy = cellPx(sb.y + 2, ch);
    const sb_uy = cellPx(sb.y + sb.h - 2, ch);
    var sb_ok = false;
    var sb_up_ok = false;
    if (postButton(st, sbx, sb_dy, WM_LBUTTONDOWN)) {
        if (nextEvent(g, .mouse_down)) |raw| {
            var ev = mapRaw(&raw, now);
            now += 1;
            _ = std_ui.uiHandle(&dui, &ev);
            if (dui.states[2].drag_kind != 0) {
                if (pal.testMouse(st, sbx, sb_uy)) {
                    if (nextEvent(g, .mouse_move)) |mraw| {
                        var mev = mapRaw(&mraw, now);
                        now += 1;
                        _ = std_ui.uiHandle(&dui, &mev);
                        sb_ok = dui.states[2].top_index > 0;
                    }
                }
            }
        }
    }
    if (postButton(st, sbx, sb_uy, WM_LBUTTONUP)) {
        if (nextEvent(g, .mouse_up)) |raw| {
            var ev = mapRaw(&raw, now);
            _ = std_ui.uiHandle(&dui, &ev);
        }
    }
    sb_up_ok = sb_ok and dui.states[2].drag_kind == 0 and dui.states[2].top_index > 0;
    ck("scrollbar_drag", sb_up_ok);
}

// One resolution-matrix entry: resize the real client to w x h pixels, then
// assert the fitted grid (fit), the floor/cap range (clamp), that every
// laid-out widget stays inside that grid (no clipped controls), and that the
// full-client clear painted any capped-grid/sub-cell remainder.
fn matrixCase(g: *gfx.Gfx, adapter: *ui_gfx.Adapter, ui: *std_ui.Ui, st: *pal.State, w: u32, h: u32, name_fit: []const u8, name_clamp: []const u8, name_clip: []const u8, name_paint: []const u8, name_remainder: []const u8, expect_remainder: bool, now_start: u32) void {
    var now = now_start;
    var fit_ok = false;
    var clamp_ok = false;
    var clip_ok = false;
    var paint_ok = false;
    var remainder_clear_ok = false;
    if (pal.testResizePixels(st, w, h)) {
        if (nextEvent(g, .resize)) |raw| {
            var cw: u32 = 0;
            var ch: u32 = 0;
            gfx.gfxCharSize(g, &cw, &ch);
            const geom = ui_gfx.fitGrid(g, raw.cols, raw.rows);
            var ecols: u32 = w / (if (cw == 0) 1 else cw);
            var erows: u32 = h / (if (ch == 0) 1 else ch);
            if (ecols > std_ui.RESIZE_MAX_COLS) ecols = std_ui.RESIZE_MAX_COLS;
            if (erows > std_ui.RESIZE_MAX_ROWS) erows = std_ui.RESIZE_MAX_ROWS;
            if (ecols < std_ui.RESIZE_MIN_COLS) ecols = std_ui.RESIZE_MIN_COLS;
            if (erows < std_ui.RESIZE_MIN_ROWS) erows = std_ui.RESIZE_MIN_ROWS;
            fit_ok = geom.cols == ecols and geom.rows == erows;
            clamp_ok = geom.cols >= std_ui.RESIZE_MIN_COLS and geom.cols <= std_ui.RESIZE_MAX_COLS and
                geom.rows >= std_ui.RESIZE_MIN_ROWS and geom.rows <= std_ui.RESIZE_MAX_ROWS;
            var ev = mapRaw(&raw, now);
            now += 1;
            _ = std_ui.uiHandle(ui, &ev);
            std_ui.uiLayout(ui);
            clip_ok = withinGrid(ui);
            // Seed stale content in any gfx mirror cells outside the capped
            // shadow grid so the clear frame must blank them. This keeps
            // legacy immediate API coverage for the stale-mirror clear.
            var seeded_cell = false;
            var seed_x: u32 = 0;
            var seed_y: u32 = 0;
            if (st.cols > geom.cols or st.rows > geom.rows) {
                if (st.cols > geom.cols) seed_x = @intCast(u32, geom.cols);
                if (st.rows > geom.rows) seed_y = @intCast(u32, geom.rows);
                _ = gfx.gfxBeginFrame(g);
                gfx.gfxDrawText(g, seed_x, seed_y, "QQ", 2, 0);
                _ = gfx.gfxEndFrame(g);
                seeded_cell = true;
            }
            const before_clears = adapter.clear_count;
            _ = ui_gfx.drawFrame(adapter, ui, now);
            const grid_w = geom.cols * cw;
            const grid_h = geom.rows * ch;
            const has_remainder = st.bufw > grid_w or st.bufh > grid_h;
            paint_ok = adapter.clear_count == before_clears + 1 and
                st.bufw >= grid_w and st.bufh >= grid_h and
                has_remainder == expect_remainder;
            var rem_ok = true;
            if (has_remainder) {
                if (st.bufw > grid_w) {
                    const rx: u32 = grid_w + 2;
                    const ry: u32 = if (st.ch > 0) st.ch / 2 else 0;
                    if (rx >= st.bufw or !clientPixelIs(st, rx, ry, SURFACE_SOLARIZED_COLORREF)) {
                        rem_ok = false;
                    }
                }
                if (st.bufh > grid_h) {
                    const bx: u32 = if (st.cw > 0) st.cw / 2 else 0;
                    const by: u32 = grid_h + 2;
                    if (by >= st.bufh or !clientPixelIs(st, bx, by, SURFACE_SOLARIZED_COLORREF)) {
                        rem_ok = false;
                    }
                }
            }
            if (seeded_cell) {
                const dump = gfx.gfxDumpGrid(g);
                if (dumpCellChar(dump, seed_x, seed_y) != ' ') rem_ok = false;
            }
            remainder_clear_ok = rem_ok;
        }
    }
    ck(name_fit, fit_ok);
    ck(name_clamp, clamp_ok);
    ck(name_clip, clip_ok);
    ck(name_paint, paint_ok);
    ck(name_remainder, remainder_clear_ok);
}

fn run(g: *gfx.Gfx) void {
    var adapter: ui_gfx.Adapter = undefined;
    ui_gfx.init(&adapter, g);

    var widgets: [3]std_ui.Widget = undefined;
    widgets[FILL_IDX] = makeWidget(ID_FILL, .panel, .fill, 0, 0, 0);
    widgets[RIGHT_IDX] = makeWidget(ID_RIGHT, .panel, .right, 20, 0, 0);
    widgets[EDIT_IDX] = makeWidget(ID_EDIT, .edit, .bottom, 0, 3, 1);

    var ar_buf: [1024]u8 = undefined;
    var ar = @import("std_arena.zig").init(ar_buf[0..]);
    var ui: std_ui.Ui = undefined;
    std_ui.uiInit(&ui, ui_gfx.backend(&adapter), &ar, widgets[0..]);
    std_ui.uiResize(&ui, 80, 25);
    std_ui.uiLayout(&ui);

    const st = gfx.gfxNativeState(g);

    // Drop the startup focus transition so the following steps are explicit.
    gfx.gfxTestFocus(g, true);
    drain(g);

    var now: u32 = 1000;
    var fev = baseEvent(now);
    fev.kind = .focus_in;
    fev.target = ID_EDIT;
    _ = std_ui.uiHandle(&ui, &fev);
    now += 1;
    ck("edit_focused", ui.focus == ID_EDIT and ui.states[EDIT_IDX].focused);

    // Unmodified printable keys remain typed text.
    ck("char_a", feedPrintable(&ui, g, st, 'A', 'a', now));
    now += 1;
    ck("char_b", feedPrintable(&ui, g, st, 'B', 'b', now));
    now += 1;
    ck("char_text", ui.states[EDIT_IDX].text_len == 2 and ui.states[EDIT_IDX].cursor == 2);

    // Real VK_DELETE (0x2E) arrives with ch 127. The shared map must normalize
    // it to KEY_DELETE so the edit deletes the character after the caret.
    pal.testSetMods(st, 0);
    _ = pal.testKeyDown(st, 0x25, false); // VK_LEFT -> caret between 'a' and 'b'
    var lraw = nextEvent(g, .key_down);
    pal.testClearMods(st);
    if (lraw) |raw| {
        var ev = mapRaw(&raw, now);
        now += 1;
        ck("left_key_code", ev.kind == .key and ev.code == std_ui.KEY_LEFT);
        _ = std_ui.uiHandle(&ui, &ev);
    } else {
        ck("left_key_code", false);
    }
    pal.testSetMods(st, 0);
    _ = pal.testKeyDown(st, 0x2E, false);
    var draw = nextEvent(g, .key_down);
    pal.testClearMods(st);
    if (draw) |raw| {
        var ev = mapRaw(&raw, now);
        now += 1;
        ck("delete_key_code", ev.kind == .key and ev.ch == 127 and ev.code == std_ui.KEY_DELETE);
        _ = std_ui.uiHandle(&ui, &ev);
        ck("delete_edits", ui.states[EDIT_IDX].text_len == 1 and ui.states[EDIT_IDX].cursor == 1);
    } else {
        ck("delete_key_code", false);
        ck("delete_edits", false);
    }
    // Restore the second character so the following shortcut no-leak checks
    // keep their original 2-byte baseline.
    ck("char_b_again", feedPrintable(&ui, g, st, 'B', 'b', now));
    now += 1;
    ck("char_restored", ui.states[EDIT_IDX].text_len == 2 and ui.states[EDIT_IDX].cursor == 2);

    // Ctrl+S is a shortcut: `.key`, ch 0, Ctrl reported, no 's' inserted.
    pal.testSetMods(st, std_ui.MOD_CTRL);
    _ = pal.testKeyDown(st, 0x53, false);
    var craw = nextEvent(g, .key_down);
    pal.testClearMods(st);
    if (craw) |raw| {
        var ev = mapRaw(&raw, now);
        now += 1;
        ck("ctrl_s_key", ev.kind == .key and ev.ch == 0);
        ck("ctrl_s_mods", (ev.mods & std_ui.MOD_CTRL) != 0);
        ck("ctrl_s_shortcut", isShortcut(&ev));
        if (!isShortcut(&ev)) _ = std_ui.uiHandle(&ui, &ev);
    } else {
        ck("ctrl_s_key", false);
        ck("ctrl_s_mods", false);
        ck("ctrl_s_shortcut", false);
    }
    ck("ctrl_s_no_leak", ui.states[EDIT_IDX].text_len == 2);

    // Alt+S arrives as WM_SYSKEYDOWN: `.key`, ch 0, Alt reported, no text.
    pal.testSetMods(st, std_ui.MOD_ALT);
    _ = pal.testKeyDown(st, 0x53, true);
    var araw = nextEvent(g, .key_down);
    pal.testClearMods(st);
    if (araw) |raw| {
        var ev = mapRaw(&raw, now);
        now += 1;
        ck("alt_s_key", ev.kind == .key and ev.ch == 0);
        ck("alt_s_mods", (ev.mods & std_ui.MOD_ALT) != 0);
        ck("alt_s_shortcut", isShortcut(&ev));
        if (!isShortcut(&ev)) _ = std_ui.uiHandle(&ui, &ev);
    } else {
        ck("alt_s_key", false);
        ck("alt_s_mods", false);
        ck("alt_s_shortcut", false);
    }
    ck("alt_s_no_leak", ui.states[EDIT_IDX].text_len == 2);

    // Wheel over the right pane: coordinates come from the cursor, so the
    // right pane scrolls (a (0,0) coordinate would hit the left fill pane).
    var chars_w: u32 = 0;
    var chars_h: u32 = 0;
    gfx.gfxCharSize(g, &chars_w, &chars_h);
    const right = ui.widgets[RIGHT_IDX];
    const cell_x: i32 = right.x + right.w / 2;
    const cell_y: i32 = right.y + right.h / 2;
    const px: u32 = @intCast(u32, cell_x) * chars_w + chars_w / 2;
    const py: u32 = @intCast(u32, cell_y) * chars_h + chars_h / 2;
    if (pal.testWheelClient(st, px, py, -120)) {
        if (nextEvent(g, .wheel)) |raw| {
            ck("wheel_coords", raw.x == @intCast(u32, cell_x) and raw.y == @intCast(u32, cell_y));
            ck("wheel_lines", raw.wheel == -3);
            var ev = mapRaw(&raw, now);
            now += 1;
            _ = std_ui.uiHandle(&ui, &ev);
            ck("wheel_target", ui.states[RIGHT_IDX].scroll_y == 9 and ui.states[FILL_IDX].scroll_y == 0);
        } else {
            ck("wheel_coords", false);
            ck("wheel_lines", false);
            ck("wheel_target", false);
        }
    } else {
        ck("wheel_coords", false);
        ck("wheel_lines", false);
        ck("wheel_target", false);
    }

    // Focus loss clears the focused flag but keeps the widget and caret; focus
    // regain (target 0) restores the same widget and caret cell.
    gfx.gfxTestFocus(g, true);
    drain(g);
    const before_cursor = ui.states[EDIT_IDX].cursor;
    gfx.gfxTestFocus(g, false);
    if (nextEvent(g, .focus_lost)) |raw| {
        var ev = mapRaw(&raw, now);
        now += 1;
        ck("focus_out_kind", ev.kind == .focus_out);
        _ = std_ui.uiHandle(&ui, &ev);
        ck("focus_out_flag", !ui.states[EDIT_IDX].focused);
        ck("focus_out_keeps_id", ui.focus == ID_EDIT);
        ck("focus_out_keeps_caret", ui.states[EDIT_IDX].cursor == before_cursor);
        _ = std_ui.uiDraw(&ui, now);
        const edit = ui.widgets[EDIT_IDX];
        const off_idx: usize = @intCast(usize, @intCast(i32, edit.y) * @intCast(i32, ui.cols) + edit.x + before_cursor);
        const off = ui.front[off_idx];
        ck("focus_out_no_caret", !(off.fg == TOKEN_SURFACE and off.bg == TOKEN_SELECT));
    } else {
        ck("focus_out_kind", false);
        ck("focus_out_flag", false);
        ck("focus_out_keeps_id", false);
        ck("focus_out_keeps_caret", false);
        ck("focus_out_no_caret", false);
    }

    gfx.gfxTestFocus(g, true);
    if (nextEvent(g, .focus_gained)) |raw| {
        var ev = mapRaw(&raw, now);
        now += 1;
        ck("focus_in_kind", ev.kind == .focus_in);
        _ = std_ui.uiHandle(&ui, &ev);
        ck("focus_in_flag", ui.states[EDIT_IDX].focused);
        ck("focus_in_keeps_id", ui.focus == ID_EDIT);
        ck("focus_in_keeps_caret", ui.states[EDIT_IDX].cursor == before_cursor);
        _ = std_ui.uiDraw(&ui, now);
        const edit = ui.widgets[EDIT_IDX];
        const on_idx: usize = @intCast(usize, @intCast(i32, edit.y) * @intCast(i32, ui.cols) + edit.x + before_cursor);
        const on = ui.front[on_idx];
        ck("focus_in_caret_token", on.fg == TOKEN_SURFACE and on.bg == TOKEN_SELECT);
    } else {
        ck("focus_in_kind", false);
        ck("focus_in_flag", false);
        ck("focus_in_keeps_id", false);
        ck("focus_in_keeps_caret", false);
        ck("focus_in_caret_token", false);
    }

    // Real button drags through the live pump: splitter delta and scrollbar
    // track mapping (mouse_down/move/up), not injected UiEvents.
    dragLive(g, &adapter, st, chars_w, chars_h, now + 10);
    now += 100;

    // Resize to a non-multiple client: the event must report the actual grid
    // from the client pixels, and std_ui layout must stay inside that grid.
    const want_cols: u32 = 100;
    const want_rows: u32 = 30;
    const cw_px: u32 = want_cols * chars_w + chars_w - 1;
    const ch_px: u32 = want_rows * chars_h + chars_h - 1;
    if (pal.testResizePixels(st, cw_px, ch_px)) {
        if (nextEvent(g, .resize)) |raw| {
            ck("resize_uses_client", raw.x >= want_cols * chars_w and raw.y >= want_rows * chars_h);
            ck("resize_actual_grid", raw.cols == want_cols and raw.rows == want_rows);
            ck("resize_grid_from_pixels", raw.cols == raw.x / chars_w and raw.rows == raw.y / chars_h);
            var ev = mapRaw(&raw, now);
            now += 1;
            _ = std_ui.uiHandle(&ui, &ev);
            std_ui.uiLayout(&ui);
            ck("resize_ui_grid", ui.cols == want_cols and ui.rows == want_rows);
            ck("no_clipped_panes", withinGrid(&ui));
        } else {
            ck("resize_uses_client", false);
            ck("resize_actual_grid", false);
            ck("resize_grid_from_pixels", false);
            ck("resize_ui_grid", false);
            ck("no_clipped_panes", false);
        }
    } else {
        ck("resize_uses_client", false);
        ck("resize_actual_grid", false);
        ck("resize_grid_from_pixels", false);
        ck("resize_ui_grid", false);
        ck("no_clipped_panes", false);
    }

    // Resolution matrix: the same live window, resized to each display size,
    // must fit the logical grid, clamp it into the shared 80x25..100x40 range,
    // and keep every widget inside the resulting grid (no clipped controls).
    matrixCase(g, &adapter, &ui, st, 640, 480, "matrix_640x480_fit", "matrix_640x480_clamp", "matrix_640x480_no_clip", "matrix_640x480_clear", "matrix_640x480_clear_surface", false, now + 10);
    matrixCase(g, &adapter, &ui, st, 800, 600, "matrix_800x600_fit", "matrix_800x600_clamp", "matrix_800x600_no_clip", "matrix_800x600_remainder", "matrix_800x600_remainder_clear", true, now + 20);
    matrixCase(g, &adapter, &ui, st, 1024, 768, "matrix_1024x768_fit", "matrix_1024x768_clamp", "matrix_1024x768_no_clip", "matrix_1024x768_remainder", "matrix_1024x768_remainder_clear", true, now + 30);
    now += 100;

    ui_gfx.close(&adapter);
    if (g_fail != 0) {
        std.io.write("ui_event_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("ui_event_test ok\n");
    std.io.write("UI_EVENT_OK\n");
}

pub fn main() void {
    zeroEditBuf();
    const g = gfx.gfxOpen("ui_event_test", 80, 25) catch {
        std.io.write("UI_EVENT_FAIL open\n");
        @exit(1);
    };
    run(g);
    gfx.gfxClose(g);
}
