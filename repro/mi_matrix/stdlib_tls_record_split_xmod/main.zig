// stdlib_tls_record_split_xmod — STDLIB split/coalesced record reassembly (Task 32Ba).
//
// Pins:
//   - TLS 1.2 handshake messages split across multiple records and coalesced
//     into one record still reassemble and complete with identical client bytes
//   - TLS 1.3 encrypted application records split across input calls and
//     coalesced in one input are delivered intact
//   - a near-16640 padded TLS 1.3 record works when split across reads
//
// GREEN (contract): deterministic byte-exact stdout `tls record split ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const x509 = @import("std_x509.zig");
const fx = @import("../stdlib_tls_hrr_xmod/fixture.zig");
const ecdsa_aes = @import("../stdlib_tls12_handshake_xmod/ecdsa_aes_data.zig");

const group_x25519: u16 = 0x001D;

var g_fail: u32 = 0;
var g_session: tls.TlsSession = undefined;
var g_rng: rand.Xoshiro256 = undefined;
var g_server_rng: rand.Xoshiro256 = undefined;
var g_store_arena_buf: [32768]u8 = undefined;
var g_ch_msg: [8192]u8 = undefined;
var g_ch_msg_len: usize = 0;
var g_flight: [131072]u8 = undefined;
var g_mut: [tls.TLS_HANDSHAKE_MAX]u8 = undefined;
var g_inner: [17000]u8 = undefined;
var g_ct: [17000]u8 = undefined;
var g_payload: [17000]u8 = undefined;
var g_framed: [17000]u8 = undefined;
var g_big: [17000]u8 = undefined;
var g_big_len: usize = 0;
var g_small1: [256]u8 = undefined;
var g_small1_len: usize = 0;
var g_small2: [256]u8 = undefined;
var g_small2_len: usize = 0;
var g_read: [20000]u8 = undefined;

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

fn buildTls12Mutated() usize {
    const raw = ecdsa_aes.server_raw[0..];
    var hs_buf: [tls.TLS_HANDSHAKE_MAX]u8 = undefined;
    var hs_len: usize = 0;
    var ccs_pos: usize = 0;
    var pos: usize = 0;
    while (pos + 5 <= raw.len) {
        const ctype = raw[pos];
        const rlen = load16(raw[pos..], 3);
        const end = pos + 5 + rlen;
        ck(end <= raw.len, "server record bounds");
        if (ctype == tls.content_change_cipher_spec) {
            ccs_pos = pos;
            break;
        }
        ck(ctype == tls.content_handshake, "pre-ccs handshake");
        ck(hs_len + rlen <= hs_buf.len, "hs stream fits");
        copyInto(hs_buf[hs_len .. hs_len + rlen], raw[pos + 5 .. end]);
        hs_len += rlen;
        pos = end;
    }
    ck(ccs_pos > 0, "found ccs");

    // Split the first handshake message into tiny records, then coalesce all
    // remaining handshake messages into one record.
    var out_len: usize = 0;
    var chunk_sizes = [_]usize{ 7, 13, 100000 };
    var idx: usize = 0;
    var off: usize = 0;
    while (off < hs_len) {
        var take: usize = chunk_sizes[idx];
        if (take > hs_len - off) take = hs_len - off;
        g_mut[out_len] = tls.content_handshake;
        g_mut[out_len + 1] = 0x03;
        g_mut[out_len + 2] = 0x03;
        g_mut[out_len + 3] = @intCast(u8, take >> 8);
        g_mut[out_len + 4] = @intCast(u8, take & 0xFF);
        copyInto(g_mut[out_len + 5 .. out_len + 5 + take], hs_buf[off .. off + take]);
        out_len += 5 + take;
        off += take;
        idx += 1;
    }
    const tail = raw.len - ccs_pos;
    copyInto(g_mut[out_len .. out_len + tail], raw[ccs_pos..]);
    out_len += tail;
    return out_len;
}

fn checkTls12() void {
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
    var sends: usize = 0;
    const first = tls.tlsStep(&g_session, "", out[0..]) catch @panic("hello");
    switch (first) {
        .send => |bytes| {
            sends += 1;
            ck(eqBytes(bytes, ecdsa_aes.client_hello[0..]), "client hello bytes");
        },
        else => @panic("hello action"),
    }

    const mut_len = buildTls12Mutated();
    var pos: usize = 0;
    var established = false;
    var app_buf: [tls.TLS_MAX_RECORD]u8 = undefined;
    var app_len: usize = 0;
    while (pos < mut_len or !established) {
        var input: []const u8 = "";
        if (pos < mut_len) {
            var take: usize = 53;
            if (take > mut_len - pos) take = mut_len - pos;
            input = g_mut[pos .. pos + take];
            pos += take;
        }
        const act = tls.tlsStep(&g_session, input, out[0..]) catch @panic("step");
        var waiting = false;
        switch (act) {
            .send => |bytes| {
                sends += 1;
                if (sends == 2) ck(eqBytes(bytes, ecdsa_aes.client_flight[0..]), "client flight bytes");
            },
            .recv => |_| waiting = true,
            .wait => |_| waiting = true,
            .established => established = true,
            .closed => @panic("closed"),
            else => {},
        }
        var rd: [tls.TLS_MAX_RECORD]u8 = undefined;
        const n = tls.tlsRead(&g_session, rd[0..]) catch @panic("read");
        if (n > 0) {
            ck(app_len + n <= app_buf.len, "app fits");
            copyInto(app_buf[app_len .. app_len + n], rd[0..n]);
            app_len += n;
        }
        if (waiting and pos >= mut_len and !established) @panic("stuck");
        if (established and pos >= mut_len) break;
    }
    ck(sends == 2 and established, "tls12 established");
    ck(app_len == ecdsa_aes.app_plain.len and eqBytes(app_buf[0..app_len], ecdsa_aes.app_plain[0..]), "tls12 app plain");
}

fn startTls13() void {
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
    const act = tls.tlsStep(&g_session, "", out[0..]) catch @panic("hello13");
    switch (act) {
        .send => |bytes| {
            const msg = recordHandshake(bytes);
            copyInto(g_ch_msg[0..msg.len], msg);
            g_ch_msg_len = msg.len;
        },
        else => @panic("hello13 action"),
    }
}

fn feed13(raw: []const u8) void {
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
        const act = tls.tlsStep(&g_session, input, out[0..]) catch @panic("step13");
        var waiting = false;
        switch (act) {
            .send => |_| {},
            .recv => |_| waiting = true,
            .wait => |_| waiting = true,
            .established => established = true,
            .closed => @panic("closed13"),
            else => {},
        }
        if (waiting and pos >= raw.len and !established) @panic("stuck13");
        if (established and pos >= raw.len) break;
    }
    ck(established, "tls13 established");
}

fn buildAppRecord(content: []const u8, pad_len: usize, seq: u64) []const u8 {
    const inner_len = content.len + 1 + pad_len;
    ck(inner_len <= 16624, "inner fits");
    copyInto(g_inner[0..content.len], content);
    g_inner[content.len] = tls.content_application_data;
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
        g_inner[0..inner_len], g_ct[0..inner_len], &tag) catch @panic("seal app");
    copyInto(g_payload[0..inner_len], g_ct[0..inner_len]);
    copyInto(g_payload[inner_len .. inner_len + 16], tag[0..16]);
    const flen = tls.encodeRecord(tls.content_application_data, tls.TLS_VERSION_12,
        g_payload[0..wire_len], g_framed[0..]) catch @panic("encode app");
    return g_framed[0..flen];
}

fn checkTls13() void {
    startTls13();
    g_server_rng = rand.xoshiroInit(0x0A0B0C0D);
    const flight = fx.buildFlight(g_flight[0..], &g_server_rng, fx.SuiteKind.sha256,
        group_x25519, g_ch_msg[0..g_ch_msg_len], "", "", true) catch @panic("flight");
    feed13(flight);

    var content: [12000]u8 = undefined;
    var i: usize = 0;
    while (i < content.len) : (i += 1) content[i] = @intCast(u8, (i * 7 + 11) & 0xFF);
    const pad_len: usize = 16624 - content.len - 1;
    var seq = g_session.read_seq;
    const big = buildAppRecord(content[0..], pad_len, seq);
    g_big_len = big.len;
    copyInto(g_big[0..g_big_len], big);
    seq += 1;

    const s1 = buildAppRecord("abc", 0, seq);
    g_small1_len = s1.len;
    copyInto(g_small1[0..g_small1_len], s1);
    seq += 1;
    const s2 = buildAppRecord("def", 0, seq);
    g_small2_len = s2.len;
    copyInto(g_small2[0..g_small2_len], s2);
    seq += 1;

    // Split the big record's bytes across several tlsStep calls.
    var out: [8192]u8 = undefined;
    var off: usize = 0;
    var chunks = [_]usize{ 1, 2, 5, 13, g_big_len };
    var ci: usize = 0;
    while (off < g_big_len) {
        var take: usize = chunks[ci];
        if (take > g_big_len - off) take = g_big_len - off;
        _ = tls.tlsStep(&g_session, g_big[off .. off + take], out[0..]) catch @panic("step split");
        off += take;
        ci += 1;
    }
    const rn = tls.tlsRead(&g_session, g_read[0..]) catch @panic("read big");
    ck(rn == content.len, "big split length");
    ck(eqBytes(g_read[0..rn], content[0..]), "big split bytes");

    // Coalesce two records into a single input buffer.
    var joined: [512]u8 = undefined;
    copyInto(joined[0..g_small1_len], g_small1[0..g_small1_len]);
    copyInto(joined[g_small1_len .. g_small1_len + g_small2_len], g_small2[0..g_small2_len]);
    _ = tls.tlsStep(&g_session, joined[0 .. g_small1_len + g_small2_len], out[0..]) catch @panic("step coalesce");
    const rsn = tls.tlsRead(&g_session, g_read[0..]) catch @panic("read small");
    ck(rsn == 6, "coalesced length");
    ck(eqBytes(g_read[0..6], "abcdef"), "coalesced bytes");
}

pub fn main() void {
    fx.initIdentity(0);
    checkTls12();
    checkTls13();
    if (g_fail == 0) {
        std.io.write("tls record split ok\n");
    } else {
        std.io.write("tls record split FAIL\n");
    }
}
