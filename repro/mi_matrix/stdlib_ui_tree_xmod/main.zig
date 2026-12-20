// stdlib_ui_tree_xmod — std_ui tree model: depth indent, expanded/collapsed/
// leaf glyphs, callback-owned expanded state, key/mouse toggle, selection
// clamp/top-row follow, and render-callback error row.
// Locally authored token-grid/event fixture.

const std = @import("std");
const std_arena = @import("std_arena.zig");
const std_ui = @import("std_ui.zig");
const std_ui_keys = @import("std_ui_keys.zig");

var g_arena_buf: [2048]u8 = undefined;
var g_arena = std.arena.init(g_arena_buf[0..]);
var g_ui: std_ui.Ui = undefined;
var g_edit: [1]u8 = [_]u8{0};
var g_ev_count: u32 = 0;
var g_toggle_count: u32 = 0;
var g_fail_row3: bool = true;
var g_expanded: [4]u8 = [4]u8{ 1, 0, 0, 0 };
var g_depth: [4]u32 = [4]u32{ 0, 1, 1, 0 };
var g_has: [4]u8 = [4]u8{ 1, 1, 0, 0 };
var g_labels: [4][]const u8 = [4][]const u8{ "Root", "Child", "Leaf", "Last" };
var g_tm: std_ui.TreeModel = undefined;

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn treeRows(ctx: *void) u32 {
    _ = ctx;
    return 4;
}

fn treeRenderRow(ctx: *void, row: u32, out: []u8) std_ui.TreeError!u32 {
    _ = ctx;
    if (row == 3 and g_fail_row3) return error.Malformed;
    if (row >= 4) return error.Malformed;
    const src = g_labels[@intCast(usize, row)];
    var i: usize = 0;
    while (i < src.len and i < out.len) : (i += 1) {
        out[i] = src[i];
    }
    return @intCast(u32, i);
}

fn treeDepth(ctx: *void, row: u32) u32 {
    _ = ctx;
    if (row >= 4) return 0;
    return g_depth[@intCast(usize, row)];
}

fn treeHas(ctx: *void, row: u32) bool {
    _ = ctx;
    if (row >= 4) return false;
    return g_has[@intCast(usize, row)] != 0;
}

fn treeExpanded(ctx: *void, row: u32) bool {
    _ = ctx;
    if (row >= 4) return false;
    return g_expanded[@intCast(usize, row)] != 0;
}

fn treeToggle(ctx: *void, row: u32) void {
    _ = ctx;
    if (row >= 4) return;
    const idx = @intCast(usize, row);
    g_expanded[idx] = if (g_expanded[idx] != 0) 0 else 1;
    g_toggle_count += 1;
}

fn dummyCount(ctx: *void) u32 {
    _ = ctx;
    return 0;
}

fn dummyRender(ctx: *void, idx: u32, out: []std_ui.Cell) u32 {
    _ = ctx;
    _ = idx;
    _ = out;
    return 0;
}

var g_dummy_items = std_ui.ItemSource{
    .ctx = @ptrCast(*void, @intToPtr(*void, 0)),
    .count = dummyCount,
    .render = dummyRender,
};

fn beMetrics(ctx: *void, w: *u32, h: *u32) void {
    _ = ctx;
    w.* = 8;
    h.* = 16;
}

fn beBegin(ctx: *void) bool {
    _ = ctx;
    return true;
}

fn beRect(ctx: *void, x: i32, y: i32, w: i32, h: i32, fg: u8, bg: u8) void {
    _ = ctx;
    _ = x;
    _ = y;
    _ = w;
    _ = h;
    _ = fg;
    _ = bg;
}

fn beDraw(ctx: *void, x: u32, y: u32, cells: []const std_ui.Cell) void {
    _ = ctx;
    _ = x;
    _ = y;
    _ = cells;
}

fn beScroll(ctx: *void, x: i32, y: i32, w: i32, h: i32, dy: i32) bool {
    _ = ctx;
    _ = x;
    _ = y;
    _ = w;
    _ = h;
    _ = dy;
    return false;
}

fn beEnd(ctx: *void) bool {
    _ = ctx;
    return true;
}

fn beClipSet(ctx: *void, s: []const u8) bool {
    _ = ctx;
    _ = s;
    return false;
}

fn beClipGet(ctx: *void, arena: *std_arena.Arena) ?[]u8 {
    _ = ctx;
    _ = arena;
    return null;
}

fn beTitle(ctx: *void, s: []const u8) bool {
    _ = ctx;
    _ = s;
    return false;
}

fn backend() std_ui.UiBackend {
    return std_ui.UiBackend{
        .ctx = nullVoid(),
        .metrics = beMetrics,
        .begin = beBegin,
        .rect = beRect,
        .draw = beDraw,
        .scroll = beScroll,
        .end = beEnd,
        .clip_set = beClipSet,
        .clip_get = beClipGet,
        .title = beTitle,
    };
}

fn onEvent(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    g_ev_count += 1;
    return false;
}

fn makeWidget(id: u16, kind: std_ui.WidgetKind, x: i32, y: i32, w: i32, h: i32, flags: u32, app: *void) std_ui.Widget {
    return std_ui.Widget{
        .id = id,
        .parent = 0,
        .kind = kind,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = x,
        .y = y,
        .w = w,
        .h = h,
        .flags = flags,
        .text = "",
        .edit_buf = g_edit[0..0],
        .edit_cap = 0,
        .items = &g_dummy_items,
        .on_event = onEvent,
        .app = app,
    };
}

fn baseEv(kind: std_ui.UiEventKind, now: u32) std_ui.UiEvent {
    return std_ui.UiEvent{
        .kind = kind,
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
        .now_ms = now,
    };
}

fn keyEv(code: u16, mods: u8, now: u32) std_ui.UiEvent {
    var e = baseEv(.key, now);
    e.code = code;
    e.mods = mods;
    return e;
}

fn focusEv(id: u16, now: u32) std_ui.UiEvent {
    var e = baseEv(.focus_in, now);
    e.target = id;
    return e;
}

fn mouseEv(x: i32, y: i32, clicks: u8, now: u32) std_ui.UiEvent {
    var e = baseEv(.mouse_down, now);
    e.x = x;
    e.y = y;
    e.button = 1;
    e.clicks = clicks;
    return e;
}

fn putStrB(buf: []u8, p: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and p.* < buf.len) : (i += 1) {
        buf[p.*] = s[i];
        p.* += 1;
    }
}

fn putU32B(buf: []u8, p: *usize, v: u32) void {
    var d: [12]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        d[0] = '0';
        n = 1;
    } else {
        while (x > 0) {
            d[n] = @intCast(u8, 48 + (x % 10));
            n += 1;
            x = x / 10;
        }
    }
    var k: usize = 0;
    while (k < n and p.* < buf.len) : (k += 1) {
        buf[p.*] = d[n - 1 - k];
        p.* += 1;
    }
}

fn tokName(v: u8) []const u8 {
    if (v == 0) return "surface";
    if (v == 1) return "panel";
    if (v == 2) return "text";
    if (v == 3) return "muted";
    if (v == 4) return "field";
    if (v == 5) return "ok";
    if (v == 6) return "warn";
    if (v == 7) return "status";
    if (v == 8) return "alt";
    if (v == 9) return "link";
    if (v == 10) return "accent2";
    if (v == 11) return "accent3";
    if (v == 12) return "accent4";
    if (v == 13) return "select";
    if (v == 14) return "attention";
    return "bright";
}

fn fmtRow(ui: *std_ui.Ui, y: u32, line: []u8) []const u8 {
    var tb: [128]u8 = undefined;
    var n: usize = 0;
    const base: usize = @intCast(usize, y) * @intCast(usize, ui.cols);
    var x: u16 = 0;
    while (x < ui.cols and n < tb.len) : (x += 1) {
        var ch = ui.front[base + @intCast(usize, x)].ch;
        if (ch == 0) ch = ' ';
        tb[n] = ch;
        n += 1;
    }
    while (n > 0 and tb[n - 1] == ' ') n -= 1;
    var p: usize = 0;
    putStrB(line, &p, "row ");
    if (y < 10) putStrB(line, &p, "0");
    putU32B(line, &p, y);
    putStrB(line, &p, " | ");
    putStrB(line, &p, tb[0..n]);
    putStrB(line, &p, " | fg=");
    putStrB(line, &p, tokName(ui.front[base].fg));
    putStrB(line, &p, " bg=");
    putStrB(line, &p, tokName(ui.front[base].bg));
    putStrB(line, &p, "\n");
    return line[0..p];
}

fn bytesAt(ui: *std_ui.Ui, x: u32, y: u32, want: []const u8) bool {
    const base: usize = @intCast(usize, y) * @intCast(usize, ui.cols);
    var i: usize = 0;
    while (i < want.len) : (i += 1) {
        if (ui.front[base + @intCast(usize, x) + i].ch != want[i]) return false;
    }
    return true;
}

fn makeSource() std_ui.TreeSource {
    return std_ui.TreeSource{
        .ctx = nullVoid(),
        .row_count_fn = treeRows,
        .render_row_fn = treeRenderRow,
        .depth_fn = treeDepth,
        .has_children_fn = treeHas,
        .expanded_fn = treeExpanded,
        .toggle_fn = treeToggle,
    };
}

pub fn main() void {
    g_tm.kind = @intCast(u8, @enumToInt(std_ui.WidgetKind.tree));
    g_tm.err = false;
    g_tm.source = makeSource();
    g_tm.selected = 1;
    g_tm.top_row = 0;
    var ws: [1]std_ui.Widget = undefined;
    ws[0] = makeWidget(1, .tree, 0, 0, 30, 4, 1, @ptrCast(*void, &g_tm));
    std_ui.uiInit(&g_ui, backend(), &g_arena, ws[0..1]);
    std_ui.uiDraw(&g_ui, 10);
    ck(bytesAt(&g_ui, 0, 0, "[-] Root"), "expanded root glyph");
    ck(bytesAt(&g_ui, 2, 1, "[+]"), "collapsed child glyph");
    ck(bytesAt(&g_ui, 6, 1, "Child"), "child label");
    ck(g_ui.front[100].fg == 0 and g_ui.front[100].bg == 13, "selected tree row tokens");
    ck(bytesAt(&g_ui, 4, 2, "\""), "leaf glyph quote");
    ck(bytesAt(&g_ui, 6, 2, "Leaf"), "leaf label");
    ck(g_ui.front[300].ch == '?' and g_ui.front[300].fg == 14 and g_ui.front[300].bg == 1, "render error row");
    ck(g_tm.err, "tree err flag set");
    var line: [200]u8 = undefined;
    std.io.write(fmtRow(&g_ui, 0, line[0..]));
    std.io.write(fmtRow(&g_ui, 1, line[0..]));
    std.io.write(fmtRow(&g_ui, 2, line[0..]));
    std.io.write(fmtRow(&g_ui, 3, line[0..]));

    g_fail_row3 = false;
    var e = focusEv(1, 20);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(std_ui.uiDraw(&g_ui, 21), "draw cleared after fail flag reset");
    ck(!g_tm.err, "err flag clears on success");
    ck(bytesAt(&g_ui, 4, 3, "Last"), "row3 recovered");

    e = keyEv(std_ui.KEY_UP, 0, 30);
    ck(std_ui.uiHandle(&g_ui, &e), "tree up");
    ck(g_tm.selected == 0, "tree selected 0");
    e = keyEv(std_ui.KEY_LEFT, 0, 40);
    ck(std_ui.uiHandle(&g_ui, &e), "tree collapse");
    ck(g_expanded[0] == 0 and g_toggle_count == 1, "callback collapsed root");
    ck(std_ui.uiDraw(&g_ui, 41), "draw collapsed");
    ck(bytesAt(&g_ui, 0, 0, "[+] Root"), "collapsed glyph");
    e = keyEv(std_ui.KEY_RIGHT, 0, 50);
    ck(std_ui.uiHandle(&g_ui, &e), "tree expand");
    ck(g_expanded[0] == 1 and g_toggle_count == 2, "callback expanded root");
    ck(std_ui.uiDraw(&g_ui, 51), "draw expanded");
    ck(bytesAt(&g_ui, 0, 0, "[-] Root"), "expanded glyph restored");
    e = keyEv(std_ui.KEY_DOWN, 0, 60);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = keyEv(std_ui.KEY_ENTER, 0, 70);
    ck(std_ui.uiHandle(&g_ui, &e), "enter toggle");
    ck(g_tm.selected == 1 and g_expanded[1] == 1 and g_toggle_count == 3, "child expanded");
    ck(std_ui.uiDraw(&g_ui, 71), "draw child expanded");
    ck(bytesAt(&g_ui, 2, 1, "[-]"), "child glyph expanded");
    e = keyEv(std_ui.KEY_RIGHT, 0, 80);
    ck(std_ui.uiHandle(&g_ui, &e) == false, "right when already expanded");
    ck(g_toggle_count == 3, "no extra toggle");

    g_tm.selected = 99;
    std_ui.uiDraw(&g_ui, 90);
    ck(g_tm.selected == 3, "selected clamped");
    ck(bytesAt(&g_ui, 4, 3, "Last"), "row3 success");

    var ws2: [1]std_ui.Widget = undefined;
    ws2[0] = makeWidget(1, .tree, 0, 0, 30, 2, 1, @ptrCast(*void, &g_tm));
    std_ui.uiInit(&g_ui, backend(), &g_arena, ws2[0..1]);
    g_tm.selected = 3;
    g_tm.top_row = 0;
    std_ui.uiDraw(&g_ui, 100);
    ck(g_tm.selected == 3 and g_tm.top_row == 2, "tree top-row follow");
    ck(bytesAt(&g_ui, 6, 0, "Leaf"), "visible top row is leaf");

    std.io.write("tree ok\n");
}
