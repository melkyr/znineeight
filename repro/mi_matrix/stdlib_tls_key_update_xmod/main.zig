// stdlib_tls_key_update_xmod — STDLIB std_tls post-handshake KeyUpdate (Task 32C).
//
// Drives a TLS 1.3 client against synthetic server flights from the shared HRR
// fixture (SHA-256 and SHA-384 suites), including an unknown CertificateEntry
// extension that must be skipped safely. Pins RFC 8446 §5.3 behavior:
//   - update_requested: rekey read, send KeyUpdate(update_not_requested) with
//     the current write keys, then rekey write
//   - update_not_requested: rekey read only, no reply, write keys unchanged
//   - subsequent application data in both directions uses the updated keys
//     and sequence numbers reset to zero
//   - malformed KeyUpdate bodies fail closed with HandshakeFailed
//
// GREEN (contract): deterministic byte-exact stdout `tls key update ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const fx = @import("../stdlib_tls_hrr_xmod/fixture.zig");

const group_x25519: u16 = 0x001D;

var g_fail: u32 = 0;
var g_session: tls.TlsSession = undefined;
var g_rng: rand.Xoshiro256 = undefined;
var g_server_rng: rand.Xoshiro256 = undefined;
var g_ch1_msg: [8192]u8 = undefined;
var g_ch1_msg_len: usize = 0;
var g_flight: [131072]u8 = undefined;
var g_app: fx.AppTraffic = undefined;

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

fn zeroBytes(dst: []u8) void {
    var i: usize = 0;
    while (i < dst.len) : (i += 1) dst[i] = 0;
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

fn keyLenOf(kind: fx.SuiteKind) usize {
    return tls.suiteKeyLen(fx.suiteEnum(kind));
}

fn hashLenOf(kind: fx.SuiteKind) usize {
    if (kind == fx.SuiteKind.sha384) return 48;
    return 32;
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

fn establish(kind: fx.SuiteKind, cert_ext: []const u8) !void {
    try startClient(kind);
    fx.cert_entry_extension = cert_ext;
    g_server_rng = rand.xoshiroInit(0x0A0B0C0D);
    const flight = try fx.buildFlight(g_flight[0..], &g_server_rng, kind, group_x25519,
        g_ch1_msg[0..g_ch1_msg_len], "", "", true);
    g_app = fx.app_traffic;
    fx.cert_entry_extension = "";
    try feedEstablished(flight);
    ck(g_session.version == tls.TLS_VERSION_13, "tls13");
    ck(g_session.state == tls.HandshakeState.Established, "established");
}

fn makeRecord(out: []u8, kind: fx.SuiteKind, key: []const u8, iv: []const u8,
    seq: u64, inner_type: u8, payload: []const u8) usize
{
    const suite = fx.suiteEnum(kind);
    const klen = keyLenOf(kind);
    var protected: [tls.TLS_MAX_WIRE_RECORD]u8 = undefined;
    const pn = tls.protectRecord13(suite, key[0..klen], iv, seq, inner_type,
        payload, protected[0..]) catch @panic("protect");
    const flen = tls.encodeRecord(tls.content_application_data, tls.TLS_VERSION_12,
        protected[0..pn], out[0..]) catch @panic("encode");
    return flen;
}

fn openRecord(kind: fx.SuiteKind, key: []const u8, iv: []const u8,
    seq: u64, record: []const u8, pt: []u8) usize
{
    ck(record.len >= 5 + 1 + 16, "record length");
    ck(record[0] == tls.content_application_data, "outer app data");
    const rlen = load16(record, 3);
    ck(5 + rlen == record.len, "record header length");
    return tls.unprotectRecord13(fx.suiteEnum(kind), key[0..keyLenOf(kind)], iv, seq,
        record[5 .. 5 + rlen], pt) catch @panic("unprotect");
}

fn nextTraffic(kind: fx.SuiteKind, secret_in: []const u8,
    secret_out: *[48]u8, key_out: *[32]u8, iv_out: *[12]u8) void
{
    zeroBytes(secret_out[0..]);
    zeroBytes(key_out[0..]);
    zeroBytes(iv_out[0..]);
    const hlen = hashLenOf(kind);
    const klen = keyLenOf(kind);
    fx.updateTrafficSecret(secret_in[0..hlen], secret_out[0..hlen]);
    fx.deriveKeyIvFromSecret(secret_out[0..hlen], key_out[0..klen], iv_out[0..]);
}

fn runUpdateRequested(kind: fx.SuiteKind) !void {
    const ext = [_]u8{ 0x12, 0x34, 0x00, 0x03, 0xde, 0xad, 0xbe };
    try establish(kind, ext[0..]);

    var old_cli_key: [32]u8 = undefined;
    var old_cli_iv: [12]u8 = undefined;
    copyInto(old_cli_key[0..], g_app.client_key[0..]);
    copyInto(old_cli_iv[0..], g_app.client_iv[0..]);

    var new_srv_secret: [48]u8 = undefined;
    var new_srv_key: [32]u8 = undefined;
    var new_srv_iv: [12]u8 = undefined;
    var new_cli_secret: [48]u8 = undefined;
    var new_cli_key: [32]u8 = undefined;
    var new_cli_iv: [12]u8 = undefined;
    nextTraffic(kind, g_app.server_secret[0..], &new_srv_secret, &new_srv_key, &new_srv_iv);
    nextTraffic(kind, g_app.client_secret[0..], &new_cli_secret, &new_cli_key, &new_cli_iv);

    // Server KeyUpdate(update_requested) under the old read keys, seq 0.
    const ku_req = [_]u8{ 24, 0, 0, 1, 1 };
    var rec: [tls.TLS_MAX_WIRE_RECORD + 64]u8 = undefined;
    const rn = makeRecord(rec[0..], kind, g_app.server_key[0..], g_app.server_iv[0..],
        0, tls.content_handshake, ku_req[0..]);
    var out: [8192]u8 = undefined;
    const act = try tls.tlsStep(&g_session, rec[0..rn], out[0..]);
    var reply: [1024]u8 = undefined;
    var reply_len: usize = 0;
    switch (act) {
        .send => |bytes| {
            ck(bytes.len <= reply.len, "reply fits");
            copyInto(reply[0..bytes.len], bytes);
            reply_len = bytes.len;
        },
        else => @panic("missing KeyUpdate reply"),
    }

    // Reply must be KeyUpdate(update_not_requested) under the old write keys
    // with write sequence 0.
    var pt: [tls.TLS_MAX_WIRE_RECORD]u8 = undefined;
    const pn = openRecord(kind, old_cli_key[0..], old_cli_iv[0..], 0,
        reply[0..reply_len], pt[0..]);
    ck(pn == 6, "reply plaintext length");
    ck(pt[5] == tls.content_handshake, "reply inner handshake");
    ck(pt[0] == 24 and pt[1] == 0 and pt[2] == 0 and pt[3] == 1 and pt[4] == 0,
        "reply KeyUpdate update_not_requested");

    // Write side rekeyed after the reply: seq reset to 0, new client key/iv.
    var write_rec: [tls.TLS_MAX_WIRE_RECORD + 64]u8 = undefined;
    const wn = try tls.tlsWrite(&g_session, "after-update", write_rec[0..]);
    const wpn = openRecord(kind, new_cli_key[0..], new_cli_iv[0..], 0,
        write_rec[0..wn], pt[0..]);
    ck(wpn == 13, "written plaintext length");
    ck(pt[12] == tls.content_application_data, "written inner app data");
    ck(eqBytes(pt[0..12], "after-update"), "written updated-key plaintext");

    // Read side rekeyed: server app data under the new server keys, seq 0.
    var app_rec: [tls.TLS_MAX_WIRE_RECORD + 64]u8 = undefined;
    const an = makeRecord(app_rec[0..], kind, new_srv_key[0..], new_srv_iv[0..],
        0, tls.content_application_data, "server-after-rekey");
    const act2 = try tls.tlsStep(&g_session, app_rec[0..an], out[0..]);
    switch (act2) {
        .established => {},
        else => @panic("expected established after rekeyed app data"),
    }
    var rb: [64]u8 = undefined;
    const got = try tls.tlsRead(&g_session, rb[0..]);
    ck(got == 18, "read updated key length");
    ck(eqBytes(rb[0..got], "server-after-rekey"), "read updated key plaintext");
}

fn runUpdateNotRequested(kind: fx.SuiteKind) !void {
    try establish(kind, "");

    var old_cli_key: [32]u8 = undefined;
    var old_cli_iv: [12]u8 = undefined;
    copyInto(old_cli_key[0..], g_app.client_key[0..]);
    copyInto(old_cli_iv[0..], g_app.client_iv[0..]);

    var new_srv_secret: [48]u8 = undefined;
    var new_srv_key: [32]u8 = undefined;
    var new_srv_iv: [12]u8 = undefined;
    nextTraffic(kind, g_app.server_secret[0..], &new_srv_secret, &new_srv_key, &new_srv_iv);

    const ku_not = [_]u8{ 24, 0, 0, 1, 0 };
    var rec: [tls.TLS_MAX_WIRE_RECORD + 64]u8 = undefined;
    const rn = makeRecord(rec[0..], kind, g_app.server_key[0..], g_app.server_iv[0..],
        0, tls.content_handshake, ku_not[0..]);
    var out: [8192]u8 = undefined;
    const act = try tls.tlsStep(&g_session, rec[0..rn], out[0..]);
    switch (act) {
        .established => {},
        else => @panic("unexpected reply to update_not_requested"),
    }

    // No write rekey: client writes with the old key/iv at seq 0.
    var write_rec: [tls.TLS_MAX_WIRE_RECORD + 64]u8 = undefined;
    const wn = try tls.tlsWrite(&g_session, "old-client-key", write_rec[0..]);
    var pt: [tls.TLS_MAX_WIRE_RECORD]u8 = undefined;
    const wpn = openRecord(kind, old_cli_key[0..], old_cli_iv[0..], 0,
        write_rec[0..wn], pt[0..]);
    ck(wpn == 15, "old-key written plaintext length");
    ck(pt[14] == tls.content_application_data, "old-key written inner app data");
    ck(eqBytes(pt[0..14], "old-client-key"), "old-key written plaintext");

    // Read side rekeyed: server data under new keys, seq 0, then seq 1.
    var app_rec: [tls.TLS_MAX_WIRE_RECORD + 64]u8 = undefined;
    const an = makeRecord(app_rec[0..], kind, new_srv_key[0..], new_srv_iv[0..],
        0, tls.content_application_data, "first-after-rekey");
    const act2 = try tls.tlsStep(&g_session, app_rec[0..an], out[0..]);
    switch (act2) {
        .established => {},
        else => @panic("expected established after rekeyed app data"),
    }
    var rb: [64]u8 = undefined;
    const got = try tls.tlsRead(&g_session, rb[0..]);
    ck(got == 17, "read updated key length");
    ck(eqBytes(rb[0..got], "first-after-rekey"), "read updated key plaintext");

    const an2 = makeRecord(app_rec[0..], kind, new_srv_key[0..], new_srv_iv[0..],
        1, tls.content_application_data, "second-seq-one");
    const act3 = try tls.tlsStep(&g_session, app_rec[0..an2], out[0..]);
    switch (act3) {
        .established => {},
        else => @panic("expected established after seq1 app data"),
    }
    const got2 = try tls.tlsRead(&g_session, rb[0..]);
    ck(got2 == 14, "read seq1 length");
    ck(eqBytes(rb[0..got2], "second-seq-one"), "read seq1 plaintext");
}

fn expectKeyUpdateFail(kind: fx.SuiteKind, msg: []const u8, what: []const u8) !void {
    try establish(kind, "");
    var rec: [tls.TLS_MAX_WIRE_RECORD + 64]u8 = undefined;
    const rn = makeRecord(rec[0..], kind, g_app.server_key[0..], g_app.server_iv[0..],
        0, tls.content_handshake, msg);
    var out: [8192]u8 = undefined;
    _ = tls.tlsStep(&g_session, rec[0..rn], out[0..]) catch |e| {
        ck(e == error.HandshakeFailed, what);
        return;
    };
    @panic(what);
}

pub fn main() void {
    fx.initIdentity(0);
    runUpdateRequested(fx.SuiteKind.sha256) catch @panic("update_requested sha256");
    runUpdateRequested(fx.SuiteKind.sha384) catch @panic("update_requested sha384");
    runUpdateNotRequested(fx.SuiteKind.sha256) catch @panic("update_not_requested sha256");
    runUpdateNotRequested(fx.SuiteKind.sha384) catch @panic("update_not_requested sha384");

    const empty = [_]u8{ 24, 0, 0, 0 };
    const bad_req = [_]u8{ 24, 0, 0, 1, 2 };
    const long_body = [_]u8{ 24, 0, 0, 2, 0, 0 };
    expectKeyUpdateFail(fx.SuiteKind.sha256, empty[0..], "empty key update body") catch @panic("empty key update body");
    expectKeyUpdateFail(fx.SuiteKind.sha256, bad_req[0..], "bad key update request") catch @panic("bad key update request");
    expectKeyUpdateFail(fx.SuiteKind.sha384, long_body[0..], "long key update body") catch @panic("long key update body");

    if (g_fail == 0) {
        std.io.write("tls key update ok\n");
    } else {
        std.io.write("tls key update FAIL\n");
    }
}
