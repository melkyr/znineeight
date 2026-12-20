// stdlib_tls_padded_record_xmod — STDLIB std_tls TLS 1.3 padded records (Task 32Ba).
//
// Pins:
//   - TLS_MAX_WIRE_RECORD raised to 16640 (2^14 + 256); 16641 rejected
//   - trailing zero padding after TLSInnerPlaintext.type is stripped after AEAD open
//   - a near-16640 padded application record is accepted by unprotectRecord13
//     and by the TlsSession handleRecord path
//   - an all-zero inner plaintext (no content type) is Corrupt
//
// GREEN (contract): deterministic byte-exact stdout `tls padded record ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const fx = @import("../stdlib_tls_hrr_xmod/fixture.zig");

const group_x25519: u16 = 0x001D;

var g_fail: u32 = 0;
var g_session: tls.TlsSession = undefined;
var g_rng: rand.Xoshiro256 = undefined;
var g_server_rng: rand.Xoshiro256 = undefined;
var g_ch_msg: [8192]u8 = undefined;
var g_ch_msg_len: usize = 0;
var g_flight: [131072]u8 = undefined;
var g_inner: [17000]u8 = undefined;
var g_ct: [17000]u8 = undefined;
var g_payload: [17000]u8 = undefined;
var g_framed: [17000]u8 = undefined;
var g_pt: [17000]u8 = undefined;
var g_app: [17000]u8 = undefined;
var g_over: [16623]u8 = undefined;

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
            ck(msg.len <= g_ch_msg.len, "client hello fits");
            copyInto(g_ch_msg[0..msg.len], msg);
            g_ch_msg_len = msg.len;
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
        if (established and pos >= raw.len) break;
    }
    if (!established) return error.HandshakeFailed;
}

fn buildRecord(content: []const u8, pad_len: usize, inner_type: u8, seq: u64) []const u8 {
    const inner_len = content.len + 1 + pad_len;
    ck(inner_len <= 16624, "inner fits padded wire max");
    copyInto(g_inner[0..content.len], content);
    g_inner[content.len] = inner_type;
    var i: usize = 0;
    while (i < pad_len) : (i += 1) g_inner[content.len + 1 + i] = 0;

    var nonce: [12]u8 = undefined;
    copyInto(nonce[0..12], g_session.server_iv[0..12]);
    var seq_be: [8]u8 = undefined;
    var k: usize = 0;
    while (k < 8) : (k += 1) {
        const shift: u6 = @intCast(u6, (7 - k) * 8);
        seq_be[k] = @intCast(u8, (seq >> shift) & 0xFF);
    }
    k = 0;
    while (k < 8) : (k += 1) nonce[4 + k] = nonce[4 + k] ^ seq_be[k];

    const wire_len = inner_len + 16;
    var aad: [5]u8 = undefined;
    aad[0] = 0x17;
    aad[1] = 0x03;
    aad[2] = 0x03;
    aad[3] = @intCast(u8, wire_len >> 8);
    aad[4] = @intCast(u8, wire_len & 0xFF);

    var tag: [16]u8 = undefined;
    const klen = tls.suiteKeyLen(g_session.suite);
    tls.sealFragment(g_session.suite, g_session.server_key[0..klen], &nonce, aad[0..],
        g_inner[0..inner_len], g_ct[0..inner_len], &tag) catch @panic("seal padded");
    copyInto(g_payload[0..inner_len], g_ct[0..inner_len]);
    copyInto(g_payload[inner_len .. inner_len + 16], tag[0..16]);
    const flen = tls.encodeRecord(tls.content_application_data, tls.TLS_VERSION_12,
        g_payload[0..wire_len], g_framed[0..]) catch @panic("encode padded");
    return g_framed[0..flen];
}

fn checkBoundaries() void {
    ck(tls.TLS_MAX_WIRE_RECORD == 16640, "wire max 16640");
    var big: [17000]u8 = undefined;
    var out: [17000]u8 = undefined;
    var n = tls.encodeRecord(tls.content_handshake, tls.TLS_VERSION_12,
        big[0..16640], out[0..]) catch @panic("encode 16640");
    ck(n == 5 + 16640, "encode 16640 length");
    var saw = false;
    _ = tls.encodeRecord(tls.content_handshake, tls.TLS_VERSION_12,
        big[0..16641], out[0..]) catch |e| {
        ck(e == error.RecordTooLarge, "encode 16641");
        saw = true;
    };
    ck(saw, "encode 16641 rejected");

    var hdr_buf: [5]u8 = undefined;
    hdr_buf[0] = 0x17;
    hdr_buf[1] = 0x03;
    hdr_buf[2] = 0x03;
    hdr_buf[3] = 0x41;
    hdr_buf[4] = 0x00;
    const hdr = tls.parseRecordHeader(hdr_buf[0..]) catch @panic("header 16640");
    ck(hdr.length == 16640, "header 16640 accepted");
    hdr_buf[4] = 0x01;
    saw = false;
    _ = tls.parseRecordHeader(hdr_buf[0..]) catch |e| {
        ck(e == error.RecordTooLarge, "header 16641");
        saw = true;
    };
    ck(saw, "header 16641 rejected");
}

fn checkDirectPadded() void {
    startClient() catch @panic("start client");
    g_server_rng = rand.xoshiroInit(0x0A0B0C0D);
    const flight = fx.buildFlight(g_flight[0..], &g_server_rng, fx.SuiteKind.sha256,
        group_x25519, g_ch_msg[0..g_ch_msg_len], "", "", false) catch @panic("flight");
    // Only need session keys; derive via a full flight below before app record.
    _ = flight;

    // Establish a real session for key material.
    startClient() catch @panic("start client 2");
    g_server_rng = rand.xoshiroInit(0x0A0B0C0D);
    const full = fx.buildFlight(g_flight[0..], &g_server_rng, fx.SuiteKind.sha256,
        group_x25519, g_ch_msg[0..g_ch_msg_len], "", "", true) catch @panic("flight full");
    feedEstablished(full) catch @panic("establish");

    var content: [16000]u8 = undefined;
    var i: usize = 0;
    while (i < content.len) : (i += 1) content[i] = @intCast(u8, (i * 13 + 5) & 0xFF);
    const pad_len: usize = 16624 - content.len - 1;
    const framed = buildRecord(content[0..], pad_len, tls.content_application_data, g_session.read_seq);
    ck(framed.len == 5 + 16640, "near-max padded wire length");

    const klen = tls.suiteKeyLen(g_session.suite);
    const wire_payload = framed[5..];
    const pt_len = tls.unprotectRecord13(g_session.suite, g_session.server_key[0..klen],
        g_session.server_iv[0..12], g_session.read_seq, wire_payload, g_pt[0..]) catch @panic("unprotect padded");
    ck(pt_len == content.len + 1, "padded stripped length");
    ck(g_pt[content.len] == tls.content_application_data, "inner type retained");
    ck(eqBytes(g_pt[0..content.len], content[0..]), "padded content bytes");

    // Feed the same record through TlsSession handleRecord/tlsStep.
    var out: [8192]u8 = undefined;
    _ = tls.tlsStep(&g_session, framed, out[0..]) catch @panic("tlsStep padded");
    const rn = tls.tlsRead(&g_session, g_app[0..]) catch @panic("tlsRead padded");
    ck(rn == content.len, "handleRecord padded read length");
    ck(eqBytes(g_app[0..rn], content[0..]), "handleRecord padded bytes");

    // Authenticated TLS 1.3 records whose post-strip inner plaintext exceeds
    // 16384 content + 1 inner type byte must be rejected even though the wire
    // length is within the 16640 cap.
    i = 0;
    while (i < g_over.len) : (i += 1) g_over[i] = @intCast(u8, (i * 11 + 7) & 0xFF);
    var over_seq = g_session.read_seq;
    const over1 = buildRecord(g_over[0..16385], 0, tls.content_application_data, over_seq);
    var over_rejected = false;
    _ = tls.unprotectRecord13(g_session.suite, g_session.server_key[0..klen],
        g_session.server_iv[0..12], over_seq, over1[5..], g_pt[0..]) catch |e| {
        ck(e == error.RecordTooLarge, "overlong inner rejected");
        over_rejected = true;
    };
    ck(over_rejected, "16385 content bytes + type rejected");

    over_seq += 1;
    const over2 = buildRecord(g_over[0..16623], 0, tls.content_application_data, over_seq);
    ck(over2.len == 5 + 16640, "max wire overlong inner length");
    over_rejected = false;
    _ = tls.unprotectRecord13(g_session.suite, g_session.server_key[0..klen],
        g_session.server_iv[0..12], over_seq, over2[5..], g_pt[0..]) catch |e| {
        ck(e == error.RecordTooLarge, "max wire overlong inner rejected");
        over_rejected = true;
    };
    ck(over_rejected, "16623 content bytes + type rejected");

    // All-zero inner plaintext has no content type and must be Corrupt.
    var zero_content: [8]u8 = undefined;
    i = 0;
    while (i < zero_content.len) : (i += 1) zero_content[i] = 0;
    // Build inner all zeros manually, keeping non-zero content type absent.
    const seq = g_session.read_seq;
    const inner_len: usize = 64;
    i = 0;
    while (i < inner_len) : (i += 1) g_inner[i] = 0;
    var nonce: [12]u8 = undefined;
    copyInto(nonce[0..12], g_session.server_iv[0..12]);
    var seq_be: [8]u8 = undefined;
    var k: usize = 0;
    while (k < 8) : (k += 1) {
        const shift: u6 = @intCast(u6, (7 - k) * 8);
        seq_be[k] = @intCast(u8, (seq >> shift) & 0xFF);
    }
    k = 0;
    while (k < 8) : (k += 1) nonce[4 + k] = nonce[4 + k] ^ seq_be[k];
    const wire_len0 = inner_len + 16;
    var aad0: [5]u8 = undefined;
    aad0[0] = 0x17;
    aad0[1] = 0x03;
    aad0[2] = 0x03;
    aad0[3] = @intCast(u8, wire_len0 >> 8);
    aad0[4] = @intCast(u8, wire_len0 & 0xFF);
    var tag0: [16]u8 = undefined;
    tls.sealFragment(g_session.suite, g_session.server_key[0..klen], &nonce, aad0[0..],
        g_inner[0..inner_len], g_ct[0..inner_len], &tag0) catch @panic("seal zero");
    copyInto(g_payload[0..inner_len], g_ct[0..inner_len]);
    copyInto(g_payload[inner_len .. inner_len + 16], tag0[0..16]);
    var saw = false;
    _ = tls.unprotectRecord13(g_session.suite, g_session.server_key[0..klen],
        g_session.server_iv[0..12], seq, g_payload[0..wire_len0], g_pt[0..]) catch |e| {
        ck(e == error.Corrupt, "all-zero inner corrupt");
        saw = true;
    };
    ck(saw, "all-zero inner rejected");
}

pub fn main() void {
    fx.initIdentity(0);
    checkBoundaries();
    checkDirectPadded();
    if (g_fail == 0) {
        std.io.write("tls padded record ok\n");
    } else {
        std.io.write("tls padded record FAIL\n");
    }
}
