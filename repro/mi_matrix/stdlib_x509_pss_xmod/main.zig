// stdlib_x509_pss_xmod — STDLIB std_x509 (M4B Task 10B) RSA-PSS parameters.
//
// Drives committed RSA certificates generated once with host OpenSSL (see
// NOTES.md / certs_data.zig):
//   - RSA-PSS SHA-256/384/512 leaf chains under one RSA trust anchor
//   - a corrupted PSS signature (BadSignature)
//   - MGF1 hash != message hash (UnsupportedAlgorithm)
//   - saltLength != digest length (UnsupportedAlgorithm)
//   - SHA-1 PSS defaults (UnsupportedAlgorithm)
//   - a leaf under an id-RSASSA-PSS SPKI anchor (accepted and verified)
//   - an unchanged SHA-256 PKCS#1 v1.5 leaf chain
// Synthetic minimal certificates cover malformed/unsupported parameter shapes
// that OpenSSL will not emit: absent params (Corrupt), inner/outer mismatch
// (Corrupt), and trailerField != 1 (UnsupportedAlgorithm).
//
// GREEN (contract): deterministic byte-exact stdout `x509 pss ok\n` (RUNRC=0).
const std = @import("std");
const x509 = @import("std_x509.zig");
const certs = @import("certs_data.zig");

const NOW: i64 = 1800000000; // 2027-01-15T08:00:00Z, inside every cert.

var g_fail: u32 = 0;

var g_root_buf: [32768]u8 = undefined;
var g_root_arena = std.arena.init(g_root_buf[0..]);
var g_root_store: x509.TrustStore = undefined;
var g_root_bin: [8192]u8 = undefined;

var g_pssroot_buf: [32768]u8 = undefined;
var g_pssroot_arena = std.arena.init(g_pssroot_buf[0..]);
var g_pssroot_store: x509.TrustStore = undefined;
var g_pssroot_bin: [8192]u8 = undefined;

var g_synth_buf: [32768]u8 = undefined;
var g_synth_arena = std.arena.init(g_synth_buf[0..]);
var g_synth_bin: [8192]u8 = undefined;

var g_der: [4096]u8 = undefined;

const E_BADSIG: u8 = 1;
const E_UNSUPPORTED: u8 = 2;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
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

// Build the pinned §5.5 store with one anchor from a self-signed/root cert.
fn buildStore(c: *const x509.Cert, out: []u8) usize {
    const total = 16 + 12 + c.subject.len + c.spki.len;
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
    writeU16Le(out, 16, c.subject.len);
    writeU16Le(out, 18, c.spki.len);
    writeU32Le(out, 20, c.not_before);
    writeU32Le(out, 24, c.not_after);
    var i: usize = 0;
    while (i < c.subject.len) : (i += 1) out[28 + i] = c.subject[i];
    i = 0;
    while (i < c.spki.len) : (i += 1) out[28 + c.subject.len + i] = c.spki[i];
    return total;
}

fn loadRootStore(c: *const x509.Cert) void {
    g_root_arena = std.arena.init(g_root_buf[0..]);
    const n = buildStore(c, g_root_bin[0..]);
    x509.trustStoreLoad(&g_root_arena, g_root_bin[0..n], &g_root_store) catch @panic("root store");
}

fn loadPssRootStore(c: *const x509.Cert) void {
    g_pssroot_arena = std.arena.init(g_pssroot_buf[0..]);
    const n = buildStore(c, g_pssroot_bin[0..]);
    x509.trustStoreLoad(&g_pssroot_arena, g_pssroot_bin[0..n], &g_pssroot_store) catch @panic("pssroot store");
}

fn expectOk(der: []const u8, store: *x509.TrustStore, host: []const u8, what: []const u8) void {
    var none_buf: [1][]const u8 = undefined;
    x509.x509VerifyChainPolicy(&g_root_arena, der, none_buf[0..0], store, host, NOW, x509.strict_policy) catch @panic(what);
}

fn expectErr(der: []const u8, store: *x509.TrustStore, host: []const u8, want: u8, what: []const u8) void {
    var none_buf: [1][]const u8 = undefined;
    var matched: bool = false;
    x509.x509VerifyChainPolicy(&g_root_arena, der, none_buf[0..0], store, host, NOW, x509.strict_policy) catch |e| {
        if (want == E_BADSIG) matched = e == error.BadSignature;
        if (want == E_UNSUPPORTED) matched = e == error.UnsupportedAlgorithm;
        ck(matched, what);
        return;
    };
    @panic(what);
}

fn expectCorrupt(der: []const u8, what: []const u8) void {
    var c: x509.Cert = undefined;
    x509.x509Parse(der, &c) catch |e| {
        ck(e == error.Corrupt, what);
        return;
    };
    @panic(what);
}

fn expectUnsupported(der: []const u8, c: *const x509.Cert, what: []const u8) void {
    g_synth_arena = std.arena.init(g_synth_buf[0..]);
    const n = buildStore(c, g_synth_bin[0..]);
    var st: x509.TrustStore = undefined;
    x509.trustStoreLoad(&g_synth_arena, g_synth_bin[0..n], &st) catch @panic(what);
    var none_buf: [1][]const u8 = undefined;
    var matched: bool = false;
    x509.x509VerifyChainPolicy(&g_synth_arena, der, none_buf[0..0], &st, "pss-trailer.example.test", NOW, x509.strict_policy) catch |e| {
        matched = e == error.UnsupportedAlgorithm;
    };
    ck(matched, what);
}

// ---------------------------------------------------------------------------
// Minimal DER builder for parameter shapes OpenSSL will not emit.
// ---------------------------------------------------------------------------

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

const OID_RSA_PSS = [_]u8{ 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x0a };
const OID_MGF1 = [_]u8{ 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x08 };
const OID_SHA256 = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01 };
const OID_SHA384 = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x02 };
const OID_SAN = [_]u8{ 0x55, 0x1d, 0x11 };
const OID_BC = [_]u8{ 0x55, 0x1d, 0x13 };
const OID_KU = [_]u8{ 0x55, 0x1d, 0x0f };
const OID_EKU = [_]u8{ 0x55, 0x1d, 0x25 };

fn makeHashAlg(out: []u8, oid: []const u8) usize {
    var inner_buf: [32]u8 = undefined;
    var inner = W{ .b = inner_buf[0..], .n = 0 };
    wTlv(&inner, 0x06, oid);
    wTlv(&inner, 0x05, "");
    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, inner.b[0..inner.n]);
    return w.n;
}

fn wrapCtx(out: []u8, tag: u8, content: []const u8) usize {
    var w = W{ .b = out, .n = 0 };
    wTlv(&w, tag, content);
    return w.n;
}

fn makePssParams(out: []u8, hash_oid: []const u8, mgf_oid: []const u8,
    salt: u8, trailer: u8, include_trailer: bool) usize
{
    var hash_alg_buf: [48]u8 = undefined;
    const hash_alg = makeHashAlg(hash_alg_buf[0..], hash_oid);
    var hash_ctx_buf: [64]u8 = undefined;
    const hash_ctx = wrapCtx(hash_ctx_buf[0..], 0xa0, hash_alg_buf[0..hash_alg]);

    var mgf_alg_buf: [32]u8 = undefined;
    const mgf_alg = makeHashAlg(mgf_alg_buf[0..], mgf_oid);
    var mgf_buf: [64]u8 = undefined;
    var mgf = W{ .b = mgf_buf[0..], .n = 0 };
    wTlv(&mgf, 0x06, OID_MGF1[0..]);
    wBytes(&mgf, mgf_alg_buf[0..mgf_alg]);
    var mgf_seq_buf: [80]u8 = undefined;
    var mgf_seq = W{ .b = mgf_seq_buf[0..], .n = 0 };
    wTlv(&mgf_seq, 0x30, mgf.b[0..mgf.n]);
    var mgf_ctx_buf: [96]u8 = undefined;
    const mgf_ctx = wrapCtx(mgf_ctx_buf[0..], 0xa1, mgf_seq.b[0..mgf_seq.n]);

    const salt_byte = [_]u8{salt};
    var salt_int_buf: [8]u8 = undefined;
    var salt_int = W{ .b = salt_int_buf[0..], .n = 0 };
    wTlv(&salt_int, 0x02, salt_byte[0..]);
    var salt_ctx_buf: [16]u8 = undefined;
    const salt_ctx = wrapCtx(salt_ctx_buf[0..], 0xa2, salt_int.b[0..salt_int.n]);

    var trailer_byte = [_]u8{trailer};
    var trailer_int_buf: [8]u8 = undefined;
    var trailer_int = W{ .b = trailer_int_buf[0..], .n = 0 };
    wTlv(&trailer_int, 0x02, trailer_byte[0..]);
    var trailer_ctx_buf: [16]u8 = undefined;
    const trailer_ctx = wrapCtx(trailer_ctx_buf[0..], 0xa3, trailer_int.b[0..trailer_int.n]);

    var body_buf: [256]u8 = undefined;
    var body = W{ .b = body_buf[0..], .n = 0 };
    wBytes(&body, hash_ctx_buf[0..hash_ctx]);
    wBytes(&body, mgf_ctx_buf[0..mgf_ctx]);
    wBytes(&body, salt_ctx_buf[0..salt_ctx]);
    if (include_trailer) wBytes(&body, trailer_ctx_buf[0..trailer_ctx]);

    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, body.b[0..body.n]);
    return w.n;
}

fn makePssAlg(out: []u8, params: []const u8, has_params: bool) usize {
    var inner_buf: [512]u8 = undefined;
    var inner = W{ .b = inner_buf[0..], .n = 0 };
    wTlv(&inner, 0x06, OID_RSA_PSS[0..]);
    if (has_params) wBytes(&inner, params);
    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, inner.b[0..inner.n]);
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

fn makeSimpleExtension(out: []u8, oid: []const u8, value: []const u8) usize {
    var inner_buf: [64]u8 = undefined;
    var inner = W{ .b = inner_buf[0..], .n = 0 };
    wTlv(&inner, 0x06, oid);
    wTlv(&inner, 0x04, value);
    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, inner.b[0..inner.n]);
    return w.n;
}

fn makeSyntheticExtensions(out: []u8) usize {
    const dns = "pss-trailer.example.test";
    const bc_val = [_]u8{ 0x30, 0x00 };
    const ku_val = [_]u8{ 0x03, 0x02, 0x07, 0x80 };
    const eku_val = [_]u8{ 0x30, 0x0a, 0x06, 0x08, 0x2b, 0x06, 0x01, 0x05, 0x05, 0x07, 0x03, 0x01 };
    var gn_buf: [64]u8 = undefined;
    var gn = W{ .b = gn_buf[0..], .n = 0 };
    wHeader(&gn, 0x82, dns.len);
    wBytes(&gn, dns);
    var san_seq_buf: [96]u8 = undefined;
    var san_seq = W{ .b = san_seq_buf[0..], .n = 0 };
    wTlv(&san_seq, 0x30, gn.b[0..gn.n]);
    var san_ext_buf: [128]u8 = undefined;
    const san_ext = makeSimpleExtension(san_ext_buf[0..], OID_SAN[0..], san_seq.b[0..san_seq.n]);
    var bc_buf: [64]u8 = undefined;
    const bc_len = makeSimpleExtension(bc_buf[0..], OID_BC[0..], bc_val[0..]);
    var ku_buf: [64]u8 = undefined;
    const ku_len = makeSimpleExtension(ku_buf[0..], OID_KU[0..], ku_val[0..]);
    var eku_buf: [96]u8 = undefined;
    const eku_len = makeSimpleExtension(eku_buf[0..], OID_EKU[0..], eku_val[0..]);
    var exts_buf: [512]u8 = undefined;
    var exts = W{ .b = exts_buf[0..], .n = 0 };
    wBytes(&exts, san_ext_buf[0..san_ext]);
    wBytes(&exts, bc_buf[0..bc_len]);
    wBytes(&exts, ku_buf[0..ku_len]);
    wBytes(&exts, eku_buf[0..eku_len]);
    var exts_seq_buf: [528]u8 = undefined;
    var exts_seq = W{ .b = exts_seq_buf[0..], .n = 0 };
    wTlv(&exts_seq, 0x30, exts.b[0..exts.n]);
    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0xa3, exts_seq.b[0..exts_seq.n]);
    return w.n;
}

fn makeTbs(out: []u8, inner_alg: []const u8, issuer: []const u8,
    subject: []const u8, spki: []const u8) usize
{
    var ver_buf: [16]u8 = undefined;
    var ver = W{ .b = ver_buf[0..], .n = 0 };
    const int_two = [_]u8{2};
    wTlv(&ver, 0x02, int_two[0..]);
    var ver_ctx_buf: [24]u8 = undefined;
    var ver_ctx = W{ .b = ver_ctx_buf[0..], .n = 0 };
    wTlv(&ver_ctx, 0xa0, ver.b[0..ver.n]);

    var serial_buf: [8]u8 = undefined;
    var serial = W{ .b = serial_buf[0..], .n = 0 };
    const int_one = [_]u8{1};
    wTlv(&serial, 0x02, int_one[0..]);

    var validity_buf: [64]u8 = undefined;
    const validity = makeValidity(validity_buf[0..]);
    var ext_buf: [1024]u8 = undefined;
    const ext_len = makeSyntheticExtensions(ext_buf[0..]);

    var body_buf: [2048]u8 = undefined;
    var body = W{ .b = body_buf[0..], .n = 0 };
    wBytes(&body, ver_ctx.b[0..ver_ctx.n]);
    wBytes(&body, serial.b[0..serial.n]);
    wBytes(&body, inner_alg);
    wBytes(&body, issuer);
    wBytes(&body, validity_buf[0..validity]);
    wBytes(&body, subject);
    wBytes(&body, spki);
    wBytes(&body, ext_buf[0..ext_len]);

    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, body.b[0..body.n]);
    return w.n;
}

fn makeCert(out: []u8, tbs: []const u8, outer_alg: []const u8, sig: []const u8) usize {
    var bits_buf: [64]u8 = undefined;
    var bits = W{ .b = bits_buf[0..], .n = 0 };
    wHeader(&bits, 0x03, sig.len + 1);
    wByte(&bits, 0);
    wBytes(&bits, sig);

    var w = W{ .b = out, .n = 0 };
    wHeader(&w, 0x30, tbs.len + outer_alg.len + bits.n);
    wBytes(&w, tbs);
    wBytes(&w, outer_alg);
    wBytes(&w, bits.b[0..bits.n]);
    return w.n;
}

fn buildSynthetic(out: []u8, inner_alg: []const u8, outer_alg: []const u8,
    issuer: []const u8, subject: []const u8, spki: []const u8) usize
{
    var tbs_buf: [4096]u8 = undefined;
    const tbs = makeTbs(tbs_buf[0..], inner_alg, issuer, subject, spki);
    const sig = [_]u8{ 0xde, 0xad, 0xbe, 0xef };
    return makeCert(out, tbs_buf[0..tbs], outer_alg, sig[0..]);
}

fn expectPss(c: *const x509.Cert, hash: x509.PssHash, salt: u32, what: []const u8) void {
    ck(c.sig_alg == x509.SigAlg.rsa_pss, what);
    ck(c.pss.hash == hash, what);
    ck(c.pss.mgf_hash == hash, what);
    ck(c.pss.salt_len == salt, what);
    ck(c.pss.trailer_field == 1, what);
}

pub fn main() void {
    var rootc: x509.Cert = undefined;
    x509.x509Parse(certs.root_der[0..], &rootc) catch @panic("root parse");
    ck(rootc.pk_alg == x509.PkAlg.rsa, "root pk");

    var pssrootc: x509.Cert = undefined;
    x509.x509Parse(certs.pssroot_der[0..], &pssrootc) catch @panic("pssroot parse");
    ck(pssrootc.pk_alg == x509.PkAlg.rsa, "pssroot pk");
    expectPss(&pssrootc, x509.PssHash.sha256, 32, "pssroot params");

    loadRootStore(&rootc);
    loadPssRootStore(&pssrootc);

    var c256: x509.Cert = undefined;
    x509.x509Parse(certs.leaf256_der[0..], &c256) catch @panic("leaf256 parse");
    expectPss(&c256, x509.PssHash.sha256, 32, "leaf256 params");
    var c384: x509.Cert = undefined;
    x509.x509Parse(certs.leaf384_der[0..], &c384) catch @panic("leaf384 parse");
    expectPss(&c384, x509.PssHash.sha384, 48, "leaf384 params");
    var c512: x509.Cert = undefined;
    x509.x509Parse(certs.leaf512_der[0..], &c512) catch @panic("leaf512 parse");
    expectPss(&c512, x509.PssHash.sha512, 64, "leaf512 params");

    // Good PSS chains for SHA-256/384/512.
    expectOk(certs.leaf256_der[0..], &g_root_store, "pss-leaf.example.test", "pss sha256");
    expectOk(certs.leaf384_der[0..], &g_root_store, "pss-leaf.example.test", "pss sha384");
    expectOk(certs.leaf512_der[0..], &g_root_store, "pss-leaf.example.test", "pss sha512");

    // Corrupt one signature octet: the same params, a bad signature.
    var bad: [4096]u8 = undefined;
    const leaf_len = certs.leaf256_der.len;
    var i: usize = 0;
    while (i < leaf_len) : (i += 1) bad[i] = certs.leaf256_der[i];
    bad[leaf_len - 1] = bad[leaf_len - 1] ^ 0x01;
    expectErr(bad[0..leaf_len], &g_root_store, "pss-leaf.example.test", E_BADSIG, "pss bad signature");

    // MGF1 hash != message hash and saltLength != digest length: explicit reject.
    expectErr(certs.leaf_mgfbad_der[0..], &g_root_store, "pss-leaf.example.test", E_UNSUPPORTED, "pss mgf hash");
    expectErr(certs.leaf_salt20_der[0..], &g_root_store, "pss-leaf.example.test", E_UNSUPPORTED, "pss salt length");
    expectErr(certs.leaf_sha1_der[0..], &g_root_store, "pss-leaf.example.test", E_UNSUPPORTED, "pss sha1 defaults");

    // id-RSASSA-PSS SPKI anchor is accepted and verifies a PSS leaf.
    expectOk(certs.pssleaf256_der[0..], &g_pssroot_store, "pss-leaf.example.test", "pss spki anchor");

    // Existing PKCS#1 v1.5 path is unchanged.
    expectOk(certs.leaf_pkcs1_der[0..], &g_root_store, "pss-leaf.example.test", "pkcs1 unchanged");

    // Synthetic parameter-shape rejects.
    var inner256_buf: [256]u8 = undefined;
    const inner256 = makePssParams(inner256_buf[0..], OID_SHA256[0..], OID_SHA256[0..], 32, 1, false);
    var inner384_buf: [256]u8 = undefined;
    const inner384 = makePssParams(inner384_buf[0..], OID_SHA384[0..], OID_SHA384[0..], 48, 1, false);
    var inner_tr_buf: [256]u8 = undefined;
    const inner_tr = makePssParams(inner_tr_buf[0..], OID_SHA256[0..], OID_SHA256[0..], 32, 2, true);

    var alg_no_params_buf: [64]u8 = undefined;
    const alg_no_params = makePssAlg(alg_no_params_buf[0..], inner256_buf[0..0], false);
    var alg_inner256_buf: [512]u8 = undefined;
    const alg_inner256 = makePssAlg(alg_inner256_buf[0..], inner256_buf[0..inner256], true);
    var alg_inner384_buf: [512]u8 = undefined;
    const alg_inner384 = makePssAlg(alg_inner384_buf[0..], inner384_buf[0..inner384], true);
    var alg_trailer_buf: [512]u8 = undefined;
    const alg_trailer = makePssAlg(alg_trailer_buf[0..], inner_tr_buf[0..inner_tr], true);

    // Missing params on the outer AlgorithmIdentifier is Corrupt.
    var len = buildSynthetic(g_der[0..], alg_no_params_buf[0..alg_no_params],
        alg_no_params_buf[0..alg_no_params], c256.subject, c256.subject, c256.spki);
    expectCorrupt(g_der[0..len], "pss missing params");

    // Inner/outer params differ (SHA-256 vs SHA-384) is Corrupt.
    len = buildSynthetic(g_der[0..], alg_inner256_buf[0..alg_inner256],
        alg_inner384_buf[0..alg_inner384], c256.subject, c256.subject, c256.spki);
    expectCorrupt(g_der[0..len], "pss inner outer mismatch");

    // trailerField != 1 parses but is an explicit verification reject.
    len = buildSynthetic(g_der[0..], alg_trailer_buf[0..alg_trailer],
        alg_trailer_buf[0..alg_trailer], c256.subject, c256.subject, c256.spki);
    var ct: x509.Cert = undefined;
    x509.x509Parse(g_der[0..len], &ct) catch @panic("pss trailer parse");
    ck(ct.pss.trailer_field == 2, "pss trailer stored");
    expectUnsupported(g_der[0..len], &ct, "pss trailer");

    if (g_fail == 0) {
        std.io.write("x509 pss ok\n");
    } else {
        std.io.write("x509 pss FAIL\n");
    }
}
