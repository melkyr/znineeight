// main.zig — z98tls: TLS capability probe for P5-M4B (spec §9.18 Task 14).
//
// usage:
//   z98tls --probe <host[:port]> [--port N] [--store <path>]
//          [--clock <unix>] [--trust=ca|tofu] [--json]
//   z98tls --probe <host> --replay <server.bin> --seed <u64>
//          [--store <path>] [--clock <unix>] [--trust=ca|tofu] [--json]
//   z98tls --probe <host> --seed <u64> --dump-hello <clienthello.bin>
//
// The probe connects with `offer_pq=true`, completes one TLS handshake, and
// reports the negotiated version, selected group, peer authentication
// signature scheme, and whether classical fallback occurred. `--trust`
// selects CA validation (default) or TOFU leaf pinning. Failures include
// `tlsLastAlert` diagnostics when the peer sent a TLS alert. It never prints
// key material. `--json` emits one fixed pre-escaped JSON object built with
// direct writes (no std_json).
//
// `--replay` is the recorded-transport test path: the app still builds the
// real ClientHello (from `--seed` and the probe hostname) but reads the
// server flight from a file instead of a socket. `--dump-hello` writes that
// same ClientHello so the fixture recorder can build matching flights.
//
// Output tokens:
//   version=TLS1.3|TLS1.2
//   group=x25519mlkem768|secp256r1mlkem768|classical
//   cert_sig=mldsa44|mldsa65|mldsa87|slhdsa-sha2-128s|...|ecdsa-p256|...
//   fallback=true|false
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const tls = @import("std_tls.zig");
const x509 = @import("std_x509.zig");
const rootca = @import("std_rootca.zig");
const net = @import("std_net.zig");
const rand = @import("std_rand.zig");
const time = @import("std_time.zig");
const time_sync = @import("std_time_sync.zig");
const filemod = @import("std_file.zig");

const CONNECT_TIMEOUT_MS: u32 = 15000;
const IO_TIMEOUT_MS: u32 = 15000;
const TIME_FLOOR: i64 = 1767225600;
const TIME_SLACK: i64 = 86400;
const TIME_TIMEOUT_MS: u32 = 1500;
const STORE_ARENA_SIZE: usize = 512 * 1024;
const REPLAY_CAP: usize = 65536;
const DEFAULT_SEED: u64 = 0x5A17C0DE;

var g_store_buf: [STORE_ARENA_SIZE]u8 = undefined;
var g_replay_buf: [REPLAY_CAP]u8 = undefined;
var g_hello_buf: [tls.TLS_MAX_WIRE_RECORD + 64]u8 = undefined;
var g_store_arena = std.arena.init(g_store_buf[0..]);
var g_store: x509.TrustStore = undefined;
var g_session: tls.TlsSession = undefined;
var g_session_live: bool = false;
var g_rng: rand.Xoshiro256 = undefined;

const Err = error{
    Time,
    BadArgs,
    DnsFailed,
    ConnectFailed,
    Timeout,
    StoreRead,
    StoreCorrupt,
    OutOfMemory,
    CertificateExpired,
    CertificateNotYetValid,
    UnknownIssuer,
    HostnameMismatch,
    BadSignature,
    ChainTooLong,
    UnsupportedAlgorithm,
    UnsupportedVersion,
    UnsupportedSuite,
    UnsupportedGroup,
    BadConfig,
    HandshakeFailed,
    Corrupt,
    AuthenticationFailed,
    RecordTooLarge,
    Closed,
    AppTooLarge,
    OutputTooSmall,
    BadAction,
    WeakPublicKey,
    InvalidPrivateKey,
    InvalidPublicKey,
    TlsInternal,
};

const Trans = struct {
    mode: enum { socket, replay },
    fd: i32,
    data: []const u8,
    pos: usize,
    closed: bool,
};

const HostPort = struct {
    host: []const u8,
    port: u16,
};

fn out(s: []const u8) void {
    std.io.write(s);
}

fn outU32(v: u32) void {
    if (v == 0) {
        out("0");
        return;
    }
    var tmp: [16]u8 = undefined;
    var n: usize = 0;
    var x = v;
    while (x > 0) : (x = x / 10) {
        tmp[n] = @intCast(u8, '0' + (x % 10));
        n += 1;
    }
    while (n > 0) {
        n -= 1;
        out(tmp[n .. n + 1]);
    }
}

fn argAt(argv: [*][*]u8, i: usize) []const u8 {
    const p: [*]const u8 = @ptrCast([*]const u8, argv[i]);
    var n: usize = 0;
    while (p[n] != 0) : (n += 1) {}
    return p[0..n];
}

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn findFrom(hay: []const u8, needle: []const u8, from: usize) usize {
    if (needle.len == 0) return from;
    if (from > hay.len) return hay.len;
    var i: usize = from;
    while (i + needle.len <= hay.len) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len) : (j += 1) {
            if (hay[i + j] != needle[j]) break;
        }
        if (j == needle.len) return i;
    }
    return hay.len;
}

fn isDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

fn parseU64(s: []const u8) ?u64 {
    if (s.len == 0) return null;
    var v: u64 = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (!isDigit(s[i])) return null;
        const digit: u64 = @intCast(u64, s[i] - 48);
        if (v > (@intCast(u64, 18446744073709551615) - digit) / 10) return null;
        v = v * 10 + digit;
    }
    return v;
}

fn parseI64(s: []const u8) ?i64 {
    if (s.len == 0) return null;
    var i: usize = 0;
    var neg: bool = false;
    if (s[0] == '-') {
        neg = true;
        i = 1;
    } else if (s[0] == '+') {
        i = 1;
    }
    if (i >= s.len) return null;
    var v: u64 = 0;
    const limit: u64 = @intCast(u64, 9223372036854775807);
    while (i < s.len) : (i += 1) {
        if (!isDigit(s[i])) return null;
        const digit: u64 = @intCast(u64, s[i] - 48);
        if (v > (limit - digit) / 10) return null;
        v = v * 10 + digit;
    }
    if (neg) return -@intCast(i64, v);
    return @intCast(i64, v);
}

fn parseHostPort(raw: []const u8) ?HostPort {
    if (raw.len == 0) return null;
    const colon = findFrom(raw, ":", 0);
    if (colon >= raw.len) return HostPort{ .host = raw, .port = 443 };
    if (colon == 0) return null;
    const p = parseU64(raw[colon + 1 ..]) orelse return null;
    if (p == 0 or p > 65535) return null;
    return HostPort{ .host = raw[0..colon], .port = @intCast(u16, p) };
}

fn mapTls(e: tls.TlsError) Err {
    if (e == error.CertificateExpired) return Err.CertificateExpired;
    if (e == error.CertificateNotYetValid) return Err.CertificateNotYetValid;
    if (e == error.UnknownIssuer) return Err.UnknownIssuer;
    if (e == error.HostnameMismatch) return Err.HostnameMismatch;
    if (e == error.BadSignature) return Err.BadSignature;
    if (e == error.ChainTooLong) return Err.ChainTooLong;
    if (e == error.UnsupportedAlgorithm) return Err.UnsupportedAlgorithm;
    if (e == error.UnsupportedVersion) return Err.UnsupportedVersion;
    if (e == error.UnsupportedSuite) return Err.UnsupportedSuite;
    if (e == error.UnsupportedGroup) return Err.UnsupportedGroup;
    if (e == error.BadConfig) return Err.BadConfig;
    if (e == error.HandshakeFailed) return Err.HandshakeFailed;
    if (e == error.Corrupt) return Err.Corrupt;
    if (e == error.AuthenticationFailed) return Err.AuthenticationFailed;
    if (e == error.RecordTooLarge) return Err.RecordTooLarge;
    if (e == error.Closed) return Err.Closed;
    if (e == error.AppTooLarge) return Err.AppTooLarge;
    if (e == error.OutputTooSmall) return Err.OutputTooSmall;
    if (e == error.BadAction) return Err.BadAction;
    if (e == error.WeakPublicKey) return Err.WeakPublicKey;
    if (e == error.InvalidPrivateKey) return Err.InvalidPrivateKey;
    if (e == error.InvalidPublicKey) return Err.InvalidPublicKey;
    return Err.TlsInternal;
}

fn fail(e: Err) noreturn {
    var cert: bool = false;
    var name: []const u8 = "TlsInternal";
    if (e == Err.Time) {
        cert = true;
        name = "time";
    } else if (e == Err.CertificateExpired) {
        cert = true;
        name = "CertificateExpired";
    } else if (e == Err.CertificateNotYetValid) {
        cert = true;
        name = "CertificateNotYetValid";
    } else if (e == Err.UnknownIssuer) {
        cert = true;
        name = "UnknownIssuer";
    } else if (e == Err.HostnameMismatch) {
        cert = true;
        name = "HostnameMismatch";
    } else if (e == Err.BadSignature) {
        cert = true;
        name = "BadSignature";
    } else if (e == Err.ChainTooLong) {
        cert = true;
        name = "ChainTooLong";
    } else if (e == Err.UnsupportedAlgorithm) {
        cert = true;
        name = "UnsupportedAlgorithm";
    } else if (e == Err.BadArgs) {
        name = "BadArgs";
    } else if (e == Err.DnsFailed) {
        name = "DnsFailed";
    } else if (e == Err.ConnectFailed) {
        name = "ConnectFailed";
    } else if (e == Err.Timeout) {
        name = "Timeout";
    } else if (e == Err.StoreRead) {
        name = "StoreRead";
    } else if (e == Err.StoreCorrupt) {
        name = "StoreCorrupt";
    } else if (e == Err.OutOfMemory) {
        name = "OutOfMemory";
    } else if (e == Err.UnsupportedVersion) {
        name = "UnsupportedVersion";
    } else if (e == Err.UnsupportedSuite) {
        name = "UnsupportedSuite";
    } else if (e == Err.UnsupportedGroup) {
        name = "UnsupportedGroup";
    } else if (e == Err.BadConfig) {
        name = "BadConfig";
    } else if (e == Err.HandshakeFailed) {
        name = "HandshakeFailed";
    } else if (e == Err.Corrupt) {
        name = "Corrupt";
    } else if (e == Err.AuthenticationFailed) {
        name = "AuthenticationFailed";
    } else if (e == Err.RecordTooLarge) {
        name = "RecordTooLarge";
    } else if (e == Err.Closed) {
        name = "Closed";
    } else if (e == Err.AppTooLarge) {
        name = "AppTooLarge";
    } else if (e == Err.OutputTooSmall) {
        name = "OutputTooSmall";
    } else if (e == Err.BadAction) {
        name = "BadAction";
    } else if (e == Err.WeakPublicKey) {
        name = "WeakPublicKey";
    } else if (e == Err.InvalidPrivateKey) {
        name = "InvalidPrivateKey";
    } else if (e == Err.InvalidPublicKey) {
        name = "InvalidPublicKey";
    }
    if (cert) out("cert: ") else out("tls: ");
    out(name);
    if (g_session_live) {
        const a = tls.tlsLastAlert(&g_session);
        if (a.seen) {
            var abuf: [64]u8 = undefined;
            const an = tls.tlsAlertText(a, abuf[0..]);
            out(" alert=");
            out(abuf[0..an]);
            out(" level=");
            outU32(@intCast(u32, a.level));
            out(" code=");
            outU32(@intCast(u32, a.code));
            out(" flight=");
            outU32(@intCast(u32, a.flight));
        }
    }
    out("\n");
    std.os.exit(1);
}

fn waitRead(fd: i32, ms: u32) Err!void {
    var fds: net.fd_set = undefined;
    net.fdZero(@ptrCast(*u8, &fds));
    net.fdSet(fd, @ptrCast(*u8, &fds));
    const sr = net.select(fd + 1, @ptrCast(*u8, &fds), null, null, @intCast(i32, ms));
    if (sr == 0) return Err.Timeout;
    if (sr < 0) return Err.ConnectFailed;
}

fn waitWrite(fd: i32, ms: u32) Err!void {
    var fds: net.fd_set = undefined;
    net.fdZero(@ptrCast(*u8, &fds));
    net.fdSet(fd, @ptrCast(*u8, &fds));
    const sr = net.select(fd + 1, null, @ptrCast(*u8, &fds), null, @intCast(i32, ms));
    if (sr == 0) return Err.Timeout;
    if (sr < 0) return Err.ConnectFailed;
}

fn transRecvSome(tr: *Trans, buf: []u8) Err!usize {
    if (buf.len == 0) return 0;
    if (tr.mode == .replay) {
        if (tr.pos >= tr.data.len) {
            tr.closed = true;
            return 0;
        }
        var n = tr.data.len - tr.pos;
        if (n > buf.len) n = buf.len;
        var i: usize = 0;
        while (i < n) : (i += 1) buf[i] = tr.data[tr.pos + i];
        tr.pos += n;
        return n;
    }
    while (true) {
        try waitRead(tr.fd, IO_TIMEOUT_MS);
        var sock: net.Socket = tr.fd;
        const n = net.recvNonBlocking(&sock, buf) catch |e| {
            if (e == error.WouldBlock) continue;
            return Err.ConnectFailed;
        };
        return n;
    }
}

fn transSendAll(tr: *Trans, data: []const u8) Err!void {
    if (tr.mode == .replay) return;
    var sent: usize = 0;
    while (sent < data.len) {
        try waitWrite(tr.fd, IO_TIMEOUT_MS);
        var sock: net.Socket = tr.fd;
        const n = net.sendNonBlocking(&sock, data[sent..]) catch |e| {
            if (e == error.WouldBlock) continue;
            return Err.ConnectFailed;
        };
        if (n == 0) return Err.ConnectFailed;
        sent += n;
    }
}

fn initTls(host: []const u8, now_unix: i64, seed: u64, trust_mode: tls.TrustMode) void {
    g_rng = rand.xoshiroInit(seed);
    var cfg = tls.TlsConfig{
        .hostname = host,
        .store = &g_store,
        .rng = &g_rng,
        .now_unix = now_unix,
        .min_version = tls.TLS_VERSION_12,
        .max_version = tls.TLS_VERSION_13,
        .trust_mode = trust_mode,
        .alpn_h2 = false,
        .prefer_chacha20 = false,
        .offer_aes256 = false,
        .offer_pq = true,
        .x509_policy = .{
            .require_ca = true,
            .enforce_path_len = true,
            .enforce_key_usage = true,
            .enforce_eku = true,
            .enforce_name_constraints = false,
        },
    };
    tls.tlsInit(&g_session, &cfg);
    g_session_live = true;
}

fn handshake(tr: *Trans) Err!void {
    var outbuf: [tls.TLS_MAX_WIRE_RECORD + 64]u8 = undefined;
    var inbuf: [tls.TLS_MAX_WIRE_RECORD]u8 = undefined;
    var act = tls.tlsStep(&g_session, "", outbuf[0..]) catch |e| return mapTls(e);
    var guard: usize = 0;
    while (true) {
        guard += 1;
        if (guard > 100000) return Err.HandshakeFailed;
        switch (act) {
            .send => |bytes| {
                try transSendAll(tr, bytes);
                act = tls.tlsStep(&g_session, "", outbuf[0..]) catch |e| return mapTls(e);
            },
            .recv => {
                const n = try transRecvSome(tr, inbuf[0..]);
                if (n == 0) return Err.HandshakeFailed;
                act = tls.tlsStep(&g_session, inbuf[0..n], outbuf[0..]) catch |e| return mapTls(e);
            },
            .wait => {
                const n = try transRecvSome(tr, inbuf[0..]);
                if (n == 0) return Err.HandshakeFailed;
                act = tls.tlsStep(&g_session, inbuf[0..n], outbuf[0..]) catch |e| return mapTls(e);
            },
            .established => return,
            .closed => return Err.HandshakeFailed,
            else => return Err.HandshakeFailed,
        }
    }
}

fn replayHandshake(raw: []const u8) Err!void {
    var outbuf: [tls.TLS_MAX_WIRE_RECORD + 64]u8 = undefined;
    const first = tls.tlsStep(&g_session, "", outbuf[0..]) catch |e| return mapTls(e);
    switch (first) {
        .send => {},
        else => return Err.BadAction,
    }
    var pos: usize = 0;
    var established: bool = false;
    while (pos < raw.len or !established) {
        var input: []const u8 = "";
        if (pos < raw.len) {
            var take: usize = raw.len - pos;
            if (take > 4096) take = 4096;
            input = raw[pos .. pos + take];
            pos += take;
        }
        const act = tls.tlsStep(&g_session, input, outbuf[0..]) catch |e| return mapTls(e);
        switch (act) {
            .established => established = true,
            .closed => {
                if (!established) return Err.Closed;
            },
            else => {},
        }
        if (established and pos >= raw.len) break;
    }
    if (!established) return Err.HandshakeFailed;
}

fn currentUnix() i64 {
    const now = time.wallClockUnix();
    if (now > 0 and rootca.timeGate(now)) return now;
    var buf: [4096]u8 = undefined;
    var ar = std.arena.init(buf[0..]);
    var servers: [2][]const u8 = undefined;
    servers[0] = "pool.ntp.org";
    servers[1] = "time.windows.com";
    var cfg = time_sync.TimeSyncConfig{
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

fn loadStore(store_path: []const u8, use_file: bool) Err!void {
    if (use_file) {
        const raw = filemod.readAll(&g_store_arena, store_path) catch return Err.StoreRead;
        x509.trustStoreLoad(&g_store_arena, raw, &g_store) catch |e| {
            if (e == error.OutOfMemory) return Err.OutOfMemory;
            return Err.StoreCorrupt;
        };
        return;
    }
    rootca.loadStore(&g_store_arena, &g_store) catch |e| {
        if (e == error.OutOfMemory) return Err.OutOfMemory;
        return Err.StoreCorrupt;
    };
}

fn readReplay(path: []const u8) Err![]const u8 {
    const fd = std.io.fileOpen(path, false) orelse return Err.BadArgs;
    var n: usize = 0;
    while (n < g_replay_buf.len) {
        const r = std.io.fileRead(fd, g_replay_buf[n..]);
        if (r == 0) break;
        n += r;
    }
    std.io.fileClose(fd);
    if (n == 0) return Err.BadArgs;
    return g_replay_buf[0..n];
}

fn writeHello(path: []const u8) Err!void {
    const fd = std.io.fileOpen(path, true) orelse return Err.BadArgs;
    std.io.fileWrite(fd, g_hello_buf[0..g_hello_len]);
    std.io.fileClose(fd);
}

var g_hello_len: usize = 0;

fn dumpHello(host: []const u8, seed: u64) Err!void {
    initTls(host, 0, seed, .ca);
    const act = tls.tlsStep(&g_session, "", g_hello_buf[0..]) catch |e| return mapTls(e);
    switch (act) {
        .send => |bytes| {
            var i: usize = 0;
            while (i < bytes.len) : (i += 1) g_hello_buf[i] = bytes[i];
            g_hello_len = bytes.len;
        },
        else => return Err.BadAction,
    }
}

fn openSocket(hp: HostPort) Err!Trans {
    const ip = net.resolve(hp.host) catch return Err.DnsFailed;
    const fd = net.tcpSocket() catch return Err.ConnectFailed;
    net.connectToIp(fd, ip, hp.port, CONNECT_TIMEOUT_MS) catch |e| {
        net.close(fd);
        if (e == error.Timeout) return Err.Timeout;
        return Err.ConnectFailed;
    };
    return Trans{ .mode = .socket, .fd = fd, .data = "", .pos = 0, .closed = false };
}

fn versionToken(v: u16) []const u8 {
    if (v == tls.TLS_VERSION_13) return "TLS1.3";
    return "TLS1.2";
}

fn groupToken(g: u16) []const u8 {
    if (g == 0x11EC) return "x25519mlkem768";
    if (g == 0x11EB) return "secp256r1mlkem768";
    return "classical";
}

fn sigToken(scheme: u16) ?[]const u8 {
    if (scheme == 0x0403) return "ecdsa-p256";
    if (scheme == 0x0503) return "ecdsa-p384";
    if (scheme == 0x0401) return "rsa-pkcs1";
    if (scheme == 0x0804) return "rsa-pss";
    if (scheme == 0x0805) return "rsa-pss";
    if (scheme == 0x0904) return "mldsa44";
    if (scheme == 0x0905) return "mldsa65";
    if (scheme == 0x0906) return "mldsa87";
    if (scheme == 0x0911) return "slhdsa-sha2-128s";
    if (scheme == 0x0912) return "slhdsa-sha2-128f";
    if (scheme == 0x0913) return "slhdsa-sha2-192s";
    if (scheme == 0x0914) return "slhdsa-sha2-192f";
    if (scheme == 0x0915) return "slhdsa-sha2-256s";
    if (scheme == 0x0916) return "slhdsa-sha2-256f";
    if (scheme == 0x0917) return "slhdsa-shake-128s";
    if (scheme == 0x0918) return "slhdsa-shake-128f";
    if (scheme == 0x0919) return "slhdsa-shake-192s";
    if (scheme == 0x091A) return "slhdsa-shake-192f";
    if (scheme == 0x091B) return "slhdsa-shake-256s";
    if (scheme == 0x091C) return "slhdsa-shake-256f";
    return null;
}

fn report(json: bool) Err!void {
    const ver = versionToken(g_session.version);
    const grp = groupToken(g_session.peer_group);
    const sig = sigToken(tls.peerCertSigAlg(&g_session)) orelse return Err.UnsupportedAlgorithm;
    const fb: []const u8 = if (tls.fallbackUsed(&g_session)) "true" else "false";
    if (json) {
        out("{\"version\":\"");
        out(ver);
        out("\",\"group\":\"");
        out(grp);
        out("\",\"cert_sig\":\"");
        out(sig);
        out("\",\"fallback\":");
        out(fb);
        out("}\n");
    } else {
        out("version=");
        out(ver);
        out("\n");
        out("group=");
        out(grp);
        out("\n");
        out("cert_sig=");
        out(sig);
        out("\n");
        out("fallback=");
        out(fb);
        out("\n");
    }
}

fn printUsage() void {
    out("usage: z98tls --probe <host[:port]> [--port N] [--store <path>]\n");
    out("              [--clock <unix>] [--trust=ca|tofu] [--json]\n");
    out("       z98tls --probe <host> --replay <server.bin> --seed <u64>\n");
    out("              [--store <path>] [--clock <unix>] [--trust=ca|tofu] [--json]\n");
    out("       z98tls --probe <host> --seed <u64> --dump-hello <file>\n");
}

fn run(argc: usize, argv: [*][*]u8) Err!void {
    var i: usize = 1;
    while (i < argc) : (i += 1) {
        const a = argAt(argv, i);
        if (eqBytes(a, "-h") or eqBytes(a, "--help")) {
            printUsage();
            return;
        }
    }

    var probe: []const u8 = "";
    var have_probe: bool = false;
    var json: bool = false;
    var store_path: []const u8 = "";
    var have_store: bool = false;
    var now_unix: i64 = 0;
    var have_clock: bool = false;
    var port: u16 = 443;
    var have_port: bool = false;
    var seed: u64 = DEFAULT_SEED;
    var have_seed: bool = false;
    var replay_path: []const u8 = "";
    var have_replay: bool = false;
    var dump_path: []const u8 = "";
    var have_dump: bool = false;
    var trust_mode: tls.TrustMode = .ca;

    i = 1;
    while (i < argc) : (i += 1) {
        const a = argAt(argv, i);
        if (eqBytes(a, "--probe")) {
            have_probe = true;
            if (i + 1 < argc) {
                const nxt = argAt(argv, i + 1);
                if (nxt.len > 0 and nxt[0] != '-') {
                    i += 1;
                    probe = argAt(argv, i);
                }
            }
        } else if (eqBytes(a, "--trust=ca")) {
            trust_mode = .ca;
        } else if (eqBytes(a, "--trust=tofu")) {
            trust_mode = .tofu;
        } else if (eqBytes(a, "--trust")) {
            i += 1;
            if (i >= argc) return Err.BadArgs;
            const mode = argAt(argv, i);
            if (eqBytes(mode, "ca")) {
                trust_mode = .ca;
            } else if (eqBytes(mode, "tofu")) {
                trust_mode = .tofu;
            } else {
                return Err.BadArgs;
            }
        } else if (eqBytes(a, "--json")) {
            json = true;
        } else if (eqBytes(a, "--store")) {
            i += 1;
            if (i >= argc) return Err.BadArgs;
            store_path = argAt(argv, i);
            have_store = true;
        } else if (eqBytes(a, "--clock")) {
            i += 1;
            if (i >= argc) return Err.BadArgs;
            now_unix = parseI64(argAt(argv, i)) orelse return Err.BadArgs;
            have_clock = true;
        } else if (eqBytes(a, "--port")) {
            i += 1;
            if (i >= argc) return Err.BadArgs;
            const p = parseU64(argAt(argv, i)) orelse return Err.BadArgs;
            if (p == 0 or p > 65535) return Err.BadArgs;
            port = @intCast(u16, p);
            have_port = true;
        } else if (eqBytes(a, "--seed")) {
            i += 1;
            if (i >= argc) return Err.BadArgs;
            seed = parseU64(argAt(argv, i)) orelse return Err.BadArgs;
            have_seed = true;
        } else if (eqBytes(a, "--replay")) {
            i += 1;
            if (i >= argc) return Err.BadArgs;
            replay_path = argAt(argv, i);
            have_replay = true;
        } else if (eqBytes(a, "--dump-hello")) {
            i += 1;
            if (i >= argc) return Err.BadArgs;
            dump_path = argAt(argv, i);
            have_dump = true;
        } else if (have_probe and probe.len == 0 and a.len > 0 and a[0] != '-') {
            probe = a;
        } else {
            return Err.BadArgs;
        }
    }

    if (!have_probe or probe.len == 0) return Err.BadArgs;
    if (have_replay and have_dump) return Err.BadArgs;
    var hp = parseHostPort(probe) orelse return Err.BadArgs;
    if (have_port) hp.port = port;
    if (!have_seed) seed = DEFAULT_SEED;

    try loadStore(store_path, have_store);

    if (have_dump) {
        try dumpHello(hp.host, seed);
        try writeHello(dump_path);
        return;
    }

    if (!have_clock) {
        now_unix = currentUnix();
    }
    if (now_unix <= 0) return Err.Time;
    if (!rootca.timeGate(now_unix)) return Err.Time;

    if (have_replay) {
        const raw = try readReplay(replay_path);
        initTls(hp.host, now_unix, seed, trust_mode);
        try replayHandshake(raw);
        try report(json);
        return;
    }

    var tr = try openSocket(hp);
    if (!have_seed) {
        seed = @intCast(u64, now_unix) ^ time.highRes() ^ @intCast(u64, tr.fd);
    }
    initTls(hp.host, now_unix, seed, trust_mode);
    handshake(&tr) catch |e| {
        net.close(tr.fd);
        return e;
    };
    try report(json);
    net.close(tr.fd);
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    _ = net.init();
    run(@intCast(usize, argc), argv) catch |e| {
        net.cleanup();
        fail(e);
    };
    net.cleanup();
    std.os.exit(0);
}
