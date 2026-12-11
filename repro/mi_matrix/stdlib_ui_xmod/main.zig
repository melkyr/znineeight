// stdlib_ui_xmod — P5-M4D Task 1 std_ui contract fixture.
//
// Pins the first std_ui surface: Cell/ThemeToken/WidgetKind/Dock/Widget/
// WidgetState/UiEventKind/UiEvent/UiBackend/ItemSource/Ui, the 16-token table,
// the flag-bit mask, the UiBackend nine-callback literal, the fixed 64-widget
// table with no allocation, uiInit zeroing/copying, uiAdd fullness/flag
// rejection, and uiResetDirty. Layout/draw/scroll/widgets/input are later
// tasks and are not exercised here.
//
// GREEN contract: deterministic byte-exact stdout below, RUNRC=0. Every
// observation is @panic-guarded, so a contract drift aborts the fixture.
const std = @import("std");
const std_arena = @import("std_arena.zig");
const std_ui = @import("std_ui.zig");

var g_ctx: u32 = 0;
var g_arena_buf: [128]u8 = undefined;
var g_arena = std.arena.init(g_arena_buf[0..]);
var g_edit: [8]u8 = undefined;
var g_items: std_ui.ItemSource = undefined;
var g_ui: std_ui.Ui = undefined;
var g_widgets: [65]std_ui.Widget = undefined;

var g_metrics: u32 = 0;
var g_begin: u32 = 0;
var g_rect: u32 = 0;
var g_draw: u32 = 0;
var g_scroll: u32 = 0;
var g_end: u32 = 0;
var g_clip_set: u32 = 0;
var g_clip_get: u32 = 0;
var g_title: u32 = 0;
var g_draw_cells: u32 = 0;
var g_scroll_ok: bool = true;

fn resetCounters() void {
    g_metrics = 0;
    g_begin = 0;
    g_rect = 0;
    g_draw = 0;
    g_scroll = 0;
    g_end = 0;
    g_clip_set = 0;
    g_clip_get = 0;
    g_title = 0;
    g_draw_cells = 0;
}

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn ck(cond: bool) void {
    if (!cond) @panic("std_ui contract mismatch");
}

fn beMetrics(ctx: *void, w: *u32, h: *u32) void {
    _ = ctx;
    w.* = 8;
    h.* = 16;
    g_metrics += 1;
}

fn beBegin(ctx: *void) bool {
    _ = ctx;
    g_begin += 1;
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
    g_rect += 1;
}

fn beDraw(ctx: *void, x: u32, y: u32, cells: []const std_ui.Cell) void {
    _ = ctx;
    _ = x;
    _ = y;
    g_draw += 1;
    g_draw_cells += @intCast(u32, cells.len);
}

fn beScroll(ctx: *void, x: i32, y: i32, w: i32, h: i32, dy: i32) bool {
    _ = ctx;
    _ = x;
    _ = y;
    _ = w;
    _ = h;
    _ = dy;
    g_scroll += 1;
    return g_scroll_ok;
}

fn beEnd(ctx: *void) bool {
    _ = ctx;
    g_end += 1;
    return true;
}

fn beClipSet(ctx: *void, text: []const u8) bool {
    _ = ctx;
    _ = text;
    g_clip_set += 1;
    return true;
}

fn beClipGet(ctx: *void, arena: *std_arena.Arena) ?[]u8 {
    _ = ctx;
    _ = arena;
    g_clip_get += 1;
    return null;
}

fn beTitle(ctx: *void, text: []const u8) bool {
    _ = ctx;
    _ = text;
    g_title += 1;
    return true;
}

fn itemsCount(ctx: *void) u32 {
    _ = ctx;
    return 0;
}

fn itemsRender(ctx: *void, start: u32, out: []std_ui.Cell) u32 {
    _ = ctx;
    _ = start;
    _ = out;
    return 0;
}

fn widgetEvent(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    return false;
}

fn makeWidget(id: u16, flags: u32) std_ui.Widget {
    return std_ui.Widget{
        .id = id,
        .parent = 0,
        .kind = .label,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = flags,
        .text = "x",
        .edit_buf = g_edit[0..],
        .edit_cap = 8,
        .items = &g_items,
        .on_event = widgetEvent,
        .app = nullVoid(),
    };
}

fn makePanel(id: u16, dock: std_ui.Dock, want_w: i32, want_h: i32, flags: u32) std_ui.Widget {
    return std_ui.Widget{
        .id = id,
        .parent = 0,
        .kind = .panel,
        .dock = dock,
        .want_w = want_w,
        .want_h = want_h,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = flags,
        .text = "x",
        .edit_buf = g_edit[0..],
        .edit_cap = 8,
        .items = &g_items,
        .on_event = widgetEvent,
        .app = nullVoid(),
    };
}

fn stateZero(s: std_ui.WidgetState) bool {
    return s.cursor == 0 and s.sel_anchor == 0 and s.gap_start == 0 and
        s.gap_end == 0 and s.text_len == 0 and s.top_index == 0 and
        s.scroll_y == 0 and s.scroll_x == 0 and s.sel_index == 0 and
        s.drag_kind == 0 and s.drag_origin == 0 and s.drag_accum == 0 and
        s.drag_last_ms == 0 and s.last_click_ms == 0 and s.last_click_x == 0 and
        s.last_click_y == 0 and s.last_click_button == 0 and
        !s.hover and !s.focused and !s.pressed;
}

fn cellZero(c: std_ui.Cell) bool {
    return c.ch == 0 and c.fg == 0 and c.bg == 0 and c.attr == 0;
}

fn bytesEq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

pub fn main() void {
    if (@sizeOf(std_ui.Cell) != 4) @panic("Cell size");
    if (@sizeOf(std_ui.WidgetState) > 72) @panic("WidgetState size");
    if (@sizeOf(std_ui.ThemeToken) != 1) @panic("ThemeToken size");

    if (@enumToInt(std_ui.ThemeToken.surface) != 0) @panic("token surface");
    if (@enumToInt(std_ui.ThemeToken.panel) != 1) @panic("token panel");
    if (@enumToInt(std_ui.ThemeToken.text) != 2) @panic("token text");
    if (@enumToInt(std_ui.ThemeToken.muted) != 3) @panic("token muted");
    if (@enumToInt(std_ui.ThemeToken.field) != 4) @panic("token field");
    if (@enumToInt(std_ui.ThemeToken.ok) != 5) @panic("token ok");
    if (@enumToInt(std_ui.ThemeToken.warn) != 6) @panic("token warn");
    if (@enumToInt(std_ui.ThemeToken.status) != 7) @panic("token status");
    if (@enumToInt(std_ui.ThemeToken.alt) != 8) @panic("token alt");
    if (@enumToInt(std_ui.ThemeToken.link) != 9) @panic("token link");
    if (@enumToInt(std_ui.ThemeToken.accent2) != 10) @panic("token accent2");
    if (@enumToInt(std_ui.ThemeToken.accent3) != 11) @panic("token accent3");
    if (@enumToInt(std_ui.ThemeToken.accent4) != 12) @panic("token accent4");
    if (@enumToInt(std_ui.ThemeToken.select) != 13) @panic("token select");
    if (@enumToInt(std_ui.ThemeToken.attention) != 14) @panic("token attention");
    if (@enumToInt(std_ui.ThemeToken.bright) != 15) @panic("token bright");
    if (@enumToInt(std_ui.ThemeToken.bright) + 1 != 16) @panic("token count");

    if (@enumToInt(std_ui.WidgetKind.panel) != 0) @panic("kind panel");
    if (@enumToInt(std_ui.WidgetKind.splitter) != 8) @panic("kind splitter");
    if (@enumToInt(std_ui.Dock.none) != 0) @panic("dock none");
    if (@enumToInt(std_ui.Dock.fill) != 5) @panic("dock fill");
    if (@enumToInt(std_ui.UiEventKind.key) != 0) @panic("event key");
    if (@enumToInt(std_ui.UiEventKind.timer) != 11) @panic("event timer");

    g_items.ctx = nullVoid();
    g_items.count = itemsCount;
    g_items.render = itemsRender;

    const bk = std_ui.UiBackend{
        .ctx = @ptrCast(*void, &g_ctx),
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

    var cw: u32 = 0;
    var ch: u32 = 0;
    bk.metrics(bk.ctx, &cw, &ch);
    ck(cw == 8 and ch == 16);
    ck(bk.begin(bk.ctx));
    bk.rect(bk.ctx, 1, 2, 3, 4, 5, 6);
    var one: [1]std_ui.Cell = undefined;
    one[0] = std_ui.Cell{ .ch = 65, .fg = 2, .bg = 1, .attr = 0 };
    bk.draw(bk.ctx, 0, 0, one[0..]);
    ck(bk.scroll(bk.ctx, 0, 0, 1, 1, 1));
    ck(bk.end(bk.ctx));
    ck(bk.clip_set(bk.ctx, "clip"));
    const clip = bk.clip_get(bk.ctx, &g_arena);
    if (clip) |_| @panic("clip_get stub");
    ck(bk.title(bk.ctx, "title"));
    ck(g_metrics == 1 and g_begin == 1 and g_rect == 1 and g_draw == 1);
    ck(g_scroll == 1 and g_end == 1 and g_clip_set == 1 and g_clip_get == 1);
    ck(g_title == 1);

    var i: usize = 0;
    while (i < 65) : (i += 1) {
        g_widgets[i] = makeWidget(@intCast(u16, i), 0);
    }

    g_ui.dirty_all = true;
    g_ui.front[0] = std_ui.Cell{ .ch = 65, .fg = 2, .bg = 1, .attr = 0 };
    g_ui.back[0] = std_ui.Cell{ .ch = 66, .fg = 3, .bg = 4, .attr = 0 };
    g_ui.states[0].cursor = 9;
    g_ui.widget_count = 9;
    g_ui.focus = 7;
    g_ui.scroll_x = 7;
    g_ui.scroll_y = 8;
    g_ui.scroll_w = 9;
    g_ui.scroll_h = 10;
    g_ui.scroll_dy = 11;
    g_ui.now_ms = 123;
    g_ui.last_activity_ms = 456;
    g_ui.modal_count = 2;
    g_ui.modals[0] = 3;
    g_ui.modals[1] = 4;

    std_ui.uiInit(&g_ui, bk, &g_arena, g_widgets[0..3]);
    ck(g_ui.widget_count == 3);
    ck(g_ui.widgets[0].id == 0 and g_ui.widgets[2].id == 2);
    ck(g_ui.focus == 0);
    ck(g_ui.cols == 100 and g_ui.rows == 40);
    ck(!g_ui.dirty_all);
    ck(g_ui.scroll_x == 0 and g_ui.scroll_y == 0 and g_ui.scroll_w == 0);
    ck(g_ui.scroll_h == 0 and g_ui.scroll_dy == 0);
    ck(g_ui.now_ms == 0 and g_ui.last_activity_ms == 0);
    ck(g_ui.modal_count == 0 and g_ui.modals[0] == 0 and g_ui.modals[1] == 0);
    i = 0;
    while (i < std_ui.MAX_WIDGETS) : (i += 1) {
        ck(stateZero(g_ui.states[i]));
    }
    i = 0;
    while (i < std_ui.MAX_CELLS) : (i += 1) {
        ck(cellZero(g_ui.front[i]));
        ck(cellZero(g_ui.back[i]));
    }

    std_ui.uiInit(&g_ui, bk, &g_arena, g_widgets[0..64]);
    ck(g_ui.widget_count == 64);
    ck(!std_ui.uiAdd(&g_ui, g_widgets[64]));
    ck(g_ui.widget_count == 64);

    std_ui.uiInit(&g_ui, bk, &g_arena, g_widgets[0..0]);
    ck(!std_ui.uiAdd(&g_ui, makeWidget(0, 32)));
    ck(g_ui.widget_count == 0);
    ck(std_ui.uiAdd(&g_ui, makeWidget(0, 1)));
    ck(std_ui.uiAdd(&g_ui, makeWidget(1, 2)));
    ck(std_ui.uiAdd(&g_ui, makeWidget(2, 4)));
    ck(std_ui.uiAdd(&g_ui, makeWidget(3, 8)));
    ck(std_ui.uiAdd(&g_ui, makeWidget(4, 16)));
    ck(std_ui.uiAdd(&g_ui, makeWidget(5, 31)));
    ck(g_ui.widget_count == 6);

    g_ui.dirty_all = true;
    std_ui.uiResetDirty(&g_ui);
    ck(!g_ui.dirty_all);

    g_ui.cols = 3;
    g_ui.rows = 2;
    g_ui.front[0].ch = 'a';
    g_ui.front[1].ch = 'b';
    g_ui.front[2].ch = ' ';
    g_ui.front[3].ch = 'c';
    g_ui.front[4].ch = 'd';
    g_ui.front[5].ch = 'e';
    var dump_buf: [16]u8 = undefined;
    const dump_n = std_ui.uiDumpCells(&g_ui, dump_buf[0..]);
    ck(dump_n == 7);
    ck(bytesEq(dump_buf[0..dump_n], "ab\ncde\n"));

    // --- Task 2: layout, hit-test, tree dump, token dump, resize ---
    var tree_n: usize = 0;
    var tok_n: usize = 0;
    var tree_buf: [256]u8 = undefined;
    var tok_buf: [32]u8 = undefined;

    var panels: [4]std_ui.Widget = undefined;
    panels[0] = makePanel(0, .top, 0, 3, 0);
    panels[1] = makePanel(1, .left, 20, 0, 0);
    panels[2] = makePanel(2, .fill, 0, 0, 0);
    panels[3] = makePanel(3, .left, 10, 0, 4);
    std_ui.uiInit(&g_ui, bk, &g_arena, panels[0..4]);
    std_ui.uiLayout(&g_ui);
    ck(g_ui.widgets[0].x == 0 and g_ui.widgets[0].y == 0);
    ck(g_ui.widgets[0].w == 100 and g_ui.widgets[0].h == 3);
    ck(g_ui.widgets[1].x == 0 and g_ui.widgets[1].y == 3);
    ck(g_ui.widgets[1].w == 20 and g_ui.widgets[1].h == 37);
    ck(g_ui.widgets[2].x == 20 and g_ui.widgets[2].y == 3);
    ck(g_ui.widgets[2].w == 80 and g_ui.widgets[2].h == 37);
    ck(g_ui.widgets[3].x == 0 and g_ui.widgets[3].y == 0);
    ck(g_ui.widgets[3].w == 0 and g_ui.widgets[3].h == 0);

    const h0 = std_ui.uiHitTest(&g_ui, 50, 1);
    if (h0) |v| ck(v == 0) else @panic("hit top");
    const h1 = std_ui.uiHitTest(&g_ui, 10, 20);
    if (h1) |v| ck(v == 1) else @panic("hit left");
    const h2 = std_ui.uiHitTest(&g_ui, 50, 20);
    if (h2) |v| ck(v == 2) else @panic("hit fill");
    ck(std_ui.uiHitTest(&g_ui, 200, 200) == null);
    const hhid = std_ui.uiHitTest(&g_ui, 5, 20);
    if (hhid) |v| ck(v == 1) else @panic("hidden excluded");

    tree_n = std_ui.uiDumpTree(&g_ui, tree_buf[0..]);
    ck(tree_n == 135);
    ck(bytesEq(tree_buf[0..34], "id=0 kind=panel x=0 y=0 w=100 h=3\n"));
    ck(bytesEq(tree_buf[34..68], "id=1 kind=panel x=0 y=3 w=20 h=37\n"));
    ck(bytesEq(tree_buf[68..103], "id=2 kind=panel x=20 y=3 w=80 h=37\n"));
    ck(bytesEq(tree_buf[103..135], "id=3 kind=panel x=0 y=0 w=0 h=0\n"));

    std_ui.uiResize(&g_ui, 200, 100);
    ck(g_ui.cols == 100 and g_ui.rows == 40);
    std_ui.uiResize(&g_ui, 40, 10);
    ck(g_ui.cols == 80 and g_ui.rows == 25);
    std_ui.uiResize(&g_ui, 90, 20);
    ck(g_ui.cols == 90 and g_ui.rows == 25);
    std_ui.uiResize(&g_ui, 70, 35);
    ck(g_ui.cols == 80 and g_ui.rows == 35);

    std_ui.uiResize(&g_ui, 80, 30);
    std_ui.uiLayout(&g_ui);
    ck(g_ui.widgets[0].w == 80 and g_ui.widgets[0].h == 3);
    ck(g_ui.widgets[1].y == 3 and g_ui.widgets[1].w == 20 and g_ui.widgets[1].h == 27);
    ck(g_ui.widgets[2].x == 20 and g_ui.widgets[2].w == 60 and g_ui.widgets[2].h == 27);

    std_ui.uiResize(&g_ui, 80, 25);
    std_ui.uiLayout(&g_ui);
    ck(g_ui.widgets[1].h == 22 and g_ui.widgets[2].h == 22);

    std_ui.uiResize(&g_ui, 80, 26);
    std_ui.uiLayout(&g_ui);
    ck(g_ui.widgets[1].h == 23 and g_ui.widgets[2].h == 23);

    std_ui.uiResize(&g_ui, 80, 27);
    std_ui.uiLayout(&g_ui);
    ck(g_ui.widgets[1].h == 24 and g_ui.widgets[2].h == 24);

    std_ui.uiResize(&g_ui, 80, 29);
    std_ui.uiLayout(&g_ui);
    ck(g_ui.widgets[1].h == 26 and g_ui.widgets[2].h == 26);

    var stubs: [2]std_ui.Widget = undefined;
    stubs[0] = makePanel(0, .top, 0, 1, 0);
    stubs[1] = makePanel(1, .fill, 0, 0, 0);
    std_ui.uiInit(&g_ui, bk, &g_arena, stubs[0..2]);
    std_ui.uiLayout(&g_ui);
    ck(g_ui.widgets[0].w == 0 and g_ui.widgets[0].h == 0);
    ck(g_ui.widgets[1].x == 0 and g_ui.widgets[1].y == 0);
    ck(g_ui.widgets[1].w == 100 and g_ui.widgets[1].h == 40);
    const hs = std_ui.uiHitTest(&g_ui, 50, 20);
    if (hs) |v| ck(v == 1) else @panic("stub fill hit");

    var stubs2: [2]std_ui.Widget = undefined;
    stubs2[0] = makePanel(0, .left, 10, 0, 0);
    stubs2[1] = makePanel(1, .fill, 0, 0, 0);
    std_ui.uiInit(&g_ui, bk, &g_arena, stubs2[0..2]);
    std_ui.uiLayout(&g_ui);
    ck(g_ui.widgets[0].w == 0 and g_ui.widgets[0].h == 0);
    ck(g_ui.widgets[1].x == 0 and g_ui.widgets[1].w == 100 and g_ui.widgets[1].h == 40);

    std_ui.uiInit(&g_ui, bk, &g_arena, panels[0..0]);
    g_ui.cols = 3;
    g_ui.rows = 2;
    g_ui.front[0] = std_ui.Cell{ .ch = 0, .fg = 2, .bg = 1, .attr = 0 };
    g_ui.front[1] = std_ui.Cell{ .ch = 0, .fg = 0, .bg = 0, .attr = 0 };
    g_ui.front[2] = std_ui.Cell{ .ch = 0, .fg = 0, .bg = 0, .attr = 0 };
    g_ui.front[3] = std_ui.Cell{ .ch = 0, .fg = 5, .bg = 0, .attr = 0 };
    g_ui.front[4] = std_ui.Cell{ .ch = 0, .fg = 0, .bg = 0, .attr = 0 };
    g_ui.front[5] = std_ui.Cell{ .ch = 0, .fg = 0, .bg = 0, .attr = 0 };
    tok_n = std_ui.uiDumpTokens(&g_ui, tok_buf[0..]);
    ck(tok_n == 6);
    ck(bytesEq(tok_buf[0..tok_n], "21\n50\n"));

    // --- Task 3: dirty diff, frame skip, and scroll ---
    var t_skip: u32 = 0;
    var t_one: u32 = 0;
    var t_theme: u32 = 0;
    var t_resize: u32 = 0;
    var t_scroll_calls: u32 = 0;
    var t_exposed: u32 = 0;
    var t_fail: u32 = 0;
    var t_reset: u32 = 0;
    var t_shift: u32 = 0;

    std_ui.uiInit(&g_ui, bk, &g_arena, panels[0..0]);
    g_scroll_ok = true;
    resetCounters();
    ck(!std_ui.uiDraw(&g_ui, 1));
    t_skip = g_begin + g_end + g_draw;
    ck(g_begin == 0 and g_end == 0 and g_draw == 0);
    ck(g_scroll == 0);
    ck(g_ui.now_ms == 1);

    g_ui.back[5] = std_ui.Cell{ .ch = 'X', .fg = 2, .bg = 1, .attr = 0 };
    resetCounters();
    ck(std_ui.uiDraw(&g_ui, 2));
    t_one = g_draw;
    ck(g_draw == 1 and g_draw_cells == 1);
    ck(g_begin == 1 and g_end == 1);
    ck(g_ui.front[5].ch == 'X');
    resetCounters();
    ck(!std_ui.uiDraw(&g_ui, 3));
    ck(g_begin == 0 and g_end == 0 and g_draw == 0);

    std_ui.uiInit(&g_ui, bk, &g_arena, panels[0..0]);
    std_ui.uiThemeChanged(&g_ui);
    ck(g_ui.dirty_all);
    resetCounters();
    ck(std_ui.uiDraw(&g_ui, 4));
    t_theme = g_draw_cells;
    ck(g_draw_cells == 4000);
    ck(!g_ui.dirty_all);
    ck(g_begin == 1 and g_end == 1);

    std_ui.uiResize(&g_ui, 80, 25);
    ck(g_ui.cols == 80 and g_ui.rows == 25);
    ck(g_ui.dirty_all);
    resetCounters();
    ck(std_ui.uiDraw(&g_ui, 5));
    t_resize = g_draw_cells;
    ck(g_draw_cells == 2000);
    ck(!g_ui.dirty_all);

    std_ui.uiThemeChanged(&g_ui);
    ck(g_ui.dirty_all);
    std_ui.uiResetDirty(&g_ui);
    ck(!g_ui.dirty_all);
    resetCounters();
    ck(!std_ui.uiDraw(&g_ui, 6));
    t_reset = g_begin + g_end + g_draw;
    ck(g_begin == 0 and g_end == 0 and g_draw == 0);

    std_ui.uiInit(&g_ui, bk, &g_arena, panels[0..0]);
    var yy: usize = 0;
    while (yy < 4) : (yy += 1) {
        var xx: usize = 0;
        while (xx < 4) : (xx += 1) {
            const v: u8 = @intCast(u8, 1 + yy * 4 + xx);
            const c = std_ui.Cell{ .ch = v, .fg = 2, .bg = 1, .attr = 0 };
            g_ui.front[yy * 100 + xx] = c;
            g_ui.back[yy * 100 + xx] = c;
        }
    }
    g_scroll_ok = true;
    resetCounters();
    std_ui.uiSetScroll(&g_ui, 0, 0, 4, 4, 1);
    ck(std_ui.uiDraw(&g_ui, 7));
    t_scroll_calls = g_scroll;
    t_exposed = g_draw_cells;
    ck(g_scroll == 1);
    ck(g_draw_cells == 4);
    ck(g_ui.front[0].ch == 0);
    ck(g_ui.front[100].ch == 1);
    ck(g_ui.front[200].ch == 5);
    ck(g_ui.front[300].ch == 9);
    ck(g_ui.front[400].ch == 0);
    if (g_ui.front[100].ch == 1 and g_ui.front[200].ch == 5 and
        g_ui.front[300].ch == 9) t_shift = 1;
    ck(g_ui.scroll_w == 0 and g_ui.scroll_h == 0 and g_ui.scroll_dy == 0);
    resetCounters();
    ck(!std_ui.uiDraw(&g_ui, 8));
    ck(g_scroll == 0 and g_draw == 0);

    std_ui.uiInit(&g_ui, bk, &g_arena, panels[0..0]);
    yy = 0;
    while (yy < 4) : (yy += 1) {
        var xx: usize = 0;
        while (xx < 4) : (xx += 1) {
            const v: u8 = @intCast(u8, 1 + yy * 4 + xx);
            const c = std_ui.Cell{ .ch = v, .fg = 2, .bg = 1, .attr = 0 };
            g_ui.front[yy * 100 + xx] = c;
            g_ui.back[yy * 100 + xx] = c;
        }
    }
    g_scroll_ok = false;
    resetCounters();
    std_ui.uiSetScroll(&g_ui, 0, 0, 4, 4, 1);
    ck(std_ui.uiDraw(&g_ui, 9));
    t_fail = g_draw_cells;
    ck(g_scroll == 1 and g_draw_cells == 16);
    ck(g_ui.front[0].ch == 1 and g_ui.front[100].ch == 5);
    ck(g_ui.front[400].ch == 0);
    g_scroll_ok = true;

    std.io.print("ui cell=");
    std.io.printInt(@intCast(i32, @sizeOf(std_ui.Cell)));
    std.io.print(" ws=");
    std.io.printInt(@intCast(i32, @sizeOf(std_ui.WidgetState)));
    std.io.print(" tokens=16 flags=31 copy=64 full=0 dump=");
    std.io.printInt(@intCast(i32, dump_n));
    std.io.print("\n");
    std.io.print("ui2 layout=3 hit=2 tree=");
    std.io.printInt(@intCast(i32, tree_n));
    std.io.print(" tok=");
    std.io.printInt(@intCast(i32, tok_n));
    std.io.print(" resize=80x25 stub=2\n");
    std.io.print("ui3 skip=");
    std.io.printInt(@intCast(i32, t_skip));
    std.io.print(" one=");
    std.io.printInt(@intCast(i32, t_one));
    std.io.print(" theme=");
    std.io.printInt(@intCast(i32, t_theme));
    std.io.print(" resize=");
    std.io.printInt(@intCast(i32, t_resize));
    std.io.print(" scroll=");
    std.io.printInt(@intCast(i32, t_scroll_calls));
    std.io.print(" exposed=");
    std.io.printInt(@intCast(i32, t_exposed));
    std.io.print(" fail=");
    std.io.printInt(@intCast(i32, t_fail));
    std.io.print(" reset=");
    std.io.printInt(@intCast(i32, t_reset));
    std.io.print(" shift=");
    std.io.printInt(@intCast(i32, t_shift));
    std.io.print("\n");
}
