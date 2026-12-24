// ui.zig — z98irc production UI/state module.
//
// Owns the cell-native tabs/topic/virtual-message-pane/nick-list/splitter/
// input/status UI over std_ui + ui_gfx, input/history/completion behavior,
// scrollback, and live event dispatch. Shared by production main.zig/session.zig
// and the replay harness tests/z98irc_replay.zig. Contains no test flags, replay
// loop, emit helpers, screen file output, or test failure injection.

const std = @import("std");
const gfx = @import("std_gfx.zig");
const ui_gfx = @import("../common/ui_gfx.zig");
const ui_replay = @import("../common/ui_replay.zig");
const std_ui = @import("std_ui.zig");
const std_ui_keys = @import("std_ui_keys.zig");
const arena_mod = @import("std_arena.zig");
const parse = @import("std_parse.zig");
const text_fold = @import("../common/text_fold.zig");
const common_boot = @import("../common/app_boot.zig");
const common_cli = @import("../common/cli.zig");
const irc = @import("client.zig");

const ARENA_SIZE: usize = 262144;
const STATUS_MAX: usize = 512;

pub const W_TABS: u16 = 1;
const W_TOPIC: u16 = 2;
const W_STATUS: u16 = 6;
const W_INPUT: u16 = 5;
const W_NICKS: u16 = 4;
const W_SPLIT: u16 = 7;
const W_HINT: u16 = 8;
const W_SCROLL: u16 = 9;
const W_MSG: u16 = 3;
const W_HELP: u16 = 10;
const W_HELP_TITLE: u16 = 11;
const W_HELP_KEYS1: u16 = 12;
const W_HELP_KEYS2: u16 = 13;
const W_HELP_KEYS3: u16 = 14;
const W_HELP_CMDS: u16 = 15;
const W_HELP_LEG1: u16 = 16;
const W_HELP_LEG2: u16 = 17;
const W_HELP_CLOSE: u16 = 18;

const HINT_TEXT: []const u8 = "Enter send  F1 help  /commands  Tab complete  PgUp/PgDn scroll  End  Ctrl+C/V";
const HELP_TITLE: []const u8 = "z98irc help  F1/Esc/Enter close";
const HELP_KEYS1: []const u8 = "Keys: Enter send  Tab complete/focus  Shift+Tab focus";
const HELP_KEYS2: []const u8 = "      F1 help  Esc close  PgUp/PgDn scroll  Home/End  Up/Down";
const HELP_KEYS3: []const u8 = "      Ctrl+A/C/X/V edit  Left/Right caret  wheel scroll";
const HELP_CMDS: []const u8 = "Commands: /help  /list  /me <text>  /join <#channel>  /quit";
const HELP_LEG1: []const u8 = "Colour legend: surface panel text muted field ok warn status";
const HELP_LEG2: []const u8 = "  alt link accent2 accent3 accent4 select attention bright";


var g_arena_buf: [ARENA_SIZE]u8 = undefined;
var g_arena: arena_mod.Arena = undefined;
var g_ui: std_ui.Ui = undefined;
var g_gfx: *gfx.Gfx = undefined;
var g_adapter: ui_gfx.Adapter = undefined;
var g_settings: ui_gfx.Settings = undefined;
var g_fold: text_fold.Session = undefined;
var g_client: irc.Client = undefined;
var g_now_ms: u32 = 0;
var g_last_completion: [irc.NICK_LEN]u8 = undefined;
var g_last_completion_len: usize = 0;
var g_last_history: [irc.INPUT_MAX]u8 = undefined;
var g_last_history_len: usize = 0;
var g_rows: [irc.RING_MAX]i32 = undefined;
var g_rows_valid: bool = false;
var g_rows_seq: u32 = 0;
var g_rows_count: usize = 0;
var g_rows_start: usize = 0;
var g_rows_wrap: i32 = 0;
var g_visual_count: i32 = 0;
var g_wrap_cols: i32 = 80;
var g_scroll_follow: bool = true;
var g_split_base: i32 = 0;
var g_split_dragging: bool = false;
var g_reconnect_remaining: u32 = 0;
var g_notice_buf: [64]u8 = undefined;
var g_notice_len: usize = 0;
var g_help_open: bool = false;
var g_help_saved_focus: u16 = 0;

var g_input_buf: [irc.INPUT_MAX]u8 = undefined;
var g_status_buf: [STATUS_MAX]u8 = undefined;
var g_status_len: usize = 0;
var g_tabs_buf: [128]u8 = undefined;
var g_tabs_len: usize = 0;
var g_topic_buf: [irc.TOPIC_MAX]u8 = undefined;
var g_topic_len: usize = 0;

var g_msg_items = std_ui.ItemSource{
    .ctx = @ptrCast(*void, &g_client),
    .count = msgCount,
    .render = msgRender,
};

var g_nick_items = std_ui.ItemSource{
    .ctx = @ptrCast(*void, &g_client),
    .count = nickCount,
    .render = nickRender,
};

fn startsWith(s: []const u8, prefix: []const u8) bool {
    return std.str.startsWith(s, prefix);
}

pub fn client() *irc.Client {
    return &g_client;
}

pub fn initState() void {
    g_arena = arena_mod.init(g_arena_buf[0..]);
    g_fold = text_fold.initSession();
    g_help_open = false;
    g_help_saved_focus = 0;
}

pub fn initGfx(g: *gfx.Gfx) void {
    g_gfx = g;
    ui_gfx.init(&g_adapter, g);
}

pub fn resetSettings() void {
    g_settings = ui_gfx.defaultSettings();
}

pub fn settingsPtr() *ui_gfx.Settings {
    return &g_settings;
}

pub fn defaultBackend() std_ui.UiBackend {
    return ui_gfx.backend(&g_adapter);
}

pub fn applySettings() void {
    _ = ui_gfx.applySettings(&g_adapter, &g_ui, &g_settings);
}

pub fn closeWindow() void {
    ui_gfx.close(&g_adapter);
    gfx.gfxClose(g_gfx);
}

pub fn gfxPtr() *gfx.Gfx {
    return g_gfx;
}

pub fn setNowMs(v: u32) void {
    g_now_ms = v;
}

pub fn nowMs() u32 {
    return g_now_ms;
}

pub fn setReconnectRemaining(v: u32) void {
    g_reconnect_remaining = v;
}

fn setNotice(text: []const u8) void {
    g_notice_len = common_boot.copyTo(g_notice_buf[0..], text);
}

fn buildPrefix(m: *const irc.Message, dst: []u8) usize {
    var plen: usize = 0;
    const nick = m.nick[0..m.nick_len];
    if (m.kind == @enumToInt(irc.Kind.system)) {
        plen = common_boot.copyTo(dst, "* ");
    } else if (m.kind == @enumToInt(irc.Kind.action)) {
        plen = common_boot.copyTo(dst, "* ");
        plen += common_boot.copyTo(dst[plen..], nick);
        plen += common_boot.copyTo(dst[plen..], " ");
    } else if (m.kind == @enumToInt(irc.Kind.notice)) {
        plen = common_boot.copyTo(dst, "-");
        plen += common_boot.copyTo(dst[plen..], nick);
        plen += common_boot.copyTo(dst[plen..], "- ");
    } else {
        plen = common_boot.copyTo(dst, "<");
        plen += common_boot.copyTo(dst[plen..], nick);
        plen += common_boot.copyTo(dst[plen..], "> ");
    }
    return plen;
}

fn foldedLen(m: *const irc.Message, dst: []u8) usize {
    const text = m.text[0..m.text_len];
    const folded = text_fold.displayFold(text, dst, &g_fold) orelse {
        return common_boot.copyTo(dst, text);
    };
    return folded.len;
}

fn msgRowCount(m: *const irc.Message, wrap: i32) i32 {
    var prefix: [irc.NICK_LEN + 8]u8 = undefined;
    const plen = buildPrefix(m, prefix[0..]);
    var tmp: [irc.LINE_MAX]u8 = undefined;
    const total = plen + foldedLen(m, tmp[0..]);
    const w: usize = @intCast(usize, if (wrap < 1) 1 else wrap);
    const rows = (total + w - 1) / w;
    if (rows < 1) return 1;
    return @intCast(i32, rows);
}

// Visual rows are recomputed only when the ring, wrap width, or view changes.
pub fn ensureRows() void {
    const r: *irc.Ring = &g_client.ring;
    var wrap = g_wrap_cols;
    if (wrap < 8) wrap = 8;
    if (g_rows_valid and g_rows_wrap == wrap and g_rows_seq == r.next_seq and
        g_rows_count == r.count and g_rows_start == r.start)
    {
        return;
    }
    var total: i32 = 0;
    var i: usize = 0;
    while (i < r.count) : (i += 1) {
        var m: irc.Message = undefined;
        if (irc.ringGet(&g_client, i, &m)) {
            g_rows[i] = msgRowCount(&m, wrap);
        } else {
            g_rows[i] = 1;
        }
        total += g_rows[i];
    }
    g_visual_count = total;
    g_rows_valid = true;
    g_rows_seq = r.next_seq;
    g_rows_count = r.count;
    g_rows_start = r.start;
    g_rows_wrap = wrap;
}

fn scrollMaxApp(count: i32, view: i32) i32 {
    if (view <= 0) return 0;
    const m = count - view;
    return if (m > 0) m else 0;
}

fn msgView() i32 {
    const mi = findWidget(W_MSG) orelse return 1;
    const h = g_ui.widgets[mi].h;
    return if (h > 0) h else 1;
}

fn syncMessageScroll() void {
    const mi = findWidget(W_MSG) orelse return;
    ensureRows();
    const max = scrollMaxApp(g_visual_count, g_ui.widgets[mi].h);
    const ms = &g_ui.states[mi];
    var top = ms.top_index;
    if (g_scroll_follow) {
        top = max;
    } else {
        if (top < 0) top = 0;
        if (top > max) top = max;
    }
    ms.top_index = top;
    ms.scroll_y = top;
    if (findWidget(W_SCROLL)) |si| {
        g_ui.states[si].top_index = top;
        g_ui.states[si].scroll_y = top;
    }
}

fn scrollMessageTo(top_want: i32) void {
    const mi = findWidget(W_MSG) orelse return;
    ensureRows();
    const max = scrollMaxApp(g_visual_count, g_ui.widgets[mi].h);
    var top = top_want;
    if (top < 0) top = 0;
    if (top > max) top = max;
    g_ui.states[mi].top_index = top;
    g_ui.states[mi].scroll_y = top;
    g_scroll_follow = top >= max;
    if (findWidget(W_SCROLL)) |si| {
        g_ui.states[si].top_index = top;
        g_ui.states[si].scroll_y = top;
    }
}

fn scrollMessageBy(delta: i32) void {
    const mi = findWidget(W_MSG) orelse return;
    scrollMessageTo(g_ui.states[mi].top_index + delta);
}

fn followFromMessage() void {
    const mi = findWidget(W_MSG) orelse return;
    ensureRows();
    const max = scrollMaxApp(g_visual_count, g_ui.widgets[mi].h);
    const top = g_ui.states[mi].top_index;
    g_scroll_follow = top >= max;
    if (findWidget(W_SCROLL)) |si| {
        g_ui.states[si].top_index = top;
        g_ui.states[si].scroll_y = top;
    }
}

fn saslName(s: irc.Sasl) []const u8 {
    if (s == .ok) return "ok";
    if (s == .fail) return "fail";
    if (s == .pending) return "pending";
    return "none";
}

fn ringCountNow() u32 {
    const r: *irc.Ring = &g_client.ring;
    return @intCast(u32, r.count);
}

fn findWidget(id: u16) ?usize {
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id == id) return i;
    }
    return null;
}

fn setWidgetText(id: u16, text: []const u8) void {
    const idx = findWidget(id) orelse return;
    g_ui.widgets[idx].text = text;
}

// ---------------------------------------------------------------------------
// Input edit buffer helpers (same gap model std_ui uses).
// ---------------------------------------------------------------------------

fn setInput(text: []const u8) void {
    var n = common_boot.copyTo(g_input_buf[0..], text);
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id != W_INPUT) continue;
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

fn clearInput() void {
    setInput("");
}

pub fn extractInput(outbuf: []u8) []const u8 {
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id != W_INPUT) continue;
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

// ---------------------------------------------------------------------------
// Status, tabs, topic.
// ---------------------------------------------------------------------------

pub fn setStatus() void {
    var p: usize = 0;
    if (g_client.disconnected) {
        if (g_client.reconnect_attempt > 0) {
            p += common_boot.copyTo(g_status_buf[p..], "status=reconnecting attempt=");
            var tmp: [12]u8 = undefined;
            p += common_boot.copyTo(g_status_buf[p..], parse.utoa(tmp[0..], g_client.reconnect_attempt));
            p += common_boot.copyTo(g_status_buf[p..], " delay=");
            p += common_boot.copyTo(g_status_buf[p..], parse.utoa(tmp[0..], g_client.reconnect_delay));
            if (g_reconnect_remaining > 0) {
                p += common_boot.copyTo(g_status_buf[p..], " retry_in=");
                p += common_boot.copyTo(g_status_buf[p..], parse.utoa(tmp[0..], g_reconnect_remaining));
            }
        } else {
            p += common_boot.copyTo(g_status_buf[p..], "status=disconnected");
        }
    } else if (g_client.registered) {
        p += common_boot.copyTo(g_status_buf[p..], "status=connected registered");
    } else {
        p += common_boot.copyTo(g_status_buf[p..], "status=connecting");
    }
    p += common_boot.copyTo(g_status_buf[p..], " tls=1.3 sasl=");
    p += common_boot.copyTo(g_status_buf[p..], saslName(g_client.sasl));
    p += common_boot.copyTo(g_status_buf[p..], " nicks=");
    var tmp: [12]u8 = undefined;
    p += common_boot.copyTo(g_status_buf[p..], parse.utoa(tmp[0..], @intCast(u32, g_client.nick_count)));
    p += common_boot.copyTo(g_status_buf[p..], " ring=");
    p += common_boot.copyTo(g_status_buf[p..], parse.utoa(tmp[0..], ringCountNow()));
    p += common_boot.copyTo(g_status_buf[p..], " flood=");
    p += common_boot.copyTo(g_status_buf[p..], parse.utoa(tmp[0..], g_client.flood_tokens));
    if (g_client.send_fail > 0) {
        p += common_boot.copyTo(g_status_buf[p..], " send=failed fail=");
        p += common_boot.copyTo(g_status_buf[p..], parse.utoa(tmp[0..], g_client.send_fail));
    } else {
        p += common_boot.copyTo(g_status_buf[p..], " send=ok");
    }
    if (g_scroll_follow) {
        p += common_boot.copyTo(g_status_buf[p..], " scroll=follow");
    } else {
        p += common_boot.copyTo(g_status_buf[p..], " scroll=hold");
    }
    if (g_notice_len > 0) {
        p += common_boot.copyTo(g_status_buf[p..], " notice=");
        p += common_boot.copyTo(g_status_buf[p..], g_notice_buf[0..g_notice_len]);
    }
    g_status_len = p;
    setWidgetText(W_STATUS, g_status_buf[0..g_status_len]);
}

pub fn activeTab() u32 {
    if (findWidget(W_TABS)) |idx| {
        const v = g_ui.states[idx].sel_index;
        if (v > 0) return @intCast(u32, v);
    }
    return 0;
}

pub fn updateTabs() void {
    var p: usize = 0;
    p += common_boot.copyTo(g_tabs_buf[p..], g_client.channel[0..g_client.channel_len]);
    p += common_boot.copyTo(g_tabs_buf[p..], "|server");
    g_tabs_len = p;
    setWidgetText(W_TABS, g_tabs_buf[0..g_tabs_len]);
    if (findWidget(W_TABS)) |idx| {
        const st = &g_ui.states[idx];
        if (st.sel_index < 0) st.sel_index = 0;
        if (st.sel_index > 1) st.sel_index = 1;
    }
}

pub fn updateTopic() void {
    if (g_client.topic_len > 0) {
        g_topic_len = common_boot.copyTo(g_topic_buf[0..], g_client.topic[0..g_client.topic_len]);
    } else {
        g_topic_len = common_boot.copyTo(g_topic_buf[0..], "(no topic)");
    }
    setWidgetText(W_TOPIC, g_topic_buf[0..g_topic_len]);
}

// ---------------------------------------------------------------------------
// Item sources: virtual message pane and nick list.
// ---------------------------------------------------------------------------

fn fillRow(cells: []std_ui.Cell, fg: u8, bg: u8) void {
    var i: usize = 0;
    while (i < cells.len) : (i += 1) {
        cells[i] = std_ui.Cell{ .ch = ' ', .fg = fg, .bg = bg, .attr = 0 };
    }
}

fn baseToken(kind: u8) u8 {
    if (kind == @enumToInt(irc.Kind.system)) return @intCast(u8, @enumToInt(std_ui.ThemeToken.muted));
    if (kind == @enumToInt(irc.Kind.action)) return @intCast(u8, @enumToInt(std_ui.ThemeToken.accent3));
    if (kind == @enumToInt(irc.Kind.notice)) return @intCast(u8, @enumToInt(std_ui.ThemeToken.warn));
    return @intCast(u8, @enumToInt(std_ui.ThemeToken.text));
}

fn runToken(style: u8) u8 {
    if ((style & 1) != 0) return @intCast(u8, @enumToInt(std_ui.ThemeToken.accent2));
    if ((style & 8) != 0) return @intCast(u8, @enumToInt(std_ui.ThemeToken.accent3));
    if ((style & 2) != 0) return @intCast(u8, @enumToInt(std_ui.ThemeToken.accent4));
    if ((style & 4) != 0) return @intCast(u8, @enumToInt(std_ui.ThemeToken.link));
    return @intCast(u8, @enumToInt(std_ui.ThemeToken.text));
}

fn writeCells(cells: []std_ui.Cell, at: *usize, text: []const u8, fg: u8, bg: u8) void {
    var i: usize = 0;
    while (i < text.len and at.* < cells.len) : (i += 1) {
        cells[at.*].ch = text[i];
        cells[at.*].fg = fg;
        cells[at.*].bg = bg;
        at.* += 1;
    }
}

fn msgCount(ctx: *void) u32 {
    _ = ctx;
    ensureRows();
    if (g_visual_count < 0) return 0;
    return @intCast(u32, g_visual_count);
}

fn msgRender(ctx: *void, index: u32, cells: []std_ui.Cell) u32 {
    _ = ctx;
    const bg: u8 = @intCast(u8, @enumToInt(std_ui.ThemeToken.panel));
    fillRow(cells, @intCast(u8, @enumToInt(std_ui.ThemeToken.text)), bg);
    ensureRows();
    var want: i32 = @intCast(i32, index);
    var mi: usize = 0;
    while (mi < g_rows_count) : (mi += 1) {
        if (want < g_rows[mi]) break;
        want -= g_rows[mi];
    }
    var m: irc.Message = undefined;
    if (mi >= g_rows_count or !irc.ringGet(&g_client, mi, &m)) {
        return @intCast(u32, cells.len);
    }
    const fg = baseToken(m.kind);
    var prefix: [irc.NICK_LEN + 8]u8 = undefined;
    const plen = buildPrefix(&m, prefix[0..]);
    var folded_buf: [irc.LINE_MAX]u8 = undefined;
    const text = m.text[0..m.text_len];
    const folded = text_fold.displayFold(text, folded_buf[0..], &g_fold) orelse folded_buf[0..0];
    var line: [irc.LINE_MAX + irc.NICK_LEN + 8]u8 = undefined;
    var line_len: usize = 0;
    line_len += common_boot.copyTo(line[line_len..], prefix[0..plen]);
    line_len += common_boot.copyTo(line[line_len..], folded);
    const wrap: usize = @intCast(usize, if (g_wrap_cols < 1) 1 else g_wrap_cols);
    const start = @intCast(usize, want) * wrap;
    if (start >= line_len) return @intCast(u32, cells.len);
    var end = start + wrap;
    if (end > line_len) end = line_len;
    var at: usize = 0;
    writeCells(cells, &at, line[start..end], fg, bg);
    var r: usize = 0;
    while (r < m.run_count) : (r += 1) {
        const run = &m.runs[r];
        const rfg = runToken(run.style);
        var k: usize = 0;
        while (k < run.len) : (k += 1) {
            const line_idx = plen + @intCast(usize, run.off) + k;
            if (line_idx < start) continue;
            const cidx = line_idx - start;
            if (cidx < cells.len) cells[cidx].fg = rfg;
        }
    }
    return @intCast(u32, cells.len);
}

fn nickCount(ctx: *void) u32 {
    _ = ctx;
    return @intCast(u32, g_client.nick_count);
}

fn nickRender(ctx: *void, index: u32, cells: []std_ui.Cell) u32 {
    _ = ctx;
    const bg: u8 = @intCast(u8, @enumToInt(std_ui.ThemeToken.panel));
    fillRow(cells, @intCast(u8, @enumToInt(std_ui.ThemeToken.text)), bg);
    if (index >= g_client.nick_count) return @intCast(u32, cells.len);
    const ns: *[irc.NICK_MAX]irc.Nick = &g_client.nicks;
    const n = &ns[index];
    var at: usize = 0;
    var prefix: [2]u8 = undefined;
    if (n.prefix != 0) {
        prefix[0] = n.prefix;
        const fg: u8 = @intCast(u8, @enumToInt(std_ui.ThemeToken.accent3));
        writeCells(cells, &at, prefix[0..1], fg, bg);
    }
    writeCells(cells, &at, n.name[0..n.len], @intCast(u8, @enumToInt(std_ui.ThemeToken.text)), bg);
    return @intCast(u32, cells.len);
}

// ---------------------------------------------------------------------------
// Layout and draw.
// ---------------------------------------------------------------------------

fn applySplitterDrag() void {
    const idx = findWidget(W_SPLIT) orelse return;
    const nidx = findWidget(W_NICKS) orelse return;
    const s = &g_ui.states[idx];
    if (s.drag_kind != 0) {
        if (!g_split_dragging) {
            g_split_base = g_ui.widgets[nidx].want_w;
            g_split_dragging = true;
        }
        const cols: i32 = @intCast(i32, g_ui.cols);
        var max = cols / 2;
        if (max < 10) max = 10;
        var w = g_split_base - s.drag_accum;
        if (w < 6) w = 6;
        if (w > max) w = max;
        g_ui.widgets[nidx].want_w = w;
    } else {
        g_split_dragging = false;
    }
}

pub fn layoutAndDraw(now_ms: u32) void {
    applySplitterDrag();
    std_ui.uiLayout(&g_ui);
    placeHelp();
    if (findWidget(W_MSG)) |idx| {
        var wrap = g_ui.widgets[idx].w;
        if (wrap < 8) wrap = 8;
        if (wrap != g_wrap_cols) {
            g_wrap_cols = wrap;
            g_rows_valid = false;
        }
    }
    syncMessageScroll();
    _ = ui_gfx.drawFrame(&g_adapter, &g_ui, now_ms);
}

// ---------------------------------------------------------------------------
// Input actions.
// ---------------------------------------------------------------------------

fn sendUserLine(text: []const u8) bool {
    var buf: [irc.INPUT_MAX + 64]u8 = undefined;
    var at: usize = 0;
    at += common_boot.copyTo(buf[at..], "PRIVMSG ");
    at += common_boot.copyTo(buf[at..], g_client.channel[0..g_client.channel_len]);
    at += common_boot.copyTo(buf[at..], " :");
    at += common_boot.copyTo(buf[at..], text);
    return irc.send(&g_client, buf[0..at]);
}

fn sendActionLine(text: []const u8) bool {
    var buf: [irc.INPUT_MAX + 80]u8 = undefined;
    var at: usize = 0;
    at += common_boot.copyTo(buf[at..], "PRIVMSG ");
    at += common_boot.copyTo(buf[at..], g_client.channel[0..g_client.channel_len]);
    at += common_boot.copyTo(buf[at..], " :");
    buf[at] = 1;
    at += 1;
    at += common_boot.copyTo(buf[at..], "ACTION ");
    at += common_boot.copyTo(buf[at..], text);
    buf[at] = 1;
    at += 1;
    return irc.send(&g_client, buf[0..at]);
}

fn setFocus(id: u16) void {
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

fn isHelpWidget(id: u16) bool {
    return id >= W_HELP and id <= W_HELP_CLOSE;
}

fn setWidgetRect(id: u16, x: i32, y: i32, w: i32, h: i32) void {
    const idx = findWidget(id) orelse return;
    g_ui.widgets[idx].x = x;
    g_ui.widgets[idx].y = y;
    g_ui.widgets[idx].w = w;
    g_ui.widgets[idx].h = h;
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
    g_ui.modal_count = 0;
    g_ui.modals[0] = 0;
    setHelpVisible(false);
    if (g_help_saved_focus == 0) g_help_saved_focus = W_INPUT;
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
    const h: i32 = 11;
    const x = (cols - w) / 2;
    const y = (rows - h) / 2;
    setWidgetRect(W_HELP, x, y, w, h);
    setWidgetRect(W_HELP_TITLE, x + 2, y + 1, w - 4, 1);
    setWidgetRect(W_HELP_KEYS1, x + 2, y + 2, w - 4, 1);
    setWidgetRect(W_HELP_KEYS2, x + 2, y + 3, w - 4, 1);
    setWidgetRect(W_HELP_KEYS3, x + 2, y + 4, w - 4, 1);
    setWidgetRect(W_HELP_CMDS, x + 2, y + 5, w - 4, 1);
    setWidgetRect(W_HELP_LEG1, x + 2, y + 6, w - 4, 1);
    setWidgetRect(W_HELP_LEG2, x + 2, y + 7, w - 4, 1);
    setWidgetRect(W_HELP_CLOSE, x + 2, y + 9, 22, 1);
}

fn submitInput() void {
    var buf: [irc.INPUT_MAX]u8 = undefined;
    const text = extractInput(buf[0..]);
    if (text.len == 0) return;
    if (text[0] == '/') {
        var ok = true;
        if (common_cli.eq(text, "/help")) {
            openHelp();
        } else if (common_cli.eq(text, "/list")) {
            ok = irc.send(&g_client, "LIST");
            if (ok) {
                g_client.list_shown = 0;
                g_client.list_dropped = 0;
            }
        } else if (startsWith(text, "/me ") and text.len > 4) {
            if (irc.floodAllow(&g_client, g_now_ms)) {
                ok = sendActionLine(text[4..]);
                if (ok) irc.pushMessage(&g_client, .action, g_client.nick[0..g_client.nick_len], text[4..], g_now_ms);
            } else {
                setNotice("flood denied");
            }
        } else if (startsWith(text, "/join ") and text.len > 6) {
            var jbuf: [80]u8 = undefined;
            var at: usize = 0;
            at += common_boot.copyTo(jbuf[at..], "JOIN ");
            at += common_boot.copyTo(jbuf[at..], text[6..]);
            ok = irc.send(&g_client, jbuf[0..at]);
        } else if (common_cli.eq(text, "/quit")) {
            ok = irc.send(&g_client, "QUIT :leaving");
            if (ok) g_client.disconnected = true;
        }
        if (!ok) {
            setNotice("send failed");
        } else {
            irc.historyPush(&g_client, text);
            clearInput();
        }
        setStatus();
        return;
    }
    if (!irc.floodAllow(&g_client, g_now_ms)) {
        setNotice("flood denied");
        setStatus();
        return;
    }
    if (sendUserLine(text)) {
        irc.pushMessage(&g_client, .chat, g_client.nick[0..g_client.nick_len], text, g_now_ms);
        irc.historyPush(&g_client, text);
        clearInput();
    } else {
        setNotice("send failed");
    }
    setStatus();
}

fn completeInput() void {
    var buf: [irc.INPUT_MAX]u8 = undefined;
    const text = extractInput(buf[0..]);
    var start: usize = 0;
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        if (text[i] == ' ') start = i + 1;
    }
    const prefix = text[start..];
    var nickbuf: [irc.NICK_LEN]u8 = undefined;
    if (irc.complete(&g_client, prefix, nickbuf[0..])) |nick| {
        var outbuf: [irc.INPUT_MAX]u8 = undefined;
        var at: usize = 0;
        at += common_boot.copyTo(outbuf[at..], text[0..start]);
        at += common_boot.copyTo(outbuf[at..], nick);
        setInput(outbuf[0..at]);
        g_last_completion_len = common_boot.copyTo(g_last_completion[0..], nick);
    }
}

fn onInput(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    if (ev.kind == .key and ev.code == std_ui.KEY_ENTER) {
        submitInput();
        return true;
    }
    if (ev.kind == .key and ev.code == std_ui.KEY_UP) {
        var buf: [irc.INPUT_MAX]u8 = undefined;
        if (irc.historyPrev(&g_client, buf[0..])) |h| {
            setInput(h);
            g_last_history_len = common_boot.copyTo(g_last_history[0..], h);
        }
        return true;
    }
    if (ev.kind == .key and ev.code == std_ui.KEY_DOWN) {
        var buf: [irc.INPUT_MAX]u8 = undefined;
        if (irc.historyNext(&g_client, buf[0..])) |h| {
            setInput(h);
        } else {
            clearInput();
        }
        return true;
    }
    return false;
}

fn noEvent(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    return false;
}

fn onMsg(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    if (ev.kind == .wheel or ev.kind == .mouse_down or ev.kind == .mouse_up or ev.kind == .mouse_move) {
        followFromMessage();
        return true;
    }
    return false;
}

fn onScroll(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    const si = findWidget(W_SCROLL) orelse return false;
    const mi = findWidget(W_MSG) orelse return false;
    ensureRows();
    const top = g_ui.states[si].top_index;
    g_ui.states[mi].top_index = top;
    g_ui.states[mi].scroll_y = top;
    const max = scrollMaxApp(g_visual_count, g_ui.widgets[mi].h);
    g_scroll_follow = top >= max;
    return true;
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
    if (ev.code == std_ui.KEY_TAB and g_ui.focus == W_INPUT and
        (ev.mods & (std_ui.MOD_SHIFT | std_ui.MOD_CTRL | std_ui.MOD_ALT | std_ui.MOD_META)) == 0)
    {
        completeInput();
        return true;
    }
    if (ev.code == std_ui_keys.KEY_PGUP) {
        scrollMessageBy(-msgView());
        return true;
    }
    if (ev.code == std_ui_keys.KEY_PGDN) {
        scrollMessageBy(msgView());
        return true;
    }
    if (ev.code == std_ui.KEY_HOME and g_ui.focus != W_INPUT) {
        scrollMessageTo(0);
        return true;
    }
    if (ev.code == std_ui.KEY_END and g_ui.focus != W_INPUT) {
        scrollMessageTo(2147483647);
        return true;
    }
    return false;
}

pub fn dispatchEvent(ev: *const std_ui.UiEvent) void {
    if (!globalShortcut(ev)) _ = std_ui.uiHandle(&g_ui, ev);
}

pub fn fitEventGrid(ev: *std_ui.UiEvent) void {
    const geom = ui_gfx.fitGrid(g_gfx, ev.cols, ev.rows);
    ev.cols = geom.cols;
    ev.rows = geom.rows;
}

pub fn handleOnly(ev: *std_ui.UiEvent) bool {
    return std_ui.uiHandle(&g_ui, ev);
}

fn gridChanged(before_cols: u16, before_rows: u16) void {
    if (g_ui.cols == before_cols and g_ui.rows == before_rows) return;
    g_settings.cols = g_ui.cols;
    g_settings.rows = g_ui.rows;
    _ = ui_gfx.saveSettings(ui_gfx.SETTINGS_PATH, &g_settings);
}

pub fn handleRawEvent(raw: *const gfx.Event, now_ms: u32) void {
    const before_cols = g_ui.cols;
    const before_rows = g_ui.rows;
    var ev = ui_replay.mapGfxEvent(raw, now_ms);
    if (raw.kind == .resize) fitEventGrid(&ev);
    g_now_ms = now_ms;
    normalizeEventCode(&ev);
    dispatchEvent(&ev);
    if (raw.kind == .resize) gridChanged(before_cols, before_rows);
}

// ---------------------------------------------------------------------------
// Widgets and initialization.
// ---------------------------------------------------------------------------

pub fn buildWidgets(backend_in: std_ui.UiBackend) void {
    var widgets: [18]std_ui.Widget = undefined;
    var i: usize = 0;
    while (i < 18) : (i += 1) {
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
            .edit_buf = g_input_buf[0..0],
            .edit_cap = 0,
            .items = &g_msg_items,
            .on_event = noEvent,
            .app = @ptrCast(*void, &g_client),
        };
    }
    widgets[0] = std_ui.Widget{
        .id = W_TABS,
        .parent = 0,
        .kind = .tabs,
        .dock = .top,
        .want_w = 0,
        .want_h = 1,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 1,
        .text = g_tabs_buf[0..0],
        .edit_buf = g_input_buf[0..0],
        .edit_cap = 0,
        .items = &g_msg_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_client),
    };
    widgets[1] = std_ui.Widget{
        .id = W_TOPIC,
        .parent = 0,
        .kind = .label,
        .dock = .top,
        .want_w = 0,
        .want_h = 1,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 0,
        .text = g_topic_buf[0..0],
        .edit_buf = g_input_buf[0..0],
        .edit_cap = 0,
        .items = &g_msg_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_client),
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
        .edit_buf = g_input_buf[0..0],
        .edit_cap = 0,
        .items = &g_msg_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_client),
    };
    widgets[3] = std_ui.Widget{
        .id = W_INPUT,
        .parent = 0,
        .kind = .edit,
        .dock = .bottom,
        .want_w = 0,
        .want_h = 1,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 1 | 8,
        .text = "",
        .edit_buf = g_input_buf[0..],
        .edit_cap = irc.INPUT_MAX,
        .items = &g_msg_items,
        .on_event = onInput,
        .app = @ptrCast(*void, &g_client),
    };
    widgets[4] = std_ui.Widget{
        .id = W_NICKS,
        .parent = 0,
        .kind = .list,
        .dock = .right,
        .want_w = 20,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 1,
        .text = "",
        .edit_buf = g_input_buf[0..0],
        .edit_cap = 0,
        .items = &g_nick_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_client),
    };
    widgets[5] = std_ui.Widget{
        .id = W_SPLIT,
        .parent = 0,
        .kind = .splitter,
        .dock = .right,
        .want_w = 1,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 0,
        .text = "",
        .edit_buf = g_input_buf[0..0],
        .edit_cap = 0,
        .items = &g_msg_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_client),
    };
    widgets[6] = std_ui.Widget{
        .id = W_SCROLL,
        .parent = 0,
        .kind = .scrollbar,
        .dock = .right,
        .want_w = 1,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 0,
        .text = "",
        .edit_buf = g_input_buf[0..0],
        .edit_cap = 0,
        .items = &g_msg_items,
        .on_event = onScroll,
        .app = @ptrCast(*void, &g_client),
    };
    widgets[7] = std_ui.Widget{
        .id = W_HINT,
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
        .text = HINT_TEXT,
        .edit_buf = g_input_buf[0..0],
        .edit_cap = 0,
        .items = &g_msg_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_client),
    };
    widgets[8] = std_ui.Widget{
        .id = W_MSG,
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
        .edit_buf = g_input_buf[0..0],
        .edit_cap = 0,
        .items = &g_msg_items,
        .on_event = onMsg,
        .app = @ptrCast(*void, &g_client),
    };
    widgets[9] = std_ui.Widget{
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
        .edit_buf = g_input_buf[0..0],
        .edit_cap = 0,
        .items = &g_msg_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_client),
    };
    widgets[10] = std_ui.Widget{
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
        .edit_buf = g_input_buf[0..0],
        .edit_cap = 0,
        .items = &g_msg_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_client),
    };
    widgets[11] = std_ui.Widget{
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
        .edit_buf = g_input_buf[0..0],
        .edit_cap = 0,
        .items = &g_msg_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_client),
    };
    widgets[12] = std_ui.Widget{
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
        .edit_buf = g_input_buf[0..0],
        .edit_cap = 0,
        .items = &g_msg_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_client),
    };
    widgets[13] = std_ui.Widget{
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
        .edit_buf = g_input_buf[0..0],
        .edit_cap = 0,
        .items = &g_msg_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_client),
    };
    widgets[14] = std_ui.Widget{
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
        .edit_buf = g_input_buf[0..0],
        .edit_cap = 0,
        .items = &g_msg_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_client),
    };
    widgets[15] = std_ui.Widget{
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
        .edit_buf = g_input_buf[0..0],
        .edit_cap = 0,
        .items = &g_msg_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_client),
    };
    widgets[16] = std_ui.Widget{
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
        .edit_buf = g_input_buf[0..0],
        .edit_cap = 0,
        .items = &g_msg_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_client),
    };
    widgets[17] = std_ui.Widget{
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
        .edit_buf = g_input_buf[0..0],
        .edit_cap = 0,
        .items = &g_msg_items,
        .on_event = onHelpClose,
        .app = @ptrCast(*void, &g_client),
    };
    std_ui.uiInit(&g_ui, backend_in, &g_arena, widgets[0..]);
    g_ui.focus = W_INPUT;
    var k: usize = 0;
    while (k < g_ui.widget_count) : (k += 1) {
        g_ui.states[k].focused = (g_ui.widgets[k].id == W_INPUT);
    }
}

// ---------------------------------------------------------------------------
// Read-only state accessors for the replay harness.
// ---------------------------------------------------------------------------

pub fn statusText() []const u8 {
    return g_status_buf[0..g_status_len];
}

pub fn noticeText() []const u8 {
    return g_notice_buf[0..g_notice_len];
}

pub fn inputText(buf: []u8) []const u8 {
    return extractInput(buf);
}

pub fn scrollTop() i32 {
    if (findWidget(W_MSG)) |mi| {
        const st = &g_ui.states[mi];
        return if (st.top_index < 0) 0 else st.top_index;
    }
    return 0;
}

pub fn scrollMax() i32 {
    if (findWidget(W_MSG)) |mi| {
        ensureRows();
        return scrollMaxApp(g_visual_count, g_ui.widgets[mi].h);
    }
    return 0;
}

pub fn scrollFollow() bool {
    return g_scroll_follow;
}

pub fn nickWidth() u32 {
    if (findWidget(W_NICKS)) |ni| {
        if (g_ui.widgets[ni].w < 0) return 0;
        return @intCast(u32, g_ui.widgets[ni].w);
    }
    return 0;
}

pub fn paneVirtualCount() u32 {
    ensureRows();
    return @intCast(u32, if (g_visual_count < 0) 0 else g_visual_count);
}

pub fn wrapCols() i32 {
    return g_wrap_cols;
}

pub fn focusId() u16 {
    return g_ui.focus;
}

pub fn unmappedCount() u32 {
    return g_fold.unmapped;
}

pub fn completionLast() []const u8 {
    return g_last_completion[0..g_last_completion_len];
}

pub fn historyLast() []const u8 {
    return g_last_history[0..g_last_history_len];
}

pub fn dumpCells(buf: []u8) usize {
    return std_ui.uiDumpCells(&g_ui, buf);
}
