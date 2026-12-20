// stdlib_tls12_hello_request_xmod — STDLIB TLS 1.2 HelloRequest rejection (Task 32Ba).
//
// Pins clean rejection (error.HandshakeFailed) of a TLS 1.2 HelloRequest:
//   - in the initial RecvServerHello state (plaintext handshake type 0)
//   - after Established (encrypted handshake type 0)
// Rejection must not mutate the running transcript or close the session.
//
// GREEN (contract): deterministic byte-exact stdout `tls12 hello request ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const x509 = @import("std_x509.zig");
const crypto = @import("std_crypto.zig");
const ecdsa_aes = @import("../stdlib_tls12_handshake_xmod/ecdsa_aes_data.zig");

var g_fail: u32 = 0;
var g_session: tls.TlsSession = undefined;
var g_rng: rand.Xoshiro256 = undefined;
var g_store_arena_buf: [32768]u8 = undefined;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn transcriptHash() [32]u8 {
    var h = g_session.transcript_sha256;
    var out: [32]u8 = undefined;
    crypto.sha256Final(&h, &out);
    return out;
}

fn startTls12(store: *x509.TrustStore) void {
    g_rng = rand.xoshiroInit(ecdsa_aes.seed);
    var cfg = tls.TlsConfig{
        .hostname = ecdsa_aes.hostname[0..],
        .store = store,
        .rng = &g_rng,
        .now_unix = ecdsa_aes.now_unix,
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
    const first = tls.tlsStep(&g_session, "", out[0..]) catch @panic("client hello");
    switch (first) {
        .send => |_| {},
        else => @panic("hello action"),
    }
}

fn checkBeforeServerHello(store: *x509.TrustStore) void {
    startTls12(store);
    const before = transcriptHash();
    const req = [_]u8{ tls.content_handshake, 0x03, 0x03, 0x00, 0x04, 0x00, 0x00, 0x00, 0x00 };
    var out: [8192]u8 = undefined;
    var saw = false;
    _ = tls.tlsStep(&g_session, req[0..], out[0..]) catch |e| {
        ck(e == error.HandshakeFailed, "hello request pre-sh");
        saw = true;
    };
    ck(saw, "hello request pre-sh rejected");
    ck(eqBytes(transcriptHash()[0..], before[0..]), "pre-sh transcript unchanged");
    ck(g_session.state == tls.HandshakeState.RecvServerHello, "pre-sh state unchanged");
    ck(!g_session.closed, "pre-sh not closed");
}

fn establish(store: *x509.TrustStore) void {
    startTls12(store);
    const raw = ecdsa_aes.server_raw[0..];
    var out: [8192]u8 = undefined;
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
        const act = tls.tlsStep(&g_session, input, out[0..]) catch @panic("step");
        var waiting = false;
        switch (act) {
            .send => |_| {},
            .recv => |_| waiting = true,
            .wait => |_| waiting = true,
            .established => established = true,
            .closed => @panic("closed"),
            else => {},
        }
        if (waiting and pos >= raw.len and !established) @panic("stuck");
        if (established and pos >= raw.len) break;
    }
    ck(established, "established");
}

fn checkEstablished(store: *x509.TrustStore) void {
    establish(store);
    const before = transcriptHash();
    const req_msg = [_]u8{ 0x00, 0x00, 0x00, 0x00 };
    var protected: [tls.TLS_MAX_WIRE_RECORD]u8 = undefined;
    var framed: [tls.TLS_MAX_WIRE_RECORD + tls.RECORD_HEADER_LEN]u8 = undefined;
    const klen = tls.suiteKeyLen(g_session.suite);
    const ivlen = tls.suiteFixedIvLen(g_session.suite);
    const pn = tls.protectRecord(g_session.suite, g_session.server_key[0..klen],
        g_session.server_iv[0..ivlen], g_session.read_seq, tls.content_handshake,
        tls.TLS_VERSION_12, req_msg[0..], protected[0..]) catch @panic("protect req");
    const flen = tls.encodeRecord(tls.content_handshake, tls.TLS_VERSION_12,
        protected[0..pn], framed[0..]) catch @panic("encode req");

    var out: [8192]u8 = undefined;
    var saw = false;
    _ = tls.tlsStep(&g_session, framed[0..flen], out[0..]) catch |e| {
        ck(e == error.HandshakeFailed, "hello request established");
        saw = true;
    };
    ck(saw, "hello request established rejected");
    ck(eqBytes(transcriptHash()[0..], before[0..]), "established transcript unchanged");
    ck(g_session.state == tls.HandshakeState.Established, "established state unchanged");
    ck(!g_session.closed, "established not closed");
}

pub fn main() void {
    var arena = std.arena.init(g_store_arena_buf[0..]);
    var store: x509.TrustStore = undefined;
    x509.trustStoreLoad(&arena, ecdsa_aes.store_bin[0..], &store) catch @panic("store load");
    checkBeforeServerHello(&store);
    checkEstablished(&store);
    if (g_fail == 0) {
        std.io.write("tls12 hello request ok\n");
    } else {
        std.io.write("tls12 hello request FAIL\n");
    }
}
