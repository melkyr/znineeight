// stdlib_tls_p521_xmod — STDLIB P-521 ECDH + ECDSA-SHA512 TLS fixture (Task 32Bb).
//
// Pins:
//   - TLS 1.3 ClientHello offers supported group secp521r1 (0x0019), a 133-byte
//     key share, and signature scheme ecdsa_secp521r1_sha512 (0x0603)
//   - synthetic TLS 1.3 handshake selecting secp521r1 completes
//   - captured OpenSSL TLS 1.3 handshake using a P-521 cert/ECDSA-SHA512
//   - captured OpenSSL TLS 1.2 handshake using P-521 ECDHE + ECDSA-SHA512 SKE
//
// GREEN (contract): deterministic byte-exact stdout `tls p521 ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const x509 = @import("std_x509.zig");
const fx = @import("../stdlib_tls_hrr_xmod/fixture.zig");
const d12 = @import("p521_tls12_data.zig");
const d13 = @import("p521_tls13_data.zig");

const group_secp521r1: u16 = 0x0019;
const sig_ecdsa_sha512: u16 = 0x0603;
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

fn load16(in: []const u8, off: usize) usize {
    return (@intCast(usize, in[off]) << 8) | @intCast(usize, in[off + 1]);
}

fn load24(in: []const u8, off: usize) usize {
    return (@intCast(usize, in[off]) << 16) |
        (@intCast(usize, in[off + 1]) << 8) |
        @intCast(usize, in[off + 2]);
}

fn recordHandshake(record: []const u8) []const u8 {
    return record[5 .. 5 + load16(record, 3)];
}

fn findExtension(msg: []const u8, ext_want: u16, out: []u8, out_len: *usize) bool {
    if (msg.len < 4 or msg[0] != 1) return false;
    const hlen = load24(msg, 1);
    if (4 + hlen > msg.len) return false;
    const body = msg[4 .. 4 + hlen];
    if (body.len < 35) return false;
    var pos: usize = 34;
    const sid_len = @intCast(usize, body[pos]);
    pos += 1;
    if (pos + sid_len + 2 > body.len) return false;
    pos += sid_len;
    const suites_len = @intCast(usize, load16(body, pos));
    pos += 2 + suites_len;
    if (pos + 1 > body.len) return false;
    const comp_len = @intCast(usize, body[pos]);
    pos += 1 + comp_len;
    if (pos + 2 > body.len) return false;
    const ext_total = @intCast(usize, load16(body, pos));
    pos += 2;
    if (pos + ext_total > body.len) return false;
    const end = pos + ext_total;
    while (pos + 4 <= end) {
        const t = load16(body, pos);
        const l = @intCast(usize, load16(body, pos + 2));
        pos += 4;
        if (pos + l > end) return false;
        if (t == ext_want) {
            if (l > out.len) return false;
            copyInto(out[0..l], body[pos .. pos + l]);
            out_len.* = l;
            return true;
        }
        pos += l;
    }
    return false;
}

fn vectorHas16(v: []const u8, want: u16) bool {
    if (v.len < 2) return false;
    const inner = @intCast(usize, load16(v, 0));
    if (2 + inner > v.len) return false;
    var pos: usize = 2;
    while (pos + 1 < 2 + inner) : (pos += 2) {
        if (load16(v, pos) == want) return true;
    }
    return false;
}

fn sigAlgOffered(msg: []const u8, want: u16) bool {
    var buf: [512]u8 = undefined;
    var n: usize = 0;
    if (!findExtension(msg, 0x000d, buf[0..], &n)) return false;
    return vectorHas16(buf[0..n], want);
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

fn checkTls13Synthetic() void {
    startClientTls13() catch @panic("start tls13");
    var groups_buf: [64]u8 = undefined;
    var groups_len: usize = 0;
    ck(findExtension(g_ch1_msg[0..g_ch1_msg_len], 0x000a, groups_buf[0..], &groups_len), "groups extension");
    ck(vectorHas16(groups_buf[0..groups_len], group_secp521r1), "ch1 offers p521 group");
    ck(sigAlgOffered(g_ch1_msg[0..g_ch1_msg_len], sig_ecdsa_sha512), "ch1 offers ecdsa_sha512");
    var share: [133]u8 = undefined;
    ck(fx.clientKeyShare(g_ch1_msg[0..g_ch1_msg_len], group_secp521r1, share[0..]), "ch1 p521 share");
    ck(share[0] == 0x04, "p521 share prefix");

    g_server_rng = rand.xoshiroInit(0x0A0B0C0D);
    const flight = fx.buildFlight(g_flight[0..], &g_server_rng, fx.SuiteKind.sha256,
        group_secp521r1, g_ch1_msg[0..g_ch1_msg_len], "", "", true) catch @panic("p521 flight");
    feedEstablished(flight) catch @panic("p521 tls13 establish");
    ck(g_session.version == tls.TLS_VERSION_13, "tls13 version");
    ck(g_session.suite == fx.suiteEnum(fx.SuiteKind.sha256), "tls13 suite");
    ck(g_session.peer_group == group_secp521r1, "tls13 p521 selected");
    ck(tls.peerCertSigAlg(&g_session) == sig_slh_sha2_128f, "tls13 cert sig");
}

fn checkTls13Captured() void {
    var arena = std.arena.init(g_store_arena_buf[0..]);
    var store: x509.TrustStore = undefined;
    x509.trustStoreLoad(&arena, d13.store_bin[0..], &store) catch @panic("store load 13");
    g_rng = rand.xoshiroInit(d13.seed);
    var cfg = tls.TlsConfig{
        .hostname = d13.hostname[0..],
        .store = &store,
        .rng = &g_rng,
        .now_unix = d13.now_unix,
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
    var sends: usize = 0;
    const first = tls.tlsStep(&g_session, "", out[0..]) catch @panic("p521 tls13 hello");
    switch (first) {
        .send => |bytes| {
            sends += 1;
            ck(eqBytes(bytes, d13.client_hello[0..]), "p521 tls13 client hello bytes");
        },
        else => @panic("p521 tls13 hello action"),
    }
    var pos: usize = 0;
    var established = false;
    var app_buf: [tls.TLS_MAX_RECORD]u8 = undefined;
    var app_len: usize = 0;
    const raw = d13.server_raw[0..];
    while (pos < raw.len or !established) {
        var input: []const u8 = "";
        if (pos < raw.len) {
            var take: usize = 97;
            if (take > raw.len - pos) take = raw.len - pos;
            input = raw[pos .. pos + take];
            pos += take;
        }
        const act = tls.tlsStep(&g_session, input, out[0..]) catch @panic("p521 tls13 step");
        var waiting = false;
        switch (act) {
            .send => |bytes| {
                sends += 1;
                if (sends == 2) ck(eqBytes(bytes, d13.client_flight[0..]), "p521 tls13 client flight bytes");
            },
            .recv => |_| waiting = true,
            .wait => |_| waiting = true,
            .established => established = true,
            .closed => @panic("p521 tls13 closed"),
            else => {},
        }
        var rd: [tls.TLS_MAX_RECORD]u8 = undefined;
        const n = tls.tlsRead(&g_session, rd[0..]) catch @panic("p521 tls13 read");
        if (n > 0) {
            ck(app_len + n <= app_buf.len, "p521 tls13 app fits");
            copyInto(app_buf[app_len .. app_len + n], rd[0..n]);
            app_len += n;
        }
        if (waiting and pos >= raw.len and !established) @panic("p521 tls13 stuck");
        if (established and pos >= raw.len) break;
    }
    ck(sends == 2 and established, "p521 tls13 established");
    ck(g_session.version == tls.TLS_VERSION_13, "p521 tls13 version");
    ck(g_session.suite == tls.CipherSuite.tls13_aes_128_gcm_sha256, "p521 tls13 suite");
    ck(g_session.peer_group == group_secp521r1, "p521 tls13 peer group");
    ck(tls.peerCertSigAlg(&g_session) == sig_ecdsa_sha512, "p521 tls13 cert sig ecdsa_sha512");
    ck(eqBytes(g_session.early_secret[0..32], d13.early_secret[0..]), "p521 tls13 early secret");
    ck(eqBytes(g_session.handshake_secret[0..32], d13.handshake_secret[0..]), "p521 tls13 handshake secret");
    ck(eqBytes(g_session.master_secret[0..32], d13.master_secret[0..]), "p521 tls13 master secret");
    ck(app_len == d13.app_plain.len and eqBytes(app_buf[0..app_len], d13.app_plain[0..]), "p521 tls13 app plain");
}

fn checkTls12Captured() void {
    var arena = std.arena.init(g_store_arena_buf[0..]);
    var store: x509.TrustStore = undefined;
    x509.trustStoreLoad(&arena, d12.store_bin[0..], &store) catch @panic("store load 12");
    g_rng = rand.xoshiroInit(d12.seed);
    var cfg = tls.TlsConfig{
        .hostname = d12.hostname[0..],
        .store = &store,
        .rng = &g_rng,
        .now_unix = d12.now_unix,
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
    var sends: usize = 0;
    const first = tls.tlsStep(&g_session, "", out[0..]) catch @panic("p521 tls12 hello");
    switch (first) {
        .send => |bytes| {
            sends += 1;
            ck(eqBytes(bytes, d12.client_hello[0..]), "p521 tls12 client hello bytes");
        },
        else => @panic("p521 tls12 hello action"),
    }
    const raw = d12.server_raw[0..];
    var pos: usize = 0;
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
        const act = tls.tlsStep(&g_session, input, out[0..]) catch @panic("p521 tls12 step");
        var waiting = false;
        switch (act) {
            .send => |bytes| {
                sends += 1;
                if (sends == 2) ck(eqBytes(bytes, d12.client_flight[0..]), "p521 tls12 client flight bytes");
            },
            .recv => |_| waiting = true,
            .wait => |_| waiting = true,
            .established => established = true,
            .closed => @panic("p521 tls12 closed"),
            else => {},
        }
        var rd: [tls.TLS_MAX_RECORD]u8 = undefined;
        const n = tls.tlsRead(&g_session, rd[0..]) catch @panic("p521 tls12 read");
        if (n > 0) {
            ck(app_len + n <= app_buf.len, "p521 tls12 app fits");
            copyInto(app_buf[app_len .. app_len + n], rd[0..n]);
            app_len += n;
        }
        if (waiting and pos >= raw.len and !established) @panic("p521 tls12 stuck");
        if (established and pos >= raw.len) break;
    }
    ck(sends == 2 and established, "p521 tls12 established");
    ck(g_session.version == tls.TLS_VERSION_12, "p521 tls12 version");
    ck(g_session.peer_group == group_secp521r1, "p521 tls12 peer group");
    ck(g_session.pre_master_len == 66, "p521 tls12 premaster len");
    ck(tls.peerCertSigAlg(&g_session) == sig_ecdsa_sha512, "p521 tls12 ske ecdsa_sha512");
    ck(app_len == d12.app_plain.len and eqBytes(app_buf[0..app_len], d12.app_plain[0..]), "p521 tls12 app plain");
}

pub fn main() void {
    fx.initIdentity(0);
    checkTls13Synthetic();
    checkTls13Captured();
    checkTls12Captured();
    if (g_fail == 0) {
        std.io.write("tls p521 ok\n");
    } else {
        std.io.write("tls p521 FAIL\n");
    }
}
