// std_slhdsa.zig — Z98 std lib: FIPS 205 SLH-DSA core primitives.
//
// Contract: alloc no | errors no | coroutine no. Pure (imports only the pure
// `std_shake` and SHA-2 `std_crypto`). Fixed-size arrays and caller-provided
// buffers only: no hidden heap. The largest internal working buffers are the
// WOTS+ chain value (67*32 bytes) and FORS roots (35*32 bytes); the caller owns
// the signature buffers (7,856-49,856 bytes).
//
// Scope (Task 7): the complete FIPS 205 Table 2 parameter table for both the
// SHA2 and SHAKE families at 128/192/256 and s/f, plus the WOTS+, FORS, XMSS
// and hypertree primitives. Task 8 adds the top-level `slhdsaVerify` entry
// point on top of these building blocks; digests/sampling and signing wrappers
// that need secret keys are out of scope here apart from the raw primitives.
//
// FIPS 205 details honoured here:
//   - 32-byte uncompressed ADRS for SHAKE, 22-byte compressed ADRSc for SHA2
//     (Section 11.2, Table 3).
//   - SHA2 PRF/F use SHA-256 with pk_seed || 0^(64-n); H/T use SHA-256 for
//     category 1 and SHA-512 with pk_seed || 0^(128-n) for categories 3/5.
//   - H_msg (SHA2) is MGF1-SHA256/SHA-512 over
//     R || PK.seed || SHA-x(R || PK.seed || PK.root || M), output m bytes.
//   - w = 16 for every set, so WOTS+ has len1 = 2n and len2 = 3 checksum
//     nibbles; the checksum is encoded most-significant nibble first.
//   - XMSS/hypertree leaf and tree indices follow FIPS 205 Algorithms 9-13.
//
// The default -fsafe build must not trap: every left shift is on a value whose
// discarded high bits are known zero, and every hash output slice is bounded by
// the fixed parameter maxima.

const shake = @import("std_shake.zig");
const crypto = @import("std_crypto.zig");

pub const MAX_N: usize = 32;
pub const MAX_H: usize = 68;
pub const MAX_D: usize = 22;
pub const MAX_HM: usize = 9;
pub const MAX_A: usize = 14;
pub const SLH_MAX_K: usize = 35;
pub const MAX_LEN: usize = 67;
pub const MAX_M: usize = 49;
pub const MAX_SIG: usize = 49856;

pub const ADRS_SIZE: usize = 32;
pub const ADRSC_SIZE: usize = 22;

pub const FAMILY_SHA2: u8 = 0;
pub const FAMILY_SHAKE: u8 = 1;

pub const ADRS_WOTS_HASH: u32 = 0;
pub const ADRS_WOTS_PK: u32 = 1;
pub const ADRS_TREE: u32 = 2;
pub const ADRS_FORS_TREE: u32 = 3;
pub const ADRS_FORS_ROOTS: u32 = 4;
pub const ADRS_WOTS_PRF: u32 = 5;
pub const ADRS_FORS_PRF: u32 = 6;

pub const Adrs = [32]u8;

pub const SlhParams = struct {
    family: u8,
    n: usize,
    h: usize,
    d: usize,
    hm: usize,
    a: usize,
    k: usize,
    m: usize,
    len: usize,
    pk_bytes: usize,
    sk_bytes: usize,
    sig_bytes: usize,
    category: u8,
};

pub const ParamEntry = struct {
    name: []const u8,
    params: SlhParams,
};

pub const slh_sha2_128s = SlhParams{
    .family = FAMILY_SHA2,
    .n = 16,
    .h = 63,
    .d = 7,
    .hm = 9,
    .a = 12,
    .k = 14,
    .m = 30,
    .len = 35,
    .pk_bytes = 32,
    .sk_bytes = 64,
    .sig_bytes = 7856,
    .category = 1,
};

pub const slh_sha2_128f = SlhParams{
    .family = FAMILY_SHA2,
    .n = 16,
    .h = 66,
    .d = 22,
    .hm = 3,
    .a = 6,
    .k = 33,
    .m = 34,
    .len = 35,
    .pk_bytes = 32,
    .sk_bytes = 64,
    .sig_bytes = 17088,
    .category = 1,
};

pub const slh_sha2_192s = SlhParams{
    .family = FAMILY_SHA2,
    .n = 24,
    .h = 63,
    .d = 7,
    .hm = 9,
    .a = 14,
    .k = 17,
    .m = 39,
    .len = 51,
    .pk_bytes = 48,
    .sk_bytes = 96,
    .sig_bytes = 16224,
    .category = 3,
};

pub const slh_sha2_192f = SlhParams{
    .family = FAMILY_SHA2,
    .n = 24,
    .h = 66,
    .d = 22,
    .hm = 3,
    .a = 8,
    .k = 33,
    .m = 42,
    .len = 51,
    .pk_bytes = 48,
    .sk_bytes = 96,
    .sig_bytes = 35664,
    .category = 3,
};

pub const slh_sha2_256s = SlhParams{
    .family = FAMILY_SHA2,
    .n = 32,
    .h = 64,
    .d = 8,
    .hm = 8,
    .a = 14,
    .k = 22,
    .m = 47,
    .len = 67,
    .pk_bytes = 64,
    .sk_bytes = 128,
    .sig_bytes = 29792,
    .category = 5,
};

pub const slh_sha2_256f = SlhParams{
    .family = FAMILY_SHA2,
    .n = 32,
    .h = 68,
    .d = 17,
    .hm = 4,
    .a = 9,
    .k = 35,
    .m = 49,
    .len = 67,
    .pk_bytes = 64,
    .sk_bytes = 128,
    .sig_bytes = 49856,
    .category = 5,
};

pub const slh_shake_128s = SlhParams{
    .family = FAMILY_SHAKE,
    .n = 16,
    .h = 63,
    .d = 7,
    .hm = 9,
    .a = 12,
    .k = 14,
    .m = 30,
    .len = 35,
    .pk_bytes = 32,
    .sk_bytes = 64,
    .sig_bytes = 7856,
    .category = 1,
};

pub const slh_shake_128f = SlhParams{
    .family = FAMILY_SHAKE,
    .n = 16,
    .h = 66,
    .d = 22,
    .hm = 3,
    .a = 6,
    .k = 33,
    .m = 34,
    .len = 35,
    .pk_bytes = 32,
    .sk_bytes = 64,
    .sig_bytes = 17088,
    .category = 1,
};

pub const slh_shake_192s = SlhParams{
    .family = FAMILY_SHAKE,
    .n = 24,
    .h = 63,
    .d = 7,
    .hm = 9,
    .a = 14,
    .k = 17,
    .m = 39,
    .len = 51,
    .pk_bytes = 48,
    .sk_bytes = 96,
    .sig_bytes = 16224,
    .category = 3,
};

pub const slh_shake_192f = SlhParams{
    .family = FAMILY_SHAKE,
    .n = 24,
    .h = 66,
    .d = 22,
    .hm = 3,
    .a = 8,
    .k = 33,
    .m = 42,
    .len = 51,
    .pk_bytes = 48,
    .sk_bytes = 96,
    .sig_bytes = 35664,
    .category = 3,
};

pub const slh_shake_256s = SlhParams{
    .family = FAMILY_SHAKE,
    .n = 32,
    .h = 64,
    .d = 8,
    .hm = 8,
    .a = 14,
    .k = 22,
    .m = 47,
    .len = 67,
    .pk_bytes = 64,
    .sk_bytes = 128,
    .sig_bytes = 29792,
    .category = 5,
};

pub const slh_shake_256f = SlhParams{
    .family = FAMILY_SHAKE,
    .n = 32,
    .h = 68,
    .d = 17,
    .hm = 4,
    .a = 9,
    .k = 35,
    .m = 49,
    .len = 67,
    .pk_bytes = 64,
    .sk_bytes = 128,
    .sig_bytes = 49856,
    .category = 5,
};

pub const all_sets: [12]ParamEntry = [_]ParamEntry{
    .{ .name = "SLH-DSA-SHA2-128s", .params = slh_sha2_128s },
    .{ .name = "SLH-DSA-SHA2-128f", .params = slh_sha2_128f },
    .{ .name = "SLH-DSA-SHA2-192s", .params = slh_sha2_192s },
    .{ .name = "SLH-DSA-SHA2-192f", .params = slh_sha2_192f },
    .{ .name = "SLH-DSA-SHA2-256s", .params = slh_sha2_256s },
    .{ .name = "SLH-DSA-SHA2-256f", .params = slh_sha2_256f },
    .{ .name = "SLH-DSA-SHAKE-128s", .params = slh_shake_128s },
    .{ .name = "SLH-DSA-SHAKE-128f", .params = slh_shake_128f },
    .{ .name = "SLH-DSA-SHAKE-192s", .params = slh_shake_192s },
    .{ .name = "SLH-DSA-SHAKE-192f", .params = slh_shake_192f },
    .{ .name = "SLH-DSA-SHAKE-256s", .params = slh_shake_256s },
    .{ .name = "SLH-DSA-SHAKE-256f", .params = slh_shake_256f },
};

fn slhParamsEql(a: SlhParams, b: SlhParams) bool {
    return a.family == b.family and a.n == b.n and a.h == b.h and
        a.d == b.d and a.hm == b.hm and a.a == b.a and a.k == b.k and
        a.m == b.m and a.len == b.len and a.pk_bytes == b.pk_bytes and
        a.sk_bytes == b.sk_bytes and a.sig_bytes == b.sig_bytes and
        a.category == b.category;
}

// Exact known-set check: only the twelve FIPS 205 parameter sets are accepted.
pub fn isKnownSlhParams(p: SlhParams) bool {
    var i: usize = 0;
    while (i < all_sets.len) : (i += 1) {
        if (slhParamsEql(p, all_sets[i].params)) return true;
    }
    return false;
}

fn zeroBytes(buf: []u8) void {
    var i: usize = 0;
    while (i < buf.len) : (i += 1) buf[i] = 0;
}

fn copyBytes(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < dst.len) : (i += 1) dst[i] = src[i];
}

pub fn adrsZero(a: []u8) void {
    var s = a;
    zeroBytes(s);
}

pub fn adrsCopy(dst: []u8, src: []const u8) void {
    var d = dst;
    var s = src;
    copyBytes(d, s);
}

fn storeU32BE(s: []u8, off: usize, v: u32) void {
    s[off] = @intCast(u8, (v >> 24) & 0xFF);
    s[off + 1] = @intCast(u8, (v >> 16) & 0xFF);
    s[off + 2] = @intCast(u8, (v >> 8) & 0xFF);
    s[off + 3] = @intCast(u8, v & 0xFF);
}

pub fn adrsSetLayer(a: []u8, layer: u32) void {
    var s = a;
    storeU32BE(s, 0, layer);
}

// Uncompressed tree address is 12 bytes at offset 4; the used value is a 64-bit
// index stored big-endian in the low 8 bytes (offset 8), high 4 bytes zero.
pub fn adrsSetTree(a: []u8, tree: u64) void {
    var s = a;
    s[4] = 0;
    s[5] = 0;
    s[6] = 0;
    s[7] = 0;
    s[8] = @intCast(u8, (tree >> 56) & 0xFF);
    s[9] = @intCast(u8, (tree >> 48) & 0xFF);
    s[10] = @intCast(u8, (tree >> 40) & 0xFF);
    s[11] = @intCast(u8, (tree >> 32) & 0xFF);
    s[12] = @intCast(u8, (tree >> 24) & 0xFF);
    s[13] = @intCast(u8, (tree >> 16) & 0xFF);
    s[14] = @intCast(u8, (tree >> 8) & 0xFF);
    s[15] = @intCast(u8, tree & 0xFF);
}

pub fn adrsSetTypeClear(a: []u8, typ: u32) void {
    var s = a;
    storeU32BE(s, 16, typ);
    zeroBytes(s[20..ADRS_SIZE]);
}

pub fn adrsSetKeypair(a: []u8, kp: u32) void {
    var s = a;
    storeU32BE(s, 20, kp);
}

pub fn adrsSetChain(a: []u8, chain: u32) void {
    var s = a;
    storeU32BE(s, 24, chain);
}

pub fn adrsSetTreeHeight(a: []u8, height: u32) void {
    var s = a;
    storeU32BE(s, 24, height);
}

pub fn adrsSetHash(a: []u8, hash: u32) void {
    var s = a;
    storeU32BE(s, 28, hash);
}

pub fn adrsSetTreeIndex(a: []u8, index: u32) void {
    var s = a;
    storeU32BE(s, 28, index);
}

pub fn adrsCopyKeypair(dst: []u8, src: []const u8) void {
    var d = dst;
    var s = src;
    d[20] = s[20];
    d[21] = s[21];
    d[22] = s[22];
    d[23] = s[23];
}

// FIPS 205 Table 3: compressed address for the SHA2 family.
fn adrsCompressed(a: []const u8, out: *[ADRSC_SIZE]u8) void {
    var s = a;
    var o = out[0..ADRSC_SIZE];
    o[0] = s[3];
    o[1] = s[8];
    o[2] = s[9];
    o[3] = s[10];
    o[4] = s[11];
    o[5] = s[12];
    o[6] = s[13];
    o[7] = s[14];
    o[8] = s[15];
    o[9] = s[19];
    o[10] = s[20];
    o[11] = s[21];
    o[12] = s[22];
    o[13] = s[23];
    o[14] = s[24];
    o[15] = s[25];
    o[16] = s[26];
    o[17] = s[27];
    o[18] = s[28];
    o[19] = s[29];
    o[20] = s[30];
    o[21] = s[31];
}

// PRF(PK.seed, SK.seed, ADRS) — FIPS 205 Section 11.
pub fn prfHash(p: SlhParams, pk_seed: []const u8, sk_seed: []const u8, adrs: []const u8, out: []u8) void {
    if (p.family == FAMILY_SHAKE) {
        var s = shake.shake256Init();
        shake.shake256Update(&s, pk_seed[0..p.n]);
        shake.shake256Update(&s, adrs[0..ADRS_SIZE]);
        shake.shake256Update(&s, sk_seed[0..p.n]);
        shake.shake256Final(&s, out[0..p.n]);
        return;
    }

    var z: [128]u8 = undefined;
    zeroBytes(z[0..]);
    var ac: [ADRSC_SIZE]u8 = undefined;
    adrsCompressed(adrs, &ac);
    var h = crypto.sha256Init();
    crypto.sha256Update(&h, pk_seed[0..p.n]);
    crypto.sha256Update(&h, z[0 .. 64 - p.n]);
    crypto.sha256Update(&h, ac[0..ADRSC_SIZE]);
    crypto.sha256Update(&h, sk_seed[0..p.n]);
    var d: [32]u8 = undefined;
    crypto.sha256Final(&h, &d);
    copyBytes(out[0..p.n], d[0..p.n]);
}

// F(PK.seed, ADRS, M1) — always SHA-256 for the SHA2 family.
pub fn fHash(p: SlhParams, pk_seed: []const u8, adrs: []const u8, m1: []const u8, out: []u8) void {
    if (p.family == FAMILY_SHAKE) {
        var s = shake.shake256Init();
        shake.shake256Update(&s, pk_seed[0..p.n]);
        shake.shake256Update(&s, adrs[0..ADRS_SIZE]);
        shake.shake256Update(&s, m1);
        shake.shake256Final(&s, out[0..p.n]);
        return;
    }

    var z: [128]u8 = undefined;
    zeroBytes(z[0..]);
    var ac: [ADRSC_SIZE]u8 = undefined;
    adrsCompressed(adrs, &ac);
    var h = crypto.sha256Init();
    crypto.sha256Update(&h, pk_seed[0..p.n]);
    crypto.sha256Update(&h, z[0 .. 64 - p.n]);
    crypto.sha256Update(&h, ac[0..ADRSC_SIZE]);
    crypto.sha256Update(&h, m1);
    var d: [32]u8 = undefined;
    crypto.sha256Final(&h, &d);
    copyBytes(out[0..p.n], d[0..p.n]);
}

// H(PK.seed, ADRS, M1, M2) — category 1 uses SHA-256, categories 3/5 SHA-512.
pub fn hHash(p: SlhParams, pk_seed: []const u8, adrs: []const u8, m1: []const u8, m2: []const u8, out: []u8) void {
    if (p.family == FAMILY_SHAKE) {
        var s = shake.shake256Init();
        shake.shake256Update(&s, pk_seed[0..p.n]);
        shake.shake256Update(&s, adrs[0..ADRS_SIZE]);
        shake.shake256Update(&s, m1);
        shake.shake256Update(&s, m2);
        shake.shake256Final(&s, out[0..p.n]);
        return;
    }

    var z: [128]u8 = undefined;
    zeroBytes(z[0..]);
    var ac: [ADRSC_SIZE]u8 = undefined;
    adrsCompressed(adrs, &ac);
    if (p.category == 1) {
        var h = crypto.sha256Init();
        crypto.sha256Update(&h, pk_seed[0..p.n]);
        crypto.sha256Update(&h, z[0 .. 64 - p.n]);
        crypto.sha256Update(&h, ac[0..ADRSC_SIZE]);
        crypto.sha256Update(&h, m1);
        crypto.sha256Update(&h, m2);
        var d: [32]u8 = undefined;
        crypto.sha256Final(&h, &d);
        copyBytes(out[0..p.n], d[0..p.n]);
    } else {
        var h = crypto.sha512Init();
        crypto.sha512Update(&h, pk_seed[0..p.n]);
        crypto.sha512Update(&h, z[0 .. 128 - p.n]);
        crypto.sha512Update(&h, ac[0..ADRSC_SIZE]);
        crypto.sha512Update(&h, m1);
        crypto.sha512Update(&h, m2);
        var d: [64]u8 = undefined;
        crypto.sha512Final(&h, &d);
        copyBytes(out[0..p.n], d[0..p.n]);
    }
}

// T(PK.seed, ADRS, M) — category 1 SHA-256, categories 3/5 SHA-512.
pub fn tHash(p: SlhParams, pk_seed: []const u8, adrs: []const u8, ml: []const u8, out: []u8) void {
    if (p.family == FAMILY_SHAKE) {
        var s = shake.shake256Init();
        shake.shake256Update(&s, pk_seed[0..p.n]);
        shake.shake256Update(&s, adrs[0..ADRS_SIZE]);
        shake.shake256Update(&s, ml);
        shake.shake256Final(&s, out[0..p.n]);
        return;
    }

    var z: [128]u8 = undefined;
    zeroBytes(z[0..]);
    var ac: [ADRSC_SIZE]u8 = undefined;
    adrsCompressed(adrs, &ac);
    if (p.category == 1) {
        var h = crypto.sha256Init();
        crypto.sha256Update(&h, pk_seed[0..p.n]);
        crypto.sha256Update(&h, z[0 .. 64 - p.n]);
        crypto.sha256Update(&h, ac[0..ADRSC_SIZE]);
        crypto.sha256Update(&h, ml);
        var d: [32]u8 = undefined;
        crypto.sha256Final(&h, &d);
        copyBytes(out[0..p.n], d[0..p.n]);
    } else {
        var h = crypto.sha512Init();
        crypto.sha512Update(&h, pk_seed[0..p.n]);
        crypto.sha512Update(&h, z[0 .. 128 - p.n]);
        crypto.sha512Update(&h, ac[0..ADRSC_SIZE]);
        crypto.sha512Update(&h, ml);
        var d: [64]u8 = undefined;
        crypto.sha512Final(&h, &d);
        copyBytes(out[0..p.n], d[0..p.n]);
    }
}

fn mgf1(out: []u8, seed: []const u8, use_sha512: bool) void {
    var counter: u32 = 0;
    var off: usize = 0;
    while (off < out.len) {
        var cb: [4]u8 = undefined;
        cb[0] = @intCast(u8, (counter >> 24) & 0xFF);
        cb[1] = @intCast(u8, (counter >> 16) & 0xFF);
        cb[2] = @intCast(u8, (counter >> 8) & 0xFF);
        cb[3] = @intCast(u8, counter & 0xFF);
        var take: usize = out.len - off;
        if (use_sha512) {
            var h = crypto.sha512Init();
            crypto.sha512Update(&h, seed);
            crypto.sha512Update(&h, cb[0..]);
            var d: [64]u8 = undefined;
            crypto.sha512Final(&h, &d);
            if (take > 64) take = 64;
            copyBytes(out[off .. off + take], d[0..take]);
        } else {
            var h = crypto.sha256Init();
            crypto.sha256Update(&h, seed);
            crypto.sha256Update(&h, cb[0..]);
            var d: [32]u8 = undefined;
            crypto.sha256Final(&h, &d);
            if (take > 32) take = 32;
            copyBytes(out[off .. off + take], d[0..take]);
        }
        off += take;
        counter += 1;
    }
}

// H_msg core: hashes r || PK.seed || PK.root || M' where M' is either the raw
// message (encoded=false) or the FIPS 205 pure encoding
// 0x00 || |ctx| || ctx || msg (encoded=true). Output is exactly m bytes.
fn hMsgCore(p: SlhParams, r: []const u8, pk_seed: []const u8, pk_root: []const u8, ctx: []const u8, encoded: bool, msg: []const u8, out: []u8) void {
    if (p.family == FAMILY_SHAKE) {
        var s = shake.shake256Init();
        shake.shake256Update(&s, r[0..p.n]);
        shake.shake256Update(&s, pk_seed[0..p.n]);
        shake.shake256Update(&s, pk_root[0..p.n]);
        if (encoded) {
            var dom: [2]u8 = undefined;
            dom[0] = 0;
            dom[1] = @intCast(u8, ctx.len);
            shake.shake256Update(&s, dom[0..]);
            shake.shake256Update(&s, ctx);
        }
        shake.shake256Update(&s, msg);
        shake.shake256Final(&s, out[0..p.m]);
        return;
    }

    var seed: [2 * MAX_N + 64]u8 = undefined;
    var se: []u8 = seed[0..];
    copyBytes(se[0..p.n], r[0..p.n]);
    copyBytes(se[p.n .. 2 * p.n], pk_seed[0..p.n]);
    var dom: [2]u8 = undefined;
    dom[0] = 0;
    dom[1] = @intCast(u8, ctx.len);
    if (p.category == 1) {
        var h = crypto.sha256Init();
        crypto.sha256Update(&h, r[0..p.n]);
        crypto.sha256Update(&h, pk_seed[0..p.n]);
        crypto.sha256Update(&h, pk_root[0..p.n]);
        if (encoded) {
            crypto.sha256Update(&h, dom[0..]);
            crypto.sha256Update(&h, ctx);
        }
        crypto.sha256Update(&h, msg);
        var d: [32]u8 = undefined;
        crypto.sha256Final(&h, &d);
        copyBytes(se[2 * p.n .. 2 * p.n + 32], d[0..32]);
        mgf1(out[0..p.m], se[0 .. 2 * p.n + 32], false);
    } else {
        var h = crypto.sha512Init();
        crypto.sha512Update(&h, r[0..p.n]);
        crypto.sha512Update(&h, pk_seed[0..p.n]);
        crypto.sha512Update(&h, pk_root[0..p.n]);
        if (encoded) {
            crypto.sha512Update(&h, dom[0..]);
            crypto.sha512Update(&h, ctx);
        }
        crypto.sha512Update(&h, msg);
        var d: [64]u8 = undefined;
        crypto.sha512Final(&h, &d);
        copyBytes(se[2 * p.n .. 2 * p.n + 64], d[0..64]);
        mgf1(out[0..p.m], se[0 .. 2 * p.n + 64], true);
    }
}

// H_msg(R, PK.seed, PK.root, M) — hashes the caller's message bytes directly.
pub fn hMsg(p: SlhParams, r: []const u8, pk_seed: []const u8, pk_root: []const u8, msg: []const u8, out: []u8) void {
    hMsgCore(p, r, pk_seed, pk_root, "", false, msg, out);
}

// WOTS+ chain (FIPS 205 Algorithm 5): apply F `steps` times starting at
// hash address `start`. The caller's ADRS must already be WOTS_HASH with the
// layer/tree/keypair fields set; this routine only moves the hash address.
pub fn wotsChain(out: []u8, inp: []const u8, start: u32, steps: u32, p: SlhParams, pk_seed: []const u8, adrs: []u8) void {
    var cur: [MAX_N]u8 = undefined;
    var next: [MAX_N]u8 = undefined;
    copyBytes(cur[0..p.n], inp[0..p.n]);
    var j: u32 = start;
    var s: u32 = 0;
    while (s < steps) : (s += 1) {
        adrsSetHash(adrs, j);
        fHash(p, pk_seed, adrs, cur[0..p.n], next[0..p.n]);
        copyBytes(cur[0..p.n], next[0..p.n]);
        j += 1;
    }
    copyBytes(out[0..p.n], cur[0..p.n]);
}

fn wotsNibbles(out: []u8, msg: []const u8, p: SlhParams) void {
    var i: usize = 0;
    while (i < p.n) : (i += 1) {
        out[2 * i] = @intCast(u8, (msg[i] >> 4) & 0xF);
        out[2 * i + 1] = @intCast(u8, msg[i] & 0xF);
    }
    var sum: u32 = 0;
    i = 0;
    while (i < 2 * p.n) : (i += 1) sum += @intCast(u32, out[i]);
    var csum: u32 = @intCast(u32, 30 * p.n) - sum;
    out[2 * p.n] = @intCast(u8, (csum >> 8) & 0xF);
    out[2 * p.n + 1] = @intCast(u8, (csum >> 4) & 0xF);
    out[2 * p.n + 2] = @intCast(u8, csum & 0xF);
}

// WOTS+ public key generation (FIPS 205 Algorithm 6).
pub fn wotsPkGen(out: []u8, sk_seed: []const u8, pk_seed: []const u8, adrs: []u8, p: SlhParams) void {
    var pks: [MAX_LEN * MAX_N]u8 = undefined;
    var prf_adrs: Adrs = undefined;
    adrsCopy(prf_adrs[0..], adrs);
    adrsSetTypeClear(prf_adrs[0..], ADRS_WOTS_PRF);
    adrsCopyKeypair(prf_adrs[0..], adrs);

    var sk: [MAX_N]u8 = undefined;
    var i: usize = 0;
    while (i < p.len) : (i += 1) {
        var idx: u32 = @intCast(u32, i);
        adrsSetChain(prf_adrs[0..], idx);
        prfHash(p, pk_seed, sk_seed, prf_adrs[0..], sk[0..p.n]);
        adrsSetChain(adrs, idx);
        wotsChain(pks[i * p.n .. i * p.n + p.n], sk[0..p.n], 0, 15, p, pk_seed, adrs);
    }

    var pk_adrs: Adrs = undefined;
    adrsCopy(pk_adrs[0..], adrs);
    adrsSetTypeClear(pk_adrs[0..], ADRS_WOTS_PK);
    adrsCopyKeypair(pk_adrs[0..], adrs);
    tHash(p, pk_seed, pk_adrs[0..], pks[0 .. p.len * p.n], out[0..p.n]);
}

// WOTS+ signature generation (FIPS 205 Algorithm 7).
pub fn wotsSign(out: []u8, msg: []const u8, sk_seed: []const u8, pk_seed: []const u8, adrs: []u8, p: SlhParams) void {
    var nib: [MAX_LEN]u8 = undefined;
    wotsNibbles(nib[0..p.len], msg, p);

    var prf_adrs: Adrs = undefined;
    adrsCopy(prf_adrs[0..], adrs);
    adrsSetTypeClear(prf_adrs[0..], ADRS_WOTS_PRF);
    adrsCopyKeypair(prf_adrs[0..], adrs);

    var sk: [MAX_N]u8 = undefined;
    var i: usize = 0;
    while (i < p.len) : (i += 1) {
        var idx: u32 = @intCast(u32, i);
        adrsSetChain(prf_adrs[0..], idx);
        prfHash(p, pk_seed, sk_seed, prf_adrs[0..], sk[0..p.n]);
        adrsSetChain(adrs, idx);
        wotsChain(out[i * p.n .. i * p.n + p.n], sk[0..p.n], 0, @intCast(u32, nib[i]), p, pk_seed, adrs);
    }
}

// WOTS+ public key from signature (FIPS 205 Algorithm 8).
pub fn wotsPkFromSig(out: []u8, sig: []const u8, msg: []const u8, pk_seed: []const u8, adrs: []u8, p: SlhParams) void {
    var nib: [MAX_LEN]u8 = undefined;
    wotsNibbles(nib[0..p.len], msg, p);

    var pks: [MAX_LEN * MAX_N]u8 = undefined;
    var i: usize = 0;
    while (i < p.len) : (i += 1) {
        var idx: u32 = @intCast(u32, i);
        adrsSetChain(adrs, idx);
        var st: u32 = 15 - @intCast(u32, nib[i]);
        wotsChain(pks[i * p.n .. i * p.n + p.n], sig[i * p.n .. i * p.n + p.n], @intCast(u32, nib[i]), st, p, pk_seed, adrs);
    }

    var pk_adrs: Adrs = undefined;
    adrsCopy(pk_adrs[0..], adrs);
    adrsSetTypeClear(pk_adrs[0..], ADRS_WOTS_PK);
    adrsCopyKeypair(pk_adrs[0..], adrs);
    tHash(p, pk_seed, pk_adrs[0..], pks[0 .. p.len * p.n], out[0..p.n]);
}

// FORS secret value (FIPS 205 Algorithm 14).
pub fn forsSkGen(out: []u8, sk_seed: []const u8, pk_seed: []const u8, adrs: []u8, id: u32, p: SlhParams) void {
    var sk_adrs: Adrs = undefined;
    adrsCopy(sk_adrs[0..], adrs);
    adrsSetTypeClear(sk_adrs[0..], ADRS_FORS_PRF);
    adrsCopyKeypair(sk_adrs[0..], adrs);
    adrsSetTreeIndex(sk_adrs[0..], id);
    prfHash(p, pk_seed, sk_seed, sk_adrs[0..], out[0..p.n]);
}

// FORS Merkle node (FIPS 205 Algorithm 18).
pub fn forsNode(out: []u8, sk_seed: []const u8, pk_seed: []const u8, adrs: []u8, node_id: u32, height: u32, p: SlhParams) void {
    if (height == 0) {
        var sk: [MAX_N]u8 = undefined;
        forsSkGen(sk[0..p.n], sk_seed, pk_seed, adrs, node_id, p);
        adrsSetTreeHeight(adrs, 0);
        adrsSetTreeIndex(adrs, node_id);
        fHash(p, pk_seed, adrs, sk[0..p.n], out[0..p.n]);
        return;
    }
    var lnode: [MAX_N]u8 = undefined;
    var rnode: [MAX_N]u8 = undefined;
    forsNode(lnode[0..p.n], sk_seed, pk_seed, adrs, 2 * node_id, height - 1, p);
    forsNode(rnode[0..p.n], sk_seed, pk_seed, adrs, 2 * node_id + 1, height - 1, p);
    adrsSetTreeHeight(adrs, height);
    adrsSetTreeIndex(adrs, node_id);
    hHash(p, pk_seed, adrs, lnode[0..p.n], rnode[0..p.n], out[0..p.n]);
}

fn base2b(input: []const u8, b: u32, out: []u32) void {
    var acc: u32 = 0;
    var nbits: u32 = 0;
    var pos: usize = 0;
    var mask: u32 = (@intCast(u32, 1) << b) - 1;
    var i: usize = 0;
    while (i < out.len) : (i += 1) {
        while (nbits < b) {
            acc = (acc << 8) | @intCast(u32, input[pos]);
            pos += 1;
            nbits += 8;
        }
        nbits -= b;
        out[i] = (acc >> nbits) & mask;
        if (nbits == 0) {
            acc = 0;
        } else {
            acc = acc & ((@intCast(u32, 1) << nbits) - 1);
        }
    }
}

// FORS signature generation (FIPS 205 Algorithm 16).
pub fn forsSign(out: []u8, md: []const u8, sk_seed: []const u8, pk_seed: []const u8, adrs: []u8, p: SlhParams) void {
    var ids: [SLH_MAX_K]u32 = undefined;
    base2b(md, @intCast(u32, p.a), ids[0..p.k]);

    var two_a: u32 = @intCast(u32, 1) << @intCast(u32, p.a);
    var tree_off: u32 = 0;
    var t: usize = 0;
    while (t < p.k) : (t += 1) {
        var node_id: u32 = ids[t];
        var off: u32 = tree_off;
        var sigoff: usize = t * (p.a + 1) * p.n;
        forsSkGen(out[sigoff .. sigoff + p.n], sk_seed, pk_seed, adrs, node_id + off, p);
        sigoff += p.n;
        var layer: u32 = 0;
        while (layer < @intCast(u32, p.a)) : (layer += 1) {
            var s: u32 = node_id ^ 1;
            forsNode(out[sigoff .. sigoff + p.n], sk_seed, pk_seed, adrs, s + off, layer, p);
            node_id = node_id >> 1;
            off = off >> 1;
            sigoff += p.n;
        }
        tree_off += two_a;
    }
}

// FORS public key from signature (FIPS 205 Algorithm 17).
pub fn forsPkFromSig(out: []u8, sig: []const u8, md: []const u8, pk_seed: []const u8, adrs: []u8, p: SlhParams) void {
    var ids: [SLH_MAX_K]u32 = undefined;
    base2b(md, @intCast(u32, p.a), ids[0..p.k]);

    var roots: [SLH_MAX_K * MAX_N]u8 = undefined;
    var two_a: u32 = @intCast(u32, 1) << @intCast(u32, p.a);
    var aoff: u32 = 0;
    var sigoff: usize = 0;

    var i: usize = 0;
    while (i < p.k) : (i += 1) {
        var id: u32 = ids[i];
        var node_id: u32 = id + aoff;

        adrsSetTreeHeight(adrs, 0);
        adrsSetTreeIndex(adrs, node_id);

        var cur: [MAX_N]u8 = undefined;
        var nxt: [MAX_N]u8 = undefined;
        fHash(p, pk_seed, adrs, sig[sigoff .. sigoff + p.n], cur[0..p.n]);
        sigoff += p.n;

        var j: u32 = 0;
        while (j < @intCast(u32, p.a)) : (j += 1) {
            var auth = sig[sigoff .. sigoff + p.n];
            sigoff += p.n;
            adrsSetTreeHeight(adrs, j + 1);
            if ((id & 1) == 0) {
                node_id = node_id >> 1;
                adrsSetTreeIndex(adrs, node_id);
                hHash(p, pk_seed, adrs, cur[0..p.n], auth, nxt[0..p.n]);
            } else {
                node_id = (node_id - 1) >> 1;
                adrsSetTreeIndex(adrs, node_id);
                hHash(p, pk_seed, adrs, auth, cur[0..p.n], nxt[0..p.n]);
            }
            copyBytes(cur[0..p.n], nxt[0..p.n]);
            id = id >> 1;
        }
        copyBytes(roots[i * p.n .. i * p.n + p.n], cur[0..p.n]);
        aoff += two_a;
    }

    var pk_adrs: Adrs = undefined;
    adrsCopy(pk_adrs[0..], adrs);
    adrsSetTypeClear(pk_adrs[0..], ADRS_FORS_ROOTS);
    adrsCopyKeypair(pk_adrs[0..], adrs);
    tHash(p, pk_seed, pk_adrs[0..], roots[0 .. p.k * p.n], out[0..p.n]);
}

// XMSS tree node (FIPS 205 Algorithm 9).
pub fn xmssNode(out: []u8, sk_seed: []const u8, node_id: u32, height: u32, pk_seed: []const u8, adrs: []u8, p: SlhParams) void {
    if (height == 0) {
        adrsSetTypeClear(adrs, ADRS_WOTS_HASH);
        adrsSetKeypair(adrs, node_id);
        wotsPkGen(out, sk_seed, pk_seed, adrs, p);
        return;
    }
    var lnode: [MAX_N]u8 = undefined;
    var rnode: [MAX_N]u8 = undefined;
    xmssNode(lnode[0..p.n], sk_seed, 2 * node_id, height - 1, pk_seed, adrs, p);
    xmssNode(rnode[0..p.n], sk_seed, 2 * node_id + 1, height - 1, pk_seed, adrs, p);
    adrsSetTypeClear(adrs, ADRS_TREE);
    adrsSetTreeHeight(adrs, height);
    adrsSetTreeIndex(adrs, node_id);
    hHash(p, pk_seed, adrs, lnode[0..p.n], rnode[0..p.n], out[0..p.n]);
}

// XMSS signature (FIPS 205 Algorithm 10): WOTS+ signature then auth path.
pub fn xmssSign(out: []u8, msg: []const u8, sk_seed: []const u8, node_id: u32, pk_seed: []const u8, adrs: []u8, p: SlhParams) void {
    var saved: Adrs = undefined;
    adrsCopy(saved[0..], adrs);
    adrsSetTypeClear(adrs, ADRS_WOTS_HASH);
    adrsSetKeypair(adrs, node_id);
    wotsSign(out[0 .. p.len * p.n], msg, sk_seed, pk_seed, adrs, p);
    adrsCopy(adrs, saved[0..]);

    var id: u32 = node_id;
    var off: usize = p.len * p.n;
    var h: u32 = 0;
    while (h < @intCast(u32, p.hm)) : (h += 1) {
        xmssNode(out[off .. off + p.n], sk_seed, id ^ 1, h, pk_seed, adrs, p);
        id = id >> 1;
        off += p.n;
    }
}

// XMSS public key from signature (FIPS 205 Algorithm 11).
pub fn xmssPkFromSig(out: []u8, node_id: u32, sig: []const u8, msg: []const u8, pk_seed: []const u8, adrs: []u8, p: SlhParams) void {
    adrsSetTypeClear(adrs, ADRS_WOTS_HASH);
    adrsSetKeypair(adrs, node_id);

    var cur: [MAX_N]u8 = undefined;
    var nxt: [MAX_N]u8 = undefined;
    wotsPkFromSig(cur[0..p.n], sig[0 .. p.len * p.n], msg, pk_seed, adrs, p);

    adrsSetTypeClear(adrs, ADRS_TREE);
    var id: u32 = node_id;
    var off: usize = p.len * p.n;
    var k: u32 = 0;
    while (k < @intCast(u32, p.hm)) : (k += 1) {
        var auth = sig[off .. off + p.n];
        off += p.n;
        adrsSetTreeHeight(adrs, k + 1);
        if ((id & 1) == 0) {
            id = id >> 1;
            adrsSetTreeIndex(adrs, id);
            hHash(p, pk_seed, adrs, cur[0..p.n], auth, nxt[0..p.n]);
        } else {
            id = (id - 1) >> 1;
            adrsSetTreeIndex(adrs, id);
            hHash(p, pk_seed, adrs, auth, cur[0..p.n], nxt[0..p.n]);
        }
        copyBytes(cur[0..p.n], nxt[0..p.n]);
    }
    copyBytes(out[0..p.n], cur[0..p.n]);
}

fn treeMask(p: SlhParams) u64 {
    var mask: u32 = (@intCast(u32, 1) << @intCast(u32, p.hm)) - 1;
    return @intCast(u64, mask);
}

// Hypertree signature (FIPS 205 Algorithm 12).
pub fn htSign(out: []u8, msg: []const u8, sk_seed: []const u8, pk_seed: []const u8, tree_id: u64, leaf_id: u32, p: SlhParams) void {
    var root: [MAX_N]u8 = undefined;
    copyBytes(root[0..p.n], msg[0..p.n]);

    var adrs: Adrs = undefined;
    adrsZero(adrs[0..]);

    var tid: u64 = tree_id;
    var lid: u32 = leaf_id;
    var xmss_len: usize = (p.len + p.hm) * p.n;
    var off: usize = 0;
    var layer: usize = 0;
    while (layer < p.d) : (layer += 1) {
        adrsSetLayer(adrs[0..], @intCast(u32, layer));
        adrsSetTree(adrs[0..], tid);
        var start: usize = off;
        xmssSign(out[start .. start + xmss_len], root[0..p.n], sk_seed, lid, pk_seed, adrs[0..], p);
        off += xmss_len;
        if (layer + 1 < p.d) {
            xmssPkFromSig(root[0..p.n], lid, out[start .. start + xmss_len], root[0..p.n], pk_seed, adrs[0..], p);
            lid = @intCast(u32, tid & treeMask(p));
            tid = tid >> @intCast(u64, p.hm);
        }
    }
}

// Compute the hypertree root from a signature (Algorithm 13 minus the compare).
pub fn htCompute(msg: []const u8, sig: []const u8, pk_seed: []const u8, tree_id: u64, leaf_id: u32, p: SlhParams, out: []u8) void {
    var node: [MAX_N]u8 = undefined;
    copyBytes(node[0..p.n], msg[0..p.n]);

    var adrs: Adrs = undefined;
    adrsZero(adrs[0..]);

    var tid: u64 = tree_id;
    var lid: u32 = leaf_id;
    var xmss_len: usize = (p.len + p.hm) * p.n;
    var off: usize = 0;
    var layer: usize = 0;
    while (layer < p.d) : (layer += 1) {
        adrsSetLayer(adrs[0..], @intCast(u32, layer));
        adrsSetTree(adrs[0..], tid);
        xmssPkFromSig(node[0..p.n], lid, sig[off .. off + xmss_len], node[0..p.n], pk_seed, adrs[0..], p);
        off += xmss_len;
        lid = @intCast(u32, tid & treeMask(p));
        tid = tid >> @intCast(u64, p.hm);
    }
    copyBytes(out[0..p.n], node[0..p.n]);
}

// Hypertree verification (FIPS 205 Algorithm 13).
pub fn htVerify(msg: []const u8, sig: []const u8, pk_seed: []const u8, tree_id: u64, leaf_id: u32, pk_root: []const u8, p: SlhParams) bool {
    var got: [MAX_N]u8 = undefined;
    htCompute(msg, sig, pk_seed, tree_id, leaf_id, p, got[0..p.n]);
    var diff: u8 = 0;
    var i: usize = 0;
    while (i < p.n) : (i += 1) diff = diff | (got[i] ^ pk_root[i]);
    return diff == 0;
}

pub const VerifyError = error{BadSignature};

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

// SLH-DSA verification with an explicit FIPS 205 context. The message is
// encoded as M' = 0x00 || |ctx| || ctx || msg (pure external), matching the
// NIST ACVP SLH-DSA sigVer "external pure" vectors. Deterministic and
// allocation-free; all parameter-set size checks happen before parsing.
pub fn slhdsaVerifyContext(p: SlhParams, pk: []const u8, msg: []const u8, ctx: []const u8, sig: []const u8) VerifyError!void {
    if (!isKnownSlhParams(p)) return error.BadSignature;
    if (p.n == 0 or p.n > MAX_N or p.m == 0 or p.m > MAX_M) return error.BadSignature;
    if (p.d == 0 or p.d > MAX_D or p.hm == 0 or p.hm > MAX_HM or p.h > MAX_H) return error.BadSignature;
    if (p.len == 0 or p.len > MAX_LEN or p.a == 0 or p.a > MAX_A or p.k == 0 or p.k > SLH_MAX_K) return error.BadSignature;
    if (pk.len != p.pk_bytes or sig.len != p.sig_bytes) return error.BadSignature;
    if (ctx.len > 255) return error.BadSignature;

    var digest: [MAX_M]u8 = undefined;
    var r = sig[0..p.n];
    var pk_seed = pk[0..p.n];
    var pk_root = pk[p.n .. 2 * p.n];
    hMsgCore(p, r, pk_seed, pk_root, ctx, true, msg, digest[0..p.m]);

    // Split H_msg output into the FORS digest, tree index and leaf index.
    // FIPS 205 sizes are byte-rounded: |md| = ceil(k*a/8),
    // |tree| = ceil((h-h')/8), |leaf| = ceil(h'/8).
    var md_len: usize = (p.k * p.a + 7) / 8;
    var tree_len: usize = (p.h - p.hm + 7) / 8;
    var leaf_len: usize = (p.hm + 7) / 8;
    if (md_len + tree_len + leaf_len > p.m) return error.BadSignature;
    var tree_id: u64 = readBe64(digest[md_len .. md_len + tree_len]) & lowMask(@intCast(u32, p.h - p.hm));
    var leaf_id: u32 = @intCast(u32, readBe64(digest[md_len + tree_len .. md_len + tree_len + leaf_len]) & lowMask(@intCast(u32, p.hm)));

    var fors_len: usize = p.k * (p.a + 1) * p.n;
    var ht_len: usize = (p.h + p.d * p.len) * p.n;
    if (p.n + fors_len + ht_len != p.sig_bytes) return error.BadSignature;

    // FORS ADRS preconditions: layer zero (already), tree address, type
    // FORS_TREE and keypair address set to the XMSS leaf.
    var adrs: Adrs = undefined;
    adrsZero(adrs[0..]);
    adrsSetTree(adrs[0..], tree_id);
    adrsSetTypeClear(adrs[0..], ADRS_FORS_TREE);
    adrsSetKeypair(adrs[0..], leaf_id);

    var pk_fors: [MAX_N]u8 = undefined;
    forsPkFromSig(pk_fors[0..p.n], sig[p.n .. p.n + fors_len], digest[0..md_len], pk_seed, adrs[0..], p);

    // The hypertree helper sets its own WOTS_HASH/TREE ADRS types per layer.
    if (!htVerify(pk_fors[0..p.n], sig[p.n + fors_len .. p.n + fors_len + ht_len], pk_seed, tree_id, leaf_id, pk_root, p)) {
        return error.BadSignature;
    }
}

// SLH-DSA verification with the empty context (TLS pure signatures).
pub fn slhdsaVerify(p: SlhParams, pk: []const u8, msg: []const u8, sig: []const u8) VerifyError!void {
    if (!isKnownSlhParams(p)) return error.BadSignature;
    return slhdsaVerifyContext(p, pk, msg, "", sig);
}
