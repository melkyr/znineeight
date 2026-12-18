// stdlib_ui_flags_panic_xmod — std_ui invalid widget flags panic probe.
//
// Contract: uiInit validates Widget.flags against the documented public bits
// 1|2|4|8|16 (mask 31) and panics with the exact message
// `std_ui: widget flags invalid` on any other bit. This probe passes flags=32
// through uiInit and must trap (rc 133) before printing stdout.
const std = @import("std");
const std_arena = @import("std_arena.zig");
const std_ui = @import("std_ui.zig");

var g_arena_buf: [128]u8 = undefined;
var g_items: std_ui.ItemSource = undefined;

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn metrics(ctx: *void, w: *u32, h: *u32) void {
    _ = ctx;
    w.* = 8;
    h.* = 16;
}

fn begin(ctx: *void) bool {
    _ = ctx;
    return true;
}

fn rect(ctx: *void, x: i32, y: i32, w: i32, h: i32, fg: u8, bg: u8) void {
    _ = ctx;
    _ = x;
    _ = y;
    _ = w;
    _ = h;
    _ = fg;
    _ = bg;
}

fn draw(ctx: *void, x: u32, y: u32, cells: []const std_ui.Cell) void {
    _ = ctx;
    _ = x;
    _ = y;
    _ = cells;
}

fn scroll(ctx: *void, x: i32, y: i32, w: i32, h: i32, dy: i32) bool {
    _ = ctx;
    _ = x;
    _ = y;
    _ = w;
    _ = h;
    _ = dy;
    return false;
}

fn end(ctx: *void) bool {
    _ = ctx;
    return true;
}

fn clipSet(ctx: *void, text: []const u8) bool {
    _ = ctx;
    _ = text;
    return false;
}

fn clipGet(ctx: *void, arena: *std_arena.Arena) ?[]u8 {
    _ = ctx;
    _ = arena;
    return null;
}

fn title(ctx: *void, text: []const u8) bool {
    _ = ctx;
    _ = text;
    return true;
}

fn onEvent(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    return false;
}

pub fn main() void {
    var arena = std.arena.init(g_arena_buf[0..]);
    var backend = std_ui.UiBackend{
        .ctx = nullVoid(),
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
    var ws: [1]std_ui.Widget = undefined;
    ws[0] = std_ui.Widget{
        .id = 0,
        .parent = 0,
        .kind = .panel,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 1,
        .h = 1,
        .flags = 32,
        .text = "",
        .edit_buf = g_arena_buf[0..1],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = onEvent,
        .app = nullVoid(),
    };
    var ui: std_ui.Ui = undefined;
    std_ui.uiInit(&ui, backend, &arena, ws[0..1]);
    std.io.write("uiInit invalid flags no-panic FAIL\n");
}
