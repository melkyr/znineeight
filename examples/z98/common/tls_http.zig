// tls_http.zig — shared TLS/root-CA/time transport for Z98 apps (P5-M4C 9A).
//
// Wraps the M4B std_tls/std_tls_io/std_net/std_rootca/std_time_sync stack into
// the existing std_http.HttpTransport seam. openTransportUrl accepts https and
// ipps (default port 631); openTransport takes an already-parsed host and port.
// Both enforce the M1 time gate and close the socket on every error path. CA
// mode requires a caller-loaded root store; TOFU mode permits an empty store and
// still verifies key possession. The *Tls entry points accept a caller
// tls.TlsConfig directly. Peer fingerprint/not-after, a ContinueWait seam, and
// the legacy RealFactory/currentUnix entry points live here too.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const net = @import("std_net.zig");
const tls = @import("std_tls.zig");
const tls_io = @import("std_tls_io.zig");
const x509 = @import("std_x509.zig");
const rootca = @import("std_rootca.zig");
const rand = @import("std_rand.zig");
const time = @import("std_time.zig");
const time_sync = @import("std_time_sync.zig");
const http = @import("std_http.zig");

pub const HttpTlsError = error{
    BadUrl,
    NotHttps,
    TimeGate,
    MissingRoot,
    Transport,
    OutOfMemory,
};

pub const OpenError = error{ Transport, OutOfMemory };

pub const TransportFactory = http.TransportFactory;

const CONNECT_TIMEOUT_MS: u32 = 15000;
const IO_TIMEOUT_MS: u32 = 15000;
const TIME_FLOOR: i64 = 1767225600;
const TIME_SLACK: i64 = 86400;
const TIME_TIMEOUT_MS: u32 = 1500;

const Conn = struct {
    io: tls_io.TlsIo,
    closed: bool,
    start_ms: u32,
    total_ms: u32,
};

var g_tls_session: tls.TlsSession = undefined;
var g_tls_rng: rand.Xoshiro256 = undefined;
var g_net_inited: bool = false;
var g_conn: Conn = undefined;
var g_conn_active: bool = false;

fn startsWith(s: []const u8, prefix: []const u8) bool {
    if (s.len < prefix.len) return false;
    var i: usize = 0;
    while (i < prefix.len) : (i += 1) {
        if (s[i] != prefix[i]) return false;
    }
    return true;
}

fn indexOfColon(s: []const u8) ?usize {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == ':') return i;
    }
    return null;
}

pub const HostPort = struct {
    host: []const u8,
    port: u16,
};

pub fn parseHostPort(url: []const u8) HttpTlsError!HostPort {
    var start: usize = 0;
    var default_port: u16 = 0;
    if (startsWith(url, "https://")) {
        start = 8;
        default_port = 443;
    } else if (startsWith(url, "ipps://")) {
        start = 7;
        default_port = 631;
    } else {
        return error.NotHttps;
    }
    var end: usize = start;
    while (end < url.len and url[end] != '/' and url[end] != '?') : (end += 1) {}
    if (end == start) return error.BadUrl;
    const authority = url[start..end];
    const colon = indexOfColon(authority);
    if (colon) |c| {
        const host = authority[0..c];
        if (host.len == 0) return error.BadUrl;
        const port_s = authority[c + 1 ..];
        if (port_s.len == 0) return error.BadUrl;
        var v: u32 = 0;
        var i: usize = 0;
        while (i < port_s.len) : (i += 1) {
            const ch = port_s[i];
            if (ch < '0' or ch > '9') return error.BadUrl;
            v = v * 10 + @intCast(u32, ch - 48);
            if (v > 65535) return error.BadUrl;
        }
        return HostPort{ .host = host, .port = @intCast(u16, v) };
    }
    return HostPort{ .host = authority, .port = default_port };
}

fn ensureNet() HttpTlsError!void {
    if (g_net_inited) return;
    if (net.init() != 0) return error.Transport;
    g_net_inited = true;
}

fn baseConfig(host: []const u8, store: *x509.TrustStore, now_unix: i64, mode: tls.TrustMode) tls.TlsConfig {
    return tls.TlsConfig{
        .hostname = host,
        .store = store,
        .rng = &g_tls_rng,
        .now_unix = now_unix,
        .min_version = tls.TLS_VERSION_12,
        .max_version = tls.TLS_VERSION_13,
        .trust_mode = mode,
        .alpn_h2 = false,
        .prefer_chacha20 = false,
        .offer_aes256 = false,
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

// Pure pre-connect policy: host, M1 time gate, and CA root requirement. TOFU
// deliberately permits an empty store; std_tls still verifies CertificateVerify.
pub fn validateTransport(host: []const u8, cfg: *const tls.TlsConfig) HttpTlsError!void {
    if (host.len == 0) return error.BadUrl;
    if (!rootca.timeGate(cfg.now_unix)) return error.TimeGate;
    if (cfg.trust_mode == .ca and cfg.store.anchors.len == 0) return error.MissingRoot;
}

pub fn deadlineRemainingMs(start_ms: u32, now_ms: u32, total_ms: u32) u32 {
    const elapsed = now_ms -% start_ms;
    if (elapsed >= total_ms) return 0;
    return total_ms - elapsed;
}

pub fn deadlineConnectMs(start_ms: u32, now_ms: u32, connect_ms: u32, total_ms: u32) u32 {
    const rem = deadlineRemainingMs(start_ms, now_ms, total_ms);
    if (rem == 0) return 0;
    if (connect_ms == 0) return 0;
    if (connect_ms < rem) return connect_ms;
    return rem;
}

pub fn openTransportUrl(url: []const u8, arena: *arena_mod.Arena, store: *x509.TrustStore, now_unix: i64) HttpTlsError!http.HttpTransport {
    const hp = try parseHostPort(url);
    return openTransport(hp.host, hp.port, arena, store, now_unix);
}

pub fn openTransport(host: []const u8, port: u16, arena: *arena_mod.Arena, store: *x509.TrustStore, now_unix: i64) HttpTlsError!http.HttpTransport {
    const cfg = baseConfig(host, store, now_unix, .ca);
    return openTransportTls(host, port, arena, &cfg);
}

pub fn openTransportUrlTls(url: []const u8, arena: *arena_mod.Arena, cfg: *const tls.TlsConfig) HttpTlsError!http.HttpTransport {
    const hp = try parseHostPort(url);
    return openTransportTls(hp.host, hp.port, arena, cfg);
}

pub fn openTransportUrlTlsTimed(url: []const u8, arena: *arena_mod.Arena, cfg: *const tls.TlsConfig, start_ms: u32, connect_ms: u32, total_ms: u32) HttpTlsError!http.HttpTransport {
    const hp = try parseHostPort(url);
    return openTransportTlsTimed(hp.host, hp.port, arena, cfg, start_ms, connect_ms, total_ms);
}

pub fn openTransportTls(host: []const u8, port: u16, arena: *arena_mod.Arena, cfg_in: *const tls.TlsConfig) HttpTlsError!http.HttpTransport {
    return openTransportTlsCore(host, port, arena, cfg_in, 0, CONNECT_TIMEOUT_MS, 0);
}

pub fn openTransportTlsTimed(host: []const u8, port: u16, arena: *arena_mod.Arena, cfg_in: *const tls.TlsConfig, start_ms: u32, connect_ms: u32, total_ms: u32) HttpTlsError!http.HttpTransport {
    return openTransportTlsCore(host, port, arena, cfg_in, start_ms, connect_ms, total_ms);
}

fn openTransportTlsCore(host: []const u8, port: u16, arena: *arena_mod.Arena, cfg_in: *const tls.TlsConfig, start_ms: u32, connect_ms: u32, total_ms: u32) HttpTlsError!http.HttpTransport {
    _ = arena;
    try validateTransport(host, cfg_in);
    if (g_conn_active) return error.Transport;
    if (total_ms > 0 and deadlineRemainingMs(start_ms, time.ticksMs(), total_ms) == 0) return error.Transport;
    try ensureNet();
    // Blocking OS DNS resolution (net.resolve -> gethostbyname) is outside the
    // 30 s hard network budget; no async DNS redesign (operator PE1-017 ruling).
    const ip = net.resolve(host) catch return error.Transport;
    // Recheck the total deadline immediately after resolve before any connect.
    if (total_ms > 0 and deadlineRemainingMs(start_ms, time.ticksMs(), total_ms) == 0) return error.Transport;
    var cms: u32 = connect_ms;
    if (total_ms > 0) {
        cms = deadlineConnectMs(start_ms, time.ticksMs(), connect_ms, total_ms);
        if (cms == 0) return error.Transport;
    }
    const sock = net.tcpSocket() catch return error.Transport;
    net.connectToIp(sock, ip, port, cms) catch {
        net.close(sock);
        return error.Transport;
    };
    net.setNonBlocking(&sock) catch {
        net.close(sock);
        return error.Transport;
    };
    const seed: u64 = @intCast(u64, cfg_in.now_unix) ^ time.highRes() ^ @intCast(u64, sock);
    g_tls_rng = rand.xoshiroInit(seed);
    var cfg = cfg_in.*;
    cfg.hostname = host;
    cfg.rng = &g_tls_rng;
    tls.tlsInit(&g_tls_session, &cfg);
    // One active TLS session exists per module (g_tls_session is global), so
    // reuse a single static Conn instead of leaking ~33 KiB per open in the
    // caller arena (PE1-016). Active lifetime covers the whole request until
    // realClose; concurrent/abandoned opens fail rather than clobbering it.
    const c: *Conn = &g_conn;
    c.closed = false;
    c.start_ms = start_ms;
    c.total_ms = total_ms;
    tls_io.tlsIoInit(&c.io, &g_tls_session, sock);
    g_conn_active = true;
    while (true) {
        if (connExpired(c)) {
            tls_io.tlsIoCloseForce(&c.io);
            g_conn_active = false;
            return error.Transport;
        }
        const ok = tls_io.tlsIoHandshakePump(&c.io) catch |e| {
            if (e == error.WouldBlock) {
                waitConnIo(c) catch {
                    tls_io.tlsIoCloseForce(&c.io);
                    g_conn_active = false;
                    return error.Transport;
                };
                continue;
            }
            tls_io.tlsIoCloseForce(&c.io);
            g_conn_active = false;
            return error.Transport;
        };
        if (ok) break;
    }
    return http.HttpTransport{
        .state = @ptrCast(*void, c),
        .read_fn = realRead,
        .write_fn = realWrite,
        .close_fn = realClose,
    };
}

fn waitIoMs(io: *tls_io.TlsIo, timeout_ms: u32) OpenError!void {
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
    if (sr <= 0) return error.Transport;
}

fn connExpired(c: *const Conn) bool {
    if (c.total_ms == 0) return false;
    return deadlineRemainingMs(c.start_ms, time.ticksMs(), c.total_ms) == 0;
}

fn waitConnIo(c: *Conn) OpenError!void {
    if (c.total_ms == 0) return waitIoMs(&c.io, IO_TIMEOUT_MS);
    const rem = deadlineRemainingMs(c.start_ms, time.ticksMs(), c.total_ms);
    if (rem == 0) return error.Transport;
    return waitIoMs(&c.io, rem);
}

fn connOf(state: *void) *Conn {
    return @ptrCast(*Conn, state);
}

pub fn peerFingerprint(t: *const http.HttpTransport, out: *[32]u8) bool {
    const c = connOf(t.state);
    return tls.tlsPeerFingerprintSha256(c.io.sess, out);
}

pub fn peerNotAfter(t: *const http.HttpTransport) i64 {
    const c = connOf(t.state);
    return tls.tlsPeerNotAfter(c.io.sess);
}

fn waitReadable(state: *void, remaining_ms: u32) bool {
    const c = connOf(state);
    if (c.closed) return false;
    waitIoMs(&c.io, remaining_ms) catch return false;
    return true;
}

// Readiness seam for std_http.httpRequestBodyContinueOver (IPP 100-continue).
pub fn continueWait(t: *const http.HttpTransport) http.ContinueWait {
    return http.ContinueWait{
        .ctx = t.state,
        .wait_fn = waitReadable,
    };
}

fn realRead(state: *void, buf: []u8) !usize {
    const c: *Conn = @ptrCast(*Conn, state);
    while (true) {
        if (connExpired(c)) return error.ConnectFailed;
        const n = tls_io.tlsIoReadPump(&c.io, buf) catch |e| {
            if (e == error.WouldBlock) {
                waitConnIo(c) catch return error.ConnectFailed;
                continue;
            }
            return error.ConnectFailed;
        };
        return n;
    }
}

fn realWrite(state: *void, data: []const u8) !usize {
    const c: *Conn = @ptrCast(*Conn, state);
    var off: usize = 0;
    while (off < data.len) {
        if (connExpired(c)) return error.ConnectFailed;
        const n = tls_io.tlsIoWritePump(&c.io, data[off..]) catch |e| {
            if (e == error.WouldBlock) {
                waitConnIo(c) catch return error.ConnectFailed;
                continue;
            }
            return error.ConnectFailed;
        };
        if (n == 0) return error.ConnectFailed;
        off += n;
    }
    return data.len;
}

fn realClose(state: *void, force: bool) http.CloseStatus {
    _ = force;
    const c: *Conn = @ptrCast(*Conn, state);
    if (!c.closed) {
        tls_io.tlsIoCloseForce(&c.io);
        c.closed = true;
    }
    if (c == &g_conn) g_conn_active = false;
    return http.CloseStatus.closed;
}

pub fn currentUnix() i64 {
    const now = time.wallClockUnix();
    if (now > 0 and rootca.timeGate(now)) return now;
    var buf: [4096]u8 = undefined;
    var ar = arena_mod.init(buf[0..]);
    var servers: [2][]const u8 = undefined;
    servers[0] = "pool.ntp.org";
    servers[1] = "time.windows.com";
    const cfg = time_sync.TimeSyncConfig{
        .floor_unix = TIME_FLOOR,
        .regress_slack_sec = TIME_SLACK,
        .state_path = "",
        .servers = servers[0..],
        .timeout_ms = TIME_TIMEOUT_MS,
        .allow_approximate = false,
    };
    const st = time_sync.timeEnsure(&ar, cfg) catch return time.wallClockUnix();
    if (st == .invalid) return time.wallClockUnix();
    return time.wallClockUnix();
}

var g_empty_anchors: [0]x509.TrustAnchor = undefined;

pub const RealFactory = struct {
    factory: TransportFactory,
    arena: *arena_mod.Arena,
    store_loaded: bool,
    store: x509.TrustStore,
    net_inited: bool,
    trust_mode: tls.TrustMode,
};

fn openReal(state: *void, url: []const u8) http.HttpError!http.HttpTransport {
    const rf: *RealFactory = @ptrCast(*RealFactory, state);
    const hp = parseHostPort(url) catch return error.ConnectFailed;
    if (!rf.net_inited) {
        ensureNet() catch |e| {
            if (e == error.OutOfMemory) return error.OutOfMemory;
            return error.ConnectFailed;
        };
        rf.net_inited = true;
    }
    if (!rf.store_loaded) {
        if (rf.trust_mode == .ca) {
            rootca.loadStore(rf.arena, &rf.store) catch |e| {
                if (e == error.OutOfMemory) return error.OutOfMemory;
                return error.ConnectFailed;
            };
        }
        rf.store_loaded = true;
    }
    var now = currentUnix();
    if (now <= 0) now = 1;
    const cfg = baseConfig(hp.host, &rf.store, now, rf.trust_mode);
    return openTransportTls(hp.host, hp.port, rf.arena, &cfg) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.ConnectFailed;
    };
}

pub fn realFactoryInitMode(rf: *RealFactory, arena: *arena_mod.Arena, mode: tls.TrustMode) void {
    rf.arena = arena;
    rf.store_loaded = false;
    rf.store = x509.TrustStore{ .anchors = g_empty_anchors[0..] };
    rf.net_inited = false;
    rf.trust_mode = mode;
    rf.factory.state = @ptrCast(*void, rf);
    rf.factory.open_fn = openReal;
}

pub fn realFactoryInit(rf: *RealFactory, arena: *arena_mod.Arena) void {
    realFactoryInitMode(rf, arena, .ca);
}
