// fixture.zig — synthetic TLS 1.3 server support for the Task 11B fixtures.
//
// Builds a HelloRetryRequest, a second-ClientHello-aware server flight with an
// SLH-DSA-SHA2-128f certificate/CertificateVerify, and (optionally) a padded
// near-64 KiB certificate. SHA-256 (0x1301) and SHA-384 (0x1302) key schedules
// are supported. No network, no wall clock; deterministic.
const std = @import("std");
const tls = @import("std_tls.zig");
const crypto = @import("std_crypto.zig");
const slh = @import("std_slhdsa.zig");
const ecc = @import("std_ecc.zig");
const x509 = @import("std_x509.zig");
const rand = @import("std_rand.zig");

pub const hostname = "pq.test";
pub const now_unix: i64 = 1800000000;

pub const SuiteKind = enum { sha256, sha384 };

pub fn suiteId(kind: SuiteKind) u16 {
    if (kind == SuiteKind.sha384) return 0x1302;
    return 0x1301;
}

pub fn suiteEnum(kind: SuiteKind) tls.CipherSuite {
    if (kind == SuiteKind.sha384) return tls.CipherSuite.tls13_aes_256_gcm_sha384;
    return tls.CipherSuite.tls13_aes_128_gcm_sha256;
}

fn hashLen(kind: SuiteKind) usize {
    if (kind == SuiteKind.sha384) return 48;
    return 32;
}

const P = slh.slh_sha2_128f;
const CN_OID = [_]u8{ 0x55, 0x04, 0x03 };
const SAN_OID = [_]u8{ 0x55, 0x1d, 0x11 };
const BC_OID = [_]u8{ 0x55, 0x1d, 0x13 };
const KU_OID = [_]u8{ 0x55, 0x1d, 0x0f };
const EKU_OID = [_]u8{ 0x55, 0x1d, 0x25 };
const PAD_OID = [_]u8{ 0x2a, 0x03, 0x04 };
const OID_SLH = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x15 };

const CA_NB: i64 = 1704067200;
const CA_NA: i64 = 1893456000;

const hrr_random = [_]u8{
    0xCF, 0x21, 0xAD, 0x74, 0xE5, 0x9A, 0x61, 0x11,
    0xBE, 0x1D, 0x8C, 0x02, 0x1E, 0x65, 0xB8, 0x91,
    0xC2, 0xA2, 0x11, 0x16, 0x7A, 0xBB, 0x8C, 0x5E,
    0x07, 0x9E, 0x09, 0xE2, 0xC8, 0xA8, 0x33, 0x9C,
};

pub var sk_seed: [16]u8 = undefined;
pub var pk_seed: [16]u8 = undefined;
pub var pk: [32]u8 = undefined;
var ca_name: [128]u8 = undefined;
var ca_name_len: usize = 0;
var leaf_name: [128]u8 = undefined;
var leaf_name_len: usize = 0;
var ca_spki: [64]u8 = undefined;
var ca_spki_len: usize = 0;

pub var leaf_der: [90000]u8 = undefined;
pub var leaf_der_len: usize = 0;

// Optional unknown CertificateEntry extension bytes (type || len || data),
// appended inside the TLS 1.3 Certificate message when non-empty.
pub var cert_entry_extension: []const u8 = "";

pub const AppTraffic = struct {
    client_secret: [48]u8,
    server_secret: [48]u8,
    client_key: [32]u8,
    server_key: [32]u8,
    client_iv: [12]u8,
    server_iv: [12]u8,
};
pub var app_traffic: AppTraffic = undefined;

var tbs_buf: [90000]u8 = undefined;
var ext_content_buf: [88000]u8 = undefined;
var ext_der_buf: [88000]u8 = undefined;
var ext_der_len: usize = 0;
var san_buf: [256]u8 = undefined;
var pad_buf: [88000]u8 = undefined;
var sig_buf: [slh.MAX_SIG]u8 = undefined;
var sign_enc: [90000]u8 = undefined;
var flight_sh: [2048]u8 = undefined;
var flight_msg: [90000]u8 = undefined;
var flight_cv_sig: [slh.MAX_SIG]u8 = undefined;
var flight_content: [64 + 33 + 1 + 48]u8 = undefined;

var anchors: [1]x509.TrustAnchor = undefined;
pub var store: x509.TrustStore = undefined;

pub fn trustStore() *x509.TrustStore {
    return &store;
}

fn copy(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[i] = src[i];
}

fn zero(dst: []u8) void {
    var i: usize = 0;
    while (i < dst.len) : (i += 1) dst[i] = 0;
}

fn load16(in: []const u8, off: usize) usize {
    return (@intCast(usize, in[off]) << 8) | @intCast(usize, in[off + 1]);
}

fn load24(in: []const u8, off: usize) usize {
    return (@intCast(usize, in[off]) << 16) |
        (@intCast(usize, in[off + 1]) << 8) |
        @intCast(usize, in[off + 2]);
}

fn put16(out: []u8, off: usize, v: usize) void {
    out[off] = @intCast(u8, v >> 8);
    out[off + 1] = @intCast(u8, v & 0xFF);
}

fn put24(out: []u8, off: usize, v: usize) void {
    out[off] = @intCast(u8, (v >> 16) & 0xFF);
    out[off + 1] = @intCast(u8, (v >> 8) & 0xFF);
    out[off + 2] = @intCast(u8, v & 0xFF);
}

fn readBe64(bytes: []const u8) u64 {
    var v: u64 = 0;
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) v = (v << 8) | @intCast(u64, bytes[i]);
    return v;
}

fn lowMask(bits: u32) u64 {
    if (bits >= 64) return ~@as(u64, 0);
    return (@as(u64, 1) << @intCast(u64, bits)) - 1;
}

const W = struct { b: []u8, n: usize };

fn wByte(w: *W, c: u8) void {
    w.b[w.n] = c;
    w.n += 1;
}

fn wBytes(w: *W, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) w.b[w.n + i] = s[i];
    w.n += s.len;
}

fn derHdrLen(n: usize) usize {
    if (n < 0x80) return 1;
    if (n <= 0xff) return 2;
    if (n <= 0xffff) return 3;
    return 4;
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

fn pkFromSeed() void {
    var adrs: slh.Adrs = undefined;
    slh.adrsZero(adrs[0..]);
    slh.adrsSetLayer(adrs[0..], @intCast(u32, P.d - 1));
    slh.adrsSetTree(adrs[0..], 0);
    var root: [slh.MAX_N]u8 = undefined;
    slh.xmssNode(root[0..P.n], sk_seed[0..], 0, @intCast(u32, P.hm), pk_seed[0..], adrs[0..], P);
    copy(pk[0..P.n], pk_seed[0..P.n]);
    copy(pk[P.n .. 2 * P.n], root[0..P.n]);
}

// FIPS 205 pure SLH-DSA sign (test-only) over the TLS/x509 empty context.
fn signSlh(msg: []const u8, sig: []u8) void {
    var r: [slh.MAX_N]u8 = undefined;
    var i: usize = 0;
    while (i < P.n) : (i += 1) r[i] = @intCast(u8, 0x40 + i);
    var enc_len: usize = 2 + msg.len;
    sign_enc[0] = 0;
    sign_enc[1] = 0;
    copy(sign_enc[2 .. 2 + msg.len], msg);
    var digest: [slh.MAX_M]u8 = undefined;
    slh.hMsg(P, r[0..P.n], pk_seed[0..], pk[P.n .. 2 * P.n], sign_enc[0..enc_len], digest[0..P.m]);
    var md_len: usize = (P.k * P.a + 7) / 8;
    var tree_len: usize = (P.h - P.hm + 7) / 8;
    var leaf_len: usize = (P.hm + 7) / 8;
    var tree_id: u64 = readBe64(digest[md_len .. md_len + tree_len]) & lowMask(@intCast(u32, P.h - P.hm));
    var leaf_id: u32 = @intCast(u32, readBe64(digest[md_len + tree_len .. md_len + tree_len + leaf_len]) & lowMask(@intCast(u32, P.hm)));
    copy(sig[0..P.n], r[0..P.n]);
    var fors_len: usize = P.k * (P.a + 1) * P.n;
    var adrs: slh.Adrs = undefined;
    slh.adrsZero(adrs[0..]);
    slh.adrsSetTree(adrs[0..], tree_id);
    slh.adrsSetTypeClear(adrs[0..], slh.ADRS_FORS_TREE);
    slh.adrsSetKeypair(adrs[0..], leaf_id);
    slh.forsSign(sig[P.n .. P.n + fors_len], digest[0..md_len], sk_seed[0..], pk_seed[0..], adrs[0..], P);
    var pk_fors: [slh.MAX_N]u8 = undefined;
    slh.forsPkFromSig(pk_fors[0..P.n], sig[P.n .. P.n + fors_len], digest[0..md_len], pk_seed[0..], adrs[0..], P);
    var ht_len: usize = (P.h + P.d * P.len) * P.n;
    slh.htSign(sig[P.n + fors_len .. P.n + fors_len + ht_len], pk_fors[0..P.n], sk_seed[0..], pk_seed[0..], tree_id, leaf_id, P);
}

fn makeName(out: []u8, cn: []const u8) usize {
    var atv_buf: [96]u8 = undefined;
    var atv = W{ .b = atv_buf[0..], .n = 0 };
    wTlv(&atv, 0x06, CN_OID[0..]);
    wTlv(&atv, 0x0c, cn);
    var set_buf: [128]u8 = undefined;
    var set = W{ .b = set_buf[0..], .n = 0 };
    wTlv(&set, 0x31, atv.b[0..atv.n]);
    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, set.b[0..set.n]);
    return w.n;
}

fn makeAlgId(out: []u8, oid: []const u8) usize {
    var inner_buf: [32]u8 = undefined;
    var inner = W{ .b = inner_buf[0..], .n = 0 };
    wTlv(&inner, 0x06, oid);
    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, inner.b[0..inner.n]);
    return w.n;
}

fn makeSpki(out: []u8, oid: []const u8, key: []const u8) usize {
    var alg_buf: [48]u8 = undefined;
    const alg = makeAlgId(alg_buf[0..], oid);
    var bits_buf: [64]u8 = undefined;
    var bits = W{ .b = bits_buf[0..], .n = 0 };
    wHeader(&bits, 0x03, key.len + 1);
    wByte(&bits, 0);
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

fn makeSanExtension(out: []u8, dns: []const u8) usize {
    var gn_buf: [64]u8 = undefined;
    var gn = W{ .b = gn_buf[0..], .n = 0 };
    wHeader(&gn, 0x82, dns.len);
    wBytes(&gn, dns);
    var seq_buf: [96]u8 = undefined;
    var seq = W{ .b = seq_buf[0..], .n = 0 };
    wTlv(&seq, 0x30, gn.b[0..gn.n]);
    var oct_buf: [128]u8 = undefined;
    var oct = W{ .b = oct_buf[0..], .n = 0 };
    wTlv(&oct, 0x04, seq.b[0..seq.n]);
    var content_buf: [160]u8 = undefined;
    var content = W{ .b = content_buf[0..], .n = 0 };
    wTlv(&content, 0x06, SAN_OID[0..]);
    wBytes(&content, oct.b[0..oct.n]);
    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, content.b[0..content.n]);
    return w.n;
}

fn makePaddingExtension(out: []u8, pad: usize) usize {
    var w = W{ .b = out, .n = 0 };
    const oid_len: usize = 1 + 1 + PAD_OID.len;
    const oct_len: usize = 1 + derHdrLen(pad) + pad;
    const content_len: usize = oid_len + oct_len;
    wHeader(&w, 0x30, content_len);
    wTlv(&w, 0x06, PAD_OID[0..]);
    wHeader(&w, 0x04, pad);
    var i: usize = 0;
    while (i < pad) : (i += 1) wByte(&w, 0);
    return w.n;
}

fn makeSimpleExtension(out: []u8, oid: []const u8, value: []const u8) usize {
    var inner_buf: [64]u8 = undefined;
    var inner = W{ .b = inner_buf[0..], .n = 0 };
    wTlv(&inner, 0x06, oid);
    wTlv(&inner, 0x04, value);
    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, inner.b[0..inner.n]);
    return w.n;
}

fn makeExtensions(pad: usize) void {
    const bc_val = [_]u8{ 0x30, 0x00 };
    const ku_val = [_]u8{ 0x03, 0x02, 0x07, 0x80 };
    const eku_val = [_]u8{ 0x30, 0x0a, 0x06, 0x08, 0x2b, 0x06, 0x01, 0x05, 0x05, 0x07, 0x03, 0x01 };
    const san_len = makeSanExtension(san_buf[0..], hostname);
    var bc_buf: [64]u8 = undefined;
    const bc_len = makeSimpleExtension(bc_buf[0..], BC_OID[0..], bc_val[0..]);
    var ku_buf: [64]u8 = undefined;
    const ku_len = makeSimpleExtension(ku_buf[0..], KU_OID[0..], ku_val[0..]);
    var eku_buf: [96]u8 = undefined;
    const eku_len = makeSimpleExtension(eku_buf[0..], EKU_OID[0..], eku_val[0..]);
    const pad_len = makePaddingExtension(pad_buf[0..], pad);
    var content = W{ .b = ext_content_buf[0..], .n = 0 };
    wBytes(&content, san_buf[0..san_len]);
    wBytes(&content, bc_buf[0..bc_len]);
    wBytes(&content, ku_buf[0..ku_len]);
    wBytes(&content, eku_buf[0..eku_len]);
    wBytes(&content, pad_buf[0..pad_len]);
    var w = W{ .b = ext_der_buf[0..], .n = 0 };
    wHeader(&w, 0xa3, 1 + derHdrLen(content.n) + content.n);
    wHeader(&w, 0x30, content.n);
    wBytes(&w, content.b[0..content.n]);
    ext_der_len = w.n;
}

fn makeTbs(out: []u8, sig_oid: []const u8, issuer: []const u8,
    subject: []const u8, spki: []const u8) usize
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

    var alg_buf: [48]u8 = undefined;
    const alg = makeAlgId(alg_buf[0..], sig_oid);

    var validity_buf: [64]u8 = undefined;
    const validity = makeValidity(validity_buf[0..]);

    var content = W{ .b = ext_content_buf[0..], .n = 0 };
    wBytes(&content, ver_wrap.b[0..ver_wrap.n]);
    wBytes(&content, serial.b[0..serial.n]);
    wBytes(&content, alg_buf[0..alg]);
    wBytes(&content, issuer);
    wBytes(&content, validity_buf[0..validity]);
    wBytes(&content, subject);
    wBytes(&content, spki);
    wBytes(&content, ext_der_buf[0..ext_der_len]);

    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, content.b[0..content.n]);
    return w.n;
}

fn makeCert(out: []u8, sig_oid: []const u8, tbs: []const u8, sig: []const u8) usize {
    var alg_buf: [48]u8 = undefined;
    const alg = makeAlgId(alg_buf[0..], sig_oid);
    var bits_buf: [slh.MAX_SIG + 8]u8 = undefined;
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

fn buildLeaf(pad: usize, do_sign: bool) usize {
    makeExtensions(pad);
    const tbs_len = makeTbs(tbs_buf[0..], OID_SLH[0..], ca_name[0..ca_name_len],
        leaf_name[0..leaf_name_len], ca_spki[0..ca_spki_len]);
    if (do_sign) {
        signSlh(tbs_buf[0..tbs_len], sig_buf[0..P.sig_bytes]);
    } else {
        zero(sig_buf[0..P.sig_bytes]);
    }
    return makeCert(leaf_der[0..], OID_SLH[0..], tbs_buf[0..tbs_len], sig_buf[0..P.sig_bytes]);
}

fn initNames() void {
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        sk_seed[i] = @intCast(u8, i + 1);
        pk_seed[i] = @intCast(u8, 0xA0 + i);
    }
    pkFromSeed();
    ca_name_len = makeName(ca_name[0..], "PQ Test CA");
    leaf_name_len = makeName(leaf_name[0..], hostname);
    ca_spki_len = makeSpki(ca_spki[0..], OID_SLH[0..], pk[0..]);
    anchors[0] = x509.TrustAnchor{
        .subject = ca_name[0..ca_name_len],
        .spki = ca_spki[0..ca_spki_len],
        .not_before = CA_NB,
        .not_after = CA_NA,
    };
    store = x509.TrustStore{ .anchors = anchors[0..1] };
}

// Build the deterministic leaf with a padding extension sized so the DER is
// exactly `target_cert_len` bytes (when reachable), or as close below it as the
// integer padding step allows. `target_cert_len == 0` means no padding.
pub fn initIdentity(target_cert_len: usize) void {
    initNames();
    var pad: usize = 0;
    if (target_cert_len > 0) {
        var guess: usize = if (target_cert_len > 40000) target_cert_len - 40000 else 0;
        var i: usize = 0;
        while (i < 16) : (i += 1) {
            const len = buildLeaf(guess, false);
            if (len == target_cert_len) break;
            if (len < target_cert_len) {
                guess += target_cert_len - len;
            } else {
                const over = len - target_cert_len;
                if (over > guess) {
                    guess = 0;
                } else {
                    guess -= over;
                }
            }
        }
        pad = guess;
    }
    leaf_der_len = buildLeaf(pad, true);
}

// ---- transcript -----------------------------------------------------------

const Th = struct { a: crypto.Sha256, b: crypto.Sha384 };

fn thInit() Th {
    return Th{ .a = crypto.sha256Init(), .b = crypto.sha384Init() };
}

fn thUpdate(t: *Th, data: []const u8) void {
    crypto.sha256Update(&t.a, data);
    crypto.sha384Update(&t.b, data);
}

fn thFinal(t: *const Th, kind: SuiteKind, out: *[48]u8) []const u8 {
    if (hashLen(kind) == 48) {
        var h = t.b;
        crypto.sha384Final(&h, out);
        return out[0..48];
    }
    var h = t.a;
    var d: [32]u8 = undefined;
    crypto.sha256Final(&h, &d);
    copy(out[0..32], d[0..]);
    return out[0..32];
}

// ---- server handshake pieces ---------------------------------------------

pub fn buildHrrMsg(out: []u8, kind: SuiteKind, group: u16, cookie: []const u8) usize {
    return buildHrrMsgEx(out, suiteId(kind), group, cookie, 0, "");
}

// Like buildHrrMsg but with an explicit cipher-suite id and an optional extra
// extension appended inside the extension block (`extra_type == 0` appends
// nothing). Used by the negative cases to inject a mismatched suite, an
// unexpected extension, or a duplicate supported_versions extension.
pub fn buildHrrMsgEx(out: []u8, sid: u16, group: u16, cookie: []const u8,
    extra_type: u16, extra_data: []const u8) usize
{
    var w = W{ .b = out, .n = 4 };
    wByte(&w, @intCast(u8, tls.TLS_VERSION_12 >> 8));
    wByte(&w, @intCast(u8, tls.TLS_VERSION_12 & 0xFF));
    wBytes(&w, hrr_random[0..]);
    wByte(&w, 0); // session id
    wByte(&w, @intCast(u8, sid >> 8));
    wByte(&w, @intCast(u8, sid & 0xFF));
    wByte(&w, 0); // compression

    const ext_len_off = w.n;
    wByte(&w, 0);
    wByte(&w, 0);
    const ext_start = w.n;

    wByte(&w, 0x00);
    wByte(&w, 0x2b);
    wByte(&w, 0x00);
    wByte(&w, 0x02);
    wByte(&w, 0x03);
    wByte(&w, 0x04);

    wByte(&w, 0x00);
    wByte(&w, 0x33);
    wByte(&w, 0x00);
    wByte(&w, 0x02);
    wByte(&w, @intCast(u8, group >> 8));
    wByte(&w, @intCast(u8, group & 0xFF));

    if (cookie.len > 0) {
        wByte(&w, 0x00);
        wByte(&w, 0x2c);
        wByte(&w, @intCast(u8, (2 + cookie.len) >> 8));
        wByte(&w, @intCast(u8, (2 + cookie.len) & 0xFF));
        wByte(&w, @intCast(u8, cookie.len >> 8));
        wByte(&w, @intCast(u8, cookie.len & 0xFF));
        wBytes(&w, cookie);
    }

    if (extra_type != 0) {
        wByte(&w, @intCast(u8, extra_type >> 8));
        wByte(&w, @intCast(u8, extra_type & 0xFF));
        wByte(&w, @intCast(u8, extra_data.len >> 8));
        wByte(&w, @intCast(u8, extra_data.len & 0xFF));
        wBytes(&w, extra_data);
    }

    const ext_len = w.n - ext_start;
    out[ext_len_off] = @intCast(u8, ext_len >> 8);
    out[ext_len_off + 1] = @intCast(u8, ext_len & 0xFF);
    out[0] = 2;
    put24(out, 1, w.n - 4);
    return w.n;
}

pub fn appendRecord(out: []u8, off_in: usize, ctype: u8, payload: []const u8) usize {
    var off = off_in;
    out[off] = ctype;
    put16(out, off + 1, @intCast(usize, tls.TLS_VERSION_12));
    put16(out, off + 3, payload.len);
    copy(out[off + 5 .. off + 5 + payload.len], payload);
    return off + 5 + payload.len;
}

fn makeServerHelloMsg(out: []u8, kind: SuiteKind, group: u16, share: []const u8) usize {
    var w = W{ .b = out, .n = 4 };
    wByte(&w, @intCast(u8, tls.TLS_VERSION_12 >> 8));
    wByte(&w, @intCast(u8, tls.TLS_VERSION_12 & 0xFF));
    var i: usize = 0;
    while (i < 32) : (i += 1) wByte(&w, @intCast(u8, 0x11 + i));
    wByte(&w, 0);
    const sid = suiteId(kind);
    wByte(&w, @intCast(u8, sid >> 8));
    wByte(&w, @intCast(u8, sid & 0xFF));
    wByte(&w, 0);

    const ext_len_off = w.n;
    wByte(&w, 0);
    wByte(&w, 0);
    const ext_start = w.n;

    wByte(&w, 0x00);
    wByte(&w, 0x2b);
    wByte(&w, 0x00);
    wByte(&w, 0x02);
    wByte(&w, 0x03);
    wByte(&w, 0x04);

    wByte(&w, 0x00);
    wByte(&w, 0x33);
    wByte(&w, @intCast(u8, (4 + share.len) >> 8));
    wByte(&w, @intCast(u8, (4 + share.len) & 0xFF));
    wByte(&w, @intCast(u8, group >> 8));
    wByte(&w, @intCast(u8, group & 0xFF));
    wByte(&w, @intCast(u8, share.len >> 8));
    wByte(&w, @intCast(u8, share.len & 0xFF));
    wBytes(&w, share);

    const ext_len = w.n - ext_start;
    out[ext_len_off] = @intCast(u8, ext_len >> 8);
    out[ext_len_off + 1] = @intCast(u8, ext_len & 0xFF);
    out[0] = 2;
    put24(out, 1, w.n - 4);
    return w.n;
}

// Build a standalone ServerHello record (handshake message + record header)
// for the suite-mismatch negative case. The key share is a fixed placeholder:
// the client rejects the suite before it ever uses the share.
pub fn buildServerHelloRecord(out: []u8, kind: SuiteKind, group: u16) usize {
    var share: [65]u8 = undefined;
    var i: usize = 0;
    while (i < share.len) : (i += 1) share[i] = @intCast(u8, i + 1);
    var msg: [256]u8 = undefined;
    const n = makeServerHelloMsg(msg[0..], kind, group, share[0..]);
    return appendRecord(out, 0, tls.content_handshake, msg[0..n]);
}

fn makeEeMsg(out: []u8) usize {
    out[0] = 8;
    out[1] = 0;
    out[2] = 0;
    out[3] = 2;
    out[4] = 0;
    out[5] = 0;
    return 6;
}

fn makeCertMsg(out: []u8, cert: []const u8) usize {
    var body = W{ .b = ext_content_buf[0..], .n = 0 };
    wByte(&body, 0); // request context
    const list_len_off = body.n;
    body.n += 3;
    const list_start = body.n;
    body.b[body.n] = @intCast(u8, cert.len >> 16);
    body.b[body.n + 1] = @intCast(u8, (cert.len >> 8) & 0xFF);
    body.b[body.n + 2] = @intCast(u8, cert.len & 0xFF);
    body.n += 3;
    wBytes(&body, cert);
    const ext_len = cert_entry_extension.len;
    body.b[body.n] = @intCast(u8, ext_len >> 8);
    body.b[body.n + 1] = @intCast(u8, ext_len & 0xFF);
    body.n += 2;
    if (ext_len > 0) {
        wBytes(&body, cert_entry_extension);
    }
    const list_len = body.n - list_start;
    body.b[list_len_off] = @intCast(u8, list_len >> 16);
    body.b[list_len_off + 1] = @intCast(u8, (list_len >> 8) & 0xFF);
    body.b[list_len_off + 2] = @intCast(u8, list_len & 0xFF);

    var w = W{ .b = out, .n = 0 };
    wByte(&w, 11);
    wByte(&w, @intCast(u8, body.n >> 16));
    wByte(&w, @intCast(u8, (body.n >> 8) & 0xFF));
    wByte(&w, @intCast(u8, body.n & 0xFF));
    wBytes(&w, body.b[0..body.n]);
    return w.n;
}

fn makeCvMsg(out: []u8, scheme: u16, sig: []const u8) usize {
    var w = W{ .b = out, .n = 0 };
    wByte(&w, 15);
    wByte(&w, @intCast(u8, (4 + sig.len) >> 16));
    wByte(&w, @intCast(u8, ((4 + sig.len) >> 8) & 0xFF));
    wByte(&w, @intCast(u8, (4 + sig.len) & 0xFF));
    wByte(&w, @intCast(u8, scheme >> 8));
    wByte(&w, @intCast(u8, scheme & 0xFF));
    wByte(&w, @intCast(u8, sig.len >> 8));
    wByte(&w, @intCast(u8, sig.len & 0xFF));
    wBytes(&w, sig);
    return w.n;
}

fn hkdfLabel(secret: []const u8, label: []const u8, context: []const u8, out: []u8) void {
    var info: [160]u8 = undefined;
    var n: usize = 0;
    info[n] = @intCast(u8, out.len >> 8);
    n += 1;
    info[n] = @intCast(u8, out.len & 0xFF);
    n += 1;
    info[n] = @intCast(u8, 6 + label.len);
    n += 1;
    copy(info[n .. n + 6], "tls13 ");
    n += 6;
    copy(info[n .. n + label.len], label);
    n += label.len;
    info[n] = @intCast(u8, context.len);
    n += 1;
    copy(info[n .. n + context.len], context);
    n += context.len;
    if (secret.len == 48) {
        const prk: *const [48]u8 = @ptrCast(*const [48]u8, secret.ptr);
        crypto.hkdfExpandSha384(prk, info[0..n], out) catch @panic("hkdf");
    } else {
        const prk: *const [32]u8 = @ptrCast(*const [32]u8, secret.ptr);
        crypto.hkdfExpand(prk, info[0..n], out) catch @panic("hkdf");
    }
}

fn deriveServerKeys(kind: SuiteKind, secret: []const u8, thash: []const u8,
    key: []u8, iv: []u8, server_hs: []u8) void
{
    if (hashLen(kind) == 48) {
        var zeros: [48]u8 = undefined;
        zero(zeros[0..]);
        var early: [48]u8 = undefined;
        crypto.hkdfExtractSha384(zeros[0..], zeros[0..], &early);
        var empty: [48]u8 = undefined;
        var eh = crypto.sha384Init();
        crypto.sha384Final(&eh, &empty);
        var derived: [48]u8 = undefined;
        hkdfLabel(early[0..], "derived", empty[0..], derived[0..]);
        var handshake: [48]u8 = undefined;
        crypto.hkdfExtractSha384(derived[0..], secret, &handshake);
        hkdfLabel(handshake[0..], "s hs traffic", thash, server_hs[0..48]);
        hkdfLabel(server_hs[0..48], "key", "", key[0..32]);
        hkdfLabel(server_hs[0..48], "iv", "", iv[0..12]);
        return;
    }
    var zeros: [32]u8 = undefined;
    zero(zeros[0..]);
    var early: [32]u8 = undefined;
    crypto.hkdfExtract(zeros[0..], zeros[0..], &early);
    var empty: [32]u8 = undefined;
    var eh = crypto.sha256Init();
    crypto.sha256Final(&eh, &empty);
    var derived: [32]u8 = undefined;
    hkdfLabel(early[0..], "derived", empty[0..], derived[0..]);
    var handshake: [32]u8 = undefined;
    crypto.hkdfExtract(derived[0..], secret, &handshake);
    hkdfLabel(handshake[0..], "s hs traffic", thash, server_hs[0..32]);
    hkdfLabel(server_hs[0..32], "key", "", key[0..16]);
    hkdfLabel(server_hs[0..32], "iv", "", iv[0..12]);
}

pub fn deriveKeyIvFromSecret(secret: []const u8, key_out: []u8, iv_out: []u8) void {
    hkdfLabel(secret, "key", "", key_out);
    hkdfLabel(secret, "iv", "", iv_out);
}

pub fn updateTrafficSecret(secret: []const u8, out: []u8) void {
    hkdfLabel(secret, "traffic upd", "", out);
}

fn deriveAppTraffic(kind: SuiteKind, secret: []const u8, thash: []const u8,
    out: *AppTraffic) void
{
    zero(out.client_secret[0..]);
    zero(out.server_secret[0..]);
    zero(out.client_key[0..]);
    zero(out.server_key[0..]);
    zero(out.client_iv[0..]);
    zero(out.server_iv[0..]);
    if (hashLen(kind) == 48) {
        var zeros: [48]u8 = undefined;
        zero(zeros[0..]);
        var early: [48]u8 = undefined;
        crypto.hkdfExtractSha384(zeros[0..], zeros[0..], &early);
        var empty: [48]u8 = undefined;
        var eh = crypto.sha384Init();
        crypto.sha384Final(&eh, &empty);
        var derived: [48]u8 = undefined;
        hkdfLabel(early[0..], "derived", empty[0..], derived[0..]);
        var handshake: [48]u8 = undefined;
        crypto.hkdfExtractSha384(derived[0..], secret, &handshake);
        var derived2: [48]u8 = undefined;
        hkdfLabel(handshake[0..], "derived", empty[0..], derived2[0..]);
        var master: [48]u8 = undefined;
        crypto.hkdfExtractSha384(derived2[0..], zeros[0..], &master);
        hkdfLabel(master[0..], "c ap traffic", thash, out.client_secret[0..48]);
        hkdfLabel(master[0..], "s ap traffic", thash, out.server_secret[0..48]);
        deriveKeyIvFromSecret(out.client_secret[0..48], out.client_key[0..32], out.client_iv[0..]);
        deriveKeyIvFromSecret(out.server_secret[0..48], out.server_key[0..32], out.server_iv[0..]);
        return;
    }
    var zeros: [32]u8 = undefined;
    zero(zeros[0..]);
    var early: [32]u8 = undefined;
    crypto.hkdfExtract(zeros[0..], zeros[0..], &early);
    var empty: [32]u8 = undefined;
    var eh = crypto.sha256Init();
    crypto.sha256Final(&eh, &empty);
    var derived: [32]u8 = undefined;
    hkdfLabel(early[0..], "derived", empty[0..], derived[0..]);
    var handshake: [32]u8 = undefined;
    crypto.hkdfExtract(derived[0..], secret, &handshake);
    var derived2: [32]u8 = undefined;
    hkdfLabel(handshake[0..], "derived", empty[0..], derived2[0..]);
    var master: [32]u8 = undefined;
    crypto.hkdfExtract(derived2[0..], zeros[0..], &master);
    hkdfLabel(master[0..], "c ap traffic", thash, out.client_secret[0..32]);
    hkdfLabel(master[0..], "s ap traffic", thash, out.server_secret[0..32]);
    deriveKeyIvFromSecret(out.client_secret[0..32], out.client_key[0..16], out.client_iv[0..]);
    deriveKeyIvFromSecret(out.server_secret[0..32], out.server_key[0..16], out.server_iv[0..]);
}

fn makeFinishedMsg(out: []u8, kind: SuiteKind, thash: []const u8, server_hs: []const u8) usize {
    const hlen = hashLen(kind);
    var fk: [48]u8 = undefined;
    hkdfLabel(server_hs[0..hlen], "finished", "", fk[0..hlen]);
    var verify: [48]u8 = undefined;
    if (hlen == 48) {
        var d: [48]u8 = undefined;
        crypto.hmacSha384(fk[0..48], thash, &d);
        copy(verify[0..48], d[0..]);
    } else {
        var d: [32]u8 = undefined;
        crypto.hmacSha256(fk[0..32], thash, &d);
        copy(verify[0..32], d[0..]);
    }
    var w = W{ .b = out, .n = 0 };
    wByte(&w, 20);
    wByte(&w, 0);
    wByte(&w, 0);
    wByte(&w, @intCast(u8, hlen));
    wBytes(&w, verify[0..hlen]);
    return w.n;
}

fn appendEncrypted(out: []u8, off_in: usize, seq: *u64, kind: SuiteKind,
    key: []const u8, iv: []const u8, msg: []const u8) usize
{
    var off = off_in;
    var pos: usize = 0;
    var protected: [tls.TLS_MAX_WIRE_RECORD]u8 = undefined;
    var framed: [tls.TLS_MAX_WIRE_RECORD + tls.RECORD_HEADER_LEN]u8 = undefined;
    const ce = suiteEnum(kind);
    const klen = tls.suiteKeyLen(ce);
    while (pos < msg.len) {
        var take: usize = msg.len - pos;
        if (take > 16000) take = 16000;
        const n = tls.protectRecord13(ce, key[0..klen], iv, seq.*, tls.content_handshake,
            msg[pos .. pos + take], protected[0..]) catch @panic("protect");
        seq.* += 1;
        const flen = tls.encodeRecord(tls.content_application_data, tls.TLS_VERSION_12,
            protected[0..n], framed[0..]) catch @panic("encode");
        copy(out[off .. off + flen], framed[0..flen]);
        off += flen;
        pos += take;
    }
    return off;
}

pub fn clientKeyShare(msg: []const u8, group: u16, out: []u8) bool {
    if (msg.len < 4) return false;
    if (msg[0] != 1) return false;
    const hs_len = load24(msg, 1);
    if (4 + hs_len > msg.len) return false;
    const body = msg[4 .. 4 + hs_len];
    if (body.len < 35) return false;
    var pos: usize = 34;
    const sid_len = @intCast(usize, body[pos]);
    pos += 1;
    if (pos + sid_len + 2 > body.len) return false;
    pos += sid_len;
    const suites_len = @intCast(usize, load16(body, pos));
    pos += 2 + suites_len;
    if (pos + 1 > body.len) return false;
    const comp_len = @intCast(usize, body[pos]);
    pos += 1 + comp_len;
    if (pos + 2 > body.len) return false;
    const ext_total = @intCast(usize, load16(body, pos));
    pos += 2;
    if (pos + ext_total > body.len) return false;
    const end = pos + ext_total;
    while (pos + 4 <= end) {
        const ext_type = load16(body, pos);
        const ext_len = @intCast(usize, load16(body, pos + 2));
        pos += 4;
        if (pos + ext_len > end) return false;
        if (ext_type == 0x0033) {
            var p = pos;
            if (ext_len < 2) return false;
            const vec_len = @intCast(usize, load16(body, p));
            p += 2;
            if (p + vec_len > pos + ext_len) return false;
            const vend = p + vec_len;
            while (p + 4 <= vend) {
                const g = load16(body, p);
                const slen = @intCast(usize, load16(body, p + 2));
                p += 4;
                if (p + slen > vend) return false;
                if (g == group) {
                    if (slen > out.len) return false;
                    copy(out[0..slen], body[p .. p + slen]);
                    return true;
                }
                p += slen;
            }
            return false;
        }
        pos += ext_len;
    }
    return false;
}

pub fn clientExtension(msg: []const u8, ext_want: u16, out: []u8, out_len: *usize) bool {
    if (msg.len < 4) return false;
    if (msg[0] != 1) return false;
    const hs_len = load24(msg, 1);
    if (4 + hs_len > msg.len) return false;
    const body = msg[4 .. 4 + hs_len];
    if (body.len < 35) return false;
    var pos: usize = 34;
    const sid_len = @intCast(usize, body[pos]);
    pos += 1;
    if (pos + sid_len + 2 > body.len) return false;
    pos += sid_len;
    const suites_len = @intCast(usize, load16(body, pos));
    pos += 2 + suites_len;
    if (pos + 1 > body.len) return false;
    const comp_len = @intCast(usize, body[pos]);
    pos += 1 + comp_len;
    if (pos + 2 > body.len) return false;
    const ext_total = @intCast(usize, load16(body, pos));
    pos += 2;
    if (pos + ext_total > body.len) return false;
    const end = pos + ext_total;
    while (pos + 4 <= end) {
        const ext_type = load16(body, pos);
        const ext_len = @intCast(usize, load16(body, pos + 2));
        pos += 4;
        if (pos + ext_len > end) return false;
        if (ext_type == ext_want) {
            if (ext_len > out.len) return false;
            copy(out[0..ext_len], body[pos .. pos + ext_len]);
            out_len.* = ext_len;
            return true;
        }
        pos += ext_len;
    }
    return false;
}

fn fillRandom(out: []u8, rng: *rand.Xoshiro256) void {
    var i: usize = 0;
    while (i < out.len) {
        var v: u64 = rand.xoshiroNext(rng);
        var j: usize = 0;
        while (j < 8 and i < out.len) : (j += 1) {
            out[i] = @intCast(u8, (v >> @intCast(u6, (7 - j) * 8)) & 0xFF);
            i += 1;
        }
    }
}

// Build the server flight after ClientHello1 (or after ClientHello2 when
// `hrr_msg` is non-empty). `ch1_msg`/`ch2_msg` are handshake messages without
// record framing. When `include_auth` is false the flight stops after the
// Certificate message (enough to exercise the handshake reassembly bound).
pub fn buildFlight(out: []u8, rng: *rand.Xoshiro256, kind: SuiteKind, group: u16,
    ch1_msg: []const u8, hrr_msg: []const u8, ch2_msg: []const u8,
    include_auth: bool) ![]const u8
{
    var server_share: [133]u8 = undefined;
    var server_share_len: usize = 0;
    var secret: [66]u8 = undefined;
    var secret_len: usize = 0;

    if (group == 0x0017) {
        var cs: [65]u8 = undefined;
        if (!clientKeyShare(ch2_msg, group, cs[0..])) return error.BadClientShare;
        var priv: [32]u8 = undefined;
        var pubkey: [65]u8 = undefined;
        ecc.p256Generate(rng, &priv, &pubkey);
        var shared: [32]u8 = undefined;
        ecc.p256Ecdh(&priv, &cs, &shared) catch return error.Exchange;
        copy(server_share[0..65], pubkey[0..]);
        server_share_len = 65;
        copy(secret[0..32], shared[0..]);
        secret_len = 32;
    } else if (group == 0x001D) {
        var cs: [32]u8 = undefined;
        if (!clientKeyShare(ch1_msg, group, cs[0..])) return error.BadClientShare;
        var priv: [32]u8 = undefined;
        fillRandom(priv[0..], rng);
        priv[0] = priv[0] & 248;
        priv[31] = (priv[31] & 127) | 64;
        var pubkey: [32]u8 = undefined;
        ecc.x25519Base(&priv, &pubkey) catch return error.Exchange;
        var shared: [32]u8 = undefined;
        ecc.x25519(&priv, &cs, &shared) catch return error.Exchange;
        copy(server_share[0..32], pubkey[0..]);
        server_share_len = 32;
        copy(secret[0..32], shared[0..]);
        secret_len = 32;
    } else if (group == 0x0018) {
        var cs: [97]u8 = undefined;
        var share_msg = ch1_msg;
        if (hrr_msg.len > 0) share_msg = ch2_msg;
        if (!clientKeyShare(share_msg, group, cs[0..])) return error.BadClientShare;
        var priv: [48]u8 = undefined;
        var pubkey: [97]u8 = undefined;
        ecc.p384Generate(rng, &priv, &pubkey);
        var shared: [48]u8 = undefined;
        ecc.p384Ecdh(&priv, &cs, &shared) catch return error.Exchange;
        copy(server_share[0..97], pubkey[0..]);
        server_share_len = 97;
        copy(secret[0..48], shared[0..]);
        secret_len = 48;
    } else if (group == 0x0019) {
        var cs: [133]u8 = undefined;
        var share_msg = ch1_msg;
        if (hrr_msg.len > 0) share_msg = ch2_msg;
        if (!clientKeyShare(share_msg, group, cs[0..])) return error.BadClientShare;
        var priv: [66]u8 = undefined;
        var pubkey: [133]u8 = undefined;
        ecc.p521Generate(rng, &priv, &pubkey);
        var shared: [66]u8 = undefined;
        ecc.p521Ecdh(&priv, &cs, &shared) catch return error.Exchange;
        copy(server_share[0..133], pubkey[0..]);
        server_share_len = 133;
        copy(secret[0..66], shared[0..]);
        secret_len = 66;
    } else {
        return error.BadGroup;
    }

    const sh_len = makeServerHelloMsg(flight_sh[0..], kind, group, server_share[0..server_share_len]);

    var t = thInit();
    if (hrr_msg.len > 0) {
        thUpdate(&t, ch1_msg);
        var h1: [48]u8 = undefined;
        const hh = thFinal(&t, kind, &h1);
        const hlen = hashLen(kind);
        t = thInit();
        var mh: [4 + 48]u8 = undefined;
        mh[0] = 254;
        put24(mh[0..], 1, hlen);
        copy(mh[4 .. 4 + hlen], hh);
        thUpdate(&t, mh[0 .. 4 + hlen]);
        thUpdate(&t, hrr_msg);
        thUpdate(&t, ch2_msg);
    } else {
        thUpdate(&t, ch1_msg);
    }
    thUpdate(&t, flight_sh[0..sh_len]);

    var th1: [48]u8 = undefined;
    const thash = thFinal(&t, kind, &th1);

    var key: [32]u8 = undefined;
    var iv: [12]u8 = undefined;
    var server_hs: [48]u8 = undefined;
    deriveServerKeys(kind, secret[0..secret_len], thash, key[0..], iv[0..], server_hs[0..]);

    var off = appendRecord(out, 0, tls.content_handshake, flight_sh[0..sh_len]);
    var seq: u64 = 0;

    var mlen = makeEeMsg(flight_msg[0..]);
    thUpdate(&t, flight_msg[0..mlen]);
    off = appendEncrypted(out, off, &seq, kind, key[0..], iv[0..], flight_msg[0..mlen]);

    mlen = makeCertMsg(flight_msg[0..], leaf_der[0..leaf_der_len]);
    thUpdate(&t, flight_msg[0..mlen]);
    off = appendEncrypted(out, off, &seq, kind, key[0..], iv[0..], flight_msg[0..mlen]);

    if (!include_auth) return out[0..off];

    var thcv: [48]u8 = undefined;
    const cvhash = thFinal(&t, kind, &thcv);
    const context = "TLS 1.3, server CertificateVerify";
    var i: usize = 0;
    while (i < 64) : (i += 1) flight_content[i] = 0x20;
    copy(flight_content[64 .. 64 + context.len], context);
    flight_content[64 + context.len] = 0;
    copy(flight_content[64 + context.len + 1 .. 64 + context.len + 1 + cvhash.len], cvhash);
    const content_len = 64 + context.len + 1 + cvhash.len;
    signSlh(flight_content[0..content_len], flight_cv_sig[0..P.sig_bytes]);
    mlen = makeCvMsg(flight_msg[0..], 0x0912, flight_cv_sig[0..P.sig_bytes]);
    thUpdate(&t, flight_msg[0..mlen]);
    off = appendEncrypted(out, off, &seq, kind, key[0..], iv[0..], flight_msg[0..mlen]);

    var thfin: [48]u8 = undefined;
    const finhash = thFinal(&t, kind, &thfin);
    mlen = makeFinishedMsg(flight_msg[0..], kind, finhash, server_hs[0..hashLen(kind)]);
    thUpdate(&t, flight_msg[0..mlen]);
    off = appendEncrypted(out, off, &seq, kind, key[0..], iv[0..], flight_msg[0..mlen]);

    var app_hash: [48]u8 = undefined;
    const app_thash = thFinal(&t, kind, &app_hash);
    deriveAppTraffic(kind, secret[0..secret_len], app_thash, &app_traffic);

    return out[0..off];
}
