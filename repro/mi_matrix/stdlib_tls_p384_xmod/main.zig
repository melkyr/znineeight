// stdlib_tls_p384_xmod — STDLIB P-384 keygen/ECDH + TLS 1.3/1.2 group (Task 32Ba).
//
// Pins:
//   - std_ecc.p384Generate/p384Ecdh: deterministic keygen, uncompressed 97-byte
//     public serialization, cross-ECDH symmetry, known G*1 ECDH vector, invalid
//     private/public rejection
//   - TLS 1.3 ClientHello offers a secp384r1 key share and completes a synthetic
//     TLS 1.3 handshake selecting secp384r1
//   - TLS 1.2 captured OpenSSL handshake selecting secp384r1 (ClientKeyExchange
//     carries the 97-byte point; premaster is 48 bytes)
//
// GREEN (contract): deterministic byte-exact stdout `tls p384 ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const ecc = @import("std_ecc.zig");
const rand = @import("std_rand.zig");
const x509 = @import("std_x509.zig");
const fx = @import("../stdlib_tls_hrr_xmod/fixture.zig");
const d = @import("p384_tls12_data.zig");

const group_secp384r1: u16 = 0x0018;
const sig_slh_sha2_128f: u16 = 0x0912;

var g_fail: u32 = 0;
var g_session: tls.TlsSession = undefined;
var g_rng: rand.Xoshiro256 = undefined;
var g_server_rng: rand.Xoshiro256 = undefined;
var g_ch1_msg: [8192]u8 = undefined;
var g_ch1_msg_len: usize = 0;
var g_flight: [131072]u8 = undefined;
var g_store_arena_buf: [32768]u8 = undefined;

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

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn hexNib(c: u8) u8 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'f') return c - 'a' + 10;
    return c - 'A' + 10;
}

fn unhex(s: []const u8, out: []u8) void {
    var i: usize = 0;
    while (i < out.len) : (i += 1) {
        out[i] = (hexNib(s[i * 2]) << 4) | hexNib(s[i * 2 + 1]);
    }
}

fn load16(in: []const u8, off: usize) usize {
    return (@intCast(usize, in[off]) << 8) | @intCast(usize, in[off + 1]);
}

fn recordHandshake(record: []const u8) []const u8 {
    return record[5 .. 5 + load16(record, 3)];
}

fn checkEcc() void {
    const g_hex = "04aa87ca22be8b05378eb1c71ef320ad746e1d3b628ba79b9859f741e082542a385502f25dbf55296c3a545e3872760ab73617de4a96262c6f5d9e98bf9292dc29f8f41dbd289a147ce9da3113b5f0b8c00a60b1ce1d7e819d7a431d7c90ea0e5f";
    const gx_hex = "aa87ca22be8b05378eb1c71ef320ad746e1d3b628ba79b9859f741e082542a385502f25dbf55296c3a545e3872760ab7";
    var g: [97]u8 = undefined;
    var gx: [48]u8 = undefined;
    unhex(g_hex, g[0..]);
    unhex(gx_hex, gx[0..]);
    var priv1: [48]u8 = undefined;
    var i: usize = 0;
    while (i < 48) : (i += 1) priv1[i] = 0;
    priv1[47] = 1;
    var shared: [48]u8 = undefined;
    ecc.p384Ecdh(&priv1, &g, &shared) catch @panic("p384 ecdh G");
    ck(eqBytes(shared[0..], gx[0..]), "p384 G*1 shared");

    var bad_priv: [48]u8 = undefined;
    i = 0;
    while (i < 48) : (i += 1) bad_priv[i] = 0;
    var saw = false;
    ecc.p384Ecdh(&bad_priv, &g, &shared) catch |e| {
        ck(e == error.InvalidPrivateKey, "p384 zero priv");
        saw = true;
    };
    ck(saw, "p384 zero priv rejected");

    var bad_pub: [97]u8 = undefined;
    i = 0;
    while (i < 97) : (i += 1) bad_pub[i] = 0;
    saw = false;
    ecc.p384Ecdh(&priv1, &bad_pub, &shared) catch |e| {
        ck(e == error.InvalidPublicKey, "p384 bad pub");
        saw = true;
    };
    ck(saw, "p384 bad pub rejected");

    var rng1 = rand.xoshiroInit(0x123456789abcdef0);
    var rng2 = rand.xoshiroInit(0x123456789abcdef0);
    var rng3 = rand.xoshiroInit(0x0fedcba987654321);
    var priv_a: [48]u8 = undefined;
    var priv_a2: [48]u8 = undefined;
    var pub_a: [97]u8 = undefined;
    var pub_a2: [97]u8 = undefined;
    var priv_b: [48]u8 = undefined;
    var pub_b: [97]u8 = undefined;
    ecc.p384Generate(&rng1, &priv_a, &pub_a);
    ecc.p384Generate(&rng2, &priv_a2, &pub_a2);
    ecc.p384Generate(&rng3, &priv_b, &pub_b);
    ck(eqBytes(priv_a[0..], priv_a2[0..]), "p384 keygen deterministic priv");
    ck(eqBytes(pub_a[0..], pub_a2[0..]), "p384 keygen deterministic pub");
    ck(pub_a[0] == 0x04, "p384 pub uncompressed");
    ck(!eqBytes(priv_a[0..], priv_b[0..]), "p384 distinct keys");

    var ss1: [48]u8 = undefined;
    var ss2: [48]u8 = undefined;
    ecc.p384Ecdh(&priv_a, &pub_b, &ss1) catch @panic("p384 ecdh ab");
    ecc.p384Ecdh(&priv_b, &pub_a, &ss2) catch @panic("p384 ecdh ba");
    ck(eqBytes(ss1[0..], ss2[0..]), "p384 ecdh symmetry");
    var nonzero: u8 = 0;
    i = 0;
    while (i < 48) : (i += 1) nonzero |= ss1[i];
    ck(nonzero != 0, "p384 shared nonzero");
}

fn startClientTls13() !void {
    g_rng = rand.xoshiroInit(0x0123456789abcdef);
    var cfg = tls.TlsConfig{
        .hostname = fx.hostname[0..],
        .store = fx.trustStore(),
        .rng = &g_rng,
        .now_unix = fx.now_unix,
        .min_version = tls.TLS_VERSION_13,
        .max_version = tls.TLS_VERSION_13,
        .trust_mode = .ca,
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
            ck(msg.len <= g_ch1_msg.len, "ch1 fits");
            copyInto(g_ch1_msg[0..msg.len], msg);
            g_ch1_msg_len = msg.len;
        },
        else => return error.BadAction,
    }
}

fn feedEstablished(raw: []const u8) !void {
    var out: [8192]u8 = undefined;
    var pos: usize = 0;
    var established = false;
    while (pos < raw.len or !established) {
        var input: []const u8 = "";
        if (pos < raw.len) {
            var take: usize = 101;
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
        if (established and pos >= raw.len) break;
    }
    if (!established) return error.HandshakeFailed;
}

fn checkTls13() void {
    startClientTls13() catch @panic("start tls13");
    var share: [97]u8 = undefined;
    ck(fx.clientKeyShare(g_ch1_msg[0..g_ch1_msg_len], group_secp384r1, share[0..]), "ch1 p384 share");
    ck(share[0] == 0x04, "p384 share prefix");
    g_server_rng = rand.xoshiroInit(0x0A0B0C0D);
    const flight = fx.buildFlight(g_flight[0..], &g_server_rng, fx.SuiteKind.sha256,
        group_secp384r1, g_ch1_msg[0..g_ch1_msg_len], "", "", true) catch @panic("p384 flight");
    feedEstablished(flight) catch @panic("p384 tls13 establish");
    ck(g_session.version == tls.TLS_VERSION_13, "tls13 version");
    ck(g_session.suite == fx.suiteEnum(fx.SuiteKind.sha256), "tls13 suite");
    ck(g_session.peer_group == group_secp384r1, "tls13 p384 selected");
    ck(tls.peerCertSigAlg(&g_session) == sig_slh_sha2_128f, "tls13 cert sig");
}

fn checkTls12() void {
    var arena = std.arena.init(g_store_arena_buf[0..]);
    var store: x509.TrustStore = undefined;
    x509.trustStoreLoad(&arena, d.store_bin[0..], &store) catch @panic("store load");
    g_rng = rand.xoshiroInit(d.seed);
    var cfg = tls.TlsConfig{
        .hostname = d.hostname[0..],
        .store = &store,
        .rng = &g_rng,
        .now_unix = d.now_unix,
        .min_version = tls.TLS_VERSION_12,
        .max_version = tls.TLS_VERSION_12,
        .trust_mode = .ca,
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
    const first = tls.tlsStep(&g_session, "", out[0..]) catch @panic("tls12 hello");
    switch (first) {
        .send => |bytes| {
            ck(bytes.len == d.client_hello.len, "tls12 client hello len");
            ck(eqBytes(bytes, d.client_hello[0..]), "tls12 client hello bytes");
        },
        else => @panic("tls12 hello action"),
    }

    const raw = d.server_raw[0..];
    var pos: usize = 0;
    var sends: usize = 0;
    var established = false;
    var app_buf: [tls.TLS_MAX_RECORD]u8 = undefined;
    var app_len: usize = 0;
    while (pos < raw.len or !established) {
        var input: []const u8 = "";
        if (pos < raw.len) {
            var take: usize = 97;
            if (take > raw.len - pos) take = raw.len - pos;
            input = raw[pos .. pos + take];
            pos += take;
        }
        const act = tls.tlsStep(&g_session, input, out[0..]) catch @panic("tls12 step");
        var waiting = false;
        switch (act) {
            .send => |bytes| {
                sends += 1;
                if (sends == 2) {
                    ck(bytes.len == d.client_flight.len, "tls12 flight len");
                    ck(eqBytes(bytes, d.client_flight[0..]), "tls12 flight bytes");
                }
            },
            .recv => |_| waiting = true,
            .wait => |_| waiting = true,
            .established => established = true,
            .closed => @panic("tls12 closed"),
            else => {},
        }
        var rd: [tls.TLS_MAX_RECORD]u8 = undefined;
        const n = tls.tlsRead(&g_session, rd[0..]) catch @panic("tls12 read");
        if (n > 0) {
            ck(app_len + n <= app_buf.len, "app fits");
            copyInto(app_buf[app_len .. app_len + n], rd[0..n]);
            app_len += n;
        }
        if (waiting and pos >= raw.len and !established) @panic("tls12 stuck");
        if (established and pos >= raw.len) break;
    }
    ck(established, "tls12 established");
    ck(g_session.version == tls.TLS_VERSION_12, "tls12 version");
    ck(g_session.peer_group == group_secp384r1, "tls12 p384 group");
    ck(g_session.pre_master_len == 48, "tls12 p384 premaster len");
    ck(app_len == d.app_plain.len and eqBytes(app_buf[0..app_len], d.app_plain[0..]), "tls12 app plain");
}

pub fn main() void {
    fx.initIdentity(0);
    checkEcc();
    checkTls13();
    checkTls12();
    if (g_fail == 0) {
        std.io.write("tls p384 ok\n");
    } else {
        std.io.write("tls p384 FAIL\n");
    }
}
