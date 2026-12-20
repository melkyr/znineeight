// stdlib_tls13_aes256_xmod — STDLIB std_tls TLS 1.3 AES-256-GCM-SHA384 (Task 9B).
//
// A canned server flight was captured from a local OpenSSL 3.0.22
// `s_server -tls1_3 -ciphersuites TLS_AES_256_GCM_SHA384` using the committed
// localhost certificate (RSA, RSA-PSS-SHA384 CertificateVerify) and the
// deterministic client seed. Replaying the same seed reproduces the exact
// ClientHello / Finished bytes, so the transcript, SHA-384 key schedule,
// record keys and secrets are pinned.
//
// Asserts:
//   - suite 0x1302; SHA-384 transcript hash length 48; key length 32; fixed IV
//     length 12; the CertificateVerify body length (260, RSA-PSS-SHA384).
//   - exact early/handshake/master + four traffic secrets and record keys/IVs
//     (verified independently against the OpenSSL key log).
//   - exact ClientHello (offers 0x1302 only when offer_aes256=true) and client
//     Finished bytes, and the server application plaintext.
//   - offer_aes256=false keeps the classical 1.3-only ClientHello (two suites)
//     and does not offer 0x1302; a server that selects the unadvertised 0x1302
//     fails closed with UnsupportedSuite.
//
// GREEN (contract): deterministic byte-exact stdout `tls 1.3 aes256 handshake ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const x509 = @import("std_x509.zig");
const d = @import("data.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn ckBytes(got: []const u8, want: []const u8, what: []const u8) void {
    ck(got.len == want.len, what);
    var i: usize = 0;
    while (i < got.len and i < want.len) : (i += 1) {
        ck(got[i] == want[i], what);
    }
}

var g_store_arena_buf: [65536]u8 = undefined;
var g_session: tls.TlsSession = undefined;

fn copyInto(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[i] = src[i];
}

fn load16(in: []const u8, off: usize) u16 {
    return (@intCast(u16, in[off]) << 8) | @intCast(u16, in[off + 1]);
}

// Locate the ClientHello cipher-suite vector: 5-byte record header + 4-byte
// handshake header, then legacy_version(2) + random(32) + session_id.
fn suiteVector(raw: []const u8, out: *[]const u8) bool {
    if (raw.len < 9 + 38) return false;
    const body = raw[9..];
    const sid_len = @intCast(usize, body[34]);
    var pos: usize = 35 + sid_len;
    if (pos + 2 > body.len) return false;
    const suites_len = @intCast(usize, load16(body, pos));
    pos += 2;
    if (suites_len % 2 != 0 or pos + suites_len > body.len) return false;
    out.* = body[pos .. pos + suites_len];
    return true;
}

fn suiteCount(raw: []const u8) usize {
    var v: []const u8 = "";
    if (!suiteVector(raw, &v)) return 0;
    return v.len / 2;
}

fn suiteOffered(raw: []const u8, want: u16) bool {
    var v: []const u8 = "";
    if (!suiteVector(raw, &v)) return false;
    var i: usize = 0;
    while (i + 1 < v.len) : (i += 2) {
        if (load16(v, i) == want) return true;
    }
    return false;
}

fn drive() !void {
    var server_buf: [tls.TLS_HANDSHAKE_MAX]u8 = undefined;
    ck(d.server_raw.len <= server_buf.len, "server transcript fits");
    copyInto(server_buf[0..d.server_raw.len], d.server_raw[0..]);

    var arena = std.arena.init(g_store_arena_buf[0..]);
    var store: x509.TrustStore = undefined;
    x509.trustStoreLoad(&arena, d.store_bin[0..], &store) catch @panic("store load");

    var rng = rand.xoshiroInit(d.seed);
    var cfg = tls.TlsConfig{
        .hostname = d.hostname[0..],
        .store = &store,
        .rng = &rng,
        .now_unix = d.now_unix,
        .min_version = tls.TLS_VERSION_13,
        .max_version = tls.TLS_VERSION_13,
        .trust_mode = .ca,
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
    tls.tlsInit(&g_session, &cfg);

    var out: [8192]u8 = undefined;
    var sends: usize = 0;

    const first = try tls.tlsStep(&g_session, "", out[0..]);
    switch (first) {
        .send => |bytes| {
            sends += 1;
            ckBytes(bytes, d.client_hello[0..], "client hello bytes");
            ck(suiteOffered(bytes, 0x1302), "0x1302 offered");
            ck(suiteCount(bytes) == 3, "three 1.3 suites offered");
        },
        else => return error.BadAction,
    }

    var pos: usize = 0;
    var established: bool = false;
    var app_buf: [tls.TLS_MAX_RECORD]u8 = undefined;
    var app_len: usize = 0;

    while (pos < d.server_raw.len or !established) {
        var input: []const u8 = "";
        if (pos < d.server_raw.len) {
            var take: usize = 97;
            if (take > d.server_raw.len - pos) take = d.server_raw.len - pos;
            input = server_buf[pos .. pos + take];
            pos += take;
        }

        const act = try tls.tlsStep(&g_session, input, out[0..]);
        var waiting: bool = false;
        switch (act) {
            .send => |bytes| {
                sends += 1;
                if (sends == 2) ckBytes(bytes, d.client_flight[0..], "client finished bytes");
            },
            .recv => |_| waiting = true,
            .wait => |_| waiting = true,
            .established => established = true,
            .closed => {
                if (!established) return error.Closed;
            },
            else => {},
        }

        var rd: [tls.TLS_MAX_RECORD]u8 = undefined;
        const n = tls.tlsRead(&g_session, rd[0..]) catch |e| return e;
        if (n > tls.TLS_MAX_RECORD - app_len) return error.AppTooLarge;
        copyInto(app_buf[app_len .. app_len + n], rd[0..n]);
        app_len += n;

        if (waiting and pos >= d.server_raw.len and !established) return error.HandshakeFailed;
        if (established and pos >= d.server_raw.len) break;
    }

    ck(sends == 2, "two client sends");
    ck(established, "established");
    ck(g_session.version == tls.TLS_VERSION_13, "negotiated version");
    ck(g_session.suite == tls.CipherSuite.tls13_aes_256_gcm_sha384, "negotiated suite 0x1302");
    ck(tls.suiteHashLen(g_session.suite) == 48, "transcript hash length 48");
    ck(tls.suiteKeyLen(g_session.suite) == 32, "record key length 32");
    ck(tls.suiteFixedIvLen(g_session.suite) == 12, "fixed IV length 12");
    ck(g_session.peer_cert_verify_len == d.cert_verify_len, "certificate verify body length");
    ck(g_session.early_secret.len == 48, "secret storage 48");
    ckBytes(app_buf[0..app_len], d.app_plain[0..], "application plaintext");
    ckBytes(g_session.early_secret[0..48], d.early_secret[0..], "early secret");
    ckBytes(g_session.handshake_secret[0..48], d.handshake_secret[0..], "handshake secret");
    ckBytes(g_session.master_secret[0..48], d.master_secret[0..], "master secret");
    ckBytes(g_session.client_hs_secret[0..48], d.client_hs_secret[0..], "client hs traffic");
    ckBytes(g_session.server_hs_secret[0..48], d.server_hs_secret[0..], "server hs traffic");
    ckBytes(g_session.client_app_secret[0..48], d.client_app_secret[0..], "client app traffic");
    ckBytes(g_session.server_app_secret[0..48], d.server_app_secret[0..], "server app traffic");
    ckBytes(g_session.client_key[0..32], d.client_key[0..], "client key");
    ckBytes(g_session.server_key[0..32], d.server_key[0..], "server key");
    ckBytes(g_session.client_iv[0..12], d.client_iv[0..], "client iv");
    ckBytes(g_session.server_iv[0..12], d.server_iv[0..], "server iv");
}

// offer_aes256=false must keep the pre-9B 1.3-only ClientHello: exactly the two
// original TLS 1.3 suites, no 0x1302.
fn checkClassicalOffer() void {
    var rng = rand.xoshiroInit(d.seed);
    var arena = std.arena.init(g_store_arena_buf[0..]);
    var store: x509.TrustStore = undefined;
    x509.trustStoreLoad(&arena, d.store_bin[0..], &store) catch @panic("store load");

    var cfg = tls.TlsConfig{
        .hostname = d.hostname[0..],
        .store = &store,
        .rng = &rng,
        .now_unix = d.now_unix,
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
    const act = tls.tlsStep(&g_session, "", out[0..]) catch @panic("classical hello");
    switch (act) {
        .send => |bytes| {
            ck(!suiteOffered(bytes, 0x1302), "0x1302 not offered when disabled");
            ck(suiteCount(bytes) == 2, "classical two-suite ClientHello");
        },
        else => @panic("classical hello action"),
    }
}

// Feed a server flight until the client rejects it, requiring an exact error.
fn feedExpectError(raw: []const u8, want: tls.TlsError, what: []const u8) void {
    var out: [8192]u8 = undefined;
    var pos: usize = 0;
    while (pos < raw.len) {
        var take: usize = 97;
        if (take > raw.len - pos) take = raw.len - pos;
        const act = tls.tlsStep(&g_session, raw[pos .. pos + take], out[0..]) catch |e| {
            ck(e == want, what);
            return;
        };
        _ = act;
        pos += take;
    }
    _ = tls.tlsStep(&g_session, "", out[0..]) catch |e| {
        ck(e == want, what);
        return;
    };
    @panic(what);
}

// offer_aes256=false: a server that selects 0x1302 picked a suite the client
// never advertised. The captured flight (valid for offer_aes256=true) must be
// rejected at the ServerHello with UnsupportedSuite, not accepted and then
// fail later for an unrelated transcript reason.
fn checkUnadvertisedAes256() void {
    var rng = rand.xoshiroInit(d.seed);
    var arena = std.arena.init(g_store_arena_buf[0..]);
    var store: x509.TrustStore = undefined;
    x509.trustStoreLoad(&arena, d.store_bin[0..], &store) catch @panic("store load");

    var cfg = tls.TlsConfig{
        .hostname = d.hostname[0..],
        .store = &store,
        .rng = &rng,
        .now_unix = d.now_unix,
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
    const act = tls.tlsStep(&g_session, "", out[0..]) catch @panic("unadvertised hello");
    switch (act) {
        .send => |bytes| ck(!suiteOffered(bytes, 0x1302), "0x1302 not offered when disabled"),
        else => @panic("unadvertised hello action"),
    }
    feedExpectError(d.server_raw[0..], error.UnsupportedSuite, "unadvertised aes256 selected");
}

pub fn main() void {
    checkClassicalOffer();
    checkUnadvertisedAes256();
    drive() catch @panic("tls 1.3 aes256 handshake");

    if (g_fail == 0) {
        std.io.write("tls 1.3 aes256 handshake ok\n");
    } else {
        std.io.write("tls 1.3 aes256 handshake FAIL\n");
    }
}
