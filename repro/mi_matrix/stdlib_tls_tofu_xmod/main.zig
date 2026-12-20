// stdlib_tls_tofu_xmod — STDLIB std_tls TLS TOFU trust (P5-M4D Task 6).
//
// Exercises TrustMode.tofu against a self-issued leaf whose store is empty:
//   - no cert yet: tlsPeerFingerprintSha256 false, tlsPeerNotAfter 0,
//     peer_cert_valid false
//   - valid CertificateVerify completes a TLS 1.3 handshake with an empty store
//   - the reported SHA-256 matches SHA-256(leaf DER), peer_cert_valid is true,
//     and tlsPeerNotAfter is the leaf notAfter
//   - a second peer certificate produces a different fingerprint (mismatch)
//   - an expired leaf still completes under .tofu; the caller can compare
//     tlsPeerNotAfter with its clock and warn
//   - a re-sealed allowed-scheme (RSA-PSS) CertificateVerify with a tampered
//     signature still fails closed under .tofu (TOFU replaces chain trust,
//     never key possession)
//
// GREEN (contract): deterministic byte-exact stdout below, RUNRC=0.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const crypto = @import("std_crypto.zig");
const x509 = @import("std_x509.zig");
const fx = @import("../stdlib_tls_hrr_xmod/fixture.zig");
const rsa_pss = @import("../stdlib_tls13_auth_xmod/rsa_pss_data.zig");

const group_x25519: u16 = 0x001D;
const leaf_not_after: i64 = 1893456000; // 2030-01-01T00:00:00Z

var g_fail: u32 = 0;
var g_session: tls.TlsSession = undefined;
var g_rng: rand.Xoshiro256 = undefined;
var g_server_rng: rand.Xoshiro256 = undefined;
var g_rsa_rng: rand.Xoshiro256 = undefined;

var g_ch1_msg: [8192]u8 = undefined;
var g_ch1_msg_len: usize = 0;
var g_flight: [131072]u8 = undefined;

var g_empty_anchors: [1]x509.TrustAnchor = undefined;
var g_empty_store: x509.TrustStore = undefined;
var g_leaf_fp: [32]u8 = undefined;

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

fn bytesEqual(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn load16(in: []const u8, off: usize) usize {
    return (@intCast(usize, in[off]) << 8) | @intCast(usize, in[off + 1]);
}

fn recordHandshake(record: []const u8) []const u8 {
    return record[5 .. 5 + load16(record, 3)];
}

fn sha256Of(data: []const u8, out: *[32]u8) void {
    var h = crypto.sha256Init();
    crypto.sha256Update(&h, data);
    crypto.sha256Final(&h, out);
}

fn startSynthetic(now_unix: i64) !void {
    g_rng = rand.xoshiroInit(0x0BADF00D);
    var cfg = tls.TlsConfig{
        .hostname = fx.hostname[0..],
        .store = &g_empty_store,
        .rng = &g_rng,
        .now_unix = now_unix,
        .min_version = tls.TLS_VERSION_13,
        .max_version = tls.TLS_VERSION_13,
        .trust_mode = .tofu,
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
    tls.tlsInit(&g_session, &cfg);
    var out: [8192]u8 = undefined;
    const act = try tls.tlsStep(&g_session, "", out[0..]);
    switch (act) {
        .send => |bytes| {
            const msg = recordHandshake(bytes);
            ck(msg.len <= g_ch1_msg.len, "client hello fits");
            copyInto(g_ch1_msg[0..msg.len], msg);
            g_ch1_msg_len = msg.len;
        },
        else => return error.BadAction,
    }
}

fn buildSyntheticFlight() ![]const u8 {
    g_server_rng = rand.xoshiroInit(0x0A0B0C0D);
    return fx.buildFlight(g_flight[0..], &g_server_rng, fx.SuiteKind.sha256,
        group_x25519, g_ch1_msg[0..g_ch1_msg_len], "", "", true);
}

fn feedEstablished(raw: []const u8, chunk: usize) !void {
    var out: [8192]u8 = undefined;
    var pos: usize = 0;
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
            .closed => return error.Closed,
            else => {},
        }
        if (waiting and pos >= raw.len and !established) return error.HandshakeFailed;
        if (established and pos >= raw.len) return;
    }
    if (!established) return error.HandshakeFailed;
}

fn runSyntheticValid() !void {
    try startSynthetic(fx.now_unix);

    var fp: [32]u8 = undefined;
    ck(!tls.tlsPeerFingerprintSha256(&g_session, &fp), "no cert fingerprint");
    ck(tls.tlsPeerNotAfter(&g_session) == 0, "no cert not_after");
    ck(!g_session.peer_cert_valid, "no peer cert");

    const flight = try buildSyntheticFlight();
    try feedEstablished(flight, 97);

    ck(g_session.version == tls.TLS_VERSION_13, "tofu tls13");
    ck(g_session.peer_cert_valid, "tofu peer cert valid");

    var want: [32]u8 = undefined;
    sha256Of(fx.leaf_der[0..fx.leaf_der_len], &want);
    var got: [32]u8 = undefined;
    ck(tls.tlsPeerFingerprintSha256(&g_session, &got), "tofu fingerprint present");
    ck(bytesEqual(got[0..], want[0..]), "tofu fingerprint match");
    ck(tls.tlsPeerNotAfter(&g_session) == leaf_not_after, "tofu not_after");
    copyInto(g_leaf_fp[0..], got[0..]);
}

fn runSyntheticExpired() !void {
    const now: i64 = 1900000000;
    try startSynthetic(now);
    const flight = try buildSyntheticFlight();
    try feedEstablished(flight, 97);

    ck(g_session.peer_cert_valid, "expired peer cert parsed");
    ck(tls.tlsPeerNotAfter(&g_session) == leaf_not_after, "expired not_after");
    ck(tls.tlsPeerNotAfter(&g_session) < now, "expired warn clock");
    var got: [32]u8 = undefined;
    ck(tls.tlsPeerFingerprintSha256(&g_session, &got), "expired fingerprint");
    ck(bytesEqual(got[0..], g_leaf_fp[0..]), "expired fingerprint stable");
}

fn driveRsa(raw: []const u8) !void {
    g_rsa_rng = rand.xoshiroInit(rsa_pss.seed);
    var cfg = tls.TlsConfig{
        .hostname = rsa_pss.hostname[0..],
        .store = &g_empty_store,
        .rng = &g_rsa_rng,
        .now_unix = rsa_pss.now_unix,
        .min_version = tls.TLS_VERSION_13,
        .max_version = tls.TLS_VERSION_13,
        .trust_mode = .tofu,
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
    tls.tlsInit(&g_session, &cfg);

    var out: [8192]u8 = undefined;
    const first = try tls.tlsStep(&g_session, "", out[0..]);
    switch (first) {
        .send => |_| {},
        else => return error.BadAction,
    }

    var pos: usize = 0;
    var established = false;
    while (pos < raw.len or !established) {
        var input: []const u8 = "";
        if (pos < raw.len) {
            var take: usize = 97;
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
            .closed => return error.Closed,
            else => {},
        }
        if (waiting and pos >= raw.len and !established) return error.HandshakeFailed;
        if (established and pos >= raw.len) return;
    }
    if (!established) return error.HandshakeFailed;
}

fn runRsaValidAndMismatch() !void {
    try driveRsa(rsa_pss.server_raw[0..]);
    ck(g_session.peer_cert_valid, "rsa peer cert valid");
    var fp: [32]u8 = undefined;
    ck(tls.tlsPeerFingerprintSha256(&g_session, &fp), "rsa fingerprint present");
    ck(tls.tlsPeerNotAfter(&g_session) > 0, "rsa not_after");
    ck(!bytesEqual(fp[0..], g_leaf_fp[0..]), "fingerprint mismatch");
}

fn expandLabel(secret: []const u8, label: []const u8, out: []u8) void {
    if (secret.len != 32) @panic("expand secret");
    var info: [128]u8 = undefined;
    var n: usize = 0;
    info[n] = @intCast(u8, out.len >> 8);
    n += 1;
    info[n] = @intCast(u8, out.len & 0xFF);
    n += 1;
    info[n] = @intCast(u8, 6 + label.len);
    n += 1;
    copyInto(info[n .. n + 6], "tls13 ");
    n += 6;
    copyInto(info[n .. n + label.len], label);
    n += label.len;
    info[n] = 0;
    n += 1;
    const prk: *const [32]u8 = @ptrCast(*const [32]u8, secret.ptr);
    crypto.hkdfExpand(prk, info[0..n], out) catch @panic("hkdf expand");
}

// Re-seal the captured RSA-PSS server flight with one CertificateVerify
// signature byte flipped. The scheme stays allowed (PSS); only the signature
// is invalid, so the handshake must still fail closed under .tofu.
fn tamperCertVerify(src: []const u8, dst: []u8) []const u8 {
    copyInto(dst[0..src.len], src);
    const suite = tls.CipherSuite.tls13_aes_128_gcm_sha256;
    var key: [16]u8 = undefined;
    var iv: [12]u8 = undefined;
    expandLabel(rsa_pss.server_hs_secret[0..], "key", key[0..]);
    expandLabel(rsa_pss.server_hs_secret[0..], "iv", iv[0..]);

    var pt: [tls.TLS_MAX_PLAINTEXT_RECORD + 1]u8 = undefined;
    var pos: usize = 0;
    var seq: u64 = 0;
    var found = false;
    while (pos + 5 <= src.len) {
        const typ = dst[pos];
        const len: usize = (@intCast(usize, dst[pos + 3]) << 8) | @intCast(usize, dst[pos + 4]);
        const total = 5 + len;
        if (pos + total > src.len) @panic("record bounds");
        if (typ == 0x17) {
            const rec = dst[pos + 5 .. pos + 5 + len];
            const this_seq = seq;
            seq += 1;
            const pn = tls.unprotectRecord13(suite, key[0..], iv[0..], this_seq, rec, pt[0..]) catch @panic("unprotect record");
            if (pn >= 5 and pt[pn - 1] == 0x16 and pt[0] == 0x0f) {
                const scheme: u16 = (@intCast(u16, pt[4]) << 8) | @intCast(u16, pt[5]);
                if (scheme != 0x0804 and scheme != 0x0805) @panic("not an allowed scheme");
                const sig_len: usize = (@intCast(usize, pt[6]) << 8) | @intCast(usize, pt[7]);
                if (8 + sig_len != pn - 1) @panic("certificate verify length");
                pt[8 + sig_len - 1] ^= 0x01;
                const sealed = tls.protectRecord13(suite, key[0..], iv[0..], this_seq, 0x16, pt[0 .. pn - 1], rec) catch @panic("protect record");
                if (sealed != len) @panic("sealed record length");
                found = true;
            }
            if (found) break;
        }
        pos += total;
    }
    if (!found) @panic("no certificate verify");
    return dst[0..src.len];
}

fn runRsaInvalidCertVerify() !void {
    var tampered: [tls.TLS_HANDSHAKE_MAX]u8 = undefined;
    const raw = tamperCertVerify(rsa_pss.server_raw[0..], tampered[0..]);
    driveRsa(raw) catch |e| {
        ck(e == error.HandshakeFailed, "invalid certificate verify");
        ck(g_session.peer_cert_valid, "invalid cv leaf parsed");
        var fp: [32]u8 = undefined;
        ck(tls.tlsPeerFingerprintSha256(&g_session, &fp), "invalid cv fingerprint");
        std.io.write("tls tofu invalid cv tampered pss\n");
        return;
    };
    @panic("invalid certificate verify");
}

pub fn main() void {
    fx.initIdentity(0);
    g_empty_store = x509.TrustStore{ .anchors = g_empty_anchors[0..0] };

    runSyntheticValid() catch @panic("tofu valid");
    runSyntheticExpired() catch @panic("tofu expired");
    runRsaValidAndMismatch() catch @panic("tofu rsa valid");
    runRsaInvalidCertVerify() catch @panic("tofu invalid cv");

    if (g_fail == 0) {
        std.io.write("tls tofu ok\n");
    } else {
        std.io.write("tls tofu FAIL\n");
    }
}
