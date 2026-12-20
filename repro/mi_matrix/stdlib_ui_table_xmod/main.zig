// stdlib_ui_table_xmod — std_ui table model: fixed header, widths, aligns,
// truncation, sort indicator cycles, header click, selection/top-row scroll.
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
var g_tm: std_ui.TableModel = undefined;
var g_rows: [6][]const u8 = [6][]const u8{
    "alpha      10     Jun01",
    "beta       20     Jun02",
    "gamma      30     Jun03",
    "delta      40     Jun04",
    "LongC...      55 Jun05  ",
    "zeta       60     Jun06",
};

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn tableCountFn(ctx: *void) u32 {
    _ = ctx;
    return 6;
}

fn tableRenderFn(ctx: *void, row: u32, out: []std_ui.Cell) u32 {
    _ = ctx;
    var i: usize = 0;
    while (i < out.len) : (i += 1) {
        out[i] = std_ui.Cell{ .ch = ' ', .fg = 2, .bg = 1, .attr = 0 };
    }
    if (row < 6) {
        const src = g_rows[@intCast(usize, row)];
        var j: usize = 0;
        while (j < src.len and j < out.len) : (j += 1) {
            out[j].ch = src[j];
        }
    }
    return @intCast(u32, out.len);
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

fn mouseEv(x: i32, y: i32, now: u32) std_ui.UiEvent {
    var e = baseEv(.mouse_down, now);
    e.x = x;
    e.y = y;
    e.button = 1;
    return e;
}

fn focusEv(id: u16, now: u32) std_ui.UiEvent {
    var e = baseEv(.focus_in, now);
    e.target = id;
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

fn initTable() void {
    g_tm.kind = @intCast(u8, @enumToInt(std_ui.WidgetKind.table));
    g_tm.sort_dir = std_ui.TABLE_SORT_NONE;
    g_tm.col_count = 3;
    g_tm.source = std_ui.ItemSource{
        .ctx = nullVoid(),
        .count = tableCountFn,
        .render = tableRenderFn,
    };
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        g_tm.widths[i] = 8;
        g_tm.aligns[i] = 0;
        g_tm.headers[i] = "";
    }
    g_tm.widths[0] = 8;
    g_tm.widths[1] = 8;
    g_tm.widths[2] = 8;
    g_tm.aligns[0] = 0;
    g_tm.aligns[1] = 2;
    g_tm.aligns[2] = 1;
    g_tm.sort_col = -1;
    g_tm.selected = 1;
    g_tm.top_row = 0;
    g_tm.headers[0] = "Name";
    g_tm.headers[1] = "LongHeader";
    g_tm.headers[2] = "Date";
}

pub fn main() void {
    initTable();
    var ws: [1]std_ui.Widget = undefined;
    ws[0] = makeWidget(1, .table, 0, 0, 24, 6, 1, @ptrCast(*void, &g_tm));
    std_ui.uiInit(&g_ui, backend(), &g_arena, ws[0..1]);
    std_ui.uiDraw(&g_ui, 10);
    ck(bytesAt(&g_ui, 0, 0, "Name"), "header col0");
    ck(bytesAt(&g_ui, 8, 0, "LongH..."), "header col1 truncation");
    ck(bytesAt(&g_ui, 18, 0, "Date"), "header col2 centered");
    ck(g_ui.front[0].fg == 2 and g_ui.front[0].bg == 8, "header tokens");
    ck(bytesAt(&g_ui, 0, 1, "alpha"), "row0 text");
    ck(g_ui.front[100].fg == 2 and g_ui.front[100].bg == 1, "row0 normal tokens");
    ck(g_ui.front[200].fg == 0 and g_ui.front[200].bg == 13, "selected row tokens");
    ck(bytesAt(&g_ui, 0, 2, "beta"), "row1 selected text");
    ck(bytesAt(&g_ui, 0, 5, "LongC..."), "long data row ellipsis no bleed");
    ck(bytesAt(&g_ui, 8, 5, "      "), "long row column gap preserved");
    ck(bytesAt(&g_ui, 14, 5, "55"), "long row col1 right aligned");
    ck(bytesAt(&g_ui, 17, 5, "Jun05"), "long row col2 centered");
    ck(g_ui.front[500].fg == 2 and g_ui.front[500].bg == 1, "long row normal tokens");
    var line: [200]u8 = undefined;
    std.io.write(fmtRow(&g_ui, 0, line[0..]));
    std.io.write(fmtRow(&g_ui, 1, line[0..]));
    std.io.write(fmtRow(&g_ui, 2, line[0..]));
    std.io.write(fmtRow(&g_ui, 5, line[0..]));

    std_ui.tableCycleSort(&g_tm, 0);
    ck(g_tm.sort_col == 0 and g_tm.sort_dir == std_ui.TABLE_SORT_ASC, "cycle asc");
    ck(std_ui.uiDraw(&g_ui, 11), "draw sort asc");
    ck(g_ui.front[7].ch == '^', "asc indicator");
    ck(bytesAt(&g_ui, 0, 0, "Name"), "sorted header text");
    std.io.write(fmtRow(&g_ui, 0, line[0..]));
    std_ui.tableCycleSort(&g_tm, 0);
    ck(g_tm.sort_col == 0 and g_tm.sort_dir == std_ui.TABLE_SORT_DESC, "cycle desc");
    ck(std_ui.uiDraw(&g_ui, 12), "draw sort desc");
    ck(g_ui.front[7].ch == 'v', "desc indicator");
    std_ui.tableCycleSort(&g_tm, 0);
    ck(g_tm.sort_col == -1 and g_tm.sort_dir == std_ui.TABLE_SORT_NONE, "cycle none");
    ck(std_ui.uiDraw(&g_ui, 13), "draw sort none");
    ck(g_ui.front[7].ch == ' ', "no indicator");
    ck(g_ui.front[7].bg == 8, "header bg preserved");

    var e = mouseEv(1, 0, 20);
    ck(std_ui.uiHandle(&g_ui, &e), "header click handled");
    ck(g_tm.sort_col == 0 and g_tm.sort_dir == std_ui.TABLE_SORT_ASC, "click asc");
    e = mouseEv(9, 0, 25);
    ck(std_ui.uiHandle(&g_ui, &e), "header click col1");
    ck(g_tm.sort_col == 1 and g_tm.sort_dir == std_ui.TABLE_SORT_ASC, "click col1 asc");
    e = mouseEv(9, 0, 30);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_tm.sort_col == 1 and g_tm.sort_dir == std_ui.TABLE_SORT_DESC, "click col1 desc");
    e = mouseEv(9, 0, 35);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_tm.sort_col == -1 and g_tm.sort_dir == std_ui.TABLE_SORT_NONE, "click col1 none");

    g_tm.selected = 99;
    g_tm.top_row = 10;
    ck(std_ui.uiDraw(&g_ui, 40), "draw clamp");
    ck(g_tm.selected == 5 and g_tm.top_row == 1, "selected/top clamped");
    g_tm.selected = 1;
    g_tm.top_row = 0;
    std_ui.uiInit(&g_ui, backend(), &g_arena, ws[0..1]);
    e = focusEv(1, 50);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = keyEv(std_ui.KEY_DOWN, 0, 60);
    ck(std_ui.uiHandle(&g_ui, &e), "down handled");
    ck(g_tm.selected == 2, "down selected");
    e = keyEv(std_ui.KEY_END, 0, 70);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_tm.selected == 5 and g_tm.top_row == 1, "end follows");
    e = keyEv(std_ui_keys.KEY_PGUP, 0, 80);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_tm.selected == 0 and g_tm.top_row == 0, "pgup moves by visible");
    e = keyEv(std_ui_keys.KEY_PGDN, 0, 90);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_tm.selected == 5 and g_tm.top_row == 1, "pgdn clamps end");
    e = keyEv(std_ui.KEY_HOME, 0, 100);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_tm.selected == 0 and g_tm.top_row == 0, "home");

    std.io.write("table ok\n");
}
