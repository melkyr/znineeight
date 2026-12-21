// stdlib_ui_xmod — P5-M4D std_ui contract fixture (Tasks 1-4).
//
// Pins the std_ui surface: Cell/ThemeToken/WidgetKind/Dock/Widget/WidgetState/
// UiEventKind/UiEvent/UiBackend/ItemSource/Ui, the 16-token table, flag bits,
// the UiBackend literal, the fixed 64-widget table, uiInit/uiAdd, dock layout,
// hit-testing, tree/token dumps, resize clamp, the front/back dirty diff and
// scroll, and Task 4 widgets/input/focus/modality/caret/replay. All state is
// fixed; the fixture never allocates after uiInit.
//
// GREEN contract: deterministic byte-exact stdout below, RUNRC=0. Every
// observation is @panic-guarded, so a contract drift aborts the fixture.
const std = @import("std");
const std_arena = @import("std_arena.zig");
const std_cell = @import("std_cell.zig");
const std_present = @import("std_present.zig");
const std_ui = @import("std_ui.zig");

const RectRec = struct { x: i32, y: i32, w: i32, h: i32, fg: u8, bg: u8 };

var g_ctx: u32 = 0;
var g_arena_buf: [128]u8 = undefined;
var g_arena = std.arena.init(g_arena_buf[0..]);
var g_edit: [8]u8 = undefined;
var g_items: std_ui.ItemSource = undefined;
var g_ui: std_ui.Ui = undefined;
var g_ui2: std_ui.Ui = undefined;
var g_widgets: [65]std_ui.Widget = undefined;
var g_edit_a: [16]u8 = undefined;
var g_edit_b: [16]u8 = undefined;
var g_edit_big: [1032]u8 = undefined;
var g_list_items: std_ui.ItemSource = undefined;
var g_ev_count: u32 = 0;
var g_ev_kind: u8 = 0;
var g_ev_code: u16 = 0;
var g_ev_cmd: u16 = 0;
var g_ev_clicks: u8 = 0;
var g_ev_target: u16 = 0;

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
var g_rect_n: u32 = 0;
var g_rect_rec: [16]RectRec = undefined;
var g_clip: [1024]u8 = undefined;
var g_clip_len: u32 = 0;

var g_sink_scroll: u32 = 0;
var g_sink_present: u32 = 0;
var g_sink_run_count: u32 = 0;
var g_sink_run_cells: u32 = 0;
var g_sink_rect_count: u32 = 0;
var g_sink_last_dy: i32 = 0;
var g_sink_diff_ok: bool = true;
var g_sink_scroll_ok: bool = true;
var g_sink_present_ok: bool = true;
var g_sink_pre_front: u8 = 0;
var g_sink_pre_back: u8 = 0;

fn resetSink() void {
    g_sink_scroll = 0;
    g_sink_present = 0;
    g_sink_run_count = 0;
    g_sink_run_cells = 0;
    g_sink_rect_count = 0;
    g_sink_last_dy = 0;
    g_sink_diff_ok = true;
    g_sink_scroll_ok = true;
    g_sink_present_ok = true;
    g_sink_pre_front = 0;
    g_sink_pre_back = 0;
}

fn sinkRun(ctx: *void, run: *const std_cell.Run) bool {
    _ = ctx;
    g_sink_run_count += 1;
    g_sink_run_cells += @intCast(u32, run.len);
    return true;
}

fn sinkRect(ctx: *void, rect: *const std_cell.Rect) bool {
    _ = ctx;
    _ = rect;
    g_sink_rect_count += 1;
    return true;
}

fn memScroll(ctx: *void, surface: *std_cell.Surface, x: i32, y: i32, w: i32, h: i32, dy: i32) bool {
    _ = ctx;
    g_sink_scroll += 1;
    g_sink_last_dy = dy;
    if (!g_sink_scroll_ok) {
        std_cell.surfaceInvalidate(surface, x, y, w, h);
        return false;
    }
    return std_cell.surfaceScroll(surface, x, y, w, h, dy, 0);
}

fn memPresent(ctx: *void, surface: *std_cell.Surface) bool {
    _ = ctx;
    g_sink_present += 1;
    g_sink_pre_front = surface.front[5].ch;
    g_sink_pre_back = surface.back[5].ch;
    const diff_sink = std_cell.DiffSink{
        .ctx = nullVoid(),
        .run_fn = sinkRun,
        .rect_fn = sinkRect,
    };
    g_sink_diff_ok = std_cell.surfaceDiffEmit(surface, &diff_sink);
    return g_sink_present_ok;
}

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
    g_rect_n = 0;
}

fn rectSeen(x: i32, y: i32, w: i32, h: i32, fg: u8, bg: u8) bool {
    var i: usize = 0;
    while (i < @intCast(usize, g_rect_n)) : (i += 1) {
        const r = g_rect_rec[i];
        if (r.x == x and r.y == y and r.w == w and r.h == h and r.fg == fg and r.bg == bg) return true;
    }
    return false;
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
    if (g_rect_n < 16) {
        g_rect_rec[@intCast(usize, g_rect_n)] = RectRec{
            .x = x,
            .y = y,
            .w = w,
            .h = h,
            .fg = fg,
            .bg = bg,
        };
        g_rect_n += 1;
    }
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
    var n: usize = 0;
    while (n < text.len and n < g_clip.len) : (n += 1) {
        g_clip[n] = text[n];
    }
    g_clip_len = @intCast(u32, n);
    g_clip_set += 1;
    return true;
}

fn beClipGet(ctx: *void, arena: *std_arena.Arena) ?[]u8 {
    _ = ctx;
    _ = arena;
    g_clip_get += 1;
    return g_clip[0..@intCast(usize, g_clip_len)];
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

fn recordEvent(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    g_ev_count += 1;
    g_ev_kind = @enumToInt(ev.kind);
    g_ev_code = ev.code;
    g_ev_cmd = ev.cmd;
    g_ev_clicks = ev.clicks;
    g_ev_target = id;
    return true;
}

fn listCount(ctx: *void) u32 {
    _ = ctx;
    return 10;
}

fn listShort(ctx: *void) u32 {
    _ = ctx;
    return 4;
}

fn listRender(ctx: *void, start: u32, out: []std_ui.Cell) u32 {
    _ = ctx;
    var i: usize = 0;
    while (i < out.len) : (i += 1) {
        out[i] = std_ui.Cell{ .ch = @intCast(u8, 'A' + (start % 26)), .fg = 2, .bg = 1, .attr = 0 };
    }
    return 1;
}

fn widgetOf(id: u16, kind: std_ui.WidgetKind, x: i32, y: i32, w: i32, h: i32, flags: u32) std_ui.Widget {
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
        .edit_buf = g_edit_a[0..],
        .edit_cap = 16,
        .items = &g_list_items,
        .on_event = recordEvent,
        .app = nullVoid(),
    };
}

fn editText(w: *const std_ui.Widget, s: *const std_ui.WidgetState, out: []u8) usize {
    var p: usize = 0;
    var i: i32 = 0;
    while (i < s.gap_start) : (i += 1) {
        if (p < out.len) {
            out[p] = w.edit_buf[@intCast(usize, i)];
            p += 1;
        }
    }
    i = s.gap_start;
    while (i < s.text_len) : (i += 1) {
        const off: i32 = s.gap_end + (i - s.gap_start);
        if (p < out.len) {
            out[p] = w.edit_buf[@intCast(usize, off)];
            p += 1;
        }
    }
    return p;
}

fn editIs(w: *const std_ui.Widget, s: *const std_ui.WidgetState, want: []const u8) bool {
    var buf: [32]u8 = undefined;
    const n = editText(w, s, buf[0..]);
    return bytesEq(buf[0..n], want);
}

fn evMake(kind: std_ui.UiEventKind, now: u32) std_ui.UiEvent {
    return std_ui.UiEvent{
        .kind = kind,
        .target = 0,
        .ch = 0,
        .code = 0,
        .mods = 0,
        .x = 0,
        .y = 0,
        .button = 0,
        .clicks = 0,
        .wheel = 0,
        .cols = 0,
        .rows = 0,
        .cmd = 0,
        .now_ms = now,
    };
}

fn keyEv(code: u16, mods: u8, now: u32) std_ui.UiEvent {
    var e = evMake(.key, now);
    e.code = code;
    e.mods = mods;
    return e;
}

fn charEv(ch: u8, mods: u8, now: u32) std_ui.UiEvent {
    var e = evMake(.char, now);
    e.ch = ch;
    e.mods = mods;
    return e;
}

fn mouseEv(kind: std_ui.UiEventKind, x: i32, y: i32, button: u8, now: u32) std_ui.UiEvent {
    var e = evMake(kind, now);
    e.x = x;
    e.y = y;
    e.button = button;
    return e;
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
    if (clip) |got| {
        ck(bytesEq(got, "clip"));
    } else {
        @panic("clip_get stub");
    }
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
    while (i < std_ui.UI_MAX_CELLS) : (i += 1) {
        ck(cellZero(g_ui.front[i]));
        ck(cellZero(g_ui.back[i]));
    }

    std_ui.uiInit(&g_ui, bk, &g_arena, g_widgets[0..64]);
    ck(g_ui.widget_count == 64);
    ck(!std_ui.uiAdd(&g_ui, g_widgets[64]));
    ck(g_ui.widget_count == 64);

    std_ui.uiInit(&g_ui, bk, &g_arena, g_widgets[0..0]);
    ck(!std_ui.uiAdd(&g_ui, makeWidget(0, 32)));
    ck(!std_ui.uiAdd(&g_ui, makeWidget(0, 33)));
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
    ck(g_ui.widgets[0].x == 0 and g_ui.widgets[0].y == 0);
    ck(g_ui.widgets[0].w == 100 and g_ui.widgets[0].h == 1);
    ck(g_ui.widgets[1].x == 0 and g_ui.widgets[1].y == 0);
    ck(g_ui.widgets[1].w == 100 and g_ui.widgets[1].h == 40);
    const hs = std_ui.uiHitTest(&g_ui, 50, 20);
    if (hs) |v| ck(v == 1) else @panic("stub fill hit");
    const hs0 = std_ui.uiHitTest(&g_ui, 50, 0);
    if (hs0) |v| ck(v == 1) else @panic("stub row excluded");

    var stubs2: [2]std_ui.Widget = undefined;
    stubs2[0] = makePanel(0, .left, 10, 0, 0);
    stubs2[1] = makePanel(1, .fill, 0, 0, 0);
    std_ui.uiInit(&g_ui, bk, &g_arena, stubs2[0..2]);
    std_ui.uiLayout(&g_ui);
    ck(g_ui.widgets[0].x == 0 and g_ui.widgets[0].y == 0);
    ck(g_ui.widgets[0].w == 100 and g_ui.widgets[0].h == 1);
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
    ck(g_ui.front[5].ch == 'X' and g_ui.back[5].ch == 'X');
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
    ck(g_ui.back[0].ch == 0 and g_ui.back[100].ch == 1);
    ck(g_ui.back[200].ch == 5 and g_ui.back[300].ch == 9);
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

    // --- Task 4: widgets, focus, modal, input, caret, replay, double-shift ---
    g_list_items.ctx = nullVoid();
    g_list_items.count = listCount;
    g_list_items.render = listRender;

    var t4_edit: u32 = 0;
    var t4_modal: u32 = 0;
    var t4_wheel: u32 = 0;
    var t4_dbl: u32 = 0;
    var t4_drag: u32 = 0;
    var t4_caret: u32 = 0;
    var t4_mods: u32 = 0;
    var t4_replay: u32 = 0;
    var t4_shift: u32 = 0;
    var e: std_ui.UiEvent = undefined;

    // A. widget token pairs, display folding, hidden/disabled, focus, caret.
    var scene: [7]std_ui.Widget = undefined;
    scene[0] = widgetOf(0, .panel, 0, 0, 10, 1, 0);
    scene[1] = widgetOf(1, .label, 1, 1, 4, 1, 0);
    scene[1].text = "A\xC3\xA9";
    scene[2] = widgetOf(2, .button, 1, 2, 6, 1, 1);
    scene[2].text = "Btn";
    scene[3] = widgetOf(3, .edit, 12, 1, 8, 1, 1);
    g_edit_a[0] = 'a';
    g_edit_a[1] = 'b';
    g_edit_a[2] = 0;
    scene[3].edit_buf = g_edit_a[0..];
    scene[3].edit_cap = 8;
    scene[4] = widgetOf(4, .button, 12, 3, 6, 1, 1 | 16);
    scene[4].text = "Off";
    scene[5] = widgetOf(5, .label, 20, 1, 4, 1, 4);
    scene[5].text = "Hid";
    scene[6] = widgetOf(6, .label, 1, 0, 4, 1, 0);
    scene[6].text = "B\xCC\x81C";
    std_ui.uiInit(&g_ui, bk, &g_arena, scene[0..7]);
    g_ui.unmapped = 0;
    ck(std_ui.uiDraw(&g_ui, 1000));
    ck(g_ui.front[0].ch == ' ' and g_ui.front[0].fg == 2 and g_ui.front[0].bg == 1);
    ck(g_ui.front[1 * 100 + 1].ch == 'A' and g_ui.front[1 * 100 + 1].fg == 2);
    ck(g_ui.front[1 * 100 + 2].ch == '?');
    ck(g_ui.unmapped == 1);
    ck(g_ui.front[1].ch == 'B' and g_ui.front[2].ch == 'C' and g_ui.front[3].ch == ' ');
    ck(g_ui.front[2 * 100 + 2].ch == 'B');
    ck(g_ui.front[3 * 100 + 13].ch == 'O' and g_ui.front[3 * 100 + 13].fg == 3);
    ck(g_ui.front[3 * 100 + 13].bg == 1);
    ck(g_ui.front[1 * 100 + 12].ch == 'a' and g_ui.front[1 * 100 + 12].bg == 4);
    ck(g_ui.front[1 * 100 + 20].ch == ' ');
    ck(std_ui.uiHitTest(&g_ui, 21, 1) == null);
    e = mouseEv(.mouse_down, 2, 2, 1, 1100);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.focus == 2);
    e = mouseEv(.mouse_up, 2, 2, 1, 1105);
    _ = std_ui.uiHandle(&g_ui, &e);
    _ = std_ui.uiDraw(&g_ui, 1110);
    ck(g_ui.front[2 * 100 + 2].bg == 13);
    const ev_before = g_ev_count;
    e = mouseEv(.mouse_down, 13, 3, 1, 1150);
    ck(!std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.focus == 2 and g_ev_count == ev_before);

    // B. edit insert/delete and gap movement.
    var es: [1]std_ui.Widget = undefined;
    es[0] = widgetOf(0, .edit, 0, 0, 10, 1, 1);
    g_edit_b[0] = 'a';
    g_edit_b[1] = 'b';
    g_edit_b[2] = 'c';
    g_edit_b[3] = 0;
    es[0].edit_buf = g_edit_b[0..];
    es[0].edit_cap = 12;
    std_ui.uiInit(&g_ui, bk, &g_arena, es[0..1]);
    ck(editIs(&g_ui.widgets[0], &g_ui.states[0], "abc"));
    ck(g_ui.states[0].cursor == 3 and g_ui.states[0].text_len == 3);
    e = mouseEv(.mouse_down, 0, 0, 1, 1000);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = keyEv(std_ui.KEY_END, 0, 1050);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = charEv('d', 0, 1100);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(editIs(&g_ui.widgets[0], &g_ui.states[0], "abcd"));
    ck(g_ui.states[0].cursor == 4);
    e = keyEv(std_ui.KEY_LEFT, 0, 1200);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.states[0].cursor == 3);
    e = keyEv(std_ui.KEY_BACKSPACE, 0, 1300);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(editIs(&g_ui.widgets[0], &g_ui.states[0], "abd"));
    ck(g_ui.states[0].cursor == 2);
    e = keyEv(std_ui.KEY_DELETE, 0, 1400);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(editIs(&g_ui.widgets[0], &g_ui.states[0], "ab"));
    ck(g_ui.states[0].cursor == 2);
    e = keyEv(std_ui.KEY_HOME, 0, 1500);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.states[0].cursor == 0 and g_ui.states[0].gap_start == 0);
    e = charEv('Z', 0, 1600);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(editIs(&g_ui.widgets[0], &g_ui.states[0], "Zab"));
    ck(g_ui.states[0].cursor == 1);
    e = keyEv(std_ui.KEY_END, 0, 1700);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.states[0].cursor == 3);
    e = keyEv(std_ui.KEY_BACKSPACE, 0, 1800);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(editIs(&g_ui.widgets[0], &g_ui.states[0], "Za"));
    ck(g_ui.states[0].cursor == 2);
    t4_edit = @intCast(u32, g_ui.states[0].text_len);

    // C. focus ring, disabled exclusion, mods mask.
    var fs: [6]std_ui.Widget = undefined;
    fs[0] = widgetOf(0, .label, 0, 0, 4, 1, 0);
    fs[1] = widgetOf(1, .button, 0, 1, 4, 1, 1);
    fs[2] = widgetOf(2, .button, 0, 2, 4, 1, 1 | 16);
    fs[3] = widgetOf(3, .button, 50, 0, 4, 1, 1 | 4);
    fs[4] = widgetOf(4, .button, 0, 3, 4, 1, 1);
    fs[5] = widgetOf(5, .edit, 0, 4, 4, 1, 1);
    fs[5].edit_buf = g_edit_b[0..];
    fs[5].edit_cap = 12;
    std_ui.uiInit(&g_ui, bk, &g_arena, fs[0..6]);
    e = keyEv(std_ui.KEY_TAB, 0, 1000);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.focus == 1);
    e = keyEv(std_ui.KEY_TAB, 0, 1010);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.focus == 4);
    e = keyEv(std_ui.KEY_TAB, 0, 1020);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.focus == 5);
    e = keyEv(std_ui.KEY_TAB, 0, 1030);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.focus == 1);
    e = keyEv(std_ui.KEY_TAB, std_ui.MOD_SHIFT, 1040);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.focus == 5);
    e = keyEv(std_ui.KEY_TAB, std_ui.MOD_CTRL, 1050);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.focus == 1);
    e = keyEv(std_ui.KEY_TAB, 128, 1060);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.focus == 4);
    e = keyEv(std_ui.KEY_TAB, std_ui.MOD_ALT | std_ui.MOD_META, 1070);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.focus == 5);
    t4_mods = 3;
    e = mouseEv(.mouse_down, 0, 3, 1, 1100);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.focus == 4);
    e = mouseEv(.mouse_down, 0, 2, 1, 1110);
    ck(!std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.focus == 4);
    ck(std_ui.uiHitTest(&g_ui, 51, 0) == null);

    // D. modal focus trap, Enter default, Esc cancel, background dim, depth 2.
    var ms: [8]std_ui.Widget = undefined;
    ms[0] = widgetOf(0, .label, 0, 0, 10, 1, 0);
    ms[0].text = "Bg";
    ms[1] = widgetOf(1, .panel, 10, 0, 1, 1, 0);
    ms[2] = widgetOf(2, .label, 11, 1, 8, 1, 0);
    ms[2].text = "Md";
    ms[2].parent = 1;
    ms[3] = widgetOf(3, .button, 11, 2, 6, 1, 1 | 8);
    ms[3].text = "OK";
    ms[3].parent = 1;
    ms[4] = widgetOf(4, .button, 11, 3, 6, 1, 1);
    ms[4].text = "No";
    ms[4].parent = 1;
    ms[5] = widgetOf(5, .button, 0, 2, 6, 1, 1);
    ms[5].text = "BgB";
    ms[6] = widgetOf(6, .panel, 20, 10, 1, 1, 0);
    ms[7] = widgetOf(7, .button, 21, 11, 6, 1, 1 | 8);
    ms[7].text = "OK2";
    ms[7].parent = 6;
    std_ui.uiInit(&g_ui, bk, &g_arena, ms[0..8]);
    g_ui.modal_count = 1;
    g_ui.modals[0] = 1;
    g_ui.modals[1] = 0;
    e = keyEv(std_ui.KEY_TAB, 0, 1000);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.focus == 3);
    ck(std_ui.uiDraw(&g_ui, 1000));
    ck(g_ui.front[0].fg == 3);
    ck(g_ui.front[1 * 100 + 11].fg == 2);
    ck(g_ui.front[2 * 100 + 1].fg == 3);
    g_ev_count = 0;
    g_ev_target = 0;
    g_ev_code = 0;
    e = keyEv(std_ui.KEY_ENTER, 0, 1100);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ev_target == 3 and g_ev_code == 13);
    e = keyEv(std_ui.KEY_ESC, 0, 1200);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.modal_count == 0);
    g_ui.modal_count = 1;
    g_ui.modals[0] = 1;
    g_ui.modals[1] = 0;
    e = mouseEv(.mouse_down, 11, 2, 1, 1300);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.focus == 3);
    e = keyEv(std_ui.KEY_TAB, 0, 1310);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.focus == 4);
    e = keyEv(std_ui.KEY_TAB, 0, 1320);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.focus == 3);
    e = keyEv(std_ui.KEY_TAB, std_ui.MOD_SHIFT, 1330);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.focus == 4);
    g_ui.modal_count = 2;
    g_ui.modals[0] = 1;
    g_ui.modals[1] = 6;
    e = mouseEv(.mouse_down, 21, 11, 1, 1400);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.focus == 7);
    g_ev_count = 0;
    g_ev_target = 0;
    g_ev_code = 0;
    e = keyEv(std_ui.KEY_ENTER, 0, 1410);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ev_target == 7 and g_ev_code == 13);
    e = keyEv(std_ui.KEY_ESC, 0, 1420);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.modal_count == 1 and g_ui.focus == 3);
    e = keyEv(std_ui.KEY_ESC, 0, 1430);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.modal_count == 0);
    t4_modal = @intCast(u32, g_ui.modal_count);

    // E. wheel routing: 3 lines per notch under the cursor.
    var ws: [2]std_ui.Widget = undefined;
    ws[0] = widgetOf(0, .list, 0, 0, 10, 4, 0);
    ws[1] = widgetOf(1, .list, 20, 0, 10, 4, 0);
    std_ui.uiInit(&g_ui, bk, &g_arena, ws[0..2]);
    e = evMake(.wheel, 1000);
    e.x = 2;
    e.y = 2;
    e.wheel = -1;
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.states[0].scroll_y == 3 and g_ui.states[0].top_index == 3);
    ck(g_ui.states[1].scroll_y == 0);
    e = evMake(.wheel, 1010);
    e.x = 2;
    e.y = 2;
    e.wheel = 1;
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.states[0].scroll_y == 0);
    g_ui.states[0].scroll_y = 5;
    g_ui.states[0].top_index = 5;
    e = evMake(.wheel, 1020);
    e.x = 2;
    e.y = 2;
    e.wheel = 1;
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.states[0].scroll_y == 2);
    t4_wheel = @intCast(u32, g_ui.states[0].scroll_y);

    // F. double-click synthesis at fixed timestamps (same cell/button, 400 ms).
    var ds: [1]std_ui.Widget = undefined;
    ds[0] = widgetOf(0, .button, 0, 0, 6, 1, 1);
    ds[0].text = "Hit";
    std_ui.uiInit(&g_ui, bk, &g_arena, ds[0..1]);
    g_ev_count = 0;
    g_ev_clicks = 0;
    e = mouseEv(.mouse_down, 2, 0, 1, 1000);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ev_clicks == 1);
    e = mouseEv(.mouse_down, 2, 0, 1, 1200);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ev_clicks == 2);
    e = mouseEv(.mouse_down, 2, 0, 1, 1700);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ev_clicks == 1);
    e = mouseEv(.mouse_down, 2, 0, 2, 1750);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ev_clicks == 1);
    t4_dbl = 2;

    // G. drag: end on mouse-up, elsewhere mouse-down, or 2 s idle.
    var gs: [2]std_ui.Widget = undefined;
    gs[0] = widgetOf(0, .splitter, 0, 0, 4, 4, 1);
    gs[1] = widgetOf(1, .splitter, 10, 0, 4, 4, 1);
    std_ui.uiInit(&g_ui, bk, &g_arena, gs[0..2]);
    e = mouseEv(.mouse_down, 1, 1, 1, 5000);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].drag_kind == 1);
    e = mouseEv(.mouse_up, 1, 2, 1, 5100);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].drag_kind == 0);
    e = mouseEv(.mouse_down, 1, 1, 1, 5200);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].drag_kind == 1);
    e = mouseEv(.mouse_down, 11, 1, 1, 5300);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].drag_kind == 0 and g_ui.states[1].drag_kind == 1);
    e = mouseEv(.mouse_up, 11, 1, 1, 5400);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[1].drag_kind == 0);
    e = mouseEv(.mouse_down, 1, 1, 1, 6000);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].drag_kind == 1);
    e = mouseEv(.mouse_move, 1, 1, 0, 8000);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].drag_kind == 0);
    e = mouseEv(.mouse_down, 1, 1, 1, 9000);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].drag_kind == 1);
    e = mouseEv(.mouse_move, 2, 2, 0, 10500);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].drag_kind == 1);
    e = mouseEv(.mouse_up, 2, 2, 1, 10600);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].drag_kind == 0);
    t4_drag = 3;

    // H. caret 3 s window, timer does not refresh activity, focus loss hides.
    var cs: [1]std_ui.Widget = undefined;
    cs[0] = widgetOf(0, .edit, 0, 0, 6, 1, 1);
    g_edit_b[0] = 'a';
    g_edit_b[1] = 'b';
    g_edit_b[2] = 0;
    cs[0].edit_buf = g_edit_b[0..];
    cs[0].edit_cap = 12;
    std_ui.uiInit(&g_ui, bk, &g_arena, cs[0..1]);
    e = mouseEv(.mouse_down, 0, 0, 1, 1000);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = keyEv(std_ui.KEY_END, 0, 1050);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = charEv('X', 0, 1100);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(editIs(&g_ui.widgets[0], &g_ui.states[0], "abX"));
    t4_caret = 0;
    _ = std_ui.uiDraw(&g_ui, 3999);
    ck(g_ui.front[3].bg == 13);
    t4_caret += 1;
    _ = std_ui.uiDraw(&g_ui, 4099);
    ck(g_ui.front[3].bg == 13);
    t4_caret += 1;
    _ = std_ui.uiDraw(&g_ui, 4100);
    ck(g_ui.front[3].bg == 4);
    e = evMake(.timer, 2000);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.now_ms == 2000);
    _ = std_ui.uiDraw(&g_ui, 2000);
    ck(g_ui.front[3].bg == 13);
    t4_caret += 1;
    e = evMake(.focus_out, 2001);
    e.target = 0;
    _ = std_ui.uiHandle(&g_ui, &e);
    _ = std_ui.uiDraw(&g_ui, 2001);
    ck(g_ui.front[3].bg == 4);

    // I. uiReplay equivalence with direct uiHandle.
    var rs: [2]std_ui.Widget = undefined;
    rs[0] = widgetOf(0, .edit, 0, 0, 8, 1, 1);
    g_edit_a[0] = 'a';
    g_edit_a[1] = 'b';
    g_edit_a[2] = 0;
    rs[0].edit_buf = g_edit_a[0..];
    rs[0].edit_cap = 12;
    rs[1] = widgetOf(1, .button, 0, 2, 6, 1, 1);
    rs[1].text = "Go";
    std_ui.uiInit(&g_ui, bk, &g_arena, rs[0..2]);
    std_ui.uiInit(&g_ui2, bk, &g_arena, rs[0..2]);
    var rev: [5]std_ui.UiEvent = undefined;
    rev[0] = mouseEv(.mouse_down, 0, 0, 1, 1000);
    rev[1] = charEv('x', 0, 1010);
    rev[2] = charEv('y', 0, 1020);
    rev[3] = keyEv(std_ui.KEY_LEFT, 0, 1030);
    rev[4] = keyEv(std_ui.KEY_BACKSPACE, 0, 1040);
    var ri: usize = 0;
    while (ri < rev.len) : (ri += 1) {
        _ = std_ui.uiHandle(&g_ui, &rev[ri]);
    }
    std_ui.uiReplay(&g_ui2, rev[0..]);
    t4_replay = 1;
    if (g_ui.focus != g_ui2.focus) t4_replay = 0;
    if (g_ui.modal_count != g_ui2.modal_count) t4_replay = 0;
    ri = 0;
    while (ri < 2) : (ri += 1) {
        if (g_ui.states[ri].cursor != g_ui2.states[ri].cursor) t4_replay = 0;
        if (g_ui.states[ri].sel_anchor != g_ui2.states[ri].sel_anchor) t4_replay = 0;
        if (g_ui.states[ri].gap_start != g_ui2.states[ri].gap_start) t4_replay = 0;
        if (g_ui.states[ri].gap_end != g_ui2.states[ri].gap_end) t4_replay = 0;
        if (g_ui.states[ri].text_len != g_ui2.states[ri].text_len) t4_replay = 0;
        if (g_ui.states[ri].top_index != g_ui2.states[ri].top_index) t4_replay = 0;
        if (g_ui.states[ri].scroll_y != g_ui2.states[ri].scroll_y) t4_replay = 0;
    }
    ck(t4_replay == 1);

    // J. non-pure-shift frame after a successful scroll must not double-shift.
    var ls: [1]std_ui.Widget = undefined;
    ls[0] = widgetOf(0, .list, 0, 0, 4, 4, 0);
    std_ui.uiInit(&g_ui, bk, &g_arena, ls[0..1]);
    g_scroll_ok = true;
    _ = std_ui.uiDraw(&g_ui, 1000);
    ck(g_ui.front[0].ch == 'A' and g_ui.front[100].ch == 'B');
    g_ui.states[0].top_index = 1;
    g_ui.states[0].scroll_y = 1;
    resetCounters();
    std_ui.uiSetScroll(&g_ui, 0, 0, 4, 4, 1);
    ck(std_ui.uiDraw(&g_ui, 1001));
    ck(g_ui.front[0].ch == 'B');
    ck(g_ui.front[100].ch == 'C');
    ck(g_ui.front[200].ch == 'D');
    ck(g_ui.front[300].ch == 'E');
    t4_shift = 1;

    // --- Task 4 fix round 1: selection delete/replace, modal containment, unmapped ---
    var t4f_sel: u32 = 0;
    var t4f_type: u32 = 0;
    var t4f_modal: u32 = 0;
    var t4f_wheel: u32 = 0;
    var t4f_unmap: u32 = 0;

    var xs: [1]std_ui.Widget = undefined;
    xs[0] = widgetOf(0, .edit, 0, 0, 10, 1, 1);
    g_edit_a[0] = 'a';
    g_edit_a[1] = 'b';
    g_edit_a[2] = 'c';
    g_edit_a[3] = 'd';
    g_edit_a[4] = 'e';
    g_edit_a[5] = 'f';
    g_edit_a[6] = 0;
    xs[0].edit_buf = g_edit_a[0..];
    xs[0].edit_cap = 16;
    std_ui.uiInit(&g_ui, bk, &g_arena, xs[0..1]);
    e = mouseEv(.mouse_down, 0, 0, 1, 1000);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = keyEv(std_ui.KEY_END, 0, 1010);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = keyEv(std_ui.KEY_LEFT, std_ui.MOD_SHIFT, 1020);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = keyEv(std_ui.KEY_LEFT, std_ui.MOD_SHIFT, 1030);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = keyEv(std_ui.KEY_LEFT, std_ui.MOD_SHIFT, 1040);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].cursor == 3 and g_ui.states[0].sel_anchor == 6);
    e = keyEv(std_ui.KEY_DELETE, 0, 1050);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(editIs(&g_ui.widgets[0], &g_ui.states[0], "abc"));
    ck(g_ui.states[0].cursor == 3 and g_ui.states[0].sel_anchor == 3);
    t4f_sel = @intCast(u32, g_ui.states[0].text_len);

    g_edit_a[0] = 'a';
    g_edit_a[1] = 'b';
    g_edit_a[2] = 'c';
    g_edit_a[3] = 'd';
    g_edit_a[4] = 'e';
    g_edit_a[5] = 'f';
    g_edit_a[6] = 0;
    std_ui.uiInit(&g_ui, bk, &g_arena, xs[0..1]);
    e = mouseEv(.mouse_down, 0, 0, 1, 1100);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = keyEv(std_ui.KEY_END, 0, 1110);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = keyEv(std_ui.KEY_LEFT, std_ui.MOD_SHIFT, 1120);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = keyEv(std_ui.KEY_LEFT, std_ui.MOD_SHIFT, 1130);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = keyEv(std_ui.KEY_LEFT, std_ui.MOD_SHIFT, 1140);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].cursor == 3 and g_ui.states[0].sel_anchor == 6);
    e = charEv('X', 0, 1150);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(editIs(&g_ui.widgets[0], &g_ui.states[0], "abcX"));
    ck(g_ui.states[0].cursor == 4 and g_ui.states[0].sel_anchor == 4);
    t4f_type = @intCast(u32, g_ui.states[0].text_len);

    std_ui.uiInit(&g_ui, bk, &g_arena, ms[0..8]);
    g_ui.modal_count = 1;
    g_ui.modals[0] = 1;
    g_ui.modals[1] = 0;
    e = mouseEv(.mouse_down, 11, 2, 1, 2000);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = mouseEv(.mouse_up, 11, 2, 1, 2005);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.focus == 3);
    g_ev_count = 0;
    e = mouseEv(.mouse_down, 0, 2, 1, 2010);
    ck(!std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.focus == 3 and g_ev_count == 0);
    ck(!g_ui.states[5].pressed and g_ui.states[5].drag_kind == 0);
    g_ui.states[5].scroll_y = 5;
    g_ui.states[5].top_index = 5;
    e = evMake(.wheel, 2020);
    e.x = 1;
    e.y = 2;
    e.wheel = -1;
    ck(!std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.states[5].scroll_y == 5 and g_ev_count == 0);
    t4f_modal = @intCast(u32, g_ui.focus);
    t4f_wheel = @intCast(u32, g_ui.states[5].scroll_y);

    var us: [1]std_ui.Widget = undefined;
    us[0] = widgetOf(0, .label, 0, 0, 4, 1, 0);
    us[0].text = "\xC3\xA9";
    std_ui.uiInit(&g_ui, bk, &g_arena, us[0..1]);
    _ = std_ui.uiDraw(&g_ui, 1000);
    ck(g_ui.unmapped == 1);
    _ = std_ui.uiDraw(&g_ui, 1001);
    ck(g_ui.unmapped == 1);
    _ = std_ui.uiDraw(&g_ui, 1002);
    ck(g_ui.unmapped == 1);
    ck(g_ui.front[0].ch == '?');
    t4f_unmap = @intCast(u32, g_ui.unmapped);

    // --- Task 14A: pane stub, widget states, dirty scroll, modal drag ---
    var t14_stub: u32 = 0;
    var t14_ta: u32 = 0;
    var t14_sb: u32 = 0;
    var t14_tabs: u32 = 0;
    var t14_list: u32 = 0;
    var t14_states: u32 = 0;
    var t14_dscroll: u32 = 0;
    var t14_mdrag: u32 = 0;

    var stub3: [2]std_ui.Widget = undefined;
    stub3[0] = makePanel(0, .top, 0, 1, 0);
    stub3[1] = makePanel(1, .fill, 0, 0, 0);
    std_ui.uiInit(&g_ui, bk, &g_arena, stub3[0..2]);
    std_ui.uiLayout(&g_ui);
    ck(g_ui.widgets[0].w == 100 and g_ui.widgets[0].h == 1);
    ck(g_ui.widgets[1].x == 0 and g_ui.widgets[1].y == 0);
    ck(g_ui.widgets[1].w == 100 and g_ui.widgets[1].h == 40);
    const stub_hit = std_ui.uiHitTest(&g_ui, 2, 0);
    if (stub_hit) |v| ck(v == 1) else @panic("pane stub hit excluded");
    _ = std_ui.uiDraw(&g_ui, 1000);
    ck(g_ui.front[0].ch == 'p' and g_ui.front[0].fg == 3 and g_ui.front[0].bg == 1);
    ck(g_ui.front[5].ch == 't' and g_ui.front[9].ch == 's' and g_ui.front[13].ch == 'l');
    t14_stub = 1;

    var ta: [1]std_ui.Widget = undefined;
    ta[0] = widgetOf(0, .textarea, 0, 0, 8, 3, 1);
    g_edit_b[0] = 'a';
    g_edit_b[1] = 'b';
    g_edit_b[2] = 10;
    g_edit_b[3] = 'c';
    g_edit_b[4] = 'd';
    g_edit_b[5] = 0;
    ta[0].edit_buf = g_edit_b[0..];
    ta[0].edit_cap = 12;
    std_ui.uiInit(&g_ui, bk, &g_arena, ta[0..1]);
    g_ui.states[0].focused = true;
    _ = std_ui.uiDraw(&g_ui, 1000);
    ck(g_ui.front[0].ch == 'a' and g_ui.front[1].ch == 'b');
    ck(g_ui.front[100].ch == 'c' and g_ui.front[101].ch == 'd');
    ck(g_ui.front[102].bg == 13);
    g_ui.states[0].scroll_y = 1;
    g_ui.dirty_all = true;
    _ = std_ui.uiDraw(&g_ui, 1001);
    ck(g_ui.front[0].ch == 'c' and g_ui.front[1].ch == 'd');
    t14_ta = 1;

    var sb: [1]std_ui.Widget = undefined;
    sb[0] = widgetOf(0, .scrollbar, 0, 0, 2, 5, 0);
    std_ui.uiInit(&g_ui, bk, &g_arena, sb[0..1]);
    g_ui.states[0].top_index = 5;
    g_ui.states[0].scroll_y = 5;
    _ = std_ui.uiDraw(&g_ui, 1000);
    ck(g_ui.front[0].ch == ' ' and g_ui.front[0].fg == 3 and g_ui.front[0].bg == 1);
    ck(g_ui.front[200].ch == ' ');
    ck(g_ui.front[300].ch == '#' and g_ui.front[300].fg == 0 and g_ui.front[300].bg == 13);
    ck(g_ui.front[400].ch == '#' and g_ui.front[401].ch == '#');
    t14_sb = 1;

    var tb: [1]std_ui.Widget = undefined;
    tb[0] = widgetOf(0, .tabs, 0, 0, 20, 1, 0);
    tb[0].text = "One|Two|Three";
    std_ui.uiInit(&g_ui, bk, &g_arena, tb[0..1]);
    g_ui.states[0].sel_index = 1;
    _ = std_ui.uiDraw(&g_ui, 1000);
    ck(g_ui.front[0].ch == 'O' and g_ui.front[0].bg == 1);
    ck(g_ui.front[4].ch == 'T' and g_ui.front[4].fg == 0 and g_ui.front[4].bg == 10);
    t14_tabs = 1;

    var lw: [1]std_ui.Widget = undefined;
    lw[0] = widgetOf(0, .list, 0, 0, 4, 3, 0);
    std_ui.uiInit(&g_ui, bk, &g_arena, lw[0..1]);
    g_ui.states[0].top_index = 1;
    g_ui.states[0].sel_index = 2;
    _ = std_ui.uiDraw(&g_ui, 1000);
    ck(g_ui.front[0].ch == 'B' and g_ui.front[0].bg == 1);
    ck(g_ui.front[100].ch == 'C' and g_ui.front[100].fg == 0 and g_ui.front[100].bg == 13);
    t14_list = 1;

    var bs: [3]std_ui.Widget = undefined;
    bs[0] = widgetOf(0, .button, 0, 0, 6, 1, 1);
    bs[0].text = "P";
    bs[1] = widgetOf(1, .button, 0, 1, 6, 1, 1);
    bs[1].text = "H";
    bs[2] = widgetOf(2, .button, 0, 2, 6, 1, 1);
    bs[2].text = "F";
    std_ui.uiInit(&g_ui, bk, &g_arena, bs[0..3]);
    g_ui.states[0].pressed = true;
    g_ui.states[1].hover = true;
    g_ui.states[2].focused = true;
    _ = std_ui.uiDraw(&g_ui, 1000);
    ck(g_ui.front[0].bg == 10);
    ck(g_ui.front[100].bg == 8);
    ck(g_ui.front[200].bg == 13);
    t14_states = 3;

    std_ui.uiInit(&g_ui, bk, &g_arena, panels[0..0]);
    g_scroll_ok = true;
    resetCounters();
    g_ui.dirty_all = true;
    std_ui.uiSetScroll(&g_ui, 0, 0, 4, 4, 1);
    ck(std_ui.uiDraw(&g_ui, 2000));
    ck(g_scroll == 0 and g_draw_cells == 4000);
    ck(g_ui.scroll_dy == 0);
    t14_dscroll = @intCast(u32, g_draw_cells);

    var mdrag: [3]std_ui.Widget = undefined;
    mdrag[0] = widgetOf(0, .scrollbar, 0, 0, 2, 5, 0);
    mdrag[1] = widgetOf(1, .panel, 10, 0, 1, 1, 0);
    mdrag[2] = widgetOf(2, .button, 11, 1, 6, 1, 1);
    mdrag[2].parent = 1;
    std_ui.uiInit(&g_ui, bk, &g_arena, mdrag[0..3]);
    g_ui.modal_count = 1;
    g_ui.modals[0] = 1;
    g_ui.modals[1] = 0;
    g_ui.states[0].drag_kind = 1;
    g_ui.states[0].drag_last_ms = 5000;
    g_ui.states[0].scroll_y = 0;
    e = mouseEv(.mouse_move, 1, 4, 0, 5100);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].scroll_y == 0 and g_ui.states[0].drag_kind == 1);
    t14_mdrag = @intCast(u32, g_ui.states[0].scroll_y);

    // --- Task 8: frames/gutters, proportional scrollbar, list follow,
    // caret horizontal scroll, splitter drag, modal and clipboard ---
    var t8_frames: u32 = 0;
    var t8_steady: u32 = 0;
    var t8_sb_top: u32 = 0;
    var t8_sb_tail: u32 = 0;
    var t8_sb_small: u32 = 0;
    var t8_list: u32 = 0;
    var t8_caret: u32 = 0;
    var t8_clip: u32 = 0;
    var t8_split: u32 = 0;
    var t8_modal: u32 = 0;

    const panel_tok: u8 = @intCast(u8, @enumToInt(std_ui.ThemeToken.panel));
    const surface_tok: u8 = @intCast(u8, @enumToInt(std_ui.ThemeToken.surface));
    const text_tok: u8 = @intCast(u8, @enumToInt(std_ui.ThemeToken.text));

    // A. panel frames/gutters render as distinct front cells and matching
    //    UiBackend.rect strips (3 panels: 5+5+4 strips).
    var fpanels: [4]std_ui.Widget = undefined;
    fpanels[0] = makePanel(0, .top, 0, 3, 0);
    fpanels[1] = makePanel(1, .left, 20, 0, 0);
    fpanels[2] = makePanel(2, .fill, 0, 0, 0);
    fpanels[3] = widgetOf(3, .button, 25, 5, 4, 1, 1);
    fpanels[3].text = "Bt";
    std_ui.uiInit(&g_ui, bk, &g_arena, fpanels[0..4]);
    std_ui.uiLayout(&g_ui);
    g_ui.widgets[3].x = 25;
    g_ui.widgets[3].y = 5;
    g_ui.widgets[3].w = 4;
    g_ui.widgets[3].h = 1;
    resetCounters();
    _ = std_ui.uiDraw(&g_ui, 3000);
    // Rendered front cells: frame = panel fg on surface bg; gutter = surface
    // fg on panel bg; body interior stays text on panel.
    ck(g_ui.front[0].ch == ' ' and g_ui.front[0].fg == panel_tok and g_ui.front[0].bg == surface_tok);
    ck(g_ui.front[101].fg == text_tok and g_ui.front[101].bg == panel_tok);
    ck(g_ui.front[201].fg == surface_tok and g_ui.front[201].bg == panel_tok);
    ck(g_ui.front[300].fg == panel_tok and g_ui.front[300].bg == surface_tok);
    ck(g_ui.front[519].fg == surface_tok and g_ui.front[519].bg == panel_tok);
    ck(g_ui.front[421].fg == text_tok and g_ui.front[421].bg == panel_tok);
    ck(g_ui.front[599].fg == panel_tok and g_ui.front[599].bg == surface_tok);
    // Matching thin backend strips: top panel (5) + left panel (5) + fill (4).
    ck(rectSeen(0, 0, 100, 1, panel_tok, surface_tok));
    ck(rectSeen(0, 2, 100, 1, surface_tok, panel_tok));
    ck(rectSeen(0, 3, 1, 37, panel_tok, surface_tok));
    ck(rectSeen(19, 3, 1, 37, surface_tok, panel_tok));
    ck(rectSeen(20, 3, 80, 1, panel_tok, surface_tok));
    ck(g_rect >= 14);
    t8_frames = g_rect;
    resetCounters();
    ck(!std_ui.uiDraw(&g_ui, 3001));
    ck(g_rect == 0 and g_begin == 0 and g_draw == 0);
    t8_steady = g_rect;
    // An incremental content frame must not rerun panel chrome (no surface wipe).
    g_ui.states[3].focused = true;
    resetCounters();
    ck(std_ui.uiDraw(&g_ui, 3002));
    ck(g_rect == 0 and g_draw > 0);

    // B. proportional scrollbar thumb tracks top_index; drag maps the pointer
    //    row back to a content top and syncs scroll_y/top_index.
    var sb8: [1]std_ui.Widget = undefined;
    sb8[0] = widgetOf(0, .scrollbar, 0, 0, 2, 6, 0);
    std_ui.uiInit(&g_ui, bk, &g_arena, sb8[0..1]);
    g_ui.states[0].top_index = 0;
    g_ui.states[0].scroll_y = 0;
    g_ui.dirty_all = true;
    _ = std_ui.uiDraw(&g_ui, 3100);
    ck(g_ui.front[0].ch == '#' and g_ui.front[100].ch == '#');
    ck(g_ui.front[200].ch == '#' and g_ui.front[300].ch == ' ');
    g_ui.states[0].top_index = 4;
    g_ui.states[0].scroll_y = 4;
    g_ui.dirty_all = true;
    _ = std_ui.uiDraw(&g_ui, 3101);
    ck(g_ui.front[0].ch == ' ' and g_ui.front[200].ch == ' ');
    ck(g_ui.front[300].ch == '#' and g_ui.front[400].ch == '#');
    ck(g_ui.front[500].ch == '#');
    t8_sb_top = @intCast(u32, g_ui.states[0].top_index);
    // Drag from the top (0) to a mid track row (2) => top 2, not the preset max.
    g_ui.states[0].top_index = 0;
    g_ui.states[0].scroll_y = 0;
    e = mouseEv(.mouse_down, 1, 0, 1, 3200);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = mouseEv(.mouse_move, 1, 2, 0, 3210);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].top_index == 2 and g_ui.states[0].scroll_y == 2);
    t8_sb_tail = @intCast(u32, g_ui.states[0].top_index);
    e = mouseEv(.mouse_move, 1, 5, 0, 3215);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].top_index == 4 and g_ui.states[0].scroll_y == 4);
    e = mouseEv(.mouse_move, 1, 0, 0, 3220);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].top_index == 0 and g_ui.states[0].scroll_y == 0);
    e = mouseEv(.mouse_up, 1, 0, 1, 3230);
    _ = std_ui.uiHandle(&g_ui, &e);
    g_list_items.count = listShort;
    std_ui.uiInit(&g_ui, bk, &g_arena, sb8[0..1]);
    g_ui.dirty_all = true;
    _ = std_ui.uiDraw(&g_ui, 3240);
    ck(g_ui.front[0].ch == '#' and g_ui.front[500].ch == '#');
    t8_sb_small = 1;
    g_list_items.count = listCount;

    // C. keyboard selection keeps the selected row visible; wheel clamps.
    var lf: [1]std_ui.Widget = undefined;
    lf[0] = widgetOf(0, .list, 0, 0, 10, 3, 1);
    std_ui.uiInit(&g_ui, bk, &g_arena, lf[0..1]);
    g_ui.states[0].focused = true;
    var k8: u32 = 0;
    while (k8 < 5) : (k8 += 1) {
        e = keyEv(std_ui.KEY_DOWN, 0, 3300 + k8);
        _ = std_ui.uiHandle(&g_ui, &e);
    }
    ck(g_ui.states[0].sel_index == 5);
    ck(g_ui.states[0].top_index == 3 and g_ui.states[0].scroll_y == 3);
    k8 = 0;
    while (k8 < 3) : (k8 += 1) {
        e = keyEv(std_ui.KEY_UP, 0, 3400 + k8);
        _ = std_ui.uiHandle(&g_ui, &e);
    }
    ck(g_ui.states[0].sel_index == 2);
    ck(g_ui.states[0].top_index == 2 and g_ui.states[0].scroll_y == 2);
    e = evMake(.wheel, 3500);
    e.x = 1;
    e.y = 1;
    e.wheel = -5;
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].top_index == 7 and g_ui.states[0].scroll_y == 7);
    t8_list = @intCast(u32, g_ui.states[0].top_index);

    // D. edit caret keeps its column visible by scrolling horizontally.
    var eh: [1]std_ui.Widget = undefined;
    eh[0] = widgetOf(0, .edit, 0, 0, 5, 1, 1);
    g_edit_a[0] = 'a';
    g_edit_a[1] = 'b';
    g_edit_a[2] = 'c';
    g_edit_a[3] = 'd';
    g_edit_a[4] = 'e';
    g_edit_a[5] = 'f';
    g_edit_a[6] = 'g';
    g_edit_a[7] = 'h';
    g_edit_a[8] = 'i';
    g_edit_a[9] = 'j';
    g_edit_a[10] = 0;
    eh[0].edit_buf = g_edit_a[0..];
    eh[0].edit_cap = 16;
    std_ui.uiInit(&g_ui, bk, &g_arena, eh[0..1]);
    g_ui.states[0].focused = true;
    e = keyEv(std_ui.KEY_END, 0, 3600);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].cursor == 10 and g_ui.states[0].scroll_x == 6);
    _ = std_ui.uiDraw(&g_ui, 3601);
    ck(g_ui.front[0].ch == 'g' and g_ui.front[3].ch == 'j');
    ck(g_ui.front[4].bg == 13);
    t8_caret = @intCast(u32, g_ui.states[0].scroll_x);
    e = keyEv(std_ui.KEY_HOME, 0, 3610);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].scroll_x == 0);
    _ = std_ui.uiDraw(&g_ui, 3611);
    ck(g_ui.front[0].ch == 'a' and g_ui.front[4].ch == 'e');

    // E. selection clipboard copy/cut/paste and select-all over Ctrl chords.
    var ce: [1]std_ui.Widget = undefined;
    ce[0] = widgetOf(0, .edit, 0, 0, 8, 1, 1);
    g_edit_b[0] = 'a';
    g_edit_b[1] = 'b';
    g_edit_b[2] = 'c';
    g_edit_b[3] = 'd';
    g_edit_b[4] = 0;
    ce[0].edit_buf = g_edit_b[0..];
    ce[0].edit_cap = 12;
    std_ui.uiInit(&g_ui, bk, &g_arena, ce[0..1]);
    g_ui.states[0].focused = true;
    e = keyEv(std_ui.KEY_END, 0, 3700);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = keyEv(std_ui.KEY_LEFT, std_ui.MOD_SHIFT, 3710);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = keyEv(std_ui.KEY_LEFT, std_ui.MOD_SHIFT, 3720);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].cursor == 2 and g_ui.states[0].sel_anchor == 4);
    g_clip_len = 0;
    e = keyEv(67, std_ui.MOD_CTRL, 3730);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_clip_len == 2 and g_clip[0] == 'c' and g_clip[1] == 'd');
    ck(editIs(&g_ui.widgets[0], &g_ui.states[0], "abcd"));
    e = keyEv(88, std_ui.MOD_CTRL, 3740);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(editIs(&g_ui.widgets[0], &g_ui.states[0], "ab"));
    ck(g_clip_len == 2 and g_clip[0] == 'c' and g_clip[1] == 'd');
    g_clip[0] = 'X';
    g_clip[1] = 'Y';
    g_clip_len = 2;
    e = keyEv(86, std_ui.MOD_CTRL, 3750);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(editIs(&g_ui.widgets[0], &g_ui.states[0], "abXY"));
    ck(g_ui.states[0].cursor == 4);
    e = keyEv(65, std_ui.MOD_CTRL, 3760);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].cursor == 4 and g_ui.states[0].sel_anchor == 0);
    e = keyEv(67, std_ui.MOD_CTRL, 3770);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_clip_len == 4 and g_clip[0] == 'a' and g_clip[3] == 'Y');
    t8_clip = @intCast(u32, g_clip_len);

    // F. splitter drag accumulates the pointer delta along its axis.
    var sp8: [2]std_ui.Widget = undefined;
    sp8[0] = widgetOf(0, .splitter, 10, 0, 1, 4, 0);
    sp8[1] = widgetOf(1, .splitter, 0, 10, 4, 1, 0);
    std_ui.uiInit(&g_ui, bk, &g_arena, sp8[0..2]);
    e = mouseEv(.mouse_down, 10, 1, 1, 4000);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].drag_kind == 1 and g_ui.states[0].drag_origin == 10);
    e = mouseEv(.mouse_move, 14, 1, 0, 4010);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].drag_accum == 4);
    e = mouseEv(.mouse_move, 16, 1, 0, 4020);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].drag_accum == 6);
    e = mouseEv(.mouse_up, 16, 1, 1, 4030);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].drag_kind == 0);
    e = mouseEv(.mouse_down, 1, 10, 1, 4100);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[1].drag_origin == 10);
    e = mouseEv(.mouse_move, 1, 13, 0, 4110);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[1].drag_accum == 3);
    e = mouseEv(.mouse_up, 1, 13, 1, 4120);
    _ = std_ui.uiHandle(&g_ui, &e);
    t8_split = 3;

    // G. modal dim, Enter default, and Esc cancel.
    var md8: [4]std_ui.Widget = undefined;
    md8[0] = widgetOf(0, .label, 0, 0, 8, 1, 0);
    md8[0].text = "Bg";
    md8[1] = widgetOf(1, .panel, 10, 0, 1, 1, 0);
    md8[2] = widgetOf(2, .button, 11, 1, 4, 1, 1 | 8);
    md8[2].text = "OK";
    md8[2].parent = 1;
    md8[3] = widgetOf(3, .button, 11, 2, 4, 1, 1);
    md8[3].text = "No";
    md8[3].parent = 1;
    std_ui.uiInit(&g_ui, bk, &g_arena, md8[0..4]);
    g_ui.modal_count = 1;
    g_ui.modals[0] = 1;
    g_ui.modals[1] = 0;
    _ = std_ui.uiDraw(&g_ui, 4200);
    ck(g_ui.front[0].ch == 'B' and g_ui.front[0].fg == 3);
    ck(g_ui.front[10].fg == 2);
    g_ev_target = 0;
    g_ev_code = 0;
    e = keyEv(std_ui.KEY_ENTER, 0, 4210);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ev_target == 2 and g_ev_code == 13);
    e = keyEv(std_ui.KEY_ESC, 0, 4220);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_ui.modal_count == 0);
    _ = std_ui.uiDraw(&g_ui, 4221);
    ck(g_ui.front[0].fg == 2);
    t8_modal = 1;
    // H. Copy covers the full 1024-byte edit cap; oversize selections fail closed.
    var cb: [1]std_ui.Widget = undefined;
    cb[0] = widgetOf(0, .edit, 0, 0, 8, 1, 1);
    var ci: usize = 0;
    while (ci < 1024) : (ci += 1) {
        g_edit_big[ci] = @intCast(u8, 65 + ci % 26);
    }
    g_edit_big[1024] = 0;
    cb[0].edit_buf = g_edit_big[0..];
    cb[0].edit_cap = 1024;
    std_ui.uiInit(&g_ui, bk, &g_arena, cb[0..1]);
    g_ui.states[0].focused = true;
    e = keyEv(65, std_ui.MOD_CTRL, 5000);
    ck(std_ui.uiHandle(&g_ui, &e));
    g_clip_len = 0;
    e = keyEv(67, std_ui.MOD_CTRL, 5010);
    ck(std_ui.uiHandle(&g_ui, &e));
    ck(g_clip_len == 1024);
    ci = 0;
    while (ci < 1024) : (ci += 1) {
        ck(g_clip[ci] == @intCast(u8, 65 + ci % 26));
    }
    g_edit_big[1030] = 0;
    ci = 1024;
    while (ci < 1030) : (ci += 1) {
        g_edit_big[ci] = @intCast(u8, 97 + ci % 26);
    }
    cb[0].edit_cap = 1030;
    std_ui.uiInit(&g_ui, bk, &g_arena, cb[0..1]);
    g_ui.states[0].focused = true;
    e = keyEv(65, std_ui.MOD_CTRL, 5020);
    ck(std_ui.uiHandle(&g_ui, &e));
    g_clip_len = 0;
    g_clip[0] = 0xee;
    e = keyEv(67, std_ui.MOD_CTRL, 5030);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_clip_len == 0 and g_clip[0] == 0xee);
    ck(!std_ui.uiCopySelection(&g_ui));
    e = keyEv(88, std_ui.MOD_CTRL, 5040);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.states[0].text_len == 1030);
    ck(!std_ui.uiCutSelection(&g_ui));
    ck(g_ui.states[0].text_len == 1030);

    // --- Shared std_cell surface view and uiDrawShared path ---
    var sh_view: std_cell.Surface = undefined;
    std_ui.uiInit(&g_ui, bk, &g_arena, panels[0..0]);
    g_ui.cols = 4;
    g_ui.rows = 4;
    g_ui.dirty_all = true;
    std_ui.uiSurfaceView(&g_ui, &sh_view);
    ck(sh_view.cols == 4 and sh_view.rows == 4);
    ck(sh_view.front.len == 16 and sh_view.back.len == 16);
    ck(sh_view.force_all and sh_view.force_count == 0 and sh_view.generation == 0);
    sh_view.back[2] = std_cell.Cell{ .ch = 'Q', .fg = 2, .bg = 1, .attr = 0 };
    ck(g_ui.back[2].ch == 'Q');
    const sh_alias: std_cell.Cell = std_ui.Cell{ .ch = 'Z', .fg = 1, .bg = 2, .attr = 0 };
    g_ui.front[4] = sh_alias;
    ck(g_ui.front[4].ch == 'Z');

    const sh_sink = std_present.CellSink{
        .ctx = nullVoid(),
        .scroll_fn = memScroll,
        .present_fn = memPresent,
    };

    std_ui.uiInit(&g_ui, bk, &g_arena, panels[0..0]);
    g_ui.back[5] = std_ui.Cell{ .ch = 'X', .fg = 2, .bg = 1, .attr = 0 };
    resetSink();
    ck(std_ui.uiDrawShared(&g_ui, 50, &sh_sink));
    ck(g_sink_scroll == 0 and g_sink_present == 1);
    ck(g_sink_diff_ok and g_sink_run_count == 1 and g_sink_run_cells == 1);
    ck(g_sink_rect_count == 0);
    ck(g_sink_pre_front == 0 and g_sink_pre_back == 'X');
    ck(g_ui.front[5].ch == 'X' and g_ui.back[5].ch == 'X');
    ck(!g_ui.dirty_all and g_ui.drawn and g_ui.now_ms == 50);
    var sh_dump: [64]u8 = undefined;
    var sh_tok: [64]u8 = undefined;
    const sh_dump_n = std_ui.uiDumpCells(&g_ui, sh_dump[0..]);
    var sh_has_x = false;
    var sh_di: usize = 0;
    while (sh_di < sh_dump_n) : (sh_di += 1) {
        if (sh_dump[sh_di] == 'X') sh_has_x = true;
    }
    ck(sh_has_x);
    const sh_tok_n = std_ui.uiDumpTokens(&g_ui, sh_tok[0..]);
    ck(sh_tok_n > 0);

    resetSink();
    ck(std_ui.uiDrawShared(&g_ui, 51, &sh_sink));
    ck(g_sink_scroll == 0 and g_sink_present == 1);
    ck(g_sink_diff_ok and g_sink_run_count == 0 and g_sink_run_cells == 0);
    ck(g_sink_rect_count == 0);
    ck(g_ui.now_ms == 51 and g_ui.drawn and !g_ui.dirty_all);

    var sh_y: usize = 0;
    var sh_x: usize = 0;
    std_ui.uiInit(&g_ui, bk, &g_arena, panels[0..0]);
    sh_y = 0;
    while (sh_y < 4) : (sh_y += 1) {
        sh_x = 0;
        while (sh_x < 4) : (sh_x += 1) {
            const sh_v: u8 = @intCast(u8, 1 + sh_y * 4 + sh_x);
            const sh_c = std_ui.Cell{ .ch = sh_v, .fg = 2, .bg = 1, .attr = 0 };
            g_ui.front[sh_y * 100 + sh_x] = sh_c;
            g_ui.back[sh_y * 100 + sh_x] = sh_c;
        }
    }
    resetSink();
    ck(std_ui.uiDrawShared(&g_ui, 60, &sh_sink));
    ck(g_sink_present == 1 and g_sink_run_cells == 0);
    resetSink();
    std_ui.uiSetScroll(&g_ui, 0, 0, 4, 4, 1);
    ck(std_ui.uiDrawShared(&g_ui, 61, &sh_sink));
    ck(g_sink_scroll == 1 and g_sink_last_dy == 1 and g_sink_present == 1);
    ck(g_sink_diff_ok and g_sink_rect_count == 1 and g_sink_run_cells == 4);
    ck(g_ui.front[0].ch == 0 and g_ui.front[100].ch == 1);
    ck(g_ui.front[200].ch == 5 and g_ui.front[300].ch == 9);
    ck(g_ui.front[400].ch == 0);
    ck(g_ui.back[0].ch == 0 and g_ui.back[100].ch == 1 and g_ui.back[300].ch == 9);
    ck(g_ui.scroll_w == 0 and g_ui.scroll_h == 0 and g_ui.scroll_dy == 0);
    ck(!g_ui.dirty_all and g_ui.drawn and g_ui.now_ms == 61);

    std_ui.uiInit(&g_ui, bk, &g_arena, panels[0..0]);
    sh_y = 0;
    while (sh_y < 4) : (sh_y += 1) {
        sh_x = 0;
        while (sh_x < 4) : (sh_x += 1) {
            const sh_v: u8 = @intCast(u8, 1 + sh_y * 4 + sh_x);
            const sh_c = std_ui.Cell{ .ch = sh_v, .fg = 2, .bg = 1, .attr = 0 };
            g_ui.front[sh_y * 100 + sh_x] = sh_c;
            g_ui.back[sh_y * 100 + sh_x] = sh_c;
        }
    }
    resetSink();
    ck(std_ui.uiDrawShared(&g_ui, 70, &sh_sink));
    resetSink();
    g_sink_scroll_ok = false;
    std_ui.uiSetScroll(&g_ui, 0, 0, 4, 4, 1);
    ck(std_ui.uiDrawShared(&g_ui, 71, &sh_sink));
    ck(g_sink_scroll == 1 and g_sink_last_dy == 1 and g_sink_present == 1);
    ck(g_sink_diff_ok and g_sink_rect_count == 1 and g_sink_run_cells == 16);
    ck(g_ui.front[0].ch == 1 and g_ui.front[100].ch == 5 and g_ui.front[400].ch == 0);
    ck(g_ui.back[0].ch == 1 and g_ui.back[100].ch == 5 and g_ui.back[400].ch == 0);

    std_ui.uiInit(&g_ui, bk, &g_arena, panels[0..0]);
    g_ui.cols = 4;
    g_ui.rows = 4;
    resetSink();
    std_ui.uiThemeChanged(&g_ui);
    ck(g_ui.dirty_all);
    ck(std_ui.uiDrawShared(&g_ui, 80, &sh_sink));
    ck(g_sink_present == 1 and g_sink_diff_ok);
    ck(g_sink_rect_count == 1 and g_sink_run_count == 4 and g_sink_run_cells == 16);
    ck(!g_ui.dirty_all and g_ui.drawn and g_ui.now_ms == 80);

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
    std.io.print("ui4 edit=");
    std.io.printInt(@intCast(i32, t4_edit));
    std.io.print(" modal=");
    std.io.printInt(@intCast(i32, t4_modal));
    std.io.print(" wheel=");
    std.io.printInt(@intCast(i32, t4_wheel));
    std.io.print(" dbl=");
    std.io.printInt(@intCast(i32, t4_dbl));
    std.io.print(" drag=");
    std.io.printInt(@intCast(i32, t4_drag));
    std.io.print(" caret=");
    std.io.printInt(@intCast(i32, t4_caret));
    std.io.print(" mods=");
    std.io.printInt(@intCast(i32, t4_mods));
    std.io.print(" replay=");
    std.io.printInt(@intCast(i32, t4_replay));
    std.io.print(" shift=");
    std.io.printInt(@intCast(i32, t4_shift));
    std.io.print("\n");
    std.io.print("ui4fix sel=");
    std.io.printInt(@intCast(i32, t4f_sel));
    std.io.print(" type=");
    std.io.printInt(@intCast(i32, t4f_type));
    std.io.print(" modal=");
    std.io.printInt(@intCast(i32, t4f_modal));
    std.io.print(" wheel=");
    std.io.printInt(@intCast(i32, t4f_wheel));
    std.io.print(" unmap=");
    std.io.printInt(@intCast(i32, t4f_unmap));
    std.io.print("\n");
    std.io.print("ui5 stub=");
    std.io.printInt(@intCast(i32, t14_stub));
    std.io.print(" ta=");
    std.io.printInt(@intCast(i32, t14_ta));
    std.io.print(" sb=");
    std.io.printInt(@intCast(i32, t14_sb));
    std.io.print(" tabs=");
    std.io.printInt(@intCast(i32, t14_tabs));
    std.io.print(" list=");
    std.io.printInt(@intCast(i32, t14_list));
    std.io.print(" states=");
    std.io.printInt(@intCast(i32, t14_states));
    std.io.print(" dscroll=");
    std.io.printInt(@intCast(i32, t14_dscroll));
    std.io.print(" mdrag=");
    std.io.printInt(@intCast(i32, t14_mdrag));
    std.io.print("\n");
    std.io.print("ui6 frames=");
    std.io.printInt(@intCast(i32, t8_frames));
    std.io.print(" steady=");
    std.io.printInt(@intCast(i32, t8_steady));
    std.io.print(" sb=");
    std.io.printInt(@intCast(i32, t8_sb_top));
    std.io.print(" tail=");
    std.io.printInt(@intCast(i32, t8_sb_tail));
    std.io.print(" small=");
    std.io.printInt(@intCast(i32, t8_sb_small));
    std.io.print(" list=");
    std.io.printInt(@intCast(i32, t8_list));
    std.io.print(" caret=");
    std.io.printInt(@intCast(i32, t8_caret));
    std.io.print(" clip=");
    std.io.printInt(@intCast(i32, t8_clip));
    std.io.print(" split=");
    std.io.printInt(@intCast(i32, t8_split));
    std.io.print(" modal=");
    std.io.printInt(@intCast(i32, t8_modal));
    std.io.print("\n");
}
