// stdlib_tls_cr_reject_xmod — STDLIB std_tls CertificateRequest rejection (Task 32A).
//
// Exercises the distinct TlsReason diagnostics without new TlsError variants:
//   - duplicate CertificateRequest in RecvCertificate -> HandshakeFailed with
//     TlsReason.duplicate_cr
//   - CertificateRequest after server Certificate -> HandshakeFailed with
//     TlsReason.cr_after_certificate
//   - post-handshake CertificateRequest in Established -> HandshakeFailed with
//     TlsReason.post_handshake_cr
//
// GREEN (contract): deterministic byte-exact stdout `tls cr reject ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const fx = @import("../stdlib_tls_cr_empty_xmod/fixture.zig");

const group_x25519: u16 = 0x001D;

var g_fail: u32 = 0;
var g_session: tls.TlsSession = undefined;
var g_rng: rand.Xoshiro256 = undefined;
var g_server_rng: rand.Xoshiro256 = undefined;
var g_ch1_msg: [8192]u8 = undefined;
var g_ch1_msg_len: usize = 0;
var g_flight: [131072]u8 = undefined;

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

fn feedExpectError(raw: []const u8, want: tls.TlsError, reason: tls.TlsReason, what: []const u8) void {
    var out: [8192]u8 = undefined;
    var pos: usize = 0;
    while (pos < raw.len) {
        var take: usize = 97;
        if (take > raw.len - pos) take = raw.len - pos;
        _ = tls.tlsStep(&g_session, raw[pos .. pos + take], out[0..]) catch |e| {
            ck(e == want, what);
            ck(tls.tlsLastReason(&g_session) == reason, what);
            ck(!tls.tlsLastAlert(&g_session).seen, what);
            return;
        };
        pos += take;
    }
    _ = tls.tlsStep(&g_session, "", out[0..]) catch |e| {
        ck(e == want, what);
        ck(tls.tlsLastReason(&g_session) == reason, what);
        ck(!tls.tlsLastAlert(&g_session).seen, what);
        return;
    };
    @panic(what);
}

fn feedEstablish(raw: []const u8) !void {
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

pub fn main() void {
    fx.initIdentity(0);

    // Duplicate CR in RecvCertificate.
    startClient() catch @panic("start dup");
    g_server_rng = rand.xoshiroInit(0x0A0B0C0D);
    var flight = fx.buildFlightCr(g_flight[0..], &g_server_rng, fx.SuiteKind.sha256,
        group_x25519, g_ch1_msg[0..g_ch1_msg_len], fx.CrKind.duplicate, "", false) catch @panic("build dup");
    feedExpectError(flight, error.HandshakeFailed, tls.TlsReason.duplicate_cr, "duplicate cr");
    ck(g_session.client_auth_requested, "dup auth requested");
    ck(g_session.cr_seen_in_state, "dup cr_seen");

    // CR after Certificate.
    startClient() catch @panic("start after");
    g_server_rng = rand.xoshiroInit(0x0A0B0C0D);
    flight = fx.buildFlightCr(g_flight[0..], &g_server_rng, fx.SuiteKind.sha256,
        group_x25519, g_ch1_msg[0..g_ch1_msg_len], fx.CrKind.after_cert, "", false) catch @panic("build after");
    feedExpectError(flight, error.HandshakeFailed, tls.TlsReason.cr_after_certificate, "cr after cert");
    ck(g_session.peer_cert_valid, "after cert parsed");

    // Post-handshake CR in Established.
    startClient() catch @panic("start post");
    g_server_rng = rand.xoshiroInit(0x0A0B0C0D);
    flight = fx.buildFlight(g_flight[0..], &g_server_rng, fx.SuiteKind.sha256,
        group_x25519, g_ch1_msg[0..g_ch1_msg_len], "", "", true) catch @panic("build baseline");
    feedEstablish(flight) catch @panic("baseline establish");
    ck(g_session.state == tls.HandshakeState.Established, "baseline established");
    var cr_msg: [256]u8 = undefined;
    const mlen = fx.makeCertRequestMsg(cr_msg[0..], "post");
    var protected: [tls.TLS_MAX_WIRE_RECORD]u8 = undefined;
    var framed: [tls.TLS_MAX_WIRE_RECORD + tls.RECORD_HEADER_LEN]u8 = undefined;
    const klen = tls.suiteKeyLen(g_session.suite);
    const pn = tls.protectRecord13(g_session.suite, g_session.server_key[0..klen],
        g_session.server_iv[0..12], g_session.read_seq, tls.content_handshake,
        cr_msg[0..mlen], protected[0..]) catch @panic("protect post cr");
    const flen = tls.encodeRecord(tls.content_application_data, tls.TLS_VERSION_12,
        protected[0..pn], framed[0..]) catch @panic("encode post cr");
    var out: [8192]u8 = undefined;
    _ = tls.tlsStep(&g_session, framed[0..flen], out[0..]) catch |e| {
        ck(e == error.HandshakeFailed, "post cr error");
        ck(tls.tlsLastReason(&g_session) == tls.TlsReason.post_handshake_cr, "post cr reason");
        ck(!tls.tlsLastAlert(&g_session).seen, "post cr no alert");
        if (g_fail == 0) {
            std.io.write("tls cr reject ok\n");
        } else {
            std.io.write("tls cr reject FAIL\n");
        }
        return;
    };
    @panic("post cr accepted");
}
