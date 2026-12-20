// stdlib_ui_pager_xmod — std_ui pager model over std_flow: page boundaries,
// orphan-heading pagination, style token mapping, selected_run highlight,
// scroll/page keys, and pagerRestore offset/synthetic/empty behavior.
// Locally authored token-grid/event fixture.

const std = @import("std");
const std_arena = @import("std_arena.zig");
const std_flow = @import("std_flow.zig");
const std_ui = @import("std_ui.zig");
const std_ui_keys = @import("std_ui_keys.zig");

var g_arena_buf: [16384]u8 = undefined;
var g_arena = std.arena.init(g_arena_buf[0..]);
var g_ui: std_ui.Ui = undefined;
var g_edit: [1]u8 = [_]u8{0};
var g_ev_count: u32 = 0;
var g_pm: std_ui.PagerModel = undefined;

var g_no_links: [0]std_flow.Link = undefined;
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

fn findStrongRun(lines: []const std_flow.Line) u32 {
    var idx: u32 = 0;
    var li: usize = 0;
    while (li < lines.len) : (li += 1) {
        var ri: usize = 0;
        while (ri < lines[li].runs.len) : (ri += 1) {
            if (lines[li].runs[ri].style == .strong) return idx;
            idx += 1;
        }
    }
    return std_ui.PAGER_NO_RUN;
}

pub fn main() void {
    var s_intro = [_]std_flow.Span{std_flow.Span{ .text = "Intro", .style = .normal, .link_idx = std_flow.NO_LINK }};
    var s_head = [_]std_flow.Span{std_flow.Span{ .text = "Head", .style = .normal, .link_idx = std_flow.NO_LINK }};
    var s_after = [_]std_flow.Span{std_flow.Span{ .text = "After", .style = .normal, .link_idx = std_flow.NO_LINK }};
    var orphan_blocks = [_]std_flow.Block{
        std_flow.Block{ .kind = .para, .spans = s_intro[0..], .indent = 0, .ordinal = 0 },
        std_flow.Block{ .kind = .h2, .spans = s_head[0..], .indent = 0, .ordinal = 0 },
        std_flow.Block{ .kind = .para, .spans = s_after[0..], .indent = 0, .ordinal = 0 },
    };
    var odoc = std_flow.Doc{ .blocks = orphan_blocks[0..], .links = g_no_links[0..] };
    const olines = std_flow.layout(odoc, 20, &g_arena) catch @panic("layout orphan");
    const opages = std_flow.paginate(olines, 3, &g_arena) catch @panic("paginate orphan");
    ck(olines.len == 5, "orphan lines");
    ck(opages.len == 2, "orphan page count");
    ck(opages[0].start_line == 0 and opages[0].end_line == 2, "orphan page0 bounds");
    ck(opages[1].start_line == 2 and opages[1].end_line == 5, "orphan page1 bounds");
    ck(opages[0].start_offset == 0 and opages[0].end_offset == 6, "orphan page0 offsets");
    ck(opages[1].start_offset == 6 and opages[1].end_offset == 17, "orphan page1 offsets");
    ck((olines[opages[0].end_line - 1].flags & std_flow.FLAG_HEADING_MASK) == 0, "no orphan heading on page0");
    ck((olines[opages[1].start_line].flags & std_flow.FLAG_HEADING_MASK) == 2, "heading moved to page1");

    var st_spans = [_]std_flow.Span{
        std_flow.Span{ .text = "Title", .style = .normal, .link_idx = std_flow.NO_LINK },
    };
    var st_para = [_]std_flow.Span{
        std_flow.Span{ .text = "N ", .style = .normal, .link_idx = std_flow.NO_LINK },
        std_flow.Span{ .text = "S", .style = .strong, .link_idx = std_flow.NO_LINK },
        std_flow.Span{ .text = " ", .style = .normal, .link_idx = std_flow.NO_LINK },
        std_flow.Span{ .text = "E", .style = .emph, .link_idx = std_flow.NO_LINK },
        std_flow.Span{ .text = " ", .style = .normal, .link_idx = std_flow.NO_LINK },
        std_flow.Span{ .text = "C", .style = .code, .link_idx = std_flow.NO_LINK },
        std_flow.Span{ .text = " ", .style = .normal, .link_idx = std_flow.NO_LINK },
        std_flow.Span{ .text = "L", .style = .link, .link_idx = 0 },
    };
    var st_blocks = [_]std_flow.Block{
        std_flow.Block{ .kind = .h1, .spans = st_spans[0..], .indent = 0, .ordinal = 0 },
        std_flow.Block{ .kind = .para, .spans = st_para[0..], .indent = 0, .ordinal = 0 },
    };
    var st_links = [_]std_flow.Link{std_flow.Link{ .href = "http://x", .ordinal = 1 }};
    var sdoc = std_flow.Doc{ .blocks = st_blocks[0..], .links = st_links[0..] };
    const slines = std_flow.layout(sdoc, 30, &g_arena) catch @panic("layout styled");
    const spages = std_flow.paginate(slines, 4, &g_arena) catch @panic("paginate styled");
    ck(slines.len == 3, "styled lines");
    ck(spages.len == 1, "styled pages");

    g_pm.kind = @intCast(u8, @enumToInt(std_ui.WidgetKind.pager));
    g_pm.mode = std_ui.PAGER_SCROLL;
    g_pm.rows = 0;
    g_pm.measure = 30;
    g_pm.doc = &sdoc;
    g_pm.lines = slines;
    g_pm.pages = spages;
    g_pm.offset = 0;
    g_pm.top_line = 0;
    g_pm.page_index = 0;
    g_pm.selected_run = std_ui.PAGER_NO_RUN;
    var ws: [1]std_ui.Widget = undefined;
    ws[0] = makeWidget(1, .pager, 0, 0, 30, 4, 1, @ptrCast(*void, &g_pm));
    std_ui.uiInit(&g_ui, backend(), &g_arena, ws[0..1]);
    std_ui.uiDraw(&g_ui, 10);
    ck(g_pm.rows == 4, "pager rows synced");
    ck(bytesAt(&g_ui, 0, 0, "Title"), "styled title");
    ck(g_ui.front[0].fg == 13 and g_ui.front[0].bg == 1, "h1 select token");
    ck(bytesAt(&g_ui, 0, 2, "N S E C [1] L"), "styled paragraph text");
    ck(g_ui.front[2 * 100 + 0].fg == 2 and g_ui.front[2 * 100 + 0].bg == 1, "normal token");
    ck(g_ui.front[2 * 100 + 2].fg == 14 and g_ui.front[2 * 100 + 2].bg == 1, "strong attention token");
    ck(g_ui.front[2 * 100 + 4].fg == 11 and g_ui.front[2 * 100 + 4].bg == 1, "emph accent3 token");
    ck(g_ui.front[2 * 100 + 6].fg == 2 and g_ui.front[2 * 100 + 6].bg == 8, "code alt bg token");
    ck(g_ui.front[2 * 100 + 8].fg == 9 and g_ui.front[2 * 100 + 8].bg == 1, "link token");
    ck(g_ui.front[2 * 100 + 12].fg == 9, "link text token");
    var line: [200]u8 = undefined;
    std.io.write(fmtRow(&g_ui, 0, line[0..]));
    std.io.write(fmtRow(&g_ui, 1, line[0..]));
    std.io.write(fmtRow(&g_ui, 2, line[0..]));
    const strong_idx = findStrongRun(slines);
    ck(strong_idx != std_ui.PAGER_NO_RUN, "strong run found");
    g_pm.selected_run = strong_idx;
    ck(std_ui.uiDraw(&g_ui, 11), "draw selected run");
    ck(g_ui.front[2 * 100 + 2].fg == 0 and g_ui.front[2 * 100 + 2].bg == 13, "selected run inverted");

    g_pm.mode = std_ui.PAGER_PAGE;
    g_pm.doc = &odoc;
    g_pm.lines = olines;
    g_pm.pages = opages;
    g_pm.measure = 20;
    g_pm.offset = 0;
    g_pm.top_line = 0;
    g_pm.page_index = 0;
    g_pm.selected_run = std_ui.PAGER_NO_RUN;
    ws[0] = makeWidget(1, .pager, 0, 0, 30, 3, 1, @ptrCast(*void, &g_pm));
    std_ui.uiInit(&g_ui, backend(), &g_arena, ws[0..1]);
    std_ui.uiDraw(&g_ui, 20);
    ck(g_pm.rows == 3, "page rows synced");
    ck(bytesAt(&g_ui, 0, 0, "Intro"), "page0 intro");
    ck(g_ui.front[0].fg == 2 and g_ui.front[0].bg == 1, "page0 text token");
    var e = focusEv(1, 30);
    _ = std_ui.uiHandle(&g_ui, &e);
    e = keyEv(std_ui_keys.KEY_PGDN, 0, 40);
    ck(std_ui.uiHandle(&g_ui, &e), "pager pgdn");
    ck(g_pm.page_index == 1 and g_pm.top_line == 2, "page turn bounds");
    ck(std_ui.uiDraw(&g_ui, 41), "draw page1");
    ck(bytesAt(&g_ui, 0, 0, "Head"), "page1 heading");
    ck(g_ui.front[0].fg == 11 and g_ui.front[0].bg == 1, "h2 accent3 token");
    ck(bytesAt(&g_ui, 0, 2, "After"), "page1 body row after synthetic");
    e = keyEv(std_ui_keys.KEY_PGUP, 0, 50);
    ck(std_ui.uiHandle(&g_ui, &e), "pager pgup");
    ck(g_pm.page_index == 0 and g_pm.top_line == 0, "page prev");
    e = keyEv(std_ui.KEY_END, 0, 60);
    ck(std_ui.uiHandle(&g_ui, &e), "pager end");
    ck(g_pm.page_index == 1 and g_pm.top_line == 2, "page end last");
    e = keyEv(std_ui.KEY_HOME, 0, 70);
    ck(std_ui.uiHandle(&g_ui, &e), "pager home");
    ck(g_pm.page_index == 0 and g_pm.top_line == 0, "page home first");

    g_pm.mode = std_ui.PAGER_SCROLL;
    g_pm.top_line = 0;
    g_pm.offset = 0;
    e = keyEv(std_ui.KEY_DOWN, 0, 80);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_pm.top_line == 1, "scroll down");
    e = keyEv(std_ui_keys.KEY_PGDN, 0, 90);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_pm.top_line == 4, "scroll pgdn clamps last");
    e = keyEv(std_ui_keys.KEY_PGUP, 0, 100);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_pm.top_line == 1, "scroll pgup");
    e = keyEv(std_ui.KEY_HOME, 0, 110);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_pm.top_line == 0, "scroll home");
    e = keyEv(std_ui.KEY_END, 0, 120);
    _ = std_ui.uiHandle(&g_ui, &e);
    ck(g_pm.top_line == 4, "scroll end");
    ck(g_pm.offset == 0, "UI leaves app offset untouched");

    g_pm.mode = std_ui.PAGER_SCROLL;
    g_pm.offset = 11;
    g_pm.top_line = 0;
    g_pm.page_index = 0;
    g_pm.selected_run = 0;
    std_ui.pagerRestore(&g_pm);
    ck(g_pm.offset == 11 and g_pm.top_line == 4 and g_pm.page_index == 1, "restore scroll offset");
    ck(g_pm.selected_run == 0, "restore keeps valid run");
    g_pm.offset = 6;
    std_ui.pagerRestore(&g_pm);
    ck(g_pm.top_line == 2 and g_pm.page_index == 1, "restore synthetic to next content");
    ck((olines[@intCast(usize, g_pm.top_line)].flags & std_flow.FLAG_SYNTHETIC) == 0, "restored content line");
    g_pm.offset = 999;
    g_pm.selected_run = 999;
    std_ui.pagerRestore(&g_pm);
    ck(g_pm.offset == 17, "restore clamps past end");
    ck(g_pm.top_line == 4 and g_pm.page_index == 1, "restore past end last content");
    ck(g_pm.selected_run == std_ui.PAGER_NO_RUN, "restore invalid run sentinel");
    g_pm.mode = std_ui.PAGER_PAGE;
    g_pm.offset = 11;
    g_pm.top_line = 0;
    g_pm.page_index = 0;
    std_ui.pagerRestore(&g_pm);
    ck(g_pm.page_index == 1 and g_pm.top_line == 2, "restore page containing offset");
    ck(g_pm.offset == 11, "restore page keeps offset");

    var em: std_ui.PagerModel = undefined;
    em.kind = @intCast(u8, @enumToInt(std_ui.WidgetKind.pager));
    em.mode = std_ui.PAGER_SCROLL;
    em.rows = 0;
    em.measure = 20;
    em.doc = &odoc;
    em.lines = olines[0..0];
    em.pages = opages[0..0];
    em.offset = 99;
    em.top_line = 5;
    em.page_index = 4;
    em.selected_run = 2;
    std_ui.pagerRestore(&em);
    ck(em.offset == 0 and em.top_line == 0 and em.page_index == 0, "restore empty zeros");
    ck(em.selected_run == std_ui.PAGER_NO_RUN, "restore empty sentinel");
    em.lines = olines;
    em.pages = opages[0..0];
    em.offset = 99;
    em.top_line = 5;
    em.page_index = 4;
    em.selected_run = 2;
    std_ui.pagerRestore(&em);
    ck(em.offset == 0 and em.top_line == 0 and em.page_index == 0, "restore empty pages zeros");
    ck(em.selected_run == std_ui.PAGER_NO_RUN, "restore empty pages sentinel");

    std.io.write("pager ok\n");
}
