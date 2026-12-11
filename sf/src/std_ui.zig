// std_ui.zig — Z98 std lib P5-M4D: cell-native, renderer-agnostic UI contracts.
//
// Task 1 owns the fixed types, the 16 semantic tokens, the UiBackend seam, and
// the no-allocation initialization/registration/dump/reset entry points.
// Task 2 adds the one-pass dock layout solver (top/bottom/left/right/fill),
// hit-testing, the widget-tree and token-cell-grid dumps, and the resize clamp.
// Task 3 adds the front/back dirty diff, empty-frame skip, theme/resize
// invalidation, and scroll-before-draw with exposed-row emission. Widgets and
// input land in Task 4.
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

// ---- Task 2: dock layout, hit-test, tree/token dumps, resize ---------------

// Dock solver constants (design §6.1): pane minimum 20x3; below that the pane
// is omitted (a one-row muted "pane too small" stub is a Task 3 draw concern).
// Resize clamps to the 80x25 floor and 100x40 ceiling before the u16 store.
const PANE_MIN_W: i32 = 20;
const PANE_MIN_H: i32 = 3;
const RESIZE_MIN_COLS: u32 = 80;
const RESIZE_MIN_ROWS: u32 = 25;
const RESIZE_MAX_COLS: u32 = 100;
const RESIZE_MAX_ROWS: u32 = 40;

fn clampDim(want: i32, avail: i32) i32 {
    var v = want;
    if (v < 0) v = 0;
    if (v > avail) v = avail;
    return v;
}

// One-pass dock solver in declaration order per edge: top, bottom, left,
// right, fill. No flexbox. i32 math, clamped, no overflow. Hidden widgets
// (flag bit 4) are excluded. `want_w`/`want_h` size the top/bottom (height)
// and left/right (width); fill takes the remainder. A `panel` whose rect is
// below 20x3 is omitted (rect stays zero) and consumes no space.
pub fn uiLayout(ui: *Ui) void {
    var i: usize = 0;
    while (i < MAX_WIDGETS) : (i += 1) {
        ui.widgets[i].x = 0;
        ui.widgets[i].y = 0;
        ui.widgets[i].w = 0;
        ui.widgets[i].h = 0;
    }

    const cols: i32 = @intCast(i32, ui.cols);
    const rows: i32 = @intCast(i32, ui.rows);

    var rx: i32 = 0;
    var ry: i32 = 0;
    var rw: i32 = cols;
    var rh: i32 = rows;

    i = 0;
    while (i < ui.widget_count) : (i += 1) {
        if ((ui.widgets[i].flags & 4) != 0) continue;
        if (ui.widgets[i].dock != .top) continue;
        var h = clampDim(ui.widgets[i].want_h, rh);
        if (ui.widgets[i].kind == .panel and (rw < PANE_MIN_W or h < PANE_MIN_H)) {
            continue;
        }
        ui.widgets[i].x = rx;
        ui.widgets[i].y = ry;
        ui.widgets[i].w = rw;
        ui.widgets[i].h = h;
        ry += h;
        rh -= h;
    }

    i = 0;
    while (i < ui.widget_count) : (i += 1) {
        if ((ui.widgets[i].flags & 4) != 0) continue;
        if (ui.widgets[i].dock != .bottom) continue;
        var h = clampDim(ui.widgets[i].want_h, rh);
        if (ui.widgets[i].kind == .panel and (rw < PANE_MIN_W or h < PANE_MIN_H)) {
            continue;
        }
        ui.widgets[i].x = rx;
        ui.widgets[i].y = ry + rh - h;
        ui.widgets[i].w = rw;
        ui.widgets[i].h = h;
        rh -= h;
    }

    i = 0;
    while (i < ui.widget_count) : (i += 1) {
        if ((ui.widgets[i].flags & 4) != 0) continue;
        if (ui.widgets[i].dock != .left) continue;
        var w = clampDim(ui.widgets[i].want_w, rw);
        if (ui.widgets[i].kind == .panel and (w < PANE_MIN_W or rh < PANE_MIN_H)) {
            continue;
        }
        ui.widgets[i].x = rx;
        ui.widgets[i].y = ry;
        ui.widgets[i].w = w;
        ui.widgets[i].h = rh;
        rx += w;
        rw -= w;
    }

    i = 0;
    while (i < ui.widget_count) : (i += 1) {
        if ((ui.widgets[i].flags & 4) != 0) continue;
        if (ui.widgets[i].dock != .right) continue;
        var w = clampDim(ui.widgets[i].want_w, rw);
        if (ui.widgets[i].kind == .panel and (w < PANE_MIN_W or rh < PANE_MIN_H)) {
            continue;
        }
        ui.widgets[i].x = rx + rw - w;
        ui.widgets[i].y = ry;
        ui.widgets[i].w = w;
        ui.widgets[i].h = rh;
        rw -= w;
    }

    i = 0;
    while (i < ui.widget_count) : (i += 1) {
        if ((ui.widgets[i].flags & 4) != 0) continue;
        if (ui.widgets[i].dock != .fill) continue;
        if (ui.widgets[i].kind == .panel and (rw < PANE_MIN_W or rh < PANE_MIN_H)) {
            continue;
        }
        ui.widgets[i].x = rx;
        ui.widgets[i].y = ry;
        ui.widgets[i].w = rw;
        ui.widgets[i].h = rh;
        rw = 0;
        rh = 0;
    }
}

// First widget (declaration order) whose rect contains the cell point; hidden
// and zero-rect widgets are excluded. Returns null when no pane owns the cell.
pub fn uiHitTest(ui: *Ui, x: i32, y: i32) ?u16 {
    var i: usize = 0;
    while (i < ui.widget_count) : (i += 1) {
        if ((ui.widgets[i].flags & 4) != 0) continue;
        const w = ui.widgets[i];
        if (w.w <= 0 or w.h <= 0) continue;
        if (x >= w.x and x < w.x + w.w and y >= w.y and y < w.y + w.h) {
            return w.id;
        }
    }
    return null;
}

fn i32u32(v: i32) u32 {
    if (v < 0) return 0;
    return @intCast(u32, v);
}

fn putU32(out: []u8, p: usize, v: u32) usize {
    var tmp: [12]u8 = undefined;
    var len: usize = 0;
    if (v == 0) {
        tmp[0] = '0';
        len = 1;
    } else {
        var x = v;
        while (x > 0) {
            tmp[len] = '0' + @intCast(u8, x % 10);
            len += 1;
            x = x / 10;
        }
    }
    var i: usize = 0;
    while (i < len and p + i < out.len) : (i += 1) {
        out[p + i] = tmp[len - 1 - i];
    }
    return p + i;
}

fn putStr(out: []u8, p: usize, s: []const u8) usize {
    var i: usize = 0;
    while (i < s.len and p + i < out.len) : (i += 1) {
        out[p + i] = s[i];
    }
    return p + i;
}

fn kindStr(k: WidgetKind) []const u8 {
    if (k == .panel) return "panel";
    if (k == .label) return "label";
    if (k == .button) return "button";
    if (k == .edit) return "edit";
    if (k == .list) return "list";
    if (k == .textarea) return "textarea";
    if (k == .scrollbar) return "scrollbar";
    if (k == .tabs) return "tabs";
    if (k == .splitter) return "splitter";
    return "?";
}

// Widget tree dump: one declaration-order line per widget,
// `id=<id> kind=<kind> x=<x> y=<y> w=<w> h=<h>` + newline.
pub fn uiDumpTree(ui: *Ui, out: []u8) usize {
    var p: usize = 0;
    var i: usize = 0;
    while (i < ui.widget_count) : (i += 1) {
        const w = ui.widgets[i];
        p = putStr(out, p, "id=");
        p = putU32(out, p, @intCast(u32, w.id));
        p = putStr(out, p, " kind=");
        p = putStr(out, p, kindStr(w.kind));
        p = putStr(out, p, " x=");
        p = putU32(out, p, i32u32(w.x));
        p = putStr(out, p, " y=");
        p = putU32(out, p, i32u32(w.y));
        p = putStr(out, p, " w=");
        p = putU32(out, p, i32u32(w.w));
        p = putStr(out, p, " h=");
        p = putU32(out, p, i32u32(w.h));
        if (p < out.len) {
            out[p] = 10;
            p += 1;
        }
    }
    return p;
}

fn hexLower(v: u8) u8 {
    var n = v & 15;
    if (n < 10) return '0' + n;
    return 'a' + (n - 10);
}

// Token cell grid dump (design §6.1 "token cell grid" hook): row-major, two
// hex digits per cell (fg then bg semantic token), trailing "00" pairs trimmed,
// newline per row.
pub fn uiDumpTokens(ui: *Ui, out: []u8) usize {
    var p: usize = 0;
    var y: u16 = 0;
    while (y < ui.rows) : (y += 1) {
        if (p >= out.len) break;
        const row_start = p;
        const base: usize = @intCast(usize, y) * @intCast(usize, ui.cols);
        var x: u16 = 0;
        while (x < ui.cols) : (x += 1) {
            if (p + 1 >= out.len) break;
            const c = ui.front[base + @intCast(usize, x)];
            out[p] = hexLower(c.fg);
            out[p + 1] = hexLower(c.bg);
            p += 2;
        }
        while (p > row_start and out[p - 2] == '0' and out[p - 1] == '0') {
            p -= 2;
        }
        if (p < out.len) {
            out[p] = 10;
            p += 1;
        }
    }
    return p;
}

// Resize clamp (design §6.1): clamp u32 dimensions to the 80x25 floor and
// 100x40 ceiling, then store into the u16 cols/rows fields.
pub fn uiResize(ui: *Ui, cols: u32, rows: u32) void {
    var c = cols;
    var r = rows;
    if (c < RESIZE_MIN_COLS) c = RESIZE_MIN_COLS;
    if (c > RESIZE_MAX_COLS) c = RESIZE_MAX_COLS;
    if (r < RESIZE_MIN_ROWS) r = RESIZE_MIN_ROWS;
    if (r > RESIZE_MAX_ROWS) r = RESIZE_MAX_ROWS;
    ui.cols = @intCast(u16, c);
    ui.rows = @intCast(u16, r);
    ui.dirty_all = true;
}

// ---- Task 3: dirty diff, frame skip, and vertical scroll ------------------

fn cellEq(a: Cell, b: Cell) bool {
    return a.ch == b.ch and a.fg == b.fg and a.bg == b.bg and a.attr == b.attr;
}

const Rect = struct { x0: i32, y0: i32, x1: i32, y1: i32 };

fn clipRect(ui: *Ui, x: i32, y: i32, w: i32, h: i32) Rect {
    const cols: i32 = @intCast(i32, ui.cols);
    const rows: i32 = @intCast(i32, ui.rows);
    var r = Rect{ .x0 = x, .y0 = y, .x1 = x + w, .y1 = y + h };
    if (r.x0 < 0) r.x0 = 0;
    if (r.y0 < 0) r.y0 = 0;
    if (r.x1 < 0) r.x1 = 0;
    if (r.y1 < 0) r.y1 = 0;
    if (r.x0 > cols) r.x0 = cols;
    if (r.y0 > rows) r.y0 = rows;
    if (r.x1 > cols) r.x1 = cols;
    if (r.y1 > rows) r.y1 = rows;
    if (r.x1 < r.x0) r.x1 = r.x0;
    if (r.y1 < r.y0) r.y1 = r.y0;
    return r;
}

fn shiftRow(cells: []Cell, cols: usize, rect: Rect, dest_y: i32, dy: i32) void {
    const src_y = dest_y - dy;
    const dest_base: usize = @intCast(usize, dest_y) * cols;
    const exposed = src_y < rect.y0 or src_y >= rect.y1;
    var src_base: usize = 0;
    if (!exposed) src_base = @intCast(usize, src_y) * cols;
    var x: i32 = rect.x0;
    while (x < rect.x1) : (x += 1) {
        const xi: usize = @intCast(usize, x);
        if (exposed) {
            cells[dest_base + xi] = zeroCell();
        } else {
            cells[dest_base + xi] = cells[src_base + xi];
        }
    }
}

// Shift one ghost in place. Iteration order avoids reading a row already
// overwritten: down (dy > 0) walks dest bottom-up, up (dy < 0) top-down.
fn shiftGhost(cells: []Cell, cols: usize, rect: Rect, dy: i32) void {
    if (dy > 0) {
        var y: i32 = rect.y1 - 1;
        while (y >= rect.y0) {
            shiftRow(cells, cols, rect, y, dy);
            if (y == rect.y0) break;
            y -= 1;
        }
    } else if (dy < 0) {
        var y: i32 = rect.y0;
        while (y < rect.y1) : (y += 1) {
            shiftRow(cells, cols, rect, y, dy);
        }
    }
}

fn cellChanged(ui: *Ui, idx: usize, x: i32, y: i32, all: bool, force: bool, f: Rect) bool {
    if (all) return true;
    if (force and x >= f.x0 and x < f.x1 and y >= f.y0 and y < f.y1) return true;
    return !cellEq(ui.front[idx], ui.back[idx]);
}

pub fn uiSetScroll(ui: *Ui, x: i32, y: i32, w: i32, h: i32, dy: i32) void {
    ui.scroll_x = x;
    ui.scroll_y = y;
    ui.scroll_w = w;
    ui.scroll_h = h;
    ui.scroll_dy = dy;
}

pub fn uiThemeChanged(ui: *Ui) void {
    ui.dirty_all = true;
}

// Diff/present entry point. The pending scroll is consumed here: on backend
// success both front and back ghosts shift first, then the caller/next-task
// renderer paints the new frame into `back`, the diff emits the exposed band
// (plus any changed cells), and `back` becomes the new `front`. A failed
// scroll never shifts and force-emits the whole requested rectangle. Empty
// diffs skip `begin`/`end`. No clear call, no allocation.
pub fn uiDraw(ui: *Ui, now_ms: u32) bool {
    ui.now_ms = now_ms;

    const sx = ui.scroll_x;
    const sy = ui.scroll_y;
    const sw = ui.scroll_w;
    const sh = ui.scroll_h;
    const sdy = ui.scroll_dy;
    ui.scroll_x = 0;
    ui.scroll_y = 0;
    ui.scroll_w = 0;
    ui.scroll_h = 0;
    ui.scroll_dy = 0;

    const rect = clipRect(ui, sx, sy, sw, sh);
    const cols: usize = @intCast(usize, ui.cols);
    var scrolled = false;
    var failed = false;
    if (sdy != 0 and sw > 0 and sh > 0) {
        if (ui.backend.scroll(ui.backend.ctx, sx, sy, sw, sh, sdy)) {
            scrolled = true;
            shiftGhost(ui.front[0..], cols, rect, sdy);
            shiftGhost(ui.back[0..], cols, rect, sdy);
        } else {
            failed = true;
        }
    }

    // Task 4 widget rendering paints the new frame into `back` at this point.

    var force = false;
    var f = Rect{ .x0 = 0, .y0 = 0, .x1 = 0, .y1 = 0 };
    if (scrolled) {
        f.x0 = rect.x0;
        f.x1 = rect.x1;
        if (sdy > 0) {
            f.y0 = rect.y0;
            const bottom = rect.y0 + sdy;
            f.y1 = if (bottom > rect.y1) rect.y1 else bottom;
        } else {
            f.y1 = rect.y1;
            const top = rect.y1 + sdy;
            f.y0 = if (top < rect.y0) rect.y0 else top;
        }
        force = true;
    } else if (failed) {
        f = rect;
        force = true;
    }

    const cols_i: i32 = @intCast(i32, ui.cols);
    const rows_i: i32 = @intCast(i32, ui.rows);
    var begun = false;
    var any = false;
    var y: i32 = 0;
    while (y < rows_i) : (y += 1) {
        const yb: usize = @intCast(usize, y) * cols;
        var x: i32 = 0;
        while (x < cols_i) {
            while (x < cols_i) : (x += 1) {
                const xi: usize = @intCast(usize, x);
                if (cellChanged(ui, yb + xi, x, y, ui.dirty_all, force, f)) break;
            }
            if (x >= cols_i) break;
            const run_start = x;
            while (x < cols_i) : (x += 1) {
                const xi: usize = @intCast(usize, x);
                if (!cellChanged(ui, yb + xi, x, y, ui.dirty_all, force, f)) break;
            }
            const run_end = x;
            if (!begun) {
                _ = ui.backend.begin(ui.backend.ctx);
                begun = true;
            }
            const start: usize = yb + @intCast(usize, run_start);
            const end: usize = yb + @intCast(usize, run_end);
            ui.backend.draw(ui.backend.ctx, @intCast(u32, run_start), @intCast(u32, y), ui.back[start..end]);
            any = true;
        }
    }
    if (begun) _ = ui.backend.end(ui.backend.ctx);

    const total: usize = cols * @intCast(usize, ui.rows);
    var i: usize = 0;
    while (i < total) : (i += 1) {
        ui.front[i] = ui.back[i];
    }

    ui.dirty_all = false;
    return any;
}
