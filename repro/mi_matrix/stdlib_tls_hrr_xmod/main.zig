// stdlib_tls_hrr_xmod — STDLIB std_tls TLS 1.3 HelloRetryRequest (Task 11B).
//
// Drives the client against a synthetic server that first rejects the offered
// key share and returns a HelloRetryRequest for secp256r1 (a group in
// supported_groups but absent from the first key_share), then completes a
// full TLS 1.3 handshake after ClientHello2.
//
// Coverage:
//   - only secp256r1 is a legal retry group in this profile: x25519 is already
//     in the first key_share (HandshakeFailed), unknown groups are
//     UnsupportedGroup, and a second HRR aborts (HandshakeFailed)
//   - the retry suite and group must be advertised by the client; an HRR with
//     an unexpected or duplicate extension aborts (HandshakeFailed)
//   - a ServerHello that switches away from the HRR-selected suite aborts
//     (HandshakeFailed), even when both suites were offered
//   - message_hash(ClientHello1) transcript replacement under SHA-256 (0x1301)
//     and SHA-384 (0x1302), plus the real group ECDH after the retry
//   - cookie extension echo in ClientHello2 (raw extension_data preserved)
//   - the whole HRR + server flight delivered one byte at a time
//
// GREEN (contract): deterministic byte-exact stdout `tls hrr ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const fx = @import("fixture.zig");

const group_secp256r1: u16 = 0x0017;
const group_x25519: u16 = 0x001D;
const sig_slh_sha2_128f: u16 = 0x0912;

var g_fail: u32 = 0;
var g_session: tls.TlsSession = undefined;
var g_rng: rand.Xoshiro256 = undefined;
var g_server_rng: rand.Xoshiro256 = undefined;

var g_ch1: [8192]u8 = undefined;
var g_ch1_len: usize = 0;
var g_ch1_msg: [8192]u8 = undefined;
var g_ch1_msg_len: usize = 0;

var g_ch2: [8192]u8 = undefined;
var g_ch2_len: usize = 0;
var g_ch2_msg: [8192]u8 = undefined;
var g_ch2_msg_len: usize = 0;

var g_hrr_msg: [2048]u8 = undefined;
var g_hrr_msg_len: usize = 0;
var g_hrr_rec: [4096]u8 = undefined;
var g_hrr_rec_len: usize = 0;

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

fn startClient(kind: fx.SuiteKind, offer_aes256: bool) !void {
    try startClientEx(kind, offer_aes256, tls.TLS_VERSION_12, false);
}

fn startClientEx(kind: fx.SuiteKind, offer_aes256: bool, min_version: u16, offer_pq: bool) !void {
    g_rng = rand.xoshiroInit(0x0123456789abcdef);
    var cfg = tls.TlsConfig{
        .hostname = fx.hostname[0..],
        .store = fx.trustStore(),
        .rng = &g_rng,
        .now_unix = fx.now_unix,
        .min_version = min_version,
        .max_version = tls.TLS_VERSION_13,
        .trust_mode = .ca,
        .alpn_h2 = false,
        .prefer_chacha20 = false,
        .offer_aes256 = offer_aes256,
        .offer_pq = offer_pq,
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
            ck(bytes.len <= g_ch1.len, "client hello fits");
            copyInto(g_ch1[0..bytes.len], bytes);
            g_ch1_len = bytes.len;
            const msg = recordHandshake(bytes);
            copyInto(g_ch1_msg[0..msg.len], msg);
            g_ch1_msg_len = msg.len;
        },
        else => return error.BadAction,
    }
}

fn buildHrr(kind: fx.SuiteKind, group: u16, cookie: []const u8) void {
    g_hrr_msg_len = fx.buildHrrMsg(g_hrr_msg[0..], kind, group, cookie);
    g_hrr_rec_len = fx.appendRecord(g_hrr_rec[0..], 0, tls.content_handshake,
        g_hrr_msg[0..g_hrr_msg_len]);
}

fn buildHrrEx(suite: u16, group: u16, extra_type: u16, extra_data: []const u8) void {
    g_hrr_msg_len = fx.buildHrrMsgEx(g_hrr_msg[0..], suite, group, "", extra_type, extra_data);
    g_hrr_rec_len = fx.appendRecord(g_hrr_rec[0..], 0, tls.content_handshake,
        g_hrr_msg[0..g_hrr_msg_len]);
}

fn sendHrr(chunk: usize) !void {
    var out: [8192]u8 = undefined;
    var pos: usize = 0;
    g_ch2_len = 0;
    while (pos < g_hrr_rec_len) {
        var take: usize = chunk;
        if (take > g_hrr_rec_len - pos) take = g_hrr_rec_len - pos;
        const act = try tls.tlsStep(&g_session, g_hrr_rec[pos .. pos + take], out[0..]);
        pos += take;
        switch (act) {
            .send => |bytes| {
                copyInto(g_ch2[0..bytes.len], bytes);
                g_ch2_len = bytes.len;
            },
            else => {},
        }
    }
    if (g_ch2_len == 0) {
        const act = try tls.tlsStep(&g_session, "", out[0..]);
        switch (act) {
            .send => |bytes| {
                copyInto(g_ch2[0..bytes.len], bytes);
                g_ch2_len = bytes.len;
            },
            else => {},
        }
    }
    if (g_ch2_len == 0) return error.NoClientHello2;
    const msg = recordHandshake(g_ch2[0..g_ch2_len]);
    copyInto(g_ch2_msg[0..msg.len], msg);
    g_ch2_msg_len = msg.len;
}

fn feedEstablished(raw: []const u8, chunk: usize) !void {
    var out: [8192]u8 = undefined;
    var pos: usize = 0;
    var established = false;
    while (pos < raw.len or !established) {
        var input: []const u8 = "";
        if (pos < raw.len) {
            var take: usize = chunk;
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
            .closed => {
                if (!established) return error.Closed;
            },
            else => {},
        }
        if (waiting and pos >= raw.len and !established) return error.HandshakeFailed;
        if (established and pos >= raw.len) break;
    }
    if (!established) return error.HandshakeFailed;
}

fn feedExpectError(raw: []const u8, chunk: usize, want: tls.TlsError, what: []const u8) void {
    var out: [8192]u8 = undefined;
    var pos: usize = 0;
    var sent = false;
    while (pos < raw.len) {
        var take: usize = chunk;
        if (take > raw.len - pos) take = raw.len - pos;
        const act = tls.tlsStep(&g_session, raw[pos .. pos + take], out[0..]) catch |e| {
            ck(!sent, what);
            ck(e == want, what);
            return;
        };
        switch (act) {
            .send => |_| sent = true,
            else => {},
        }
        pos += take;
    }
    _ = tls.tlsStep(&g_session, "", out[0..]) catch |e| {
        ck(!sent, what);
        ck(e == want, what);
        return;
    };
    @panic(what);
}

fn checkCh2(cookie: []const u8) void {

    var share: [65]u8 = undefined;
    ck(fx.clientKeyShare(g_ch2_msg[0..g_ch2_msg_len], group_secp256r1, share[0..]), "CH2 retry share");
    var no_share: [65]u8 = undefined;
    ck(!fx.clientKeyShare(g_ch1_msg[0..g_ch1_msg_len], group_secp256r1, no_share[0..]), "CH1 had no p256 share");
    ck(g_ch1_len != g_ch2_len or !bytesEqual(g_ch1[0..g_ch1_len], g_ch2[0..g_ch2_len]), "CH2 differs from CH1");

    if (cookie.len > 0) {
        var ext: [1024]u8 = undefined;
        var ext_len: usize = 0;
        ck(fx.clientExtension(g_ch2_msg[0..g_ch2_msg_len], 0x002C, ext[0..], &ext_len), "CH2 cookie present");
        ck(ext_len == 2 + cookie.len, "cookie echo length");
        ck(load16(ext[0..], 0) == cookie.len, "cookie echo inner length");
        ck(bytesEqual(ext[2 .. 2 + cookie.len], cookie), "cookie echo bytes");
    } else {
        var ext: [8]u8 = undefined;
        var ext_len: usize = 0;
        ck(!fx.clientExtension(g_ch2_msg[0..g_ch2_msg_len], 0x002C, ext[0..], &ext_len), "no cookie echo");
    }
}

fn bytesEqual(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}


fn runHrr(kind: fx.SuiteKind, cookie: []const u8, chunk: usize) !void {
    try startClient(kind, kind == fx.SuiteKind.sha384);
    buildHrr(kind, group_secp256r1, cookie);
    try sendHrr(chunk);
    checkCh2(cookie);

    g_server_rng = rand.xoshiroInit(0x0A0B0C0D);
    const flight = try fx.buildFlight(g_flight[0..], &g_server_rng, kind, group_secp256r1,
        g_ch1_msg[0..g_ch1_msg_len], g_hrr_msg[0..g_hrr_msg_len], g_ch2_msg[0..g_ch2_msg_len], true);
    try feedEstablished(flight, chunk);

    ck(g_session.version == tls.TLS_VERSION_13, "tls13");
    ck(g_session.suite == fx.suiteEnum(kind), "suite");
    ck(g_session.peer_group == group_secp256r1, "retry group selected");
    ck(tls.peerCertSigAlg(&g_session) == sig_slh_sha2_128f, "cert sig");
}

fn runSecondHrrAbort() !void {
    try startClient(fx.SuiteKind.sha256, false);
    buildHrr(fx.SuiteKind.sha256, group_secp256r1, "second");
    try sendHrr(97);
    feedExpectError(g_hrr_rec[0..g_hrr_rec_len], 97, error.HandshakeFailed, "second HRR aborts");
}

fn runIllegalGroup() !void {
    try startClient(fx.SuiteKind.sha256, false);
    buildHrr(fx.SuiteKind.sha256, group_x25519, "");
    feedExpectError(g_hrr_rec[0..g_hrr_rec_len], 97, error.HandshakeFailed, "already-offered group retry");

    try startClient(fx.SuiteKind.sha256, false);
    buildHrr(fx.SuiteKind.sha256, 0x001A, "");
    feedExpectError(g_hrr_rec[0..g_hrr_rec_len], 97, error.UnsupportedGroup, "unknown retry group");
}


fn runNotAdvertised() !void {
    // offer_pq=true with min_version TLS 1.3 omits secp256r1 from
    // supported_groups (offer_12 is false). An HRR naming it must be rejected
    // and must not emit a ClientHello2 key_share for the unadvertised group.
    try startClientEx(fx.SuiteKind.sha256, false, tls.TLS_VERSION_13, true);
    buildHrr(fx.SuiteKind.sha256, group_secp256r1, "");
    feedExpectError(g_hrr_rec[0..g_hrr_rec_len], 97, error.UnsupportedGroup, "retry group not advertised");
}

fn runHrrExtensionNegatives() !void {
    // An HRR may only carry supported_versions, key_share and cookie, and at
    // most one of each. Anything else must fail closed before ClientHello2.
    try startClient(fx.SuiteKind.sha256, false);
    buildHrrEx(fx.suiteId(fx.SuiteKind.sha256), group_secp256r1, 0x1234, "");
    feedExpectError(g_hrr_rec[0..g_hrr_rec_len], 97, error.HandshakeFailed, "unexpected hrr extension");

    const vers = [_]u8{ 0x03, 0x04 };
    try startClient(fx.SuiteKind.sha256, false);
    buildHrrEx(fx.suiteId(fx.SuiteKind.sha256), group_secp256r1, 0x002b, vers[0..]);
    feedExpectError(g_hrr_rec[0..g_hrr_rec_len], 97, error.HandshakeFailed, "duplicate hrr extension");
}

fn runSuiteMismatch() !void {
    // HRR selects 0x1301 and the offered client also advertises 0x1302, so a
    // ServerHello that switches to 0x1302 is well-formed but must be rejected
    // for not matching the retry suite. Only the ServerHello record is fed:
    // accepting it (and awaiting more records) is the RED failure.
    try startClient(fx.SuiteKind.sha256, true);
    buildHrr(fx.SuiteKind.sha256, group_secp256r1, "");
    try sendHrr(97);

    var rec: [512]u8 = undefined;
    const n = fx.buildServerHelloRecord(rec[0..], fx.SuiteKind.sha384, group_secp256r1);
    feedExpectError(rec[0..n], 97, error.HandshakeFailed, "hrr/serverhello suite mismatch");
}


pub fn main() void {
    fx.initIdentity(0);
    runHrr(fx.SuiteKind.sha256, "task11b-cookie", 97) catch @panic("sha256 hrr");
    runHrr(fx.SuiteKind.sha384, "task11b-cookie", 1) catch @panic("sha384 hrr");
    runSecondHrrAbort() catch @panic("second hrr");
    runIllegalGroup() catch @panic("illegal group");
    runNotAdvertised() catch @panic("not advertised");
    runHrrExtensionNegatives() catch @panic("hrr extension negatives");
    runSuiteMismatch() catch @panic("suite mismatch");
    if (g_fail == 0) {
        std.io.write("tls hrr ok\n");
    } else {
        std.io.write("tls hrr FAIL\n");
    }
}
