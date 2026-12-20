// stdlib_x509_pq_xmod — STDLIB std_x509 (M4B Task 10A) PQ X.509 OIDs/SPKI.
//
// Every NIST CSOR ML-DSA / SLH-DSA signature OID is pinned to its enum in both
// SigAlg and PkAlg, parsed from a DER certificate with that SPKI, and driven
// through x509VerifyChain so the PQ verifier (not the unknown-alg fallthrough)
// is dispatched. PQ AlgorithmIdentifiers carry no parameters; a present
// parameter, a malformed OID, a bad key BIT STRING, and truncated DER are all
// explicit Corrupt rejects. SHA-1 and an unregistered CSOR sibling stay
// unsupported.
//
// GREEN (contract): deterministic byte-exact stdout `x509 pq ok\n` (RUNRC=0).
const std = @import("std");
const x509 = @import("std_x509.zig");

const MAX_DER: usize = 8192;
const MAX_KEY: usize = 3000;

var g_der: [MAX_DER]u8 = undefined;
var g_store_bin: [8192]u8 = undefined;
var g_store_buf: [16384]u8 = undefined;
var g_store_arena = std.arena.init(g_store_buf[0..]);

const DER_CN = [_]u8{ 0x55, 0x04, 0x03 };

const OID_MLDSA44 = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x11 };
const OID_MLDSA65 = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x12 };
const OID_MLDSA87 = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x13 };
const OID_SLH_SHA2_128S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x14 };
const OID_SLH_SHA2_128F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x15 };
const OID_SLH_SHA2_192S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x16 };
const OID_SLH_SHA2_192F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x17 };
const OID_SLH_SHA2_256S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x18 };
const OID_SLH_SHA2_256F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x19 };
const OID_SLH_SHAKE_128S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1a };
const OID_SLH_SHAKE_128F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1b };
const OID_SLH_SHAKE_192S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1c };
const OID_SLH_SHAKE_192F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1d };
const OID_SLH_SHAKE_256S = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1e };
const OID_SLH_SHAKE_256F = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x1f };
const OID_UNKNOWN_CSOR = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x63 };
const OID_SHA1_RSA = [_]u8{ 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x05 };
const OID_BAD_PQ = [_]u8{ 0x60, 0x80, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x11 };

const AlgEntry = struct {
    name: []const u8,
    oid: []const u8,
    sig: x509.SigAlg,
    pk: x509.PkAlg,
    pk_len: usize,
};

const ALGS = [_]AlgEntry{
    .{ .name = "ml-dsa-44", .oid = OID_MLDSA44[0..], .sig = x509.SigAlg.mldsa44, .pk = x509.PkAlg.mldsa44, .pk_len = 1312 },
    .{ .name = "ml-dsa-65", .oid = OID_MLDSA65[0..], .sig = x509.SigAlg.mldsa65, .pk = x509.PkAlg.mldsa65, .pk_len = 1952 },
    .{ .name = "ml-dsa-87", .oid = OID_MLDSA87[0..], .sig = x509.SigAlg.mldsa87, .pk = x509.PkAlg.mldsa87, .pk_len = 2592 },
    .{ .name = "slh-dsa-sha2-128s", .oid = OID_SLH_SHA2_128S[0..], .sig = x509.SigAlg.slhdsa_sha2_128s, .pk = x509.PkAlg.slhdsa_sha2_128s, .pk_len = 32 },
    .{ .name = "slh-dsa-sha2-128f", .oid = OID_SLH_SHA2_128F[0..], .sig = x509.SigAlg.slhdsa_sha2_128f, .pk = x509.PkAlg.slhdsa_sha2_128f, .pk_len = 32 },
    .{ .name = "slh-dsa-sha2-192s", .oid = OID_SLH_SHA2_192S[0..], .sig = x509.SigAlg.slhdsa_sha2_192s, .pk = x509.PkAlg.slhdsa_sha2_192s, .pk_len = 48 },
    .{ .name = "slh-dsa-sha2-192f", .oid = OID_SLH_SHA2_192F[0..], .sig = x509.SigAlg.slhdsa_sha2_192f, .pk = x509.PkAlg.slhdsa_sha2_192f, .pk_len = 48 },
    .{ .name = "slh-dsa-sha2-256s", .oid = OID_SLH_SHA2_256S[0..], .sig = x509.SigAlg.slhdsa_sha2_256s, .pk = x509.PkAlg.slhdsa_sha2_256s, .pk_len = 64 },
    .{ .name = "slh-dsa-sha2-256f", .oid = OID_SLH_SHA2_256F[0..], .sig = x509.SigAlg.slhdsa_sha2_256f, .pk = x509.PkAlg.slhdsa_sha2_256f, .pk_len = 64 },
    .{ .name = "slh-dsa-shake-128s", .oid = OID_SLH_SHAKE_128S[0..], .sig = x509.SigAlg.slhdsa_shake_128s, .pk = x509.PkAlg.slhdsa_shake_128s, .pk_len = 32 },
    .{ .name = "slh-dsa-shake-128f", .oid = OID_SLH_SHAKE_128F[0..], .sig = x509.SigAlg.slhdsa_shake_128f, .pk = x509.PkAlg.slhdsa_shake_128f, .pk_len = 32 },
    .{ .name = "slh-dsa-shake-192s", .oid = OID_SLH_SHAKE_192S[0..], .sig = x509.SigAlg.slhdsa_shake_192s, .pk = x509.PkAlg.slhdsa_shake_192s, .pk_len = 48 },
    .{ .name = "slh-dsa-shake-192f", .oid = OID_SLH_SHAKE_192F[0..], .sig = x509.SigAlg.slhdsa_shake_192f, .pk = x509.PkAlg.slhdsa_shake_192f, .pk_len = 48 },
    .{ .name = "slh-dsa-shake-256s", .oid = OID_SLH_SHAKE_256S[0..], .sig = x509.SigAlg.slhdsa_shake_256s, .pk = x509.PkAlg.slhdsa_shake_256s, .pk_len = 64 },
    .{ .name = "slh-dsa-shake-256f", .oid = OID_SLH_SHAKE_256F[0..], .sig = x509.SigAlg.slhdsa_shake_256f, .pk = x509.PkAlg.slhdsa_shake_256f, .pk_len = 64 },
};

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

const W = struct {
    b: []u8,
    n: usize,
};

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
    } else {
        wByte(w, 0x82);
        wByte(w, @intCast(u8, n >> 8));
        wByte(w, @intCast(u8, n & 0xff));
    }
}

fn wTlv(w: *W, tag: u8, content: []const u8) void {
    wHeader(w, tag, content.len);
    wBytes(w, content);
}

fn makeName(out: []u8, cn: []const u8) usize {
    var atv_buf: [96]u8 = undefined;
    var atv = W{ .b = atv_buf[0..], .n = 0 };
    wTlv(&atv, 0x06, DER_CN[0..]);
    wTlv(&atv, 0x0c, cn);
    var set_buf: [128]u8 = undefined;
    var set = W{ .b = set_buf[0..], .n = 0 };
    wTlv(&set, 0x31, atv.b[0..atv.n]);
    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, set.b[0..set.n]);
    return w.n;
}

// mode 0 = no parameter, 1 = NULL parameter.
fn makeAlgId(out: []u8, oid: []const u8, mode: u8) usize {
    var inner_buf: [64]u8 = undefined;
    var inner = W{ .b = inner_buf[0..], .n = 0 };
    wTlv(&inner, 0x06, oid);
    if (mode == 1) wHeader(&inner, 0x05, 0);
    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, inner.b[0..inner.n]);
    return w.n;
}

// mode 0 = no parameter, 1 = NULL parameter.
// unused != 0 makes a deliberately malformed key BIT STRING.
fn makeSpki(out: []u8, oid: []const u8, key: []const u8, mode: u8, unused: u8) usize {
    var alg_buf: [80]u8 = undefined;
    const alg = makeAlgId(alg_buf[0..], oid, mode);
    var bits_buf: [MAX_KEY + 8]u8 = undefined;
    var bits = W{ .b = bits_buf[0..], .n = 0 };
    wHeader(&bits, 0x03, key.len + 1);
    wByte(&bits, unused);
    wBytes(&bits, key);
    var w = W{ .b = out, .n = 0 };
    wHeader(&w, 0x30, alg + bits.n);
    wBytes(&w, alg_buf[0..alg]);
    wBytes(&w, bits.b[0..bits.n]);
    return w.n;
}

fn makeValidity(out: []u8) usize {
    var w = W{ .b = out, .n = 0 };
    wHeader(&w, 0x30, 30);
    wTlv(&w, 0x17, "240101000000Z");
    wTlv(&w, 0x17, "300101000000Z");
    return w.n;
}

fn makeTbs(out: []u8, sig_oid: []const u8, issuer: []const u8,
    subject: []const u8, spki: []const u8, mode: u8) usize
{
    var ver_buf: [16]u8 = undefined;
    var ver = W{ .b = ver_buf[0..], .n = 0 };
    var int_two: [1]u8 = undefined;
    int_two[0] = 2;
    wTlv(&ver, 0x02, int_two[0..]);
    var ver_wrap_buf: [24]u8 = undefined;
    var ver_wrap = W{ .b = ver_wrap_buf[0..], .n = 0 };
    wTlv(&ver_wrap, 0xa0, ver.b[0..ver.n]);

    var serial_buf: [8]u8 = undefined;
    var serial = W{ .b = serial_buf[0..], .n = 0 };
    var int_one: [1]u8 = undefined;
    int_one[0] = 1;
    wTlv(&serial, 0x02, int_one[0..]);

    var alg_buf: [80]u8 = undefined;
    const alg = makeAlgId(alg_buf[0..], sig_oid, mode);

    var validity_buf: [64]u8 = undefined;
    const validity = makeValidity(validity_buf[0..]);

    var content_buf: [MAX_KEY + 512]u8 = undefined;
    var c = W{ .b = content_buf[0..], .n = 0 };
    wBytes(&c, ver_wrap.b[0..ver_wrap.n]);
    wBytes(&c, serial.b[0..serial.n]);
    wBytes(&c, alg_buf[0..alg]);
    wBytes(&c, issuer);
    wBytes(&c, validity_buf[0..validity]);
    wBytes(&c, subject);
    wBytes(&c, spki);

    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, c.b[0..c.n]);
    return w.n;
}

fn makeCert(out: []u8, tbs: []const u8, sig_oid: []const u8,
    sig: []const u8, mode: u8) usize
{
    var alg_buf: [80]u8 = undefined;
    const alg = makeAlgId(alg_buf[0..], sig_oid, mode);
    var bits_buf: [256]u8 = undefined;
    var bits = W{ .b = bits_buf[0..], .n = 0 };
    wHeader(&bits, 0x03, sig.len + 1);
    wByte(&bits, 0);
    wBytes(&bits, sig);

    var w = W{ .b = out, .n = 0 };
    wHeader(&w, 0x30, tbs.len + alg + bits.n);
    wBytes(&w, tbs);
    wBytes(&w, alg_buf[0..alg]);
    wBytes(&w, bits.b[0..bits.n]);
    return w.n;
}

fn fillKey(key: []u8) void {
    var i: usize = 0;
    while (i < key.len) : (i += 1) key[i] = @intCast(u8, (i * 7 + 3) & 0xff);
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

// Build the pinned §5.5 store with one anchor equal to the cert's issuer+SPKI.
fn buildStore(c: *const x509.Cert, out: []u8) usize {
    const total = 16 + 12 + c.issuer.len + c.spki.len;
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
    writeU16Le(out, 16, c.issuer.len);
    writeU16Le(out, 18, c.spki.len);
    writeU32Le(out, 20, c.not_before);
    writeU32Le(out, 24, c.not_after);
    var i: usize = 0;
    while (i < c.issuer.len) : (i += 1) out[28 + i] = c.issuer[i];
    i = 0;
    while (i < c.spki.len) : (i += 1) out[28 + c.issuer.len + i] = c.spki[i];
    return total;
}

fn expectCorrupt(der: []const u8, what: []const u8) void {
    var c: x509.Cert = undefined;
    x509.x509Parse(der, &c) catch |e| {
        ck(e == error.Corrupt, what);
        return;
    };
    @panic(what);
}

fn expectUnsupported(der: []const u8, what: []const u8) void {
    var c: x509.Cert = undefined;
    x509.x509Parse(der, &c) catch @panic(what);
    const n = buildStore(&c, g_store_bin[0..]);
    g_store_arena = std.arena.init(g_store_buf[0..]);
    var st: x509.TrustStore = undefined;
    x509.trustStoreLoad(&g_store_arena, g_store_bin[0..n], &st) catch @panic(what);
    var none_buf: [1][]const u8 = undefined;
    var matched: bool = false;
    x509.x509VerifyChainPolicy(&g_store_arena, der, none_buf[0..0], &st, "pq.example.test", 1735689600, x509.strict_policy) catch |e| {
        matched = e == error.UnsupportedAlgorithm;
    };
    ck(matched, what);
}

fn expectDispatch(der: []const u8, c: *const x509.Cert, what: []const u8) void {
    const n = buildStore(c, g_store_bin[0..]);
    g_store_arena = std.arena.init(g_store_buf[0..]);
    var st: x509.TrustStore = undefined;
    x509.trustStoreLoad(&g_store_arena, g_store_bin[0..n], &st) catch @panic(what);
    var none_buf: [1][]const u8 = undefined;
    var matched: bool = false;
    x509.x509VerifyChainPolicy(&g_store_arena, der, none_buf[0..0], &st, "pq.example.test", 1735689600, x509.strict_policy) catch |e| {
        matched = e == error.BadSignature;
    };
    ck(matched, what);
}

fn buildFor(cert_out: []u8, oid: []const u8, key_len: usize, spki_mode: u8,
    sig_mode: u8, unused_bits: u8) usize
{
    var key_buf: [MAX_KEY]u8 = undefined;
    ck(key_len <= key_buf.len, "key size");
    fillKey(key_buf[0..key_len]);
    var spki_buf: [MAX_KEY + 128]u8 = undefined;
    const spki = makeSpki(spki_buf[0..], oid, key_buf[0..key_len], spki_mode, unused_bits);

    var issuer_buf: [128]u8 = undefined;
    const issuer = makeName(issuer_buf[0..], "pq-issuer");
    var subject_buf: [128]u8 = undefined;
    const subject = makeName(subject_buf[0..], "pq-subject");

    var tbs_buf: [MAX_KEY + 1024]u8 = undefined;
    const tbs = makeTbs(tbs_buf[0..], oid, issuer_buf[0..issuer], subject_buf[0..subject],
        spki_buf[0..spki], sig_mode);

    var sig_buf: [16]u8 = undefined;
    var i: usize = 0;
    while (i < sig_buf.len) : (i += 1) sig_buf[i] = @intCast(u8, 0xa0 + i);
    return makeCert(cert_out, tbs_buf[0..tbs], oid, sig_buf[0..], sig_mode);
}

pub fn main() void {
    var c: x509.Cert = undefined;
    var idx: usize = 0;
    while (idx < ALGS.len) : (idx += 1) {
        const e = ALGS[idx];
        const len = buildFor(g_der[0..], e.oid, e.pk_len, 0, 0, 0);
        x509.x509Parse(g_der[0..len], &c) catch @panic(e.name);
        ck(c.sig_alg == e.sig, e.name);
        ck(c.pk_alg == e.pk, e.name);
        ck(c.subject.len > 0 and c.issuer.len > 0, e.name);
        ck(c.spki.len > 0 and c.sig.len == 16, e.name);
        expectDispatch(g_der[0..len], &c, e.name);
    }

    // PQ AlgorithmIdentifiers carry no parameters: present NULL is Corrupt.
    const s44 = ALGS[0];
    var len = buildFor(g_der[0..], s44.oid, s44.pk_len, 0, 1, 0);
    expectCorrupt(g_der[0..len], "pq sig params");
    len = buildFor(g_der[0..], s44.oid, s44.pk_len, 1, 0, 0);
    expectCorrupt(g_der[0..len], "pq spki params");

    // Malformed key BIT STRING (unused bits set) and truncated DER.
    len = buildFor(g_der[0..], s44.oid, s44.pk_len, 0, 0, 1);
    expectCorrupt(g_der[0..len], "pq spki unused bits");
    ck(len > 8, "cert len");
    expectCorrupt(g_der[0..len - 1], "pq truncated");

    // Non-minimal PQ OID group must be rejected by the DER reader.
    len = buildFor(g_der[0..], OID_BAD_PQ[0..], s44.pk_len, 0, 0, 0);
    expectCorrupt(g_der[0..len], "pq bad oid");

    // Unregistered CSOR sibling: well-formed unknown, explicit reject.
    len = buildFor(g_der[0..], OID_UNKNOWN_CSOR[0..], s44.pk_len, 0, 0, 0);
    x509.x509Parse(g_der[0..len], &c) catch @panic("unknown csor parse");
    ck(c.sig_alg == x509.SigAlg.unknown, "unknown csor sig");
    ck(c.pk_alg == x509.PkAlg.unknown, "unknown csor pk");
    expectUnsupported(g_der[0..len], "unknown csor verify");

    // SHA-1 remains an explicit reject (unknown, not a PQ alg).
    len = buildFor(g_der[0..], OID_SHA1_RSA[0..], s44.pk_len, 0, 0, 0);
    x509.x509Parse(g_der[0..len], &c) catch @panic("sha1 parse");
    ck(c.sig_alg == x509.SigAlg.unknown, "sha1 sig");
    expectUnsupported(g_der[0..len], "sha1 verify");

    if (g_fail == 0) {
        std.io.write("x509 pq ok\n");
    } else {
        std.io.write("x509 pq FAIL\n");
    }
}
