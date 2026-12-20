// tls_conn.zig — shared raw TLS connector for the Z98 examples.
//
// Opens a nonblocking TCP socket, configures the caller-owned TLS session/RNG/
// config, pumps the handshake, and force-closes on failure. App protocol and
// replay stay local. No heap and no arena; the caller owns Conn/session/rng/cfg.

const net = @import("std_net.zig");
const tls = @import("std_tls.zig");
const tls_io = @import("std_tls_io.zig");
const rand = @import("std_rand.zig");
const time = @import("std_time.zig");

pub const CONNECT_TIMEOUT_MS: u32 = 15000;
pub const IO_TIMEOUT_MS: u32 = 15000;

pub const Conn = struct {
    io: tls_io.TlsIo,
    connected: bool,
};

var g_net_inited: bool = false;

fn ensureNet() bool {
    if (g_net_inited) return true;
    if (net.init() != 0) return false;
    g_net_inited = true;
    return true;
}

pub fn deriveSeed(now_unix: i64, high_res: u64, sock: net.Socket) u64 {
    return @intCast(u64, now_unix) ^ high_res ^ @intCast(u64, sock);
}

pub fn waitIo(io: *tls_io.TlsIo, timeout_ms: u32) bool {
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

pub fn open(conn: *Conn, host: []const u8, port: u16, session: *tls.TlsSession, rng: *rand.Xoshiro256, cfg: *tls.TlsConfig) bool {
    conn.connected = false;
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
    const seed: u64 = deriveSeed(cfg.now_unix, time.highRes(), sock);
    rng.* = rand.xoshiroInit(seed);
    cfg.hostname = host;
    cfg.rng = rng;
    tls.tlsInit(session, cfg);
    tls_io.tlsIoInit(&conn.io, session, sock);
    var guard: usize = 0;
    while (guard < 100000) {
        guard += 1;
        const ok = tls_io.tlsIoHandshakePump(&conn.io) catch |e| {
            if (e == error.WouldBlock) {
                if (!waitIo(&conn.io, IO_TIMEOUT_MS)) {
                    tls_io.tlsIoCloseForce(&conn.io);
                    return false;
                }
                continue;
            }
            tls_io.tlsIoCloseForce(&conn.io);
            return false;
        };
        if (ok) {
            conn.connected = true;
            return true;
        }
    }
    tls_io.tlsIoCloseForce(&conn.io);
    return false;
}

pub fn close(conn: *Conn) void {
    if (!conn.connected) return;
    tls_io.tlsIoCloseForce(&conn.io);
    conn.connected = false;
}
