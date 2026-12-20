// stdlib_tls_hrr_p256_ccs_xmod — STDLIB std_tls HRR cookie/P-256/CCS (Task 32Ba).
//
// Drives a TLS 1.3 HelloRetryRequest for secp256r1 with a cookie, then feeds
// middlebox-compatibility ChangeCipherSpec records:
//   - a CCS immediately after the HRR (while the negotiated version is still
//     being resolved; must be ignored once HRR is accepted)
//   - two interleaved CCS records after ServerHello
// The handshake must complete with P-256 selected, the cookie echoed, and the
// CCS records absent from the transcript.
//
// GREEN (contract): deterministic byte-exact stdout `tls hrr ccs ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const fx = @import("../stdlib_tls_hrr_xmod/fixture.zig");

const group_secp256r1: u16 = 0x0017;
const sig_slh_sha2_128f: u16 = 0x0912;

var g_fail: u32 = 0;
var g_session: tls.TlsSession = undefined;
var g_rng: rand.Xoshiro256 = undefined;
var g_server_rng: rand.Xoshiro256 = undefined;
var g_ch1_msg: [8192]u8 = undefined;
var g_ch1_msg_len: usize = 0;
var g_ch2_msg: [8192]u8 = undefined;
var g_ch2_msg_len: usize = 0;
var g_hrr_msg: [2048]u8 = undefined;
var g_hrr_msg_len: usize = 0;
var g_hrr_rec: [4096]u8 = undefined;
var g_hrr_rec_len: usize = 0;
var g_flight: [131072]u8 = undefined;
var g_mixed: [131072]u8 = undefined;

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

fn appendCcs(out: []u8, off_in: usize) usize {
    var off = off_in;
    out[off] = tls.content_change_cipher_spec;
    out[off + 1] = 0x03;
    out[off + 2] = 0x03;
    out[off + 3] = 0x00;
    out[off + 4] = 0x01;
    out[off + 5] = 0x01;
    return off + 6;
}

fn startClient() !void {
    g_rng = rand.xoshiroInit(0x0123456789abcdef);
    var cfg = tls.TlsConfig{
        .hostname = fx.hostname[0..],
        .store = fx.trustStore(),
        .rng = &g_rng,
        .now_unix = fx.now_unix,
        .min_version = tls.TLS_VERSION_12,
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

fn feedChunk(raw: []const u8, out_buf: *[8192]u8) !void {
    var pos: usize = 0;
    while (pos < raw.len) {
        var take: usize = 97;
        if (take > raw.len - pos) take = raw.len - pos;
        const act = try tls.tlsStep(&g_session, raw[pos .. pos + take], out_buf[0..]);
        switch (act) {
            .send => |bytes| {
                if (g_ch2_msg_len == 0) {
                    const msg = recordHandshake(bytes);
                    ck(msg.len <= g_ch2_msg.len, "ch2 fits");
                    copyInto(g_ch2_msg[0..msg.len], msg);
                    g_ch2_msg_len = msg.len;
                }
            },
            .closed => return error.Closed,
            else => {},
        }
        pos += take;
    }
}

fn feedEstablished(raw: []const u8, out_buf: *[8192]u8) !void {
    var pos: usize = 0;
    var established = false;
    while (pos < raw.len or !established) {
        var input: []const u8 = "";
        if (pos < raw.len) {
            var take: usize = 113;
            if (take > raw.len - pos) take = raw.len - pos;
            input = raw[pos .. pos + take];
            pos += take;
        }
        const act = try tls.tlsStep(&g_session, input, out_buf[0..]);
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
    startClient() catch @panic("start");
    g_hrr_msg_len = fx.buildHrrMsg(g_hrr_msg[0..], fx.SuiteKind.sha256,
        group_secp256r1, "ccs-cookie");
    g_hrr_rec_len = fx.appendRecord(g_hrr_rec[0..], 0, tls.content_handshake,
        g_hrr_msg[0..g_hrr_msg_len]);

    var out: [8192]u8 = undefined;
    feedChunk(g_hrr_rec[0..g_hrr_rec_len], &out) catch @panic("feed hrr");
    ck(g_ch2_msg_len > 0, "client hello 2 produced");
    var share: [65]u8 = undefined;
    ck(fx.clientKeyShare(g_ch2_msg[0..g_ch2_msg_len], group_secp256r1, share[0..]), "ch2 p256 share");
    var ext: [1024]u8 = undefined;
    var ext_len: usize = 0;
    ck(fx.clientExtension(g_ch2_msg[0..g_ch2_msg_len], 0x002C, ext[0..], &ext_len), "ch2 cookie");
    ck(ext_len == 2 + "ccs-cookie".len, "cookie len");
    ck(load16(ext[0..], 0) == "ccs-cookie".len, "cookie inner len");
    ck(eqBytes(ext[2 .. 2 + "ccs-cookie".len], "ccs-cookie"), "cookie echo");

    // CCS immediately after HRR (before ServerHello) must be ignored.
    var ccs: [6]u8 = undefined;
    _ = appendCcs(ccs[0..], 0);
    feedChunk(ccs[0..], &out) catch @panic("ccs after hrr");

    g_server_rng = rand.xoshiroInit(0x0A0B0C0D);
    const flight = fx.buildFlight(g_flight[0..], &g_server_rng, fx.SuiteKind.sha256,
        group_secp256r1, g_ch1_msg[0..g_ch1_msg_len], g_hrr_msg[0..g_hrr_msg_len],
        g_ch2_msg[0..g_ch2_msg_len], true) catch @panic("flight");

    // Interleave two CCS records after the first flight record (ServerHello).
    const rec0_len = 5 + load16(flight, 3);
    ck(rec0_len <= flight.len, "server hello record");
    var off: usize = 0;
    copyInto(g_mixed[0..rec0_len], flight[0..rec0_len]);
    off = rec0_len;
    off = appendCcs(g_mixed[0..], off);
    off = appendCcs(g_mixed[0..], off);
    copyInto(g_mixed[off .. off + (flight.len - rec0_len)], flight[rec0_len..]);
    off += flight.len - rec0_len;

    feedEstablished(g_mixed[0..off], &out) catch @panic("establish");

    ck(g_session.version == tls.TLS_VERSION_13, "tls13");
    ck(g_session.suite == fx.suiteEnum(fx.SuiteKind.sha256), "suite sha256");
    ck(g_session.peer_group == group_secp256r1, "p256 selected");
    ck(tls.peerCertSigAlg(&g_session) == sig_slh_sha2_128f, "cert sig");

    if (g_fail == 0) {
        std.io.write("tls hrr ccs ok\n");
    } else {
        std.io.write("tls hrr ccs FAIL\n");
    }
}
