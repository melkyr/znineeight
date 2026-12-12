// ui_event_test.zig — Windows cross gate for raw PAL input, wheel, focus and
// resize mapping into std_ui.
//
// Runs windowed under Xvfb+Wine (tier_ui_gfx.sh). Drives the real PAL pump with
// WM_KEYDOWN/WM_SYSKEYDOWN/WM_CHAR/WM_MOUSEWHEEL and the focus/resize test
// affordances, then feeds the app-equivalent UiEvent map into std_ui. Asserts:
// Ctrl/Alt chords stay `.key` (no text leakage), an unmodified printable key is
// `.char`, wheel coordinates come from the cursor, focus loss/regain preserves
// the widget and caret, and a resize uses the actual client grid with no
// clipped panes.

const std = @import("std");
const std_ui = @import("std_ui.zig");
const gfx = @import("std_gfx.zig");
const pal = @import("std_gfx_pal.zig");
const ui_gfx = @import("../ui_gfx.zig");

const ID_FILL: u16 = 1;
const ID_RIGHT: u16 = 2;
const ID_EDIT: u16 = 3;
const FILL_IDX: usize = 0;
const RIGHT_IDX: usize = 1;
const EDIT_IDX: usize = 2;

// std_ui ThemeToken values used by the caret cell.
const TOKEN_SURFACE: u8 = 0;
const TOKEN_SELECT: u8 = 13;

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

// App-equivalent raw -> UiEvent map (same rule as z98gem/irc/print): only an
// unmodified printable key_down with a printable ch becomes `.char`.
fn mapRaw(raw: *const gfx.Event, now_ms: u32) std_ui.UiEvent {
    var ev = baseEvent(now_ms);
    ev.ch = raw.ch;
    ev.code = raw.code;
    ev.mods = raw.mods;
    ev.x = @intCast(i32, raw.x);
    ev.y = @intCast(i32, raw.y);
    ev.button = raw.button;
    ev.wheel = raw.wheel;
    ev.cols = raw.cols;
    ev.rows = raw.rows;
    if (raw.kind == .key_down) {
        if (raw.ch >= 32 and raw.ch <= 126) ev.kind = .char else ev.kind = .key;
    } else if (raw.kind == .mouse_down) {
        ev.kind = .mouse_down;
    } else if (raw.kind == .mouse_up) {
        ev.kind = .mouse_up;
    } else if (raw.kind == .mouse_move) {
        ev.kind = .mouse_move;
    } else if (raw.kind == .wheel) {
        ev.kind = .wheel;
    } else if (raw.kind == .resize) {
        ev.kind = .resize;
    } else if (raw.kind == .close) {
        ev.kind = .close;
    } else if (raw.kind == .focus_gained) {
        ev.kind = .focus_in;
    } else if (raw.kind == .focus_lost) {
        ev.kind = .focus_out;
    }
    return ev;
}

fn isShortcut(ev: *const std_ui.UiEvent) bool {
    if (ev.kind != .key) return false;
    if (ev.code != 0x53) return false; // 'S'
    return (ev.mods & std_ui.MOD_CTRL) != 0 or (ev.mods & std_ui.MOD_ALT) != 0;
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
        std.os.exit(1);
    };
    run(g);
    gfx.gfxClose(g);
}
