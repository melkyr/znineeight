// tls_http.zig — shared TLS/root-CA/time transport for Z98 apps (P5-M4C 9A).
//
// Wraps the M4B std_tls/std_tls_io/std_net/std_rootca/std_time_sync stack into
// the existing std_http.HttpTransport seam. openTransportUrl rejects any
// non-https URL before connecting; openTransport takes an already-parsed host
// and port. Both enforce the M1 time gate, require a caller-loaded M4B root
// store, and close the socket on every error path. RealFactory/currentUnix keep
// the z98wall entry points while this module holds the only TLS copy.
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

pub const TransportFactory = struct {
    state: *void,
    open_fn: fn (*void, []const u8) OpenError!http.HttpTransport,
};

const CONNECT_TIMEOUT_MS: u32 = 15000;
const IO_TIMEOUT_MS: u32 = 15000;
const TIME_FLOOR: i64 = 1767225600;
const TIME_SLACK: i64 = 86400;
const TIME_TIMEOUT_MS: u32 = 1500;

const Conn = struct {
    io: tls_io.TlsIo,
    closed: bool,
};

var g_tls_session: tls.TlsSession = undefined;
var g_tls_rng: rand.Xoshiro256 = undefined;
var g_net_inited: bool = false;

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
    if (!startsWith(url, "https://")) return error.NotHttps;
    const start: usize = 8;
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
    return HostPort{ .host = authority, .port = 443 };
}

fn ensureNet() HttpTlsError!void {
    if (g_net_inited) return;
    if (net.init() != 0) return error.Transport;
    g_net_inited = true;
}

pub fn openTransportUrl(url: []const u8, arena: *arena_mod.Arena, store: *x509.TrustStore, now_unix: i64) HttpTlsError!http.HttpTransport {
    const hp = try parseHostPort(url);
    return openTransport(hp.host, hp.port, arena, store, now_unix);
}

pub fn openTransport(host: []const u8, port: u16, arena: *arena_mod.Arena, store: *x509.TrustStore, now_unix: i64) HttpTlsError!http.HttpTransport {
    if (host.len == 0) return error.BadUrl;
    if (!rootca.timeGate(now_unix)) return error.TimeGate;
    if (store.anchors.len == 0) return error.MissingRoot;
    try ensureNet();
    const ip = net.resolve(host) catch return error.Transport;
    const sock = net.tcpSocket() catch return error.Transport;
    net.connectToIp(sock, ip, port, CONNECT_TIMEOUT_MS) catch {
        net.close(sock);
        return error.Transport;
    };
    net.setNonBlocking(&sock) catch {
        net.close(sock);
        return error.Transport;
    };
    const seed: u64 = @intCast(u64, now_unix) ^ time.highRes() ^ @intCast(u64, sock);
    g_tls_rng = rand.xoshiroInit(seed);
    var cfg = tls.TlsConfig{
        .hostname = host,
        .store = store,
        .rng = &g_tls_rng,
        .now_unix = now_unix,
        .min_version = tls.TLS_VERSION_12,
        .max_version = tls.TLS_VERSION_13,
        .trust_mode = .ca,
        .alpn_h2 = false,
        .prefer_chacha20 = false,
        .offer_aes256 = false,
        .offer_pq = false,
    };
    tls.tlsInit(&g_tls_session, &cfg);
    const raw = arena_mod.alloc(arena, @sizeOf(Conn)) catch {
        net.close(sock);
        return error.OutOfMemory;
    };
    const c: *Conn = @ptrCast(*Conn, raw);
    c.closed = false;
    tls_io.tlsIoInit(&c.io, &g_tls_session, sock);
    while (true) {
        const ok = tls_io.tlsIoHandshakePump(&c.io) catch |e| {
            if (e == error.WouldBlock) {
                waitIo(&c.io) catch {
                    tls_io.tlsIoCloseForce(&c.io);
                    return error.Transport;
                };
                continue;
            }
            tls_io.tlsIoCloseForce(&c.io);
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

fn waitIo(io: *tls_io.TlsIo) OpenError!void {
    var r: net.fd_set = undefined;
    var w: net.fd_set = undefined;
    net.fdZero(@ptrCast(*u8, &r));
    net.fdZero(@ptrCast(*u8, &w));
    if (tls_io.tlsIoPending(io)) {
        net.fdSet(io.sock, @ptrCast(*u8, &w));
    } else {
        net.fdSet(io.sock, @ptrCast(*u8, &r));
    }
    const sr = net.select(io.sock + 1, @ptrCast(*u8, &r), @ptrCast(*u8, &w), null, @intCast(i32, IO_TIMEOUT_MS));
    if (sr <= 0) return error.Transport;
}

fn realRead(state: *void, buf: []u8) !usize {
    const c: *Conn = @ptrCast(*Conn, state);
    while (true) {
        const n = tls_io.tlsIoReadPump(&c.io, buf) catch |e| {
            if (e == error.WouldBlock) {
                waitIo(&c.io) catch return error.ConnectFailed;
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
        const n = tls_io.tlsIoWritePump(&c.io, data[off..]) catch |e| {
            if (e == error.WouldBlock) {
                waitIo(&c.io) catch return error.ConnectFailed;
                continue;
            }
            return error.ConnectFailed;
        };
        if (n == 0) return error.ConnectFailed;
        off += n;
    }
    return data.len;
}

fn realClose(state: *void) void {
    const c: *Conn = @ptrCast(*Conn, state);
    if (!c.closed) {
        tls_io.tlsIoCloseForce(&c.io);
        c.closed = true;
    }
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

pub const RealFactory = struct {
    factory: TransportFactory,
    arena: *arena_mod.Arena,
    store_loaded: bool,
    store: x509.TrustStore,
    net_inited: bool,
};

fn openReal(state: *void, url: []const u8) OpenError!http.HttpTransport {
    const rf: *RealFactory = @ptrCast(*RealFactory, state);
    const hp = parseHostPort(url) catch return error.Transport;
    if (!rf.net_inited) {
        ensureNet() catch |e| {
            if (e == error.OutOfMemory) return error.OutOfMemory;
            return error.Transport;
        };
        rf.net_inited = true;
    }
    if (!rf.store_loaded) {
        rootca.loadStore(rf.arena, &rf.store) catch |e| {
            if (e == error.OutOfMemory) return error.OutOfMemory;
            return error.Transport;
        };
        rf.store_loaded = true;
    }
    var now = currentUnix();
    if (now <= 0) now = 1;
    return openTransport(hp.host, hp.port, rf.arena, &rf.store, now) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.Transport;
    };
}

pub fn realFactoryInit(rf: *RealFactory, arena: *arena_mod.Arena) void {
    rf.arena = arena;
    rf.store_loaded = false;
    rf.net_inited = false;
    rf.factory.state = @ptrCast(*void, rf);
    rf.factory.open_fn = openReal;
}
