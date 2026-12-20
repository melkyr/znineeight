// transport.zig — z98gem production Gemini TLS/fetch/redirect/TOFU module.
//
// Owns TLS configuration/session setup, live connection open/close, source
// reads and response parsing, TOFU pin checks/modals, redirects, fetch, and
// navigation. Shared by production main.zig and tests/gem_replay.zig. Hooks
// are production session extension points: live defaults are used when null;
// the replay harness injects recorded-flight open/close/read and time/emit
// callbacks without any test flags or mode branches in this module.

const std = @import("std");
const tls = @import("std_tls.zig");
const tls_io = @import("std_tls_io.zig");
const rand = @import("std_rand.zig");
const time = @import("std_time.zig");
const time_sync = @import("std_time_sync.zig");
const x509 = @import("std_x509.zig");
const stream = @import("std_stream.zig");
const gemini = @import("std_gemini.zig");
const known = @import("../common/tofu_pins.zig");
const tls_conn = @import("../common/tls_conn.zig");
const parse = @import("std_parse.zig");
const arena_mod = @import("std_arena.zig");
const render = @import("render.zig");
const ui = @import("ui.zig");

const URL_MAX = render.URL_MAX;
const BODY_MAX: usize = 65536;
const VISIT_MAX: usize = 6;
const TIME_FLOOR: i64 = 1767225600;
const TIME_SLACK: i64 = 86400;
const TIME_TIMEOUT_MS: u32 = 1500;
const DEFAULT_PORT: u16 = 1965;
const REDIRECT_CAP: u8 = 5;
const KNOWN_PATH: []const u8 = "known_hosts.ini";
const SAVED_PATH: []const u8 = "saved.gmi";
const TIME_STATE_PATH: []const u8 = "time_state.ini";

pub const PinState = enum(u8) { none, new, pinned, changed };

pub const Http = struct {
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

pub const Hooks = struct {
    open: fn (host: []const u8, port: u16) bool,
    close: fn () void,
    read_response: fn (url: []const u8) bool,
    write_request: fn (data: []const u8) bool,
    time_now: fn () i64,
    on_hop: fn () void,
    on_lines: fn () void,
};

fn noop() void {}

pub var hooks = Hooks{
    .open = liveOpen,
    .close = liveClose,
    .read_response = liveReadResponse,
    .write_request = liveWriteRequest,
    .time_now = liveTimeNow,
    .on_hop = noop,
    .on_lines = noop,
};

var g_empty_anchors: [0]x509.TrustAnchor = undefined;
var g_empty_store: x509.TrustStore = undefined;
var g_tls_session: tls.TlsSession = undefined;
var g_tls_rng: rand.Xoshiro256 = undefined;
var g_conn: tls_conn.Conn = undefined;
var g_src: Src = undefined;
var g_body: [BODY_MAX]u8 = undefined;
pub var g_body_len: usize = 0;
var g_visit: [VISIT_MAX]render.UrlSlot = undefined;
var g_visit_count: usize = 0;

pub var g_code: u16 = 0;
pub var g_http: Http = undefined;
pub var g_pin: PinState = .none;
pub var g_error: []const u8 = "none";
pub var g_hops: u8 = 0;
pub var g_truncated: bool = false;
pub var g_expired: bool = false;
var g_expiry_bypass: bool = false;
pub var g_saved: usize = 0;
pub var g_fetch_count: usize = 0;
var g_now: i64 = 0;
var g_pending_url: render.UrlSlot = undefined;
var g_pending_hop: u8 = 0;
var g_pending_sha: [32]u8 = undefined;
var g_pending_na: i64 = 0;
var g_known: known.Store = undefined;

const HostPort = struct {
    host: []const u8,
    port: u16,
};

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

fn emptyAnchors() []x509.TrustAnchor {
    return g_empty_anchors[0..];
}

pub fn init() void {
    g_conn.connected = false;
    g_empty_store = x509.TrustStore{ .anchors = emptyAnchors() };
    g_expired = false;
    g_expiry_bypass = false;
    g_saved = 0;
    g_fetch_count = 0;
    g_now = 0;
    known.init(&g_known);
    known.load(&g_known, KNOWN_PATH);
}

pub fn pinName() []const u8 {
    if (g_pin == .new) return "new";
    if (g_pin == .pinned) return "pinned";
    if (g_pin == .changed) return "CHANGED";
    return "none";
}

pub fn knownCount() usize {
    return g_known.count;
}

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

pub fn ensureLiveTime() i64 {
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
    return g_now;
}

fn liveTimeNow() i64 {
    return ensureLiveTime();
}

fn ensureTime() void {
    g_now = hooks.time_now();
}

pub fn makeTlsConfig(host: []const u8) tls.TlsConfig {
    return tls.TlsConfig{
        .hostname = host,
        .store = &g_empty_store,
        .rng = &g_tls_rng,
        .now_unix = g_now,
        .min_version = tls.TLS_VERSION_12,
        .max_version = tls.TLS_VERSION_13,
        .trust_mode = .tofu,
        .alpn_h2 = false,
        .prefer_chacha20 = false,
        .offer_aes256 = true,
        .offer_pq = false,
        .x509_policy = .{
            .require_ca = true,
            .enforce_path_len = true,
            .enforce_key_usage = true,
            .enforce_eku = true,
            .enforce_name_constraints = false,
        },
    };
}

pub fn initTls(host: []const u8, seed: u64) void {
    g_tls_rng = rand.xoshiroInit(seed);
    var cfg = makeTlsConfig(host);
    tls.tlsInit(&g_tls_session, &cfg);
}

pub fn tlsSession() *tls.TlsSession {
    return &g_tls_session;
}

pub fn setConnected(connected: bool) void {
    g_conn.connected = connected;
}

fn liveOpen(host: []const u8, port: u16) bool {
    var cfg = makeTlsConfig(host);
    return tls_conn.open(&g_conn, host, port, &g_tls_session, &g_tls_rng, &cfg);
}

fn liveClose() void {
    tls_conn.close(&g_conn);
}

fn liveWriteRequest(data: []const u8) bool {
    var off: usize = 0;
    while (off < data.len) {
        const w = tls_io.tlsIoWritePump(&g_conn.io, data[off..]) catch |e| {
            if (e == error.WouldBlock) {
                if (!tls_conn.waitIo(&g_conn.io, tls_conn.IO_TIMEOUT_MS)) return false;
                continue;
            }
            return false;
        };
        if (w == 0) return false;
        off += w;
    }
    return true;
}

pub fn openConnection(host: []const u8, port: u16) bool {
    return hooks.open(host, port);
}

pub fn closeConnection() void {
    if (!g_conn.connected) return;
    hooks.close();
    g_conn.connected = false;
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
                if (!tls_conn.waitIo(s.io, tls_conn.IO_TIMEOUT_MS)) {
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

fn resetResponseRead() void {
    g_body_len = 0;
    g_truncated = false;
    g_http.mime_len = 0;
}

fn parseResponseFromSrc() bool {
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

pub fn readResponseFromMemory(data: []const u8, force_error: bool) bool {
    resetResponseRead();
    g_src = Src{
        .mode = .memory,
        .io = &g_conn.io,
        .data = data,
        .pos = 0,
        .saw_close = false,
        .end_status = 0,
        .force_error = force_error,
    };
    return parseResponseFromSrc();
}

fn liveReadResponse(url: []const u8) bool {
    _ = url;
    resetResponseRead();
    g_src = Src{
        .mode = .tls,
        .io = &g_conn.io,
        .data = "",
        .pos = 0,
        .saw_close = false,
        .end_status = 0,
        .force_error = false,
    };
    return parseResponseFromSrc();
}

fn sendRequest(url: []const u8) bool {
    if (url.len > URL_MAX) return false;
    var req: [URL_MAX + 2]u8 = undefined;
    var i: usize = 0;
    while (i < url.len) : (i += 1) req[i] = url[i];
    req[url.len] = '\r';
    req[url.len + 1] = '\n';
    return hooks.write_request(req[0 .. url.len + 2]);
}

pub fn readResponse(url: []const u8) bool {
    return hooks.read_response(url);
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
    render.resetResult();
}

fn statusSync() void {
    ui.setStatusInfo(g_code, g_http.mime[0..g_http.mime_len], g_body_len,
        pinName(), g_error, g_truncated);
    ui.setStatus();
}

fn errorStatus() void {
    if (!std.str.eql(g_error, "none")) ui.setNotice(g_error);
    statusSync();
}

fn visitReset() void {
    g_visit_count = 0;
}

fn visitContains(url: []const u8) bool {
    var i: usize = 0;
    while (i < g_visit_count) : (i += 1) {
        if (std.str.eql(render.slotSlice(&g_visit[i]), url)) return true;
    }
    return false;
}

fn visitAdd(url: []const u8) void {
    if (g_visit_count < VISIT_MAX) {
        render.slotSet(&g_visit[g_visit_count], url);
        g_visit_count += 1;
    }
}

pub fn acceptPending() void {
    if (ui.g_modal != .new and ui.g_modal != .expired) return;
    const pending = render.slotSlice(&g_pending_url);
    const hp = parseGeminiUrl(pending) orelse
        HostPort{ .host = pending, .port = DEFAULT_PORT };
    if (ui.g_modal == .new) {
        _ = known.add(&g_known, hp.host, hp.port, g_pending_sha[0..], g_now, g_pending_na);
        _ = known.save(&g_known, KNOWN_PATH, "# z98gem known_hosts v1\n");
    } else if (ui.g_modal == .expired) {
        if (known.find(&g_known, hp.host, hp.port)) |idx| {
            g_known.entries[idx].not_after = g_pending_na;
            _ = known.save(&g_known, KNOWN_PATH, "# z98gem known_hosts v1\n");
        }
        g_expired = true;
        g_expiry_bypass = true;
    }
    ui.closeModal();
    const url = render.slotSlice(&g_pending_url);
    var urlbuf: [URL_MAX]u8 = undefined;
    const n = copyInto(urlbuf[0..], url);
    fetch(urlbuf[0..n], g_pending_hop);
}

pub fn cancelPending() void {
    ui.closeModal();
    g_error = "cancelled";
    errorStatus();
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
    ui.historySetCurrent(target);
    ui.setCurrentUrl(target);
    ui.setAddress(target);
    var urlbuf: [URL_MAX]u8 = undefined;
    const n = copyInto(urlbuf[0..], target);
    fetch(urlbuf[0..n], g_hops + 1);
}

fn finishWindowTitle(url: []const u8) void {
    const pt = render.g_page_title_buf[0..render.g_page_title_len];
    if (pt.len > 0) {
        ui.buildWindowTitle(pt);
        return;
    }
    if (parseGeminiUrl(url)) |hp| {
        ui.buildWindowTitle(hp.host);
        return;
    }
    ui.buildWindowTitle(url);
}

fn finishResponse(url: []const u8) void {
    if (g_code == 60) {
        render.resetDoc();
        g_body_len = 0;
        g_error = "certificate-required";
    } else {
        const render_overflow = render.renderBody(url, g_body[0..g_body_len],
            g_http.mime[0..g_http.mime_len]);
        if (render_overflow) {
            g_truncated = true;
            g_error = "render-overflow";
        }
        if (!g_truncated) g_error = "none";
    }
    finishWindowTitle(url);
    if (std.str.eql(g_error, "none")) {
        ui.clearNotice();
        statusSync();
    } else {
        errorStatus();
    }
    ui.historySetCurrent(url);
    ui.setCurrentUrl(url);
    ui.setAddress(url);
    ui.closeModal();
    ui.setFocus(ui.W_DOC);
    hooks.on_hop();
    hooks.on_lines();
    g_saved = 0;
}

pub fn fetch(url: []const u8, hop: u8) void {
    resetResult();
    g_fetch_count += 1;
    const expiry_bypass = g_expiry_bypass;
    g_expiry_bypass = false;
    g_hops = hop;
    if (ui.g_modal != .none) return;
    if (hop == 0) {
        ui.clearNotice();
        visitReset();
        visitAdd(url);
        ui.setCurrentUrl(url);
        ui.setAddress(url);
    }
    var connect_notice: [160]u8 = undefined;
    var cn_len: usize = 0;
    cn_len += copyInto(connect_notice[cn_len..], "connecting ");
    if (parseGeminiUrl(url)) |hp_pre| {
        cn_len += copyInto(connect_notice[cn_len..], hp_pre.host);
    } else {
        cn_len += copyInto(connect_notice[cn_len..], url);
    }
    ui.setNotice(connect_notice[0..cn_len]);
    statusSync();
    ui.layoutAndDraw(time.ticksMs());
    ensureTime();
    const hp = parseGeminiUrl(url) orelse {
        g_error = "bad-url";
        errorStatus();
        return;
    };
    if (!openConnection(hp.host, hp.port)) {
        g_error = "connect";
        closeConnection();
        errorStatus();
        return;
    }

    var fp: [32]u8 = undefined;
    if (!tls.tlsPeerFingerprintSha256(&g_tls_session, &fp)) {
        g_error = "no-fingerprint";
        closeConnection();
        errorStatus();
        return;
    }
    const cert_na = tls.tlsPeerNotAfter(&g_tls_session);
    const idx = known.find(&g_known, hp.host, hp.port);
    var ki: usize = 0;
    if (idx) |v| {
        ki = v;
    } else {
        g_pin = .new;
        render.slotSet(&g_pending_url, url);
        g_pending_hop = hop;
        g_pending_sha = fp;
        g_pending_na = cert_na;
        closeConnection();
        ui.openTofuModal(.new, hp.host, hp.port, fp[0..], g_now, cert_na, true, "New TLS certificate. Accept and pin this host?");
        statusSync();
        return;
    }
    const k = &g_known.entries[ki];
    const same_sha = known.shaEquals(k, fp[0..]);

    if (!same_sha) {
        g_pin = .changed;
        g_error = "pin-changed";
        closeConnection();
        ui.openTofuModal(.changed, hp.host, hp.port, fp[0..], k.first_seen, k.not_after, false, "CHANGED certificate: hard block. Pin not updated.");
        errorStatus();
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
            render.slotSet(&g_pending_url, url);
            g_pending_hop = hop;
            g_pending_sha = fp;
            g_pending_na = cert_na;
            closeConnection();
            ui.openTofuModal(.expired, hp.host, hp.port, fp[0..], k.first_seen, if (k.not_after != 0) k.not_after else cert_na, true, "Certificate expired. Continue explicitly?");
            statusSync();
            return;
        }
    }

    if (!sendRequest(url)) {
        g_error = "connect";
        closeConnection();
        errorStatus();
        return;
    }
    const ok = readResponse(url);
    closeConnection();
    if (!ok) {
        errorStatus();
        return;
    }
    hooks.on_hop();
    if (g_code >= 30 and g_code <= 39) {
        handleRedirect(url, g_code, g_http.mime[0..g_http.mime_len]);
        if (std.str.eql(g_error, "none")) statusSync() else errorStatus();
        return;
    }
    finishResponse(url);
}

pub fn navigate(url: []const u8, push: bool) void {
    var urlbuf: [URL_MAX]u8 = undefined;
    const n = copyInto(urlbuf[0..], url);
    const u = urlbuf[0..n];
    if (push) {
        ui.historyPush(u);
    } else {
        ui.historySetCurrent(u);
    }
    ui.setCurrentUrl(u);
    ui.setAddress(u);
    fetch(u, 0);
}

pub fn goBack() void {
    if (ui.historyBackTarget()) |target| {
        var urlbuf: [URL_MAX]u8 = undefined;
        const n = copyInto(urlbuf[0..], target);
        navigate(urlbuf[0..n], false);
    }
}

pub fn goForward() void {
    if (ui.historyForwardTarget()) |target| {
        var urlbuf: [URL_MAX]u8 = undefined;
        const n = copyInto(urlbuf[0..], target);
        navigate(urlbuf[0..n], false);
    }
}

pub fn openLink(index: usize) void {
    if (index >= render.g_link_count) return;
    navigate(render.slotSlice(&render.g_links[index].slot), true);
}

pub fn saveBody() ?usize {
    const fd = std.io.fileOpen(SAVED_PATH, true) orelse return null;
    std.io.fileWrite(fd, g_body[0..g_body_len]);
    std.io.fileClose(fd);
    g_saved = g_body_len;
    return g_body_len;
}
