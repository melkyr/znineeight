
// main.zig — z98gem: native Gemini browser for P5-M4D (design §7.2, Task 16).
//
// Implements the address bar, document pane, and status bar over the shared
// cell-native std_ui/std_gfx adapter. Gemini transport is TLS (std_tls /
// std_tls_io) with TOFU pinning; it is not HTTP. The app calls timeEnsure
// before every connect, reads the response header through
// std_stream.TlsLineReader, and consumes the body bytes after the header CRLF
// until TLS close/EOF. Ui lives in static storage.
//
// Test-only: `--test-events <path>` replays fixed UiEvent records and a
// sibling `response.gmi` script; `server.bin` is the recorded TLS server flight
// for the deterministic test ClientHello. This path is not normal CLI.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const gfx = @import("std_gfx.zig");
const ui_gfx = @import("../common/ui_gfx.zig");
const ui_replay = @import("../common/ui_replay.zig");
const std_ui = @import("std_ui.zig");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const tls = @import("std_tls.zig");
const tls_io = @import("std_tls_io.zig");
const net = @import("std_net.zig");
const rand = @import("std_rand.zig");
const time = @import("std_time.zig");
const time_sync = @import("std_time_sync.zig");
const x509 = @import("std_x509.zig");
const stream = @import("std_stream.zig");
const gemini = @import("std_gemini.zig");
const text_fold = @import("../common/text_fold.zig");
const known = @import("../common/tofu_pins.zig");
const os = @import("std_os.zig");
const parse = @import("std_parse.zig");

const URL_MAX: usize = 1024;
const BODY_MAX: usize = 65536;
const RENDER_MAX: usize = 65536;
const LINES_MAX: usize = 2048;
const RAW_LINES_MAX: usize = 512;
const WRAP_COLS: usize = 80;
const LINKS_MAX: usize = 256;
const HISTORY_MAX: usize = 64;
const BOOKMARK_MAX: usize = 64;
const VISIT_MAX: usize = 6;
const EVENTS_MAX: usize = 65536;
const SERVER_MAX: usize = 262144;
const RESPONSE_MAX: usize = 131072;
const SCREEN_MAX: usize = 8192;
const STATUS_MAX: usize = 512;
const MODAL_MAX: usize = 256;
const ARENA_SIZE: usize = 262144;
const TIME_FLOOR: i64 = 1767225600;
const TIME_SLACK: i64 = 86400;
const TIME_TIMEOUT_MS: u32 = 1500;
const CONNECT_TIMEOUT_MS: u32 = 15000;
const IO_TIMEOUT_MS: u32 = 15000;
const DEFAULT_PORT: u16 = 1965;
const TEST_HOST: []const u8 = "pq.test";
const TEST_SEED: u64 = 0x5A17C0DE;
const REDIRECT_CAP: u8 = 5;
const KNOWN_PATH: []const u8 = "known_hosts.ini";
const RESPONSE_PATH: []const u8 = "response.gmi";
const SERVER_PATH: []const u8 = "server.bin";
const SAVED_PATH: []const u8 = "saved.gmi";
const SCREEN_PATH: []const u8 = "screen.txt";
const TIME_STATE_PATH: []const u8 = "time_state.ini";
const TEST_NOW_PATH: []const u8 = "test_now.ini";

const W_ADDR: u16 = 1;
const W_DOC: u16 = 2;
const W_STATUS: u16 = 3;
const W_MODAL: u16 = 10;
const W_MODAL_LABEL: u16 = 11;
const W_MODAL_OK: u16 = 12;
const W_MODAL_NO: u16 = 13;
const W_MODAL_HOST: u16 = 14;
const W_MODAL_FP: u16 = 15;
const W_MODAL_DATES: u16 = 16;

const PinState = enum(u8) { none, new, pinned, changed };
const ModalKind = enum(u8) { none, new, expired, changed };

const UrlSlot = struct {
    len: u16,
    buf: [URL_MAX]u8,
};

fn slotSlice(s: *const UrlSlot) []const u8 {
    return s.buf[0..s.len];
}

fn slotSet(s: *UrlSlot, text: []const u8) void {
    var n = text.len;
    if (n > URL_MAX) n = URL_MAX;
    var i: usize = 0;
    while (i < n) : (i += 1) s.buf[i] = text[i];
    s.len = @intCast(u16, n);
}

const Line = struct {
    off: u32,
    len: u32,
    kind: gemini.GeminiLineKind,
    link_idx: u16,
};

const Link = struct {
    slot: UrlSlot,
};

const Http = struct {
    code: u16,
    mime_len: u16,
    mime: [1024]u8,
};

const SrcMode = enum(u8) { tls, memory };

const Src = struct {
    mode: SrcMode,
    io: *tls_io.TlsIo,
    data: []const u8,
    pos: usize,
    saw_close: bool,
    // 0 = still open/unknown, 1 = clean EOF, 2 = error/abrupt close.
    end_status: u8,
    force_error: bool,
};

var g_arena_buf: [ARENA_SIZE]u8 = undefined;
var g_arena: arena_mod.Arena = undefined;
var g_ui: std_ui.Ui = undefined;
var g_gfx: *gfx.Gfx = undefined;
var g_adapter: ui_gfx.Adapter = undefined;
var g_settings: ui_gfx.Settings = undefined;
var g_fold: text_fold.Session = undefined;
var g_known: known.Store = undefined;
var g_empty_store: x509.TrustStore = undefined;
var g_tls_session: tls.TlsSession = undefined;
var g_tls_rng: rand.Xoshiro256 = undefined;
var g_io: tls_io.TlsIo = undefined;
var g_src: Src = undefined;
var g_sock: net.Socket = -1;
var g_connected: bool = false;
var g_net_inited: bool = false;
var g_server: [SERVER_MAX]u8 = undefined;
var g_server_len: usize = 0;
var g_response: [RESPONSE_MAX]u8 = undefined;
var g_response_len: usize = 0;
var g_events: [EVENTS_MAX]u8 = undefined;
var g_events_len: usize = 0;

var g_addr_buf: [URL_MAX]u8 = undefined;
var g_status_buf: [STATUS_MAX]u8 = undefined;
var g_status_len: usize = 0;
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
var g_page_title_buf: [128]u8 = undefined;
var g_page_title_len: usize = 0;
var g_notice_buf: [64]u8 = undefined;
var g_notice_len: usize = 0;
var g_fetch_count: usize = 0;
var g_url: UrlSlot = undefined;
var g_body: [BODY_MAX]u8 = undefined;
var g_body_len: usize = 0;
var g_render: [RENDER_MAX]u8 = undefined;
var g_render_len: usize = 0;
var g_lines: [LINES_MAX]Line = undefined;
var g_line_count: usize = 0;
var g_links: [LINKS_MAX]Link = undefined;
var g_link_count: usize = 0;
var g_history: [HISTORY_MAX]UrlSlot = undefined;
var g_hist_count: usize = 0;
var g_hist_index: usize = 0;
var g_bookmarks: [BOOKMARK_MAX]UrlSlot = undefined;
var g_bookmark_count: usize = 0;
var g_visit: [VISIT_MAX]UrlSlot = undefined;
var g_visit_count: usize = 0;

var g_code: u16 = 0;
var g_http: Http = undefined;
var g_pin: PinState = .none;
var g_modal: ModalKind = .none;
var g_error: []const u8 = "none";
var g_hops: u8 = 0;
var g_truncated: bool = false;
var g_expired: bool = false;
var g_expiry_bypass: bool = false;
var g_saved: usize = 0;
var g_now: i64 = 0;
var g_test_mode: bool = false;
var g_pending_url: UrlSlot = undefined;
var g_pending_hop: u8 = 0;
var g_pending_sha: [32]u8 = undefined;
var g_pending_na: i64 = 0;
var g_event_no: usize = 0;

var g_items = std_ui.ItemSource{
    .ctx = @ptrCast(*void, &g_url),
    .count = itemCount,
    .render = itemRender,
};

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn startsWith(s: []const u8, prefix: []const u8) bool {
    return std.str.startsWith(s, prefix);
}

fn copyInto(dst: []u8, src: []const u8) usize {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

fn out(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn outU32(v: u32) void {
    std.fmt.printU32(v);
}

fn outI64(v: i64) void {
    std.fmt.printI64(v);
}

fn pinName() []const u8 {
    if (g_pin == .new) return "new";
    if (g_pin == .pinned) return "pinned";
    if (g_pin == .changed) return "CHANGED";
    return "none";
}

fn modalName() []const u8 {
    if (g_modal == .new) return "new";
    if (g_modal == .expired) return "expired";
    if (g_modal == .changed) return "changed";
    return "none";
}

fn themeName(t: gfx.Theme) []const u8 {
    if (t == .white) return "white";
    if (t == .dark) return "dark";
    return "solarized";
}

fn setNotice(text: []const u8) void {
    g_notice_len = copyInto(g_notice_buf[0..], text);
}

fn noticeText() []const u8 {
    if (g_notice_len == 0) return "-";
    return g_notice_buf[0..g_notice_len];
}

fn titleText() []const u8 {
    if (g_title_len == 0) return "-";
    return g_title_buf[0..g_title_len];
}

fn hexByte(c: u8) u8 {
    if (c < 10) return c + '0';
    return c - 10 + 'a';
}

fn setModalField(id: u16, buf: []u8, out_len: *usize, text: []const u8) void {
    out_len.* = copyInto(buf, text);
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id == id) g_ui.widgets[i].text = buf[0..out_len.*];
    }
}

fn buildWindowTitle(url: []const u8) void {
    var p: usize = 0;
    p += copyInto(g_title_buf[p..], "z98gem - ");
    if (g_page_title_len > 0) {
        p += copyInto(g_title_buf[p..], g_page_title_buf[0..g_page_title_len]);
    } else if (parseGeminiUrl(url)) |hp| {
        p += copyInto(g_title_buf[p..], hp.host);
    } else {
        p += copyInto(g_title_buf[p..], url);
    }
    g_title_len = p;
    _ = g_ui.backend.title(g_ui.backend.ctx, g_title_buf[0..g_title_len]);
}

fn kindName(k: gemini.GeminiLineKind) []const u8 {
    if (k == .link) return "link";
    if (k == .preformat) return "preformat";
    if (k == .heading) return "heading";
    if (k == .list) return "list";
    if (k == .quote) return "quote";
    return "text";
}

fn resetResult() void {
    g_code = 0;
    g_http.code = 0;
    g_http.mime_len = 0;
    g_pin = .none;
    g_error = "none";
    g_hops = 0;
    g_truncated = false;
    g_body_len = 0;
    g_render_len = 0;
    g_line_count = 0;
    g_link_count = 0;
}

// ---------------------------------------------------------------------------
// URL handling
// ---------------------------------------------------------------------------

const HostPort = struct {
    host: []const u8,
    port: u16,
};

fn parseGeminiUrl(url: []const u8) ?HostPort {
    if (!startsWith(url, "gemini://")) return null;
    const start: usize = 9;
    var end = start;
    while (end < url.len and url[end] != '/' and url[end] != '?' and url[end] != '#') : (end += 1) {}
    if (end == start) return null;
    const auth = url[start..end];
    var colon: usize = auth.len;
    var i: usize = 0;
    while (i < auth.len) : (i += 1) {
        if (auth[i] == ':') {
            colon = i;
            break;
        }
    }
    const host = auth[0..colon];
    if (host.len == 0) return null;
    var port: u16 = DEFAULT_PORT;
    if (colon < auth.len) {
        const ps = auth[colon + 1 ..];
        const p = parse.parseUint(ps) orelse return null;
        if (p == 0 or p > 65535) return null;
        port = @intCast(u16, p);
    }
    return HostPort{ .host = host, .port = port };
}

fn setAddress(text: []const u8) void {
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

fn setStatus() void {
    var p: usize = 0;
    const prefix = "code=";
    p += copyInto(g_status_buf[p..], prefix);
    var tmp: [8]u8 = undefined;
    const cs = parse.utoa(tmp[0..], g_code);
    p += copyInto(g_status_buf[p..], cs);
    p += copyInto(g_status_buf[p..], " mime=");
    p += copyInto(g_status_buf[p..], g_http.mime[0..g_http.mime_len]);
    p += copyInto(g_status_buf[p..], " bytes=");
    const bs = parse.utoa(tmp[0..], @intCast(u32, g_body_len));
    p += copyInto(g_status_buf[p..], bs);
    p += copyInto(g_status_buf[p..], " pin=");
    p += copyInto(g_status_buf[p..], pinName());
    p += copyInto(g_status_buf[p..], " links=");
    const ls = parse.utoa(tmp[0..], @intCast(u32, g_link_count));
    p += copyInto(g_status_buf[p..], ls);
    p += copyInto(g_status_buf[p..], " bookmarks=");
    const bks = parse.utoa(tmp[0..], @intCast(u32, g_bookmark_count));
    p += copyInto(g_status_buf[p..], bks);
    if (g_notice_len > 0) {
        p += copyInto(g_status_buf[p..], " | ");
        p += copyInto(g_status_buf[p..], g_notice_buf[0..g_notice_len]);
    }
    if (g_truncated) p += copyInto(g_status_buf[p..], " truncated");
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

fn setFocus(id: u16) void {
    g_ui.focus = id;
    var i: usize = 0;
    while (i < std_ui.MAX_WIDGETS) : (i += 1) g_ui.states[i].focused = false;
    i = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id == id and (g_ui.widgets[i].flags & 1) != 0) {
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

fn openTofuModal(kind: ModalKind, host: []const u8, port: u16, sha: []const u8,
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

fn closeModal() void {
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
    if (g_ui.modal_count == 0) return;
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

fn layoutAndDraw(now_ms: u32) void {
    std_ui.uiLayout(&g_ui);
    placeModal();
    _ = ui_gfx.drawFrame(&g_adapter, &g_ui, now_ms);
}

// ---------------------------------------------------------------------------
// History, bookmarks, links
// ---------------------------------------------------------------------------

fn historyPush(url: []const u8) void {
    if (g_hist_count > 0 and g_hist_index + 1 < g_hist_count) g_hist_count = g_hist_index + 1;
    if (g_hist_count < HISTORY_MAX) {
        slotSet(&g_history[g_hist_count], url);
        g_hist_count += 1;
        g_hist_index = g_hist_count - 1;
    } else {
        var i: usize = 1;
        while (i < HISTORY_MAX) : (i += 1) g_history[i - 1] = g_history[i];
        slotSet(&g_history[HISTORY_MAX - 1], url);
        g_hist_index = HISTORY_MAX - 1;
    }
}

fn historySetCurrent(url: []const u8) void {
    if (g_hist_count == 0) {
        historyPush(url);
        return;
    }
    slotSet(&g_history[g_hist_index], url);
}

fn addBookmark(url: []const u8) u8 {
    var i: usize = 0;
    while (i < g_bookmark_count) : (i += 1) {
        if (eq(slotSlice(&g_bookmarks[i]), url)) return 1;
    }
    if (g_bookmark_count < BOOKMARK_MAX) {
        slotSet(&g_bookmarks[g_bookmark_count], url);
        g_bookmark_count += 1;
        return 0;
    }
    return 2;
}

fn visitReset() void {
    g_visit_count = 0;
}

fn visitContains(url: []const u8) bool {
    var i: usize = 0;
    while (i < g_visit_count) : (i += 1) {
        if (eq(slotSlice(&g_visit[i]), url)) return true;
    }
    return false;
}

fn visitAdd(url: []const u8) void {
    if (g_visit_count < VISIT_MAX) {
        slotSet(&g_visit[g_visit_count], url);
        g_visit_count += 1;
    }
}

// ---------------------------------------------------------------------------
// Transport
// ---------------------------------------------------------------------------

fn ensureTime() void {
    var buf: [2048]u8 = undefined;
    var ar = arena_mod.init(buf[0..]);
    var servers: [2][]const u8 = undefined;
    servers[0] = "pool.ntp.org";
    servers[1] = "time.windows.com";
    const cfg = time_sync.TimeSyncConfig{
        .floor_unix = TIME_FLOOR,
        .regress_slack_sec = TIME_SLACK,
        .state_path = TIME_STATE_PATH,
        .servers = servers[0..],
        .timeout_ms = TIME_TIMEOUT_MS,
        .allow_approximate = false,
    };
    _ = time_sync.timeEnsure(&ar, cfg) catch {};
    g_now = time.wallClockUnix();
    if (g_now <= 0) g_now = TIME_FLOOR;
    if (g_test_mode) {
        var nbuf: [64]u8 = undefined;
        const n = loadFile(TEST_NOW_PATH, nbuf[0..]);
        var lo: usize = 0;
        var hi = n;
        while (lo < hi and (nbuf[lo] == ' ' or nbuf[lo] == '\t' or nbuf[lo] == '\r' or nbuf[lo] == '\n')) : (lo += 1) {}
        while (hi > lo and (nbuf[hi - 1] == ' ' or nbuf[hi - 1] == '\t' or nbuf[hi - 1] == '\r' or nbuf[hi - 1] == '\n')) : (hi -= 1) {}
        if (hi > lo) {
            if (parse.parseInt64(nbuf[lo..hi])) |v| g_now = v;
        }
    }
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

fn initTls(host: []const u8, seed: u64) void {
    g_tls_rng = rand.xoshiroInit(seed);
    var cfg = tls.TlsConfig{
        .hostname = host,
        .store = &g_empty_store,
        .rng = &g_tls_rng,
        .now_unix = g_now,
        .min_version = tls.TLS_VERSION_12,
        .max_version = tls.TLS_VERSION_13,
        .trust_mode = .tofu,
        .alpn_h2 = false,
        .prefer_chacha20 = false,
        .offer_aes256 = false,
        .offer_pq = false,
    };
    tls.tlsInit(&g_tls_session, &cfg);
}

fn replayHandshake(raw: []const u8) bool {
    var outbuf: [tls.TLS_MAX_WIRE_RECORD + 64]u8 = undefined;
    const first = tls.tlsStep(&g_tls_session, "", outbuf[0..]) catch return false;
    switch (first) {
        .send => {},
        else => return false,
    }
    var pos: usize = 0;
    var established = false;
    var guard: usize = 0;
    var total: usize = 0;
    while ((pos < raw.len or !established) and guard < 100000) {
        guard += 1;
        var input: []const u8 = "";
        if (pos < raw.len) {
            var take = raw.len - pos;
            if (take > 4096) take = 4096;
            input = raw[pos .. pos + take];
            pos += take;
        }
        const act = tls.tlsStep(&g_tls_session, input, outbuf[0..]) catch return false;
        switch (act) {
            .established => established = true,
            .closed => {
                if (!established) return false;
            },
            else => {},
        }
        while (total < g_response.len) {
            const n = tls.tlsRead(&g_tls_session, g_response[total..]) catch 0;
            if (n == 0) break;
            total += n;
        }
        if (established and pos >= raw.len) break;
    }
    g_response_len = total;
    return established;
}

fn openConnection(host: []const u8, port: u16) bool {
    if (!ensureNet()) return false;
    if (g_test_mode) {
        initTls(TEST_HOST, TEST_SEED);
        if (g_server_len == 0) return false;
        if (!replayHandshake(g_server[0..g_server_len])) return false;
        g_connected = true;
        return true;
    }

    var store_buf: [1]u8 = undefined;
    _ = store_buf;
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
    if (!g_test_mode) tls_io.tlsIoCloseForce(&g_io);
    g_connected = false;
}

fn srcRead(ctx: *void, buf: []u8) i32 {
    const s: *Src = @ptrCast(*Src, ctx);
    if (s.mode == .memory) {
        if (s.pos >= s.data.len) {
            s.saw_close = true;
            s.end_status = if (s.force_error) 2 else 1;
            return -1;
        }
        var n = s.data.len - s.pos;
        if (n > buf.len) n = buf.len;
        var i: usize = 0;
        while (i < n) : (i += 1) buf[i] = s.data[s.pos + i];
        s.pos += n;
        return @intCast(i32, n);
    }
    while (true) {
        const n = tls_io.tlsIoReadPump(s.io, buf) catch |e| {
            if (e == error.WouldBlock) {
                if (!waitIo(s.io, IO_TIMEOUT_MS)) {
                    s.saw_close = true;
                    s.end_status = 2;
                    return -1;
                }
                continue;
            }
            s.saw_close = true;
            s.end_status = 2;
            return -1;
        };
        if (n == 0) {
            s.saw_close = true;
            s.end_status = 1;
            return -1;
        }
        return @intCast(i32, n);
    }
}

fn responseSection(url: []const u8) []const u8 {
    const data = g_response[0..g_response_len];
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
        var name = line[3..];
        var a: usize = 0;
        while (a < name.len and (name[a] == ' ' or name[a] == '\t')) : (a += 1) {}
        name = name[a..];
        var b: usize = name.len;
        while (b > 0 and (name[b - 1] == ' ' or name[b - 1] == '\t')) : (b -= 1) {}
        name = name[0..b];
        const body_start = p;
        var q = p;
        while (q < data.len) {
            const l2 = q;
            while (q < data.len and data[q] != '\n') : (q += 1) {}
            if (q < data.len) q += 1;
            if (startsWith(data[l2..q], "== ")) break;
        }
        const body_end = q;
        if (eq(name, url) or eq(name, "*")) return data[body_start..body_end];
    }
    return data[0..0];
}

fn readResponse(url: []const u8) bool {
    g_body_len = 0;
    g_truncated = false;
    g_http.mime_len = 0;

    if (g_test_mode) {
        var data = responseSection(url);
        var force_error = false;
        const marker = "!source-error\n";
        if (data.len >= marker.len and eq(data[0..marker.len], marker)) {
            data = data[marker.len..];
            force_error = true;
        }
        g_src = Src{
            .mode = .memory,
            .io = &g_io,
            .data = data,
            .pos = 0,
            .saw_close = false,
            .end_status = 0,
            .force_error = force_error,
        };
    } else {
        g_src = Src{
            .mode = .tls,
            .io = &g_io,
            .data = "",
            .pos = 0,
            .saw_close = false,
            .end_status = 0,
            .force_error = false,
        };
    }
    const bs = stream.ByteSource{ .ctx = @ptrCast(*void, &g_src), .read_fn = srcRead };
    var lr = stream.tlsLineReaderInit(bs);
    var scratch: [8192]u8 = undefined;
    const line = stream.tlsLineReaderRead(&lr, scratch[0..]) catch {
        g_error = "header-truncated";
        g_truncated = true;
        return false;
    };

    if (g_src.saw_close) {
        g_error = "header-truncated";
        g_truncated = true;
        return false;
    }

    var hdr: [1100]u8 = undefined;
    if (line.len + 2 > hdr.len) {
        g_error = "header-too-long";
        g_truncated = true;
        return false;
    }
    var i: usize = 0;
    while (i < line.len) : (i += 1) hdr[i] = line[i];
    hdr[line.len] = '\r';
    hdr[line.len + 1] = '\n';
    var meta: [1024]u8 = undefined;
    var consumed: usize = 0;
    const code = gemini.geminiHeader(hdr[0 .. line.len + 2], meta[0..], &consumed) orelse {
        g_error = "bad-header";
        g_truncated = true;
        return false;
    };
    g_code = code;
    const mlen = consumed - 5;
    g_http.code = code;
    g_http.mime_len = @intCast(u16, mlen);
    i = 0;
    while (i < mlen) : (i += 1) g_http.mime[i] = meta[i];
    if (mlen == 0 and code >= 20 and code <= 29) {
        g_http.mime_len = 11;
        _ = copyInto(g_http.mime[0..], "text/gemini");
    }

    // Any bytes already buffered past the header line are body bytes.
    if (lr.len > 0) {
        const from = lr.buf.len - lr.len;
        const n = copyInto(g_body[0..], lr.buf[from..]);
        g_body_len = n;
    }
    var overflow = false;
    while (true) {
        if (g_body_len < BODY_MAX) {
            const r = bs.read_fn(bs.ctx, g_body[g_body_len..]);
            if (r < 0) break;
            if (r == 0) continue;
            g_body_len += @intCast(usize, r);
        } else {
            var discard: [4096]u8 = undefined;
            const r = bs.read_fn(bs.ctx, discard[0..]);
            if (r < 0) break;
            if (r == 0) continue;
            overflow = true;
        }
    }
    g_truncated = overflow or g_src.end_status == 2;
    if (overflow) g_error = "body-too-large";
    return true;
}

// ---------------------------------------------------------------------------
// Rendering
// ---------------------------------------------------------------------------

fn renderAppendRaw(text: []const u8) bool {
    if (g_render_len + text.len > g_render.len) return false;
    var i: usize = 0;
    while (i < text.len) : (i += 1) g_render[g_render_len + i] = text[i];
    g_render_len += text.len;
    return true;
}

fn addLine(kind: gemini.GeminiLineKind, off: usize, len: usize, link_idx: u16) bool {
    if (g_line_count >= LINES_MAX) return false;
    g_lines[g_line_count] = Line{
        .off = @intCast(u32, off),
        .len = @intCast(u32, len),
        .kind = kind,
        .link_idx = link_idx,
    };
    g_line_count += 1;
    return true;
}

fn linesPrefixEnd(src: []const u8, max_lines: usize) usize {
    var seen: usize = 0;
    var i: usize = 0;
    while (i < src.len) : (i += 1) {
        if (src[i] == '\n') {
            seen += 1;
            if (seen >= max_lines) return i + 1;
        }
    }
    return src.len;
}

fn renderBody(url: []const u8) void {
    g_render_len = 0;
    g_line_count = 0;
    g_link_count = 0;
    g_page_title_len = 0;
    var raw_lines: [RAW_LINES_MAX]gemini.GeminiLine = undefined;
    var n: usize = 0;
    var line_limit = false;
    if (g_http.mime_len >= 11 and eq(g_http.mime[0..11], "text/gemini")) {
        if (gemini.geminiLines(g_body[0..g_body_len], raw_lines[0..])) |count| {
            n = count;
        } else {
            const end = linesPrefixEnd(g_body[0..g_body_len], RAW_LINES_MAX);
            n = gemini.geminiLines(g_body[0..end], raw_lines[0..]) orelse 0;
            line_limit = true;
        }
    }
    var overflow = false;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const gl = raw_lines[i];
        const off = g_render_len;
        var link_idx: u16 = 0xFFFF;
        var prefix: [16]u8 = undefined;
        var plen: usize = 0;
        if (gl.kind == .link) {
            link_idx = @intCast(u16, g_link_count);
            if (g_link_count < LINKS_MAX) {
                var resolved: [URL_MAX]u8 = undefined;
                var target: []const u8 = gl.link;
                if (gemini.geminiResolveUri(url, gl.link, resolved[0..])) |r| {
                    target = r;
                }
                slotSet(&g_links[g_link_count].slot, target);
                g_link_count += 1;
            }
            var numbuf: [8]u8 = undefined;
            const ns = parse.utoa(numbuf[0..], @intCast(u32, g_link_count));
            plen += copyInto(prefix[plen..], "[");
            plen += copyInto(prefix[plen..], ns);
            plen += copyInto(prefix[plen..], "] ");
        } else if (gl.kind == .heading) {
            plen += copyInto(prefix[plen..], "# ");
        } else if (gl.kind == .list) {
            plen += copyInto(prefix[plen..], "* ");
        } else if (gl.kind == .quote) {
            plen += copyInto(prefix[plen..], "> ");
        } else if (gl.kind == .preformat) {
            plen += copyInto(prefix[plen..], "| ");
        }
        if (!renderAppendRaw(prefix[0..plen])) {
            overflow = true;
            break;
        }
        const folded = text_fold.displayFold(gl.text, g_render[g_render_len..], &g_fold);
        if (folded) |f| {
            g_render_len += f.len;
            if (gl.kind == .heading and g_page_title_len == 0 and f.len > 0) {
                g_page_title_len = copyInto(g_page_title_buf[0..], f);
            }
        } else {
            overflow = true;
            break;
        }
        var seg = off;
        var remaining = g_render_len - off;
        if (remaining == 0) {
            if (!addLine(gl.kind, off, 0, link_idx)) {
                overflow = true;
                break;
            }
        } else {
            while (remaining > 0) {
                const take = if (remaining > WRAP_COLS) WRAP_COLS else remaining;
                if (!addLine(gl.kind, seg, take, link_idx)) {
                    overflow = true;
                    break;
                }
                seg += take;
                remaining -= take;
            }
            if (overflow) break;
        }
    }
    if (overflow or line_limit) {
        g_truncated = true;
        g_error = "render-overflow";
    }
}
fn itemCount(ctx: *void) u32 {
    _ = ctx;
    return @intCast(u32, g_line_count);
}

fn tokenFor(k: gemini.GeminiLineKind) u8 {
    if (k == .heading) return @intCast(u8, @enumToInt(std_ui.ThemeToken.accent2));
    if (k == .link) return @intCast(u8, @enumToInt(std_ui.ThemeToken.link));
    if (k == .quote) return @intCast(u8, @enumToInt(std_ui.ThemeToken.muted));
    if (k == .preformat) return @intCast(u8, @enumToInt(std_ui.ThemeToken.alt));
    if (k == .list) return @intCast(u8, @enumToInt(std_ui.ThemeToken.accent3));
    return @intCast(u8, @enumToInt(std_ui.ThemeToken.text));
}

fn itemRender(ctx: *void, index: u32, cells: []std_ui.Cell) u32 {
    _ = ctx;
    var j: usize = 0;
    while (j < cells.len) : (j += 1) {
        cells[j] = std_ui.Cell{
            .ch = ' ',
            .fg = @intCast(u8, @enumToInt(std_ui.ThemeToken.text)),
            .bg = @intCast(u8, @enumToInt(std_ui.ThemeToken.panel)),
            .attr = 0,
        };
    }
    if (index >= g_line_count) return @intCast(u32, cells.len);
    const ln = &g_lines[index];
    const fg = tokenFor(ln.kind);
    const bg: u8 = @intCast(u8, @enumToInt(std_ui.ThemeToken.panel));
    var i: usize = 0;
    const base: usize = @intCast(usize, ln.off);
    const limit: usize = @intCast(usize, ln.len);
    while (i < limit and i < cells.len) : (i += 1) {
        cells[i].ch = g_render[base + i];
        cells[i].fg = fg;
        cells[i].bg = bg;
    }
    return @intCast(u32, cells.len);
}

fn finishResponse(url: []const u8) void {
    renderBody(url);
    buildWindowTitle(url);
    if (!g_truncated) g_error = "none";
    setStatus();
    historySetCurrent(url);
    slotSet(&g_url, url);
    setAddress(url);
    closeModal();
    setFocus(W_DOC);
    emitHop();
    emitLines();
    g_saved = 0;
}

// ---------------------------------------------------------------------------
// Fetch (TLS + TOFU)
// ---------------------------------------------------------------------------

fn acceptPending() void {
    if (g_modal != .new and g_modal != .expired) return;
    const hp = parseGeminiUrl(slotSlice(&g_pending_url)) orelse
        HostPort{ .host = TEST_HOST, .port = DEFAULT_PORT };
    if (g_modal == .new) {
        _ = known.add(&g_known, hp.host, hp.port, g_pending_sha[0..], g_now, g_pending_na);
        _ = known.save(&g_known, KNOWN_PATH, "# z98gem known_hosts v1\n");
    } else if (g_modal == .expired) {
        if (known.find(&g_known, hp.host, hp.port)) |idx| {
            g_known.entries[idx].not_after = g_pending_na;
            _ = known.save(&g_known, KNOWN_PATH, "# z98gem known_hosts v1\n");
        }
        g_expired = true;
        g_expiry_bypass = true;
    }
    closeModal();
    const url = slotSlice(&g_pending_url);
    var urlbuf: [URL_MAX]u8 = undefined;
    const n = copyInto(urlbuf[0..], url);
    fetch(urlbuf[0..n], g_pending_hop);
}

fn cancelPending() void {
    closeModal();
    g_error = "cancelled";
    setStatus();
}

fn handleRedirect(url: []const u8, status: u16, meta: []const u8) void {
    var next: [URL_MAX]u8 = undefined;
    const target = gemini.geminiRedirect(status, meta, url, next[0..]) orelse {
        g_error = "bad-redirect";
        return;
    };
    if (g_hops >= REDIRECT_CAP) {
        g_error = "redirect-cap";
        return;
    }
    if (visitContains(target)) {
        g_error = "redirect-loop";
        return;
    }
    visitAdd(target);
    historySetCurrent(target);
    slotSet(&g_url, target);
    setAddress(target);
    var urlbuf: [URL_MAX]u8 = undefined;
    const n = copyInto(urlbuf[0..], target);
    fetch(urlbuf[0..n], g_hops + 1);
}

fn fetch(url: []const u8, hop: u8) void {
    resetResult();
    g_fetch_count += 1;
    const expiry_bypass = g_expiry_bypass;
    g_expiry_bypass = false;
    g_hops = hop;
    if (g_modal != .none) return;
    if (hop == 0) {
        g_notice_len = 0;
        visitReset();
        visitAdd(url);
        slotSet(&g_url, url);
        setAddress(url);
    }
    ensureTime();
    const hp = parseGeminiUrl(url) orelse {
        g_error = "bad-url";
        setStatus();
        return;
    };
    if (!openConnection(hp.host, hp.port)) {
        g_error = "connect";
        closeConnection();
        setStatus();
        return;
    }

    var fp: [32]u8 = undefined;
    if (!tls.tlsPeerFingerprintSha256(&g_tls_session, &fp)) {
        g_error = "no-fingerprint";
        closeConnection();
        setStatus();
        return;
    }
    const cert_na = tls.tlsPeerNotAfter(&g_tls_session);
    const idx = known.find(&g_known, hp.host, hp.port);
    var ki: usize = 0;
    if (idx) |v| {
        ki = v;
    } else {
        g_pin = .new;
        slotSet(&g_pending_url, url);
        g_pending_hop = hop;
        g_pending_sha = fp;
        g_pending_na = cert_na;
        closeConnection();
        openTofuModal(.new, hp.host, hp.port, fp[0..], g_now, cert_na, true, "New TLS certificate. Accept and pin this host?");
        setStatus();
        return;
    }
    const k = &g_known.entries[ki];
    const same_sha = known.shaEquals(k, fp[0..]);

    if (!same_sha) {
        g_pin = .changed;
        g_error = "pin-changed";
        closeConnection();
        openTofuModal(.changed, hp.host, hp.port, fp[0..], k.first_seen, k.not_after, false, "CHANGED certificate: hard block. Pin not updated.");
        setStatus();
        return;
    }
    g_pin = .pinned;
    var expired = false;
    if (k.not_after != 0 and g_now > k.not_after) expired = true;
    if (cert_na != 0 and g_now > cert_na) expired = true;
    if (expired) {
        if (expiry_bypass) {
            g_expired = true;
        } else {
            slotSet(&g_pending_url, url);
            g_pending_hop = hop;
            g_pending_sha = fp;
            g_pending_na = cert_na;
            closeConnection();
            openTofuModal(.expired, hp.host, hp.port, fp[0..], k.first_seen, if (k.not_after != 0) k.not_after else cert_na, true, "Certificate expired. Continue explicitly?");
            setStatus();
            return;
        }
    }

    const ok = readResponse(url);
    closeConnection();
    if (!ok) {
        setStatus();
        return;
    }
    emitHop();
    if (g_code >= 30 and g_code <= 39) {
        handleRedirect(url, g_code, g_http.mime[0..g_http.mime_len]);
        setStatus();
        return;
    }
    finishResponse(url);
}

fn navigate(url: []const u8, push: bool) void {
    var urlbuf: [URL_MAX]u8 = undefined;
    const n = copyInto(urlbuf[0..], url);
    const u = urlbuf[0..n];
    if (push) {
        historyPush(u);
    } else {
        historySetCurrent(u);
    }
    slotSet(&g_url, u);
    setAddress(u);
    fetch(u, 0);
}

fn goBack() void {
    if (g_hist_index == 0) return;
    g_hist_index -= 1;
    navigate(slotSlice(&g_history[g_hist_index]), false);
}

fn goForward() void {
    if (g_hist_index + 1 >= g_hist_count) return;
    g_hist_index += 1;
    navigate(slotSlice(&g_history[g_hist_index]), false);
}

fn openLink(index: usize) void {
    if (index >= g_link_count) return;
    navigate(slotSlice(&g_links[index].slot), true);
}

fn saveBody() bool {
    const fd = std.io.fileOpen(SAVED_PATH, true) orelse return false;
    std.io.fileWrite(fd, g_body[0..g_body_len]);
    std.io.fileClose(fd);
    g_saved = g_body_len;
    return true;
}

// ---------------------------------------------------------------------------
// Widget callbacks
// ---------------------------------------------------------------------------

fn onAddress(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    if (ev.kind == .key and ev.code == std_ui.KEY_ENTER) {
        var buf: [URL_MAX]u8 = undefined;
        const u = extractAddress(buf[0..]);
        if (u.len > 0) navigate(u, true);
        return true;
    }
    return false;
}

fn openSelectedLink(row: i32) bool {
    if (row < 0 or row >= @intCast(i32, g_line_count)) return false;
    const li = g_lines[@intCast(usize, row)].link_idx;
    if (li == 0xFFFF) return false;
    openLink(@intCast(usize, li));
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
    acceptPending();
    return true;
}

fn onModalNo(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    cancelPending();
    return true;
}

// ---------------------------------------------------------------------------
// Output (test-only)
// ---------------------------------------------------------------------------

fn emitHop() void {
    if (!g_test_mode) return;
    out("GEM_HOP code=");
    outU32(g_code);
    out(" meta=");
    out(g_http.mime[0..g_http.mime_len]);
    out(" url=");
    out(slotSlice(&g_url));
    out("\n");
}

fn emitLines() void {
    if (!g_test_mode) return;
    var i: usize = 0;
    while (i < g_line_count) : (i += 1) {
        const ln = &g_lines[i];
        out("GEM_LINE ");
        outU32(@intCast(u32, i));
        out(" ");
        out(kindName(ln.kind));
        out(" ");
        const off: usize = @intCast(usize, ln.off);
        const len: usize = @intCast(usize, ln.len);
        out(g_render[off .. off + len]);
        out("\n");
    }
}

fn emitDocState() void {
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id != W_DOC) continue;
        out(" sel=");
        outU32(@intCast(u32, g_ui.states[i].sel_index));
        out(" top=");
        outU32(@intCast(u32, g_ui.states[i].top_index));
        return;
    }
    out(" sel=0 top=0");
}

fn emitStep(n: usize) void {
    if (!g_test_mode) return;
    out("GEM_STEP n=");
    outU32(@intCast(u32, n));
    out(" code=");
    outU32(g_code);
    out(" url=");
    out(slotSlice(&g_url));
    out(" pin=");
    out(pinName());
    out(" links=");
    outU32(@intCast(u32, g_link_count));
    out(" hist=");
    outU32(@intCast(u32, g_hist_count));
    out("/");
    outU32(@intCast(u32, g_hist_index));
    out(" bookmarks=");
    outU32(@intCast(u32, g_bookmark_count));
    out(" saved=");
    outU32(@intCast(u32, g_saved));
    out(" modal=");
    out(modalName());
    out(" error=");
    out(g_error);
    out(" hops=");
    outU32(@intCast(u32, g_hops));
    out(" truncated=");
    if (g_truncated) out("1") else out("0");
    out(" theme=");
    out(themeName(ui_gfx.getTheme(&g_adapter)));
    emitDocState();
    out(" notice=");
    out(noticeText());
    out(" title=");
    out(titleText());
    out("\n");
}

fn emitFinal() void {
    emitStep(g_event_no);
    out("GEM code=");
    outU32(g_code);
    out("\nGEM mime=");
    out(g_http.mime[0..g_http.mime_len]);
    out("\nGEM bytes=");
    outU32(@intCast(u32, g_body_len));
    out("\nGEM pin=");
    out(pinName());
    out("\nGEM links=");
    outU32(@intCast(u32, g_link_count));
    out("\nGEM lines=");
    outU32(@intCast(u32, g_line_count));
    out("\nGEM modal=");
    out(modalName());
    out("\nGEM url=");
    out(slotSlice(&g_url));
    out("\nGEM history=");
    outU32(@intCast(u32, g_hist_count));
    out("/");
    outU32(@intCast(u32, g_hist_index));
    out("\nGEM bookmarks=");
    outU32(@intCast(u32, g_bookmark_count));
    out("\nGEM saved=");
    outU32(@intCast(u32, g_saved));
    out("\nGEM known=");
    outU32(@intCast(u32, g_known.count));
    out("\nGEM hops=");
    outU32(@intCast(u32, g_hops));
    out("\nGEM error=");
    out(g_error);
    out("\nGEM truncated=");
    if (g_truncated) out("1") else out("0");
    out("\nGEM expired=");
    if (g_expired) out("continued") else out("none");
    out("\nGEM title=");
    out(titleText());
    out("\nGEM notice=");
    out(noticeText());
    out("\nGEM theme=");
    out(themeName(ui_gfx.getTheme(&g_adapter)));
    out("\nGEM fetch=");
    outU32(@intCast(u32, g_fetch_count));
    out("\nGEM modal_host=");
    out(g_modal_host_buf[0..g_modal_host_len]);
    out("\nGEM modal_fp=");
    out(g_modal_fp_buf[0..g_modal_fp_len]);
    out("\nGEM modal_dates=");
    out(g_modal_dates_buf[0..g_modal_dates_len]);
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
// Input replay
// ---------------------------------------------------------------------------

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

fn normalizeEventCode(ev: *std_ui.UiEvent) void {
    ui_replay.normalizeEventCode(ev);
}

fn globalShortcut(ev: *const std_ui.UiEvent) bool {
    if (ev.kind != .key) return false;
    const ctrl = (ev.mods & std_ui.MOD_CTRL) != 0;
    const alt = (ev.mods & std_ui.MOD_ALT) != 0;
    if (ctrl and ev.code >= 49 and ev.code <= 57) {
        openLink(@intCast(usize, ev.code - 49));
        return true;
    }
    if (ctrl and isLetterCode(ev.code, 100)) {
        const r = addBookmark(slotSlice(&g_url));
        if (r == 0) setNotice("bookmarked") else if (r == 1) setNotice("bookmark exists") else setNotice("bookmark full");
        setStatus();
        return true;
    }
    if (ctrl and isLetterCode(ev.code, 115)) {
        if (saveBody()) {
            var nb: [32]u8 = undefined;
            var np: usize = 0;
            np += copyInto(nb[np..], "saved ");
            var tmp: [8]u8 = undefined;
            np += copyInto(nb[np..], parse.utoa(tmp[0..], @intCast(u32, g_saved)));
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
        goBack();
        return true;
    }
    if (alt and ev.code == std_ui.KEY_RIGHT) {
        goForward();
        return true;
    }
    return false;
}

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
        var handled = false;
        if (ev.kind == .resize) {
            const geom = ui_gfx.fitGrid(g_gfx, ev.cols, ev.rows);
            ev.cols = geom.cols;
            ev.rows = geom.rows;
            _ = std_ui.uiHandle(&g_ui, &ev);
            layoutAndDraw(ev.now_ms);
            emitStep(n);
            continue;
        }
        if (globalShortcut(&ev)) {
            handled = true;
        } else {
            _ = std_ui.uiHandle(&g_ui, &ev);
        }
        if (g_modal != .none and g_ui.modal_count == 0) {
            g_modal = .none;
            g_error = "cancelled";
        }
        layoutAndDraw(ev.now_ms);
        emitStep(n);
        _ = handled;
    }
}

// ---------------------------------------------------------------------------
// Initialization / main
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

fn buildWidgets() void {
    var widgets: [10]std_ui.Widget = undefined;
    var i: usize = 0;
    while (i < 10) : (i += 1) {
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
    if (g_test_mode) return;
    if (g_ui.cols == before_cols and g_ui.rows == before_rows) return;
    g_settings.cols = g_ui.cols;
    g_settings.rows = g_ui.rows;
    _ = ui_gfx.saveSettings(ui_gfx.SETTINGS_PATH, &g_settings);
}

fn runInteractive() void {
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
        if (raw.kind == .resize) {
            const geom = ui_gfx.fitGrid(g_gfx, raw.cols, raw.rows);
            ev.cols = geom.cols;
            ev.rows = geom.rows;
        }
        if (!globalShortcut(&ev)) _ = std_ui.uiHandle(&g_ui, &ev);
        if (raw.kind == .resize) gridChanged(before_cols, before_rows);
        if (g_modal != .none and g_ui.modal_count == 0) g_modal = .none;
        layoutAndDraw(now_ms);
    }
}

pub fn testClientHello(dst: []u8) ?[]const u8 {
    g_now = 1800000000;
    g_empty_store = x509.TrustStore{ .anchors = emptyAnchors()[0..] };
    initTls(TEST_HOST, TEST_SEED);
    var outbuf: [tls.TLS_MAX_WIRE_RECORD + 64]u8 = undefined;
    const act = tls.tlsStep(&g_tls_session, "", outbuf[0..]) catch return null;
    switch (act) {
        .send => |bytes| {
            if (bytes.len > dst.len) return null;
            var i: usize = 0;
            while (i < bytes.len) : (i += 1) dst[i] = bytes[i];
            return dst[0..bytes.len];
        },
        else => return null,
    }
}

var g_empty_anchors: [0]x509.TrustAnchor = undefined;

fn emptyAnchors() []x509.TrustAnchor {
    return g_empty_anchors[0..];
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    g_arena = arena_mod.init(g_arena_buf[0..]);
    g_empty_store = x509.TrustStore{ .anchors = emptyAnchors() };
    g_fold = text_fold.initSession();
    g_expired = false;
    g_expiry_bypass = false;
    g_saved = 0;
    known.init(&g_known);
    known.load(&g_known, KNOWN_PATH);

    var events_path: []const u8 = "";
    var initial_url: []const u8 = "";
    var i: usize = 1;
    while (i < os.argc()) : (i += 1) {
        const a = os.argv(i);
        if (eq(a, "--test-events")) {
            i += 1;
            if (i >= os.argc()) {
                out("z98gem: --test-events needs a path\n");
                os.exit(2);
            }
            events_path = os.argv(i);
            g_test_mode = true;
        } else if (startsWith(a, "-")) {
            out("z98gem: bad arg\n");
            os.exit(2);
        } else {
            initial_url = a;
        }
    }
    if (events_path.len == 0 and initial_url.len == 0) {
        out("usage: z98gem [--test-events <path>] <gemini-url>\n");
        os.exit(2);
    }

    if (g_test_mode) {
        g_settings = ui_gfx.defaultSettings();
        g_server_len = loadFile(SERVER_PATH, g_server[0..]);
        g_response_len = loadFile(RESPONSE_PATH, g_response[0..]);
        g_events_len = loadFile(events_path, g_events[0..]);
        g_gfx = gfx.gfxOpenMemory(100, 40) catch {
            out("z98gem: gfx open failed\n");
            os.exit(3);
        };
    } else {
        _ = ui_gfx.loadSettings(ui_gfx.SETTINGS_PATH, &g_settings);
        const geom = ui_gfx.startupGrid(g_settings.cols, g_settings.rows);
        g_settings.cols = @intCast(u16, geom.cols);
        g_settings.rows = @intCast(u16, geom.rows);
        g_gfx = gfx.gfxOpen("z98gem", geom.cols, geom.rows) catch {
            out("z98gem: gfx open failed\n");
            os.exit(3);
        };
    }
    ui_gfx.init(&g_adapter, g_gfx);
    if (!g_test_mode) {
        const fit = ui_gfx.startupGeom(g_gfx, g_settings.cols, g_settings.rows);
        g_settings.cols = @intCast(u16, fit.cols);
        g_settings.rows = @intCast(u16, fit.rows);
        _ = gfx.gfxSetClientSize(g_gfx, fit.cols * fit.cw, fit.rows * fit.ch);
    }
    buildWidgets();
    _ = ui_gfx.applySettings(&g_adapter, &g_ui, &g_settings);
    setStatus();
    layoutAndDraw(0);

    if (initial_url.len != 0) {
        navigate(initial_url, true);
        layoutAndDraw(0);
    }
    if (g_test_mode) {
        replayEvents();
        layoutAndDraw(1000);
        emitFinal();
        dumpScreen();
    } else {
        runInteractive();
    }
    gfx.gfxClose(g_gfx);
    os.exit(0);
}
