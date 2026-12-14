// stdlib_tls_pq_fallback_xmod — STDLIB std_tls classical fallback (Task 11A).
//
// With offer_pq=true the client offers both RFC 10024 hybrid key shares plus a
// classical X25519 share. This fixture drives a server that selects X25519:
// the handshake completes, fallbackUsed() is true, and the PQ certificate /
// CertificateVerify path still authenticates the peer. A TLS 1.2 ServerHello
// carrying the RFC 8446 downgrade sentinel must abort. A ClientHello built with
// offer_pq=false must not contain any hybrid key share.
//
// GREEN (contract): deterministic byte-exact stdout `tls pq fallback ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const pq = @import("../stdlib_tls_pq_handshake_xmod/pq_fixture.zig");

const group_x25519: u16 = 0x001D;
const group_x25519_mlkem768: u16 = 0x11EC;
const group_secp256r1_mlkem768: u16 = 0x11EB;
const sig_slh_sha2_128f: u16 = 0x0912;

var g_fail: u32 = 0;
var g_session: tls.TlsSession = undefined;
var g_rng: rand.Xoshiro256 = undefined;
var g_server_rng: rand.Xoshiro256 = undefined;
var g_ch: [8192]u8 = undefined;
var g_ch_len: usize = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn copyInto(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[i] = src[i];
}

fn startClient(seed: u64, minv: u16, maxv: u16, offer_pq: bool) !void {
    g_rng = rand.xoshiroInit(seed);
    var cfg = tls.TlsConfig{
        .hostname = pq.hostname[0..],
        .store = pq.trustStore(),
        .rng = &g_rng,
        .now_unix = pq.now_unix,
        .min_version = minv,
        .max_version = maxv,
        .trust_mode = .ca,
        .alpn_h2 = false,
        .prefer_chacha20 = false,
        .offer_aes256 = false,
        .offer_pq = offer_pq,
        .x509_policy = .{
            .require_ca = true,
            .enforce_path_len = true,
            .enforce_key_usage = true,
            .enforce_eku = true,
            .enforce_name_constraints = false,
        },
    };
    tls.tlsInit(&g_session, &cfg);
    var out: [8192]u8 = undefined;
    const act = try tls.tlsStep(&g_session, "", out[0..]);
    switch (act) {
        .send => |bytes| {
            ck(bytes.len <= g_ch.len, "client hello fits");
            copyInto(g_ch[0..bytes.len], bytes);
            g_ch_len = bytes.len;
        },
        else => return error.BadAction,
    }
}

fn feed(raw: []const u8, chunk: usize) !void {
    var pos: usize = 0;
    var out: [8192]u8 = undefined;
    var established = false;
    while (pos < raw.len or !established) {
        var input: []const u8 = "";
        if (pos < raw.len) {
            var take: usize = chunk;
            if (take > raw.len - pos) take = raw.len - pos;
            input = raw[pos .. pos + take];
            pos += take;
        }
        const act = try tls.tlsStep(&g_session, input, out[0..]);
        var waiting = false;
        switch (act) {
            .send => |_| {},
            .recv => |_| waiting = true,
            .wait => |_| waiting = true,
            .established => established = true,
            .closed => {
                if (!established) return error.Closed;
            },
            else => {},
        }
        if (waiting and pos >= raw.len and !established) return error.HandshakeFailed;
        if (established and pos >= raw.len) break;
    }
    if (!established) return error.HandshakeFailed;
}

fn expectError(raw: []const u8, want: tls.TlsError, what: []const u8) void {
    feed(raw, 97) catch |e| {
        ck(e == want, what);
        return;
    };
    @panic(what);
}

fn buildTls12SentinelHello(out: []u8) usize {
    const sentinel = [_]u8{ 0x44, 0x4F, 0x57, 0x4E, 0x47, 0x52, 0x44, 0x01 };
    var msg: [128]u8 = undefined;
    var n: usize = 4;
    msg[n] = 0x03;
    msg[n + 1] = 0x03;
    n += 2;
    var i: usize = 0;
    while (i < 32) : (i += 1) msg[n + i] = @intCast(u8, 0x30 + i);
    n += 32;
    i = 0;
    while (i < 8) : (i += 1) msg[4 + 2 + 24 + i] = sentinel[i];
    msg[n] = 0; // session id
    n += 1;
    msg[n] = 0xC0;
    msg[n + 1] = 0x2F;
    n += 2;
    msg[n] = 0; // compression
    n += 1;
    msg[n] = 0;
    msg[n + 1] = 0; // extensions
    n += 2;
    msg[0] = 2; // ServerHello
    msg[1] = 0;
    msg[2] = 0;
    msg[3] = @intCast(u8, n - 4);
    out[0] = tls.content_handshake;
    out[1] = 0x03;
    out[2] = 0x03;
    out[3] = 0;
    out[4] = @intCast(u8, n);
    copyInto(out[5 .. 5 + n], msg[0..n]);
    return 5 + n;
}

pub fn main() void {
    pq.initIdentity();

    // Classical fallback inside TLS 1.3: server picks X25519.
    startClient(0x7701, tls.TLS_VERSION_13, tls.TLS_VERSION_13, true) catch @panic("start");
    var cs: [1249]u8 = undefined;
    ck(pq.clientShare(g_ch[0..g_ch_len], group_x25519_mlkem768, cs[0..]), "hybrid share offered");
    ck(pq.clientShare(g_ch[0..g_ch_len], group_secp256r1_mlkem768, cs[0..]), "second hybrid share offered");
    g_server_rng = rand.xoshiroInit(0x7702);
    const raw = pq.buildFlight(g_ch[0..g_ch_len], &g_server_rng, group_x25519,
        sig_slh_sha2_128f, true, false) catch @panic("flight");
    feed(raw, 97) catch @panic("fallback handshake");
    ck(g_session.version == tls.TLS_VERSION_13, "fallback tls13");
    ck(g_session.peer_group == group_x25519, "classical group selected");
    ck(tls.fallbackUsed(&g_session), "fallback flagged");
    ck(tls.peerCertSigAlg(&g_session) == sig_slh_sha2_128f, "pq cert sig in fallback");

    // Downgrade sentinel in a TLS 1.2 ServerHello must abort at ServerHello.
    startClient(0x7703, tls.TLS_VERSION_12, tls.TLS_VERSION_13, true) catch @panic("start sentinel");
    var hello: [256]u8 = undefined;
    const hlen = buildTls12SentinelHello(hello[0..]);
    expectError(hello[0..hlen], error.HandshakeFailed, "downgrade sentinel abort");
    ck(g_session.state == .RecvServerHello, "aborted at server hello");

    // offer_pq=false keeps the classical ClientHello (no hybrid key shares).
    startClient(0x7704, tls.TLS_VERSION_13, tls.TLS_VERSION_13, false) catch @panic("start classical");
    var no_share: [1249]u8 = undefined;
    ck(!pq.clientShare(g_ch[0..g_ch_len], group_x25519_mlkem768, no_share[0..]), "no hybrid share when off");
    ck(!pq.clientShare(g_ch[0..g_ch_len], group_secp256r1_mlkem768, no_share[0..]), "no p256 hybrid share when off");

    if (g_fail == 0) {
        std.io.write("tls pq fallback ok\n");
    } else {
        std.io.write("tls pq fallback FAIL\n");
    }
}
