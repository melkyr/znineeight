// main.zig — z98irc: native IRC client for P5-M4D (design §7.3, Task 17).
//
// Cell-native tabs/topic/virtual-message-pane/nick-list/splitter/input/status
// over the shared std_ui + ui_gfx adapter. TLS 1.3-only transport with the
// public CA store; every connect calls timeEnsure first. Lines are read through
// std_stream.TlsLineReader and parsed by std_irc. Credentials live only in the
// shared common/cred.zig store; crash redaction is installed before the load.
//
// Test-only: `--test-events <path>` replays fixed 14-field UiEvent records and
// drives the recorded `server.bin` transcript selected by the profile
// `scenario` key. This path is not normal CLI.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const gfx = @import("std_gfx.zig");
const ui_gfx = @import("../common/ui_gfx.zig");
const ui_replay = @import("../common/ui_replay.zig");
const std_ui = @import("std_ui.zig");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const os = @import("std_os.zig");
const parse = @import("std_parse.zig");
const time = @import("std_time.zig");
const time_sync = @import("std_time_sync.zig");
const tls = @import("std_tls.zig");
const tls_io = @import("std_tls_io.zig");
const net = @import("std_net.zig");
const rand = @import("std_rand.zig");
const x509 = @import("std_x509.zig");
const rootca = @import("std_rootca.zig");
const stream = @import("std_stream.zig");
const text_fold = @import("../common/text_fold.zig");
const cred = @import("../common/cred.zig");
const common_boot = @import("../common/app_boot.zig");
const common_cli = @import("../common/cli.zig");
const irc = @import("client.zig");
const profile = @import("profile.zig");

const SERVER_MAX: usize = 2 * 1024 * 1024;
const EVENTS_MAX: usize = 65536;
const SCREEN_MAX: usize = 16384;
const STATUS_MAX: usize = 512;
const MODAL_MAX: usize = 256;
const ARENA_SIZE: usize = 262144;
const STORE_ARENA_SIZE: usize = 512 * 1024;
const TIME_FLOOR: i64 = 1767225600;
const TIME_SLACK: i64 = 86400;
const TIME_TIMEOUT_MS: u32 = 1500;
const CONNECT_TIMEOUT_MS: u32 = 15000;
const IO_TIMEOUT_MS: u32 = 15000;
const CRED_PATH: []const u8 = "z98irc.cred";
const SERVER_PATH: []const u8 = "server.bin";
const SCREEN_PATH: []const u8 = "screen.txt";
const CRASH_LOG: []const u8 = "crash.log";
const CRASH_DMP: []const u8 = "crash.dmp";

const W_TABS: u16 = 1;
const W_TOPIC: u16 = 2;
const W_STATUS: u16 = 6;
const W_INPUT: u16 = 5;
const W_NICKS: u16 = 4;
const W_SPLIT: u16 = 7;
const W_HINT: u16 = 8;
const W_SCROLL: u16 = 9;
const W_MSG: u16 = 3;

const HINT_TEXT: []const u8 = "Tab complete  PgUp/PgDn scroll  End latest  Ctrl+C/V copy/paste";
const KEY_PGUP: u16 = 0x21;
const KEY_PGDN: u16 = 0x22;
const TEST_CMD_INJECT: u16 = 1;

const SrcMode = enum(u8) { tls, memory };

// Test-only would-block marker: the memory source consumes it and returns one
// would-block, simulating a TLS record boundary in the middle of a line.
const WB_MARKER = [_]u8{ 0, 'Z', '9', '8', 'W', 'B', 0 };

const Src = struct {
    mode: SrcMode,
    io: *tls_io.TlsIo,
    data: []const u8,
    pos: usize,
    marker_hit: bool,
};

var g_arena_buf: [ARENA_SIZE]u8 = undefined;
var g_arena: arena_mod.Arena = undefined;
var g_store_arena_buf: [STORE_ARENA_SIZE]u8 = undefined;
var g_store_arena: arena_mod.Arena = undefined;
var g_store: x509.TrustStore = undefined;
var g_ui: std_ui.Ui = undefined;
var g_gfx: *gfx.Gfx = undefined;
var g_adapter: ui_gfx.Adapter = undefined;
var g_settings: ui_gfx.Settings = undefined;
var g_fold: text_fold.Session = undefined;
var g_profile: profile.Profile = undefined;
var g_client: irc.Client = undefined;
var g_cred: cred.CredentialSlot = undefined;
var g_cred_loaded: bool = false;
var g_crash_installed: bool = false;
var g_test_mode: bool = false;
var g_now_ms: u32 = 0;
var g_now: i64 = 0;
var g_event_no: usize = 0;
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
var g_test_backend: std_ui.UiBackend = undefined;
var g_test_clip: [512]u8 = undefined;
var g_test_clip_len: usize = 0;

var g_server: [SERVER_MAX]u8 = undefined;
var g_server_len: usize = 0;
var g_events: [EVENTS_MAX]u8 = undefined;
var g_events_len: usize = 0;

var g_input_buf: [irc.INPUT_MAX]u8 = undefined;
var g_status_buf: [STATUS_MAX]u8 = undefined;
var g_status_len: usize = 0;
var g_tabs_buf: [128]u8 = undefined;
var g_tabs_len: usize = 0;
var g_topic_buf: [irc.TOPIC_MAX]u8 = undefined;
var g_topic_len: usize = 0;

var g_tls_session: tls.TlsSession = undefined;
var g_tls_cfg: tls.TlsConfig = undefined;
var g_tls_rng: rand.Xoshiro256 = undefined;
var g_io: tls_io.TlsIo = undefined;
var g_src: Src = undefined;
var g_sock: net.Socket = -1;
var g_connected: bool = false;
var g_net_inited: bool = false;

var g_crash_buf: [4096]u8 = undefined;
var g_crash_log_buf: [256]u8 = undefined;
var g_crash_log_len: usize = 0;
var g_crash_dmp_buf: [256]u8 = undefined;
var g_crash_dmp_len: usize = 0;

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

fn out(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn outU32(v: u32) void {
    std.fmt.printU32(v);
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
fn ensureRows() void {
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

fn tlsMajor(v: u16) u32 {
    if (v == tls.TLS_VERSION_13) return 13;
    if (v == tls.TLS_VERSION_12) return 12;
    return 0;
}

fn saslName(s: irc.Sasl) []const u8 {
    if (s == .ok) return "ok";
    if (s == .fail) return "fail";
    if (s == .pending) return "pending";
    return "none";
}

fn caseName(mode: u8) []const u8 {
    if (mode == 0) return "ascii";
    if (mode == 2) return "rfc1459-strict";
    return "rfc1459";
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

fn extractInput(outbuf: []u8) []const u8 {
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

fn setStatus() void {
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

fn activeTab() u32 {
    if (findWidget(W_TABS)) |idx| {
        const v = g_ui.states[idx].sel_index;
        if (v > 0) return @intCast(u32, v);
    }
    return 0;
}

fn updateTabs() void {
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

fn updateTopic() void {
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

fn layoutAndDraw(now_ms: u32) void {
    applySplitterDrag();
    std_ui.uiLayout(&g_ui);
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
// Credentials and crash redaction.
// ---------------------------------------------------------------------------

fn setCrashPaths() void {
    g_crash_log_len = common_boot.copyTo(g_crash_log_buf[0..], CRASH_LOG);
    g_crash_dmp_len = common_boot.copyTo(g_crash_dmp_buf[0..], CRASH_DMP);
}

fn crashHandler(ctx: *std.debug.TrapContext) void {
    common_boot.crashHandler(ctx, g_crash_buf[0..], g_crash_dmp_buf[0..g_crash_dmp_len], g_crash_log_buf[0..g_crash_log_len]);
}

fn loadCredential() void {
    g_cred_loaded = false;
    g_cred.len = 0;
    cred.load(&g_cred, g_profile.cred_file[0..g_profile.cred_file_len]) catch {
        return;
    };
    g_cred_loaded = g_cred.len > 0;
    if (g_cred_loaded) irc.setCredential(&g_client, g_cred.bytes[0..g_cred.len]);
}

fn savePassword(arg: []const u8) i32 {
    if (arg.len == 0 or arg.len > cred.SLOT_BYTES) {
        out("z98irc: bad password\n");
        return 1;
    }
    var w: usize = 0;
    while (w < arg.len) : (w += 1) {
        const c = arg[w];
        if (c < 32 or c > 126) {
            out("z98irc: bad password\n");
            return 1;
        }
    }
    var slot: cred.CredentialSlot = undefined;
    if (hasByte(arg, ':')) {
        slot.len = common_boot.copyTo(slot.bytes[0..], arg);
    } else {
        var at: usize = common_boot.copyTo(slot.bytes[0..], g_profile.nick[0..g_profile.nick_len]);
        slot.bytes[at] = ':';
        at += 1;
        at += common_boot.copyTo(slot.bytes[at..], arg);
        slot.len = at;
    }
    cred.save(&slot, g_profile.cred_file[0..g_profile.cred_file_len]) catch {
        out("z98irc: credential error\n");
        return 1;
    };
    out("z98irc: password saved\n");
    return 0;
}

fn forgetPassword() i32 {
    g_cred.len = 0;
    cred.forget(&g_cred, g_profile.cred_file[0..g_profile.cred_file_len]);
    out("z98irc: credentials forgotten\n");
    return 0;
}

fn hasByte(s: []const u8, b: u8) bool {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == b) return true;
    }
    return false;
}

fn redactionMasked() bool {
    if (!g_cred_loaded or g_cred.len == 0) return false;
    var buf: [cred.SLOT_BYTES]u8 = undefined;
    const n = common_boot.copyTo(buf[0..], g_cred.bytes[0..g_cred.len]);
    cred.redactCrashState(buf[0..n]);
    var i: usize = 0;
    while (i < n) : (i += 1) {
        if (buf[i] != '*') return false;
    }
    return true;
}

// ---------------------------------------------------------------------------
// Time and transport.
// ---------------------------------------------------------------------------

fn ensureTime() void {
    var buf: [2048]u8 = undefined;
    var ar = arena_mod.init(buf[0..]);
    var servers: [2][]const u8 = undefined;
    var count: usize = 0;
    if (!g_test_mode) {
        servers[0] = "pool.ntp.org";
        servers[1] = "time.windows.com";
        count = 2;
    }
    const cfg = time_sync.TimeSyncConfig{
        .floor_unix = TIME_FLOOR,
        .regress_slack_sec = TIME_SLACK,
        .state_path = g_profile.time_state[0..g_profile.time_state_len],
        .servers = servers[0..count],
        .timeout_ms = TIME_TIMEOUT_MS,
        .allow_approximate = false,
    };
    _ = time_sync.timeEnsure(&ar, cfg) catch {};
    g_now = time.wallClockUnix();
    if (g_now <= 0) g_now = TIME_FLOOR;
}

fn ensureNet() bool {
    if (g_net_inited) return true;
    if (net.init() != 0) return false;
    g_net_inited = true;
    return true;
}

fn waitIo(io: *tls_io.TlsIo, timeout_ms: u32) bool {
    var r: net.fd_set = undefined;
    var w: net.fd_set = undefined;
    net.fdZero(@ptrCast(*u8, &r));
    net.fdZero(@ptrCast(*u8, &w));
    if (tls_io.tlsIoPending(io)) {
        net.fdSet(io.sock, @ptrCast(*u8, &w));
    } else {
        net.fdSet(io.sock, @ptrCast(*u8, &r));
    }
    const sr = net.select(io.sock + 1, @ptrCast(*u8, &r), @ptrCast(*u8, &w), null, @intCast(i32, timeout_ms));
    return sr > 0;
}

fn makeTlsConfig(host: []const u8, seed: u64) tls.TlsConfig {
    g_tls_rng = rand.xoshiroInit(seed);
    return tls.TlsConfig{
        .hostname = host,
        .store = &g_store,
        .rng = &g_tls_rng,
        .now_unix = g_now,
        .min_version = tls.TLS_VERSION_13,
        .max_version = tls.TLS_VERSION_13,
        .trust_mode = .ca,
        .alpn_h2 = false,
        .prefer_chacha20 = false,
        .offer_aes256 = false,
        .offer_pq = false,
    };
}

fn initTls(host: []const u8, seed: u64) void {
    g_tls_cfg = makeTlsConfig(host, seed);
    tls.tlsInit(&g_tls_session, &g_tls_cfg);
}

fn openConnection(host: []const u8, port: u16) bool {
    if (!ensureNet()) return false;
    const ip = net.resolve(host) catch return false;
    const sock = net.tcpSocket() catch return false;
    net.connectToIp(sock, ip, port, CONNECT_TIMEOUT_MS) catch {
        net.close(sock);
        return false;
    };
    net.setNonBlocking(&sock) catch {
        net.close(sock);
        return false;
    };
    const seed: u64 = @intCast(u64, g_now) ^ time.highRes() ^ @intCast(u64, sock);
    initTls(host, seed);
    g_sock = sock;
    tls_io.tlsIoInit(&g_io, &g_tls_session, sock);
    var guard: usize = 0;
    while (guard < 100000) {
        guard += 1;
        const ok = tls_io.tlsIoHandshakePump(&g_io) catch |e| {
            if (e == error.WouldBlock) {
                if (!waitIo(&g_io, IO_TIMEOUT_MS)) {
                    tls_io.tlsIoCloseForce(&g_io);
                    return false;
                }
                continue;
            }
            tls_io.tlsIoCloseForce(&g_io);
            return false;
        };
        if (ok) {
            g_connected = true;
            return true;
        }
    }
    tls_io.tlsIoCloseForce(&g_io);
    return false;
}

fn closeConnection() void {
    if (!g_connected) return;
    tls_io.tlsIoCloseForce(&g_io);
    g_connected = false;
}

fn srcRead(ctx: *void, buf: []u8) i32 {
    const s: *Src = @ptrCast(*Src, ctx);
    if (s.mode == .memory) {
        if (!s.marker_hit and s.pos + WB_MARKER.len <= s.data.len) {
            var same = true;
            var k: usize = 0;
            while (k < WB_MARKER.len) : (k += 1) {
                if (s.data[s.pos + k] != WB_MARKER[k]) {
                    same = false;
                    break;
                }
            }
            if (same) {
                s.pos += WB_MARKER.len;
                s.marker_hit = true;
                return 0;
            }
        }
        if (s.pos >= s.data.len) return -1;
        var n = s.data.len - s.pos;
        if (n > buf.len) n = buf.len;
        var i: usize = 0;
        while (i < n) : (i += 1) buf[i] = s.data[s.pos + i];
        s.pos += n;
        return @intCast(i32, n);
    }
    const n = tls_io.tlsIoReadPump(s.io, buf) catch |e| {
        if (e == error.WouldBlock) return 0;
        return -1;
    };
    if (n == 0) return -1;
    return @intCast(i32, n);
}

// Two-byte pushback in front of the raw byte source. It lets the IRC overflow
// path peek at the byte after an 8192-byte full-buffer line: a terminator means
// the line is a valid maximum-length line; anything else is an overlong
// continuation that must be discarded.
const PushSource = struct {
    inner: stream.ByteSource,
    pending: [2]u8,
    pending_len: usize,
};

fn pushRead(ctx: *void, buf: []u8) i32 {
    const p: *PushSource = @ptrCast(*PushSource, ctx);
    if (buf.len == 0) return 0;
    if (p.pending_len > 0) {
        var n = p.pending_len;
        if (n > buf.len) n = buf.len;
        var i: usize = 0;
        while (i < n) : (i += 1) buf[i] = p.pending[i];
        var j: usize = n;
        while (j < p.pending_len) : (j += 1) p.pending[j - n] = p.pending[j];
        p.pending_len -= n;
        return @intCast(i32, n);
    }
    return p.inner.read_fn(p.inner.ctx, buf);
}

fn pushUnread(p: *PushSource, bytes: []const u8) void {
    const n = bytes.len;
    if (n > p.pending.len or p.pending_len + n > p.pending.len) return;
    var i: usize = p.pending_len;
    while (i > 0) {
        i -= 1;
        p.pending[i + n] = p.pending[i];
    }
    i = 0;
    while (i < n) : (i += 1) p.pending[i] = bytes[i];
    p.pending_len += n;
}

fn pushPeek(p: *PushSource, dst: *u8) i32 {
    var one: [1]u8 = undefined;
    const r = pushRead(@ptrCast(*void, p), one[0..]);
    if (r <= 0) return r;
    dst.* = one[0];
    return r;
}

// Live sockets may not have the byte after a full-buffer line yet. Wait for it
// so the terminator-vs-continuation decision is not made from would-block.
// A wait failure is reported as would-block so the caller preserves state.
fn pushPeekWait(p: *PushSource, dst: *u8) i32 {
    while (true) {
        const r = pushPeek(p, dst);
        if (r != 0) return r;
        const s: *Src = @ptrCast(*Src, p.inner.ctx);
        if (s.mode != .tls) return 0;
        if (!waitIo(s.io, IO_TIMEOUT_MS)) return 0;
    }
    return 0;
}

// Discard bytes through the next LF. Returns 1 when the line ended, 0 when the
// source would block, and -1 when the source closed. Byte-at-a-time so no
// bytes after the newline are consumed and the call is retry-safe.
fn pushDiscardRest(p: *PushSource) i32 {
    var one: [1]u8 = undefined;
    while (true) {
        const r = pushRead(@ptrCast(*void, p), one[0..]);
        if (r < 0) return -1;
        if (r == 0) return 0;
        if (one[0] == '\n') return 1;
    }
    return -1;
}

// Persistent overflow state: the 8192-byte prefix survives a would-block while
// peeking at the next byte, and discard continues across retries until the
// physical line's LF is consumed.
const LineState = struct {
    have_prefix: bool,
    prefix_len: usize,
    prefix: [8192]u8,
    cr_boundary: bool,
    discarding: bool,
    overlongs: u32,
};

// Read one IRC line, swallowing the remainder of any overlong physical line.
// The reader returns a full 8192-byte prefix first; the 8192nd byte can be the
// end of a valid maximum-length line or the start of a discarded continuation.
// The prefix is never surfaced when a continuation exists.
fn readIrcLine(lr: *stream.TlsLineReader, ps: *PushSource, outbuf: []u8, st: *LineState) ![]const u8 {
    while (true) {
        if (st.discarding) {
            const d = pushDiscardRest(ps);
            if (d == 0) return error.WouldBlock;
            st.discarding = false;
            st.cr_boundary = false;
            lr.overflow_cont = false;
            lr.pending_cr = false;
            lr.len = 0;
            continue;
        }

        if (!st.have_prefix) {
            const line = try stream.tlsLineReaderRead(lr, outbuf);
            const full = (line.len == 8192 and lr.overflow_cont);
            const cr_full = (line.len == 8191 and lr.pending_cr);
            if (!full and !cr_full) return line;
            st.prefix_len = common_boot.copyTo(st.prefix[0..], line);
            st.have_prefix = true;
            st.cr_boundary = cr_full;
        }

        var b0: u8 = 0;
        const r0 = pushPeekWait(ps, &b0);
        if (r0 == 0) return error.WouldBlock;
        if (r0 < 0) {
            st.have_prefix = false;
            st.cr_boundary = false;
            return st.prefix[0..st.prefix_len];
        }
        if (b0 == '\n') {
            pushUnread(ps, "\n");
            st.have_prefix = false;
            st.cr_boundary = false;
            return st.prefix[0..st.prefix_len];
        }
        if (b0 == '\r' and !st.cr_boundary) {
            var b1: u8 = 0;
            const r1 = pushPeekWait(ps, &b1);
            if (r1 == 0) {
                pushUnread(ps, "\r");
                return error.WouldBlock;
            }
            if (r1 > 0 and b1 == '\n') {
                var pair: [2]u8 = undefined;
                pair[0] = '\r';
                pair[1] = '\n';
                pushUnread(ps, pair[0..]);
                st.have_prefix = false;
                st.cr_boundary = false;
                return st.prefix[0..st.prefix_len];
            }
        }

        st.have_prefix = false;
        st.cr_boundary = false;
        st.overlongs += 1;
        st.discarding = true;
    }
    return error.Closed;
}

fn tlsSend(ctx: *void, text: []const u8) bool {
    const io: *tls_io.TlsIo = @ptrCast(*tls_io.TlsIo, ctx);
    var buf: [irc.INPUT_MAX + 2]u8 = undefined;
    const n = common_boot.copyTo(buf[0..], text);
    buf[n] = '\r';
    buf[n + 1] = '\n';
    var off: usize = 0;
    const total = n + 2;
    while (off < total) {
        const w = tls_io.tlsIoWritePump(io, buf[off..total]) catch |e| {
            if (e == error.WouldBlock) {
                if (!waitIo(io, IO_TIMEOUT_MS)) return false;
                continue;
            }
            return false;
        };
        if (w == 0) return false;
        off += w;
    }
    return true;
}

fn testSend(ctx: *void, text: []const u8) bool {
    _ = ctx;
    _ = text;
    // Test-only failure injection: the send_fail scenario makes every wire
    // write fail so the UI's retry/feedback path can be replayed deterministically.
    if (common_cli.eq(g_profile.scenario[0..g_profile.scenario_len], "send_fail")) return false;
    return true;
}

// The headless gfx target has no OS clipboard. The recorded replay path uses a
// small in-process clipboard so the shared std_ui copy/paste path is exercised.
fn testClipSet(ctx: *void, s: []const u8) bool {
    _ = ctx;
    g_test_clip_len = common_boot.copyTo(g_test_clip[0..], s);
    return true;
}

fn testClipGet(ctx: *void, arena: *arena_mod.Arena) ?[]u8 {
    _ = ctx;
    if (g_test_clip_len == 0) return null;
    const dst = arena_mod.alloc(arena, g_test_clip_len) catch return null;
    var i: usize = 0;
    while (i < g_test_clip_len) : (i += 1) dst[i] = g_test_clip[i];
    return dst[0..g_test_clip_len];
}

// ---------------------------------------------------------------------------
// Recorded transcript selection.
// ---------------------------------------------------------------------------

fn selectSection(data: []const u8, name: []const u8) []const u8 {
    var has_sections = false;
    var p: usize = 0;
    while (p < data.len) {
        const s = p;
        while (p < data.len and data[p] != '\n') : (p += 1) {}
        if (p < data.len) p += 1;
        if (startsWith(data[s..p], "== ")) {
            has_sections = true;
            break;
        }
    }
    if (!has_sections) return data;

    p = 0;
    while (p < data.len) {
        const line_start = p;
        while (p < data.len and data[p] != '\n') : (p += 1) {}
        var line = data[line_start..p];
        if (p < data.len) p += 1;
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        if (!startsWith(line, "== ")) continue;
        var sname = line[3..];
        sname = trimSlice(sname);
        const body_start = p;
        var q = p;
        while (q < data.len) {
            const l2 = q;
            while (q < data.len and data[q] != '\n') : (q += 1) {}
            if (q < data.len) q += 1;
            if (startsWith(data[l2..q], "== ")) break;
        }
        const body_end = q;
        if (common_cli.eq(sname, name) or common_cli.eq(sname, "*")) return data[body_start..body_end];
    }
    return data[0..0];
}

fn trimSlice(s: []const u8) []const u8 {
    var lo: usize = 0;
    var hi: usize = s.len;
    while (lo < hi and (s[lo] == ' ' or s[lo] == '\t' or s[lo] == '\r' or s[lo] == '\n')) : (lo += 1) {}
    while (hi > lo and (s[hi - 1] == ' ' or s[hi - 1] == '\t' or s[hi - 1] == '\r' or s[hi - 1] == '\n')) : (hi -= 1) {}
    return s[lo..hi];
}

fn testBootstrap() void {
    ensureTime();
    g_tls_cfg = makeTlsConfig("pq.test", 0x5A17C0DE);
    setStatus();
    var section = selectSection(g_server[0..g_server_len], g_profile.scenario[0..g_profile.scenario_len]);
    if (section.len == 0) {
        section = selectSection(g_server[0..g_server_len], "full");
    }
    g_src = Src{ .mode = .memory, .io = &g_io, .data = section, .pos = 0, .marker_hit = false };
    const inner = stream.ByteSource{ .ctx = @ptrCast(*void, &g_src), .read_fn = srcRead };
    var ps = PushSource{ .inner = inner, .pending = [_]u8{ 0, 0 }, .pending_len = 0 };
    const bs = stream.ByteSource{ .ctx = @ptrCast(*void, &ps), .read_fn = pushRead };
    var lr = stream.tlsLineReaderInit(bs);
    var scratch: [8192]u8 = undefined;
    var st: LineState = undefined;
    st.have_prefix = false;
    st.prefix_len = 0;
    st.cr_boundary = false;
    st.discarding = false;
    st.overlongs = 0;
    irc.begin(&g_client);
    while (true) {
        const line = readIrcLine(&lr, &ps, scratch[0..], &st) catch |e| {
            var k: u32 = 0;
            while (k < st.overlongs) : (k += 1) irc.noteOverflow(&g_client);
            st.overlongs = 0;
            if (e == error.WouldBlock) continue;
            break;
        };
        var k: u32 = 0;
        while (k < st.overlongs) : (k += 1) irc.noteOverflow(&g_client);
        st.overlongs = 0;
        irc.handleServerLine(&g_client, line, g_now_ms);
    }
    updateTabs();
    updateTopic();
    setStatus();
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

fn submitInput() void {
    var buf: [irc.INPUT_MAX]u8 = undefined;
    const text = extractInput(buf[0..]);
    if (text.len == 0) return;
    if (text[0] == '/') {
        var ok = true;
        if (startsWith(text, "/me ") and text.len > 4) {
            if (irc.floodAllow(&g_client, g_now_ms)) {
                ok = sendActionLine(text[4..]);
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

fn normalizeEventCode(ev: *std_ui.UiEvent) void {
    ui_replay.normalizeEventCode(ev);
}

fn globalShortcut(ev: *const std_ui.UiEvent) bool {
    if (ev.kind != .key) return false;
    if (ev.code == std_ui.KEY_TAB and g_ui.focus == W_INPUT and
        (ev.mods & (std_ui.MOD_SHIFT | std_ui.MOD_CTRL | std_ui.MOD_ALT | std_ui.MOD_META)) == 0)
    {
        completeInput();
        return true;
    }
    if (ev.code == KEY_PGUP) {
        scrollMessageBy(-msgView());
        return true;
    }
    if (ev.code == KEY_PGDN) {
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

// ---------------------------------------------------------------------------
// Event replay (global 14-field format).
// ---------------------------------------------------------------------------

fn replayEvents() void {
    var p: usize = 0;
    var n: usize = 0;
    while (p < g_events_len) {
        const s = p;
        while (p < g_events_len and g_events[p] != '\n') : (p += 1) {}
        var line = g_events[s..p];
        if (p < g_events_len) p += 1;
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        var q: usize = 0;
        while (q < line.len and (line[q] == ' ' or line[q] == '\t')) : (q += 1) {}
        if (q >= line.len) continue;
        if (line[q] == '#') continue;
        var ev: std_ui.UiEvent = undefined;
        if (!ui_replay.parseEvent(line, &ev)) continue;
        normalizeEventCode(&ev);
        n += 1;
        g_event_no = n;
        g_now_ms = ev.now_ms;
        if (ev.kind == .command and ev.cmd == TEST_CMD_INJECT) {
            irc.handleServerLine(&g_client, ":alice!u@h PRIVMSG #z98 :late-autofollow", ev.now_ms);
            updateTabs();
            updateTopic();
            setStatus();
            layoutAndDraw(ev.now_ms);
            continue;
        }
        if (ev.kind == .resize) {
            const geom = ui_gfx.fitGrid(g_gfx, ev.cols, ev.rows);
            ev.cols = geom.cols;
            ev.rows = geom.rows;
            _ = std_ui.uiHandle(&g_ui, &ev);
            layoutAndDraw(ev.now_ms);
            continue;
        }
        if (globalShortcut(&ev)) {
            // handled
        } else {
            _ = std_ui.uiHandle(&g_ui, &ev);
        }
        layoutAndDraw(ev.now_ms);
        setStatus();
    }
}

// ---------------------------------------------------------------------------
// Output (test-only).
// ---------------------------------------------------------------------------

fn emitSends() void {
    const sb: *[irc.SEND_MAX]u8 = &g_client.sent;
    var p: usize = 0;
    while (p < g_client.sent_len) {
        const s = p;
        while (p < g_client.sent_len and sb[p] != '\n') : (p += 1) {}
        if (p > s) {
            out("IRC SEND ");
            out(sb[s..p]);
            out("\n");
        }
        if (p < g_client.sent_len) p += 1;
    }
}

fn emitRingEdge(which: []const u8, index: usize) void {
    var m: irc.Message = undefined;
    if (irc.ringGet(&g_client, index, &m)) {
        out("IRC ");
        out(which);
        out("=");
        out(m.text[0..m.text_len]);
        out("\n");
    }
}

fn emitIsupport() void {
    out("IRC isupport prefix=");
    out(g_client.isupport.prefix[0..g_client.isupport.prefix_len]);
    out(" chantypes=");
    out(g_client.isupport.chantypes[0..g_client.isupport.chantypes_len]);
    out(" chanmodes=");
    out(g_client.isupport.chanmodes[0..g_client.isupport.chanmodes_len]);
    out(" casemapping=");
    out(caseName(g_client.isupport.casemapping));
    out(" nicklen=");
    outU32(g_client.isupport.nicklen);
    out(" channellen=");
    outU32(g_client.isupport.channellen);
    out(" topiclen=");
    outU32(g_client.isupport.topiclen);
    out(" network=");
    out(g_client.isupport.network[0..g_client.isupport.network_len]);
    out(" targmax=");
    out(g_client.isupport.targmax[0..g_client.isupport.targmax_len]);
    out(" statusmsg=");
    out(g_client.isupport.statusmsg[0..g_client.isupport.statusmsg_len]);
    out(" monitor=");
    outU32(g_client.isupport.monitor);
    out("\n");
}

fn emitFinal() void {
    out("IRC tls_min=");
    outU32(tlsMajor(g_tls_cfg.min_version));
    out(" tls_max=");
    outU32(tlsMajor(g_tls_cfg.max_version));
    out("\n");
    out("IRC time=ensure\n");
    if (g_crash_installed) out("IRC crash_redaction=installed\n");
    if (g_cred_loaded) {
        out("IRC cred=loaded user=");
        out(g_client.cred_user[0..g_client.cred_user_len]);
        out(" pass_len=");
        outU32(@intCast(u32, g_client.cred_pass_len));
        out("\n");
    } else {
        out("IRC cred=none\n");
    }
    if (redactionMasked()) out("IRC redaction=masked\n") else out("IRC redaction=unmasked\n");
    emitSends();
    out("IRC cap=");
    out(g_client.caps[0..g_client.caps_len]);
    out("\nIRC sasl=");
    out(saslName(g_client.sasl));
    out("\nIRC registered=");
    if (g_client.registered) out("1") else out("0");
    out("\nIRC nick=");
    out(g_client.nick[0..g_client.nick_len]);
    out("\nIRC user=");
    out(g_client.user[0..g_client.user_len]);
    out("\nIRC join=");
    out(g_client.channel[0..g_client.channel_len]);
    out("\nIRC topic=");
    out(g_client.topic[0..g_client.topic_len]);
    out("\nIRC nicks=");
    outU32(@intCast(u32, g_client.nick_count));
    out("\n");
    emitIsupport();
    out("IRC ping=");
    out(g_client.ping_token[0..g_client.ping_len]);
    out(" pong=");
    outU32(g_client.pong_count);
    out("\n");
    if (g_client.dcc_ignored > 0) {
        out("IRC dcc=ignored\n");
    } else {
        out("IRC dcc=none\n");
    }
    if (g_client.overlong > 0) {
        out("IRC overlong=discarded\n");
    } else {
        out("IRC overlong=none\n");
    }
    out("IRC overlong_count=");
    outU32(g_client.overlong);
    out("\n");
    if (g_src.marker_hit) {
        out("IRC wouldblock=1\n");
    } else {
        out("IRC wouldblock=0\n");
    }
    if (g_client.classic512 > 0) {
        out("IRC classic512=accepted classic513=rejected\n");
    } else {
        out("IRC classic512=none classic513=none\n");
    }
    out("IRC messages=");
    outU32(g_client.chat_count);
    out("\nIRC ring=");
    outU32(ringCountNow());
    out("\n");
    if (ringCountNow() > 0) {
        emitRingEdge("ring_first", 0);
        emitRingEdge("ring_last", @intCast(usize, ringCountNow() - 1));
    }
    out("IRC rle_runs=");
    outU32(g_client.rle_runs);
    out("\nIRC rle=ok\n");
    ensureRows();
    out("IRC pane=virtual count=");
    outU32(@intCast(u32, if (g_visual_count < 0) 0 else g_visual_count));
    out("\nIRC tabs=2 active=");
    outU32(activeTab());
    out("\n");
    out("IRC splitter=1 nick_w=");
    if (findWidget(W_NICKS)) |ni| {
        outU32(@intCast(u32, if (g_ui.widgets[ni].w < 0) 0 else g_ui.widgets[ni].w));
    } else {
        out("0");
    }
    out("\n");
    out("IRC scroll top=");
    if (findWidget(W_MSG)) |mi| {
        const st = &g_ui.states[mi];
        const top = if (st.top_index < 0) 0 else st.top_index;
        const max = scrollMaxApp(g_visual_count, g_ui.widgets[mi].h);
        outU32(@intCast(u32, top));
        out(" max=");
        outU32(@intCast(u32, max));
        out(" follow=");
        if (g_scroll_follow) out("1") else out("0");
        out(" at_bottom=");
        if (top >= max) out("1") else out("0");
    } else {
        out("0 max=0 follow=1 at_bottom=1");
    }
    out(" wrap=");
    outU32(@intCast(u32, if (g_wrap_cols < 0) 0 else g_wrap_cols));
    out(" focus=");
    outU32(@intCast(u32, g_ui.focus));
    out(" unmapped=");
    outU32(g_fold.unmapped);
    out("\n");
    out("IRC send_fail=");
    outU32(g_client.send_fail);
    out(" send_ok=");
    if (g_client.send_fail == 0) out("1") else out("0");
    out(" notice=");
    out(g_notice_buf[0..g_notice_len]);
    out("\n");
    {
        var ibuf: [irc.INPUT_MAX]u8 = undefined;
        out("IRC input=");
        out(extractInput(ibuf[0..]));
        out("\n");
    }
    if (g_test_mode) {
        if (g_test_clip_len > 0) {
            out("IRC clipboard=");
            out(g_test_clip[0..g_test_clip_len]);
            out("\n");
        }
    } else if (ui_gfx.clipboardGet(&g_adapter, &g_arena)) |clip| {
        out("IRC clipboard=");
        out(clip);
        out("\n");
    }

    if (g_last_completion_len > 0) {
        out("IRC completion=");
        out(g_last_completion[0..g_last_completion_len]);
        out("\n");
    }
    if (g_last_history_len > 0) {
        out("IRC history=");
        out(g_last_history[0..g_last_history_len]);
        out("\n");
    }
    out("IRC flood allowed=");
    outU32(g_client.flood_allowed);
    out(" denied=");
    outU32(g_client.flood_denied);
    out("\n");
    out("IRC backoff=1000,2000,4000,8000,16000,30000\n");
    out("IRC reconnect=");
    outU32(g_client.reconnect_attempt);
    out("\n");
    if (g_client.reconnect_attempt > 0) {
        out("IRC reconnect attempt=");
        outU32(g_client.reconnect_attempt);
        out(" delay=");
        outU32(g_client.reconnect_delay);
        out("\n");
    }
    out("IRC status=");
    out(g_status_buf[0..g_status_len]);
    out("\n");
}

fn dumpScreen() void {
    if (!g_test_mode) return;
    var buf: [SCREEN_MAX]u8 = undefined;
    const n = std_ui.uiDumpCells(&g_ui, buf[0..]);
    const fd = std.io.fileOpen(SCREEN_PATH, true) orelse return;
    std.io.fileWrite(fd, buf[0..n]);
    std.io.fileClose(fd);
}

// ---------------------------------------------------------------------------
// Widgets and initialization.
// ---------------------------------------------------------------------------

fn buildWidgets() void {
    var widgets: [9]std_ui.Widget = undefined;
    var i: usize = 0;
    while (i < 9) : (i += 1) {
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
    var backend = ui_gfx.backend(&g_adapter);
    if (g_test_mode) {
        g_test_backend = backend;
        g_test_backend.clip_set = testClipSet;
        g_test_backend.clip_get = testClipGet;
        backend = g_test_backend;
    }
    std_ui.uiInit(&g_ui, backend, &g_arena, widgets[0..]);
    g_ui.focus = W_INPUT;
    var k: usize = 0;
    while (k < g_ui.widget_count) : (k += 1) {
        g_ui.states[k].focused = (g_ui.widgets[k].id == W_INPUT);
    }
}

// ---------------------------------------------------------------------------
// Live connection loop.
// ---------------------------------------------------------------------------

fn gridChanged(before_cols: u16, before_rows: u16) void {
    if (g_test_mode) return;
    if (g_ui.cols == before_cols and g_ui.rows == before_rows) return;
    g_settings.cols = g_ui.cols;
    g_settings.rows = g_ui.rows;
    _ = ui_gfx.saveSettings(ui_gfx.SETTINGS_PATH, &g_settings);
}

fn handleRawEvent(raw: *const gfx.Event, now_ms: u32) void {
    const before_cols = g_ui.cols;
    const before_rows = g_ui.rows;
    var ev = ui_replay.mapGfxEvent(raw, now_ms);
    if (raw.kind == .resize) {
        const geom = ui_gfx.fitGrid(g_gfx, raw.cols, raw.rows);
        ev.cols = geom.cols;
        ev.rows = geom.rows;
    }
    g_now_ms = now_ms;
    normalizeEventCode(&ev);
    if (!globalShortcut(&ev)) _ = std_ui.uiHandle(&g_ui, &ev);
    if (raw.kind == .resize) gridChanged(before_cols, before_rows);
}

fn runSession() bool {
    g_src = Src{ .mode = .tls, .io = &g_io, .data = "", .pos = 0, .marker_hit = false };
    const inner = stream.ByteSource{ .ctx = @ptrCast(*void, &g_src), .read_fn = srcRead };
    var ps = PushSource{ .inner = inner, .pending = [_]u8{ 0, 0 }, .pending_len = 0 };
    const bs = stream.ByteSource{ .ctx = @ptrCast(*void, &ps), .read_fn = pushRead };
    var lr = stream.tlsLineReaderInit(bs);
    var scratch: [8192]u8 = undefined;
    var st: LineState = undefined;
    st.have_prefix = false;
    st.prefix_len = 0;
    st.cr_boundary = false;
    st.discarding = false;
    st.overlongs = 0;
    g_connected = true;
    irc.begin(&g_client);
    var last_draw: u32 = time.ticksMs();
    while (true) {
        var raw: gfx.Event = undefined;
        while (gfx.gfxPollEvent(g_gfx, &raw)) {
            if (raw.kind == .close) {
                closeConnection();
                return false;
            }
            handleRawEvent(&raw, time.ticksMs());
        }
        while (true) {
            const line = readIrcLine(&lr, &ps, scratch[0..], &st) catch |e| {
                var k: u32 = 0;
                while (k < st.overlongs) : (k += 1) irc.noteOverflow(&g_client);
                st.overlongs = 0;
                if (e == error.WouldBlock) break;
                closeConnection();
                return true;
            };
            var k: u32 = 0;
            while (k < st.overlongs) : (k += 1) irc.noteOverflow(&g_client);
            st.overlongs = 0;
            irc.handleServerLine(&g_client, line, time.ticksMs());
            if (g_client.disconnected) {
                closeConnection();
                return true;
            }
            updateTabs();
            updateTopic();
            setStatus();
        }
        const now = time.ticksMs();
        if (now - last_draw >= 100) {
            layoutAndDraw(now);
            last_draw = now;
        }
        if (!gfx.gfxWaitEvent(g_gfx, 50)) {
            layoutAndDraw(time.ticksMs());
        }
    }
    return true;
}

fn waitBackoff(total_ms: u32) bool {
    var remaining = total_ms;
    g_reconnect_remaining = remaining;
    setStatus();
    layoutAndDraw(time.ticksMs());
    while (remaining > 0) {
        var raw: gfx.Event = undefined;
        while (gfx.gfxPollEvent(g_gfx, &raw)) {
            if (raw.kind == .close) {
                g_reconnect_remaining = 0;
                closeConnection();
                return false;
            }
            handleRawEvent(&raw, time.ticksMs());
        }
        const step: u32 = if (remaining > 100) 100 else remaining;
        time.sleepMs(step);
        remaining -= step;
        g_reconnect_remaining = remaining;
        setStatus();
        layoutAndDraw(time.ticksMs());
    }
    g_reconnect_remaining = 0;
    return true;
}

fn runLive() void {
    ensureTime();
    var attempt: u32 = 0;
    while (attempt < 6) {
        if (openConnection(g_profile.server[0..g_profile.server_len], g_profile.port)) {
            const ret = runSession();
            closeConnection();
            if (!ret) return;
            attempt = 0;
        }
        attempt += 1;
        g_client.disconnected = true;
        g_client.reconnect_attempt = attempt;
        g_client.reconnect_delay = irc.backoffMs(attempt);
        if (!waitBackoff(irc.backoffMs(attempt))) return;
    }
}

// ---------------------------------------------------------------------------
// Entry point.
// ---------------------------------------------------------------------------

fn loadFile(path: []const u8, outbuf: []u8) usize {
    const fd = std.io.fileOpen(path, false) orelse return 0;
    var n: usize = 0;
    while (n < outbuf.len) {
        const r = std.io.fileRead(fd, outbuf[n..]);
        if (r == 0) break;
        n += r;
    }
    std.io.fileClose(fd);
    return n;
}

fn usage() void {
    out("usage: z98irc [--profile <path>] [--test-events <path>]\n");
    out("       z98irc --set-password <user:password>\n");
    out("       z98irc --forget\n");
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    setCrashPaths();
    std.debug.setTrapHandler(crashHandler);
    cred.installCrashRedaction();
    g_crash_installed = true;

    g_arena = arena_mod.init(g_arena_buf[0..]);
    g_store_arena = arena_mod.init(g_store_arena_buf[0..]);
    g_fold = text_fold.initSession();
    profile.init(&g_profile);
    _ = profile.load(&g_profile, "profile.ini");

    var events_path: []const u8 = "";
    var action: u8 = 0;
    var action_arg: []const u8 = "";
    var i: usize = 1;
    while (i < os.argc()) : (i += 1) {
        const a = os.argv(i);
        if (common_cli.eq(a, "--profile")) {
            i += 1;
            if (i >= os.argc()) {
                usage();
                os.exit(2);
            }
            _ = profile.load(&g_profile, os.argv(i));
        } else if (common_cli.eq(a, "--test-events")) {
            i += 1;
            if (i >= os.argc()) {
                usage();
                os.exit(2);
            }
            events_path = os.argv(i);
            g_test_mode = true;
        } else if (common_cli.eq(a, "--set-password")) {
            i += 1;
            if (i >= os.argc()) {
                usage();
                os.exit(2);
            }
            action = 1;
            action_arg = os.argv(i);
        } else if (common_cli.eq(a, "--forget")) {
            action = 2;
        } else {
            usage();
            os.exit(2);
        }
    }

    if (action == 1) os.exit(savePassword(action_arg));
    if (action == 2) os.exit(forgetPassword());

    irc.init(&g_client, g_profile.nick[0..g_profile.nick_len],
        g_profile.user[0..g_profile.user_len],
        g_profile.realname[0..g_profile.realname_len],
        g_profile.channel[0..g_profile.channel_len]);
    if (g_test_mode) {
        irc.setSend(&g_client, @ptrCast(*void, &g_io), testSend);
    } else {
        irc.setSend(&g_client, @ptrCast(*void, &g_io), tlsSend);
    }
    loadCredential();
    updateTabs();
    updateTopic();
    setStatus();

    if (g_test_mode) {
        g_settings = ui_gfx.defaultSettings();
        g_server_len = loadFile(SERVER_PATH, g_server[0..]);
        g_events_len = loadFile(events_path, g_events[0..]);
        g_gfx = gfx.gfxOpenMemory(100, 40) catch {
            out("z98irc: gfx open failed\n");
            os.exit(3);
        };
        ui_gfx.init(&g_adapter, g_gfx);
        buildWidgets();
        _ = ui_gfx.applySettings(&g_adapter, &g_ui, &g_settings);
        setStatus();
        layoutAndDraw(0);
        testBootstrap();
        layoutAndDraw(0);
        replayEvents();
        layoutAndDraw(1000);
        emitFinal();
        dumpScreen();
        gfx.gfxClose(g_gfx);
        os.exit(0);
    }

    rootca.loadStore(&g_store_arena, &g_store) catch {};
    _ = ui_gfx.loadSettings(ui_gfx.SETTINGS_PATH, &g_settings);
    const geom = ui_gfx.startupGrid(g_settings.cols, g_settings.rows);
    g_settings.cols = @intCast(u16, geom.cols);
    g_settings.rows = @intCast(u16, geom.rows);
    g_gfx = gfx.gfxOpen("z98irc", geom.cols, geom.rows) catch {
        out("z98irc: gfx open failed\n");
        os.exit(3);
    };
    ui_gfx.init(&g_adapter, g_gfx);
    const fit = ui_gfx.startupGeom(g_gfx, g_settings.cols, g_settings.rows);
    g_settings.cols = @intCast(u16, fit.cols);
    g_settings.rows = @intCast(u16, fit.rows);
    _ = gfx.gfxSetClientSize(g_gfx, fit.cols * fit.cw, fit.rows * fit.ch);
    buildWidgets();
    _ = ui_gfx.applySettings(&g_adapter, &g_ui, &g_settings);
    setStatus();
    layoutAndDraw(0);
    runLive();
    gfx.gfxClose(g_gfx);
    os.exit(0);
}
