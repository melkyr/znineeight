// ui.zig — z98feed 100x40 list + preview reader state, widgets, and rendering.
//
// App-only module over the frozen std_ui/std_flow contract and A3 store. Every
// visible cell is painted by std_ui widgets into the semantic Cell buffer (no
// gfxDumpGrid). Row 0 feed tabs, row 1 table headers with date(6)/title(70)/
// feed(12)/flag(2), rows 2-13 virtual item table, row 14 separator/inline
// notice/search, rows 15-37 std_ui pager preview, row 38 status/progress, row
// 39 hints. Modals: F1 key map, Add Feed, destructive confirm.

const std_ui = @import("std_ui.zig");
const std_ui_keys = @import("std_ui_keys.zig");
const std_arena = @import("std_arena.zig");
const std_flow = @import("std_flow.zig");
const std_time = @import("std_time.zig");
const store = @import("store.zig");
const ui_app = @import("../common/ui_app.zig");

pub const COLS: u32 = 100;
pub const ROWS: u32 = 40;
pub const MAX_FEEDS: usize = 64;
pub const MAX_ROWS: usize = 8192;
pub const CACHE_CAP: usize = 524288;
pub const PREVIEW_CAP: usize = 131072;
pub const PREVIEW_MEASURE: u16 = 100;
pub const PREVIEW_ROWS: u16 = 23;
pub const FEED_TITLE_CAP: usize = 96;
pub const SEARCH_CAP: usize = 128;
pub const NOTICE_CAP: usize = 128;
pub const EDIT_URL_CAP: usize = 256;
pub const EDIT_TITLE_CAP: usize = 128;
pub const TABS_CAP: usize = 1024;
pub const STATUS_CAP: usize = 192;

pub const EMPTY_TEXT: []const u8 = "No items. Ctrl+R to refresh.";
pub const HINT_TEXT: []const u8 = "[Enter] read [n/p] unread [r] mark [o] QR to phone [Ctrl+R] refresh [F1] keys";
pub const HINT_REFRESH: []const u8 = "[Esc] cancel refresh [F1] keys";

pub const MODAL_NONE: u8 = 0;
pub const MODAL_HELP: u8 = 1;
pub const MODAL_ADD: u8 = 2;
pub const MODAL_CONFIRM: u8 = 3;

pub const CONFIRM_NONE: u8 = 0;
pub const CONFIRM_REMOVE_FEED: u8 = 1;
pub const CONFIRM_MARK_ALL: u8 = 2;

// Widget ids.
pub const W_TABS: u16 = 1;
pub const W_TABLE: u16 = 2;
pub const W_NOTICE: u16 = 3;
pub const W_PAGER: u16 = 4;
pub const W_EMPTY: u16 = 5;
pub const W_PROGRESS: u16 = 6;
pub const W_STATUS: u16 = 7;
pub const W_HINT: u16 = 8;

pub const W_HELP: u16 = 20;
pub const W_HELP_TITLE: u16 = 21;
pub const W_HELP_KEYS1: u16 = 22;
pub const W_HELP_KEYS2: u16 = 23;
pub const W_HELP_KEYS3: u16 = 24;
pub const W_HELP_KEYS4: u16 = 25;
pub const W_HELP_MODAL1: u16 = 26;
pub const W_HELP_MODAL2: u16 = 27;
pub const W_HELP_LEG1: u16 = 28;
pub const W_HELP_LEG2: u16 = 29;
pub const W_HELP_CLOSE: u16 = 30;

pub const W_ADD: u16 = 31;
pub const W_ADD_TITLE: u16 = 32;
pub const W_ADD_LBL_URL: u16 = 33;
pub const W_ADD_URL: u16 = 34;
pub const W_ADD_LBL_TITLE: u16 = 35;
pub const W_ADD_TITLE_INPUT: u16 = 36;
pub const W_ADD_LINE: u16 = 37;
pub const W_ADD_OK: u16 = 38;
pub const W_ADD_CANCEL: u16 = 39;

pub const W_CONFIRM: u16 = 50;
pub const W_CONFIRM_TITLE: u16 = 51;
pub const W_CONFIRM_MSG: u16 = 52;
pub const W_CONFIRM_OK: u16 = 53;
pub const W_CONFIRM_CANCEL: u16 = 54;

pub const Row = struct {
    feed: u8,
    line: u16,
    flags: u8,
    date_code: u16,
    title_off: u32,
    title_len: u16,
    link_off: u32,
    link_len: u16,
    summary_off: u32,
    summary_len: u16,
    published_unix: i64,
};

pub const FeedInfo = struct {
    title: [FEED_TITLE_CAP]u8,
    title_len: u16,
};

pub const QrOps = struct {
    ctx: *void,
    show_fn: fn (*void, []const u8, []const u8) bool,
    poll_fn: fn (*void) bool,
};

pub const RefreshStatus = struct {
    state: u8,
    done: u32,
    total: u32,
    rate: u32,
};

pub const RefreshOps = struct {
    ctx: *void,
    start_fn: fn (*void) bool,
    poll_fn: fn (*void, *RefreshStatus) void,
    cancel_fn: fn (*void) void,
};

pub const State = struct {
    ui: std_ui.Ui,
    arena: *std_arena.Arena,
    cache_buf: [CACHE_CAP]u8,
    cache_arena: std_arena.Arena,
    preview_buf: [PREVIEW_CAP]u8,
    preview_arena: std_arena.Arena,
    rows: []Row,
    row_count: u32,
    view: [MAX_ROWS]u16,
    view_len: u32,
    table: std_ui.TableModel,
    pager: std_ui.PagerModel,
    preview_doc: std_flow.Doc,
    preview_valid: bool,
    preview_feed: u8,
    preview_line: u16,
    preview_builds: u32,
    feeds: [MAX_FEEDS]FeedInfo,
    feed_count: u8,
    feed_unread: [MAX_FEEDS]u32,
    feed_items: [MAX_FEEDS]u32,
    unread_total: u32,
    refresh: store.RefreshState,
    store_error: bool,
    base_buf: [store.PATH_BUF]u8,
    base_len: u16,
    tabs_buf: [TABS_CAP]u8,
    tabs_len: u16,
    cur_tab: u8,
    search_mode: bool,
    search_buf: [SEARCH_CAP]u8,
    search_disp_buf: [SEARCH_CAP + 16]u8,
    search_len: u16,
    notice_buf: [NOTICE_CAP]u8,
    notice_len: u16,
    notice_is_error: bool,
    separator_buf: [100]u8,
    modal: u8,
    help: ui_app.HelpState,
    confirm: ui_app.ConfirmState,
    confirm_kind: u8,
    saved_focus: u16,
    pending_remove_feed: i32,
    add_url_buf: [EDIT_URL_CAP]u8,
    add_title_buf: [EDIT_TITLE_CAP]u8,
    modal_line_buf: [NOTICE_CAP]u8,
    confirm_msg_buf: [ui_app.CONFIRM_TEXT_MAX]u8,
    status_buf: [STATUS_CAP]u8,
    status_len: u16,
    progress_label_buf: [NOTICE_CAP]u8,
    progress_model: std_ui.ProgressModel,
    qr_open: bool,
    qr_ops: QrOps,
    refreshing: bool,
    refresh_status: RefreshStatus,
    refresh_ops: RefreshOps,
    clock_ctx: *void,
    clock_fn: fn (*void) i64,
    theme_ctx: *void,
    theme_cycle_fn: fn (*void) bool,
    now_ms: u32,
    quit_requested: bool,
    resident_ptr: ?*void,
    item_status: std_ui.ItemSource,
    item_hint: std_ui.ItemSource,
};

var g_empty_rows: [0]Row = undefined;
var g_empty_lines: [0]std_flow.Line = undefined;
var g_empty_pages: [0]std_flow.PageRange = undefined;
var g_empty_blocks: [0]std_flow.Block = undefined;
var g_empty_links: [0]std_flow.Link = undefined;

fn noopEvent(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    return false;
}

fn noopProgressCancel(ctx: *void) void {
    _ = ctx;
}

fn noopThemeCycle(ctx: *void) bool {
    _ = ctx;
    return false;
}

fn defaultClock(ctx: *void) i64 {
    _ = ctx;
    return std_time.wallClockUnix();
}

pub fn copyBytes(dst: []u8, src: []const u8) usize {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

pub fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn lowerByte(c: u8) u8 {
    if (c >= 'A' and c <= 'Z') return c + 32;
    return c;
}

fn rowField(s: *const State, off: u32, len: u16) []const u8 {
    if (len == 0) return "";
    const o: usize = @intCast(usize, off);
    const l: usize = @intCast(usize, len);
    if (o + l > s.cache_buf.len) return "";
    return s.cache_buf[o .. o + l];
}

pub fn rowTitle(s: *const State, r: *const Row, out: []u8) []const u8 {
    const f = rowField(s, r.title_off, r.title_len);
    const n = copyBytes(out, f);
    return out[0..n];
}

pub fn rowTitleSlice(s: *const State, r: *const Row) []const u8 {
    return rowField(s, r.title_off, r.title_len);
}

pub fn rowLink(s: *const State, r: *const Row, out: []u8) []const u8 {
    const f = rowField(s, r.link_off, r.link_len);
    const n = copyBytes(out, f);
    return out[0..n];
}

pub fn rowSummary(s: *const State, r: *const Row) []const u8 {
    return rowField(s, r.summary_off, r.summary_len);
}

fn rowTitleRef(s: *const State, r: *const Row) []const u8 {
    return rowField(s, r.title_off, r.title_len);
}

fn rowLinkRef(s: *const State, r: *const Row) []const u8 {
    return rowField(s, r.link_off, r.link_len);
}

pub fn feedTitle(s: *const State, idx: usize) []const u8 {
    if (idx >= @intCast(usize, s.feed_count)) return "";
    const fi = &s.feeds[idx];
    return fi.title[0..@intCast(usize, fi.title_len)];
}

fn twoDigits(v: i32, out: []u8) void {
    var x = v;
    if (x < 0) x = 0;
    if (x > 99) x = 99;
    out[0] = @intCast(u8, 48 + (x / 10));
    out[1] = @intCast(u8, 48 + (x % 10));
}

pub fn dateCodeFromUnix(unix: i64) u16 {
    if (unix <= 0) return 0;
    const st = std_time.unixToSystemTime(unix) catch return 0;
    return @intCast(u16, st.month * 100 + st.day);
}

fn formatDateCode(code: u16, out: []u8) usize {
    if (code == 0 or out.len < 5) {
        if (out.len >= 2) {
            out[0] = '-';
            out[1] = '-';
            return 2;
        }
        return 0;
    }
    const m: i32 = @intCast(i32, code / 100);
    const d: i32 = @intCast(i32, code % 100);
    twoDigits(m, out[0..2]);
    out[2] = '-';
    twoDigits(d, out[3..5]);
    return 5;
}

fn fillCells(cells: []std_ui.Cell, fg: u8, bg: u8) void {
    var i: usize = 0;
    while (i < cells.len) : (i += 1) {
        cells[i] = std_ui.Cell{ .ch = ' ', .fg = fg, .bg = bg, .attr = 0 };
    }
}

fn putTextCells(cells: []std_ui.Cell, start: usize, width: usize, text: []const u8, fg: u8, bg: u8) usize {
    var i: usize = 0;
    var col: usize = 0;
    while (i < text.len and col < width and start + col < cells.len) {
        const b = text[i];
        i += 1;
        var ch: u8 = '?';
        if (b < 0x80) {
            if (b >= 32 and b <= 126) {
                ch = b;
            } else if (b == '\t') {
                ch = ' ';
            } else {
                ch = ' ';
            }
        } else if (b == 0xC2 and i < text.len and text[i] == 0xB7) {
            i += 1;
            ch = 0xB7;
        } else {
            while (i < text.len and (text[i] & 0xC0) == 0x80) : (i += 1) {}
            ch = '?';
        }
        cells[start + col] = std_ui.Cell{ .ch = ch, .fg = fg, .bg = bg, .attr = 0 };
        col += 1;
    }
    return col;
}

fn textWidth(text: []const u8) usize {
    var n: usize = 0;
    var i: usize = 0;
    while (i < text.len) {
        const b = text[i];
        i += 1;
        if (b == 0xC2 and i < text.len and text[i] == 0xB7) {
            i += 1;
            n += 1;
        } else if ((b & 0xC0) != 0x80) {
            n += 1;
        }
    }
    return n;
}

fn putField(cells: []std_ui.Cell, start: usize, width: usize, text: []const u8, fg: u8, bg: u8) void {
    if (width == 0 or start >= cells.len) return;
    if (textWidth(text) <= width) {
        _ = putTextCells(cells, start, width, text, fg, bg);
        return;
    }
    var keep = width;
    if (width >= 3) keep = width - 3;
    _ = putTextCells(cells, start, keep, text, fg, bg);
    if (width >= 3) {
        _ = putTextCells(cells, start + keep, 3, "...", fg, bg);
    }
}

fn emitRowText(cells: []std_ui.Cell, text: []const u8, fg: u8, bg: u8) u32 {
    fillCells(cells, fg, bg);
    _ = putTextCells(cells, 0, cells.len, text, fg, bg);
    return @intCast(u32, cells.len);
}

fn oneCountFn(ctx: *void) u32 {
    _ = ctx;
    return 1;
}

fn tableCountFn(ctx: *void) u32 {
    const s: *State = @ptrCast(*State, ctx);
    return s.view_len;
}

fn tableRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    const s: *State = @ptrCast(*State, ctx);
    if (row >= s.view_len) return 0;
    const vi: usize = @intCast(usize, row);
    const gi: usize = @intCast(usize, s.view[vi]);
    if (gi >= @intCast(usize, s.row_count)) return 0;
    const r = &s.rows[gi];
    const token_text: u8 = @enumToInt(std_ui.ThemeToken.text);
    const token_muted: u8 = @enumToInt(std_ui.ThemeToken.muted);
    const token_panel: u8 = @enumToInt(std_ui.ThemeToken.panel);
    const token_accent3: u8 = @enumToInt(std_ui.ThemeToken.accent3);
    const token_attention: u8 = @enumToInt(std_ui.ThemeToken.attention);
    fillCells(cells, token_text, token_panel);
    var dbuf: [8]u8 = undefined;
    const dl = formatDateCode(r.date_code, dbuf[0..]);
    _ = putTextCells(cells, 0, 6, dbuf[0..dl], token_muted, token_panel);
    const read = (r.flags & 1) != 0;
    const title_fg: u8 = if (read) token_muted else token_text;
    putField(cells, 6, 70, rowTitleRef(s, r), title_fg, token_panel);
    putField(cells, 76, 12, feedTitle(s, @intCast(usize, r.feed)), token_accent3, token_panel);
    if (!read and cells.len > 88) {
        cells[88] = std_ui.Cell{ .ch = 0xB7, .fg = token_attention, .bg = token_panel, .attr = 0 };
    }
    return @intCast(u32, cells.len);
}

fn appendStrTo(buf: []u8, at: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and at.* < buf.len) : (i += 1) {
        buf[at.*] = s[i];
        at.* += 1;
    }
}

fn appendU32To(buf: []u8, at: *usize, v0: u32) void {
    var tmp: [12]u8 = undefined;
    var n: usize = 0;
    var v = v0;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (v > 0) : (v /= 10) {
            tmp[n] = @intCast(u8, '0' + v % 10);
            n += 1;
        }
    }
    var i: usize = 0;
    while (i < n and at.* < buf.len) : (i += 1) {
        buf[at.*] = tmp[n - 1 - i];
        at.* += 1;
    }
}

fn appendI64To(buf: []u8, at: *usize, v0: i64) void {
    var v = v0;
    if (v < 0) {
        appendStrTo(buf, at, "-");
        v = -v;
    }
    appendU32To(buf, at, @intCast(u32, v));
}

fn appendDot(buf: []u8, at: *usize) void {
    if (at.* + 2 <= buf.len) {
        buf[at.*] = 0xC2;
        buf[at.* + 1] = 0xB7;
        at.* += 2;
    }
}

pub fn formatStatus(s: *State) void {
    var p: usize = 0;
    appendU32To(s.status_buf[0..], &p, @intCast(u32, s.feed_count));
    appendStrTo(s.status_buf[0..], &p, " feeds ");
    appendDot(s.status_buf[0..], &p);
    appendStrTo(s.status_buf[0..], &p, " ");
    appendU32To(s.status_buf[0..], &p, s.unread_total);
    appendStrTo(s.status_buf[0..], &p, " unread ");
    appendDot(s.status_buf[0..], &p);
    appendStrTo(s.status_buf[0..], &p, " refreshed ");
    const now = s.clock_fn(s.clock_ctx);
    var age_buf: [32]u8 = undefined;
    var ap: usize = 0;
    if (s.refresh.last_success_unix <= 0) {
        appendStrTo(age_buf[0..], &ap, "never");
    } else if (now <= s.refresh.last_success_unix) {
        appendStrTo(age_buf[0..], &ap, "just now");
    } else {
        const diff: i64 = now - s.refresh.last_success_unix;
        if (diff < 60) {
            appendStrTo(age_buf[0..], &ap, "just now");
        } else if (diff < 3600) {
            appendU32To(age_buf[0..], &ap, @intCast(u32, diff / 60));
            appendStrTo(age_buf[0..], &ap, " min ago");
        } else if (diff < 86400) {
            appendU32To(age_buf[0..], &ap, @intCast(u32, diff / 3600));
            appendStrTo(age_buf[0..], &ap, " hr ago");
        } else {
            appendU32To(age_buf[0..], &ap, @intCast(u32, diff / 86400));
            appendStrTo(age_buf[0..], &ap, " days ago");
        }
    }
    appendStrTo(s.status_buf[0..], &p, age_buf[0..ap]);
    s.status_len = @intCast(u16, p);
}

pub fn statusText(s: *State) []const u8 {
    formatStatus(s);
    return s.status_buf[0..@intCast(usize, s.status_len)];
}

fn statusRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    _ = row;
    const s: *State = @ptrCast(*State, ctx);
    formatStatus(s);
    const fg: u8 = @enumToInt(std_ui.ThemeToken.text);
    const bg: u8 = @enumToInt(std_ui.ThemeToken.panel);
    return emitRowText(cells, s.status_buf[0..@intCast(usize, s.status_len)], fg, bg);
}

fn hintRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    _ = row;
    const s: *State = @ptrCast(*State, ctx);
    const fg: u8 = @enumToInt(std_ui.ThemeToken.muted);
    const bg: u8 = @enumToInt(std_ui.ThemeToken.panel);
    const text: []const u8 = if (s.refreshing) HINT_REFRESH else HINT_TEXT;
    return emitRowText(cells, text, fg, bg);
}

fn mkWidget(
    id: u16,
    parent: u16,
    kind: std_ui.WidgetKind,
    flags: u32,
    text: []const u8,
    edit_buf: []u8,
    items: *const std_ui.ItemSource,
    app_ptr: *void,
) std_ui.Widget {
    const cap = if (kind == .edit) edit_buf.len else 0;
    return std_ui.Widget{
        .id = id,
        .parent = parent,
        .kind = kind,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = flags,
        .text = text,
        .edit_buf = if (kind == .edit) edit_buf else edit_buf[0..0],
        .edit_cap = cap,
        .items = items,
        .on_event = noopEvent,
        .app = app_ptr,
    };
}

fn buildWidgets(s: *State, out: []std_ui.Widget) usize {
    var n: usize = 0;
    const sp: *void = @ptrCast(*void, s);
    const hidden: u32 = 4;
    const empty_buf: []u8 = s.add_url_buf[0..0];
    // Background.
    out[n] = mkWidget(W_TABS, 0, .tabs, 0, "", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_TABLE, 0, .table, 1, "", empty_buf, &s.item_status, @ptrCast(*void, &s.table)); n += 1;
    out[n] = mkWidget(W_NOTICE, 0, .label, 0, "", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_PAGER, 0, .pager, 1, "", empty_buf, &s.item_status, @ptrCast(*void, &s.pager)); n += 1;
    out[n] = mkWidget(W_EMPTY, 0, .label, hidden, EMPTY_TEXT, empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_PROGRESS, 0, .progress, hidden, "", empty_buf, &s.item_status, @ptrCast(*void, &s.progress_model)); n += 1;
    out[n] = mkWidget(W_STATUS, 0, .list, 0, "", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HINT, 0, .list, 0, "", empty_buf, &s.item_hint, sp); n += 1;

    // F1 help.
    out[n] = mkWidget(W_HELP, 0, .panel, hidden, "", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_TITLE, W_HELP, .label, hidden, "z98feed help  F1/Esc/Enter close", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_KEYS1, W_HELP, .label, hidden, "Keys: Up/Down/j/k select  Enter read+focus pager  Esc list/clear/cancel", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_KEYS2, W_HELP, .label, hidden, "      [n/p] unread wrap  [r] mark item  [R] mark all read  [/] search titles", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_KEYS3, W_HELP, .label, hidden, "      [o] QR window  [Ctrl+C] copy URL  [Ctrl+R] refresh  [a] add  [d] remove", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_KEYS4, W_HELP, .label, hidden, "      Pager: Space/PgDn/PgUp/Home/End  Tabs: Ctrl+0 All, Ctrl+1..9 feeds", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_MODAL1, W_HELP, .label, hidden, "Modals: Add Feed URL/Title; Remove/Mark all destructive count + warning", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_MODAL2, W_HELP, .label, hidden, "        Ctrl+T theme dirty-all; Ctrl+F picker rejected; F1 focus trap", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_LEG1, W_HELP, .label, hidden, "Colour legend: surface panel text muted field ok warn status", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_LEG2, W_HELP, .label, hidden, "alt link accent2 accent3 accent4 select attention bright", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_CLOSE, W_HELP, .button, 1 | 8 | hidden, "Close (F1/Esc/Enter)", empty_buf, &s.item_status, sp); n += 1;

    // Add Feed modal.
    out[n] = mkWidget(W_ADD, 0, .panel, hidden, "", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_ADD_TITLE, W_ADD, .label, hidden, "Add Feed", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_ADD_LBL_URL, W_ADD, .label, hidden, "URL", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_ADD_URL, W_ADD, .edit, 1 | hidden, "", s.add_url_buf[0..], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_ADD_LBL_TITLE, W_ADD, .label, hidden, "Title", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_ADD_TITLE_INPUT, W_ADD, .edit, 1 | hidden, "", s.add_title_buf[0..], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_ADD_LINE, W_ADD, .label, hidden, "Enter feed URL and title", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_ADD_OK, W_ADD, .button, 1 | 8 | hidden, "Add", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_ADD_CANCEL, W_ADD, .button, 1 | hidden, "Cancel", empty_buf, &s.item_status, sp); n += 1;

    // Destructive confirm modal.
    out[n] = mkWidget(W_CONFIRM, 0, .panel, hidden, "", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONFIRM_TITLE, W_CONFIRM, .label, hidden, "Confirm", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONFIRM_MSG, W_CONFIRM, .label, hidden, "", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONFIRM_OK, W_CONFIRM, .button, 1 | hidden, "OK", empty_buf, &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONFIRM_CANCEL, W_CONFIRM, .button, 1 | 8 | hidden, "Cancel", empty_buf, &s.item_status, sp); n += 1;
    return n;
}

fn noopConfirmAction(ctx: *void) void {
    _ = ctx;
}

pub fn initState(s: *State, arena: *std_arena.Arena, backend: std_ui.UiBackend, base: []const u8) void {
    s.arena = arena;
    s.cache_arena = std_arena.init(s.cache_buf[0..]);
    s.preview_arena = std_arena.init(s.preview_buf[0..]);
    s.rows = g_empty_rows[0..];
    s.row_count = 0;
    s.view_len = 0;
    s.preview_valid = false;
    s.preview_feed = 0;
    s.preview_line = 0;
    s.preview_builds = 0;
    s.preview_doc = std_flow.Doc{ .blocks = g_empty_blocks[0..], .links = g_empty_links[0..] };
    s.feed_count = 0;
    s.unread_total = 0;
    var fi: usize = 0;
    while (fi < MAX_FEEDS) : (fi += 1) {
        s.feeds[fi].title_len = 0;
        s.feed_unread[fi] = 0;
        s.feed_items[fi] = 0;
        var j: usize = 0;
        while (j < FEED_TITLE_CAP) : (j += 1) s.feeds[fi].title[j] = 0;
    }
    store.stateInit(&s.refresh, 0);
    s.store_error = false;
    s.base_len = @intCast(u16, copyBytes(s.base_buf[0..], base));
    s.tabs_len = 0;
    s.cur_tab = 0;
    s.search_mode = false;
    s.search_len = 0;
    s.notice_len = 0;
    s.notice_is_error = false;
    var di: usize = 0;
    while (di < 100) : (di += 1) s.separator_buf[di] = '-';
    s.modal = MODAL_NONE;
    s.confirm_kind = CONFIRM_NONE;
    s.saved_focus = 0;
    s.pending_remove_feed = -1;
    s.modal_line_buf[0] = 0;
    s.confirm_msg_buf[0] = 0;
    s.status_len = 0;
    s.qr_open = false;
    s.refreshing = false;
    s.refresh_status = RefreshStatus{ .state = 0, .done = 0, .total = 0, .rate = 0 };
    s.clock_ctx = @ptrCast(*void, s);
    s.clock_fn = defaultClock;
    s.theme_ctx = @ptrCast(*void, s);
    s.theme_cycle_fn = noopThemeCycle;
    s.now_ms = 0;
    s.quit_requested = false;
    s.resident_ptr = null;
    var z: usize = 0;
    while (z < EDIT_URL_CAP) : (z += 1) s.add_url_buf[z] = 0;
    z = 0;
    while (z < EDIT_TITLE_CAP) : (z += 1) s.add_title_buf[z] = 0;
    z = 0;
    while (z < SEARCH_CAP) : (z += 1) s.search_buf[z] = 0;
    z = 0;
    while (z < NOTICE_CAP) : (z += 1) {
        s.notice_buf[z] = 0;
        s.progress_label_buf[z] = 0;
    }
    s.qr_ops = QrOps{ .ctx = @ptrCast(*void, s), .show_fn = defaultQrShow, .poll_fn = defaultQrPoll };
    s.refresh_ops = RefreshOps{ .ctx = @ptrCast(*void, s), .start_fn = defaultRefreshStart, .poll_fn = defaultRefreshPoll, .cancel_fn = defaultRefreshCancel };
    s.table = std_ui.TableModel{
        .kind = @intCast(u8, @enumToInt(std_ui.WidgetKind.table)),
        .sort_dir = std_ui.TABLE_SORT_NONE,
        .col_count = 4,
        .source = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = tableCountFn, .render = tableRenderFn },
        .widths = undefined,
        .aligns = undefined,
        .sort_col = -1,
        .selected = 0,
        .top_row = 0,
        .headers = undefined,
    };
    var k: usize = 0;
    while (k < 8) : (k += 1) {
        s.table.widths[k] = 0;
        s.table.aligns[k] = 0;
        s.table.headers[k] = "";
    }
    s.table.widths[0] = 6;
    s.table.widths[1] = 70;
    s.table.widths[2] = 12;
    s.table.widths[3] = 2;
    s.table.headers[0] = "Date";
    s.table.headers[1] = "Title";
    s.table.headers[2] = "Feed";
    s.table.headers[3] = "Flag";
    s.pager = std_ui.PagerModel{
        .kind = @intCast(u8, @enumToInt(std_ui.WidgetKind.pager)),
        .mode = std_ui.PAGER_SCROLL,
        .rows = PREVIEW_ROWS,
        .measure = PREVIEW_MEASURE,
        .doc = &s.preview_doc,
        .lines = g_empty_lines[0..],
        .pages = g_empty_pages[0..],
        .offset = 0,
        .top_line = 0,
        .page_index = 0,
        .selected_run = std_ui.PAGER_NO_RUN,
    };
    s.progress_model = std_ui.ProgressModel{
        .kind = @intCast(u8, @enumToInt(std_ui.WidgetKind.progress)),
        .mode = std_ui.PROGRESS_INDETERMINATE,
        .label = "",
        .value = 0,
        .total = 0,
        .rate_bps = 0,
        .cancel_fn = noopProgressCancel,
        .ctx = @ptrCast(*void, s),
    };
    s.item_status = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = oneCountFn, .render = statusRenderFn };
    s.item_hint = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = oneCountFn, .render = hintRenderFn };
    s.status_buf[0] = 0;
    ui_app.helpConfigure(&s.help, W_HELP, W_HELP_CLOSE);
    ui_app.confirmConfigure(&s.confirm, W_CONFIRM, @ptrCast(*void, s), noopConfirmAction);

    var widgets: [64]std_ui.Widget = undefined;
    const wn = buildWidgets(s, widgets[0..]);
    std_ui.uiInit(&s.ui, backend, arena, widgets[0..wn]);
    std_ui.uiResize(&s.ui, COLS, ROWS);
    if (findWidgetIndex(s, W_STATUS)) |si| {
        s.ui.states[si].sel_index = -1;
        s.ui.states[si].top_index = 0;
    }
    if (findWidgetIndex(s, W_HINT)) |hi| {
        s.ui.states[hi].sel_index = -1;
        s.ui.states[hi].top_index = 0;
    }
    setFocusId(s, W_TABLE);
}

pub fn defaultQrShow(ctx: *void, url: []const u8, caption: []const u8) bool {
    _ = ctx;
    _ = url;
    _ = caption;
    return false;
}

pub fn defaultQrPoll(ctx: *void) bool {
    _ = ctx;
    return false;
}

pub fn defaultRefreshStart(ctx: *void) bool {
    _ = ctx;
    return false;
}

pub fn defaultRefreshPoll(ctx: *void, st: *RefreshStatus) void {
    _ = ctx;
    st.state = 0;
    st.done = 0;
    st.total = 0;
    st.rate = 0;
}

pub fn defaultRefreshCancel(ctx: *void) void {
    _ = ctx;
}

pub fn findWidgetIndex(s: *State, id: u16) ?usize {
    var i: usize = 0;
    while (i < @intCast(usize, s.ui.widget_count)) : (i += 1) {
        if (s.ui.widgets[i].id == id) return i;
    }
    return null;
}

pub fn setWidgetText(s: *State, id: u16, text: []const u8) void {
    if (findWidgetIndex(s, id)) |i| {
        s.ui.widgets[i].text = text;
    }
}

pub fn setWidgetVisible(s: *State, id: u16, visible: bool) void {
    if (findWidgetIndex(s, id)) |i| {
        const fl = s.ui.widgets[i].flags;
        if (visible) {
            if ((fl & 4) != 0) s.ui.widgets[i].flags = fl - 4;
        } else {
            if ((fl & 4) == 0) s.ui.widgets[i].flags = fl | 4;
        }
    }
}

pub fn setGroupVisible(s: *State, lo: u16, hi: u16, visible: bool) void {
    var i: usize = 0;
    while (i < @intCast(usize, s.ui.widget_count)) : (i += 1) {
        const id = s.ui.widgets[i].id;
        if (id < lo or id > hi) continue;
        const fl = s.ui.widgets[i].flags;
        if (visible) {
            if ((fl & 4) != 0) s.ui.widgets[i].flags = fl - 4;
        } else {
            if ((fl & 4) == 0) s.ui.widgets[i].flags = fl | 4;
        }
    }
}

pub fn setFocusId(s: *State, id: u16) void {
    s.ui.focus = id;
    var i: usize = 0;
    while (i < std_ui.MAX_WIDGETS) : (i += 1) s.ui.states[i].focused = false;
    i = 0;
    while (i < @intCast(usize, s.ui.widget_count)) : (i += 1) {
        if (s.ui.widgets[i].id == id and (s.ui.widgets[i].flags & 1) != 0 and (s.ui.widgets[i].flags & 4) == 0) {
            s.ui.states[i].focused = true;
        }
    }
}

pub fn setEditText(s: *State, id: u16, text: []const u8) void {
    const idx = findWidgetIndex(s, id) orelse return;
    const w = &s.ui.widgets[idx];
    const st = &s.ui.states[idx];
    var n = text.len;
    if (n > w.edit_buf.len) n = w.edit_buf.len;
    var i: usize = 0;
    while (i < n) : (i += 1) w.edit_buf[i] = text[i];
    if (n < w.edit_buf.len) w.edit_buf[n] = 0;
    st.text_len = @intCast(i32, n);
    st.cursor = @intCast(i32, n);
    st.sel_anchor = @intCast(i32, n);
    st.gap_start = @intCast(i32, n);
    st.gap_end = @intCast(i32, n);
    st.scroll_x = 0;
}

pub fn extractEditText(s: *State, id: u16, out: []u8) usize {
    const idx = findWidgetIndex(s, id) orelse return 0;
    const w = &s.ui.widgets[idx];
    const st = &s.ui.states[idx];
    var p: usize = 0;
    var i: i32 = 0;
    while (i < st.gap_start) : (i += 1) {
        if (p < out.len) {
            out[p] = w.edit_buf[@intCast(usize, i)];
            p += 1;
        }
    }
    i = st.gap_start;
    while (i < st.text_len) : (i += 1) {
        const off = st.gap_end + (i - st.gap_start);
        if (p < out.len) {
            out[p] = w.edit_buf[@intCast(usize, off)];
            p += 1;
        }
    }
    return p;
}

fn titleMatchCI(title: []const u8, query: []const u8) bool {
    if (query.len == 0) return true;
    if (query.len > title.len) return false;
    var i: usize = 0;
    while (i + query.len <= title.len) : (i += 1) {
        var j: usize = 0;
        while (j < query.len) : (j += 1) {
            if (lowerByte(title[i + j]) != lowerByte(query[j])) break;
        }
        if (j == query.len) return true;
    }
    return false;
}

pub fn rebuildView(s: *State) void {
    s.view_len = 0;
    const query = s.search_buf[0..@intCast(usize, s.search_len)];
    var i: usize = 0;
    while (i < @intCast(usize, s.row_count) and s.view_len < MAX_ROWS) : (i += 1) {
        const r = &s.rows[i];
        if (s.cur_tab != 0) {
            if (r.feed != s.cur_tab - 1) continue;
        }
        if (s.search_len != 0 and !titleMatchCI(rowTitleRef(s, r), query)) continue;
        s.view[@intCast(usize, s.view_len)] = @intCast(u16, i);
        s.view_len += 1;
    }
    if (s.table.selected >= s.view_len) s.table.selected = if (s.view_len > 0) s.view_len - 1 else 0;
    if (s.view_len == 0) s.table.top_row = 0;
}

fn buildTabs(s: *State) void {
    var feed_tabs: usize = @intCast(usize, s.feed_count);
    if (feed_tabs > 9) feed_tabs = 9;
    const compact = feed_tabs > 5;
    var cap: usize = 24;
    if (compact) {
        if (feed_tabs > 0) cap = (100 - 6 - feed_tabs * 5) / feed_tabs else cap = 1;
        if (cap > 24) cap = 24;
        if (cap < 1) cap = 1;
    }
    var at: usize = 0;
    if (compact) {
        appendStrTo(s.tabs_buf[0..], &at, "[0All");
    } else {
        appendStrTo(s.tabs_buf[0..], &at, "[0 All");
    }
    if (s.unread_total > 0) appendStrTo(s.tabs_buf[0..], &at, "*");
    appendStrTo(s.tabs_buf[0..], &at, "]");
    var seg: usize = 1;
    while (seg <= 9) : (seg += 1) {
        const fi: usize = seg - 1;
        if (fi >= @intCast(usize, s.feed_count)) break;
        appendStrTo(s.tabs_buf[0..], &at, "|[");
        appendU32To(s.tabs_buf[0..], &at, @intCast(u32, seg));
        if (!compact) appendStrTo(s.tabs_buf[0..], &at, " ");
        const title = feedTitle(s, fi);
        var copy_n = title.len;
        if (copy_n > cap) copy_n = cap;
        var k: usize = 0;
        while (k < copy_n) : (k += 1) {
            var ch = title[k];
            if (ch == '|' or ch == '\t' or ch < 32) ch = ' ';
            if (at < s.tabs_buf.len) {
                s.tabs_buf[at] = ch;
                at += 1;
            }
        }
        if (s.feed_unread[fi] > 0) appendStrTo(s.tabs_buf[0..], &at, "*");
        appendStrTo(s.tabs_buf[0..], &at, "]");
    }
    s.tabs_len = @intCast(u16, at);
}

fn buildProgressLabel(s: *State) void {
    var at: usize = 0;
    appendStrTo(s.progress_label_buf[0..], &at, "Refreshing");
    if (s.refresh_status.total > 0) {
        appendStrTo(s.progress_label_buf[0..], &at, " feed ");
        appendU32To(s.progress_label_buf[0..], &at, s.refresh_status.done);
        appendStrTo(s.progress_label_buf[0..], &at, "/");
        appendU32To(s.progress_label_buf[0..], &at, s.refresh_status.total);
    }
    appendStrTo(s.progress_label_buf[0..], &at, " rate=");
    appendU32To(s.progress_label_buf[0..], &at, s.refresh_status.rate);
    appendStrTo(s.progress_label_buf[0..], &at, " B/s [Esc] cancel");
    s.progress_model.mode = if (s.refresh_status.total > 0) std_ui.PROGRESS_DETERMINATE else std_ui.PROGRESS_INDETERMINATE;
    s.progress_model.value = @intCast(u64, s.refresh_status.done);
    s.progress_model.total = @intCast(u64, s.refresh_status.total);
    s.progress_model.rate_bps = s.refresh_status.rate;
    s.progress_model.label = s.progress_label_buf[0..at];
}

fn setRect(s: *State, id: u16, x: i32, y: i32, w: i32, h: i32) void {
    const idx = findWidgetIndex(s, id) orelse return;
    s.ui.widgets[idx].x = x;
    s.ui.widgets[idx].y = y;
    s.ui.widgets[idx].w = w;
    s.ui.widgets[idx].h = h;
}

fn placeHelp(s: *State) void {
    const x: i32 = 12;
    const y: i32 = 12;
    const w: i32 = 76;
    const h: i32 = 15;
    setRect(s, W_HELP, x, y, w, h);
    setRect(s, W_HELP_TITLE, x + 2, y + 1, w - 4, 1);
    setRect(s, W_HELP_KEYS1, x + 2, y + 2, w - 4, 1);
    setRect(s, W_HELP_KEYS2, x + 2, y + 3, w - 4, 1);
    setRect(s, W_HELP_KEYS3, x + 2, y + 4, w - 4, 1);
    setRect(s, W_HELP_KEYS4, x + 2, y + 5, w - 4, 1);
    setRect(s, W_HELP_MODAL1, x + 2, y + 6, w - 4, 1);
    setRect(s, W_HELP_MODAL2, x + 2, y + 7, w - 4, 1);
    setRect(s, W_HELP_LEG1, x + 2, y + 8, w - 4, 1);
    setRect(s, W_HELP_LEG2, x + 2, y + 9, w - 4, 1);
    setRect(s, W_HELP_CLOSE, x + 2, y + 11, 24, 1);
}

fn placeAdd(s: *State) void {
    const x: i32 = 14;
    const y: i32 = 13;
    const w: i32 = 72;
    const h: i32 = 11;
    setRect(s, W_ADD, x, y, w, h);
    setRect(s, W_ADD_TITLE, x + 2, y + 1, w - 4, 1);
    setRect(s, W_ADD_LBL_URL, x + 2, y + 3, 6, 1);
    setRect(s, W_ADD_URL, x + 9, y + 3, w - 12, 1);
    setRect(s, W_ADD_LBL_TITLE, x + 2, y + 4, 6, 1);
    setRect(s, W_ADD_TITLE_INPUT, x + 9, y + 4, w - 12, 1);
    setRect(s, W_ADD_LINE, x + 2, y + 6, w - 4, 1);
    setRect(s, W_ADD_OK, x + 2, y + 8, 12, 1);
    setRect(s, W_ADD_CANCEL, x + 16, y + 8, 12, 1);
}

fn placeConfirm(s: *State) void {
    const x: i32 = 10;
    const y: i32 = 15;
    const w: i32 = 80;
    const h: i32 = 9;
    setRect(s, W_CONFIRM, x, y, w, h);
    setRect(s, W_CONFIRM_TITLE, x + 2, y + 1, w - 4, 1);
    setRect(s, W_CONFIRM_MSG, x + 2, y + 3, w - 4, 2);
    setRect(s, W_CONFIRM_OK, x + 2, y + 6, 22, 1);
    setRect(s, W_CONFIRM_CANCEL, x + 26, y + 6, 12, 1);
}

pub fn prepareLayout(s: *State) void {
    std_ui.uiLayout(&s.ui);
    setRect(s, W_TABS, 0, 0, 100, 1);
    setRect(s, W_TABLE, 0, 1, 100, 13);
    setRect(s, W_NOTICE, 0, 14, 100, 1);
    setRect(s, W_PAGER, 0, 15, 100, 23);
    setRect(s, W_EMPTY, 0, 15, 100, 1);
    setRect(s, W_PROGRESS, 0, 38, 100, 1);
    setRect(s, W_STATUS, 0, 38, 100, 1);
    setRect(s, W_HINT, 0, 39, 100, 1);
    placeHelp(s);
    placeAdd(s);
    placeConfirm(s);
    buildTabs(s);
    setWidgetText(s, W_TABS, s.tabs_buf[0..@intCast(usize, s.tabs_len)]);
    if (findWidgetIndex(s, W_TABS)) |ti| {
        var sel: i32 = @intCast(i32, s.cur_tab);
        var segs: i32 = 1;
        if (s.feed_count > 0) {
            segs = @intCast(i32, if (s.feed_count < 9) s.feed_count else 9) + 1;
        }
        if (sel >= segs) sel = 0;
        s.ui.states[ti].sel_index = sel;
    }
    if (s.search_mode) {
        var at: usize = 0;
        appendStrTo(s.search_disp_buf[0..], &at, "Search: ");
        appendStrTo(s.search_disp_buf[0..], &at, s.search_buf[0..@intCast(usize, s.search_len)]);
        setWidgetText(s, W_NOTICE, s.search_disp_buf[0..at]);
        if (s.modal == MODAL_NONE) std_ui.uiSetAttention(&s.ui, W_NOTICE, false);
    } else if (s.notice_is_error or s.notice_len > 0) {
        setWidgetText(s, W_NOTICE, s.notice_buf[0..@intCast(usize, s.notice_len)]);
        if (s.modal == MODAL_NONE) std_ui.uiSetAttention(&s.ui, W_NOTICE, s.notice_is_error);
    } else {
        setWidgetText(s, W_NOTICE, s.separator_buf[0..]);
        if (s.modal == MODAL_NONE) std_ui.uiSetAttention(&s.ui, W_NOTICE, false);
    }
    setWidgetVisible(s, W_EMPTY, s.view_len == 0 and !s.notice_is_error);
    if (s.view_len == 0 and !s.notice_is_error) setWidgetText(s, W_EMPTY, EMPTY_TEXT);
    setWidgetVisible(s, W_PROGRESS, s.refreshing);
    setWidgetVisible(s, W_STATUS, !s.refreshing);
    if (s.refreshing) buildProgressLabel(s);
    s.pager.rows = PREVIEW_ROWS;
    s.pager.measure = PREVIEW_MEASURE;
    s.pager.doc = &s.preview_doc;
}

pub fn drawState(s: *State, now_ms: u32) void {
    prepareLayout(s);
    _ = std_ui.uiDraw(&s.ui, now_ms);
}

pub fn dumpCells(s: *State, out: []u8) usize {
    return std_ui.uiDumpCells(&s.ui, out);
}

fn tokenName(tok: u8) []const u8 {
    if (tok == 0) return "surface";
    if (tok == 1) return "panel";
    if (tok == 2) return "text";
    if (tok == 3) return "muted";
    if (tok == 4) return "field";
    if (tok == 5) return "ok";
    if (tok == 6) return "warn";
    if (tok == 7) return "status";
    if (tok == 8) return "alt";
    if (tok == 9) return "link";
    if (tok == 10) return "accent2";
    if (tok == 11) return "accent3";
    if (tok == 12) return "accent4";
    if (tok == 13) return "select";
    if (tok == 14) return "attention";
    return "bright";
}

fn putOut(out: []u8, pos: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and pos.* < out.len) : (i += 1) {
        out[pos.*] = s[i];
        pos.* += 1;
    }
}

fn putOutByte(out: []u8, pos: *usize, b: u8) void {
    if (pos.* < out.len) {
        out[pos.*] = b;
        pos.* += 1;
    }
}

fn putOutU32(out: []u8, pos: *usize, v_in: u32) void {
    var tmp: [12]u8 = undefined;
    var n: usize = 0;
    var v = v_in;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (v > 0) : (v /= 10) {
            tmp[n] = @intCast(u8, 48 + (v % 10));
            n += 1;
        }
    }
    var i: usize = 0;
    while (i < n and pos.* < out.len) : (i += 1) {
        out[pos.*] = tmp[n - 1 - i];
        pos.* += 1;
    }
}

// Semantic token-grid golden in the task-pinned row format:
// row NN | <text> | fg=<token> bg=<token>
pub fn dumpSemantic(s: *State, out: []u8) usize {
    var p: usize = 0;
    const cols: usize = @intCast(usize, s.ui.cols);
    const rows: usize = @intCast(usize, s.ui.rows);
    var y: usize = 0;
    while (y < rows) : (y += 1) {
        const base = y * cols;
        var end = cols;
        while (end > 0) {
            const c = s.ui.front[base + end - 1];
            if (c.ch == ' ' or c.ch == 0) {
                end -= 1;
            } else break;
        }
        if (end == 0) {
            putOut(out, &p, "row ");
            if (y < 10) putOutByte(out, &p, '0');
            putOutU32(out, &p, @intCast(u32, y));
            putOut(out, &p, " |  | fg=text bg=surface\n");
            continue;
        }
        var x: usize = 0;
        while (x < end) {
            const c0 = s.ui.front[base + x];
            const fg = c0.fg;
            const bg = c0.bg;
            var run_end = x;
            while (run_end < end) : (run_end += 1) {
                const c = s.ui.front[base + run_end];
                if (c.fg != fg or c.bg != bg) break;
            }
            putOut(out, &p, "row ");
            if (y < 10) putOutByte(out, &p, '0');
            putOutU32(out, &p, @intCast(u32, y));
            putOut(out, &p, " | ");
            var k = x;
            while (k < run_end) : (k += 1) {
                const ch = s.ui.front[base + k].ch;
                if (ch == 0xB7) {
                    putOutByte(out, &p, 0xC2);
                    putOutByte(out, &p, 0xB7);
                } else if (ch >= 32 and ch <= 126) {
                    if (ch == '|') {
                        putOutByte(out, &p, '/');
                    } else {
                        putOutByte(out, &p, ch);
                    }
                } else if (ch == 0) {
                    putOutByte(out, &p, ' ');
                } else {
                    putOutByte(out, &p, '?');
                }
            }
            putOut(out, &p, " | fg=");
            putOut(out, &p, tokenName(fg));
            putOut(out, &p, " bg=");
            putOut(out, &p, tokenName(bg));
            putOutByte(out, &p, '\n');
            x = run_end;
        }
    }
    return p;
}
