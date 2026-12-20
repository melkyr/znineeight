// stdlib_tls_sig512_xmod — STDLIB SHA-512/PKCS1 signature interop (Task 32Ba).
//
// Pins:
//   - X.509 ECDSA-with-SHA512 verification on P-256 and P-384 certificates
//   - TLS 1.2 SKE verification for RSA-PKCS1 SHA-384 (0x0501), RSA-PKCS1
//     SHA-512 (0x0601), RSA-PSS SHA-512 (0x0806)
//   - TLS 1.3 CertificateVerify RSA-PSS SHA-512 (0x0806) accepted
//   - TLS 1.3 CertificateVerify PKCS#1 SHA-384/SHA-512 still rejected
//   - ClientHello signature_algorithms offers the new schemes
//
// GREEN (contract): deterministic byte-exact stdout `tls sig512 ok\n`.
const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const x509 = @import("std_x509.zig");
const certs = @import("certs_data.zig");
const d = @import("sig512_data.zig");

const NOW: i64 = 1900000000;

var g_fail: u32 = 0;
var g_session: tls.TlsSession = undefined;
var g_rng: rand.Xoshiro256 = undefined;
var g_store_arena_buf: [32768]u8 = undefined;
var g_build_arena_buf: [32768]u8 = undefined;
var g_tmp_buf: [16384]u8 = undefined;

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

fn writeU16Le(out: []u8, off: usize, v: usize) void {
    out[off] = @intCast(u8, v & 0xff);
    out[off + 1] = @intCast(u8, (v >> 8) & 0xff);
}

fn writeU32Le(out: []u8, off: usize, v: i64) void {
    const u = @intCast(u32, v);
    out[off] = @intCast(u8, u & 0xff);
    out[off + 1] = @intCast(u8, (u >> 8) & 0xff);
    out[off + 2] = @intCast(u8, (u >> 16) & 0xff);
    out[off + 3] = @intCast(u8, (u >> 24) & 0xff);
}

fn buildStoreFromRoot(root_der: []const u8, out: []u8) usize {
    var root: x509.Cert = undefined;
    x509.x509Parse(root_der, &root) catch @panic("root parse");
    const total = 16 + 12 + root.subject.len + root.spki.len;
    ck(total <= out.len, "store size");
    out[0] = 'Z';
    out[1] = '9';
    out[2] = '8';
    out[3] = 'C';
    out[4] = 'A';
    out[5] = '1';
    out[6] = '0';
    out[7] = '0';
    writeU32Le(out, 8, 1);
    writeU32Le(out, 12, @intCast(i64, total));
    writeU16Le(out, 16, root.subject.len);
    writeU16Le(out, 18, root.spki.len);
    writeU32Le(out, 20, root.not_before);
    writeU32Le(out, 24, root.not_after);
    copyInto(out[28 .. 28 + root.subject.len], root.subject);
    copyInto(out[28 + root.subject.len .. total], root.spki);
    return total;
}

fn expectChainOk(root_der: []const u8, leaf_der: []const u8, what: []const u8) void {
    const sn = buildStoreFromRoot(root_der, g_tmp_buf[0..]);
    var ar = std.arena.init(g_store_arena_buf[0..]);
    var store: x509.TrustStore = undefined;
    x509.trustStoreLoad(&ar, g_tmp_buf[0..sn], &store) catch @panic("store load");
    var none: [1][]const u8 = undefined;
    x509.x509VerifyChainPolicy(&ar, leaf_der, none[0..0], &store, "localhost", NOW, x509.strict_policy) catch @panic(what);
}

fn checkX509Sha512() void {
    var c: x509.Cert = undefined;
    x509.x509Parse(certs.leaf256sha512_der[0..], &c) catch @panic("parse leaf256 sha512");
    ck(c.sig_alg == x509.SigAlg.ecdsa_sha512, "leaf256 sig alg ecdsa_sha512");
    ck(c.pk_alg == x509.PkAlg.ec_p256, "leaf256 pk p256");
    expectChainOk(certs.root256sha512_der[0..], certs.leaf256sha512_der[0..], "p256 ecdsa sha512 chain");

    x509.x509Parse(certs.leaf384sha512_der[0..], &c) catch @panic("parse leaf384 sha512");
    ck(c.sig_alg == x509.SigAlg.ecdsa_sha512, "leaf384 sig alg ecdsa_sha512");
    ck(c.pk_alg == x509.PkAlg.ec_p384, "leaf384 pk p384");
    expectChainOk(certs.root384sha512_der[0..], certs.leaf384sha512_der[0..], "p384 ecdsa sha512 chain");
}

fn recordHandshake(record: []const u8) []const u8 {
    return record[5 .. 5 + load16(record, 3)];
}

fn sigAlgOffered(msg: []const u8, want: u16) bool {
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
        if (t == 0x000D and l >= 2) {
            const vlen = @intCast(usize, load16(body, pos));
            var i: usize = 2;
            while (i + 1 < 2 + vlen) : (i += 2) {
                if (load16(body, pos + i) == want) return true;
            }
        }
        pos += l;
    }
    return false;
}

const Tls12Scenario = struct {
    name: []const u8,
    server_raw: []const u8,
    client_hello: []const u8,
    client_flight: []const u8,
    app_plain: []const u8,
    want_alg: u16,
};

fn driveTls12(s: Tls12Scenario) void {
    var ar = std.arena.init(g_store_arena_buf[0..]);
    var store: x509.TrustStore = undefined;
    x509.trustStoreLoad(&ar, d.store_bin[0..], &store) catch @panic("store load");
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
    const first = tls.tlsStep(&g_session, "", out[0..]) catch @panic(s.name);
    switch (first) {
        .send => |bytes| {
            sends += 1;
            ck(eqBytes(bytes, s.client_hello), s.name);
            var mb: [8192]u8 = undefined;
            const msg = recordHandshake(bytes);
            copyInto(mb[0..msg.len], msg);
            ck(sigAlgOffered(mb[0..msg.len], 0x0501), s.name);
            ck(sigAlgOffered(mb[0..msg.len], 0x0601), s.name);
            ck(sigAlgOffered(mb[0..msg.len], 0x0806), s.name);
        },
        else => @panic(s.name),
    }

    var pos: usize = 0;
    var established = false;
    var app_buf: [tls.TLS_MAX_RECORD]u8 = undefined;
    var app_len: usize = 0;
    while (pos < s.server_raw.len or !established) {
        var input: []const u8 = "";
        if (pos < s.server_raw.len) {
            var take: usize = 97;
            if (take > s.server_raw.len - pos) take = s.server_raw.len - pos;
            input = s.server_raw[pos .. pos + take];
            pos += take;
        }
        const act = tls.tlsStep(&g_session, input, out[0..]) catch @panic(s.name);
        var waiting = false;
        switch (act) {
            .send => |bytes| {
                sends += 1;
                if (sends == 2) ck(eqBytes(bytes, s.client_flight), s.name);
            },
            .recv => |_| waiting = true,
            .wait => |_| waiting = true,
            .established => established = true,
            .closed => @panic(s.name),
            else => {},
        }
        var rd: [tls.TLS_MAX_RECORD]u8 = undefined;
        const n = tls.tlsRead(&g_session, rd[0..]) catch @panic(s.name);
        if (n > 0) {
            ck(app_len + n <= app_buf.len, s.name);
            copyInto(app_buf[app_len .. app_len + n], rd[0..n]);
            app_len += n;
        }
        if (waiting and pos >= s.server_raw.len and !established) @panic(s.name);
        if (established and pos >= s.server_raw.len) break;
    }
    ck(sends == 2 and established, s.name);
    ck(tls.peerCertSigAlg(&g_session) == s.want_alg, s.name);
    ck(app_len == s.app_plain.len and eqBytes(app_buf[0..app_len], s.app_plain), s.name);
}

var g_store_arena2_buf: [32768]u8 = undefined;
var g_store2: x509.TrustStore = undefined;

fn initTls13() void {
    var ar = std.arena.init(g_store_arena2_buf[0..]);
    x509.trustStoreLoad(&ar, d.store_bin[0..], &g_store2) catch @panic("store load");
    g_rng = rand.xoshiroInit(d.seed);
    var cfg = tls.TlsConfig{
        .hostname = d.hostname[0..],
        .store = &g_store2,
        .rng = &g_rng,
        .now_unix = d.now_unix,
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
}

fn checkTls13Pss() void {
    initTls13();
    var out: [8192]u8 = undefined;
    var sends: usize = 0;
    const first = tls.tlsStep(&g_session, "", out[0..]) catch @panic("tls13 hello");
    switch (first) {
        .send => |bytes| {
            sends += 1;
            ck(eqBytes(bytes, d.tls13_pss_sha512_client_hello[0..]), "tls13 client hello");
            var mb: [8192]u8 = undefined;
            const msg = recordHandshake(bytes);
            copyInto(mb[0..msg.len], msg);
            ck(sigAlgOffered(mb[0..msg.len], 0x0806), "tls13 offers pss sha512");
        },
        else => @panic("tls13 hello action"),
    }
    var pos: usize = 0;
    var established = false;
    var app_buf: [tls.TLS_MAX_RECORD]u8 = undefined;
    var app_len: usize = 0;
    const raw = d.tls13_pss_sha512_server_raw[0..];
    while (pos < raw.len or !established) {
        var input: []const u8 = "";
        if (pos < raw.len) {
            var take: usize = 97;
            if (take > raw.len - pos) take = raw.len - pos;
            input = raw[pos .. pos + take];
            pos += take;
        }
        const act = tls.tlsStep(&g_session, input, out[0..]) catch @panic("tls13 step");
        var waiting = false;
        switch (act) {
            .send => |bytes| {
                sends += 1;
                if (sends == 2) ck(eqBytes(bytes, d.tls13_pss_sha512_client_flight[0..]), "tls13 flight");
            },
            .recv => |_| waiting = true,
            .wait => |_| waiting = true,
            .established => established = true,
            .closed => @panic("tls13 closed"),
            else => {},
        }
        var rd: [tls.TLS_MAX_RECORD]u8 = undefined;
        const n = tls.tlsRead(&g_session, rd[0..]) catch @panic("tls13 read");
        if (n > 0) {
            ck(app_len + n <= app_buf.len, "tls13 app fits");
            copyInto(app_buf[app_len .. app_len + n], rd[0..n]);
            app_len += n;
        }
        if (waiting and pos >= raw.len and !established) @panic("tls13 stuck");
        if (established and pos >= raw.len) break;
    }
    ck(sends == 2 and established, "tls13 established");
    ck(tls.peerCertSigAlg(&g_session) == 0x0806, "tls13 pss sha512 scheme");
    ck(app_len == d.tls13_pss_sha512_app_plain.len and
        eqBytes(app_buf[0..app_len], d.tls13_pss_sha512_app_plain[0..]), "tls13 app plain");
}

fn expectTls13Pkcs1Reject(raw: []const u8, what: []const u8) void {
    initTls13();
    var out: [8192]u8 = undefined;
    const first = tls.tlsStep(&g_session, "", out[0..]) catch @panic(what);
    switch (first) {
        .send => |_| {},
        else => @panic(what),
    }
    var pos: usize = 0;
    var saw = false;
    while (pos < raw.len) {
        var take: usize = 97;
        if (take > raw.len - pos) take = raw.len - pos;
        _ = tls.tlsStep(&g_session, raw[pos .. pos + take], out[0..]) catch |e| {
            ck(e == error.HandshakeFailed, what);
            saw = true;
            return;
        };
        pos += take;
    }
    _ = tls.tlsStep(&g_session, "", out[0..]) catch |e| {
        ck(e == error.HandshakeFailed, what);
        saw = true;
    };
    ck(saw, what);
}

pub fn main() void {
    checkX509Sha512();
    var s384 = Tls12Scenario{
        .name = "tls12 pkcs1 sha384",
        .server_raw = d.tls12_pkcs1_sha384_server_raw[0..],
        .client_hello = d.tls12_pkcs1_sha384_client_hello[0..],
        .client_flight = d.tls12_pkcs1_sha384_client_flight[0..],
        .app_plain = d.tls12_pkcs1_sha384_app_plain[0..],
        .want_alg = 0x0501,
    };
    driveTls12(s384);
    var s512 = Tls12Scenario{
        .name = "tls12 pkcs1 sha512",
        .server_raw = d.tls12_pkcs1_sha512_server_raw[0..],
        .client_hello = d.tls12_pkcs1_sha512_client_hello[0..],
        .client_flight = d.tls12_pkcs1_sha512_client_flight[0..],
        .app_plain = d.tls12_pkcs1_sha512_app_plain[0..],
        .want_alg = 0x0601,
    };
    driveTls12(s512);
    var spss = Tls12Scenario{
        .name = "tls12 pss sha512",
        .server_raw = d.tls12_pss_sha512_server_raw[0..],
        .client_hello = d.tls12_pss_sha512_client_hello[0..],
        .client_flight = d.tls12_pss_sha512_client_flight[0..],
        .app_plain = d.tls12_pss_sha512_app_plain[0..],
        .want_alg = 0x0806,
    };
    driveTls12(spss);
    checkTls13Pss();
    expectTls13Pkcs1Reject(d.tls13_pkcs1_sha384_server_raw[0..], "tls13 pkcs1 sha384 rejected");
    expectTls13Pkcs1Reject(d.tls13_pkcs1_sha512_server_raw[0..], "tls13 pkcs1 sha512 rejected");
    if (g_fail == 0) {
        std.io.write("tls sig512 ok\n");
    } else {
        std.io.write("tls sig512 FAIL\n");
    }
}
