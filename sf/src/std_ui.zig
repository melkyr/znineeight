// std_ui.zig — Z98 std lib P5-M4D: cell-native, renderer-agnostic UI contracts.
//
// Task 1 owns only the fixed types, the 16 semantic tokens, the UiBackend seam,
// and the no-allocation initialization/registration/dump/reset entry points.
// Layout, hit-testing, dirty diff, scroll, widgets, and input land in Tasks 2-4.
//
// Contract (design §6.1): a Cell's fg/bg are semantic tokens, not palette
// indices; Cell.attr stays 0; Widget.flags uses only bits 1/2/4/8/16; Widgets,
// states, front, and back are fixed inline arrays (no allocation after init).

const std_arena = @import("std_arena.zig");

pub const Cell = struct { ch: u8, fg: u8, bg: u8, attr: u8 };

pub const ThemeToken = enum(u8) {
    surface = 0,
    panel,
    text,
    muted,
    field,
    ok,
    warn,
    status,
    alt,
    link,
    accent2,
    accent3,
    accent4,
    select,
    attention,
    bright,
};

pub const WidgetKind = enum(u8) {
    panel,
    label,
    button,
    edit,
    list,
    textarea,
    scrollbar,
    tabs,
    splitter,
};

pub const Dock = enum(u8) { none, top, bottom, left, right, fill };

pub const Widget = struct {
    id: u16,
    parent: u16,
    kind: WidgetKind,
    dock: Dock,
    want_w: i32,
    want_h: i32,
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    flags: u32,
    text: []const u8,
    edit_buf: []u8,
    edit_cap: usize,
    items: *const ItemSource,
    on_event: fn (*void, u16, *const UiEvent) bool,
    app: *void,
};

pub const WidgetState = struct {
    cursor: i32,
    sel_anchor: i32,
    gap_start: i32,
    gap_end: i32,
    text_len: i32,
    top_index: i32,
    scroll_y: i32,
    scroll_x: i32,
    sel_index: i32,
    drag_kind: u8,
    drag_origin: i32,
    drag_accum: i32,
    drag_last_ms: u32,
    last_click_ms: u32,
    last_click_x: i32,
    last_click_y: i32,
    last_click_button: u8,
    hover: bool,
    focused: bool,
    pressed: bool,
};

pub const UiEventKind = enum(u8) {
    key,
    char,
    mouse_down,
    mouse_up,
    mouse_move,
    wheel,
    focus_in,
    focus_out,
    resize,
    close,
    command,
    timer,
};

pub const UiEvent = struct {
    kind: UiEventKind,
    target: u16,
    ch: u8,
    code: u16,
    mods: u8,
    x: i32,
    y: i32,
    button: u8,
    clicks: u8,
    wheel: i32,
    cols: u32,
    rows: u32,
    cmd: u16,
    now_ms: u32,
};

pub const UiBackend = struct {
    ctx: *void,
    metrics: fn (*void, *u32, *u32) void,
    begin: fn (*void) bool,
    rect: fn (*void, i32, i32, i32, i32, u8, u8) void,
    draw: fn (*void, u32, u32, []const Cell) void,
    scroll: fn (*void, i32, i32, i32, i32, i32) bool,
    end: fn (*void) bool,
    clip_set: fn (*void, []const u8) bool,
    clip_get: fn (*void, *std_arena.Arena) ?[]u8,
    title: fn (*void, []const u8) bool,
};

pub const ItemSource = struct {
    ctx: *void,
    count: fn (*void) u32,
    render: fn (*void, u32, []Cell) u32,
};

pub const MAX_WIDGETS: usize = 64;
pub const MAX_CELLS: usize = 4000;

pub const Ui = struct {
    backend: UiBackend,
    arena: *std_arena.Arena,
    widgets: [MAX_WIDGETS]Widget,
    states: [MAX_WIDGETS]WidgetState,
    front: [MAX_CELLS]Cell,
    back: [MAX_CELLS]Cell,
    widget_count: u16,
    focus: u16,
    cols: u16,
    rows: u16,
    dirty_all: bool,
    scroll_x: i32,
    scroll_y: i32,
    scroll_w: i32,
    scroll_h: i32,
    scroll_dy: i32,
    modal_count: u8,
    modals: [2]u16,
    now_ms: u32,
    last_activity_ms: u32,
};

fn zeroCell() Cell {
    return Cell{ .ch = 0, .fg = 0, .bg = 0, .attr = 0 };
}

fn zeroWidgetState() WidgetState {
    return WidgetState{
        .cursor = 0,
        .sel_anchor = 0,
        .gap_start = 0,
        .gap_end = 0,
        .text_len = 0,
        .top_index = 0,
        .scroll_y = 0,
        .scroll_x = 0,
        .sel_index = 0,
        .drag_kind = 0,
        .drag_origin = 0,
        .drag_accum = 0,
        .drag_last_ms = 0,
        .last_click_ms = 0,
        .last_click_x = 0,
        .last_click_y = 0,
        .last_click_button = 0,
        .hover = false,
        .focused = false,
        .pressed = false,
    };
}

pub fn uiInit(out: *Ui, backend: UiBackend, arena: *std_arena.Arena, widgets: []const Widget) void {
    out.backend = backend;
    out.arena = arena;

    var i: usize = 0;
    while (i < MAX_WIDGETS) : (i += 1) {
        out.states[i] = zeroWidgetState();
    }
    i = 0;
    while (i < MAX_CELLS) : (i += 1) {
        out.front[i] = zeroCell();
        out.back[i] = zeroCell();
    }

    var n: usize = widgets.len;
    if (n > MAX_WIDGETS) n = MAX_WIDGETS;
    i = 0;
    while (i < n) : (i += 1) {
        out.widgets[i] = widgets[i];
    }

    out.widget_count = @intCast(u16, n);
    out.focus = 0;
    out.cols = 100;
    out.rows = 40;
    out.dirty_all = false;
    out.scroll_x = 0;
    out.scroll_y = 0;
    out.scroll_w = 0;
    out.scroll_h = 0;
    out.scroll_dy = 0;
    out.modal_count = 0;
    out.modals[0] = 0;
    out.modals[1] = 0;
    out.now_ms = 0;
    out.last_activity_ms = 0;
}

pub fn uiAdd(ui: *Ui, widget: Widget) bool {
    if (widget.flags > 31) return false;
    if (ui.widget_count >= MAX_WIDGETS) return false;
    const idx: usize = @intCast(usize, ui.widget_count);
    ui.widgets[idx] = widget;
    ui.states[idx] = zeroWidgetState();
    ui.widget_count += 1;
    return true;
}

pub fn uiDumpCells(ui: *Ui, out: []u8) usize {
    var p: usize = 0;
    var y: u16 = 0;
    while (y < ui.rows) : (y += 1) {
        if (p >= out.len) break;
        const row_start = p;
        const base: usize = @intCast(usize, y) * @intCast(usize, ui.cols);
        var x: u16 = 0;
        while (x < ui.cols) : (x += 1) {
            if (p >= out.len) break;
            out[p] = ui.front[base + @intCast(usize, x)].ch;
            p += 1;
        }
        while (p > row_start and out[p - 1] == 32) {
            p -= 1;
        }
        if (p < out.len) {
            out[p] = 10;
            p += 1;
        }
    }
    return p;
}

pub fn uiResetDirty(ui: *Ui) void {
    ui.dirty_all = false;
}
