// stdlib_tls12_ems_scsv_xmod — STDLIB TLS 1.2 EMS + SCSV (Task 32Ba).
//
// Pins:
//   - TLS 1.2-only and combined ClientHellos offer TLS_EMPTY_RENEGOTIATION_INFO_SCSV
//     (0x00FF) in cipher_suites and the extended_master_secret extension (0x0017)
//   - negotiated EMS: ServerHello echoes 0x0017 -> master_secret comes from
//     PRF(premaster, "extended master secret", session_hash) and the handshake
//     completes against a captured OpenSSL flight
//   - fallback: a server that does not echo EMS completes with the legacy
//     PRF(premaster, "master secret", client_random || server_random)
//
// GREEN (contract): deterministic byte-exact stdout `tls12 ems scsv ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const x509 = @import("std_x509.zig");
const d = @import("ems_data.zig");

var g_fail: u32 = 0;
var g_session: tls.TlsSession = undefined;
var g_rng: rand.Xoshiro256 = undefined;
var g_store_arena_buf: [32768]u8 = undefined;
var g_ch: [8192]u8 = undefined;
var g_ch_len: usize = 0;
var g_empty_app: [1]u8 = undefined;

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

fn load24(in: []const u8, off: usize) usize {
    return (@intCast(usize, in[off]) << 16) |
        (@intCast(usize, in[off + 1]) << 8) |
        @intCast(usize, in[off + 2]);
}

fn recordHandshake(record: []const u8) []const u8 {
    return record[5 .. 5 + load16(record, 3)];
}

fn startHello(minv: u16, maxv: u16) !void {
    g_rng = rand.xoshiroInit(0x0123456789abcdef);
    var cfg = tls.TlsConfig{
        .hostname = "localhost",
        .store = undefined,
        .rng = &g_rng,
        .now_unix = 1800000000,
        .min_version = minv,
        .max_version = maxv,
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
    // tlsInit copies the config; the store pointer is not dereferenced during
    // ClientHello generation, so use a stack store object via a local config.
    var cfg2 = cfg;
    cfg2.store = undefined;
    tls.tlsInit(&g_session, &cfg2);
    var out: [8192]u8 = undefined;
    const act = try tls.tlsStep(&g_session, "", out[0..]);
    switch (act) {
        .send => |bytes| {
            ck(bytes.len <= g_ch.len, "ch fits");
            copyInto(g_ch[0..bytes.len], bytes);
            g_ch_len = bytes.len;
        },
        else => return error.BadAction,
    }
}

fn clientHelloMsg(msg_out: []u8) []const u8 {
    const msg = recordHandshake(g_ch[0..g_ch_len]);
    copyInto(msg_out[0..msg.len], msg);
    return msg_out[0..msg.len];
}

fn suiteOffered(msg: []const u8, want: u16) bool {
    const hlen = load24(msg, 1);
    const body = msg[4 .. 4 + hlen];
    var pos: usize = 34;
    const sid_len = @intCast(usize, body[pos]);
    pos += 1 + sid_len;
    const suites_len = @intCast(usize, load16(body, pos));
    pos += 2;
    var i: usize = 0;
    while (i + 1 < suites_len) : (i += 2) {
        if (load16(body, pos + i) == want) return true;
    }
    return false;
}

fn findExt(msg: []const u8, ext_want: u16, out: []u8, out_len: *usize) bool {
    out_len.* = 0;
    const hlen = load24(msg, 1);
    const body = msg[4 .. 4 + hlen];
    var pos: usize = 34;
    const sid_len = @intCast(usize, body[pos]);
    pos += 1 + sid_len;
    const suites_len = @intCast(usize, load16(body, pos));
    pos += 2 + suites_len;
    const comp_len = @intCast(usize, body[pos]);
    pos += 1 + comp_len;
    const ext_total = @intCast(usize, load16(body, pos));
    pos += 2;
    const end = pos + ext_total;
    while (pos + 4 <= end) {
        const t = load16(body, pos);
        const l = @intCast(usize, load16(body, pos + 2));
        pos += 4;
        if (t == ext_want) {
            if (l > out.len) return false;
            copyInto(out[0..l], body[pos .. pos + l]);
            out_len.* = l;
            return true;
        }
        pos += l;
    }
    return false;
}

fn checkOffer(minv: u16, maxv: u16, what: []const u8) void {
    startHello(minv, maxv) catch @panic(what);
    var msg_buf: [8192]u8 = undefined;
    const msg = clientHelloMsg(msg_buf[0..]);
    ck(suiteOffered(msg, 0x00FF), what);
    var ext_buf: [64]u8 = undefined;
    var ext_len: usize = 0;
    ck(findExt(msg, 0x0017, ext_buf[0..], &ext_len), what);
    ck(ext_len == 0, what);
    ck(g_session.ems_offered, what);
}

fn drive(server_raw: []const u8, client_hello: []const u8, client_flight: []const u8,
    app_plain: []const u8, want_ems: bool, want_master: []const u8,
    want_session_hash: []const u8) void
{
    var arena = std.arena.init(g_store_arena_buf[0..]);
    var store: x509.TrustStore = undefined;
    x509.trustStoreLoad(&arena, d.store_bin[0..], &store) catch @panic("store load");
    g_rng = rand.xoshiroInit(d.seed);
    var cfg = tls.TlsConfig{
        .hostname = d.hostname[0..],
        .store = &store,
        .rng = &g_rng,
        .now_unix = d.now_unix,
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
    const first = tls.tlsStep(&g_session, "", out[0..]) catch @panic("hello step");
    switch (first) {
        .send => |bytes| {
            sends += 1;
            ck(bytes.len == client_hello.len, "client hello len");
            ck(eqBytes(bytes, client_hello), "client hello bytes");
        },
        else => @panic("hello action"),
    }

    var pos: usize = 0;
    var established = false;
    var app_buf: [tls.TLS_MAX_RECORD]u8 = undefined;
    var app_len: usize = 0;
    while (pos < server_raw.len or !established) {
        var input: []const u8 = "";
        if (pos < server_raw.len) {
            var take: usize = 97;
            if (take > server_raw.len - pos) take = server_raw.len - pos;
            input = server_raw[pos .. pos + take];
            pos += take;
        }
        const act = tls.tlsStep(&g_session, input, out[0..]) catch @panic("step");
        var waiting = false;
        switch (act) {
            .send => |bytes| {
                sends += 1;
                if (sends == 2) {
                    ck(bytes.len == client_flight.len, "client flight len");
                    ck(eqBytes(bytes, client_flight), "client flight bytes");
                }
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
        if (waiting and pos >= server_raw.len and !established) @panic("stuck");
        if (established and pos >= server_raw.len) break;
    }
    ck(sends == 2 and established, "established");
    ck(g_session.ems_negotiated == want_ems, "ems negotiated state");
    ck(eqBytes(g_session.master[0..48], want_master), "master secret");
    if (want_ems) {
        ck(eqBytes(g_session.ems_session_hash[0..], want_session_hash), "ems session hash");
    }
    ck(app_len == app_plain.len and eqBytes(app_buf[0..app_len], app_plain), "app plaintext");
}

pub fn main() void {
    checkOffer(tls.TLS_VERSION_12, tls.TLS_VERSION_12, "tls12 offer");
    checkOffer(tls.TLS_VERSION_12, tls.TLS_VERSION_13, "combined offer");
    drive(d.server_raw[0..], d.client_hello[0..], d.client_flight[0..], d.app_plain[0..],
        true, d.master_secret[0..], d.ems_session_hash[0..]);
    g_empty_app[0] = 0;
    drive(d.noems_server_raw[0..], d.noems_client_hello[0..], d.noems_client_flight[0..],
        g_empty_app[0..0], false, d.noems_master_secret[0..], d.ems_session_hash[0..]);
    if (g_fail == 0) {
        std.io.write("tls12 ems scsv ok\n");
    } else {
        std.io.write("tls12 ems scsv FAIL\n");
    }
}
