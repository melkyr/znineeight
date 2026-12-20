// stdlib_tls_post_cr_xmod — STDLIB std_tls post-handshake CertificateRequest (Task 32C).
//
// Establishes TLS 1.3 connections (SHA-256 and SHA-384) against synthetic
// flights, then delivers a post-handshake CertificateRequest in Established:
//   - rejects with HandshakeFailed (no new TlsError variant)
//   - records TlsReason.post_handshake_cr
//   - leaves last_alert unseen and emits no server-request reply
//   - works after application data has advanced the read sequence number
//
// GREEN (contract): deterministic byte-exact stdout `tls post cr ok\n`.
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

fn recordHandshake(record: []const u8) []const u8 {
    return record[5 .. 5 + load16(record, 3)];
}

fn startClient(kind: fx.SuiteKind) !void {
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
        .offer_aes256 = kind == fx.SuiteKind.sha384,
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

fn feedEstablished(raw: []const u8) !void {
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
        if (established and pos >= raw.len) return;
    }
    if (!established) return error.HandshakeFailed;
}

fn establish(kind: fx.SuiteKind) !void {
    try startClient(kind);
    g_server_rng = rand.xoshiroInit(0x0A0B0C0D);
    const flight = try fx.buildFlight(g_flight[0..], &g_server_rng, kind, group_x25519,
        g_ch1_msg[0..g_ch1_msg_len], "", "", true);
    try feedEstablished(flight);
    ck(g_session.version == tls.TLS_VERSION_13, "tls13");
    ck(g_session.state == tls.HandshakeState.Established, "established");
    ck(g_session.peer_cert_valid, "peer cert valid");
    ck(g_session.cfg.x509_policy.require_ca, "strict policy require_ca");
    ck(g_session.cfg.x509_policy.enforce_path_len, "strict policy path_len");
    ck(g_session.cfg.x509_policy.enforce_key_usage, "strict policy key_usage");
    ck(g_session.cfg.x509_policy.enforce_eku, "strict policy eku");
    ck(!g_session.cfg.x509_policy.enforce_name_constraints, "strict policy name_constraints");
}

fn makeRecord(out: []u8, kind: fx.SuiteKind, seq: u64, inner_type: u8,
    payload: []const u8) usize
{
    const suite = fx.suiteEnum(kind);
    const klen = tls.suiteKeyLen(suite);
    var protected: [tls.TLS_MAX_WIRE_RECORD]u8 = undefined;
    const pn = tls.protectRecord13(suite, g_session.server_key[0..klen],
        g_session.server_iv[0..12], seq, inner_type, payload, protected[0..]) catch @panic("protect");
    return tls.encodeRecord(tls.content_application_data, tls.TLS_VERSION_12,
        protected[0..pn], out[0..]) catch @panic("encode");
}

fn expectPostCrReject(kind: fx.SuiteKind, context: []const u8,
    app_first: bool, what: []const u8) !void
{
    try establish(kind);
    var out: [8192]u8 = undefined;
    if (app_first) {
        var rec: [tls.TLS_MAX_WIRE_RECORD + 64]u8 = undefined;
        const rn = makeRecord(rec[0..], kind, g_session.read_seq,
            tls.content_application_data, "pre-cr-app");
        _ = try tls.tlsStep(&g_session, rec[0..rn], out[0..]);
        var buf: [32]u8 = undefined;
        const got = try tls.tlsRead(&g_session, buf[0..]);
        ck(got == 10 and eqBytes(buf[0..got], "pre-cr-app"), "pre-cr app data");
        ck(g_session.read_seq == 1, "read seq advanced");
    }

    var cr_msg: [256]u8 = undefined;
    const mlen = fx.makeCertRequestMsg(cr_msg[0..], context);
    var rec: [tls.TLS_MAX_WIRE_RECORD + 64]u8 = undefined;
    const rn = makeRecord(rec[0..], kind, g_session.read_seq,
        tls.content_handshake, cr_msg[0..mlen]);
    const act = tls.tlsStep(&g_session, rec[0..rn], out[0..]) catch |e| {
        ck(e == error.HandshakeFailed, what);
        ck(tls.tlsLastReason(&g_session) == tls.TlsReason.post_handshake_cr, what);
        ck(!tls.tlsLastAlert(&g_session).seen, what);
        ck(g_session.pending_len == 0, what);
        ck(!g_session.closed, what);
        ck(g_session.state == tls.HandshakeState.Established, what);
        return;
    };
    _ = act;
    @panic(what);
}

pub fn main() void {
    fx.initIdentity(0);
    expectPostCrReject(fx.SuiteKind.sha256, "post", true, "post cr sha256 after app") catch @panic("post cr sha256");
    expectPostCrReject(fx.SuiteKind.sha384, "post384", false, "post cr sha384") catch @panic("post cr sha384");
    if (g_fail == 0) {
        std.io.write("tls post cr ok\n");
    } else {
        std.io.write("tls post cr FAIL\n");
    }
}
