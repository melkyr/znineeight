// stdlib_x509_san_cap_xmod — STDLIB std_x509 SAN cap 128 + TooManySans (Task 32Ba).
//
// Builds minimal DER certificates with 128 and 129 GeneralName SAN entries.
// Pins:
//   - SAN_MAX == 128
//   - exactly 128 entries parse without truncation (all entries preserved)
//   - 129 entries fail with distinct error.TooManySans (never Corrupt/truncate)
//   - the cap is shared by dNSName and iPAddress entries
//
// GREEN (contract): deterministic byte-exact stdout `x509 san cap ok\n`.
const std = @import("std");
const x509 = @import("std_x509.zig");

var g_fail: u32 = 0;
var g_der: [16384]u8 = undefined;

const OID_CN = [_]u8{ 0x55, 0x04, 0x03 };
const OID_SAN = [_]u8{ 0x55, 0x1d, 0x11 };
const OID_EC_PUBLIC_KEY = [_]u8{ 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01 };
const OID_PRIME256V1 = [_]u8{ 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07 };
const OID_ECDSA_SHA256 = [_]u8{ 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x02 };

const W = struct { b: []u8, n: usize };

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn eqStr(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

const DNS_SUFFIX = [_]u8{ '.', 'c', 'a', 'p', '.', 'e', 'x', 'a', 'm', 'p', 'l', 'e', '.', 't', 'e', 's', 't' };

fn wByte(w: *W, c: u8) void {
    w.b[w.n] = c;
    w.n += 1;
}

fn wBytes(w: *W, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) w.b[w.n + i] = s[i];
    w.n += s.len;
}

fn wHeader(w: *W, tag: u8, n: usize) void {
    wByte(w, tag);
    if (n < 0x80) {
        wByte(w, @intCast(u8, n));
    } else if (n <= 0xff) {
        wByte(w, 0x81);
        wByte(w, @intCast(u8, n));
    } else if (n <= 0xffff) {
        wByte(w, 0x82);
        wByte(w, @intCast(u8, n >> 8));
        wByte(w, @intCast(u8, n & 0xff));
    } else {
        wByte(w, 0x83);
        wByte(w, @intCast(u8, (n >> 16) & 0xff));
        wByte(w, @intCast(u8, (n >> 8) & 0xff));
        wByte(w, @intCast(u8, n & 0xff));
    }
}

fn wTlv(w: *W, tag: u8, content: []const u8) void {
    wHeader(w, tag, content.len);
    wBytes(w, content);
}

fn makeName(out: []u8, cn: []const u8) usize {
    var atv_buf: [128]u8 = undefined;
    var atv = W{ .b = atv_buf[0..], .n = 0 };
    wTlv(&atv, 0x06, OID_CN[0..]);
    wTlv(&atv, 0x0c, cn);
    var set_buf: [160]u8 = undefined;
    var set = W{ .b = set_buf[0..], .n = 0 };
    wTlv(&set, 0x31, atv.b[0..atv.n]);
    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, set.b[0..set.n]);
    return w.n;
}

fn makeAlg(out: []u8, oid: []const u8) usize {
    var inner_buf: [32]u8 = undefined;
    var inner = W{ .b = inner_buf[0..], .n = 0 };
    wTlv(&inner, 0x06, oid);
    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, inner.b[0..inner.n]);
    return w.n;
}

fn makeSpki(out: []u8) usize {
    var alg_buf: [64]u8 = undefined;
    var inner_buf: [64]u8 = undefined;
    var inner = W{ .b = inner_buf[0..], .n = 0 };
    wTlv(&inner, 0x06, OID_EC_PUBLIC_KEY[0..]);
    wTlv(&inner, 0x06, OID_PRIME256V1[0..]);
    var alg = W{ .b = alg_buf[0..], .n = 0 };
    wTlv(&alg, 0x30, inner.b[0..inner.n]);

    var bits_buf: [96]u8 = undefined;
    var bits = W{ .b = bits_buf[0..], .n = 0 };
    wHeader(&bits, 0x03, 66);
    wByte(&bits, 0);
    wByte(&bits, 0x04);
    var i: usize = 0;
    while (i < 64) : (i += 1) wByte(&bits, 0x01);

    var w = W{ .b = out, .n = 0 };
    wHeader(&w, 0x30, alg.n + bits.n);
    wBytes(&w, alg_buf[0..alg.n]);
    wBytes(&w, bits.b[0..bits.n]);
    return w.n;
}

fn makeValidity(out: []u8) usize {
    var body_buf: [64]u8 = undefined;
    var body = W{ .b = body_buf[0..], .n = 0 };
    wTlv(&body, 0x17, "250101000000Z");
    wTlv(&body, 0x17, "350101000000Z");
    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, body.b[0..body.n]);
    return w.n;
}

fn appendU32(buf: []u8, at: *usize, v: usize) void {
    var tmp: [16]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        buf[at.*] = '0';
        at.* += 1;
        return;
    }
    while (x > 0) : (x = x / 10) {
        tmp[n] = @intCast(u8, '0' + (x % 10));
        n += 1;
    }
    while (n > 0) {
        n -= 1;
        buf[at.*] = tmp[n];
        at.* += 1;
    }
}

fn appendDnsName(out: []u8, idx: *usize, n: usize) void {
    var name: [64]u8 = undefined;
    name[0] = 's';
    name[1] = 'a';
    name[2] = 'n';
    var m: usize = 3;
    appendU32(name[0..], &m, n);
    var i: usize = 0;
    while (i < DNS_SUFFIX.len) : (i += 1) {
        name[m] = DNS_SUFFIX[i];
        m += 1;
    }
    var w = W{ .b = out, .n = idx.* };
    wHeader(&w, 0x82, m);
    wBytes(&w, name[0..m]);
    idx.* = w.n;
}

fn appendIpName(out: []u8, idx: *usize, n: usize) void {
    var w = W{ .b = out, .n = idx.* };
    wHeader(&w, 0x87, 4);
    wByte(&w, 192);
    wByte(&w, 0);
    wByte(&w, 2);
    wByte(&w, @intCast(u8, n & 0xff));
    idx.* = w.n;
}

fn makeSanExtension(out: []u8, dns_count: usize, ip_count: usize) usize {
    var gn_buf: [8192]u8 = undefined;
    var gn = W{ .b = gn_buf[0..], .n = 0 };
    var i: usize = 0;
    while (i < dns_count) : (i += 1) appendDnsName(gn.b, &gn.n, i);
    i = 0;
    while (i < ip_count) : (i += 1) appendIpName(gn.b, &gn.n, i);

    var seq_buf: [8192]u8 = undefined;
    var seq = W{ .b = seq_buf[0..], .n = 0 };
    wTlv(&seq, 0x30, gn.b[0..gn.n]);

    var oct_buf: [8192]u8 = undefined;
    var oct = W{ .b = oct_buf[0..], .n = 0 };
    wTlv(&oct, 0x04, seq.b[0..seq.n]);

    var ext_buf: [8192]u8 = undefined;
    var ext = W{ .b = ext_buf[0..], .n = 0 };
    wTlv(&ext, 0x06, OID_SAN[0..]);
    wBytes(&ext, oct.b[0..oct.n]);

    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, ext.b[0..ext.n]);
    return w.n;
}

fn makeTbs(out: []u8, dns_count: usize, ip_count: usize) usize {
    var ver_buf: [16]u8 = undefined;
    var ver = W{ .b = ver_buf[0..], .n = 0 };
    var int_two: [1]u8 = undefined;
    int_two[0] = 2;
    wTlv(&ver, 0x02, int_two[0..]);
    var ver_ctx_buf: [24]u8 = undefined;
    var ver_ctx = W{ .b = ver_ctx_buf[0..], .n = 0 };
    wTlv(&ver_ctx, 0xa0, ver.b[0..ver.n]);

    var serial_buf: [8]u8 = undefined;
    var serial = W{ .b = serial_buf[0..], .n = 0 };
    var int_one: [1]u8 = undefined;
    int_one[0] = 1;
    wTlv(&serial, 0x02, int_one[0..]);

    var alg_buf: [64]u8 = undefined;
    const alg = makeAlg(alg_buf[0..], OID_ECDSA_SHA256[0..]);

    var name_buf: [128]u8 = undefined;
    const name = makeName(name_buf[0..], "cap.example.test");

    var validity_buf: [64]u8 = undefined;
    const validity = makeValidity(validity_buf[0..]);

    var spki_buf: [256]u8 = undefined;
    const spki = makeSpki(spki_buf[0..]);

    var ext_buf: [8192]u8 = undefined;
    const ext = makeSanExtension(ext_buf[0..], dns_count, ip_count);
    var exts_inner_buf: [8192]u8 = undefined;
    var exts_inner = W{ .b = exts_inner_buf[0..], .n = 0 };
    wBytes(&exts_inner, ext_buf[0..ext]);
    var exts_buf: [8192]u8 = undefined;
    var exts = W{ .b = exts_buf[0..], .n = 0 };
    wTlv(&exts, 0x30, exts_inner.b[0..exts_inner.n]);
    var ext_ctx_buf: [8192]u8 = undefined;
    var ext_ctx = W{ .b = ext_ctx_buf[0..], .n = 0 };
    wTlv(&ext_ctx, 0xa3, exts.b[0..exts.n]);

    var body_buf: [16384]u8 = undefined;
    var body = W{ .b = body_buf[0..], .n = 0 };
    wBytes(&body, ver_ctx.b[0..ver_ctx.n]);
    wBytes(&body, serial.b[0..serial.n]);
    wBytes(&body, alg_buf[0..alg]);
    wBytes(&body, name_buf[0..name]);
    wBytes(&body, validity_buf[0..validity]);
    wBytes(&body, name_buf[0..name]);
    wBytes(&body, spki_buf[0..spki]);
    wBytes(&body, ext_ctx.b[0..ext_ctx.n]);

    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, body.b[0..body.n]);
    return w.n;
}

fn buildCert(out: []u8, dns_count: usize, ip_count: usize) usize {
    var tbs_buf: [16384]u8 = undefined;
    const tbs = makeTbs(tbs_buf[0..], dns_count, ip_count);
    var alg_buf: [64]u8 = undefined;
    const alg = makeAlg(alg_buf[0..], OID_ECDSA_SHA256[0..]);

    var bits_buf: [16]u8 = undefined;
    var bits = W{ .b = bits_buf[0..], .n = 0 };
    wHeader(&bits, 0x03, 2);
    wByte(&bits, 0);
    wByte(&bits, 0x01);

    var w = W{ .b = out, .n = 0 };
    wHeader(&w, 0x30, tbs + alg + bits.n);
    wBytes(&w, tbs_buf[0..tbs]);
    wBytes(&w, alg_buf[0..alg]);
    wBytes(&w, bits.b[0..bits.n]);
    return w.n;
}

pub fn main() void {
    ck(x509.SAN_MAX == 128, "SAN_MAX 128");

    const n128 = buildCert(g_der[0..], 128, 0);
    var c: x509.Cert = undefined;
    x509.x509Parse(g_der[0..n128], &c) catch @panic("parse 128 dns");
    ck(c.has_san == true, "has san");
    ck(c.san_dns.len == 128, "128 dns stored");
    ck(c.san_ip.len == 0, "no ip san");
    ck(eqStr(c.san_dns[0], "san0.cap.example.test"), "san0 value");
    ck(eqStr(c.san_dns[127], "san127.cap.example.test"), "san127 value");

    const n129 = buildCert(g_der[0..], 129, 0);
    var too_many: bool = false;
    x509.x509Parse(g_der[0..n129], &c) catch |e| {
        too_many = e == error.TooManySans;
    };
    ck(too_many, "129 dns TooManySans");

    const nmix128 = buildCert(g_der[0..], 64, 64);
    x509.x509Parse(g_der[0..nmix128], &c) catch @panic("parse 64+64");
    ck(c.san_dns.len == 64, "mixed dns count");
    ck(c.san_ip.len == 64, "mixed ip count");
    ck(c.san_ip[63].len == 4 and c.san_ip[63][3] == 63, "mixed last ip");

    const nmix129 = buildCert(g_der[0..], 64, 65);
    too_many = false;
    x509.x509Parse(g_der[0..nmix129], &c) catch |e| {
        too_many = e == error.TooManySans;
    };
    ck(too_many, "mixed 129 TooManySans");

    if (g_fail == 0) {
        std.io.write("x509 san cap ok\n");
    } else {
        std.io.write("x509 san cap FAIL\n");
    }
}
