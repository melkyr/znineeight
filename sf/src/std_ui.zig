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
const std_cell = @import("std_cell.zig");
const std_flow = @import("std_flow.zig");
const std_present = @import("std_present.zig");
const std_ui_keys = @import("std_ui_keys.zig");

pub const Cell = std_cell.Cell;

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

// Semantic token range (0..15). `bright` (15) stays valid but reserved: app
// chrome never emits it. Backends reject anything outside this range before
// touching the palette instead of silently masking with `& 15`.
pub const THEME_TOKEN_COUNT: u8 = 16;

pub fn themeTokenValid(token: u8) bool {
    return token < THEME_TOKEN_COUNT;
}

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
    progress,
    table,
    tree,
    pager,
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


pub const ProgressModel = struct {
    kind: u8,
    mode: u8,
    label: []const u8,
    value: u64,
    total: u64,
    rate_bps: u32,
    cancel_fn: fn (*void) void,
    ctx: *void,
};

pub const TableModel = struct {
    kind: u8,
    sort_dir: u8,
    col_count: u8,
    source: ItemSource,
    widths: [8]u16,
    aligns: [8]u8,
    sort_col: i16,
    selected: u32,
    top_row: u32,
    headers: [8][]const u8,
};

pub const TreeError = error{ OutOfMemory, Malformed };

pub const TreeSource = struct {
    ctx: *void,
    row_count_fn: fn (*void) u32,
    render_row_fn: fn (*void, u32, []u8) TreeError!u32,
    depth_fn: fn (*void, u32) u32,
    has_children_fn: fn (*void, u32) bool,
    expanded_fn: fn (*void, u32) bool,
    toggle_fn: fn (*void, u32) void,
};

pub const TreeModel = struct {
    kind: u8,
    err: bool,
    source: TreeSource,
    selected: u32,
    top_row: u32,
};

pub const PagerModel = struct {
    kind: u8,
    mode: u8,
    rows: u16,
    measure: u16,
    doc: *const std_flow.Doc,
    lines: []const std_flow.Line,
    pages: []const std_flow.PageRange,
    offset: u32,
    top_line: u32,
    page_index: u32,
    selected_run: u32,
};

pub const PROGRESS_DETERMINATE: u8 = 0;
pub const PROGRESS_INDETERMINATE: u8 = 1;
pub const PAGER_SCROLL: u8 = 0;
pub const PAGER_PAGE: u8 = 1;
pub const PAGER_NO_RUN: u32 = 0xFFFFFFFF;
pub const TABLE_SORT_NONE: u8 = 0;
pub const TABLE_SORT_ASC: u8 = 1;
pub const TABLE_SORT_DESC: u8 = 2;

fn pagerLineIsContent(lines: []const std_flow.Line, line: u32) bool {
    if (line >= @intCast(u32, lines.len)) return false;
    const f = lines[@intCast(usize, line)].flags;
    return (f & (std_flow.FLAG_SYNTHETIC | std_flow.FLAG_PAGEBREAK)) == 0;
}

fn pagerNextContentLine(lines: []const std_flow.Line, line_in: u32) u32 {
    if (lines.len == 0) return 0;
    var line = line_in;
    if (line >= @intCast(u32, lines.len)) line = @intCast(u32, lines.len - 1);
    if (pagerLineIsContent(lines, line)) return line;
    var i: usize = @intCast(usize, line) + 1;
    while (i < lines.len) : (i += 1) {
        const f = lines[i].flags;
        if ((f & (std_flow.FLAG_SYNTHETIC | std_flow.FLAG_PAGEBREAK)) == 0) return @intCast(u32, i);
    }
    i = @intCast(usize, line);
    while (i > 0) {
        i -= 1;
        const f = lines[i].flags;
        if ((f & (std_flow.FLAG_SYNTHETIC | std_flow.FLAG_PAGEBREAK)) == 0) return @intCast(u32, i);
    }
    return line;
}

fn pagerCountRuns(lines: []const std_flow.Line) u32 {
    var total: u32 = 0;
    var i: usize = 0;
    while (i < lines.len) : (i += 1) {
        total += @intCast(u32, lines[i].runs.len);
    }
    return total;
}

pub fn pagerRestore(m: *PagerModel) void {
    if (m.lines.len == 0 or m.pages.len == 0) {
        m.offset = 0;
        m.top_line = 0;
        m.page_index = 0;
        m.selected_run = PAGER_NO_RUN;
        return;
    }
    const total = std_flow.lineOffset(m.lines, @intCast(u32, m.lines.len));
    if (m.offset > total) m.offset = total;
    var line = std_flow.offsetLine(m.lines, m.offset);
    line = pagerNextContentLine(m.lines, line);
    if (m.selected_run != PAGER_NO_RUN) {
        const total_runs = pagerCountRuns(m.lines);
        if (m.selected_run >= total_runs) m.selected_run = PAGER_NO_RUN;
    }
    var containing: u32 = 0;
    var found = false;
    var i: usize = 0;
    while (i < m.pages.len) : (i += 1) {
        const pg = m.pages[i];
        if (line >= pg.start_line and line < pg.end_line) {
            containing = @intCast(u32, i);
            found = true;
            break;
        }
    }
    if (!found) {
        i = 0;
        while (i < m.pages.len) : (i += 1) {
            const pg = m.pages[i];
            if (m.offset >= pg.start_offset and m.offset < pg.end_offset) {
                containing = @intCast(u32, i);
                found = true;
                break;
            }
        }
    }
    if (!found) containing = 0;
    if (m.mode == PAGER_PAGE) {
        m.page_index = containing;
        m.top_line = m.pages[@intCast(usize, containing)].start_line;
    } else {
        m.top_line = line;
        m.page_index = containing;
    }
}

// Input modifiers (design §6.1). Bits outside this mask are ignored.

pub const MOD_SHIFT: u8 = 1;
pub const MOD_CTRL: u8 = 2;
pub const MOD_ALT: u8 = 4;
pub const MOD_META: u8 = 8;

// UiEvent.code values for UiEventKind.key. Printable input arrives on `.char`.
pub const KEY_BACKSPACE: u16 = 8;
pub const KEY_TAB: u16 = 9;
pub const KEY_ENTER: u16 = 13;
pub const KEY_ESC: u16 = 27;
pub const KEY_DELETE: u16 = 127;
pub const KEY_LEFT: u16 = 256;
pub const KEY_RIGHT: u16 = 257;
pub const KEY_UP: u16 = 258;
pub const KEY_DOWN: u16 = 259;
pub const KEY_HOME: u16 = 260;
pub const KEY_END: u16 = 261;

pub const MAX_WIDGETS: usize = 64;
pub const UI_MAX_CELLS: usize = 4000;

pub const Ui = struct {
    backend: UiBackend,
    arena: *std_arena.Arena,
    widgets: [MAX_WIDGETS]Widget,
    states: [MAX_WIDGETS]WidgetState,
    front: [UI_MAX_CELLS]Cell,
    back: [UI_MAX_CELLS]Cell,
    widget_count: u16,
    focus: u16,
    cols: u16,
    rows: u16,
    dirty_all: bool,
    drawn: bool,
    scroll_x: i32,
    scroll_y: i32,
    scroll_w: i32,
    scroll_h: i32,
    scroll_dy: i32,
    modal_count: u8,
    modals: [2]u16,
    now_ms: u32,
    last_activity_ms: u32,
    unmapped: u32,
    unmapped_seen: [16]u32,
    unmapped_seen_n: u8,
    attention_id: u16,
    attention_on: bool,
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

fn widgetEditCap(w: *const Widget) usize {
    var cap = w.edit_cap;
    if (cap > w.edit_buf.len) cap = w.edit_buf.len;
    return cap;
}

// Edit/textarea state starts with an empty gap at the end of the app buffer.
// The initial logical length is the prefix before the first NUL (or the cap).
fn initEditState(w: *Widget, s: *WidgetState) void {
    if (w.kind != .edit and w.kind != .textarea) return;
    const cap = widgetEditCap(w);
    var n: usize = 0;
    while (n < cap and w.edit_buf[n] != 0) : (n += 1) {}
    const l: i32 = @intCast(i32, n);
    s.text_len = l;
    s.cursor = l;
    s.sel_anchor = l;
    s.gap_start = l;
    s.gap_end = l;
}

fn checkWidgetModel(w: *const Widget) void {
    if (w.kind != .progress and w.kind != .table and w.kind != .tree and w.kind != .pager) return;
    if (@ptrToInt(w.app) == 0) @panic("std_ui: widget/model kind mismatch");
    const want: u8 = @intCast(u8, @enumToInt(w.kind));
    var got: u8 = 0;
    if (w.kind == .progress) {
        const m: *const ProgressModel = @ptrCast(*const ProgressModel, w.app);
        got = m.kind;
    } else if (w.kind == .table) {
        const m: *const TableModel = @ptrCast(*const TableModel, w.app);
        got = m.kind;
    } else if (w.kind == .tree) {
        const m: *const TreeModel = @ptrCast(*const TreeModel, w.app);
        got = m.kind;
    } else if (w.kind == .pager) {
        const m: *const PagerModel = @ptrCast(*const PagerModel, w.app);
        got = m.kind;
    }
    if (got != want) @panic("std_ui: widget/model kind mismatch");
}

const WIDGET_FLAGS_MASK: u32 = 31;

fn checkWidgetFlags(w: *const Widget) void {
    if (w.flags > WIDGET_FLAGS_MASK) @panic("std_ui: widget flags invalid");
}

pub fn uiInit(out: *Ui, backend: UiBackend, arena: *std_arena.Arena, widgets: []const Widget) void {
    out.backend = backend;
    out.arena = arena;

    var i: usize = 0;
    while (i < MAX_WIDGETS) : (i += 1) {
        out.states[i] = zeroWidgetState();
    }
    i = 0;
    while (i < UI_MAX_CELLS) : (i += 1) {
        out.front[i] = zeroCell();
        out.back[i] = zeroCell();
    }

    var n: usize = widgets.len;
    if (n > MAX_WIDGETS) n = MAX_WIDGETS;
    i = 0;
    while (i < n) : (i += 1) {
        checkWidgetFlags(&widgets[i]);
        out.widgets[i] = widgets[i];
        checkWidgetModel(&out.widgets[i]);
        initEditState(&out.widgets[i], &out.states[i]);
    }

    out.widget_count = @intCast(u16, n);
    out.focus = 0;
    out.cols = 100;
    out.rows = 40;
    out.dirty_all = false;
    out.drawn = false;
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
    out.unmapped = 0;
    out.unmapped_seen_n = 0;
    out.attention_id = 0;
    out.attention_on = false;
}

pub fn uiAdd(ui: *Ui, widget: Widget) bool {
    if (widget.flags > WIDGET_FLAGS_MASK) return false;
    if (ui.widget_count >= MAX_WIDGETS) return false;
    const idx: usize = @intCast(usize, ui.widget_count);
    ui.widgets[idx] = widget;
    checkWidgetModel(&ui.widgets[idx]);
    ui.states[idx] = zeroWidgetState();
    initEditState(&ui.widgets[idx], &ui.states[idx]);
    ui.widget_count += 1;
    return true;
}

pub fn uiSurfaceView(ui: *Ui, out: *std_cell.Surface) void {
    const total: usize = @intCast(usize, ui.cols) * @intCast(usize, ui.rows);
    out.cols = ui.cols;
    out.rows = ui.rows;
    out.front = ui.front[0..total];
    out.back = ui.back[0..total];
    out.generation = 0;
    out.force_all = ui.dirty_all;
    out.force_count = 0;
    var i: usize = 0;
    while (i < std_cell.FORCE_MAX_RECTS) : (i += 1) {
        out.force_rects[i] = std_cell.Rect{ .x = 0, .y = 0, .w = 0, .h = 0 };
    }
}

pub fn uiDumpCells(ui: *Ui, out: []u8) usize {
    var surface: std_cell.Surface = undefined;
    uiSurfaceView(ui, &surface);
    return std_cell.surfaceDumpCells(&surface, out);
}

pub fn uiResetDirty(ui: *Ui) void {
    ui.dirty_all = false;
}

// ---- Task 2: dock layout, hit-test, tree/token dumps, resize ---------------

// Dock solver constants (design §6.1): pane minimum 20x3; below that the pane
// is omitted (a one-row muted "pane too small" stub is a Task 3 draw concern).
// Resize clamps to the 80x25 floor and 100x40 ceiling before the u16 store.
// The bounds are public so the app-common ui_geom fit helper mirrors the exact
// same grid: geometry and resize can never disagree about the supported range.
const PANE_MIN_W: i32 = 20;
const PANE_MIN_H: i32 = 3;
pub const RESIZE_MIN_COLS: u32 = 80;
pub const RESIZE_MIN_ROWS: u32 = 25;
pub const RESIZE_MAX_COLS: u32 = 100;
pub const RESIZE_MAX_ROWS: u32 = 40;

fn clampDim(want: i32, avail: i32) i32 {
    var v = want;
    if (v < 0) v = 0;
    if (v > avail) v = avail;
    return v;
}

// An omitted panel gets a one-row muted stub at its dock edge. The stub is
// non-consuming: layout continues from the untouched remaining rect.
fn setPaneStub(w: *Widget, dock: Dock, rx: i32, ry: i32, rw: i32, rh: i32) void {
    if (rw <= 0 or rh <= 0) return;
    w.x = rx;
    w.w = rw;
    w.h = 1;
    if (dock == .bottom) {
        w.y = ry + rh - 1;
    } else {
        w.y = ry;
    }
}

// One-pass dock solver in declaration order per edge: top, bottom, left,
// right, fill. No flexbox. i32 math, clamped, no overflow. Hidden widgets
// (flag bit 4) are excluded. `want_w`/`want_h` size the top/bottom (height)
// and left/right (width); fill takes the remainder. A `panel` whose rect is
// below 20x3 consumes no layout space but keeps a one-row stub at its dock
// edge; hit-testing ignores its short rect.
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
            setPaneStub(&ui.widgets[i], .top, rx, ry, rw, rh);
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
            setPaneStub(&ui.widgets[i], .bottom, rx, ry, rw, rh);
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
            setPaneStub(&ui.widgets[i], .left, rx, ry, rw, rh);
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
            setPaneStub(&ui.widgets[i], .right, rx, ry, rw, rh);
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
            setPaneStub(&ui.widgets[i], .fill, rx, ry, rw, rh);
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

// First widget (declaration order) whose rect contains the cell point; hidden,
// zero-rect, and short panel-stub widgets are excluded. Returns null when no
// pane owns the cell.
pub fn uiHitTest(ui: *Ui, x: i32, y: i32) ?u16 {
    var i: usize = 0;
    while (i < ui.widget_count) : (i += 1) {
        if ((ui.widgets[i].flags & 4) != 0) continue;
        const w = ui.widgets[i];
        if (w.w <= 0 or w.h <= 0) continue;
        if (w.kind == .panel and w.h < PANE_MIN_H) continue;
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
    if (k == .progress) return "progress";
    if (k == .table) return "table";
    if (k == .tree) return "tree";
    if (k == .pager) return "pager";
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

// Token cell grid dump (design §6.1 "token cell grid" hook): row-major, two
// hex digits per cell (fg then bg semantic token), trailing "00" pairs trimmed,
// newline per row.
pub fn uiDumpTokens(ui: *Ui, out: []u8) usize {
    var surface: std_cell.Surface = undefined;
    uiSurfaceView(ui, &surface);
    return std_cell.surfaceDumpTokens(&surface, out);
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

// std_cell exposed scroll rows use its shared `ch=' '` blank convention. The
// legacy std_ui grid keeps `ch=0` blanks, so restore those cells after the
// shared ghost shift without changing any shifted content.
fn zeroScrollExposed(ui: *Ui, rect: Rect, dy: i32) void {
    if (dy == 0 or rect.x1 <= rect.x0 or rect.y1 <= rect.y0) return;
    var y0: i32 = rect.y0;
    var y1: i32 = rect.y1;
    if (dy > 0) {
        const bottom = rect.y0 + dy;
        y1 = if (bottom > rect.y1) rect.y1 else bottom;
    } else {
        const top = rect.y1 + dy;
        y0 = if (top < rect.y0) rect.y0 else top;
    }
    const cols: usize = @intCast(usize, ui.cols);
    var y: i32 = y0;
    while (y < y1) : (y += 1) {
        const base: usize = @intCast(usize, y) * cols;
        var x: i32 = rect.x0;
        while (x < rect.x1) : (x += 1) {
            const idx: usize = base + @intCast(usize, x);
            ui.front[idx] = zeroCell();
            ui.back[idx] = zeroCell();
        }
    }
}

const LegacySink = struct {
    ui: *Ui,
    begun: bool,
    any: bool,
    pending: bool,
    p_x: i32,
    p_y: i32,
    p_end: i32,
};

// Legacy `UiBackend.draw` takes one contiguous changed run per row regardless
// of style transitions. std_cell splits runs at style boundaries, so coalesce
// adjacent row runs back into one callback to keep the legacy path identical.
fn legacyFlush(st: *LegacySink) void {
    if (!st.pending) return;
    if (!st.begun) {
        _ = st.ui.backend.begin(st.ui.backend.ctx);
        st.begun = true;
    }
    const cols: usize = @intCast(usize, st.ui.cols);
    const base: usize = @intCast(usize, st.p_y) * cols;
    const start: usize = base + @intCast(usize, st.p_x);
    const end: usize = base + @intCast(usize, st.p_end);
    st.ui.backend.draw(st.ui.backend.ctx, @intCast(u32, st.p_x), @intCast(u32, st.p_y), st.ui.back[start..end]);
    st.any = true;
    st.pending = false;
}

fn legacyRunFn(ctx: *void, run: *const std_cell.Run) bool {
    const st: *LegacySink = @ptrCast(*LegacySink, ctx);
    const rx: i32 = @intCast(i32, run.x);
    const ry: i32 = @intCast(i32, run.y);
    const rend: i32 = rx + @intCast(i32, run.len);
    if (st.pending and st.p_y == ry and st.p_end == rx) {
        st.p_end = rend;
        return true;
    }
    legacyFlush(st);
    st.pending = true;
    st.p_x = rx;
    st.p_y = ry;
    st.p_end = rend;
    return true;
}

fn legacyRectFn(ctx: *void, rect: *const std_cell.Rect) bool {
    _ = ctx;
    _ = rect;
    return true;
}

pub fn uiSetScroll(ui: *Ui, x: i32, y: i32, w: i32, h: i32, dy: i32) void {
    ui.scroll_x = x;
    ui.scroll_y = y;
    ui.scroll_w = w;
    ui.scroll_h = h;
    ui.scroll_dy = dy;
}

pub fn uiSetAttention(ui: *Ui, id: u16, on: bool) void {
    ui.attention_id = id;
    ui.attention_on = on;
}

pub fn uiThemeChanged(ui: *Ui) void {
    ui.dirty_all = true;
}

// Diff/present entry point. The pending scroll is consumed here: on backend
// success both front and back ghosts shift first, then the caller/next-task
// renderer paints the new frame into `back`, the diff emits the exposed band
// (plus any changed cells), and `back` becomes the new `front`. A failed
// scroll never shifts and force-emits the whole requested rectangle. When
// `dirty_all` is set the pending scroll is consumed without a backend scroll,
// so a theme/resize full redraw is never combined with a shift. Panel chrome is
// painted at cell granularity into `back` (distinct frame/gutter tokens); the
// first frame and dirty_all frames additionally emit matching `UiBackend.rect`
// strips after the cell pass. Empty diffs skip `begin`/`end`. No clear call, no
// allocation.
pub fn uiDraw(ui: *Ui, now_ms: u32) bool {
    const first_frame = !ui.drawn;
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
    var surface: std_cell.Surface = undefined;
    uiSurfaceView(ui, &surface);
    if (!ui.dirty_all and sdy != 0 and sw > 0 and sh > 0) {
        if (ui.backend.scroll(ui.backend.ctx, sx, sy, sw, sh, sdy)) {
            _ = std_cell.surfaceScroll(&surface, sx, sy, sw, sh, sdy, 0);
            zeroScrollExposed(ui, rect, sdy);
        } else {
            std_cell.surfaceInvalidate(&surface, rect.x0, rect.y0, rect.x1 - rect.x0, rect.y1 - rect.y0);
        }
    }

    // Paint the new frame into `back` after any successful ghost shift. The
    // renderer always writes absolute positions, so content that differs from
    // a pure shift is never shifted a second time.
    paintFrame(ui);

    var st = LegacySink{
        .ui = ui,
        .begun = false,
        .any = false,
        .pending = false,
        .p_x = 0,
        .p_y = 0,
        .p_end = 0,
    };
    const diff_sink = std_cell.DiffSink{
        .ctx = @ptrCast(*void, &st),
        .run_fn = legacyRunFn,
        .rect_fn = legacyRectFn,
    };
    _ = std_cell.surfaceDiffEmit(&surface, &diff_sink);
    legacyFlush(&st);

    // Backend frame/gutter strips come after the cell emission so they repeat
    // (not erase) the chrome cells. Only full-redraw frames carry them; the
    // cell-level chrome already keeps incremental frames correct.
    if (ui.widget_count > 0 and (ui.dirty_all or first_frame)) {
        if (!st.begun) {
            _ = ui.backend.begin(ui.backend.ctx);
            st.begun = true;
        }
        paintChromeRects(ui);
    }
    if (st.begun) _ = ui.backend.end(ui.backend.ctx);

    std_cell.surfaceCommit(&surface);
    ui.dirty_all = false;
    ui.drawn = true;
    return st.any;
}

// Shared retained-surface draw path. The caller supplies a `CellSink` whose
// scroll callback owns both the backend shift and the single `Surface` array
// shift (or invalidates on failure), and whose present callback consumes the
// semantic-token surface. `std_ui` itself paints `back`, restores its legacy
// `ch=0` exposed-scroll blanks, commits `back` to `front`, and updates the
// dirty/drawn flags; dumps continue to read the same semantic front grid.
pub fn uiDrawShared(ui: *Ui, now_ms: u32, sink: *const std_present.CellSink) bool {
    ui.now_ms = now_ms;
    const present_sink = sink.*;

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
    var surface: std_cell.Surface = undefined;
    uiSurfaceView(ui, &surface);
    if (!ui.dirty_all and sdy != 0 and sw > 0 and sh > 0) {
        if (present_sink.scroll_fn(present_sink.ctx, &surface, sx, sy, sw, sh, sdy)) {
            zeroScrollExposed(ui, rect, sdy);
        }
    }

    paintFrame(ui);
    const presented = present_sink.present_fn(present_sink.ctx, &surface);
    std_cell.surfaceCommit(&surface);

    ui.dirty_all = false;
    ui.drawn = true;
    return presented;
}

// ---- Task 4: widget renderer, input, focus, and modality -------------------

fn idxOfId(ui: *Ui, id: u16) ?usize {
    var i: usize = 0;
    while (i < ui.widget_count) : (i += 1) {
        if (ui.widgets[i].id == id) return i;
    }
    return null;
}

// The active edit/textarea target for clipboard commands. Hidden, disabled, and
// unfocused widgets never consume the selection clipboard.
fn focusedEdit(ui: *Ui) ?usize {
    const i = idxOfId(ui, ui.focus) orelse return null;
    const w = &ui.widgets[i];
    if (isHidden(w) or isDisabled(w)) return null;
    if (w.kind != .edit and w.kind != .textarea) return null;
    if (!ui.states[i].focused) return null;
    return i;
}

fn topModalId(ui: *Ui) u16 {
    if (ui.modal_count == 0) return 0;
    return ui.modals[ui.modal_count - 1];
}

fn inModal(ui: *Ui, idx: usize, root: u16) bool {
    var cur: u16 = ui.widgets[idx].id;
    var guard: u16 = 0;
    while (guard < MAX_WIDGETS) : (guard += 1) {
        if (cur == root) return true;
        var found = false;
        var par: u16 = 0;
        var j: usize = 0;
        while (j < ui.widget_count) : (j += 1) {
            if (ui.widgets[j].id == cur) {
                par = ui.widgets[j].parent;
                found = true;
                break;
            }
        }
        if (!found or par == 0) return false;
        cur = par;
    }
    return false;
}

fn isHidden(w: *const Widget) bool {
    return (w.flags & 4) != 0;
}

fn isDisabled(w: *const Widget) bool {
    return (w.flags & 16) != 0;
}

fn isFocusable(w: *const Widget) bool {
    return (w.flags & 1) != 0 and !isHidden(w) and !isDisabled(w);
}

// With a modal open, pointer input may only reach the top modal subtree.
fn pointerAllowed(ui: *Ui, idx: usize) bool {
    if (ui.modal_count == 0) return true;
    return inModal(ui, idx, topModalId(ui));
}

fn clearFocusFlags(ui: *Ui) void {
    var i: usize = 0;
    while (i < MAX_WIDGETS) : (i += 1) {
        ui.states[i].focused = false;
    }
}

fn setFocus(ui: *Ui, id: u16, now: u32) void {
    clearFocusFlags(ui);
    ui.focus = id;
    var idx = idxOfId(ui, id);
    if (idx) |i| {
        if (isFocusable(&ui.widgets[i])) ui.states[i].focused = true;
    }
    ui.last_activity_ms = now;
}

fn nextFocusable(ui: *Ui, cur: u16, dir: i32, modal: bool, root: u16) u16 {
    var list: [MAX_WIDGETS]u16 = undefined;
    var n: usize = 0;
    var found: usize = 0;
    var have = false;
    var i: usize = 0;
    while (i < ui.widget_count) : (i += 1) {
        if (!isFocusable(&ui.widgets[i])) continue;
        if (modal and !inModal(ui, i, root)) continue;
        list[n] = ui.widgets[i].id;
        if (ui.widgets[i].id == cur) {
            found = n;
            have = true;
        }
        n += 1;
    }
    if (n == 0) return cur;
    var pos: usize = 0;
    if (!have) {
        pos = if (dir < 0) n - 1 else 0;
    } else if (dir < 0) {
        pos = if (found == 0) n - 1 else found - 1;
    } else {
        pos = if (found + 1 >= n) 0 else found + 1;
    }
    return list[pos];
}

fn doTab(ui: *Ui, dir: i32, now: u32) bool {
    const modal = ui.modal_count > 0;
    const root = topModalId(ui);
    const nid = nextFocusable(ui, ui.focus, dir, modal, root);
    setFocus(ui, nid, now);
    return true;
}

fn editMoveLeft(w: *Widget, s: *WidgetState) bool {
    if (s.cursor <= 0) return false;
    s.gap_start -= 1;
    s.gap_end -= 1;
    w.edit_buf[@intCast(usize, s.gap_end)] = w.edit_buf[@intCast(usize, s.gap_start)];
    s.cursor -= 1;
    return true;
}

fn editMoveRight(w: *Widget, s: *WidgetState) bool {
    if (s.cursor >= s.text_len) return false;
    w.edit_buf[@intCast(usize, s.gap_start)] = w.edit_buf[@intCast(usize, s.gap_end)];
    s.gap_start += 1;
    s.gap_end += 1;
    s.cursor += 1;
    return true;
}

fn editSetCursor(w: *Widget, s: *WidgetState, pos: i32) void {
    var target = pos;
    if (target < 0) target = 0;
    if (target > s.text_len) target = s.text_len;
    while (s.cursor < target) {
        if (!editMoveRight(w, s)) break;
    }
    while (s.cursor > target) {
        if (!editMoveLeft(w, s)) break;
    }
}

// Keep the block caret inside the edit viewport by scrolling horizontally.
// The edit logical text is byte-indexed; one byte maps to one column (display
// folding handles >126 separately).
fn editEnsureCaret(w: *const Widget, s: *WidgetState) void {
    var view = w.w;
    if (view <= 0) view = 1;
    if (s.scroll_x < 0) s.scroll_x = 0;
    if (s.cursor < s.scroll_x) s.scroll_x = s.cursor;
    if (s.cursor >= s.scroll_x + view) s.scroll_x = s.cursor - view + 1;
    if (s.scroll_x < 0) s.scroll_x = 0;
}

fn editSelLo(s: *const WidgetState) i32 {
    return if (s.sel_anchor < s.cursor) s.sel_anchor else s.cursor;
}

fn editSelHi(s: *const WidgetState) i32 {
    return if (s.sel_anchor > s.cursor) s.sel_anchor else s.cursor;
}

fn editBackspace(w: *Widget, s: *WidgetState) bool {
    if (s.sel_anchor != s.cursor) {
        const lo = editSelLo(s);
        const hi = editSelHi(s);
        editSetCursor(w, s, hi);
        var n = hi - lo;
        while (n > 0) : (n -= 1) {
            if (s.cursor <= 0) break;
            s.gap_start -= 1;
            s.text_len -= 1;
            s.cursor -= 1;
        }
        s.sel_anchor = s.cursor;
        return true;
    }
    if (s.cursor <= 0) return false;
    s.gap_start -= 1;
    s.text_len -= 1;
    s.cursor -= 1;
    s.sel_anchor = s.cursor;
    return true;
}

fn editDelete(w: *Widget, s: *WidgetState) bool {
    if (s.sel_anchor != s.cursor) {
        const lo = editSelLo(s);
        const hi = editSelHi(s);
        editSetCursor(w, s, hi);
        var n = hi - lo;
        while (n > 0) : (n -= 1) {
            if (s.cursor <= 0) break;
            s.gap_start -= 1;
            s.text_len -= 1;
            s.cursor -= 1;
        }
        s.sel_anchor = s.cursor;
        return true;
    }
    if (s.cursor >= s.text_len) return false;
    s.gap_end += 1;
    s.text_len -= 1;
    s.sel_anchor = s.cursor;
    return true;
}

fn editInsert(w: *Widget, s: *WidgetState, ch: u8, keep_sel: bool) bool {
    if (!keep_sel and s.sel_anchor != s.cursor) {
        _ = editDelete(w, s);
    }
    const cap = widgetEditCap(w);
    if (s.text_len >= @intCast(i32, cap)) return false;
    if (s.gap_start == s.gap_end) {
        const suffix: i32 = s.text_len - s.gap_start;
        if (s.gap_end + suffix >= @intCast(i32, cap)) return false;
        var k: i32 = suffix;
        while (k > 0) : (k -= 1) {
            w.edit_buf[@intCast(usize, s.gap_end + k)] = w.edit_buf[@intCast(usize, s.gap_end + k - 1)];
        }
        s.gap_end += 1;
    }
    w.edit_buf[@intCast(usize, s.gap_start)] = ch;
    s.gap_start += 1;
    s.text_len += 1;
    s.cursor += 1;
    s.sel_anchor = s.cursor;
    return true;
}

fn extractEdit(w: *const Widget, s: *const WidgetState, out: []u8) usize {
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
        const off = s.gap_end + (i - s.gap_start);
        if (p < out.len) {
            out[p] = w.edit_buf[@intCast(usize, off)];
            p += 1;
        }
    }
    return p;
}

// Copy the logical selection [sel_lo, sel_hi) out of the gap buffer. The
// clipboard exchange is UTF-8 bytes; the app-common adapter folds to CP1252.
// Returns null when the selection does not fit so callers fail closed instead of
// copying a truncated prefix.
fn editCopyRange(w: *const Widget, s: *const WidgetState, out: []u8) ?usize {
    const lo = editSelLo(s);
    const hi = editSelHi(s);
    const need: usize = @intCast(usize, hi - lo);
    if (need > out.len) return null;
    var p: usize = 0;
    var i = lo;
    while (i < hi) : (i += 1) {
        var off = i;
        if (i >= s.gap_start) off = s.gap_end + (i - s.gap_start);
        out[p] = w.edit_buf[@intCast(usize, off)];
        p += 1;
    }
    return p;
}


fn putCell(ui: *Ui, x: i32, y: i32, ch: u8, fg: u8, bg: u8) void {
    if (x < 0 or y < 0) return;
    const cols: i32 = @intCast(i32, ui.cols);
    const rows: i32 = @intCast(i32, ui.rows);
    if (x >= cols or y >= rows) return;
    const idx: usize = @intCast(usize, y) * @intCast(usize, ui.cols) + @intCast(usize, x);
    ui.back[idx] = Cell{ .ch = ch, .fg = fg, .bg = bg, .attr = 0 };
}

fn fillRect(ui: *Ui, x: i32, y: i32, w: i32, h: i32, fg: u8, bg: u8) void {
    var surface: std_cell.Surface = undefined;
    uiSurfaceView(ui, &surface);
    std_cell.surfaceFillRect(&surface, x, y, w, h, fg, bg);
}

fn isCombining(cp: u32) bool {
    return (cp >= 0x0300 and cp <= 0x036F) or
        (cp >= 0x1AB0 and cp <= 0x1AFF) or
        (cp >= 0x1DC0 and cp <= 0x1DFF) or
        (cp >= 0x20D0 and cp <= 0x20FF) or
        (cp >= 0xFE20 and cp <= 0xFE2F);
}

const CP_INVALID: u32 = 0xFFFFFFFF;

fn decodeUtf8(text: []const u8, pos: *usize) u32 {
    const b = text[pos.*];
    pos.* += 1;
    if (b < 0x80) return b;
    var need: usize = 0;
    var cp: u32 = 0;
    if ((b & 0xE0) == 0xC0) {
        need = 1;
        cp = b & 0x1F;
    } else if ((b & 0xF0) == 0xE0) {
        need = 2;
        cp = b & 0x0F;
    } else if ((b & 0xF8) == 0xF0) {
        need = 3;
        cp = b & 0x07;
    } else {
        return CP_INVALID;
    }
    var k: usize = 0;
    while (k < need) : (k += 1) {
        if (pos.* >= text.len) return CP_INVALID;
        const c = text[pos.*];
        if ((c & 0xC0) != 0x80) return CP_INVALID;
        cp = (cp << 6) | @intCast(u32, c & 0x3F);
        pos.* += 1;
    }
    return cp;
}

fn foldCp(ui: *Ui, cp: u32) u8 {
    if (cp >= 32 and cp <= 126) return @intCast(u8, cp);
    if (isCombining(cp)) return 0;
    // Count each distinct unmapped codepoint once per session so repainting
    // the same frame does not inflate the counter.
    const n: usize = @intCast(usize, ui.unmapped_seen_n);
    var j: usize = 0;
    while (j < n) : (j += 1) {
        if (ui.unmapped_seen[j] == cp) return '?';
    }
    if (n < 16) {
        ui.unmapped_seen[n] = cp;
        ui.unmapped_seen_n += 1;
        ui.unmapped += 1;
    }
    return '?';
}

fn drawText(ui: *Ui, x: i32, y: i32, max_w: i32, text: []const u8, fg: u8, bg: u8) i32 {
    var p: usize = 0;
    var cx = x;
    const limit = x + max_w;
    while (p < text.len and cx < limit) {
        const cp = decodeUtf8(text, &p);
        const f = foldCp(ui, cp);
        if (f != 0) {
            putCell(ui, cx, y, f, fg, bg);
            cx += 1;
        }
    }
    return cx;
}

fn foldWidth(text: []const u8) i32 {
    var p: usize = 0;
    var n: i32 = 0;
    while (p < text.len) {
        const cp = decodeUtf8(text, &p);
        if (isCombining(cp)) continue;
        n += 1;
    }
    return n;
}

fn caretVisible(ui: *Ui, s: *const WidgetState) bool {
    if (!s.focused) return false;
    if (ui.now_ms < ui.last_activity_ms) return true;
    return (ui.now_ms - ui.last_activity_ms) < 3000;
}

fn paintEdit(ui: *Ui, idx: usize) void {
    const w = &ui.widgets[idx];
    const s = &ui.states[idx];
    var fg: u8 = @enumToInt(ThemeToken.text);
    var bg: u8 = @enumToInt(ThemeToken.field);
    if (isDisabled(w)) {
        fg = @enumToInt(ThemeToken.muted);
        bg = @enumToInt(ThemeToken.panel);
    }
    fillRect(ui, w.x, w.y, w.w, w.h, fg, bg);
    var temp: [512]u8 = undefined;
    const n = extractEdit(w, s, temp[0..]);
    const lo = editSelLo(s);
    const hi = editSelHi(s);
    var vx = s.scroll_x;
    if (vx < 0) vx = 0;
    var col: i32 = 0;
    while (col < w.w) : (col += 1) {
        const pos = vx + col;
        if (pos >= @intCast(i32, n)) break;
        var ch = temp[@intCast(usize, pos)];
        if (ch < 32 or ch > 126) ch = '?';
        var cf = fg;
        var cb = bg;
        if (pos >= lo and pos < hi) {
            cf = @enumToInt(ThemeToken.surface);
            cb = @enumToInt(ThemeToken.select);
        }
        if (caretVisible(ui, s) and pos == s.cursor) {
            cf = @enumToInt(ThemeToken.surface);
            cb = @enumToInt(ThemeToken.select);
        }
        putCell(ui, w.x + col, w.y, ch, cf, cb);
    }
    const caret_col = s.cursor - vx;
    if (caretVisible(ui, s) and caret_col >= 0 and caret_col < w.w and s.cursor >= @intCast(i32, n)) {
        putCell(ui, w.x + caret_col, w.y, ' ', @enumToInt(ThemeToken.surface), @enumToInt(ThemeToken.select));
    }
}

fn paintTextarea(ui: *Ui, idx: usize) void {
    const w = &ui.widgets[idx];
    const s = &ui.states[idx];
    var fg: u8 = @enumToInt(ThemeToken.text);
    var bg: u8 = @enumToInt(ThemeToken.field);
    if (isDisabled(w)) {
        fg = @enumToInt(ThemeToken.muted);
        bg = @enumToInt(ThemeToken.panel);
    }
    fillRect(ui, w.x, w.y, w.w, w.h, fg, bg);
    var temp: [512]u8 = undefined;
    const n = extractEdit(w, s, temp[0..]);
    var cursor_line: i32 = 0;
    var cursor_col: i32 = 0;
    var q: usize = 0;
    while (q < n) : (q += 1) {
        if (q >= @intCast(usize, s.cursor)) break;
        if (temp[q] == 10) {
            cursor_line += 1;
            cursor_col = 0;
        } else {
            cursor_col += 1;
        }
    }
    var pos: usize = 0;
    var line: i32 = 0;
    var col: i32 = 0;
    while (pos < n) {
        const b = temp[pos];
        if (b == 10) {
            line += 1;
            col = 0;
            pos += 1;
            continue;
        }
        if (line >= s.scroll_y and line - s.scroll_y < w.h and col < w.w) {
            var ch = b;
            if (ch < 32 or ch > 126) ch = '?';
            var cf = fg;
            var cb = bg;
            if (caretVisible(ui, s) and @intCast(i32, pos) == s.cursor) {
                cf = @enumToInt(ThemeToken.surface);
                cb = @enumToInt(ThemeToken.select);
            }
            putCell(ui, w.x + col, w.y + (line - s.scroll_y), ch, cf, cb);
        }
        col += 1;
        pos += 1;
    }
    if (caretVisible(ui, s) and s.cursor >= @intCast(i32, n) and
        cursor_line >= s.scroll_y and cursor_line - s.scroll_y < w.h and cursor_col < w.w)
    {
        putCell(ui, w.x + cursor_col, w.y + (cursor_line - s.scroll_y), ' ',
            @enumToInt(ThemeToken.surface), @enumToInt(ThemeToken.select));
    }
}

fn itemCount(w: *const Widget) i32 {
    return @intCast(i32, w.items.count(w.items.ctx));
}

fn scrollMax(count: i32, view: i32) i32 {
    if (view <= 0) return 0;
    const m = count - view;
    return if (m > 0) m else 0;
}

fn clampScroll(v: i32, count: i32, view: i32) i32 {
    var x = v;
    if (x < 0) x = 0;
    const m = scrollMax(count, view);
    if (x > m) x = m;
    return x;
}

// Lists and scrollbars share one scroll position: top_index is authoritative,
// scroll_y mirrors it. Both are clamped to [0, count - view].
fn setScrollPos(s: *WidgetState, v: i32, count: i32, view: i32) void {
    const c = clampScroll(v, count, view);
    s.top_index = c;
    s.scroll_y = c;
}

// Keep the selected row inside the visible window; user scroll is preserved
// until the selection crosses an edge.
fn listFollow(w: *const Widget, s: *WidgetState) void {
    const count = itemCount(w);
    var view = w.h;
    if (view <= 0) view = 1;
    const max = scrollMax(count, view);
    var top = s.top_index;
    if (top < 0) top = 0;
    if (top > max) top = max;
    if (s.sel_index < top) top = s.sel_index;
    if (s.sel_index >= top + view) top = s.sel_index - view + 1;
    if (top < 0) top = 0;
    if (top > max) top = max;
    s.top_index = top;
    s.scroll_y = top;
}

fn scrollbarVertical(w: *const Widget) bool {
    return w.h >= w.w;
}

fn scrollbarView(w: *const Widget) i32 {
    if (scrollbarVertical(w)) {
        return if (w.h > 0) w.h else 1;
    }
    return if (w.w > 0) w.w else 1;
}

// Proportional thumb: length = view*view/count (at least one cell), position
// from top_index over the free track. Content that fits fills the whole track.
fn scrollbarThumb(w: *const Widget, s: *const WidgetState, pos: *i32, len: *i32) void {
    const count = itemCount(w);
    const view = scrollbarView(w);
    var t = s.top_index;
    if (t < 0) t = 0;
    const max = scrollMax(count, view);
    if (t > max) t = max;
    if (count <= view or max == 0) {
        pos.* = 0;
        len.* = view;
        return;
    }
    var tl = (view * view) / count;
    if (tl < 1) tl = 1;
    if (tl > view) tl = view;
    const span = view - tl;
    var p: i32 = 0;
    if (max > 0) p = (t * span) / max;
    if (p < 0) p = 0;
    if (p > span) p = span;
    pos.* = p;
    len.* = tl;
}

// Inverse of the thumb mapping: the pointer cell on the track selects a
// content top row.
fn scrollbarTopForPoint(w: *const Widget, px: i32, py: i32) i32 {
    const count = itemCount(w);
    const view = scrollbarView(w);
    const max = scrollMax(count, view);
    if (max == 0) return 0;
    var p = if (scrollbarVertical(w)) py - w.y else px - w.x;
    if (p < 0) p = 0;
    if (p >= view) p = view - 1;
    var tl = (view * view) / count;
    if (tl < 1) tl = 1;
    if (tl > view) tl = view;
    const span = view - tl;
    if (span <= 0) return 0;
    var top = (p * max) / span;
    if (top < 0) top = 0;
    if (top > max) top = max;
    return top;
}

fn paintList(ui: *Ui, idx: usize) void {
    const w = &ui.widgets[idx];
    const s = &ui.states[idx];
    const fg: u8 = if (isDisabled(w)) @enumToInt(ThemeToken.muted) else @enumToInt(ThemeToken.text);
    const bg: u8 = @enumToInt(ThemeToken.panel);
    fillRect(ui, w.x, w.y, w.w, w.h, fg, bg);
    const count = itemCount(w);
    var top = s.top_index;
    if (top < 0) top = 0;
    const max = scrollMax(count, w.h);
    if (top > max) top = max;
    var width: i32 = w.w;
    if (width > 100) width = 100;
    var rowbuf: [100]Cell = undefined;
    var row: i32 = 0;
    while (row < w.h) : (row += 1) {
        const index = top + row;
        if (index < 0 or index >= count) break;
        const got = w.items.render(w.items.ctx, @intCast(u32, index), rowbuf[0..@intCast(usize, width)]);
        if (got == 0) break;
        var col: i32 = 0;
        while (col < width) : (col += 1) {
            var c = rowbuf[@intCast(usize, col)];
            if (isDisabled(w)) {
                c.fg = @enumToInt(ThemeToken.muted);
                c.bg = @enumToInt(ThemeToken.panel);
            } else if (index == s.sel_index) {
                c.fg = @enumToInt(ThemeToken.surface);
                c.bg = @enumToInt(ThemeToken.select);
            }
            putCell(ui, w.x + col, w.y + row, c.ch, c.fg, c.bg);
        }
    }
}

fn paintScrollbar(ui: *Ui, idx: usize) void {
    const w = &ui.widgets[idx];
    const s = &ui.states[idx];
    fillRect(ui, w.x, w.y, w.w, w.h, @enumToInt(ThemeToken.muted), @enumToInt(ThemeToken.panel));
    if (w.w <= 0 or w.h <= 0) return;
    var pos: i32 = 0;
    var len: i32 = 1;
    scrollbarThumb(w, s, &pos, &len);
    const fg: u8 = @enumToInt(ThemeToken.surface);
    const bg: u8 = @enumToInt(ThemeToken.select);
    if (scrollbarVertical(w)) {
        var row = pos;
        const end = pos + len;
        while (row < end and row < w.h) : (row += 1) {
            var col: i32 = 0;
            while (col < w.w) : (col += 1) {
                putCell(ui, w.x + col, w.y + row, '#', fg, bg);
            }
        }
    } else {
        var col = pos;
        const end = pos + len;
        while (col < end and col < w.w) : (col += 1) {
            var row: i32 = 0;
            while (row < w.h) : (row += 1) {
                putCell(ui, w.x + col, w.y + row, '#', fg, bg);
            }
        }
    }
}

fn paintTabs(ui: *Ui, idx: usize) void {
    const w = &ui.widgets[idx];
    const s = &ui.states[idx];
    fillRect(ui, w.x, w.y, w.w, w.h, @enumToInt(ThemeToken.text), @enumToInt(ThemeToken.panel));
    var p: usize = 0;
    var ti: i32 = 0;
    var cx = w.x;
    const limit = w.x + w.w;
    while (p < w.text.len and cx < limit) {
        var e = p;
        while (e < w.text.len and w.text[e] != '|') : (e += 1) {}
        const seg = w.text[p..e];
        var fg: u8 = @enumToInt(ThemeToken.text);
        var bg: u8 = @enumToInt(ThemeToken.panel);
        if (ti == s.sel_index) {
            fg = @enumToInt(ThemeToken.surface);
            bg = @enumToInt(ThemeToken.accent2);
        }
        cx = drawText(ui, cx, w.y, limit - cx, seg, fg, bg);
        if (cx < limit) {
            putCell(ui, cx, w.y, ' ', fg, bg);
            cx += 1;
        }
        ti += 1;
        p = if (e < w.text.len) e + 1 else w.text.len;
    }
}

fn paintSplitter(ui: *Ui, idx: usize) void {
    const w = &ui.widgets[idx];
    const fg: u8 = @enumToInt(ThemeToken.muted);
    const bg: u8 = @enumToInt(ThemeToken.panel);
    fillRect(ui, w.x, w.y, w.w, w.h, fg, bg);
    if (w.h >= w.w) {
        var yy: i32 = 0;
        while (yy < w.h) : (yy += 1) {
            putCell(ui, w.x, w.y + yy, '|', fg, bg);
        }
    } else {
        var xx: i32 = 0;
        while (xx < w.w) : (xx += 1) {
            putCell(ui, w.x + xx, w.y, '-', fg, bg);
        }
    }
}

fn bufPutStr(buf: []u8, p: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and p.* < buf.len) : (i += 1) {
        buf[p.*] = s[i];
        p.* += 1;
    }
}

fn bufPutU64(buf: []u8, p: *usize, v: u64) void {
    var digits: [24]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        digits[0] = '0';
        n = 1;
    } else {
        while (x > 0) {
            digits[n] = @intCast(u8, 48 + (x % 10));
            n += 1;
            x = x / 10;
        }
    }
    var k: usize = 0;
    while (k < n and p.* < buf.len) : (k += 1) {
        buf[p.*] = digits[n - 1 - k];
        p.* += 1;
    }
}

fn drawField(ui: *Ui, x: i32, y: i32, w: i32, text: []const u8, fg: u8, bg: u8, align: u8) void {
    if (w <= 0) return;
    const tw = foldWidth(text);
    if (tw <= w) {
        var sx = x;
        if (align == 1) {
            sx = x + (w - tw) / 2;
        } else if (align == 2) {
            sx = x + (w - tw);
        }
        _ = drawText(ui, sx, y, x + w - sx, text, fg, bg);
        return;
    }
    var keep = w;
    if (w >= 3) keep = w - 3;
    var p: usize = 0;
    var cx = x;
    var drawn: i32 = 0;
    while (p < text.len and drawn < keep) {
        const cp = decodeUtf8(text, &p);
        const f = foldCp(ui, cp);
        if (f != 0) {
            putCell(ui, cx, y, f, fg, bg);
            cx += 1;
            drawn += 1;
        }
    }
    if (w >= 3) {
        var d: i32 = 0;
        while (d < 3 and cx < x + w) : (d += 1) {
            putCell(ui, cx, y, '.', fg, bg);
            cx += 1;
        }
    }
}

fn scaleFrac(part: u64, total: u64, scale: u32) u32 {
    if (total == 0) return 0;
    if (part >= total) return scale;
    var acc: u64 = 0;
    var out: u32 = 0;
    var i: u32 = 0;
    while (i < scale) : (i += 1) {
        if (acc >= total - part) {
            acc = acc - (total - part);
            out += 1;
        } else {
            acc += part;
        }
    }
    return out;
}

fn progressInfo(m: *const ProgressModel) bool {
    return m.mode == PROGRESS_INDETERMINATE or m.total == 0;
}

fn paintProgress(ui: *Ui, idx: usize) void {
    const w = &ui.widgets[idx];
    const m: *ProgressModel = @ptrCast(*ProgressModel, w.app);
    const disabled = isDisabled(w);
    var fg: u8 = @enumToInt(ThemeToken.text);
    var bg: u8 = @enumToInt(ThemeToken.panel);
    if (disabled) fg = @enumToInt(ThemeToken.muted);
    fillRect(ui, w.x, w.y, w.w, w.h, fg, bg);
    var vdisp: u64 = m.value;
    if (vdisp > m.total) vdisp = m.total;
    var pctbuf: [4]u8 = [_]u8{ ' ', ' ', ' ', '%' };
    if (progressInfo(m)) {
        pctbuf[2] = '-';
        pctbuf[3] = '-';
    } else {

        const pct = scaleFrac(vdisp, m.total, 100);
        if (pct >= 100) {
            pctbuf[0] = '1';
            pctbuf[1] = '0';
            pctbuf[2] = '0';
        } else if (pct < 10) {
            pctbuf[2] = @intCast(u8, 48 + pct);
        } else {
            pctbuf[1] = @intCast(u8, 48 + pct / 10);
            pctbuf[2] = @intCast(u8, 48 + pct % 10);
        }
    }
    var label_w = w.w;
    if (label_w > 4) label_w -= 4;
    if (label_w < 0) label_w = 0;
    drawField(ui, w.x, w.y, label_w, m.label, fg, bg, 0);
    if (w.w >= 4) {
        var c: i32 = 0;
        while (c < 4) : (c += 1) {
            putCell(ui, w.x + w.w - 4 + c, w.y, pctbuf[@intCast(usize, c)], fg, bg);
        }
    }
    if (w.h >= 2) {
        const indet = progressInfo(m);
        const filled = if (indet) w.w else @intCast(i32, scaleFrac(vdisp, m.total, @intCast(u32, w.w)));
        var col: i32 = 0;
        while (col < w.w) : (col += 1) {
            if (indet) {
                var tf: u8 = @enumToInt(ThemeToken.accent2);
                var tb: u8 = @enumToInt(ThemeToken.alt);
                if (disabled) {
                    tf = @enumToInt(ThemeToken.muted);
                    tb = @enumToInt(ThemeToken.panel);
                }
                putCell(ui, w.x + col, w.y + 1, '~', tf, tb);
            } else if (col < filled) {
                var tf: u8 = @enumToInt(ThemeToken.surface);
                var tb: u8 = @enumToInt(ThemeToken.select);
                if (disabled) {
                    tf = @enumToInt(ThemeToken.muted);
                    tb = @enumToInt(ThemeToken.panel);
                }
                putCell(ui, w.x + col, w.y + 1, '#', tf, tb);
            } else {
                putCell(ui, w.x + col, w.y + 1, '-', @enumToInt(ThemeToken.muted), bg);
            }
        }
    }
    if (w.h >= 3) {
        var info: [128]u8 = undefined;
        var p: usize = 0;
        bufPutU64(info[0..], &p, vdisp);
        bufPutStr(info[0..], &p, "/");
        bufPutU64(info[0..], &p, m.total);
        bufPutStr(info[0..], &p, " rate=");
        bufPutU64(info[0..], &p, @intCast(u64, m.rate_bps));
        bufPutStr(info[0..], &p, " B/s  [Esc] cancel");
        drawField(ui, w.x, w.y + 2, w.w, info[0..p], @enumToInt(ThemeToken.muted), bg, 0);
    }
}

fn tableCount(m: *const TableModel) u32 {
    return m.source.count(m.source.ctx);
}

fn tableEnsureVisible(m: *TableModel, count: u32, visible: u32) void {
    if (count == 0) {
        m.selected = 0;
        m.top_row = 0;
        return;
    }
    if (m.selected >= count) m.selected = count - 1;
    var max_top: u32 = 0;
    if (count > visible) max_top = count - visible;
    if (m.top_row > max_top) m.top_row = max_top;
    if (m.selected < m.top_row) m.top_row = m.selected;
    if (m.selected >= m.top_row + visible) m.top_row = m.selected - visible + 1;
    if (m.top_row > max_top) m.top_row = max_top;
}

pub fn tableCycleSort(m: *TableModel, col: i16) void {
    if (col < 0) return;
    if (col >= @intCast(i16, m.col_count)) return;
    if (m.sort_col != col) {
        m.sort_col = col;
        m.sort_dir = TABLE_SORT_ASC;
    } else if (m.sort_dir == TABLE_SORT_ASC) {
        m.sort_dir = TABLE_SORT_DESC;
    } else {
        m.sort_dir = TABLE_SORT_NONE;
        m.sort_col = -1;
    }
}

fn paintTable(ui: *Ui, idx: usize) void {
    const w = &ui.widgets[idx];
    const m: *TableModel = @ptrCast(*TableModel, w.app);
    const disabled = isDisabled(w);
    var fg: u8 = @enumToInt(ThemeToken.text);
    var bg: u8 = @enumToInt(ThemeToken.panel);
    if (disabled) fg = @enumToInt(ThemeToken.muted);
    fillRect(ui, w.x, w.y, w.w, w.h, fg, bg);
    const count = tableCount(m);
    var vis_i: i32 = w.h - 1;
    if (vis_i < 1) vis_i = 1;
    const vis: u32 = @intCast(u32, vis_i);
    tableEnsureVisible(m, count, vis);
    var hfg: u8 = @enumToInt(ThemeToken.text);
    var hbg: u8 = @enumToInt(ThemeToken.alt);
    if (disabled) hfg = @enumToInt(ThemeToken.muted);
    fillRect(ui, w.x, w.y, w.w, 1, hfg, hbg);
    var nc: usize = @intCast(usize, m.col_count);
    if (nc > 8) nc = 8;
    var ci: usize = 0;
    var cx: i32 = 0;
    while (ci < nc and cx < w.w) : (ci += 1) {
        const cw: i32 = @intCast(i32, m.widths[ci]);
        if (cw <= 0) continue;
        const sorted = m.sort_col == @intCast(i16, ci) and m.sort_dir != TABLE_SORT_NONE;
        var aw = cw;
        if (sorted and aw >= 1) aw -= 1;
        if (cx + aw > w.w) aw = w.w - cx;
        if (aw > 0) drawField(ui, w.x + cx, w.y, aw, m.headers[ci], hfg, hbg, m.aligns[ci]);
        if (sorted and cx + cw - 1 < w.w) {
            const glyph: u8 = if (m.sort_dir == TABLE_SORT_ASC) '^' else 'v';
            var ifg: u8 = @enumToInt(ThemeToken.select);
            if (disabled) ifg = @enumToInt(ThemeToken.muted);
            putCell(ui, w.x + cx + cw - 1, w.y, glyph, ifg, hbg);
        }
        cx += cw;
    }
    var rowbuf: [100]Cell = undefined;
    var width: i32 = w.w;
    if (width > 100) width = 100;
    var rr: i32 = 0;
    while (rr < w.h - 1) : (rr += 1) {
        const row_idx = m.top_row + @intCast(u32, rr);
        if (row_idx >= count) break;
        const got = m.source.render(m.source.ctx, row_idx, rowbuf[0..@intCast(usize, width)]);
        if (got == 0) break;
        var col: i32 = 0;
        while (col < width) : (col += 1) {
            var ch: u8 = ' ';
            var cf = fg;
            var cb = bg;
            if (col < @intCast(i32, got)) {
                const cell = rowbuf[@intCast(usize, col)];
                ch = cell.ch;
                cf = cell.fg;
                cb = cell.bg;
            }
            if (disabled) {
                cf = @enumToInt(ThemeToken.muted);
                cb = @enumToInt(ThemeToken.panel);
            } else if (row_idx == m.selected) {
                cf = @enumToInt(ThemeToken.surface);
                cb = @enumToInt(ThemeToken.select);
            }
            putCell(ui, w.x + col, w.y + 1 + rr, ch, cf, cb);
        }
    }
}

fn handleTableKey(ui: *Ui, idx: usize, ev: *const UiEvent) bool {
    const w = &ui.widgets[idx];
    const m: *TableModel = @ptrCast(*TableModel, w.app);
    const count = tableCount(m);
    var vis_i: i32 = w.h - 1;
    if (vis_i < 1) vis_i = 1;
    const vis: u32 = @intCast(u32, vis_i);
    var sel: i32 = @intCast(i32, m.selected);
    var moved = false;
    if (ev.code == KEY_UP) {
        if (sel > 0) sel -= 1;
        moved = true;
    } else if (ev.code == KEY_DOWN) {
        if (sel + 1 < @intCast(i32, count)) sel += 1;
        moved = true;
    } else if (ev.code == KEY_HOME) {
        sel = 0;
        moved = true;
    } else if (ev.code == KEY_END) {
        if (count > 0) sel = @intCast(i32, count - 1);
        moved = true;
    } else if (ev.code == std_ui_keys.KEY_PGUP) {
        sel -= @intCast(i32, vis);
        if (sel < 0) sel = 0;
        moved = true;
    } else if (ev.code == std_ui_keys.KEY_PGDN) {
        sel += @intCast(i32, vis);
        if (count > 0 and sel >= @intCast(i32, count)) sel = @intCast(i32, count - 1);
        moved = true;
    }
    if (!moved) return false;
    if (count == 0) {
        m.selected = 0;
        m.top_row = 0;
        return true;
    }
    if (sel < 0) sel = 0;
    if (sel >= @intCast(i32, count)) sel = @intCast(i32, count - 1);
    m.selected = @intCast(u32, sel);
    tableEnsureVisible(m, count, vis);
    return true;
}

fn treeCount(m: *const TreeModel) u32 {
    return m.source.row_count_fn(m.source.ctx);
}

fn treeEnsureVisible(m: *TreeModel, count: u32, visible: u32) void {
    if (count == 0) {
        m.selected = 0;
        m.top_row = 0;
        return;
    }
    if (m.selected >= count) m.selected = count - 1;
    var max_top: u32 = 0;
    if (count > visible) max_top = count - visible;
    if (m.top_row > max_top) m.top_row = max_top;
    if (m.selected < m.top_row) m.top_row = m.selected;
    if (m.selected >= m.top_row + visible) m.top_row = m.selected - visible + 1;
    if (m.top_row > max_top) m.top_row = max_top;
}

fn paintTree(ui: *Ui, idx: usize) void {
    const w = &ui.widgets[idx];
    const m: *TreeModel = @ptrCast(*TreeModel, w.app);
    const disabled = isDisabled(w);
    var fg: u8 = @enumToInt(ThemeToken.text);
    var bg: u8 = @enumToInt(ThemeToken.panel);
    if (disabled) fg = @enumToInt(ThemeToken.muted);
    fillRect(ui, w.x, w.y, w.w, w.h, fg, bg);
    m.err = false;
    const count = treeCount(m);
    const vis: u32 = @intCast(u32, w.h);
    treeEnsureVisible(m, count, vis);
    var labelbuf: [256]u8 = undefined;
    var rr: i32 = 0;
    while (rr < w.h) : (rr += 1) {
        const row_idx = m.top_row + @intCast(u32, rr);
        if (row_idx >= count) break;
        const y = w.y + rr;
        const selected = row_idx == m.selected;
        if (selected) fillRect(ui, w.x, y, w.w, 1, @enumToInt(ThemeToken.surface), @enumToInt(ThemeToken.select));
        var rfg = fg;
        var rbg = bg;
        if (selected and !disabled) {
            rfg = @enumToInt(ThemeToken.surface);
            rbg = @enumToInt(ThemeToken.select);
        }
        const rendered = m.source.render_row_fn(m.source.ctx, row_idx, labelbuf[0..]) catch @intCast(u32, 0xFFFFFFFF);
        if (rendered == 0xFFFFFFFF or @intCast(usize, rendered) > labelbuf.len) {
            m.err = true;
            var efg: u8 = @enumToInt(ThemeToken.attention);
            var ebg: u8 = @enumToInt(ThemeToken.panel);
            if (disabled) efg = @enumToInt(ThemeToken.muted);
            fillRect(ui, w.x, y, w.w, 1, efg, ebg);
            putCell(ui, w.x, y, '?', efg, ebg);
            continue;
        }
        const depth = m.source.depth_fn(m.source.ctx, row_idx);
        var indent_i: i32 = @intCast(i32, depth * 2);
        if (indent_i > w.w) indent_i = w.w;
        const glyph: []const u8 = if (!m.source.has_children_fn(m.source.ctx, row_idx))
            "  \""
        else if (m.source.expanded_fn(m.source.ctx, row_idx))
            "[-]"
        else
            "[+]";
        const gx = w.x + indent_i;
        _ = drawText(ui, gx, y, w.w - indent_i, glyph, rfg, rbg);
        const lx = gx + 4;
        if (lx < w.x + w.w) {
            drawField(ui, lx, y, w.x + w.w - lx, labelbuf[0..@intCast(usize, rendered)], rfg, rbg, 0);
        }
    }
}

fn handleTreeKey(ui: *Ui, idx: usize, ev: *const UiEvent) bool {
    const w = &ui.widgets[idx];
    const m: *TreeModel = @ptrCast(*TreeModel, w.app);
    const count = treeCount(m);
    const vis: u32 = @intCast(u32, w.h);
    if (count == 0) {
        m.selected = 0;
        m.top_row = 0;
        return false;
    }
    var sel: i32 = @intCast(i32, m.selected);
    var changed = true;
    if (ev.code == KEY_UP) {
        if (sel > 0) sel -= 1;
    } else if (ev.code == KEY_DOWN) {
        if (sel + 1 < @intCast(i32, count)) sel += 1;
    } else if (ev.code == KEY_HOME) {
        sel = 0;
    } else if (ev.code == KEY_END) {
        sel = @intCast(i32, count - 1);
    } else if (ev.code == std_ui_keys.KEY_PGUP) {
        sel -= @intCast(i32, vis);
        if (sel < 0) sel = 0;
    } else if (ev.code == std_ui_keys.KEY_PGDN) {
        sel += @intCast(i32, vis);
        if (sel >= @intCast(i32, count)) sel = @intCast(i32, count - 1);
    } else if (ev.code == KEY_RIGHT) {
        const row = m.selected;
        if (row < count and m.source.has_children_fn(m.source.ctx, row) and
            !m.source.expanded_fn(m.source.ctx, row))
        {
            m.source.toggle_fn(m.source.ctx, row);
            return true;
        }
        changed = false;
    } else if (ev.code == KEY_LEFT) {
        const row = m.selected;
        if (row < count and m.source.has_children_fn(m.source.ctx, row) and
            m.source.expanded_fn(m.source.ctx, row))
        {
            m.source.toggle_fn(m.source.ctx, row);
            return true;
        }
        changed = false;
    } else if (ev.code == KEY_ENTER) {
        const row = m.selected;
        if (row < count and m.source.has_children_fn(m.source.ctx, row)) {
            m.source.toggle_fn(m.source.ctx, row);
            return true;
        }
        changed = false;
    } else {
        changed = false;
    }
    if (!changed) return false;
    if (sel < 0) sel = 0;
    if (sel >= @intCast(i32, count)) sel = @intCast(i32, count - 1);
    m.selected = @intCast(u32, sel);
    treeEnsureVisible(m, count, vis);
    return true;
}

fn pagerClampPage(m: *PagerModel) void {
    if (m.pages.len == 0) {
        m.page_index = 0;
        return;
    }
    if (m.page_index >= m.pages.len) m.page_index = @intCast(u32, m.pages.len - 1);
}

fn countRunsBefore(lines: []const std_flow.Line, line_idx: u32) u32 {
    var total: u32 = 0;
    var i: usize = 0;
    var limit: usize = @intCast(usize, line_idx);
    if (limit > lines.len) limit = lines.len;
    while (i < limit) : (i += 1) {
        total += @intCast(u32, lines[i].runs.len);
    }
    return total;
}

fn pagerLineAtRow(m: *const PagerModel, row: i32) ?u32 {
    if (row < 0 or m.lines.len == 0) return null;
    const target: u32 = @intCast(u32, row);
    var rows: u32 = 0;
    if (m.mode == PAGER_PAGE) {
        if (m.pages.len == 0) return null;
        var pi: usize = @intCast(usize, m.page_index);
        if (pi >= m.pages.len) pi = m.pages.len - 1;
        const pg = m.pages[pi];
        var li: usize = @intCast(usize, pg.start_line);
        var end: usize = @intCast(usize, pg.end_line);
        if (end > m.lines.len) end = m.lines.len;
        while (li < end) : (li += 1) {
            if ((m.lines[li].flags & std_flow.FLAG_PAGEBREAK) != 0) continue;
            if (rows == target) return @intCast(u32, li);
            rows += 1;
        }
        return null;
    }
    var li: usize = @intCast(usize, m.top_line);
    if (li >= m.lines.len) li = m.lines.len - 1;
    while (li < m.lines.len) : (li += 1) {
        if ((m.lines[li].flags & std_flow.FLAG_PAGEBREAK) != 0) continue;
        if (rows == target) return @intCast(u32, li);
        rows += 1;
    }
    return null;
}

fn pagerRunAtCol(m: *const PagerModel, line_idx: u32, col: i32) ?u32 {
    if (col < 0 or line_idx >= m.lines.len) return null;
    const base = countRunsBefore(m.lines, line_idx);
    const line = m.lines[@intCast(usize, line_idx)];
    var x: i32 = 0;
    var ri: usize = 0;
    while (ri < line.runs.len) : (ri += 1) {
        const rw = foldWidth(line.runs[ri].text);
        if (col >= x and col < x + rw) return base + @intCast(u32, ri);
        x += rw;
    }
    return null;
}

fn lineQuoteFg(m: *const PagerModel, line: std_flow.Line) bool {
    if (@ptrToInt(m.doc) == 0) return false;
    if (line.block >= @intCast(u32, m.doc.blocks.len)) return false;
    return m.doc.blocks[@intCast(usize, line.block)].kind == .quote;
}

fn headingToken(line: std_flow.Line) u8 {
    const level = line.flags & std_flow.FLAG_HEADING_MASK;
    if (level == 1) return @enumToInt(ThemeToken.select);
    if (level == 2) return @enumToInt(ThemeToken.accent3);
    if (level == 3) return @enumToInt(ThemeToken.accent4);
    return @enumToInt(ThemeToken.text);
}

fn paintPager(ui: *Ui, idx: usize) void {
    const w = &ui.widgets[idx];
    const m: *PagerModel = @ptrCast(*PagerModel, w.app);
    const disabled = isDisabled(w);
    var fg: u8 = @enumToInt(ThemeToken.text);
    var bg: u8 = @enumToInt(ThemeToken.panel);
    if (disabled) fg = @enumToInt(ThemeToken.muted);
    fillRect(ui, w.x, w.y, w.w, w.h, fg, bg);
    if (w.h > 0) m.rows = @intCast(u16, w.h);
    if (m.lines.len == 0) return;
    var start_line: u32 = m.top_line;
    var end_line: u32 = @intCast(u32, m.lines.len);
    if (m.mode == PAGER_PAGE) {
        if (m.pages.len == 0) return;
        pagerClampPage(m);
        const pg = m.pages[@intCast(usize, m.page_index)];
        start_line = pg.start_line;
        end_line = pg.end_line;
        m.top_line = start_line;
    } else {
        if (m.top_line >= @intCast(u32, m.lines.len)) {
            m.top_line = @intCast(u32, m.lines.len - 1);
            start_line = m.top_line;
        }
    }
    if (end_line > @intCast(u32, m.lines.len)) end_line = @intCast(u32, m.lines.len);
    var base = countRunsBefore(m.lines, start_line);
    var li = start_line;
    var row_i: i32 = 0;
    while (li < end_line and row_i < w.h) {
        const line = m.lines[@intCast(usize, li)];
        const nruns: u32 = @intCast(u32, line.runs.len);
        if ((line.flags & std_flow.FLAG_PAGEBREAK) != 0) {
            li += 1;
            base += nruns;
            continue;
        }
        if ((line.flags & std_flow.FLAG_SYNTHETIC) != 0) {
            li += 1;
            row_i += 1;
            base += nruns;
            continue;
        }
        const y = w.y + row_i;
        const hfg = headingToken(line);
        const quote = lineQuoteFg(m, line);
        var col: i32 = 0;
        var ri: usize = 0;
        while (ri < line.runs.len and col < w.w) : (ri += 1) {
            const run = line.runs[ri];
            var rfg = hfg;
            var rbg: u8 = @enumToInt(ThemeToken.panel);
            if (quote and run.style == .normal) rfg = @enumToInt(ThemeToken.muted);
            if (run.style == .strong) {
                rfg = @enumToInt(ThemeToken.attention);
            } else if (run.style == .emph) {
                rfg = @enumToInt(ThemeToken.accent3);
            } else if (run.style == .code) {
                rfg = @enumToInt(ThemeToken.text);
                rbg = @enumToInt(ThemeToken.alt);
            } else if (run.style == .link) {
                rfg = @enumToInt(ThemeToken.link);
            }
            if (disabled) {
                rfg = @enumToInt(ThemeToken.muted);
                rbg = @enumToInt(ThemeToken.panel);
            } else if (m.selected_run != PAGER_NO_RUN and m.selected_run == base + @intCast(u32, ri)) {
                rfg = @enumToInt(ThemeToken.surface);
                rbg = @enumToInt(ThemeToken.select);
            }
            var p: usize = 0;
            while (p < run.text.len and col < w.w) {
                const cp = decodeUtf8(run.text, &p);
                const f = foldCp(ui, cp);
                if (f != 0) {
                    putCell(ui, w.x + col, y, f, rfg, rbg);
                    col += 1;
                }
            }
        }
        li += 1;
        row_i += 1;
        base += nruns;
    }
}

fn handlePagerKey(ui: *Ui, idx: usize, ev: *const UiEvent) bool {
    const w = &ui.widgets[idx];
    const m: *PagerModel = @ptrCast(*PagerModel, w.app);
    if (m.lines.len == 0) return false;
    var rows: i32 = w.h;
    if (rows < 1) rows = 1;
    if (m.mode == PAGER_PAGE) {
        if (m.pages.len == 0) return false;
        pagerClampPage(m);
        var changed = false;
        var pi: i32 = @intCast(i32, m.page_index);
        if (ev.code == KEY_DOWN or ev.code == KEY_RIGHT or ev.code == std_ui_keys.KEY_PGDN or ev.code == 32) {
            if (pi + 1 < @intCast(i32, m.pages.len)) {
                pi += 1;
                changed = true;
            }
        } else if (ev.code == KEY_UP or ev.code == KEY_LEFT or ev.code == std_ui_keys.KEY_PGUP) {
            if (pi > 0) {
                pi -= 1;
                changed = true;
            }
        } else if (ev.code == KEY_HOME) {
            if (pi != 0) {
                pi = 0;
                changed = true;
            }
        } else if (ev.code == KEY_END) {
            const last: i32 = @intCast(i32, m.pages.len - 1);
            if (pi != last) {
                pi = last;
                changed = true;
            }
        }
        if (!changed) return false;
        m.page_index = @intCast(u32, pi);
        m.top_line = m.pages[@intCast(usize, pi)].start_line;
        return true;
    }
    var top: i32 = @intCast(i32, m.top_line);
    const last: i32 = @intCast(i32, m.lines.len - 1);
    if (top > last) top = last;
    var moved = true;
    if (ev.code == KEY_DOWN) {
        top += 1;
    } else if (ev.code == KEY_UP) {
        top -= 1;
    } else if (ev.code == std_ui_keys.KEY_PGDN or ev.code == 32) {
        top += rows;
    } else if (ev.code == std_ui_keys.KEY_PGUP) {
        top -= rows;
    } else if (ev.code == KEY_HOME) {
        top = 0;
    } else if (ev.code == KEY_END) {
        top = last;
    } else {
        moved = false;
    }
    if (!moved) return false;
    if (top < 0) top = 0;
    if (top > last) top = last;
    m.top_line = @intCast(u32, top);
    return true;
}

fn paintWidget(ui: *Ui, idx: usize) void {
    const w = &ui.widgets[idx];
    if (isHidden(w)) return;
    if (w.w <= 0 or w.h <= 0) return;
    if (w.kind == .panel) {
        if (w.dock != .none and w.h < PANE_MIN_H) {
            const muted: u8 = @enumToInt(ThemeToken.muted);
            const bg: u8 = @enumToInt(ThemeToken.panel);
            fillRect(ui, w.x, w.y, w.w, w.h, muted, bg);
            _ = drawText(ui, w.x, w.y, w.w, "pane too small", muted, bg);
        } else {
            fillRect(ui, w.x, w.y, w.w, w.h, @enumToInt(ThemeToken.text), @enumToInt(ThemeToken.panel));
            paintPanelChrome(ui, idx);
        }
    } else if (w.kind == .label) {
        var fg: u8 = @enumToInt(ThemeToken.text);
        var bg: u8 = @enumToInt(ThemeToken.panel);
        if (isDisabled(w)) {
            fg = @enumToInt(ThemeToken.muted);
        } else if (ui.attention_on and w.id == ui.attention_id) {
            fg = @enumToInt(ThemeToken.attention);
            bg = @enumToInt(ThemeToken.surface);
        } else if (ui.states[idx].hover) {
            bg = @enumToInt(ThemeToken.alt);
        }
        fillRect(ui, w.x, w.y, w.w, w.h, fg, bg);
        _ = drawText(ui, w.x, w.y, w.w, w.text, fg, bg);
    } else if (w.kind == .button) {
        var fg: u8 = @enumToInt(ThemeToken.text);
        var bg: u8 = @enumToInt(ThemeToken.panel);
        if (isDisabled(w)) {
            fg = @enumToInt(ThemeToken.muted);
        } else if (ui.states[idx].pressed) {
            fg = @enumToInt(ThemeToken.surface);
            bg = @enumToInt(ThemeToken.accent2);
        } else if (ui.states[idx].focused) {
            fg = @enumToInt(ThemeToken.surface);
            bg = @enumToInt(ThemeToken.select);
        } else if (ui.states[idx].hover) {
            bg = @enumToInt(ThemeToken.alt);
        }
        fillRect(ui, w.x, w.y, w.w, w.h, fg, bg);
        const tw = foldWidth(w.text);
        var sx = w.x;
        if (w.w > tw) sx = w.x + (w.w - tw) / 2;
        _ = drawText(ui, sx, w.y, w.x + w.w - sx, w.text, fg, bg);
    } else if (w.kind == .edit) {
        paintEdit(ui, idx);
    } else if (w.kind == .textarea) {
        paintTextarea(ui, idx);
    } else if (w.kind == .list) {
        paintList(ui, idx);
    } else if (w.kind == .scrollbar) {
        paintScrollbar(ui, idx);
    } else if (w.kind == .tabs) {
        paintTabs(ui, idx);
    } else if (w.kind == .splitter) {
        paintSplitter(ui, idx);
    } else if (w.kind == .progress) {
        paintProgress(ui, idx);
    } else if (w.kind == .table) {
        paintTable(ui, idx);
    } else if (w.kind == .tree) {
        paintTree(ui, idx);
    } else if (w.kind == .pager) {
        paintPager(ui, idx);
    }
}

fn dimOutsideModal(ui: *Ui) void {
    const root = topModalId(ui);
    var mask: [MAX_WIDGETS]bool = undefined;
    var i: usize = 0;
    while (i < MAX_WIDGETS) : (i += 1) {
        if (i < ui.widget_count) {
            mask[i] = inModal(ui, i, root);
        } else {
            mask[i] = false;
        }
    }
    var y: i32 = 0;
    while (y < @intCast(i32, ui.rows)) : (y += 1) {
        var x: i32 = 0;
        while (x < @intCast(i32, ui.cols)) : (x += 1) {
            var covered = false;
            i = 0;
            while (i < ui.widget_count) : (i += 1) {
                if (!mask[i]) continue;
                const w = &ui.widgets[i];
                if (w.w > 0 and w.h > 0 and x >= w.x and x < w.x + w.w and y >= w.y and y < w.y + w.h) {
                    covered = true;
                    break;
                }
            }
            if (!covered) {
                const idx: usize = @intCast(usize, y) * @intCast(usize, ui.cols) + @intCast(usize, x);
                if (ui.back[idx].ch != 0) ui.back[idx].fg = @enumToInt(ThemeToken.muted);
            }
        }
    }
}

fn paintFrame(ui: *Ui) void {
    if (ui.widget_count == 0) return;
    const total: usize = @intCast(usize, ui.cols) * @intCast(usize, ui.rows);
    var i: usize = 0;
    while (i < total) : (i += 1) {
        ui.back[i] = Cell{
            .ch = ' ',
            .fg = @enumToInt(ThemeToken.text),
            .bg = @enumToInt(ThemeToken.surface),
            .attr = 0,
        };
    }
    i = 0;
    while (i < ui.widget_count) : (i += 1) {
        paintWidget(ui, i);
    }
    // Omitted pane stubs are non-consuming, so a fill/sibling may cover their
    // one-row rect. Paint them last to keep the muted notice visible.
    i = 0;
    while (i < ui.widget_count) : (i += 1) {
        if (ui.widgets[i].kind == .panel and ui.widgets[i].dock != .none and
            ui.widgets[i].h > 0 and ui.widgets[i].h < PANE_MIN_H)
        {
            paintWidget(ui, i);
        }
    }
    if (ui.modal_count > 0) dimOutsideModal(ui);
}

fn chromePanel(w: *const Widget) bool {
    if (isHidden(w)) return false;
    if (w.kind != .panel) return false;
    // A frame and gutter need a one-cell inset on every side. Smaller panels
    // (and the omitted-pane stubs) keep their plain body / muted notice.
    if (w.w < 3 or w.h < 3) return false;
    if (w.dock != .none and w.h < PANE_MIN_H) return false;
    return true;
}

// Chrome tokens are distinct from the panel body (`text` on `panel`): the frame
// is `panel` on `surface`, the gutter is `surface` on `panel`.
fn chromeFrameFg() u8 {
    return @enumToInt(ThemeToken.panel);
}

fn chromeFrameBg() u8 {
    return @enumToInt(ThemeToken.surface);
}

fn chromeGutterFg() u8 {
    return @enumToInt(ThemeToken.surface);
}

fn chromeGutterBg() u8 {
    return @enumToInt(ThemeToken.panel);
}

// Cell-level chrome painted into `back` after the body fill. A one-cell frame
// rings the whole rect; a one-cell gutter replaces the edge facing the
// remaining layout area so the frame and gutter stay visibly distinct.
fn paintPanelChrome(ui: *Ui, idx: usize) void {
    const w = &ui.widgets[idx];
    if (!chromePanel(w)) return;
    const ff = chromeFrameFg();
    const fb = chromeFrameBg();
    const gf = chromeGutterFg();
    const gb = chromeGutterBg();
    var x: i32 = 0;
    while (x < w.w) : (x += 1) {
        putCell(ui, w.x + x, w.y, ' ', ff, fb);
        putCell(ui, w.x + x, w.y + w.h - 1, ' ', ff, fb);
    }
    var y: i32 = 1;
    while (y < w.h - 1) : (y += 1) {
        putCell(ui, w.x, w.y + y, ' ', ff, fb);
        putCell(ui, w.x + w.w - 1, w.y + y, ' ', ff, fb);
    }
    if (w.dock == .top) {
        x = 0;
        while (x < w.w) : (x += 1) putCell(ui, w.x + x, w.y + w.h - 1, ' ', gf, gb);
    } else if (w.dock == .bottom) {
        x = 0;
        while (x < w.w) : (x += 1) putCell(ui, w.x + x, w.y, ' ', gf, gb);
    } else if (w.dock == .left) {
        y = 0;
        while (y < w.h) : (y += 1) putCell(ui, w.x + w.w - 1, w.y + y, ' ', gf, gb);
    } else if (w.dock == .right) {
        y = 0;
        while (y < w.h) : (y += 1) putCell(ui, w.x, w.y + y, ' ', gf, gb);
    }
}

// Matching thin backend rects for the frame edges and gutter. Emitted after the
// cell pass (first frame or dirty_all only) so the adapter's frame/fill cannot
// erase content: each strip repeats the same cell tokens just emitted.
fn paintChromeRects(ui: *Ui) void {
    const ff = chromeFrameFg();
    const fb = chromeFrameBg();
    const gf = chromeGutterFg();
    const gb = chromeGutterBg();
    var i: usize = 0;
    while (i < ui.widget_count) : (i += 1) {
        const w = &ui.widgets[i];
        if (!chromePanel(w)) continue;
        ui.backend.rect(ui.backend.ctx, w.x, w.y, w.w, 1, ff, fb);
        ui.backend.rect(ui.backend.ctx, w.x, w.y + w.h - 1, w.w, 1, ff, fb);
        ui.backend.rect(ui.backend.ctx, w.x, w.y, 1, w.h, ff, fb);
        ui.backend.rect(ui.backend.ctx, w.x + w.w - 1, w.y, 1, w.h, ff, fb);
        if (w.dock == .top) {
            ui.backend.rect(ui.backend.ctx, w.x, w.y + w.h - 1, w.w, 1, gf, gb);
        } else if (w.dock == .bottom) {
            ui.backend.rect(ui.backend.ctx, w.x, w.y, w.w, 1, gf, gb);
        } else if (w.dock == .left) {
            ui.backend.rect(ui.backend.ctx, w.x + w.w - 1, w.y, 1, w.h, gf, gb);
        } else if (w.dock == .right) {
            ui.backend.rect(ui.backend.ctx, w.x, w.y, 1, w.h, gf, gb);
        }
    }
}

fn deliver(ui: *Ui, idx: usize, ev: *const UiEvent) bool {
    const w = &ui.widgets[idx];
    return w.on_event(w.app, w.id, ev);
}

fn handleEditKey(ui: *Ui, idx: usize, ev: *const UiEvent, mods: u8) bool {
    const w = &ui.widgets[idx];
    const s = &ui.states[idx];
    if (isDisabled(w) or (w.flags & 2) != 0) return false;
    const shift = (mods & MOD_SHIFT) != 0;
    if (ev.code == KEY_LEFT) {
        if (s.cursor > 0) {
            _ = editMoveLeft(w, s);
            if (!shift) s.sel_anchor = s.cursor;
        }
        return true;
    }
    if (ev.code == KEY_RIGHT) {
        if (s.cursor < s.text_len) {
            _ = editMoveRight(w, s);
            if (!shift) s.sel_anchor = s.cursor;
        }
        return true;
    }
    if (ev.code == KEY_HOME) {
        editSetCursor(w, s, 0);
        if (!shift) s.sel_anchor = s.cursor;
        return true;
    }
    if (ev.code == KEY_END) {
        editSetCursor(w, s, s.text_len);
        if (!shift) s.sel_anchor = s.cursor;
        return true;
    }
    if (ev.code == KEY_BACKSPACE) return editBackspace(w, s);
    if (ev.code == KEY_DELETE) return editDelete(w, s);
    return false;
}

fn handleListKey(ui: *Ui, idx: usize, ev: *const UiEvent) bool {
    const w = &ui.widgets[idx];
    const s = &ui.states[idx];
    const count = itemCount(w);
    if (ev.code == KEY_UP) {
        if (s.sel_index > 0) s.sel_index -= 1;
        listFollow(w, s);
        return true;
    }
    if (ev.code == KEY_DOWN) {
        if (s.sel_index + 1 < count) s.sel_index += 1;
        listFollow(w, s);
        return true;
    }
    return false;
}

fn tabIndexAt(w: *const Widget, px: i32) i32 {
    var p: usize = 0;
    var ti: i32 = 0;
    var cx: i32 = 0;
    while (p < w.text.len and cx <= px) {
        var e = p;
        while (e < w.text.len and w.text[e] != '|') : (e += 1) {}
        const width = foldWidth(w.text[p..e]) + 1;
        if (px < cx + width) return ti;
        cx += width;
        ti += 1;
        p = if (e < w.text.len) e + 1 else w.text.len;
    }
    return ti;
}

fn findDefault(ui: *Ui, root: u16) u16 {
    var i: usize = 0;
    while (i < ui.widget_count) : (i += 1) {
        const w = &ui.widgets[i];
        if (isHidden(w) or isDisabled(w)) continue;
        if ((w.flags & 8) == 0) continue;
        if (!inModal(ui, i, root)) continue;
        return w.id;
    }
    return 0;
}

fn enterDefault(ui: *Ui, ev: *const UiEvent) bool {
    const root = topModalId(ui);
    const id = findDefault(ui, root);
    if (id == 0) return false;
    const idx = idxOfId(ui, id);
    if (idx) |i| {
        var e = ev.*;
        e.target = id;
        return deliver(ui, i, &e);
    }
    return false;
}

fn popModal(ui: *Ui, now: u32) void {
    if (ui.modal_count > 0) ui.modal_count -= 1;
    ui.modals[ui.modal_count] = 0;
    const modal = ui.modal_count > 0;
    const root = topModalId(ui);
    const nid = nextFocusable(ui, ui.focus, 1, modal, root);
    setFocus(ui, nid, now);
}

fn handleKey(ui: *Ui, ev: *const UiEvent, mods: u8) bool {
    if ((mods & MOD_CTRL) != 0) {
        if (focusedEdit(ui)) |ci| {
            var handled = false;
            if (ev.code == 65) {
                handled = uiSelectAll(ui);
            } else if (ev.code == 67) {
                handled = uiCopySelection(ui);
            } else if (ev.code == 88) {
                handled = uiCutSelection(ui);
            } else if (ev.code == 86) {
                handled = uiPasteClipboard(ui);
            }
            if (handled) {
                _ = deliver(ui, ci, ev);
                return true;
            }
        }
    }
    if (ev.code == KEY_TAB) {
        const dir: i32 = if ((mods & MOD_SHIFT) != 0) -1 else 1;
        return doTab(ui, dir, ev.now_ms);
    }
    if (ev.code == KEY_ESC) {
        if (ui.modal_count > 0) {
            popModal(ui, ev.now_ms);
            return true;
        }
    }
    if (ev.code == KEY_ENTER and ui.modal_count > 0) {
        return enterDefault(ui, ev);
    }
    if (idxOfId(ui, ui.focus)) |i| {
        const w = &ui.widgets[i];
        if (isHidden(w) or isDisabled(w)) return false;
        const s = &ui.states[i];
        if (!s.focused) {
            if (!deliver(ui, i, ev)) return false;
            return true;
        }
        var changed = false;
        if (w.kind == .edit) {
            changed = handleEditKey(ui, i, ev, mods);
            editEnsureCaret(w, s);
        } else if (w.kind == .textarea) {
            if (ev.code == KEY_ENTER) {
                changed = editInsert(w, s, 10, false);
            } else {
                changed = handleEditKey(ui, i, ev, mods);
            }
        } else if (w.kind == .list) {
            changed = handleListKey(ui, i, ev);
        } else if (w.kind == .progress) {
            const m: *ProgressModel = @ptrCast(*ProgressModel, w.app);
            if (ev.code == KEY_ESC or ev.code == KEY_DELETE) {
                m.cancel_fn(m.ctx);
                changed = true;
            }
        } else if (w.kind == .table) {
            changed = handleTableKey(ui, i, ev);
        } else if (w.kind == .tree) {
            changed = handleTreeKey(ui, i, ev);
        } else if (w.kind == .pager) {
            changed = handlePagerKey(ui, i, ev);
        }
        const got = deliver(ui, i, ev);
        return changed or got;
    }
    return false;
}

fn handleChar(ui: *Ui, ev: *const UiEvent, mods: u8) bool {
    _ = mods;
    if (idxOfId(ui, ui.focus)) |i| {
        const w = &ui.widgets[i];
        if (isHidden(w) or isDisabled(w) or (w.flags & 2) != 0) return false;
        const s = &ui.states[i];
        if (!s.focused) {
            return deliver(ui, i, ev);
        }
        var changed = false;
        if (w.kind == .edit or w.kind == .textarea) {
            var ch = ev.ch;
            if (ch < 32 or ch > 126) ch = '?';
            changed = editInsert(w, s, ch, false);
            if (w.kind == .edit) editEnsureCaret(w, s);
        }
        const got = deliver(ui, i, ev);
        return changed or got;
    }
    return false;
}

fn handleMouseDown(ui: *Ui, ev: *const UiEvent, mods: u8) bool {
    const hit = uiHitTest(ui, ev.x, ev.y);
    var has = false;
    var hit_id: u16 = 0;
    if (hit) |id| {
        hit_id = id;
        has = true;
    }
    var i: usize = 0;
    while (i < ui.widget_count) : (i += 1) {
        if (ui.states[i].drag_kind != 0 and pointerAllowed(ui, i)) {
            if (!has or ui.widgets[i].id != hit_id) ui.states[i].drag_kind = 0;
        }
    }
    if (!has) return false;
    if (idxOfId(ui, hit_id)) |ix| {
        if (!pointerAllowed(ui, ix)) return false;
        const w = &ui.widgets[ix];
        if (isHidden(w) or isDisabled(w)) return false;
        if (isFocusable(w)) setFocus(ui, w.id, ev.now_ms);
        const s = &ui.states[ix];
        s.pressed = true;
        s.hover = true;
        var clicks: u8 = 1;
        if (s.last_click_ms != 0 and ev.now_ms >= s.last_click_ms and
            ev.now_ms - s.last_click_ms <= 400 and s.last_click_x == ev.x and
            s.last_click_y == ev.y and s.last_click_button == ev.button)
        {
            clicks = 2;
        }
        s.last_click_ms = ev.now_ms;
        s.last_click_x = ev.x;
        s.last_click_y = ev.y;
        s.last_click_button = ev.button;
        s.drag_kind = 1;
        if (w.kind == .splitter and w.h < w.w) {
            s.drag_origin = ev.y;
        } else if (w.kind == .splitter) {
            s.drag_origin = ev.x;
        } else {
            s.drag_origin = ev.y;
        }
        s.drag_accum = 0;
        s.drag_last_ms = ev.now_ms;
        var touched = false;
        if (w.kind == .edit or w.kind == .textarea) {
            var pos = ev.x - w.x + s.scroll_x;
            if (pos < 0) pos = 0;
            if (pos > s.text_len) pos = s.text_len;
            editSetCursor(w, s, pos);
            if ((mods & MOD_SHIFT) == 0) s.sel_anchor = s.cursor;
            if (w.kind == .edit) editEnsureCaret(w, s);
        } else if (w.kind == .list) {
            const row = ev.y - w.y + s.top_index;
            const count = itemCount(w);
            if (row >= 0 and row < count) s.sel_index = row;
        } else if (w.kind == .tabs) {
            s.sel_index = tabIndexAt(w, ev.x - w.x);
        } else if (w.kind == .table) {
            const m: *TableModel = @ptrCast(*TableModel, w.app);
            const count = tableCount(m);
            if (ev.y == w.y) {
                var col: i16 = -1;
                var cx: i32 = 0;
                var ci: usize = 0;
                var nc: usize = @intCast(usize, m.col_count);
                if (nc > 8) nc = 8;
                while (ci < nc) : (ci += 1) {
                    const cw: i32 = @intCast(i32, m.widths[ci]);
                    if (ev.x >= w.x + cx and ev.x < w.x + cx + cw) {
                        col = @intCast(i16, ci);
                        break;
                    }
                    cx += cw;
                }
                if (col >= 0) {
                    tableCycleSort(m, col);
                    touched = true;
                }
            } else {
                const row = ev.y - w.y - 1 + @intCast(i32, m.top_row);
                if (row >= 0 and row < @intCast(i32, count)) {
                    m.selected = @intCast(u32, row);
                    touched = true;
                }
            }
        } else if (w.kind == .tree) {
            const m: *TreeModel = @ptrCast(*TreeModel, w.app);
            const count = treeCount(m);
            const row = ev.y - w.y + @intCast(i32, m.top_row);
            if (row >= 0 and row < @intCast(i32, count)) {
                m.selected = @intCast(u32, row);
                touched = true;
                if (clicks == 2 and m.source.has_children_fn(m.source.ctx, @intCast(u32, row))) {
                    m.source.toggle_fn(m.source.ctx, @intCast(u32, row));
                }
            }
        } else if (w.kind == .pager) {
            const m: *PagerModel = @ptrCast(*PagerModel, w.app);
            const row = ev.y - w.y;
            if (pagerLineAtRow(m, row)) |li| {
                if (pagerRunAtCol(m, li, ev.x - w.x)) |ri| {
                    m.selected_run = ri;
                } else {
                    m.selected_run = PAGER_NO_RUN;
                }
                touched = true;
            }
        }
        var e = ev.*;
        e.clicks = clicks;
        e.target = w.id;
        const got = deliver(ui, ix, &e);
        return touched or got;
    }
    return false;
}

fn handleMouseUp(ui: *Ui, ev: *const UiEvent) bool {
    var any = false;
    var i: usize = 0;
    while (i < ui.widget_count) : (i += 1) {
        if (ui.states[i].drag_kind != 0) {
            ui.states[i].drag_kind = 0;
            any = true;
        }
        if (ui.states[i].pressed) {
            ui.states[i].pressed = false;
            any = true;
        }
    }
    const hit = uiHitTest(ui, ev.x, ev.y);
    if (hit) |id| {
        const idx = idxOfId(ui, id);
        if (idx) |ix| {
            if (pointerAllowed(ui, ix) and !isHidden(&ui.widgets[ix]) and !isDisabled(&ui.widgets[ix])) {
                if (deliver(ui, ix, ev)) any = true;
            }
        }
    }
    return any;
}

fn handleMouseMove(ui: *Ui, ev: *const UiEvent) bool {
    const hit = uiHitTest(ui, ev.x, ev.y);
    var has = false;
    var hit_id: u16 = 0;
    if (hit) |id| {
        hit_id = id;
        has = true;
    }
    var any = false;
    var i: usize = 0;
    while (i < ui.widget_count) : (i += 1) {
        const w = &ui.widgets[i];
        const s = &ui.states[i];
        s.hover = has and w.id == hit_id and !isHidden(w) and !isDisabled(w) and pointerAllowed(ui, i);
        if (s.drag_kind != 0 and pointerAllowed(ui, i)) {
            if (ev.now_ms >= s.drag_last_ms and ev.now_ms - s.drag_last_ms >= 2000) {
                s.drag_kind = 0;
                any = true;
            } else {
                if (w.kind == .splitter) {
                    if (scrollbarVertical(w)) {
                        s.drag_accum = ev.x - s.drag_origin;
                    } else {
                        s.drag_accum = ev.y - s.drag_origin;
                    }
                } else {
                    s.drag_accum += 1;
                }
                s.drag_last_ms = ev.now_ms;
                if (w.kind == .scrollbar) {
                    const top = scrollbarTopForPoint(w, ev.x, ev.y);
                    setScrollPos(s, top, itemCount(w), scrollbarView(w));
                }
                any = true;
            }
        }
    }
    if (has) {
        const idx = idxOfId(ui, hit_id);
        if (idx) |ix| {
            if (pointerAllowed(ui, ix) and !isHidden(&ui.widgets[ix]) and !isDisabled(&ui.widgets[ix])) {
                if (deliver(ui, ix, ev)) any = true;
            }
        }
    }
    return any;
}

fn handleWheel(ui: *Ui, ev: *const UiEvent) bool {
    const hit = uiHitTest(ui, ev.x, ev.y);
    if (hit) |hid| {
        if (idxOfId(ui, hid)) |ix| {
            if (!pointerAllowed(ui, ix)) return false;
            const w = &ui.widgets[ix];
            if (isHidden(w) or isDisabled(w)) return false;
            const s = &ui.states[ix];
            const next = s.scroll_y - ev.wheel * 3;
            if (w.kind == .list) {
                setScrollPos(s, next, itemCount(w), w.h);
            } else if (w.kind == .scrollbar) {
                setScrollPos(s, next, itemCount(w), scrollbarView(w));
            } else if (w.kind == .table) {
                const m: *TableModel = @ptrCast(*TableModel, w.app);
                const count = tableCount(m);
                var vis: i32 = w.h - 1;
                if (vis < 1) vis = 1;
                const max_top: i32 = if (count > @intCast(u32, vis)) @intCast(i32, count - @intCast(u32, vis)) else 0;
                var top: i32 = @intCast(i32, m.top_row) - ev.wheel * 3;
                if (top < 0) top = 0;
                if (top > max_top) top = max_top;
                m.top_row = @intCast(u32, top);
            } else if (w.kind == .tree) {
                const m: *TreeModel = @ptrCast(*TreeModel, w.app);
                const count = treeCount(m);
                var vis: i32 = w.h;
                if (vis < 1) vis = 1;
                const max_top: i32 = if (count > @intCast(u32, vis)) @intCast(i32, count - @intCast(u32, vis)) else 0;
                var top: i32 = @intCast(i32, m.top_row) - ev.wheel * 3;
                if (top < 0) top = 0;
                if (top > max_top) top = max_top;
                m.top_row = @intCast(u32, top);
            } else if (w.kind == .pager) {
                const m: *PagerModel = @ptrCast(*PagerModel, w.app);
                if (m.mode == PAGER_PAGE) {
                    if (m.pages.len > 0) {
                        pagerClampPage(m);
                        var pi: i32 = @intCast(i32, m.page_index) - ev.wheel;
                        if (pi < 0) pi = 0;
                        const last: i32 = @intCast(i32, m.pages.len - 1);
                        if (pi > last) pi = last;
                        m.page_index = @intCast(u32, pi);
                        m.top_line = m.pages[@intCast(usize, pi)].start_line;
                    }
                } else if (m.lines.len > 0) {
                    var top: i32 = @intCast(i32, m.top_line) - ev.wheel * 3;
                    if (top < 0) top = 0;
                    const last: i32 = @intCast(i32, m.lines.len - 1);
                    if (top > last) top = last;
                    m.top_line = @intCast(u32, top);
                }
            } else {
                s.scroll_y = if (next < 0) 0 else next;
                s.top_index = s.scroll_y;
            }
            var e = ev.*;
            e.target = w.id;
            _ = deliver(ui, ix, &e);
            return true;
        }
    }
    return false;
}

fn handleCommand(ui: *Ui, ev: *const UiEvent) bool {
    if (idxOfId(ui, ev.target)) |ix| {
        if (isHidden(&ui.widgets[ix])) return false;
        return deliver(ui, ix, ev);
    }
    return false;
}

fn handleClose(ui: *Ui, ev: *const UiEvent) bool {
    const idx = idxOfId(ui, ui.focus);
    if (idx) |i| {
        return deliver(ui, i, ev);
    }
    return false;
}

pub fn uiHandle(ui: *Ui, ev: *const UiEvent) bool {
    ui.now_ms = ev.now_ms;
    const mods = ev.mods & 15;
    if (ev.kind == .timer) return false;
    if (ev.kind == .resize) {
        uiResize(ui, ev.cols, ev.rows);
        uiLayout(ui);
        ui.last_activity_ms = ev.now_ms;
        return true;
    }
    if (ev.kind == .focus_out) {
        clearFocusFlags(ui);
        return true;
    }
    if (ev.kind == .focus_in) {
        // target 0 is the "regained after focus loss" form emitted by the raw
        // pump; keep the previously selected widget and its caret instead of
        // clearing focus.
        const target = if (ev.target == 0) ui.focus else ev.target;
        setFocus(ui, target, ev.now_ms);
        return true;
    }
    if (ev.kind == .key) {
        ui.last_activity_ms = ev.now_ms;
        return handleKey(ui, ev, mods);
    }
    if (ev.kind == .char) {
        ui.last_activity_ms = ev.now_ms;
        return handleChar(ui, ev, mods);
    }
    if (ev.kind == .mouse_down) {
        ui.last_activity_ms = ev.now_ms;
        return handleMouseDown(ui, ev, mods);
    }
    if (ev.kind == .mouse_up) {
        ui.last_activity_ms = ev.now_ms;
        return handleMouseUp(ui, ev);
    }
    if (ev.kind == .mouse_move) {
        ui.last_activity_ms = ev.now_ms;
        return handleMouseMove(ui, ev);
    }
    if (ev.kind == .wheel) {
        ui.last_activity_ms = ev.now_ms;
        return handleWheel(ui, ev);
    }
    if (ev.kind == .command) return handleCommand(ui, ev);
    if (ev.kind == .close) return handleClose(ui, ev);
    return false;
}

pub fn uiReplay(ui: *Ui, events: []const UiEvent) void {
    var i: usize = 0;
    while (i < events.len) : (i += 1) {
        _ = uiHandle(ui, &events[i]);
    }
}

// ---- Task 8: selection clipboard -------------------------------------------
//
// The clipboard exchanges UTF-8 bytes; the app-common adapter folds to CP1252.
// Copy/cut need a non-empty selection; paste inserts every non-NUL byte at the
// caret (replacing the selection) until the edit cap is reached. Ctrl+A/C/X/V
// route here from uiHandle when the focused widget is an edit or textarea.

pub fn uiSelectAll(ui: *Ui) bool {
    const idx = focusedEdit(ui) orelse return false;
    const w = &ui.widgets[idx];
    const s = &ui.states[idx];
    editSetCursor(w, s, s.text_len);
    s.sel_anchor = 0;
    editEnsureCaret(w, s);
    return true;
}

pub fn uiCopySelection(ui: *Ui) bool {
    const idx = focusedEdit(ui) orelse return false;
    const w = &ui.widgets[idx];
    const s = &ui.states[idx];
    if (s.sel_anchor == s.cursor) return false;
    // Covers the largest current edit cap (1024); a larger selection fails
    // closed so cut never deletes text that was not fully copied.
    var buf: [1024]u8 = undefined;
    const n = editCopyRange(w, s, buf[0..]) orelse return false;
    if (n == 0) return false;
    return ui.backend.clip_set(ui.backend.ctx, buf[0..n]);
}

pub fn uiCutSelection(ui: *Ui) bool {
    if (!uiCopySelection(ui)) return false;
    const idx = focusedEdit(ui) orelse return false;
    const w = &ui.widgets[idx];
    const s = &ui.states[idx];
    const changed = editDelete(w, s);
    editEnsureCaret(w, s);
    return changed;
}

pub fn uiPasteClipboard(ui: *Ui) bool {
    const idx = focusedEdit(ui) orelse return false;
    const w = &ui.widgets[idx];
    const s = &ui.states[idx];
    const got = ui.backend.clip_get(ui.backend.ctx, ui.arena) orelse return false;
    var changed = false;
    var i: usize = 0;
    while (i < got.len) : (i += 1) {
        if (got[i] == 0) continue;
        if (!editInsert(w, s, got[i], false)) break;
        changed = true;
    }
    editEnsureCaret(w, s);
    return changed;
}
