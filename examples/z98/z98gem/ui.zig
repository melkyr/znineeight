// ui.zig — z98gem production UI/state module.
//
// Owns widgets, modal/TOFU presentation, address/status/title/notice buffers,
// history, bookmarks, theme/settings, and production event handling. Shared by
// production main.zig and tests/gem_replay.zig. Includes no test flags, replay
// loop, emit helpers, or screen dump. Transport actions are injected via
// Actions so production and harness drive the same UI paths.

const std = @import("std");
const gfx = @import("std_gfx.zig");
const ui_gfx = @import("../common/ui_gfx.zig");
const ui_replay = @import("../common/ui_replay.zig");
const std_ui = @import("std_ui.zig");
const std_ui_keys = @import("std_ui_keys.zig");
const arena_mod = @import("std_arena.zig");
const time = @import("std_time.zig");
const parse = @import("std_parse.zig");
const render = @import("render.zig");

const URL_MAX = render.URL_MAX;
const HISTORY_MAX: usize = 64;
const BOOKMARK_MAX: usize = 64;
const STATUS_MAX: usize = 512;
const MODAL_MAX: usize = 256;
const ARENA_SIZE: usize = 262144;

pub const W_ADDR: u16 = 1;
pub const W_DOC: u16 = 2;
pub const W_STATUS: u16 = 3;
pub const W_MODAL: u16 = 10;
pub const W_MODAL_LABEL: u16 = 11;
pub const W_MODAL_OK: u16 = 12;
pub const W_MODAL_NO: u16 = 13;
pub const W_MODAL_HOST: u16 = 14;
pub const W_MODAL_FP: u16 = 15;
pub const W_MODAL_DATES: u16 = 16;
pub const W_HELP: u16 = 20;
pub const W_HELP_TITLE: u16 = 21;
pub const W_HELP_KEYS1: u16 = 22;
pub const W_HELP_KEYS2: u16 = 23;
pub const W_HELP_KEYS3: u16 = 24;
pub const W_HELP_KEYS4: u16 = 25;
pub const W_HELP_MODAL: u16 = 26;
pub const W_HELP_CMDS: u16 = 27;
pub const W_HELP_LEG1: u16 = 28;
pub const W_HELP_LEG2: u16 = 29;
pub const W_HELP_CLOSE: u16 = 30;

const HELP_TITLE: []const u8 = "z98gem help  F1/Esc/Enter close";
const HELP_KEYS1: []const u8 = "Keys: Enter address/navigate or open link  F1 help  Esc cancel";
const HELP_KEYS2: []const u8 = "      Tab/Shift+Tab focus  Up/Down select  wheel scroll  click link";
const HELP_KEYS3: []const u8 = "      Ctrl+1..9 link  Alt+Left/Right back/forward  Left/Right/Home/End";
const HELP_KEYS4: []const u8 = "      Ctrl+D bookmark  Ctrl+S save  Ctrl+T theme  Ctrl+A/C/X/V edit";
const HELP_MODAL: []const u8 = "Modal: Enter default Accept/Continue  Tab/Shift+Tab focus  Esc cancel";
const HELP_CMDS: []const u8 = "Commands: z98gem <gemini-url>  (CLI URL; no slash commands)";
const HELP_LEG1: []const u8 = "Colour legend: surface panel text muted field ok warn status";
const HELP_LEG2: []const u8 = "  alt link accent2 accent3 accent4 select attention bright";

pub const ModalKind = enum(u8) { none, new, expired, changed };

pub const Actions = struct {
    navigate: fn (url: []const u8, push: bool) void,
    go_back: fn () void,
    go_forward: fn () void,
    open_link: fn (index: usize) void,
    save_body: fn () ?usize,
    accept_pending: fn () void,
    cancel_pending: fn () void,
};

pub var actions: Actions = undefined;

var g_arena_buf: [ARENA_SIZE]u8 = undefined;
var g_arena: arena_mod.Arena = undefined;
var g_ui: std_ui.Ui = undefined;
var g_gfx: *gfx.Gfx = undefined;
var g_adapter: ui_gfx.Adapter = undefined;
var g_settings: ui_gfx.Settings = undefined;

pub var g_modal: ModalKind = .none;
var g_url: render.UrlSlot = undefined;

var g_addr_buf: [URL_MAX]u8 = undefined;
var g_status_buf: [STATUS_MAX]u8 = undefined;
var g_status_len: usize = 0;
var g_view_code: u16 = 0;
var g_view_mime_buf: [1024]u8 = undefined;
var g_view_mime_len: u16 = 0;
var g_view_body_len: usize = 0;
var g_view_pin_buf: [16]u8 = undefined;
var g_view_pin_len: usize = 0;
var g_view_error_buf: [64]u8 = undefined;
var g_view_error_len: usize = 0;
var g_view_truncated: bool = false;
var g_modal_buf: [MODAL_MAX]u8 = undefined;
var g_modal_len: usize = 0;
var g_modal_host_buf: [160]u8 = undefined;
var g_modal_host_len: usize = 0;
var g_modal_fp_buf: [96]u8 = undefined;
var g_modal_fp_len: usize = 0;
var g_modal_dates_buf: [128]u8 = undefined;
var g_modal_dates_len: usize = 0;
var g_title_buf: [128]u8 = undefined;
var g_title_len: usize = 0;
var g_notice_buf: [64]u8 = undefined;
var g_notice_len: usize = 0;
var g_help_open: bool = false;
var g_help_saved_focus: u16 = 0;
var g_paint_count: u64 = 0;
var g_history: [HISTORY_MAX]render.UrlSlot = undefined;
var g_hist_count: usize = 0;
var g_hist_index: usize = 0;
var g_bookmarks: [BOOKMARK_MAX]render.UrlSlot = undefined;
var g_bookmark_count: usize = 0;

var g_items = std_ui.ItemSource{
    .ctx = @ptrCast(*void, &g_url),
    .count = render.itemCount,
    .render = render.itemRender,
};

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn copyInto(dst: []u8, src: []const u8) usize {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

fn hexByte(c: u8) u8 {
    if (c < 10) return c + '0';
    return c - 10 + 'a';
}

pub fn modalName() []const u8 {
    if (g_modal == .new) return "new";
    if (g_modal == .expired) return "expired";
    if (g_modal == .changed) return "changed";
    return "none";
}

pub fn themeName(t: gfx.Theme) []const u8 {
    if (t == .white) return "white";
    if (t == .dark) return "dark";
    return "solarized";
}

pub fn currentThemeName() []const u8 {
    return themeName(ui_gfx.getTheme(&g_adapter));
}

pub fn setNotice(text: []const u8) void {
    g_notice_len = copyInto(g_notice_buf[0..], text);
}

pub fn clearNotice() void {
    g_notice_len = 0;
}

pub fn noticeText() []const u8 {
    if (g_notice_len == 0) return "-";
    return g_notice_buf[0..g_notice_len];
}

pub fn statusText() []const u8 {
    return g_status_buf[0..g_status_len];
}

pub fn focusId() u16 {
    return g_ui.focus;
}

pub fn helpOpen() bool {
    return g_help_open;
}

pub fn paintCount() u64 {
    return g_paint_count;
}

pub fn titleText() []const u8 {
    if (g_title_len == 0) return "-";
    return g_title_buf[0..g_title_len];
}

pub fn currentUrl() []const u8 {
    return render.slotSlice(&g_url);
}

pub fn setCurrentUrl(url: []const u8) void {
    render.slotSet(&g_url, url);
}

pub fn historyCount() usize {
    return g_hist_count;
}

pub fn historyIndex() usize {
    return g_hist_index;
}

pub fn bookmarkCount() usize {
    return g_bookmark_count;
}

pub fn modalHostText() []const u8 {
    return g_modal_host_buf[0..g_modal_host_len];
}

pub fn modalFpText() []const u8 {
    return g_modal_fp_buf[0..g_modal_fp_len];
}

pub fn modalDatesText() []const u8 {
    return g_modal_dates_buf[0..g_modal_dates_len];
}

pub fn modalWidgetCount() u16 {
    return g_ui.modal_count;
}

pub const DocPos = struct {
    sel: u32,
    top: u32,
};

pub fn docPos() DocPos {
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id != W_DOC) continue;
        return DocPos{
            .sel = @intCast(u32, g_ui.states[i].sel_index),
            .top = @intCast(u32, g_ui.states[i].top_index),
        };
    }
    return DocPos{ .sel = 0, .top = 0 };
}

pub fn dumpCells(buf: []u8) usize {
    return std_ui.uiDumpCells(&g_ui, buf);
}

fn setModalField(id: u16, buf: []u8, out_len: *usize, text: []const u8) void {
    out_len.* = copyInto(buf, text);
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id == id) g_ui.widgets[i].text = buf[0..out_len.*];
    }
}

pub fn buildWindowTitle(suffix: []const u8) void {
    var p: usize = 0;
    p += copyInto(g_title_buf[p..], "z98gem - ");
    p += copyInto(g_title_buf[p..], suffix);
    g_title_len = p;
    _ = g_ui.backend.title(g_ui.backend.ctx, g_title_buf[0..g_title_len]);
}

pub fn setStatusInfo(code: u16, mime: []const u8, body_len: usize,
    pin_name: []const u8, error_text: []const u8, truncated: bool) void
{
    g_view_code = code;
    g_view_mime_len = @intCast(u16, copyInto(g_view_mime_buf[0..], mime));
    g_view_body_len = body_len;
    g_view_pin_len = copyInto(g_view_pin_buf[0..], pin_name);
    g_view_error_len = copyInto(g_view_error_buf[0..], error_text);
    g_view_truncated = truncated;
}

pub fn setStatus() void {
    var p: usize = 0;
    const prefix = "code=";
    p += copyInto(g_status_buf[p..], prefix);
    var tmp: [8]u8 = undefined;
    const cs = parse.utoa(tmp[0..], g_view_code);
    p += copyInto(g_status_buf[p..], cs);
    p += copyInto(g_status_buf[p..], " mime=");
    p += copyInto(g_status_buf[p..], g_view_mime_buf[0..g_view_mime_len]);
    p += copyInto(g_status_buf[p..], " bytes=");
    const bs = parse.utoa(tmp[0..], @intCast(u32, g_view_body_len));
    p += copyInto(g_status_buf[p..], bs);
    p += copyInto(g_status_buf[p..], " pin=");
    p += copyInto(g_status_buf[p..], g_view_pin_buf[0..g_view_pin_len]);
    p += copyInto(g_status_buf[p..], " error=");
    p += copyInto(g_status_buf[p..], g_view_error_buf[0..g_view_error_len]);
    p += copyInto(g_status_buf[p..], " links=");
    const ls = parse.utoa(tmp[0..], @intCast(u32, render.g_link_count));
    p += copyInto(g_status_buf[p..], ls);
    p += copyInto(g_status_buf[p..], " bookmarks=");
    const bks = parse.utoa(tmp[0..], @intCast(u32, g_bookmark_count));
    p += copyInto(g_status_buf[p..], bks);
    p += copyInto(g_status_buf[p..], " F1 help");
    if (g_notice_len > 0) {
        p += copyInto(g_status_buf[p..], " | ");
        p += copyInto(g_status_buf[p..], g_notice_buf[0..g_notice_len]);
    }
    if (g_view_truncated) p += copyInto(g_status_buf[p..], " truncated");
    g_status_len = p;
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id == W_STATUS) g_ui.widgets[i].text = g_status_buf[0..g_status_len];
    }
}

fn setModalText(text: []const u8) void {
    g_modal_len = copyInto(g_modal_buf[0..], text);
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id == W_MODAL_LABEL) g_ui.widgets[i].text = g_modal_buf[0..g_modal_len];
    }
}

pub fn setFocus(id: u16) void {
    g_ui.focus = id;
    var i: usize = 0;
    while (i < std_ui.MAX_WIDGETS) : (i += 1) g_ui.states[i].focused = false;
    i = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id == id and (g_ui.widgets[i].flags & 1) != 0 and
            (g_ui.widgets[i].flags & 4) == 0)
        {
            g_ui.states[i].focused = true;
        }
    }
}

fn openModal(kind: ModalKind, text: []const u8, allow_continue: bool) void {
    g_modal = kind;
    setModalText(text);
    g_ui.modal_count = 1;
    g_ui.modals[0] = W_MODAL;
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id == W_MODAL_OK) {
            if (allow_continue) {
                g_ui.widgets[i].flags = 1 | 8;
            } else {
                g_ui.widgets[i].flags = 0;
            }
        }
        if (g_ui.widgets[i].id == W_MODAL_NO) {
            if (allow_continue) {
                g_ui.widgets[i].flags = 1;
            } else {
                g_ui.widgets[i].flags = 1 | 8;
            }
        }
    }
    if (allow_continue) setFocus(W_MODAL_OK) else setFocus(W_MODAL_NO);
}

pub fn openTofuModal(kind: ModalKind, host: []const u8, port: u16, sha: []const u8,
    first_seen: i64, not_after: i64, allow_continue: bool, title: []const u8) void
{
    openModal(kind, title, allow_continue);
    var b: [160]u8 = undefined;
    var tmp: [24]u8 = undefined;
    var p: usize = 0;
    p += copyInto(b[p..], "host=");
    p += copyInto(b[p..], host);
    p += copyInto(b[p..], " port=");
    p += copyInto(b[p..], parse.utoa(tmp[0..], port));
    setModalField(W_MODAL_HOST, g_modal_host_buf[0..], &g_modal_host_len, b[0..p]);

    p = 0;
    p += copyInto(b[p..], "sha256=");
    var i: usize = 0;
    while (i < 32) : (i += 1) {
        b[p] = hexByte(sha[i] >> 4);
        b[p + 1] = hexByte(sha[i] & 15);
        p += 2;
    }
    setModalField(W_MODAL_FP, g_modal_fp_buf[0..], &g_modal_fp_len, b[0..p]);

    p = 0;
    p += copyInto(b[p..], "first_seen=");
    p += copyInto(b[p..], parse.itoa64(tmp[0..], first_seen));
    p += copyInto(b[p..], " not_after=");
    p += copyInto(b[p..], parse.itoa64(tmp[0..], not_after));
    setModalField(W_MODAL_DATES, g_modal_dates_buf[0..], &g_modal_dates_len, b[0..p]);
}

pub fn closeModal() void {
    g_ui.modal_count = 0;
    g_ui.modals[0] = 0;
    g_modal = .none;
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id == W_MODAL or g_ui.widgets[i].id == W_MODAL_LABEL or
            g_ui.widgets[i].id == W_MODAL_OK or g_ui.widgets[i].id == W_MODAL_NO or
            g_ui.widgets[i].id == W_MODAL_HOST or g_ui.widgets[i].id == W_MODAL_FP or
            g_ui.widgets[i].id == W_MODAL_DATES)
        {
            g_ui.widgets[i].w = 0;
            g_ui.widgets[i].h = 0;
        }
    }
    setFocus(W_DOC);
}

fn placeModal() void {
    if (g_modal == .none) return;
    const cols: i32 = @intCast(i32, g_ui.cols);
    const rows: i32 = @intCast(i32, g_ui.rows);
    var w: i32 = 78;
    if (w > cols - 4) w = cols - 4;
    if (w < 20) w = 20;
    const h: i32 = 9;
    const x = (cols - w) / 2;
    const y = (rows - h) / 2;
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        const id = g_ui.widgets[i].id;
        if (id == W_MODAL) {
            g_ui.widgets[i].x = x;
            g_ui.widgets[i].y = y;
            g_ui.widgets[i].w = w;
            g_ui.widgets[i].h = h;
        } else if (id == W_MODAL_LABEL) {
            g_ui.widgets[i].x = x + 2;
            g_ui.widgets[i].y = y + 1;
            g_ui.widgets[i].w = w - 4;
            g_ui.widgets[i].h = 1;
        } else if (id == W_MODAL_HOST) {
            g_ui.widgets[i].x = x + 2;
            g_ui.widgets[i].y = y + 2;
            g_ui.widgets[i].w = w - 4;
            g_ui.widgets[i].h = 1;
        } else if (id == W_MODAL_FP) {
            g_ui.widgets[i].x = x + 2;
            g_ui.widgets[i].y = y + 3;
            g_ui.widgets[i].w = w - 4;
            g_ui.widgets[i].h = 1;
        } else if (id == W_MODAL_DATES) {
            g_ui.widgets[i].x = x + 2;
            g_ui.widgets[i].y = y + 4;
            g_ui.widgets[i].w = w - 4;
            g_ui.widgets[i].h = 1;
        } else if (id == W_MODAL_OK) {
            g_ui.widgets[i].x = x + 2;
            g_ui.widgets[i].y = y + 6;
            g_ui.widgets[i].w = 12;
            g_ui.widgets[i].h = 1;
        } else if (id == W_MODAL_NO) {
            g_ui.widgets[i].x = x + 16;
            g_ui.widgets[i].y = y + 6;
            g_ui.widgets[i].w = 10;
            g_ui.widgets[i].h = 1;
        }
    }
}

fn isHelpWidget(id: u16) bool {
    return id >= W_HELP and id <= W_HELP_CLOSE;
}

fn setWidgetRect(id: u16, x: i32, y: i32, w: i32, h: i32) void {
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id != id) continue;
        g_ui.widgets[i].x = x;
        g_ui.widgets[i].y = y;
        g_ui.widgets[i].w = w;
        g_ui.widgets[i].h = h;
        return;
    }
}

fn setHelpVisible(v: bool) void {
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        const id = g_ui.widgets[i].id;
        if (!isHelpWidget(id)) continue;
        if (id == W_HELP_CLOSE) {
            g_ui.widgets[i].flags = if (v) (1 | 8) else (4 | 1 | 8);
        } else {
            g_ui.widgets[i].flags = if (v) 0 else 4;
        }
        if (!v) {
            g_ui.widgets[i].x = 0;
            g_ui.widgets[i].y = 0;
            g_ui.widgets[i].w = 0;
            g_ui.widgets[i].h = 0;
        }
    }
}

fn openHelp() void {
    if (g_help_open) return;
    g_help_saved_focus = g_ui.focus;
    g_help_open = true;
    setHelpVisible(true);
    g_ui.modal_count = 1;
    g_ui.modals[0] = W_HELP;
    setFocus(W_HELP_CLOSE);
}

fn closeHelp() void {
    if (!g_help_open) return;
    g_help_open = false;
    if (g_modal != .none) {
        g_ui.modal_count = 1;
        g_ui.modals[0] = W_MODAL;
    } else {
        g_ui.modal_count = 0;
        g_ui.modals[0] = 0;
    }
    setHelpVisible(false);
    if (g_help_saved_focus == 0) {
        if (g_modal != .none) g_help_saved_focus = W_MODAL_OK else g_help_saved_focus = W_ADDR;
    }
    setFocus(g_help_saved_focus);
}

fn onHelpClose(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    if (ev.kind == .key and ev.code == std_ui.KEY_ENTER) {
        closeHelp();
        return true;
    }
    if (ev.kind == .mouse_up) {
        closeHelp();
        return true;
    }
    return false;
}

fn placeHelp() void {
    if (!g_help_open) return;
    const cols: i32 = @intCast(i32, g_ui.cols);
    const rows: i32 = @intCast(i32, g_ui.rows);
    var w: i32 = 76;
    if (w > cols - 4) w = cols - 4;
    if (w < 20) w = 20;
    const h: i32 = 13;
    const x = (cols - w) / 2;
    const y = (rows - h) / 2;
    setWidgetRect(W_HELP, x, y, w, h);
    setWidgetRect(W_HELP_TITLE, x + 2, y + 1, w - 4, 1);
    setWidgetRect(W_HELP_KEYS1, x + 2, y + 2, w - 4, 1);
    setWidgetRect(W_HELP_KEYS2, x + 2, y + 3, w - 4, 1);
    setWidgetRect(W_HELP_KEYS3, x + 2, y + 4, w - 4, 1);
    setWidgetRect(W_HELP_KEYS4, x + 2, y + 5, w - 4, 1);
    setWidgetRect(W_HELP_MODAL, x + 2, y + 6, w - 4, 1);
    setWidgetRect(W_HELP_CMDS, x + 2, y + 7, w - 4, 1);
    setWidgetRect(W_HELP_LEG1, x + 2, y + 8, w - 4, 1);
    setWidgetRect(W_HELP_LEG2, x + 2, y + 9, w - 4, 1);
    setWidgetRect(W_HELP_CLOSE, x + 2, y + 11, 24, 1);
}

pub fn layoutAndDraw(now_ms: u32) void {
    std_ui.uiLayout(&g_ui);
    placeModal();
    placeHelp();
    g_paint_count += 1;
    _ = ui_gfx.drawFrame(&g_adapter, &g_ui, now_ms);
}

pub fn setAddress(text: []const u8) void {
    var n = copyInto(g_addr_buf[0..], text);
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id != W_ADDR) continue;
        const st = &g_ui.states[i];
        st.text_len = @intCast(i32, n);
        st.cursor = @intCast(i32, n);
        st.sel_anchor = @intCast(i32, n);
        st.gap_start = @intCast(i32, n);
        st.gap_end = @intCast(i32, n);
        break;
    }
    _ = n;
}

fn extractAddress(outbuf: []u8) []const u8 {
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id != W_ADDR) continue;
        const w = &g_ui.widgets[i];
        const st = &g_ui.states[i];
        var p: usize = 0;
        var k: i32 = 0;
        while (k < st.gap_start) : (k += 1) {
            if (p < outbuf.len) {
                outbuf[p] = w.edit_buf[@intCast(usize, k)];
                p += 1;
            }
        }
        k = st.gap_start;
        while (k < st.text_len) : (k += 1) {
            const off = st.gap_end + (k - st.gap_start);
            if (p < outbuf.len) {
                outbuf[p] = w.edit_buf[@intCast(usize, off)];
                p += 1;
            }
        }
        return outbuf[0..p];
    }
    return outbuf[0..0];
}

pub fn historyPush(url: []const u8) void {
    if (g_hist_count > 0 and g_hist_index + 1 < g_hist_count) g_hist_count = g_hist_index + 1;
    if (g_hist_count < HISTORY_MAX) {
        render.slotSet(&g_history[g_hist_count], url);
        g_hist_count += 1;
        g_hist_index = g_hist_count - 1;
    } else {
        var i: usize = 1;
        while (i < HISTORY_MAX) : (i += 1) g_history[i - 1] = g_history[i];
        render.slotSet(&g_history[HISTORY_MAX - 1], url);
        g_hist_index = HISTORY_MAX - 1;
    }
}

pub fn historySetCurrent(url: []const u8) void {
    if (g_hist_count == 0) {
        historyPush(url);
        return;
    }
    render.slotSet(&g_history[g_hist_index], url);
}

pub fn historyBackTarget() ?[]const u8 {
    if (g_hist_index == 0) return null;
    g_hist_index -= 1;
    return render.slotSlice(&g_history[g_hist_index]);
}

pub fn historyForwardTarget() ?[]const u8 {
    if (g_hist_index + 1 >= g_hist_count) return null;
    g_hist_index += 1;
    return render.slotSlice(&g_history[g_hist_index]);
}

fn addBookmark(url: []const u8) u8 {
    var i: usize = 0;
    while (i < g_bookmark_count) : (i += 1) {
        if (eq(render.slotSlice(&g_bookmarks[i]), url)) return 1;
    }
    if (g_bookmark_count < BOOKMARK_MAX) {
        render.slotSet(&g_bookmarks[g_bookmark_count], url);
        g_bookmark_count += 1;
        return 0;
    }
    return 2;
}

fn onAddress(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    if (ev.kind == .key and ev.code == std_ui.KEY_ENTER) {
        var buf: [URL_MAX]u8 = undefined;
        const u = extractAddress(buf[0..]);
        if (u.len > 0) {
            actions.navigate(u, true);
        }
        return true;
    }
    return false;
}

fn openSelectedLink(row: i32) bool {
    if (row < 0 or row >= @intCast(i32, render.g_line_count)) return false;
    const li = render.g_lines[@intCast(usize, row)].link_idx;
    if (li == 0xFFFF) return false;
    actions.open_link(@intCast(usize, li));
    return true;
}

fn onDocument(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id != id) continue;
        if (ev.kind == .key and ev.code == std_ui.KEY_ENTER) {
            return openSelectedLink(g_ui.states[i].sel_index);
        }
        if (ev.kind == .mouse_down) {
            _ = openSelectedLink(g_ui.states[i].sel_index);
            return true;
        }
        break;
    }
    return false;
}

fn onModalOk(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    actions.accept_pending();
    return true;
}

fn onModalNo(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    actions.cancel_pending();
    return true;
}

fn isLetterCode(code: u16, lower: u16) bool {
    return code == lower or code == lower - 32;
}

fn toggleTheme() void {
    const cur = ui_gfx.getTheme(&g_adapter);
    const next: gfx.Theme = if (cur == .white) .solarized else .white;
    if (ui_gfx.setTheme(&g_adapter, &g_ui, next)) {
        g_settings.theme = ui_gfx.getTheme(&g_adapter);
        _ = ui_gfx.saveSettings(ui_gfx.SETTINGS_PATH, &g_settings);
        if (g_settings.theme == .white) setNotice("theme=white") else setNotice("theme=solarized");
    } else {
        setNotice("theme=failed");
    }
    setStatus();
}

pub fn normalizeEventCode(ev: *std_ui.UiEvent) void {
    ui_replay.normalizeEventCode(ev);
}

pub fn globalShortcut(ev: *const std_ui.UiEvent) bool {
    if (ev.kind != .key) return false;
    if (g_help_open) {
        if (ev.code == std_ui_keys.KEY_F1 or ev.code == std_ui.KEY_ESC or ev.code == std_ui.KEY_ENTER) {
            closeHelp();
            return true;
        }
        return false;
    }
    if (ev.code == std_ui_keys.KEY_F1) {
        openHelp();
        return true;
    }
    if (g_modal != .none and ev.code == std_ui.KEY_ESC) {
        actions.cancel_pending();
        return true;
    }
    const ctrl = (ev.mods & std_ui.MOD_CTRL) != 0;
    const alt = (ev.mods & std_ui.MOD_ALT) != 0;
    if (ctrl and ev.code >= 49 and ev.code <= 57) {
        actions.open_link(@intCast(usize, ev.code - 49));
        return true;
    }
    if (ctrl and isLetterCode(ev.code, 100)) {
        const r = addBookmark(render.slotSlice(&g_url));
        if (r == 0) setNotice("bookmarked") else if (r == 1) setNotice("bookmark exists") else setNotice("bookmark full");
        setStatus();
        return true;
    }
    if (ctrl and isLetterCode(ev.code, 115)) {
        var saved_ok = false;
        var saved_len: usize = 0;
        if (actions.save_body()) |n| {
            saved_ok = true;
            saved_len = n;
        }
        if (saved_ok) {
            var nb: [32]u8 = undefined;
            var np: usize = 0;
            np += copyInto(nb[np..], "saved ");
            var tmp: [8]u8 = undefined;
            np += copyInto(nb[np..], parse.utoa(tmp[0..], @intCast(u32, saved_len)));
            np += copyInto(nb[np..], " bytes");
            setNotice(nb[0..np]);
        } else {
            setNotice("save failed");
        }
        setStatus();
        return true;
    }
    if (ctrl and isLetterCode(ev.code, 116)) {
        toggleTheme();
        return true;
    }
    if (alt and ev.code == std_ui.KEY_LEFT) {
        actions.go_back();
        return true;
    }
    if (alt and ev.code == std_ui.KEY_RIGHT) {
        actions.go_forward();
        return true;
    }
    return false;
}

pub fn fitEventGrid(ev: *std_ui.UiEvent) void {
    const geom = ui_gfx.fitGrid(g_gfx, ev.cols, ev.rows);
    ev.cols = geom.cols;
    ev.rows = geom.rows;
}

pub fn handleOnly(ev: *std_ui.UiEvent) bool {
    return std_ui.uiHandle(&g_ui, ev);
}

fn buildWidgets() void {
    var widgets: [21]std_ui.Widget = undefined;
    var i: usize = 0;
    while (i < 21) : (i += 1) {
        widgets[i] = std_ui.Widget{
            .id = 0,
            .parent = 0,
            .kind = .panel,
            .dock = .none,
            .want_w = 0,
            .want_h = 0,
            .x = 0,
            .y = 0,
            .w = 0,
            .h = 0,
            .flags = 0,
            .text = "",
            .edit_buf = g_addr_buf[0..0],
            .edit_cap = 0,
            .items = &g_items,
            .on_event = noEvent,
            .app = @ptrCast(*void, &g_items),
        };
    }
    widgets[0] = std_ui.Widget{
        .id = W_ADDR,
        .parent = 0,
        .kind = .edit,
        .dock = .top,
        .want_w = 0,
        .want_h = 1,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 1,
        .text = "",
        .edit_buf = g_addr_buf[0..],
        .edit_cap = URL_MAX,
        .items = &g_items,
        .on_event = onAddress,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[1] = std_ui.Widget{
        .id = W_DOC,
        .parent = 0,
        .kind = .list,
        .dock = .fill,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 1,
        .text = "",
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = onDocument,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[2] = std_ui.Widget{
        .id = W_STATUS,
        .parent = 0,
        .kind = .label,
        .dock = .bottom,
        .want_w = 0,
        .want_h = 1,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 0,
        .text = g_status_buf[0..0],
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[3] = std_ui.Widget{
        .id = W_MODAL,
        .parent = 0,
        .kind = .panel,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 0,
        .text = "",
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[4] = std_ui.Widget{
        .id = W_MODAL_LABEL,
        .parent = W_MODAL,
        .kind = .label,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 0,
        .text = g_modal_buf[0..0],
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[5] = std_ui.Widget{
        .id = W_MODAL_OK,
        .parent = W_MODAL,
        .kind = .button,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 1 | 8,
        .text = "Accept",
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = onModalOk,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[6] = std_ui.Widget{
        .id = W_MODAL_NO,
        .parent = W_MODAL,
        .kind = .button,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 1,
        .text = "Cancel",
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = onModalNo,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[7] = std_ui.Widget{
        .id = W_MODAL_HOST,
        .parent = W_MODAL,
        .kind = .label,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 0,
        .text = g_modal_host_buf[0..0],
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[8] = std_ui.Widget{
        .id = W_MODAL_FP,
        .parent = W_MODAL,
        .kind = .label,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 0,
        .text = g_modal_fp_buf[0..0],
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[9] = std_ui.Widget{
        .id = W_MODAL_DATES,
        .parent = W_MODAL,
        .kind = .label,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 0,
        .text = g_modal_dates_buf[0..0],
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[10] = std_ui.Widget{
        .id = W_HELP,
        .parent = 0,
        .kind = .panel,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 4,
        .text = "",
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[11] = std_ui.Widget{
        .id = W_HELP_TITLE,
        .parent = W_HELP,
        .kind = .label,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 4,
        .text = HELP_TITLE,
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[12] = std_ui.Widget{
        .id = W_HELP_KEYS1,
        .parent = W_HELP,
        .kind = .label,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 4,
        .text = HELP_KEYS1,
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[13] = std_ui.Widget{
        .id = W_HELP_KEYS2,
        .parent = W_HELP,
        .kind = .label,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 4,
        .text = HELP_KEYS2,
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[14] = std_ui.Widget{
        .id = W_HELP_KEYS3,
        .parent = W_HELP,
        .kind = .label,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 4,
        .text = HELP_KEYS3,
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[15] = std_ui.Widget{
        .id = W_HELP_KEYS4,
        .parent = W_HELP,
        .kind = .label,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 4,
        .text = HELP_KEYS4,
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[16] = std_ui.Widget{
        .id = W_HELP_MODAL,
        .parent = W_HELP,
        .kind = .label,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 4,
        .text = HELP_MODAL,
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[17] = std_ui.Widget{
        .id = W_HELP_CMDS,
        .parent = W_HELP,
        .kind = .label,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 4,
        .text = HELP_CMDS,
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[18] = std_ui.Widget{
        .id = W_HELP_LEG1,
        .parent = W_HELP,
        .kind = .label,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 4,
        .text = HELP_LEG1,
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[19] = std_ui.Widget{
        .id = W_HELP_LEG2,
        .parent = W_HELP,
        .kind = .label,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 4,
        .text = HELP_LEG2,
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[20] = std_ui.Widget{
        .id = W_HELP_CLOSE,
        .parent = W_HELP,
        .kind = .button,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 4 | 1 | 8,
        .text = "Close (F1/Esc/Enter)",
        .edit_buf = g_addr_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = onHelpClose,
        .app = @ptrCast(*void, &g_items),
    };
    std_ui.uiInit(&g_ui, ui_gfx.backend(&g_adapter), &g_arena, widgets[0..]);
    setFocus(W_ADDR);
}

fn noEvent(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    return false;
}

fn gridChanged(before_cols: u16, before_rows: u16) void {
    if (g_ui.cols == before_cols and g_ui.rows == before_rows) return;
    g_settings.cols = g_ui.cols;
    g_settings.rows = g_ui.rows;
    _ = ui_gfx.saveSettings(ui_gfx.SETTINGS_PATH, &g_settings);
}

pub fn runInteractive() void {
    while (true) {
        var raw: gfx.Event = undefined;
        if (!gfx.gfxPollEvent(g_gfx, &raw)) {
            if (!gfx.gfxWaitEvent(g_gfx, 100)) {
                _ = ui_gfx.drawFrame(&g_adapter, &g_ui, time.ticksMs());
                continue;
            }
            if (!gfx.gfxPollEvent(g_gfx, &raw)) continue;
        }
        if (raw.kind == .close) break;
        const now_ms = time.ticksMs();
        const before_cols = g_ui.cols;
        const before_rows = g_ui.rows;
        var ev = ui_replay.mapGfxEvent(&raw, now_ms);
        normalizeEventCode(&ev);
        if (raw.kind == .resize) fitEventGrid(&ev);
        if (!globalShortcut(&ev)) _ = std_ui.uiHandle(&g_ui, &ev);
        if (raw.kind == .resize) gridChanged(before_cols, before_rows);
        if (g_modal != .none and g_ui.modal_count == 0) g_modal = .none;
        layoutAndDraw(now_ms);
    }
}

pub fn initState() void {
    g_arena = arena_mod.init(g_arena_buf[0..]);
    render.init();
    g_view_code = 0;
    g_view_mime_len = 0;
    g_view_body_len = 0;
    g_view_pin_len = copyInto(g_view_pin_buf[0..], "none");
    g_view_error_len = copyInto(g_view_error_buf[0..], "none");
    g_view_truncated = false;
    g_help_open = false;
    g_help_saved_focus = 0;
    g_paint_count = 0;
}

pub fn openWindow() bool {
    _ = ui_gfx.loadSettings(ui_gfx.SETTINGS_PATH, &g_settings);
    const geom = ui_gfx.startupGrid(g_settings.cols, g_settings.rows);
    g_settings.cols = @intCast(u16, geom.cols);
    g_settings.rows = @intCast(u16, geom.rows);
    g_gfx = gfx.gfxOpen("z98gem", geom.cols, geom.rows) catch return false;
    ui_gfx.init(&g_adapter, g_gfx);
    const fit = ui_gfx.startupGeom(g_gfx, g_settings.cols, g_settings.rows);
    g_settings.cols = @intCast(u16, fit.cols);
    g_settings.rows = @intCast(u16, fit.rows);
    _ = gfx.gfxSetClientSize(g_gfx, fit.cols * fit.cw, fit.rows * fit.ch);
    buildWidgets();
    _ = ui_gfx.applySettings(&g_adapter, &g_ui, &g_settings);
    setStatus();
    layoutAndDraw(0);
    return true;
}

pub fn openMemory(cols: u32, rows: u32) bool {
    g_settings = ui_gfx.defaultSettings();
    g_gfx = gfx.gfxOpenMemory(cols, rows) catch return false;
    ui_gfx.init(&g_adapter, g_gfx);
    buildWidgets();
    _ = ui_gfx.applySettings(&g_adapter, &g_ui, &g_settings);
    setStatus();
    layoutAndDraw(0);
    return true;
}

pub fn closeDisplay() void {
    ui_gfx.close(&g_adapter);
    gfx.gfxClose(g_gfx);
}
