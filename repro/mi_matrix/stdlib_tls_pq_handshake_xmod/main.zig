// stdlib_tls_pq_handshake_xmod — STDLIB std_tls PQ TLS 1.3 negotiation (Task 11A).
//
// Drives the client with offer_pq=true against a synthetic server flight built
// by pq_fixture.zig:
//   - X25519MLKEM768 (0x11EC) with 1216-byte client / 1120-byte server shares
//   - SecP256r1MLKEM768 (0x11EB) with 1249-byte client / 1153-byte server shares
//   - an SLH-DSA-SHA2-128f certificate SPKI and CertificateVerify (0x0912)
//   - malformed ML-KEM ciphertext length, all-zero X25519/P-256 shares
//   - every PQ CertificateVerify codepoint routes to the right algorithm branch
//   - the certificate-chain list bound
//
// GREEN (contract): deterministic byte-exact stdout `tls pq handshake ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const pq = @import("pq_fixture.zig");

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

fn runHybrid(group: u16, seed: u64) !void {
    try startClient(seed, tls.TLS_VERSION_13, tls.TLS_VERSION_13, true);
    var cs: [1249]u8 = undefined;
    ck(pq.clientShare(g_ch[0..g_ch_len], group, cs[0..]), "client hybrid share present");
    g_server_rng = rand.xoshiroInit(seed ^ 0x5A5A5A5A);
    const raw = try pq.buildFlight(g_ch[0..g_ch_len], &g_server_rng, group,
        sig_slh_sha2_128f, true, false);
    try feed(raw, 97);
    ck(g_session.version == tls.TLS_VERSION_13, "tls13");
    ck(g_session.peer_group == group, "hybrid group selected");
    ck(!tls.fallbackUsed(&g_session), "no fallback");
    ck(tls.peerCertSigAlg(&g_session) == sig_slh_sha2_128f, "cert sig slhdsa-sha2-128f");
    ck(g_session.peer_key.kind == 0x21, "peer key kind slh");
    ck(g_session.peer_key.slhdsa_pub_len == 32, "peer slh key length");
    ck(g_session.peer_cert_verify_len > 0, "certificate verify body");
}

fn runShareNegatives() !void {
    // X25519MLKEM768 server share that carries only the 1088-byte ciphertext.
    var short: [1088]u8 = undefined;
    var i: usize = 0;
    while (i < short.len) : (i += 1) short[i] = 0;
    var raw_buf: [2048]u8 = undefined;
    try startClient(1, tls.TLS_VERSION_13, tls.TLS_VERSION_13, true);
    var n = pq.buildServerHelloRecord(raw_buf[0..], group_x25519_mlkem768, short[0..], pq.randomBytes());
    expectError(raw_buf[0..n], error.HandshakeFailed, "short mlkem ciphertext");

    // X25519 low-order point: all-zero ECDHE share.
    var zero_x: [1120]u8 = undefined;
    i = 0;
    while (i < zero_x.len) : (i += 1) zero_x[i] = 0;
    try startClient(2, tls.TLS_VERSION_13, tls.TLS_VERSION_13, true);
    n = pq.buildServerHelloRecord(raw_buf[0..], group_x25519_mlkem768, zero_x[0..], pq.randomBytes());
    expectError(raw_buf[0..n], error.HandshakeFailed, "zero x25519 share");

    // P-256 point with valid length/prefix but not on the curve.
    var zero_p: [1153]u8 = undefined;
    i = 0;
    while (i < zero_p.len) : (i += 1) zero_p[i] = 0;
    zero_p[0] = 0x04;
    try startClient(3, tls.TLS_VERSION_13, tls.TLS_VERSION_13, true);
    n = pq.buildServerHelloRecord(raw_buf[0..], group_secp256r1_mlkem768, zero_p[0..], pq.randomBytes());
    expectError(raw_buf[0..n], error.HandshakeFailed, "zero p256 point");

    // P-256 share truncated by one byte.
    try startClient(4, tls.TLS_VERSION_13, tls.TLS_VERSION_13, true);
    n = pq.buildServerHelloRecord(raw_buf[0..], group_secp256r1_mlkem768, zero_p[0..1152], pq.randomBytes());
    expectError(raw_buf[0..n], error.HandshakeFailed, "short p256 share");
}

fn runCodepoints() !void {
    const schemes = [_]u16{
        0x0904, 0x0905, 0x0906,
        0x0911, 0x0913, 0x0914, 0x0915, 0x0916,
        0x0917, 0x0918, 0x0919, 0x091A, 0x091B, 0x091C,
        0x0907,
    };
    var idx: usize = 0;
    while (idx < schemes.len) : (idx += 1) {
        try startClient(0x100 + idx, tls.TLS_VERSION_13, tls.TLS_VERSION_13, true);
        g_server_rng = rand.xoshiroInit(0x200 + idx);
        const raw = try pq.buildFlight(g_ch[0..g_ch_len], &g_server_rng,
            group_x25519_mlkem768, schemes[idx], false, false);
        expectError(raw, error.UnsupportedAlgorithm, "pq cv codepoint routing");
    }
}

fn runChainBound() !void {
    try startClient(0x999, tls.TLS_VERSION_13, tls.TLS_VERSION_13, true);
    g_server_rng = rand.xoshiroInit(0x999);
    const raw = try pq.buildFlight(g_ch[0..g_ch_len], &g_server_rng,
        group_x25519_mlkem768, sig_slh_sha2_128f, false, true);
    expectError(raw, error.ChainTooLong, "certificate chain bound");
}

pub fn main() void {
    pq.initIdentity();
    runHybrid(group_x25519_mlkem768, 0x11EC) catch @panic("x25519mlkem768");
    runHybrid(group_secp256r1_mlkem768, 0x11EB) catch @panic("secp256r1mlkem768");
    runShareNegatives() catch @panic("share negatives");
    runCodepoints() catch @panic("codepoints");
    runChainBound() catch @panic("chain bound");
    if (g_fail == 0) {
        std.io.write("tls pq handshake ok\n");
    } else {
        std.io.write("tls pq handshake FAIL\n");
    }
}
