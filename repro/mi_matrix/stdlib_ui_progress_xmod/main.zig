// stdlib_ui_progress_xmod — std_ui progress model, extended keys, and
// cross-app ui_app conventions (F1 focus trap, Ctrl+T dirty-all, Esc
// hierarchy, inline attention row, destructive confirm, progress cancel).
// Locally authored token-grid/event fixture.

const std = @import("std");
const std_arena = @import("std_arena.zig");
const std_ui = @import("std_ui.zig");
const std_ui_keys = @import("std_ui_keys.zig");
const ui_app = @import("../../../examples/z98/common/ui_app.zig");

var g_arena_buf: [2048]u8 = undefined;
var g_arena = std.arena.init(g_arena_buf[0..]);
var g_ui: std_ui.Ui = undefined;
var g_edit: [1]u8 = [_]u8{0};
var g_cancel_count: u32 = 0;
var g_cycle_count: u32 = 0;
var g_esc_target: u16 = 0;
var g_confirm_count: u32 = 0;
var g_ev_count: u32 = 0;
var g_draw: u32 = 0;
var g_row_text_buf: [128]u8 = undefined;

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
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

var g_items = std_ui.ItemSource{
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
    g_draw += 1;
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
        .items = &g_items,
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

fn cancelCb(ctx: *void) void {
    _ = ctx;
    g_cancel_count += 1;
}

fn cycleCb(ctx: *void) bool {
    _ = ctx;
    g_cycle_count += 1;
    return true;
}

fn escCb(ctx: *void, id: u16) void {
    _ = ctx;
    g_esc_target = id;
}

fn confirmCb(ctx: *void) void {
    _ = ctx;
    g_confirm_count += 1;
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
    if (y < 10) {
        putStrB(line, &p, "0");
    }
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

fn rowText(ui: *std_ui.Ui, y: u32) []const u8 {
    var n: usize = 0;
    const base: usize = @intCast(usize, y) * @intCast(usize, ui.cols);
    var x: u16 = 0;
    while (x < ui.cols and n < g_row_text_buf.len) : (x += 1) {
        var ch = ui.front[base + @intCast(usize, x)].ch;
        if (ch == 0) ch = ' ';
        g_row_text_buf[n] = ch;
        n += 1;
    }
    while (n > 0 and g_row_text_buf[n - 1] == ' ') n -= 1;
    return g_row_text_buf[0..n];
}

fn bytesEq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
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

var g_progress: std_ui.ProgressModel = undefined;
var g_help_ui: std_ui.Ui = undefined;

fn testKeys() void {
    ck(@enumToInt(std_ui.WidgetKind.progress) == 9, "progress ordinal 9");
    ck(@enumToInt(std_ui.WidgetKind.table) == 10, "table ordinal 10");
    ck(@enumToInt(std_ui.WidgetKind.tree) == 11, "tree ordinal 11");
    ck(@enumToInt(std_ui.WidgetKind.pager) == 12, "pager ordinal 12");
    ck(std_ui_keys.KEY_PGUP == 0x21, "pgup");
    ck(std_ui_keys.KEY_PGDN == 0x22, "pgdn");
    ck(std_ui_keys.KEY_INSERT == 0x2D, "insert");
    ck(std_ui_keys.KEY_F1 == 0x70, "f1");
    ck(std_ui_keys.KEY_F2 == 0x71, "f2");
    ck(std_ui_keys.KEY_F3 == 0x72, "f3");
    ck(std_ui_keys.KEY_F4 == 0x73, "f4");
    ck(std_ui_keys.KEY_F5 == 0x74, "f5");
    ck(std_ui_keys.KEY_F6 == 0x75, "f6");
    ck(std_ui_keys.KEY_F7 == 0x76, "f7");
    ck(std_ui_keys.KEY_F8 == 0x77, "f8");
    ck(std_ui_keys.KEY_F9 == 0x78, "f9");
    ck(std_ui_keys.KEY_F10 == 0x79, "f10");
    ck(std_ui_keys.mapRawVk(0x21) == std_ui_keys.KEY_PGUP, "map pgup");
    ck(std_ui_keys.mapRawVk(0x22) == std_ui_keys.KEY_PGDN, "map pgdn");
    ck(std_ui_keys.mapRawVk(0x2D) == std_ui_keys.KEY_INSERT, "map insert");
    var k: u16 = 0;
    while (k < 10) : (k += 1) {
        ck(std_ui_keys.mapRawVk(@intCast(u16, 0x70 + k)) == @intCast(u16, 0x70 + k), "map f-key");
    }
    ck(std_ui_keys.mapRawVk(0x41) == 0x41, "map passthrough");
}

fn testProgress() void {
    g_cancel_count = 0;
    g_progress = std_ui.ProgressModel{
        .kind = @intCast(u8, @enumToInt(std_ui.WidgetKind.progress)),
        .mode = std_ui.PROGRESS_DETERMINATE,
        .label = "Download",
        .value = 5,
        .total = 10,
        .rate_bps = 128,
        .cancel_fn = cancelCb,
        .ctx = @ptrCast(*void, &g_cancel_count),
    };
    var ws: [1]std_ui.Widget = undefined;
    ws[0] = makeWidget(1, .progress, 0, 0, 40, 3, 1, @ptrCast(*void, &g_progress));
    std_ui.uiInit(&g_ui, backend(), &g_arena, ws[0..1]);
    var e = focusEv(1, 10);
    ck(std_ui.uiHandle(&g_ui, &e), "focus progress");
    ck(std_ui.uiDraw(&g_ui, 11), "draw progress");
    ck(g_ui.front[0].ch == 'D', "label start");
    ck(g_ui.front[36].ch == ' ', "pct pad");
    ck(g_ui.front[37].ch == '5' and g_ui.front[38].ch == '0' and g_ui.front[39].ch == '%', "pct right aligned");
    ck(g_ui.front[0].fg == 2 and g_ui.front[0].bg == 1, "progress row0 tokens");
    var col: i32 = 0;
    while (col < 40) : (col += 1) {
        const c = g_ui.front[100 + @intCast(usize, col)];
        if (col < 20) {
            ck(c.ch == '#' and c.fg == 0 and c.bg == 13, "bar filled");
        } else {
            ck(c.ch == '-' and c.fg == 3 and c.bg == 1, "bar empty");
        }
    }
    ck(bytesEq(rowText(&g_ui, 2), "5/10 rate=128 B/s  [Esc] cancel"), "progress info");
    var line: [200]u8 = undefined;
    std.io.write(fmtRow(&g_ui, 0, line[0..]));
    std.io.write(fmtRow(&g_ui, 1, line[0..]));
    std.io.write(fmtRow(&g_ui, 2, line[0..]));
    e = keyEv(std_ui.KEY_ESC, 0, 20);
    ck(std_ui.uiHandle(&g_ui, &e), "esc cancel handled");
    ck(g_cancel_count == 1, "cancel callback called");
    e = keyEv(std_ui.KEY_DELETE, 0, 21);
    ck(ui_app.progressCancelIf(&e, &g_progress), "helper cancel key");
    ck(g_cancel_count == 2, "helper cancel callback");
    e = keyEv(std_ui_keys.KEY_INSERT, 0, 22);
    ck(ui_app.progressCancelIf(&e, &g_progress) == false, "insert not cancel");

    g_progress.value = 99;
    g_progress.total = 10;
    g_progress.mode = std_ui.PROGRESS_DETERMINATE;
    ck(std_ui.uiDraw(&g_ui, 30), "draw clamped");
    ck(g_ui.front[36].ch == '1' and g_ui.front[37].ch == '0' and g_ui.front[38].ch == '0' and g_ui.front[39].ch == '%', "pct 100");
    ck(g_ui.front[100].ch == '#' and g_ui.front[139].ch == '#', "bar full");
    ck(bytesEq(rowText(&g_ui, 2), "10/10 rate=128 B/s  [Esc] cancel"), "clamped info");

    g_progress.value = 5;
    g_progress.total = 0;
    g_progress.mode = std_ui.PROGRESS_DETERMINATE;
    ck(std_ui.uiDraw(&g_ui, 40), "draw indet total0");
    ck(g_ui.front[36].ch == ' ' and g_ui.front[37].ch == ' ', "indet pct pad");
    ck(g_ui.front[38].ch == '-' and g_ui.front[39].ch == '-', "indet pct dashes");
    ck(g_ui.front[100].ch == '~' and g_ui.front[100].fg == 10 and g_ui.front[100].bg == 8, "indet bar tokens");
    ck(g_ui.front[139].ch == '~', "indet bar full");
    ck(std_ui.uiDraw(&g_ui, 41) == false, "steady after indet");
    std.io.write(fmtRow(&g_ui, 0, line[0..]));
    std.io.write(fmtRow(&g_ui, 1, line[0..]));

    g_progress.value = 4;
    g_progress.total = 8;
    g_progress.mode = std_ui.PROGRESS_INDETERMINATE;
    ck(std_ui.uiDraw(&g_ui, 50), "draw indet mode");
    ck(g_ui.front[38].ch == '-' and g_ui.front[39].ch == '-', "indet mode pct");
    ck(g_ui.front[100].ch == '~', "indet mode bar");
    ck(bytesEq(rowText(&g_ui, 2), "4/8 rate=128 B/s  [Esc] cancel"), "indet mode info");
}

fn testConventions() void {
    g_cycle_count = 0;
    g_esc_target = 0;
    g_confirm_count = 0;
    var ws: [6]std_ui.Widget = undefined;
    ws[0] = makeWidget(1, .button, 0, 0, 10, 1, 1, nullVoid());
    ws[0].text = "Bg";
    ws[1] = makeWidget(2, .panel, 20, 0, 20, 6, 0, nullVoid());
    ws[2] = makeWidget(3, .button, 21, 1, 8, 1, 1 | 8, nullVoid());
    ws[2].parent = 2;
    ws[2].text = "Close";
    ws[3] = makeWidget(4, .button, 21, 2, 8, 1, 1, nullVoid());
    ws[3].parent = 2;
    ws[3].text = "Help";
    ws[4] = makeWidget(10, .label, 0, 8, 12, 1, 0, nullVoid());
    ws[4].text = "old";
    ws[5] = makeWidget(11, .button, 0, 9, 8, 1, 1, nullVoid());
    ws[5].text = "Act";
    std_ui.uiInit(&g_ui, backend(), &g_arena, ws[0..6]);
    var e = focusEv(1, 100);
    _ = std_ui.uiHandle(&g_ui, &e);

    var help: ui_app.HelpState = undefined;
    ui_app.helpConfigure(&help, 2, 3);
    e = keyEv(std_ui_keys.KEY_F1, 0, 110);
    ck(ui_app.handleF1(&g_ui, &e, &help), "F1 opens help");
    ck(help.open and g_ui.modal_count == 1 and g_ui.modals[0] == 2, "help modal pushed");
    ck(g_ui.focus == 3 and g_ui.states[2].focused, "help default focus");
    ck(help.saved_focus == 1, "saved focus");
    e = keyEv(std_ui.KEY_TAB, 0, 120);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.focus == 4, "help tab trap 1");
    e = keyEv(std_ui.KEY_TAB, 0, 130);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_ui.focus == 3, "help tab trap 2");
    e = keyEv(std_ui_keys.KEY_F1, 0, 140);
    ck(ui_app.handleF1(&g_ui, &e, &help), "F1 closes help");
    ck(!help.open and g_ui.modal_count == 0 and g_ui.focus == 1, "help close restore");
    e = keyEv(std_ui_keys.KEY_F1, 0, 150);
    _ = ui_app.handleF1(&g_ui, &e, &help);
    e = keyEv(std_ui.KEY_ESC, 0, 160);
    ck(ui_app.handleF1(&g_ui, &e, &help), "Esc closes help");
    ck(g_ui.modal_count == 0 and g_ui.focus == 1, "Esc help restore");
    e = keyEv(std_ui_keys.KEY_F1, 0, 170);
    _ = ui_app.handleF1(&g_ui, &e, &help);
    e = keyEv(std_ui.KEY_ENTER, 0, 180);
    ck(ui_app.handleF1(&g_ui, &e, &help), "Enter closes help");
    ck(g_ui.modal_count == 0 and g_ui.focus == 1, "Enter help restore");
    var mstack: ui_app.EscStack = undefined;
    ui_app.escConfigure(&mstack, nullVoid(), escCb);
    ui_app.escSetModalCloser(&mstack, @ptrCast(*void, &help), ui_app.helpModalClose);
    e = keyEv(std_ui_keys.KEY_F1, 0, 181);
    ck(ui_app.handleF1(&g_ui, &e, &help), "help reopen before modal esc");
    e = keyEv(std_ui.KEY_ESC, 0, 182);
    ck(ui_app.escHandle(&g_ui, &mstack, &e), "esc modal closes help");
    ck(!help.open and g_ui.modal_count == 0 and g_ui.focus == 1, "help Esc state sync");
    e = keyEv(std_ui_keys.KEY_F1, 0, 183);
    ck(ui_app.handleF1(&g_ui, &e, &help), "help reopens after modal esc");
    ck(help.open and g_ui.modal_count == 1, "help reopen state");
    e = keyEv(std_ui_keys.KEY_F1, 0, 184);
    ck(ui_app.handleF1(&g_ui, &e, &help), "help close after modal esc check");
    ck(!help.open and g_ui.modal_count == 0, "help closed again");

    g_ui.dirty_all = false;
    e = keyEv(84, std_ui.MOD_CTRL, 190);
    ck(ui_app.handleCtrlT(&g_ui, &e, nullVoid(), cycleCb), "Ctrl+T handled");
    ck(g_cycle_count == 1 and g_ui.dirty_all, "Ctrl+T dirty all");
    e = keyEv(84, 0, 195);
    ck(ui_app.handleCtrlT(&g_ui, &e, nullVoid(), cycleCb) == false, "bare T not Ctrl+T");

    var stack: ui_app.EscStack = undefined;
    ui_app.escConfigure(&stack, nullVoid(), escCb);
    ck(ui_app.escPush(&stack, 1), "push lib");
    ck(ui_app.escPush(&stack, 10), "push list");
    ck(ui_app.escPush(&stack, 11), "push pager");
    e = focusEv(11, 200);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = keyEv(std_ui.KEY_ESC, 0, 210);
    ck(ui_app.escHandle(&g_ui, &stack, &e), "esc pager to list");
    ck(g_ui.focus == 10 and g_esc_target == 10 and stack.depth == 2, "esc level list");
    e = keyEv(std_ui.KEY_ESC, 0, 220);
    ck(ui_app.escHandle(&g_ui, &stack, &e), "esc list to library");
    ck(g_ui.focus == 1 and g_esc_target == 1 and stack.depth == 1, "esc level library");
    e = keyEv(std_ui.KEY_ESC, 0, 230);
    ck(ui_app.escHandle(&g_ui, &stack, &e), "esc pop stack root");
    ck(g_ui.focus == 0 and stack.depth == 0, "esc empty");
    e = keyEv(std_ui.KEY_ESC, 0, 240);
    ck(ui_app.escHandle(&g_ui, &stack, &e) == false, "esc at root false");

    var abuf: [64]u8 = undefined;
    const got_n = ui_app.attentionSet(&g_ui, 10, "disk full", abuf[0..]);
    if (got_n) |ln| ck(ln == 9, "attention set len") else ck(false, "attention set missing");
    ck(bytesEq(g_ui.widgets[4].text, "disk full"), "attention text");
    ck(std_ui.uiDraw(&g_ui, 250), "draw attention");
    ck(g_ui.front[8 * 100].ch == 'd' and g_ui.front[8 * 100].fg == 14 and g_ui.front[8 * 100].bg == 0, "attention tokens");
    var line: [200]u8 = undefined;
    std.io.write(fmtRow(&g_ui, 8, line[0..]));
    ui_app.attentionClear(&g_ui);
    ck(std_ui.uiDraw(&g_ui, 251), "draw clear attention");
    ck(g_ui.front[8 * 100].fg == 2 and g_ui.front[8 * 100].bg == 1, "attention cleared");

    var cs: ui_app.ConfirmState = undefined;
    ui_app.confirmConfigure(&cs, 12, nullVoid(), confirmCb);
    ws[0] = makeWidget(1, .button, 0, 0, 10, 1, 1, nullVoid());
    ws[1] = makeWidget(12, .panel, 20, 0, 30, 4, 0, nullVoid());
    ws[2] = makeWidget(13, .label, 21, 1, 28, 1, 0, nullVoid());
    ws[2].parent = 12;
    ws[3] = makeWidget(14, .button, 21, 2, 8, 1, 1, nullVoid());
    ws[3].parent = 12;
    ws[4] = makeWidget(15, .button, 30, 2, 8, 1, 1, nullVoid());
    ws[4].parent = 12;
    std_ui.uiInit(&g_ui, backend(), &g_arena, ws[0..5]);
    e = focusEv(1, 300);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(ui_app.confirmOpen(&g_ui, &cs, 13, 14, 15, 3, 310), "confirm open");
    ck(cs.open and g_ui.modal_count == 1 and g_ui.modals[0] == 12, "confirm modal");
    ck(g_ui.focus == 15, "confirm focus cancel");
    ck(bytesEq(g_ui.widgets[2].text, "Confirm 3 item(s). This action is irreversible."), "confirm text");
    ck(contains(g_ui.widgets[2].text, "3") and contains(g_ui.widgets[2].text, "irreversible"), "confirm count warning");
    ck(std_ui.uiDraw(&g_ui, 320), "draw confirm");
    std.io.write(fmtRow(&g_ui, 1, line[0..]));
    ui_app.escSetModalCloser(&mstack, @ptrCast(*void, &cs), ui_app.confirmModalClose);
    e = keyEv(std_ui.KEY_ESC, 0, 325);
    ck(ui_app.escHandle(&g_ui, &mstack, &e), "esc modal closes confirm");
    ck(!cs.open and g_ui.modal_count == 0 and g_ui.focus == 1 and g_confirm_count == 0, "confirm Esc state sync");
    ck(ui_app.confirmOpen(&g_ui, &cs, 13, 14, 15, 2, 340), "confirm reopen after esc");
    ck(cs.open and g_ui.modal_count == 1, "confirm reopen modal");
    ck(ui_app.confirmCancel(&g_ui, &cs, 341), "confirm cancel");
    ck(g_ui.modal_count == 0 and g_ui.focus == 1 and g_confirm_count == 0, "cancel no action");
    ck(ui_app.confirmOpen(&g_ui, &cs, 13, 14, 15, 1, 345), "confirm reopen accept");
    ck(ui_app.confirmAccept(&g_ui, &cs, 350), "confirm accept");
    ck(g_ui.modal_count == 0 and g_confirm_count == 1, "accept action once");
}

pub fn main() void {
    testKeys();
    testProgress();
    testConventions();
    std.io.write("progress ok\n");
}
