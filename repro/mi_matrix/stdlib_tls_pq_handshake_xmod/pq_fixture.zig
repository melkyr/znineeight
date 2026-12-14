// pq_fixture.zig — shared PQ TLS fixture support (Task 11A).
//
// Builds a self-contained TLS 1.3 server flight for the two new fixtures:
// a synthetic leaf certificate whose SPKI is SLH-DSA-SHA2-128f (signed by the
// same SLH-DSA key), a real RFC 10024 hybrid server share/secret via
// std_pq_hybrid, a PQ CertificateVerify, and the TLS 1.3 key schedule from
// std_crypto. The certificate/issuer identity is test-only and deterministic;
// no production signing is added to the library.
const std = @import("std");
const tls = @import("std_tls.zig");
const crypto = @import("std_crypto.zig");
const slh = @import("std_slhdsa.zig");
const ecc = @import("std_ecc.zig");
const hy = @import("std_pq_hybrid.zig");
const x509 = @import("std_x509.zig");
const rand = @import("std_rand.zig");

pub const hostname = "pq.test";
pub const now_unix: i64 = 1800000000;

const P = slh.slh_sha2_128f;
const CN_OID = [_]u8{ 0x55, 0x04, 0x03 };
const SAN_OID = [_]u8{ 0x55, 0x1d, 0x11 };
const BC_OID = [_]u8{ 0x55, 0x1d, 0x13 };
const KU_OID = [_]u8{ 0x55, 0x1d, 0x0f };
const EKU_OID = [_]u8{ 0x55, 0x1d, 0x25 };
const OID_SLH = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x15 };

const CA_NB: i64 = 1704067200; // 2024-01-01
const CA_NA: i64 = 1893456000; // 2030-01-01

pub var sk_seed: [16]u8 = undefined;
pub var pk_seed: [16]u8 = undefined;
pub var pk: [32]u8 = undefined;
var ca_name: [128]u8 = undefined;
var ca_name_len: usize = 0;
var leaf_name: [128]u8 = undefined;
var leaf_name_len: usize = 0;
var ca_spki: [64]u8 = undefined;
var ca_spki_len: usize = 0;
pub var leaf_der: [32768]u8 = undefined;
pub var leaf_der_len: usize = 0;
var anchors: [1]x509.TrustAnchor = undefined;
pub var store: x509.TrustStore = undefined;
pub var server_raw: [65536]u8 = undefined;
var sig_buf: [slh.MAX_SIG]u8 = undefined;
var fixed_random: [32]u8 = undefined;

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
    var enc: [8192]u8 = undefined;
    enc[0] = 0;
    enc[1] = 0;
    copy(enc[2 .. 2 + msg.len], msg);
    var digest: [slh.MAX_M]u8 = undefined;
    slh.hMsg(P, r[0..P.n], pk_seed[0..], pk[P.n .. 2 * P.n], enc[0 .. 2 + msg.len], digest[0..P.m]);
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

fn makeSimpleExtension(out: []u8, oid: []const u8, value: []const u8) usize {
    var inner_buf: [64]u8 = undefined;
    var inner = W{ .b = inner_buf[0..], .n = 0 };
    wTlv(&inner, 0x06, oid);
    wTlv(&inner, 0x04, value);
    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, inner.b[0..inner.n]);
    return w.n;
}

fn makeSan(out: []u8, dns: []const u8) usize {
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
    var ext_content_buf: [160]u8 = undefined;
    var ext_content = W{ .b = ext_content_buf[0..], .n = 0 };
    wTlv(&ext_content, 0x06, SAN_OID[0..]);
    wBytes(&ext_content, oct.b[0..oct.n]);
    var ext_buf: [176]u8 = undefined;
    var ext = W{ .b = ext_buf[0..], .n = 0 };
    wTlv(&ext, 0x30, ext_content.b[0..ext_content.n]);
    const bc_val = [_]u8{ 0x30, 0x00 };
    const ku_val = [_]u8{ 0x03, 0x02, 0x07, 0x80 };
    const eku_val = [_]u8{ 0x30, 0x0a, 0x06, 0x08, 0x2b, 0x06, 0x01, 0x05, 0x05, 0x07, 0x03, 0x01 };
    var bc_buf: [64]u8 = undefined;
    const bc_len = makeSimpleExtension(bc_buf[0..], BC_OID[0..], bc_val[0..]);
    var ku_buf: [64]u8 = undefined;
    const ku_len = makeSimpleExtension(ku_buf[0..], KU_OID[0..], ku_val[0..]);
    var eku_buf: [96]u8 = undefined;
    const eku_len = makeSimpleExtension(eku_buf[0..], EKU_OID[0..], eku_val[0..]);
    var exts_buf: [512]u8 = undefined;
    var exts = W{ .b = exts_buf[0..], .n = 0 };
    wBytes(&exts, ext.b[0..ext.n]);
    wBytes(&exts, bc_buf[0..bc_len]);
    wBytes(&exts, ku_buf[0..ku_len]);
    wBytes(&exts, eku_buf[0..eku_len]);
    var exts_seq_buf: [528]u8 = undefined;
    var exts_seq = W{ .b = exts_seq_buf[0..], .n = 0 };
    wTlv(&exts_seq, 0x30, exts.b[0..exts.n]);
    var wrap_buf: [544]u8 = undefined;
    var wrap = W{ .b = wrap_buf[0..], .n = 0 };
    wTlv(&wrap, 0xa3, exts_seq.b[0..exts_seq.n]);
    copy(out[0..wrap.n], wrap.b[0..wrap.n]);
    return wrap.n;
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

    var san_buf: [256]u8 = undefined;
    const san = makeSan(san_buf[0..], hostname);

    var content_buf: [2048]u8 = undefined;
    var c = W{ .b = content_buf[0..], .n = 0 };
    wBytes(&c, ver_wrap.b[0..ver_wrap.n]);
    wBytes(&c, serial.b[0..serial.n]);
    wBytes(&c, alg_buf[0..alg]);
    wBytes(&c, issuer);
    wBytes(&c, validity_buf[0..validity]);
    wBytes(&c, subject);
    wBytes(&c, spki);
    wBytes(&c, san_buf[0..san]);

    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, c.b[0..c.n]);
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

pub fn initIdentity() void {
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        sk_seed[i] = @intCast(u8, i + 1);
        pk_seed[i] = @intCast(u8, 0xA0 + i);
    }
    pkFromSeed();
    ca_name_len = makeName(ca_name[0..], "PQ Test CA");
    leaf_name_len = makeName(leaf_name[0..], hostname);
    ca_spki_len = makeSpki(ca_spki[0..], OID_SLH[0..], pk[0..]);

    var tbs_buf: [2048]u8 = undefined;
    const tbs_len = makeTbs(tbs_buf[0..], OID_SLH[0..], ca_name[0..ca_name_len],
        leaf_name[0..leaf_name_len], ca_spki[0..ca_spki_len]);
    signSlh(tbs_buf[0..tbs_len], sig_buf[0..P.sig_bytes]);
    leaf_der_len = makeCert(leaf_der[0..], OID_SLH[0..], tbs_buf[0..tbs_len], sig_buf[0..P.sig_bytes]);

    anchors[0] = x509.TrustAnchor{
        .subject = ca_name[0..ca_name_len],
        .spki = ca_spki[0..ca_spki_len],
        .not_before = CA_NB,
        .not_after = CA_NA,
    };
    store = x509.TrustStore{ .anchors = anchors[0..1] };
    i = 0;
    while (i < fixed_random.len) : (i += 1) fixed_random[i] = @intCast(u8, 0x11 + i);
}

pub fn randomBytes() []const u8 {
    return fixed_random[0..];
}

pub fn trustStore() *x509.TrustStore {
    return &store;
}

pub fn clientShare(ch: []const u8, group: u16, out: []u8) bool {
    if (ch.len < 9) return false;
    if (ch[0] != tls.content_handshake or ch[5] != 1) return false;
    const rec_len = load16(ch, 3);
    if (5 + rec_len > ch.len) return false;
    const hs_len = load24(ch, 6);
    if (4 + hs_len > rec_len) return false;
    const body = ch[9 .. 9 + hs_len];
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

pub fn makeServerHelloMsg(out: []u8, group: u16, share: []const u8, random: []const u8) usize {
    var w = W{ .b = out, .n = 4 };
    wByte(&w, @intCast(u8, tls.TLS_VERSION_12 >> 8));
    wByte(&w, @intCast(u8, tls.TLS_VERSION_12 & 0xFF));
    wBytes(&w, random);
    wByte(&w, 0); // session id len
    wByte(&w, 0x13);
    wByte(&w, 0x01);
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
    out[0] = 2; // ServerHello
    put24(out, 1, w.n - 4);
    return w.n;
}

fn appendRecord(out: []u8, off_in: usize, ctype: u8, payload: []const u8) usize {
    var off = off_in;
    out[off] = ctype;
    put16(out, off + 1, @intCast(usize, tls.TLS_VERSION_12));
    put16(out, off + 3, payload.len);
    copy(out[off + 5 .. off + 5 + payload.len], payload);
    off += 5 + payload.len;
    return off;
}

fn appendEncrypted(out: []u8, off_in: usize, seq: *u64,
    key: []const u8, iv: []const u8, msg: []const u8) usize
{
    var off = off_in;
    var pos: usize = 0;
    var protected: [tls.TLS_MAX_WIRE_RECORD]u8 = undefined;
    var framed: [tls.TLS_MAX_WIRE_RECORD + tls.RECORD_HEADER_LEN]u8 = undefined;
    while (pos < msg.len) {
        var take: usize = msg.len - pos;
        if (take > 16000) take = 16000;
        const n = tls.protectRecord13(tls.CipherSuite.tls13_aes_128_gcm_sha256,
            key, iv, seq.*, tls.content_handshake, msg[pos .. pos + take], protected[0..]) catch @panic("protect");
        seq.* += 1;
        const flen = tls.encodeRecord(tls.content_application_data, tls.TLS_VERSION_12,
            protected[0..n], framed[0..]) catch @panic("encode");
        copy(out[off .. off + flen], framed[0..flen]);
        off += flen;
        pos += take;
    }
    return off;
}

fn hkdfLabel(secret: []const u8, label: []const u8, context: []const u8, out: []u8) void {
    var info: [128]u8 = undefined;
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
    const prk: *const [32]u8 = @ptrCast(*const [32]u8, secret.ptr);
    crypto.hkdfExpand(prk, info[0..n], out) catch @panic("hkdf");
}

fn deriveKeys(shared: []const u8, ch_hs: []const u8, sh_msg: []const u8,
    key: []u8, iv: []u8, hs_secret: []u8)
{
    var zeros: [32]u8 = undefined;
    zero(zeros[0..]);
    var early: [32]u8 = undefined;
    crypto.hkdfExtract(zeros[0..], zeros[0..], &early);
    var empty_hash: [32]u8 = undefined;
    var eh = crypto.sha256Init();
    crypto.sha256Final(&eh, &empty_hash);
    var derived: [32]u8 = undefined;
    hkdfLabel(early[0..], "derived", empty_hash[0..], derived[0..]);
    var handshake: [32]u8 = undefined;
    crypto.hkdfExtract(derived[0..], shared, &handshake);

    var th = crypto.sha256Init();
    crypto.sha256Update(&th, ch_hs);
    crypto.sha256Update(&th, sh_msg);
    var thash: [32]u8 = undefined;
    crypto.sha256Final(&th, &thash);

    hkdfLabel(handshake[0..], "s hs traffic", thash[0..], hs_secret[0..32]);
    hkdfLabel(hs_secret[0..32], "key", "", key[0..16]);
    hkdfLabel(hs_secret[0..32], "iv", "", iv[0..12]);
}

fn transcriptHash(hasher: *crypto.Sha256) [32]u8 {
    var h = hasher.*;
    var out: [32]u8 = undefined;
    crypto.sha256Final(&h, &out);
    return out;
}

fn addMsg(hasher: *crypto.Sha256, msg: []const u8) void {
    crypto.sha256Update(hasher, msg);
}

fn makeCertMsg(out: []u8, count: usize, dummy: bool) usize {
    var w = W{ .b = out, .n = 0 };
    var body_buf: [32768]u8 = undefined;
    var body = W{ .b = body_buf[0..], .n = 0 };
    wByte(&body, 0); // request context
    const list_len_off = body.n;
    body.n += 3;
    const list_start = body.n;
    var i: usize = 0;
    while (i < count) : (i += 1) {
        var cert: []const u8 = undefined;
        if (dummy) {
            var d: [16]u8 = undefined;
            zero(d[0..]);
            d[0] = 0x30;
            d[1] = 0x0e;
            cert = d[0..16];
        } else {
            cert = leaf_der[0..leaf_der_len];
        }
        if (cert.len + 5 > body.b.len - body.n) @panic("cert buffer");
        body.b[body.n] = @intCast(u8, cert.len >> 16);
        body.b[body.n + 1] = @intCast(u8, (cert.len >> 8) & 0xFF);
        body.b[body.n + 2] = @intCast(u8, cert.len & 0xFF);
        body.n += 3;
        copy(body.b[body.n .. body.n + cert.len], cert);
        body.n += cert.len;
        body.b[body.n] = 0;
        body.b[body.n + 1] = 0;
        body.n += 2;
    }
    const list_len = body.n - list_start;
    body.b[list_len_off] = @intCast(u8, list_len >> 16);
    body.b[list_len_off + 1] = @intCast(u8, (list_len >> 8) & 0xFF);
    body.b[list_len_off + 2] = @intCast(u8, list_len & 0xFF);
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

fn makeFinishedMsg(out: []u8, thash: []const u8, server_secret: []const u8) usize {
    var fk: [32]u8 = undefined;
    hkdfLabel(server_secret[0..32], "finished", "", fk[0..32]);
    var verify: [32]u8 = undefined;
    crypto.hmacSha256(fk[0..32], thash, &verify);
    var w = W{ .b = out, .n = 0 };
    wByte(&w, 20);
    wByte(&w, 0);
    wByte(&w, 0);
    wByte(&w, 32);
    wBytes(&w, verify[0..32]);
    return w.n;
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

pub fn buildServerHelloRecord(out: []u8, group: u16, share: []const u8, random: []const u8) usize {
    var msg: [2048]u8 = undefined;
    const mlen = makeServerHelloMsg(msg[0..], group, share, random);
    return appendRecord(out, 0, tls.content_handshake, msg[0..mlen]);
}

pub fn buildFlight(ch: []const u8, rng: *rand.Xoshiro256, group: u16,
    cv_scheme: u16, sign_cv: bool, dummy_chain: bool) ![]const u8
{
    var server_share: [1249]u8 = undefined;
    var server_share_len: usize = 0;
    var secret: [64]u8 = undefined;
    var secret_len: usize = 0;

    if (group == hy.group_x25519_mlkem768) {
        var cs: [1216]u8 = undefined;
        if (!clientShare(ch, group, cs[0..])) return error.BadClientShare;
        var ss: [1120]u8 = undefined;
        var sec: [64]u8 = undefined;
        hy.hybridX25519MlKem768ServerExchange(rng, &cs, &ss, &sec) catch return error.Exchange;
        copy(server_share[0..1120], ss[0..]);
        server_share_len = 1120;
        copy(secret[0..64], sec[0..]);
        secret_len = 64;
    } else if (group == hy.group_secp256r1_mlkem768) {
        var cs: [1249]u8 = undefined;
        if (!clientShare(ch, group, cs[0..])) return error.BadClientShare;
        var ss: [1153]u8 = undefined;
        var sec: [64]u8 = undefined;
        hy.hybridP256MlKem768ServerExchange(rng, &cs, &ss, &sec) catch return error.Exchange;
        copy(server_share[0..1153], ss[0..]);
        server_share_len = 1153;
        copy(secret[0..64], sec[0..]);
        secret_len = 64;
    } else if (group == 0x001D) {
        var cs: [32]u8 = undefined;
        if (!clientShare(ch, group, cs[0..])) return error.BadClientShare;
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
    } else {
        return error.BadGroup;
    }

    var random: [32]u8 = undefined;
    var i: usize = 0;
    while (i < 32) : (i += 1) random[i] = @intCast(u8, 0x11 + i);
    var sh_msg: [2048]u8 = undefined;
    const sh_len = makeServerHelloMsg(sh_msg[0..], group, server_share[0..server_share_len], random[0..]);

    var key: [16]u8 = undefined;
    var iv: [12]u8 = undefined;
    var server_hs: [32]u8 = undefined;
    deriveKeys(secret[0..secret_len], ch[5 .. 5 + load16(ch, 3)], sh_msg[0..sh_len], key[0..], iv[0..], server_hs[0..]);

    var off = appendRecord(server_raw[0..], 0, tls.content_handshake, sh_msg[0..sh_len]);
    var seq: u64 = 0;
    var hasher = crypto.sha256Init();
    addMsg(&hasher, ch[5 .. 5 + load16(ch, 3)]);
    addMsg(&hasher, sh_msg[0..sh_len]);

    var msg: [tls.TLS_HANDSHAKE_MAX]u8 = undefined;
    var mlen = makeEeMsg(msg[0..]);
    addMsg(&hasher, msg[0..mlen]);
    off = appendEncrypted(server_raw[0..], off, &seq, key[0..], iv[0..], msg[0..mlen]);

    if (dummy_chain) {
        mlen = makeCertMsg(msg[0..], 10, true);
    } else {
        mlen = makeCertMsg(msg[0..], 1, false);
    }
    addMsg(&hasher, msg[0..mlen]);
    off = appendEncrypted(server_raw[0..], off, &seq, key[0..], iv[0..], msg[0..mlen]);

    const th = transcriptHash(&hasher);
    var cv_sig: [slh.MAX_SIG]u8 = undefined;
    var cv_sig_len: usize = 0;
    if (sign_cv) {
        const context = "TLS 1.3, server CertificateVerify";
        var content: [64 + 33 + 1 + 32]u8 = undefined;
        i = 0;
        while (i < 64) : (i += 1) content[i] = 0x20;
        copy(content[64 .. 64 + context.len], context);
        content[64 + context.len] = 0;
        copy(content[64 + context.len + 1 .. 64 + context.len + 1 + 32], th[0..32]);
        signSlh(content[0 .. 64 + context.len + 1 + 32], cv_sig[0..P.sig_bytes]);
        cv_sig_len = P.sig_bytes;
    } else {
        cv_sig[0] = 0xAA;
        cv_sig_len = 1;
    }
    mlen = makeCvMsg(msg[0..], cv_scheme, cv_sig[0..cv_sig_len]);
    addMsg(&hasher, msg[0..mlen]);
    off = appendEncrypted(server_raw[0..], off, &seq, key[0..], iv[0..], msg[0..mlen]);

    const th2 = transcriptHash(&hasher);
    mlen = makeFinishedMsg(msg[0..], th2[0..], server_hs[0..]);
    addMsg(&hasher, msg[0..mlen]);
    off = appendEncrypted(server_raw[0..], off, &seq, key[0..], iv[0..], msg[0..mlen]);

    return server_raw[0..off];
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
