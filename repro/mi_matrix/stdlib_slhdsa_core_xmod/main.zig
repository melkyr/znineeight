// stdlib_slhdsa_core_xmod — STDLIB std_slhdsa core (Task 7) fixture.
//
// std_slhdsa.zig implements the FIPS 205 SLH-DSA core shared by sign and
// verify: the complete Table 2 parameter table for the SHA2 and SHAKE families
// (128/192/256, s/f), the uncompressed/compressed ADRS helpers, the PRF/F/H/T
// and H_msg hash functions, and the WOTS+, FORS, XMSS and hypertree primitives.
//
// GREEN (contract): deterministic byte-exact stdout `slhdsa core ok\n` (RUNRC=0).
// A mismatch increments g_fail and calls @panic. The parameter table is checked
// structurally (h = d*h', len = 2n+3, sig = n*(1 + k*(a+1) + h + d*len)) and
// against the exact FIPS 205 values. WOTS+ chains are checked for the
// concatenation property; WOTS+, FORS, XMSS and hypertree are checked by
// sign/produce and recover/verify round-trips (including wrong-input negatives).
//
// No external vectors are committed here: Task 8 adds the FIPS 205 ACVP/public
// verify vectors on top of this core. These round-trips independently exercise
// the chaining, Merkle reconstruction, address layout, and hash-domain choices.
const std = @import("std");
const slh = @import("std_slhdsa.zig");

var g_fail: u32 = 0;

// Tiny well-formed parameter vectors. These exercise the generic FORS/XMSS/HT
// algorithms (a > 1, k > 1, d > 1, h = d*h') without the multi-minute cost of
// the large official hypertrees under the default -fsafe build. The official
// Table 2 constants are pinned separately and Task 8 verifies the real sets.
const tiny_sha2 = slh.SlhParams{
    .family = slh.FAMILY_SHA2,
    .n = 16,
    .h = 9,
    .d = 3,
    .hm = 3,
    .a = 3,
    .k = 3,
    .m = 30,
    .len = 35,
    .pk_bytes = 32,
    .sk_bytes = 64,
    .sig_bytes = 2032,
    .category = 1,
};

const tiny_shake = slh.SlhParams{
    .family = slh.FAMILY_SHAKE,
    .n = 16,
    .h = 9,
    .d = 3,
    .hm = 3,
    .a = 3,
    .k = 3,
    .m = 30,
    .len = 35,
    .pk_bytes = 32,
    .sk_bytes = 64,
    .sig_bytes = 2032,
    .category = 1,
};

var g_sig: [slh.MAX_SIG]u8 = undefined;
var g_fors_sig: [slh.SLH_MAX_K * (slh.MAX_A + 1) * slh.MAX_N]u8 = undefined;
var g_wots_sig: [slh.MAX_LEN * slh.MAX_N]u8 = undefined;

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

fn eqStr(a: []const u8, b: []const u8) bool {
    return eqBytes(a, b);
}

fn fillBytes(buf: []u8, tag: u8) void {
    var i: usize = 0;
    while (i < buf.len) : (i += 1) {
        buf[i] = @intCast(u8, (@intCast(u32, i) * 13 + @intCast(u32, tag) * 7 + 3) & 0xFF);
    }
}

fn copyN(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < dst.len) : (i += 1) dst[i] = src[i];
}

fn setupSeeds(p: slh.SlhParams, sk: *[slh.MAX_N]u8, pk: *[slh.MAX_N]u8, tag: u8) void {
    var i: usize = 0;
    while (i < p.n) : (i += 1) {
        sk[i] = @intCast(u8, (i * 7 + @as(usize, tag) * 3 + 1) & 0xFF);
        pk[i] = @intCast(u8, (i * 11 + @as(usize, tag) * 5 + 2) & 0xFF);
    }
}

fn ckSet(p: slh.SlhParams, fam: u8, n: usize, h: usize, d: usize, hm: usize, a: usize, k: usize, m: usize, sig: usize, cat: u8) void {
    ck(p.family == fam, "family");
    ck(p.n == n and p.h == h and p.d == d and p.hm == hm, "shape");
    ck(p.a == a and p.k == k and p.m == m, "dims");
    ck(p.sig_bytes == sig and p.category == cat, "sizes");
    ck(p.len == 2 * n + 3, "len");
}

fn checkParams() void {
    ck(slh.MAX_N == 32 and slh.MAX_H == 68 and slh.MAX_LEN == 67, "maxima");
    ck(slh.MAX_SIG == 49856, "max sig");
    ck(slh.ADRS_SIZE == 32 and slh.ADRSC_SIZE == 22, "adrs sizes");
    ck(slh.all_sets.len == 12, "set count");

    ckSet(slh.slh_sha2_128s, slh.FAMILY_SHA2, 16, 63, 7, 9, 12, 14, 30, 7856, 1);
    ckSet(slh.slh_sha2_128f, slh.FAMILY_SHA2, 16, 66, 22, 3, 6, 33, 34, 17088, 1);
    ckSet(slh.slh_sha2_192s, slh.FAMILY_SHA2, 24, 63, 7, 9, 14, 17, 39, 16224, 3);
    ckSet(slh.slh_sha2_192f, slh.FAMILY_SHA2, 24, 66, 22, 3, 8, 33, 42, 35664, 3);
    ckSet(slh.slh_sha2_256s, slh.FAMILY_SHA2, 32, 64, 8, 8, 14, 22, 47, 29792, 5);
    ckSet(slh.slh_sha2_256f, slh.FAMILY_SHA2, 32, 68, 17, 4, 9, 35, 49, 49856, 5);

    ckSet(slh.slh_shake_128s, slh.FAMILY_SHAKE, 16, 63, 7, 9, 12, 14, 30, 7856, 1);
    ckSet(slh.slh_shake_128f, slh.FAMILY_SHAKE, 16, 66, 22, 3, 6, 33, 34, 17088, 1);
    ckSet(slh.slh_shake_192s, slh.FAMILY_SHAKE, 24, 63, 7, 9, 14, 17, 39, 16224, 3);
    ckSet(slh.slh_shake_192f, slh.FAMILY_SHAKE, 24, 66, 22, 3, 8, 33, 42, 35664, 3);
    ckSet(slh.slh_shake_256s, slh.FAMILY_SHAKE, 32, 64, 8, 8, 14, 22, 47, 29792, 5);
    ckSet(slh.slh_shake_256f, slh.FAMILY_SHAKE, 32, 68, 17, 4, 9, 35, 49, 49856, 5);

    // Structural invariants over the whole compile-time table.
    var i: usize = 0;
    while (i < slh.all_sets.len) : (i += 1) {
        var p = slh.all_sets[i].params;
        ck(p.h == p.d * p.hm, "h = d*hm");
        ck(p.len == 2 * p.n + 3, "table len");
        ck(p.pk_bytes == 2 * p.n and p.sk_bytes == 4 * p.n, "key sizes");
        var want: usize = p.n * (1 + p.k * (p.a + 1) + p.h + p.d * p.len);
        ck(p.sig_bytes == want, "sig formula");
        ck(p.m <= slh.MAX_M and p.m > 0, "m range");
    }

    ck(eqStr(slh.all_sets[0].name, "SLH-DSA-SHA2-128s"), "name 0");
    ck(eqStr(slh.all_sets[5].name, "SLH-DSA-SHA2-256f"), "name 5");
    ck(eqStr(slh.all_sets[6].name, "SLH-DSA-SHAKE-128s"), "name 6");
    ck(eqStr(slh.all_sets[11].name, "SLH-DSA-SHAKE-256f"), "name 11");
}

fn wotsSetup(adrs: []u8, kp: u32) void {
    slh.adrsZero(adrs);
    slh.adrsSetLayer(adrs, 0);
    slh.adrsSetTree(adrs, 0x0123456789);
    slh.adrsSetTypeClear(adrs, slh.ADRS_WOTS_HASH);
    slh.adrsSetKeypair(adrs, kp);
}

fn checkChain(p: slh.SlhParams, tag: u8) void {
    var sk_seed: [slh.MAX_N]u8 = undefined;
    var pk_seed: [slh.MAX_N]u8 = undefined;
    setupSeeds(p, &sk_seed, &pk_seed, tag);

    var adrs: slh.Adrs = undefined;
    wotsSetup(adrs[0..], 5);

    var inbuf: [slh.MAX_N]u8 = undefined;
    fillBytes(inbuf[0..p.n], tag + 1);
    var full: [slh.MAX_N]u8 = undefined;
    var part: [slh.MAX_N]u8 = undefined;
    var rest: [slh.MAX_N]u8 = undefined;
    var zero: [slh.MAX_N]u8 = undefined;

    slh.wotsChain(full[0..p.n], inbuf[0..p.n], 0, 15, p, pk_seed[0..p.n], adrs[0..]);
    slh.wotsChain(part[0..p.n], inbuf[0..p.n], 0, 7, p, pk_seed[0..p.n], adrs[0..]);
    slh.wotsChain(rest[0..p.n], part[0..p.n], 7, 8, p, pk_seed[0..p.n], adrs[0..]);
    ck(eqBytes(full[0..p.n], rest[0..p.n]), "chain split");

    slh.wotsChain(zero[0..p.n], inbuf[0..p.n], 0, 0, p, pk_seed[0..p.n], adrs[0..]);
    ck(eqBytes(zero[0..p.n], inbuf[0..p.n]), "chain zero steps");
}

fn checkWots(p: slh.SlhParams, tag: u8) void {
    var sk_seed: [slh.MAX_N]u8 = undefined;
    var pk_seed: [slh.MAX_N]u8 = undefined;
    setupSeeds(p, &sk_seed, &pk_seed, tag);

    var pk1: [slh.MAX_N]u8 = undefined;
    var pk2: [slh.MAX_N]u8 = undefined;
    var pkx: [slh.MAX_N]u8 = undefined;
    var msg: [slh.MAX_N]u8 = undefined;
    fillBytes(msg[0..p.n], tag + 9);

    var adrs: slh.Adrs = undefined;

    wotsSetup(adrs[0..], 5);
    slh.wotsPkGen(pk1[0..p.n], sk_seed[0..p.n], pk_seed[0..p.n], adrs[0..], p);
    wotsSetup(adrs[0..], 5);
    slh.wotsPkGen(pk2[0..p.n], sk_seed[0..p.n], pk_seed[0..p.n], adrs[0..], p);
    ck(eqBytes(pk1[0..p.n], pk2[0..p.n]), "wots pk deterministic");

    wotsSetup(adrs[0..], 5);
    slh.wotsSign(g_wots_sig[0 .. p.len * p.n], msg[0..p.n], sk_seed[0..p.n], pk_seed[0..p.n], adrs[0..], p);

    wotsSetup(adrs[0..], 5);
    slh.wotsPkFromSig(pkx[0..p.n], g_wots_sig[0 .. p.len * p.n], msg[0..p.n], pk_seed[0..p.n], adrs[0..], p);
    ck(eqBytes(pkx[0..p.n], pk1[0..p.n]), "wots sign/recover");

    msg[0] = msg[0] ^ 0xFF;
    wotsSetup(adrs[0..], 5);
    slh.wotsPkFromSig(pkx[0..p.n], g_wots_sig[0 .. p.len * p.n], msg[0..p.n], pk_seed[0..p.n], adrs[0..], p);
    ck(!eqBytes(pkx[0..p.n], pk1[0..p.n]), "wots wrong message");
}

fn forsSetup(adrs: []u8, kp: u32) void {
    slh.adrsZero(adrs);
    slh.adrsSetLayer(adrs, 0);
    slh.adrsSetTree(adrs, 0x00ABCDEF01);
    slh.adrsSetTypeClear(adrs, slh.ADRS_FORS_TREE);
    slh.adrsSetKeypair(adrs, kp);
}

fn checkFors(p: slh.SlhParams, tag: u8) void {
    var sk_seed: [slh.MAX_N]u8 = undefined;
    var pk_seed: [slh.MAX_N]u8 = undefined;
    setupSeeds(p, &sk_seed, &pk_seed, tag);

    var adrs: slh.Adrs = undefined;
    forsSetup(adrs[0..], 2);

    // Root of the first FORS tree (node index 0 at height a), checked twice.
    var root1: [slh.MAX_N]u8 = undefined;
    var root2: [slh.MAX_N]u8 = undefined;
    slh.forsNode(root1[0..p.n], sk_seed[0..p.n], pk_seed[0..p.n], adrs[0..], 0, @intCast(u32, p.a), p);
    forsSetup(adrs[0..], 2);
    slh.forsNode(root2[0..p.n], sk_seed[0..p.n], pk_seed[0..p.n], adrs[0..], 0, @intCast(u32, p.a), p);
    ck(eqBytes(root1[0..p.n], root2[0..p.n]), "fors tree deterministic");

    // Full FORS public key: T over the k per-tree roots. At height a, tree i
    // is the subtree rooted at node index i.
    var roots: [slh.SLH_MAX_K * slh.MAX_N]u8 = undefined;
    var i: usize = 0;
    while (i < p.k) : (i += 1) {
        forsSetup(adrs[0..], 2);
        slh.forsNode(roots[i * p.n .. i * p.n + p.n], sk_seed[0..p.n], pk_seed[0..p.n], adrs[0..], @intCast(u32, i), @intCast(u32, p.a), p);
    }
    var base_adrs: slh.Adrs = undefined;
    forsSetup(base_adrs[0..], 2);
    var t_adrs: slh.Adrs = undefined;
    slh.adrsCopy(t_adrs[0..], base_adrs[0..]);
    slh.adrsSetTypeClear(t_adrs[0..], slh.ADRS_FORS_ROOTS);
    slh.adrsCopyKeypair(t_adrs[0..], base_adrs[0..]);
    var forest: [slh.MAX_N]u8 = undefined;
    slh.tHash(p, pk_seed[0..p.n], t_adrs[0..], roots[0 .. p.k * p.n], forest[0..p.n]);

    var md: [64]u8 = undefined;
    var md_len: usize = (p.k * p.a + 7) / 8;
    fillBytes(md[0..md_len], tag + 17);

    forsSetup(adrs[0..], 2);
    slh.forsSign(g_fors_sig[0 .. p.k * (p.a + 1) * p.n], md[0..md_len], sk_seed[0..p.n], pk_seed[0..p.n], adrs[0..], p);

    var pkf: [slh.MAX_N]u8 = undefined;
    var pkf2: [slh.MAX_N]u8 = undefined;
    forsSetup(adrs[0..], 2);
    slh.forsPkFromSig(pkf[0..p.n], g_fors_sig[0 .. p.k * (p.a + 1) * p.n], md[0..md_len], pk_seed[0..p.n], adrs[0..], p);
    ck(eqBytes(pkf[0..p.n], forest[0..p.n]), "fors sign/recover vs forest root");

    // The recovered FORS key is independent of the digest: a different md
    // produces a different signature but the same public key.
    md[0] = md[0] ^ 0xFF;
    forsSetup(adrs[0..], 2);
    slh.forsSign(g_fors_sig[0 .. p.k * (p.a + 1) * p.n], md[0..md_len], sk_seed[0..p.n], pk_seed[0..p.n], adrs[0..], p);
    forsSetup(adrs[0..], 2);
    slh.forsPkFromSig(pkf2[0..p.n], g_fors_sig[0 .. p.k * (p.a + 1) * p.n], md[0..md_len], pk_seed[0..p.n], adrs[0..], p);
    ck(eqBytes(pkf2[0..p.n], forest[0..p.n]), "fors digest-independent key");

}

fn xmssSetup(adrs: []u8, layer: u32, tree: u64) void {
    slh.adrsZero(adrs);
    slh.adrsSetLayer(adrs, layer);
    slh.adrsSetTree(adrs, tree);
}

fn checkXmss(p: slh.SlhParams, tag: u8) void {
    var sk_seed: [slh.MAX_N]u8 = undefined;
    var pk_seed: [slh.MAX_N]u8 = undefined;
    setupSeeds(p, &sk_seed, &pk_seed, tag);

    var adrs: slh.Adrs = undefined;
    xmssSetup(adrs[0..], 0, 0x00A1B2C3D4);

    var root: [slh.MAX_N]u8 = undefined;
    slh.xmssNode(root[0..p.n], sk_seed[0..p.n], 0, @intCast(u32, p.hm), pk_seed[0..p.n], adrs[0..], p);

    var msg: [slh.MAX_N]u8 = undefined;
    fillBytes(msg[0..p.n], tag + 23);
    var sig_len: usize = (p.len + p.hm) * p.n;

    xmssSetup(adrs[0..], 0, 0x00A1B2C3D4);
    slh.xmssSign(g_sig[0..sig_len], msg[0..p.n], sk_seed[0..p.n], 0, pk_seed[0..p.n], adrs[0..], p);

    var pkx: [slh.MAX_N]u8 = undefined;
    xmssSetup(adrs[0..], 0, 0x00A1B2C3D4);
    slh.xmssPkFromSig(pkx[0..p.n], 0, g_sig[0..sig_len], msg[0..p.n], pk_seed[0..p.n], adrs[0..], p);
    ck(eqBytes(pkx[0..p.n], root[0..p.n]), "xmss sign/recover vs root");
}

fn checkHt(p: slh.SlhParams, tag: u8) void {
    var sk_seed: [slh.MAX_N]u8 = undefined;
    var pk_seed: [slh.MAX_N]u8 = undefined;
    setupSeeds(p, &sk_seed, &pk_seed, tag);

    var msg: [slh.MAX_N]u8 = undefined;
    fillBytes(msg[0..p.n], tag + 29);

    var tree_id: u64 = 0x0000000000012345;
    var leaf_id: u32 = 1;
    var sig_len: usize = (p.h + p.d * p.len) * p.n;

    slh.htSign(g_sig[0..sig_len], msg[0..p.n], sk_seed[0..p.n], pk_seed[0..p.n], tree_id, leaf_id, p);

    var root: [slh.MAX_N]u8 = undefined;
    slh.htCompute(msg[0..p.n], g_sig[0..sig_len], pk_seed[0..p.n], tree_id, leaf_id, p, root[0..p.n]);
    ck(slh.htVerify(msg[0..p.n], g_sig[0..sig_len], pk_seed[0..p.n], tree_id, leaf_id, root[0..p.n], p), "ht verify");

    var bad: [slh.MAX_N]u8 = undefined;
    copyN(bad[0..p.n], root[0..p.n]);
    bad[0] = bad[0] ^ 1;
    ck(!slh.htVerify(msg[0..p.n], g_sig[0..sig_len], pk_seed[0..p.n], tree_id, leaf_id, bad[0..p.n], p), "ht wrong root");

    ck(!slh.htVerify(msg[0..p.n], g_sig[0..sig_len], pk_seed[0..p.n], tree_id, leaf_id ^ 1, root[0..p.n], p), "ht wrong leaf");

    msg[0] = msg[0] ^ 0xFF;
    ck(!slh.htVerify(msg[0..p.n], g_sig[0..sig_len], pk_seed[0..p.n], tree_id, leaf_id, root[0..p.n], p), "ht wrong message");
}

pub fn main() void {
    checkParams();

    checkWots(slh.slh_sha2_128s, 1);
    checkWots(slh.slh_sha2_192f, 2);
    checkWots(slh.slh_sha2_256f, 3);
    checkWots(slh.slh_shake_128s, 4);
    checkWots(slh.slh_shake_192f, 5);
    checkWots(slh.slh_shake_256f, 6);

    checkChain(slh.slh_sha2_128s, 1);
    checkChain(slh.slh_shake_256f, 2);

    checkFors(tiny_sha2, 1);
    checkFors(tiny_shake, 2);
    checkFors(slh.slh_sha2_128f, 3);

    checkXmss(tiny_sha2, 1);
    checkXmss(tiny_shake, 2);
    checkXmss(slh.slh_sha2_128f, 3);

    checkHt(tiny_sha2, 1);
    checkHt(tiny_shake, 2);

    if (g_fail == 0) {
        std.io.write("slhdsa core ok\n");
    } else {
        std.io.write("slhdsa core FAIL\n");
    }
}
