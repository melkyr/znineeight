// stdlib_tls_large_chain_xmod — STDLIB std_tls handshake reassembly bounds.
//
// Task 11B keeps TLS_HANDSHAKE_MAX = 65536. A single SLH-DSA-SHA2-128f
// certificate padded with an unknown X.509 extension is sized so the TLS 1.3
// Certificate handshake message is exactly at the limit: 4 (handshake header)
// + 9 (context + list length + cert length + extensions length) + cert bytes.
// That chain is accepted and the handshake completes. A larger chain (70000
// DER bytes, 70013-byte message) is rejected explicitly with RecordTooLarge.
//
// GREEN (contract): deterministic byte-exact stdout `tls large chain ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const fx = @import("../stdlib_tls_hrr_xmod/fixture.zig");

var g_fail: u32 = 0;
var g_session: tls.TlsSession = undefined;
var g_rng: rand.Xoshiro256 = undefined;
var g_server_rng: rand.Xoshiro256 = undefined;

var g_ch1: [8192]u8 = undefined;
var g_ch1_len: usize = 0;
var g_ch1_msg: [8192]u8 = undefined;
var g_ch1_msg_len: usize = 0;

var g_flight: [160000]u8 = undefined;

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
    g_rng = rand.xoshiroInit(0x0BADF00D);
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
        .offer_pq = true,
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
    while (pos < raw.len) {
        var take: usize = chunk;
        if (take > raw.len - pos) take = raw.len - pos;
        _ = tls.tlsStep(&g_session, raw[pos .. pos + take], out[0..]) catch |e| {
            ck(e == want, what);
            return;
        };
        pos += take;
    }
    _ = tls.tlsStep(&g_session, "", out[0..]) catch |e| {
        ck(e == want, what);
        return;
    };
    @panic(what);
}

fn runAccept() !void {
    const cert_msg_total = 13 + fx.leaf_der_len;
    ck(cert_msg_total == tls.TLS_HANDSHAKE_MAX, "near-limit message exactly at cap");

    try startClient();
    g_server_rng = rand.xoshiroInit(0x51515151);
    const flight = try fx.buildFlight(g_flight[0..], &g_server_rng, fx.SuiteKind.sha256,
        0x001D, g_ch1_msg[0..g_ch1_msg_len], "", "", true);
    try feedEstablished(flight, 4096);

    ck(g_session.version == tls.TLS_VERSION_13, "tls13");
    ck(tls.fallbackUsed(&g_session), "classical fallback");
}

fn runReject() !void {
    const cert_msg_total = 13 + fx.leaf_der_len;
    ck(cert_msg_total > tls.TLS_HANDSHAKE_MAX, "over-limit message");

    try startClient();
    g_server_rng = rand.xoshiroInit(0x62626262);
    const flight = try fx.buildFlight(g_flight[0..], &g_server_rng, fx.SuiteKind.sha256,
        0x001D, g_ch1_msg[0..g_ch1_msg_len], "", "", false);
    feedExpectError(flight, 4096, error.RecordTooLarge, "over-limit chain rejected");
}

pub fn main() void {
    fx.initIdentity(65523);
    runAccept() catch @panic("near-limit accept");
    fx.initIdentity(70000);
    runReject() catch @panic("over-limit reject");
    if (g_fail == 0) {
        std.io.write("tls large chain ok\n");
    } else {
        std.io.write("tls large chain FAIL\n");
    }
}
