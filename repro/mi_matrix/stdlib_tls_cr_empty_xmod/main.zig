// stdlib_tls_cr_empty_xmod — STDLIB std_tls TLS 1.3 CertificateRequest (Task 32A).
//
// Replays a synthetic TLS 1.3 server flight whose CertificateRequest (type 13)
// carries an empty certificate_request_context before Certificate. Asserts:
//   - the CR is hashed into the transcript at receive position (server
//     Finished verifies only when the transcript includes it)
//   - state stays in RecvCertificate until Certificate arrives
//   - the client flight contains empty Certificate exact bytes
//     `0B 00 00 04 00 00 00 00`, followed by Finished and NO CertificateVerify
//   - context is stored empty and reason stays none
//
// GREEN (contract): deterministic byte-exact stdout `tls cr empty ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const fx = @import("fixture.zig");

const group_x25519: u16 = 0x001D;

var g_fail: u32 = 0;
var g_session: tls.TlsSession = undefined;
var g_rng: rand.Xoshiro256 = undefined;
var g_server_rng: rand.Xoshiro256 = undefined;
var g_ch1_msg: [8192]u8 = undefined;
var g_ch1_msg_len: usize = 0;
var g_flight: [131072]u8 = undefined;
var g_client_flight: [8192]u8 = undefined;
var g_client_flight_len: usize = 0;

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

fn startClient() !void {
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
            ck(msg.len <= g_ch1_msg.len, "client hello fits");
            copyInto(g_ch1_msg[0..msg.len], msg);
            g_ch1_msg_len = msg.len;
        },
        else => return error.BadAction,
    }
}

fn feedEstablish(raw: []const u8) !void {
    var out: [8192]u8 = undefined;
    var pos: usize = 0;
    var established = false;
    g_client_flight_len = 0;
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
            .send => |bytes| {
                ck(bytes.len <= g_client_flight.len, "client flight fits");
                copyInto(g_client_flight[0..bytes.len], bytes);
                g_client_flight_len = bytes.len;
            },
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

fn checkClientFlight(cert_msg: []const u8) void {
    ck(g_client_flight_len >= 5, "client flight has record");
    var ckey: [32]u8 = undefined;
    var civ: [12]u8 = undefined;
    fx.deriveKeyIvFromSecret(g_session.client_hs_secret[0..32], ckey[0..16], civ[0..]);
    // sha256 suite uses 16-byte AES-128-GCM key.
    ck(g_session.suite == tls.CipherSuite.tls13_aes_128_gcm_sha256, "suite aes128");
    ck(tls.suiteKeyLen(g_session.suite) == 16, "key len");

    var hdr: tls.RecordHeader = undefined;
    var frag: []const u8 = undefined;
    tls.decodeRecord(g_client_flight[0..g_client_flight_len], &hdr, &frag) catch @panic("record1 decode");
    ck(hdr.content_type == tls.content_application_data, "record1 outer type");
    var pt: [512]u8 = undefined;
    const n1 = tls.unprotectRecord13(g_session.suite, ckey[0..16], civ[0..], 0, frag, pt[0..]) catch @panic("record1 decrypt");
    ck(n1 == cert_msg.len + 1, "cert plaintext len");
    ck(bytesEqual(pt[0..cert_msg.len], cert_msg[0..]), "cert exact bytes");
    ck(pt[cert_msg.len] == tls.content_handshake, "record1 inner type");
    const rec1_len = 5 + frag.len;

    tls.decodeRecord(g_client_flight[rec1_len..g_client_flight_len], &hdr, &frag) catch @panic("record2 decode");
    ck(hdr.content_type == tls.content_application_data, "record2 outer type");
    const n2 = tls.unprotectRecord13(g_session.suite, ckey[0..16], civ[0..], 1, frag, pt[0..]) catch @panic("record2 decrypt");
    ck(n2 >= 5, "finished plaintext len");
    ck(pt[0] == 20, "record2 is Finished");
    ck(pt[n2 - 1] == tls.content_handshake, "record2 inner type");
    const total = rec1_len + 5 + frag.len;
    ck(total == g_client_flight_len, "exactly cert+Finished (no CertificateVerify)");
}

pub fn main() void {
    fx.initIdentity(0);
    startClient() catch @panic("start client");
    g_server_rng = rand.xoshiroInit(0x0A0B0C0D);
    const flight = fx.buildFlightCr(g_flight[0..], &g_server_rng, fx.SuiteKind.sha256,
        group_x25519, g_ch1_msg[0..g_ch1_msg_len], fx.CrKind.before_cert, "", true) catch @panic("build flight");
    feedEstablish(flight) catch @panic("establish");

    ck(g_session.version == tls.TLS_VERSION_13, "tls13");
    ck(g_session.client_auth_requested, "client auth requested");
    ck(g_session.cert_req_ctx_len == 0, "empty context len");
    ck(!g_session.cr_seen_in_state, "cr_seen reset after Certificate");
    ck(tls.tlsLastReason(&g_session) == tls.TlsReason.none, "reason none");
    ck(!tls.tlsLastAlert(&g_session).seen, "no alert");
    const empty_cert = [_]u8{ 0x0b, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00, 0x00 };
    checkClientFlight(empty_cert[0..]);

    if (g_fail == 0) {
        std.io.write("tls cr empty ok\n");
    } else {
        std.io.write("tls cr empty FAIL\n");
    }
}
