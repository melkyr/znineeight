// stdlib_tls_alert_xmod — STDLIB std_tls alert diagnostics (Task 32A).
//
// Exercises the existing alert receive paths and diagnostic surface:
//   - pre-key plaintext type 21 alert -> TlsAlert flight pre-key plaintext
//   - TLS 1.3 encrypted/inner alert -> TlsAlert flight tls13 inner
//   - TLS 1.2 encrypted alert -> TlsAlert flight tls12 encrypted
//   - certificate_required(116) also sets TlsReason.certificate_required
//   - tlsAlertText names the documented codes from the module-level table
//
// GREEN (contract): deterministic byte-exact stdout `tls alert ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const x509 = @import("std_x509.zig");
const fx = @import("../stdlib_tls_cr_empty_xmod/fixture.zig");
const ecdsa_aes = @import("../stdlib_tls12_handshake_xmod/ecdsa_aes_data.zig");

const group_x25519: u16 = 0x001D;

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
            ck(msg.len <= g_ch1_msg.len, "client hello fits");
            copyInto(g_ch1_msg[0..msg.len], msg);
            g_ch1_msg_len = msg.len;
        },
        else => return error.BadAction,
    }
}

fn feedEstablish13(raw: []const u8) !void {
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

fn establishTls12() void {
    var arena = std.arena.init(g_store_arena_buf[0..]);
    var store: x509.TrustStore = undefined;
    x509.trustStoreLoad(&arena, ecdsa_aes.store_bin[0..], &store) catch @panic("store load");
    g_rng = rand.xoshiroInit(ecdsa_aes.seed);
    var cfg = tls.TlsConfig{
        .hostname = ecdsa_aes.hostname[0..],
        .store = &store,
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
    const first = tls.tlsStep(&g_session, "", out[0..]) catch @panic("tls12 hello");
    switch (first) {
        .send => |_| {},
        else => @panic("tls12 hello action"),
    }
    const raw = ecdsa_aes.server_raw[0..];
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
        const act = tls.tlsStep(&g_session, input, out[0..]) catch @panic("tls12 step");
        var waiting = false;
        switch (act) {
            .send => |_| {},
            .recv => |_| waiting = true,
            .wait => |_| waiting = true,
            .established => established = true,
            .closed => @panic("tls12 closed"),
            else => {},
        }
        if (waiting and pos >= raw.len and !established) @panic("tls12 stuck");
        if (established and pos >= raw.len) break;
    }
    ck(established, "tls12 established");
}

fn checkAlertText(a: tls.TlsAlert, want: []const u8, what: []const u8) void {
    var buf: [64]u8 = undefined;
    const n = tls.tlsAlertText(a, buf[0..]);
    ck(n == want.len, what);
    ck(bytesEqual(buf[0..n], want), what);
}

fn testPreKeyPlaintext() void {
    startClientTls13() catch @panic("start plaintext alert");
    const alert = [_]u8{ 2, 70 };
    var framed: [tls.TLS_MAX_WIRE_RECORD + tls.RECORD_HEADER_LEN]u8 = undefined;
    const flen = tls.encodeRecord(tls.content_alert, tls.TLS_VERSION_12,
        alert[0..], framed[0..]) catch @panic("encode plaintext alert");
    var out: [8192]u8 = undefined;
    _ = tls.tlsStep(&g_session, framed[0..flen], out[0..]) catch |e| {
        ck(e == error.HandshakeFailed, "plaintext alert error");
        const a = tls.tlsLastAlert(&g_session);
        ck(a.seen, "plaintext alert seen");
        ck(a.level == 2, "plaintext alert level");
        ck(a.code == 70, "plaintext alert code");
        ck(a.flight == tls.ALERT_FLIGHT_PRE_KEY_PLAINTEXT, "plaintext alert flight");
        ck(tls.tlsLastReason(&g_session) == tls.TlsReason.none, "plaintext alert reason");
        checkAlertText(a, "protocol_version", "plaintext alert text");
        return;
    };
    @panic("plaintext alert accepted");
}

fn testTls13EncryptedCertificateRequired() void {
    startClientTls13() catch @panic("start tls13 alert");
    g_server_rng = rand.xoshiroInit(0x0A0B0C0D);
    const flight = fx.buildFlight(g_flight[0..], &g_server_rng, fx.SuiteKind.sha256,
        group_x25519, g_ch1_msg[0..g_ch1_msg_len], "", "", true) catch @panic("build tls13 flight");
    feedEstablish13(flight) catch @panic("establish tls13");

    const alert = [_]u8{ 2, 116 };
    var protected: [tls.TLS_MAX_WIRE_RECORD]u8 = undefined;
    var framed: [tls.TLS_MAX_WIRE_RECORD + tls.RECORD_HEADER_LEN]u8 = undefined;
    const klen = tls.suiteKeyLen(g_session.suite);
    const pn = tls.protectRecord13(g_session.suite, g_session.server_key[0..klen],
        g_session.server_iv[0..12], g_session.read_seq, tls.content_alert,
        alert[0..], protected[0..]) catch @panic("protect alert");
    const flen = tls.encodeRecord(tls.content_application_data, tls.TLS_VERSION_12,
        protected[0..pn], framed[0..]) catch @panic("encode alert");
    var out: [8192]u8 = undefined;
    _ = tls.tlsStep(&g_session, framed[0..flen], out[0..]) catch |e| {
        ck(e == error.HandshakeFailed, "tls13 alert error");
        const a = tls.tlsLastAlert(&g_session);
        ck(a.seen, "tls13 alert seen");
        ck(a.level == 2, "tls13 alert level");
        ck(a.code == 116, "tls13 alert code");
        ck(a.flight == tls.ALERT_FLIGHT_TLS13_INNER, "tls13 alert flight");
        ck(tls.tlsLastReason(&g_session) == tls.TlsReason.certificate_required, "tls13 alert reason");
        checkAlertText(a, "certificate_required", "tls13 alert text");
        return;
    };
    @panic("tls13 alert accepted");
}

fn testTls12EncryptedAlert() void {
    establishTls12();
    const alert = [_]u8{ 2, 40 };
    var protected: [tls.TLS_MAX_WIRE_RECORD]u8 = undefined;
    var framed: [tls.TLS_MAX_WIRE_RECORD + tls.RECORD_HEADER_LEN]u8 = undefined;
    const klen = tls.suiteKeyLen(g_session.suite);
    const ivlen = tls.suiteFixedIvLen(g_session.suite);
    const pn = tls.protectRecord(g_session.suite, g_session.server_key[0..klen],
        g_session.server_iv[0..ivlen], g_session.read_seq, tls.content_alert,
        tls.TLS_VERSION_12, alert[0..], protected[0..]) catch @panic("protect tls12 alert");
    const flen = tls.encodeRecord(tls.content_alert, tls.TLS_VERSION_12,
        protected[0..pn], framed[0..]) catch @panic("encode tls12 alert");
    var out: [8192]u8 = undefined;
    _ = tls.tlsStep(&g_session, framed[0..flen], out[0..]) catch |e| {
        ck(e == error.HandshakeFailed, "tls12 alert error");
        const a = tls.tlsLastAlert(&g_session);
        ck(a.seen, "tls12 alert seen");
        ck(a.level == 2, "tls12 alert level");
        ck(a.code == 40, "tls12 alert code");
        ck(a.flight == tls.ALERT_FLIGHT_TLS12_ENCRYPTED, "tls12 alert flight");
        ck(tls.tlsLastReason(&g_session) == tls.TlsReason.none, "tls12 alert reason");
        checkAlertText(a, "handshake_failure", "tls12 alert text");
        return;
    };
    @panic("tls12 alert accepted");
}

fn testAlertTextTable() void {
    checkAlertText(tls.TlsAlert{ .seen = true, .level = 2, .code = 40, .flight = 0 }, "handshake_failure", "text 40");
    checkAlertText(tls.TlsAlert{ .seen = true, .level = 2, .code = 42, .flight = 0 }, "bad_certificate", "text 42");
    checkAlertText(tls.TlsAlert{ .seen = true, .level = 2, .code = 43, .flight = 0 }, "unsupported_certificate", "text 43");
    checkAlertText(tls.TlsAlert{ .seen = true, .level = 2, .code = 45, .flight = 0 }, "certificate_expired", "text 45");
    checkAlertText(tls.TlsAlert{ .seen = true, .level = 2, .code = 48, .flight = 0 }, "unknown_ca", "text 48");
    checkAlertText(tls.TlsAlert{ .seen = true, .level = 2, .code = 49, .flight = 0 }, "access_denied", "text 49");
    checkAlertText(tls.TlsAlert{ .seen = true, .level = 2, .code = 51, .flight = 0 }, "decrypt_error", "text 51");
    checkAlertText(tls.TlsAlert{ .seen = true, .level = 2, .code = 70, .flight = 0 }, "protocol_version", "text 70");
    checkAlertText(tls.TlsAlert{ .seen = true, .level = 2, .code = 116, .flight = 0 }, "certificate_required", "text 116");
    const unseen = tls.TlsAlert{ .seen = false, .level = 0, .code = 0, .flight = tls.ALERT_FLIGHT_NONE };
    checkAlertText(unseen, "none", "unseen alert text");
    const unknown = tls.TlsAlert{ .seen = true, .level = 2, .code = 99, .flight = tls.ALERT_FLIGHT_NONE };
    checkAlertText(unknown, "unknown", "unknown alert text");
}

pub fn main() void {
    fx.initIdentity(0);
    testPreKeyPlaintext();
    testTls13EncryptedCertificateRequired();
    testTls12EncryptedAlert();
    testAlertTextTable();
    if (g_fail == 0) {
        std.io.write("tls alert ok\n");
    } else {
        std.io.write("tls alert FAIL\n");
    }
}
