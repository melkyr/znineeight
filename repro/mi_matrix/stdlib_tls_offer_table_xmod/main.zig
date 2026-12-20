const std = @import("std");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const x509 = @import("std_x509.zig");
const certs = @import("../stdlib_x509_parse_xmod/certs_data.zig");

const SEED: u64 = 0x0123456789abcdef;
const NOW: i64 = 1800000000;

const EX_ECDSA_SHA256 = [_]u8{ 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x02 };
const EX_ECDSA_SHA384 = [_]u8{ 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x03 };
const EX_ECDSA_SHA512 = [_]u8{ 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x04 };
const EX_RSA_SHA256 = [_]u8{ 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x0b };
const EX_RSA_SHA384 = [_]u8{ 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x0c };
const EX_RSA_SHA512 = [_]u8{ 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x0d };
const EX_RSA_PSS = [_]u8{ 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x0a };
const EX_P256 = [_]u8{ 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07 };
const EX_P384 = [_]u8{ 0x2b, 0x81, 0x04, 0x00, 0x22 };
const EX_P521 = [_]u8{ 0x2b, 0x81, 0x04, 0x00, 0x23 };
const EX_MLDSA44 = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x11 };
const EX_MLDSA65 = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x12 };
const EX_MLDSA87 = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x13 };
const EX_SLH_SHA2_128S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x14 };
const EX_SLH_SHA2_128F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x15 };
const EX_SLH_SHA2_192S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x16 };
const EX_SLH_SHA2_192F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x17 };
const EX_SLH_SHA2_256S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x18 };
const EX_SLH_SHA2_256F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x19 };
const EX_SLH_SHAKE_128S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1a };
const EX_SLH_SHAKE_128F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1b };
const EX_SLH_SHAKE_192S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1c };
const EX_SLH_SHAKE_192F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1d };
const EX_SLH_SHAKE_256S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1e };
const EX_SLH_SHAKE_256F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1f };

const SigOidExp = struct {
    oid: []const u8,
    sig: x509.SigAlg,
    pk: x509.PkAlg,
};

const EXPECTED_SIG_OIDS = [_]SigOidExp{
    .{ .oid = EX_ECDSA_SHA256[0..], .sig = x509.SigAlg.ecdsa_sha256, .pk = x509.PkAlg.unknown },
    .{ .oid = EX_ECDSA_SHA384[0..], .sig = x509.SigAlg.ecdsa_sha384, .pk = x509.PkAlg.unknown },
    .{ .oid = EX_ECDSA_SHA512[0..], .sig = x509.SigAlg.ecdsa_sha512, .pk = x509.PkAlg.unknown },
    .{ .oid = EX_RSA_SHA256[0..], .sig = x509.SigAlg.rsa_pkcs1_sha256, .pk = x509.PkAlg.unknown },
    .{ .oid = EX_RSA_SHA384[0..], .sig = x509.SigAlg.rsa_pkcs1_sha384, .pk = x509.PkAlg.unknown },
    .{ .oid = EX_RSA_SHA512[0..], .sig = x509.SigAlg.rsa_pkcs1_sha512, .pk = x509.PkAlg.unknown },
    .{ .oid = EX_RSA_PSS[0..], .sig = x509.SigAlg.rsa_pss, .pk = x509.PkAlg.unknown },
    .{ .oid = EX_MLDSA44[0..], .sig = x509.SigAlg.mldsa44, .pk = x509.PkAlg.mldsa44 },
    .{ .oid = EX_MLDSA65[0..], .sig = x509.SigAlg.mldsa65, .pk = x509.PkAlg.mldsa65 },
    .{ .oid = EX_MLDSA87[0..], .sig = x509.SigAlg.mldsa87, .pk = x509.PkAlg.mldsa87 },
    .{ .oid = EX_SLH_SHA2_128S[0..], .sig = x509.SigAlg.slhdsa_sha2_128s, .pk = x509.PkAlg.slhdsa_sha2_128s },
    .{ .oid = EX_SLH_SHA2_128F[0..], .sig = x509.SigAlg.slhdsa_sha2_128f, .pk = x509.PkAlg.slhdsa_sha2_128f },
    .{ .oid = EX_SLH_SHA2_192S[0..], .sig = x509.SigAlg.slhdsa_sha2_192s, .pk = x509.PkAlg.slhdsa_sha2_192s },
    .{ .oid = EX_SLH_SHA2_192F[0..], .sig = x509.SigAlg.slhdsa_sha2_192f, .pk = x509.PkAlg.slhdsa_sha2_192f },
    .{ .oid = EX_SLH_SHA2_256S[0..], .sig = x509.SigAlg.slhdsa_sha2_256s, .pk = x509.PkAlg.slhdsa_sha2_256s },
    .{ .oid = EX_SLH_SHA2_256F[0..], .sig = x509.SigAlg.slhdsa_sha2_256f, .pk = x509.PkAlg.slhdsa_sha2_256f },
    .{ .oid = EX_SLH_SHAKE_128S[0..], .sig = x509.SigAlg.slhdsa_shake_128s, .pk = x509.PkAlg.slhdsa_shake_128s },
    .{ .oid = EX_SLH_SHAKE_128F[0..], .sig = x509.SigAlg.slhdsa_shake_128f, .pk = x509.PkAlg.slhdsa_shake_128f },
    .{ .oid = EX_SLH_SHAKE_192S[0..], .sig = x509.SigAlg.slhdsa_shake_192s, .pk = x509.PkAlg.slhdsa_shake_192s },
    .{ .oid = EX_SLH_SHAKE_192F[0..], .sig = x509.SigAlg.slhdsa_shake_192f, .pk = x509.PkAlg.slhdsa_shake_192f },
    .{ .oid = EX_SLH_SHAKE_256S[0..], .sig = x509.SigAlg.slhdsa_shake_256s, .pk = x509.PkAlg.slhdsa_shake_256s },
    .{ .oid = EX_SLH_SHAKE_256F[0..], .sig = x509.SigAlg.slhdsa_shake_256f, .pk = x509.PkAlg.slhdsa_shake_256f },
};

const CurveOidExp = struct {
    oid: []const u8,
    pk: x509.PkAlg,
};

const EXPECTED_CURVE_OIDS = [_]CurveOidExp{
    .{ .oid = EX_P256[0..], .pk = x509.PkAlg.ec_p256 },
    .{ .oid = EX_P384[0..], .pk = x509.PkAlg.ec_p384 },
    .{ .oid = EX_P521[0..], .pk = x509.PkAlg.ec_p521 },
};

var g_anchors: [1]x509.TrustAnchor = undefined;
var g_store: x509.TrustStore = undefined;
var g_session: tls.TlsSession = undefined;
var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn checkTables() void {
    ck(x509.sig_oid_table.len == EXPECTED_SIG_OIDS.len, "sig oid table len");
    var i: usize = 0;
    while (i < EXPECTED_SIG_OIDS.len) : (i += 1) {
        ck(eqBytes(x509.sig_oid_table[i].oid, EXPECTED_SIG_OIDS[i].oid), "sig oid bytes");
        ck(x509.sig_oid_table[i].sig == EXPECTED_SIG_OIDS[i].sig, "sig oid sig");
        ck(x509.sig_oid_table[i].pk == EXPECTED_SIG_OIDS[i].pk, "sig oid pk");
    }
    ck(x509.curve_oid_table.len == EXPECTED_CURVE_OIDS.len, "curve oid table len");
    i = 0;
    while (i < EXPECTED_CURVE_OIDS.len) : (i += 1) {
        ck(eqBytes(x509.curve_oid_table[i].oid, EXPECTED_CURVE_OIDS[i].oid), "curve oid bytes");
        ck(x509.curve_oid_table[i].pk == EXPECTED_CURVE_OIDS[i].pk, "curve oid pk");
    }
}

fn writeByte(c: u8) void {
    std.io.writeByte(c);
}

fn writeHex16(v: u16) void {
    const digits: []const u8 = "0123456789abcdef";
    var b: [4]u8 = undefined;
    b[0] = digits[@intCast(usize, (v >> 12) & 0xf)];
    b[1] = digits[@intCast(usize, (v >> 8) & 0xf)];
    b[2] = digits[@intCast(usize, (v >> 4) & 0xf)];
    b[3] = digits[@intCast(usize, v & 0xf)];
    std.io.write(b[0..]);
}

fn writeDec(v0: usize) void {
    if (v0 == 0) {
        writeByte('0');
        return;
    }
    var buf: [24]u8 = undefined;
    var n: usize = 0;
    var v = v0;
    while (v > 0) {
        buf[n] = '0' + @intCast(u8, v % 10);
        n += 1;
        v = v / 10;
    }
    while (n > 0) {
        n -= 1;
        writeByte(buf[n]);
    }
}

fn load16(in: []const u8, off: usize) u16 {
    return (@intCast(u16, in[off]) << 8) | @intCast(u16, in[off + 1]);
}

fn load24(in: []const u8, off: usize) usize {
    return (@intCast(usize, in[off]) << 16) |
        (@intCast(usize, in[off + 1]) << 8) |
        @intCast(usize, in[off + 2]);
}

fn findExt(raw: []const u8, want: u16, start_out: *usize, len_out: *usize) bool {
    if (raw.len < 9) return false;
    if (raw[0] != tls.content_handshake or raw[5] != 1) return false;
    const rec_len = @intCast(usize, load16(raw, 3));
    if (5 + rec_len > raw.len) return false;
    const hlen = load24(raw, 6);
    if (4 + hlen > rec_len) return false;
    const body = raw[9 .. 9 + hlen];
    if (body.len < 35) return false;
    var pos: usize = 34;
    const sid_len = @intCast(usize, body[pos]);
    pos += 1;
    if (pos + sid_len + 2 > body.len) return false;
    pos += sid_len;
    const suites_len = @intCast(usize, load16(body, pos));
    pos += 2;
    if (suites_len > body.len - pos) return false;
    pos += suites_len;
    if (pos + 1 > body.len) return false;
    const comp_len = @intCast(usize, body[pos]);
    pos += 1;
    if (comp_len > body.len - pos) return false;
    pos += comp_len;
    if (pos + 2 > body.len) return false;
    const ext_total = @intCast(usize, load16(body, pos));
    pos += 2;
    if (ext_total > body.len - pos) return false;
    const end = pos + ext_total;
    while (pos + 4 <= end) {
        const ext_type = load16(body, pos);
        const ext_len = @intCast(usize, load16(body, pos + 2));
        pos += 4;
        if (ext_len > end - pos) return false;
        if (ext_type == want) {
            start_out.* = 9 + pos;
            len_out.* = ext_len;
            return true;
        }
        pos += ext_len;
    }
    return false;
}

fn emitU16List(data: []const u8, start: usize, count: usize) void {
    var i: usize = 0;
    while (i < count) : (i += 1) {
        if (i > 0) writeByte(',');
        writeHex16(load16(data, start + 2 * i));
    }
}

fn emitHello(label: []const u8, raw: []const u8) void {
    ck(raw.len >= 9, label);
    ck(raw[0] == tls.content_handshake and raw[5] == 1, label);
    const rec_len = @intCast(usize, load16(raw, 3));
    ck(5 + rec_len <= raw.len, label);
    const hlen = load24(raw, 6);
    ck(4 + hlen <= rec_len, label);
    const body = raw[9 .. 9 + hlen];
    ck(body.len >= 35, label);
    const sid_len = @intCast(usize, body[34]);
    const suites_pos = 35 + sid_len;
    ck(suites_pos + 2 <= body.len, label);
    const suites_len = @intCast(usize, load16(body, suites_pos));
    ck(suites_pos + 2 + suites_len <= body.len, label);

    std.io.write(label);
    std.io.write(" suites=");
    emitU16List(body, suites_pos + 2, suites_len / 2);

    var es: usize = 0;
    var el: usize = 0;
    std.io.write(" groups=");
    if (findExt(raw, 0x000a, &es, &el)) {
        const data = raw[es .. es + el];
        ck(data.len >= 2, label);
        const glen = @intCast(usize, load16(data, 0));
        ck(2 + glen == data.len and (glen & 1) == 0, label);
        emitU16List(data, 2, glen / 2);
    }

    std.io.write(" sigs=");
    if (findExt(raw, 0x000d, &es, &el)) {
        const data = raw[es .. es + el];
        ck(data.len >= 2, label);
        const slen = @intCast(usize, load16(data, 0));
        ck(2 + slen == data.len and (slen & 1) == 0, label);
        emitU16List(data, 2, slen / 2);
    }

    std.io.write(" shares=");
    if (findExt(raw, 0x0033, &es, &el)) {
        const data = raw[es .. es + el];
        ck(data.len >= 2, label);
        const total = @intCast(usize, load16(data, 0));
        ck(2 + total == data.len, label);
        var pos: usize = 2;
        var first = true;
        while (pos < data.len) {
            ck(pos + 4 <= data.len, label);
            const g = load16(data, pos);
            const klen = @intCast(usize, load16(data, pos + 2));
            pos += 4;
            ck(klen <= data.len - pos, label);
            if (!first) writeByte(',');
            first = false;
            writeHex16(g);
            writeByte(':');
            writeDec(klen);
            pos += klen;
        }
    }
    writeByte('\n');
}

fn emitOffer(label: []const u8, minv: u16, maxv: u16, prefer: bool, aes256: bool, pq: bool) void {
    var rng = rand.xoshiroInit(SEED);
    var cfg = tls.TlsConfig{
        .hostname = "example.com",
        .store = &g_store,
        .rng = &rng,
        .now_unix = NOW,
        .min_version = minv,
        .max_version = maxv,
        .trust_mode = .ca,
        .x509_policy = .{
            .require_ca = true,
            .enforce_path_len = true,
            .enforce_key_usage = true,
            .enforce_eku = true,
            .enforce_name_constraints = false,
        },
        .alpn_h2 = false,
        .prefer_chacha20 = prefer,
        .offer_aes256 = aes256,
        .offer_pq = pq,
    };
    tls.tlsInit(&g_session, &cfg);
    var outbuf: [8192]u8 = undefined;
    const act = tls.tlsStep(&g_session, "", outbuf[0..]) catch @panic(label);
    switch (act) {
        .send => |bytes| emitHello(label, bytes),
        else => @panic(label),
    }
}

fn parseSnap(label: []const u8, der: []const u8, want_sig: x509.SigAlg, want_pk: x509.PkAlg) void {
    var c: x509.Cert = undefined;
    x509.x509Parse(der, &c) catch @panic(label);
    ck(c.sig_alg == want_sig, label);
    ck(c.pk_alg == want_pk, label);
    std.io.write("parser ");
    std.io.write(label);
    std.io.write(" subject=");
    writeDec(c.subject.len);
    std.io.write(" spki=");
    writeDec(c.spki.len);
    std.io.write(" sig=");
    writeDec(c.sig.len);
    writeByte('\n');
}

fn parseCorrupt(label: []const u8, der: []const u8) void {
    var c: x509.Cert = undefined;
    var saw = false;
    x509.x509Parse(der, &c) catch |e| {
        ck(e == error.Corrupt, label);
        saw = true;
    };
    ck(saw, label);
    std.io.write("parser ");
    std.io.write(label);
    std.io.write(" corrupt=ok\n");
}

pub fn main() void {
    checkTables();
    g_store.anchors = g_anchors[0..0];

    emitOffer("tls12", tls.TLS_VERSION_12, tls.TLS_VERSION_12, false, false, false);
    emitOffer("tls12_chacha", tls.TLS_VERSION_12, tls.TLS_VERSION_12, true, false, false);
    emitOffer("tls12_ignores_aes256_pq", tls.TLS_VERSION_12, tls.TLS_VERSION_12, false, true, true);
    emitOffer("tls13", tls.TLS_VERSION_13, tls.TLS_VERSION_13, false, false, false);
    emitOffer("tls13_chacha", tls.TLS_VERSION_13, tls.TLS_VERSION_13, true, false, false);
    emitOffer("tls13_aes256", tls.TLS_VERSION_13, tls.TLS_VERSION_13, false, true, false);
    emitOffer("tls13_pq", tls.TLS_VERSION_13, tls.TLS_VERSION_13, false, false, true);
    emitOffer("combined", tls.TLS_VERSION_12, tls.TLS_VERSION_13, false, false, false);
    emitOffer("combined_chacha", tls.TLS_VERSION_12, tls.TLS_VERSION_13, true, false, false);
    emitOffer("combined_aes256_pq", tls.TLS_VERSION_12, tls.TLS_VERSION_13, false, true, true);
    emitOffer("combined_chacha_pq", tls.TLS_VERSION_12, tls.TLS_VERSION_13, true, false, true);

    parseSnap("p256", certs.leaf_p256_der[0..], x509.SigAlg.ecdsa_sha256, x509.PkAlg.ec_p256);
    parseSnap("p384", certs.leaf_p384_der[0..], x509.SigAlg.ecdsa_sha384, x509.PkAlg.ec_p384);
    parseSnap("rsa256", certs.leaf_rsa_sha256_der[0..], x509.SigAlg.rsa_pkcs1_sha256, x509.PkAlg.rsa);
    parseSnap("rsa384", certs.leaf_rsa_sha384_der[0..], x509.SigAlg.rsa_pkcs1_sha384, x509.PkAlg.rsa);
    parseSnap("rsa512", certs.leaf_rsa_sha512_der[0..], x509.SigAlg.rsa_pkcs1_sha512, x509.PkAlg.rsa);
    parseSnap("ca", certs.ca_basic_der[0..], x509.SigAlg.ecdsa_sha256, x509.PkAlg.ec_p256);
    parseCorrupt("truncated", certs.malformed_truncated_der[0..]);
    parseCorrupt("sigalg_mismatch", certs.malformed_sigalg_mismatch_der[0..]);

    if (g_fail == 0) {
        std.io.write("offer table ok\n");
    } else {
        std.io.write("offer table FAIL\n");
    }
}
