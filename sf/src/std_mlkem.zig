// std_mlkem.zig — Z98 std lib: FIPS 203 ML-KEM (core + KEM).
//
// Contract: alloc no | errors only for invalid argument lengths/keys |
// coroutine no. Fixed arrays only: every polynomial is a caller-provided value
// or pointer. Task 2 owns the algebra primitives; Task 3 adds keygen/encaps/
// decaps, the FO transform, and the deterministic `d,z,m` KAT entry points.
// The only imports are the pure `std_shake` (SHAKE/SHA3) and `std_rand`
// (caller-supplied xoshiro256 state for the randomized public wrappers).
//
// Parameters (FIPS 203):
//   q = 3329, n = 256, incomplete 7-layer NTT (len 128..2), 128 zeta values.
//   mlkem512   k=2 eta1=3 eta2=2 du=10 dv=4 ek=800  dk=1632 ct=768
//   mlkem768   k=3 eta1=2 eta2=2 du=10 dv=4 ek=1184 dk=2400 ct=1088
//   mlkem1024  k=4 eta1=2 eta2=2 du=11 dv=5 ek=1568 dk=3168 ct=1568
//
// Field arithmetic uses the published Kyber/ML-KEM Montgomery/Barrett path:
// QINV = q^-1 mod 2^16, MONT = 2^16 mod q (signed), R_MOD_Q = 2^16 mod q
// (unsigned), BARRETT_V = 20159 = ((1<<26)+q/2)/q. The NTT/basemul hot path
// uses the published signed Montgomery zetas table, `montgomeryReduce` for
// every zeta product, and `barrettReduce` to keep coefficients bounded; no
// `% q` and no 64-bit hot loop. `Zetas[i]` is `17^BitRev7(i) * 2^16 mod q` in
// centered form, i = 1..127 (index 0 is the published MONT entry, unused).
//
// Poly stores canonical [0,q) u16 values; the NTT reduces back to canonical
// with the branchless `canonical` helper. `invNtt` has the reference
// `invntt_tomont` semantics: it returns R * NTT^-1 of its input, so
// `invNtt(ntt(f)) == f * R (mod q)` and `invNtt(polyMulNtt(...))` is the
// normal-domain product.
//
// All left shifts are small constant sizes (d <= 12 for ByteEncode, u32
// accumulators hold at most 20 bits; coefficient products < q^2), so the
// default -fsafe build never traps.

const shake = @import("std_shake.zig");
const rand = @import("std_rand.zig");

pub const N: usize = 256;
pub const MLKEM_Q: u32 = 3329;
pub const MLKEM_MAX_K: usize = 4;

// Published constants (Kyber/ML-KEM reference).
pub const QINV: u32 = 62209; // q^-1 mod 2^16 (unsigned)
pub const QINV_SIGNED: i32 = -3327; // same, signed 16-bit
pub const MONT: i32 = -1044; // 2^16 mod q, signed
pub const R_MOD_Q: u32 = 2285; // 2^16 mod q, unsigned
pub const R2_MOD_Q: u32 = 1353; // 2^32 mod q = (2^16 mod q)^2 mod q
pub const BARRETT_V: u32 = 20159; // ((1<<26) + q/2) / q
pub const INV_NTT_SCALE: i32 = 1441; // mont^2/128 (reference invntt_tomont f)
pub const INV_128: u32 = 3303; // 128^-1 mod q

const Q_I32: i32 = 3329;

// Published signed Montgomery zetas: Zetas[i] = 17^BitRev7(i) * 2^16 mod q,
// centered, i = 1..127. Zetas[0] is the published MONT entry (unused by the
// NTT). This is the Kyber reference zetas[] table verbatim.
pub const Zetas: [128]i16 = [_]i16{
    -1044, -758, -359, -1517, 1493, 1422, 287, 202,
    -171, 622, 1577, 182, 962, -1202, -1474, 1468,
    573, -1325, 264, 383, -829, 1458, -1602, -130,
    -681, 1017, 732, 608, -1542, 411, -205, -1571,
    1223, 652, -552, 1015, -1293, 1491, -282, -1544,
    516, -8, -320, -666, -1618, -1162, 126, 1469,
    -853, -90, -271, 830, 107, -1421, -247, -951,
    -398, 961, -1508, -725, 448, -1065, 677, -1275,
    -1103, 430, 555, 843, -1251, 871, 1550, 105,
    422, 587, 177, -235, -291, -460, 1574, 1653,
    -246, 778, 1159, -147, -777, 1483, -602, 1119,
    -1590, 644, -872, 349, 418, 329, -156, -75,
    817, 1097, 603, 610, 1322, -1285, -1465, 384,
    -1215, -136, 1218, -1335, -874, 220, -1187, -1659,
    -1185, -1530, -1278, 794, -1510, -854, -870, 478,
    -108, -308, 996, 991, 958, -1460, 1522, 1628,
};

pub const Poly = [N]u16;

// Maximum-size polynomial vector (k = 4). Callers use the first `params.k`
// entries.
pub const PolyVec = [MLKEM_MAX_K]Poly;

pub const MlKemParams = struct {
    k: u32,
    eta1: u32,
    eta2: u32,
    du: u32,
    dv: u32,
    ek_bytes: u32,
    dk_bytes: u32,
    ct_bytes: u32,
};

pub const mlkem512 = MlKemParams{
    .k = 2,
    .eta1 = 3,
    .eta2 = 2,
    .du = 10,
    .dv = 4,
    .ek_bytes = 800,
    .dk_bytes = 1632,
    .ct_bytes = 768,
};

pub const mlkem768 = MlKemParams{
    .k = 3,
    .eta1 = 2,
    .eta2 = 2,
    .du = 10,
    .dv = 4,
    .ek_bytes = 1184,
    .dk_bytes = 2400,
    .ct_bytes = 1088,
};

pub const mlkem1024 = MlKemParams{
    .k = 4,
    .eta1 = 2,
    .eta2 = 2,
    .du = 11,
    .dv = 5,
    .ek_bytes = 1568,
    .dk_bytes = 3168,
    .ct_bytes = 1568,
};

fn mlkemParamsEql(a: MlKemParams, b: MlKemParams) bool {
    return a.k == b.k and a.eta1 == b.eta1 and a.eta2 == b.eta2 and
        a.du == b.du and a.dv == b.dv and a.ek_bytes == b.ek_bytes and
        a.dk_bytes == b.dk_bytes and a.ct_bytes == b.ct_bytes;
}

// Exact known-set check: only the three FIPS 203 parameter sets are accepted.
// Callers must reject anything else before indexing or writing from `p`.
pub fn isKnownMlKemParams(p: MlKemParams) bool {
    return mlkemParamsEql(p, mlkem512) or mlkemParamsEql(p, mlkem768) or
        mlkemParamsEql(p, mlkem1024);
}

pub fn polyZero(a: *Poly) void {
    var i: usize = 0;
    while (i < N) : (i += 1) a[i] = 0;
}

pub fn polyCopy(dst: *Poly, src: *const Poly) void {
    var i: usize = 0;
    while (i < N) : (i += 1) dst[i] = src[i];
}

// Branchless canonical add: assumes a,b < q; returns (a+b) mod q.
fn addQ(a: u32, b: u32) u32 {
    var s: u32 = a +% b;
    var d: u32 = s -% MLKEM_Q;
    var mask: u32 = 0 -% (d >> 31);
    return (s & mask) | (d & ~mask);
}

// Branchless canonical subtract: assumes a,b < q; returns (a-b) mod q.
fn subQ(a: u32, b: u32) u32 {
    var d: u32 = a -% b;
    var borrow: u32 = d >> 31;
    return d +% (borrow *% MLKEM_Q);
}

fn polyAddInPlace(a: *Poly, b: *const Poly) void {
    var i: usize = 0;
    while (i < N) : (i += 1) {
        a[i] = @intCast(u16, addQ(@intCast(u32, a[i]), @intCast(u32, b[i])));
    }
}

fn polySubInPlace(a: *Poly, b: *const Poly) void {
    var i: usize = 0;
    while (i < N) : (i += 1) {
        a[i] = @intCast(u16, subQ(@intCast(u32, a[i]), @intCast(u32, b[i])));
    }
}

// Bring a centered integer back to canonical [0,q) using the published
// Barrett reduction. The sign mask is branchless.
fn canonical(x: i32) u32 {
    var r: i32 = barrettReduce(x);
    var mask: i32 = r >> 31;
    var v: i32 = r + (Q_I32 & mask);
    return @intCast(u32, v);
}

// Incomplete 7-layer forward NTT (FIPS 203 Algorithm 9): len = 128, 64, ..., 2.
// Each zeta product uses the published Montgomery reduction; every butterfly
// result is Barrett-reduced back to canonical form.
pub fn ntt(a: *Poly) void {
    var k: usize = 1;
    var len: usize = 128;
    while (len >= 2) : (len >>= 1) {
        var start: usize = 0;
        while (start < N) : (start += 2 * len) {
            var zeta: i32 = @intCast(i32, Zetas[k]);
            k += 1;
            var j: usize = start;
            while (j < start + len) : (j += 1) {
                var x: i32 = @intCast(i32, a[j]);
                var y: i32 = @intCast(i32, a[j + len]);
                var t: i32 = montgomeryReduce(zeta * y);
                a[j] = @intCast(u16, canonical(x + t));
                a[j + len] = @intCast(u16, canonical(x - t));
            }
        }
    }
}

// Incomplete 7-layer inverse NTT with the reference `invntt_tomont` semantics:
// len = 2, 4, ..., 128, then multiply every coefficient by f = mont^2/128 =
// 1441. The result is R * NTT^-1 of the input, so `invNtt(ntt(f)) == f*R` and
// `invNtt(polyMulNtt(ntt(f), ntt(g)))` is the normal-domain product f*g.
pub fn invNtt(a: *Poly) void {
    var k: usize = 127;
    var len: usize = 2;
    while (len <= 128) : (len <<= 1) {
        var start: usize = 0;
        while (start < N) : (start += 2 * len) {
            var zeta: i32 = @intCast(i32, Zetas[k]);
            k -= 1;
            var j: usize = start;
            while (j < start + len) : (j += 1) {
                var t: i32 = @intCast(i32, a[j]);
                var u: i32 = @intCast(i32, a[j + len]);
                a[j] = @intCast(u16, canonical(t + u));
                a[j + len] = @intCast(u16, canonical(montgomeryReduce(zeta * (u - t))));
            }
        }
    }
    var i: usize = 0;
    while (i < N) : (i += 1) {
        a[i] = @intCast(u16, canonical(montgomeryReduce(INV_NTT_SCALE * @intCast(i32, a[i]))));
    }
}

// Base-case multiplication of two NTT-domain polynomial pairs (reference
// basemul): pairs (4i,4i+1) with zeta[64+i], pairs (4i+2,4i+3) with
// -zeta[64+i], using Montgomery reductions of the products.
fn basemul(r: *Poly, a: *const Poly, b: *const Poly, off: usize, z: i32) void {
    var a0: i32 = @intCast(i32, a[off]);
    var a1: i32 = @intCast(i32, a[off + 1]);
    var b0: i32 = @intCast(i32, b[off]);
    var b1: i32 = @intCast(i32, b[off + 1]);

    var r0: i32 = montgomeryReduce(a1 * b1);
    r0 = montgomeryReduce(r0 * z);
    r0 = barrettReduce(r0 + montgomeryReduce(a0 * b0));

    var r1: i32 = barrettReduce(montgomeryReduce(a0 * b1) + montgomeryReduce(a1 * b0));

    r[off] = @intCast(u16, canonical(r0));
    r[off + 1] = @intCast(u16, canonical(r1));
}

// Pointwise NTT-domain multiply: r = a o b (does not run the NTT). Inputs and
// output are in the 7-layer incomplete NTT domain.
pub fn polyMulNtt(r: *Poly, a: *const Poly, b: *const Poly) void {
    var i: usize = 0;
    while (i < 64) : (i += 1) {
        var z: i32 = @intCast(i32, Zetas[64 + i]);
        basemul(r, a, b, i * 4, z);
        basemul(r, a, b, i * 4 + 2, -z);
    }
}

pub fn polyAdd(a: *Poly, b: *const Poly) void {
    polyAddInPlace(a, b);
}

pub fn polySub(a: *Poly, b: *const Poly) void {
    polySubInPlace(a, b);
}

fn bitAt(buf: []const u8, bitpos: usize) u32 {
    var byteidx: usize = bitpos >> 3;
    var shift: u32 = @intCast(u32, bitpos & 7);
    return (@intCast(u32, buf[byteidx]) >> shift) & 1;
}

// SamplePolyCBD_eta (FIPS 203 Algorithm 8) from 64*eta bytes. Coefficients are
// canonical [0,q). `eta` is 2 or 3.
pub fn cbd(a: *Poly, buf: []const u8, eta: u32) void {
    var eta_n: usize = @intCast(usize, eta);
    var i: usize = 0;
    while (i < N) : (i += 1) {
        var base: usize = 2 * i * eta_n;
        var x: u32 = 0;
        var y: u32 = 0;
        var j: usize = 0;
        while (j < eta_n) : (j += 1) {
            x += bitAt(buf, base + j);
            y += bitAt(buf, base + eta_n + j);
        }
        a[i] = @intCast(u16, subQ(x, y));
    }
}

pub const ParseResult = struct {
    consumed: usize,
    full: bool,
};

// SampleNTT rejection sampling (FIPS 203 Algorithm 7) over `buf`. Coefficients
// are canonical [0,q). Returns the number of whole 3-byte groups consumed and
// whether all 256 coefficients were accepted; if the buffer is too short the
// caller must squeeze more and continue.
pub fn parse(a: *Poly, buf: []const u8) ParseResult {
    var j: usize = 0;
    var i: usize = 0;
    while (i + 3 <= buf.len and j < N) {
        var b0: u32 = @intCast(u32, buf[i]);
        var b1: u32 = @intCast(u32, buf[i + 1]);
        var b2: u32 = @intCast(u32, buf[i + 2]);
        i += 3;
        var d1: u32 = b0 + 256 * (b1 & 0x0F);
        var d2: u32 = (b1 >> 4) + 16 * b2;
        if (d1 < MLKEM_Q) {
            a[j] = @intCast(u16, d1);
            j += 1;
        }
        if (j < N and d2 < MLKEM_Q) {
            a[j] = @intCast(u16, d2);
            j += 1;
        }
    }
    return ParseResult{ .consumed = i, .full = (j == N) };
}

// Compress_d(x) = round(2^d * x / q) mod 2^d (FIPS 203 Section 4.2).
pub fn compress(x: u32, d: u32) u32 {
    var one: u32 = 1;
    var scale: u32 = one << d;
    var rounded: u32 = (x << d) + (MLKEM_Q / 2);
    var c: u32 = rounded / MLKEM_Q;
    return c & (scale - 1);
}

// Decompress_d(y) = round(q * y / 2^d) (FIPS 203 Section 4.2).
pub fn decompress(y: u32, d: u32) u32 {
    var one: u32 = 1;
    var rounded: u32 = y * MLKEM_Q + (one << (d - 1));
    return rounded >> d;
}

// Reference Barrett reduction for an int16-range input, with the published
// + (1 << 25) rounding before the >> 26 shift.
pub fn barrettReduce(a: i32) i32 {
    var va: i32 = @intCast(i32, BARRETT_V) * a;
    var t: i32 = (va + (1 << 25)) >> 26;
    return a - t * Q_I32;
}

fn trunc16(a: i32) i16 {
    var u: u32 = @bitCast(u32, a);
    var v: u16 = @intCast(u16, u & 0xFFFF);
    return @bitCast(i16, v);
}

// Reference Montgomery reduction: returns a * 2^-16 mod q in (-q, q).
pub fn montgomeryReduce(a: i32) i32 {
    var lo: i16 = trunc16(a);
    var prod: i32 = @intCast(i32, lo) * QINV_SIGNED;
    var t: i16 = trunc16(prod);
    var diff: i32 = a - @intCast(i32, t) * Q_I32;
    return diff / 65536;
}

// ---------------------------------------------------------------------------
// Serialization (FIPS 203 ByteEncode/ByteDecode/Compress/Decompress)
// ---------------------------------------------------------------------------

fn copyN(dst: []u8, src: []const u8, n: usize) void {
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
}

fn zeroN(dst: []u8) void {
    var i: usize = 0;
    while (i < dst.len) : (i += 1) dst[i] = 0;
}

fn fieldMask(d: u32) u32 {
    var one: u32 = 1;
    return (one << d) - 1;
}

// ByteEncode_d (FIPS 203 Algorithm 5): little-endian bit packing of 256
// d-bit coefficients into 32*d bytes.
pub fn polyByteEncode(out: []u8, a: *const Poly, d: u32) void {
    var acc: u32 = 0;
    var nbits: u32 = 0;
    var oi: usize = 0;
    var m: u32 = fieldMask(d);
    var i: usize = 0;
    while (i < N) : (i += 1) {
        acc |= (@intCast(u32, a[i]) & m) << nbits;
        nbits += d;
        while (nbits >= 8) {
            out[oi] = @intCast(u8, acc & 0xFF);
            oi += 1;
            acc >>= 8;
            nbits -= 8;
        }
    }
}

// ByteDecode_d (FIPS 203 Algorithm 6). For d = 12 the caller must still run the
// FIPS modulus check (all coefficients < q) if the bytes are attacker-supplied.
pub fn polyByteDecode(a: *Poly, in: []const u8, d: u32) void {
    var acc: u32 = 0;
    var nbits: u32 = 0;
    var ii: usize = 0;
    var m: u32 = fieldMask(d);
    var i: usize = 0;
    while (i < N) : (i += 1) {
        while (nbits < d) {
            acc |= @intCast(u32, in[ii]) << nbits;
            ii += 1;
            nbits += 8;
        }
        a[i] = @intCast(u16, acc & m);
        acc >>= d;
        nbits -= d;
    }
}

fn polyCompressInPlace(a: *Poly, d: u32) void {
    var i: usize = 0;
    while (i < N) : (i += 1) {
        a[i] = @intCast(u16, compress(@intCast(u32, a[i]), d));
    }
}

fn polyDecompressInPlace(a: *Poly, d: u32) void {
    var i: usize = 0;
    while (i < N) : (i += 1) {
        a[i] = @intCast(u16, decompress(@intCast(u32, a[i]), d));
    }
}

// poly += Decompress_1(m) with m's 256 bits in ByteDecode_1 order.
fn polyAddMessage(a: *Poly, m: *const [32]u8) void {
    var ms: []const u8 = m[0..];
    var i: usize = 0;
    while (i < N) : (i += 1) {
        var byteidx: usize = i >> 3;
        var sh: u32 = @intCast(u32, i & 7);
        var bit: u32 = (@intCast(u32, ms[byteidx]) >> sh) & 1;
        var mu: u32 = decompress(bit, 1);
        a[i] = @intCast(u16, addQ(@intCast(u32, a[i]), mu));
    }
}

// m = ByteEncode_1(Compress_1(a)); data-independent select per bit.
fn polySetMessage(m: *[32]u8, a: *const Poly) void {
    var ms: []u8 = m[0..];
    zeroN(ms);
    var i: usize = 0;
    while (i < N) : (i += 1) {
        var bit: u32 = compress(@intCast(u32, a[i]), 1) & 1;
        var byteidx: usize = i >> 3;
        var sh: u32 = @intCast(u32, i & 7);
        ms[byteidx] = @intCast(u8, @intCast(u32, ms[byteidx]) | (bit << sh));
    }
}

// poly_tomont: multiply each coefficient by R = 2^16 mod q via Montgomery
// reduction of x * R^2 (reference `poly_tomont`, public domain).
fn polyTomont(a: *Poly) void {
    var i: usize = 0;
    while (i < N) : (i += 1) {
        a[i] = @intCast(u16, canonical(montgomeryReduce(@intCast(i32, a[i]) * @intCast(i32, R2_MOD_Q))));
    }
}

// ---------------------------------------------------------------------------
// Sampling helpers
// ---------------------------------------------------------------------------

fn matrixSeed(seed: *[34]u8, rho: *const [32]u8, first: u8, second: u8) void {
    var sd: []u8 = seed[0..];
    var rhos: []const u8 = rho[0..];
    var i: usize = 0;
    while (i < 32) : (i += 1) sd[i] = rhos[i];
    sd[32] = first;
    sd[33] = second;
}

// PRF_eta(s, b) = SHAKE256(s || b, 64*eta) then SamplePolyCBD_eta.
fn prfCbd(p: *Poly, seed: *const [32]u8, ctr: u8, eta: u32) void {
    var seeds: []const u8 = seed[0..];
    var in: [33]u8 = undefined;
    var i: usize = 0;
    while (i < 32) : (i += 1) in[i] = seeds[i];
    in[32] = ctr;
    var buf: [192]u8 = undefined;
    var n: usize = @intCast(usize, 64 * eta);
    shake.shake256(in[0..], buf[0..n]);
    cbd(p, buf[0..n], eta);
}

// SampleNTT (FIPS 203 Algorithm 7) from XOF = SHAKE128(rho || first || second).
// The rejection loop walks only the public XOF byte stream; the buffer carries
// the 0..2 trailing bytes between rate-sized squeezes.
fn sampleNtt(p: *Poly, seed: *const [34]u8) void {
    var xof = shake.shake128Init();
    shake.shake128Update(&xof, seed[0..]);
    var buf: [256]u8 = undefined;
    var len: usize = 0;
    var j: usize = 0;
    while (j < N) {
        shake.shake128Final(&xof, buf[len .. len + 168]);
        len += 168;
        var i: usize = 0;
        while (i + 3 <= len and j < N) {
            var b0: u32 = @intCast(u32, buf[i]);
            var b1: u32 = @intCast(u32, buf[i + 1]);
            var b2: u32 = @intCast(u32, buf[i + 2]);
            i += 3;
            var d1: u32 = b0 + 256 * (b1 & 0x0F);
            var d2: u32 = (b1 >> 4) + 16 * b2;
            if (d1 < MLKEM_Q) {
                p[j] = @intCast(u16, d1);
                j += 1;
            }
            if (j < N and d2 < MLKEM_Q) {
                p[j] = @intCast(u16, d2);
                j += 1;
            }
        }
        var rem: usize = len - i;
        var t: usize = 0;
        while (t < rem) : (t += 1) buf[t] = buf[i + t];
        len = rem;
    }
}

// ---------------------------------------------------------------------------
// K-PKE (FIPS 203 Algorithms 13/14/15)
// ---------------------------------------------------------------------------

fn pkeEncrypt(ct: []u8, ek: []const u8, m: *const [32]u8, r: *const [32]u8, params: MlKemParams) bool {
    var k: usize = @intCast(usize, params.k);
    var eta1: u32 = params.eta1;
    var eta2: u32 = params.eta2;
    var du: u32 = params.du;
    var dv: u32 = params.dv;

    var that: PolyVec = undefined;
    var i: usize = 0;
    while (i < k) : (i += 1) {
        polyByteDecode(&that[i], ek[i * 384 .. i * 384 + 384], 12);
        var j: usize = 0;
        while (j < N) : (j += 1) {
            if (@intCast(u32, that[i][j]) >= MLKEM_Q) return false;
        }
    }
    var rho: [32]u8 = undefined;
    copyN(rho[0..], ek[k * 384 .. k * 384 + 32], 32);

    var y: PolyVec = undefined;
    var e1: PolyVec = undefined;
    var e2: Poly = undefined;
    var n: u8 = 0;
    i = 0;
    while (i < k) : (i += 1) {
        prfCbd(&y[i], r, n, eta1);
        n += 1;
    }
    i = 0;
    while (i < k) : (i += 1) {
        prfCbd(&e1[i], r, n, eta2);
        n += 1;
    }
    prfCbd(&e2, r, n, eta2);
    i = 0;
    while (i < k) : (i += 1) ntt(&y[i]);

    var ct1: usize = 32 * @intCast(usize, du);
    i = 0;
    while (i < k) : (i += 1) {
        var acc: Poly = undefined;
        polyZero(&acc);
        var j: usize = 0;
        while (j < k) : (j += 1) {
            // A^T[i][j] = SampleNTT(rho || i || j).
            var seed: [34]u8 = undefined;
            matrixSeed(&seed, &rho, @intCast(u8, i), @intCast(u8, j));
            var aij: Poly = undefined;
            sampleNtt(&aij, &seed);
            var tmp: Poly = undefined;
            polyMulNtt(&tmp, &aij, &y[j]);
            polyAddInPlace(&acc, &tmp);
        }
        invNtt(&acc);
        polyAddInPlace(&acc, &e1[i]);
        polyCompressInPlace(&acc, du);
        polyByteEncode(ct[i * ct1 .. i * ct1 + ct1], &acc, du);
    }

    var accv: Poly = undefined;
    polyZero(&accv);
    var j2: usize = 0;
    while (j2 < k) : (j2 += 1) {
        var tmp: Poly = undefined;
        polyMulNtt(&tmp, &that[j2], &y[j2]);
        polyAddInPlace(&accv, &tmp);
    }
    invNtt(&accv);
    polyAddInPlace(&accv, &e2);
    polyAddMessage(&accv, m);
    polyCompressInPlace(&accv, dv);
    var ctoff: usize = k * ct1;
    polyByteEncode(ct[ctoff .. ctoff + 32 * @intCast(usize, dv)], &accv, dv);
    return true;
}

fn pkeDecrypt(m: *[32]u8, dk_pke: []const u8, ct: []const u8, params: MlKemParams) void {
    var k: usize = @intCast(usize, params.k);
    var du: u32 = params.du;
    var dv: u32 = params.dv;
    var ct1: usize = 32 * @intCast(usize, du);

    var u: PolyVec = undefined;
    var i: usize = 0;
    while (i < k) : (i += 1) {
        polyByteDecode(&u[i], ct[i * ct1 .. i * ct1 + ct1], du);
        polyDecompressInPlace(&u[i], du);
    }
    var v: Poly = undefined;
    var ctoff: usize = k * ct1;
    polyByteDecode(&v, ct[ctoff .. ctoff + 32 * @intCast(usize, dv)], dv);
    polyDecompressInPlace(&v, dv);

    var shat: PolyVec = undefined;
    i = 0;
    while (i < k) : (i += 1) {
        polyByteDecode(&shat[i], dk_pke[i * 384 .. i * 384 + 384], 12);
    }

    var acc: Poly = undefined;
    polyZero(&acc);
    i = 0;
    while (i < k) : (i += 1) {
        var uh: Poly = undefined;
        polyCopy(&uh, &u[i]);
        ntt(&uh);
        var tmp: Poly = undefined;
        polyMulNtt(&tmp, &shat[i], &uh);
        polyAddInPlace(&acc, &tmp);
    }
    invNtt(&acc);

    var w: Poly = undefined;
    var x: usize = 0;
    while (x < N) : (x += 1) {
        w[x] = @intCast(u16, subQ(@intCast(u32, v[x]), @intCast(u32, acc[x])));
    }
    polySetMessage(m, &w);
}

// ---------------------------------------------------------------------------
// Deterministic KAT entry points (d, z, m injection)
// ---------------------------------------------------------------------------

fn paramsFromEkLen(n: usize, out: *MlKemParams) bool {
    if (n == @intCast(usize, mlkem512.ek_bytes)) {
        out.* = mlkem512;
        return true;
    }
    if (n == @intCast(usize, mlkem768.ek_bytes)) {
        out.* = mlkem768;
        return true;
    }
    if (n == @intCast(usize, mlkem1024.ek_bytes)) {
        out.* = mlkem1024;
        return true;
    }
    return false;
}

fn paramsFromDkLen(n: usize, out: *MlKemParams) bool {
    if (n == @intCast(usize, mlkem512.dk_bytes)) {
        out.* = mlkem512;
        return true;
    }
    if (n == @intCast(usize, mlkem768.dk_bytes)) {
        out.* = mlkem768;
        return true;
    }
    if (n == @intCast(usize, mlkem1024.dk_bytes)) {
        out.* = mlkem1024;
        return true;
    }
    return false;
}

pub fn mlkemKeygenInternal(params: MlKemParams, d: *const [32]u8, z: *const [32]u8, ek: []u8, dk: []u8) !void {
    if (!isKnownMlKemParams(params)) return error.Corrupt;
    if (ek.len != @intCast(usize, params.ek_bytes)) return error.Corrupt;
    if (dk.len != @intCast(usize, params.dk_bytes)) return error.Corrupt;

    var k: usize = @intCast(usize, params.k);
    var eta1: u32 = params.eta1;

    // (rho, sigma) = G(d || k).
    var gin: [33]u8 = undefined;
    copyN(gin[0..], d[0..], 32);
    gin[32] = @intCast(u8, params.k);
    var g: [64]u8 = undefined;
    shake.sha3_512(gin[0..], &g);
    var rho: [32]u8 = undefined;
    var sigma: [32]u8 = undefined;
    copyN(rho[0..], g[0..32], 32);
    copyN(sigma[0..], g[32..64], 32);

    var s: PolyVec = undefined;
    var e: PolyVec = undefined;
    var n: u8 = 0;
    var i: usize = 0;
    while (i < k) : (i += 1) {
        prfCbd(&s[i], &sigma, n, eta1);
        n += 1;
    }
    i = 0;
    while (i < k) : (i += 1) {
        prfCbd(&e[i], &sigma, n, eta1);
        n += 1;
    }
    i = 0;
    while (i < k) : (i += 1) {
        ntt(&s[i]);
        ntt(&e[i]);
    }

    // t_hat = A_hat o s_hat + e_hat. polyMulNtt leaves an R^-1 factor, so the
    // accumulator is converted with polyTomont before adding e_hat.
    var t: PolyVec = undefined;
    i = 0;
    while (i < k) : (i += 1) {
        var acc: Poly = undefined;
        polyZero(&acc);
        var j: usize = 0;
        while (j < k) : (j += 1) {
            // A[i][j] = SampleNTT(rho || j || i).
            var seed: [34]u8 = undefined;
            matrixSeed(&seed, &rho, @intCast(u8, j), @intCast(u8, i));
            var aij: Poly = undefined;
            sampleNtt(&aij, &seed);
            var tmp: Poly = undefined;
            polyMulNtt(&tmp, &aij, &s[j]);
            polyAddInPlace(&acc, &tmp);
        }
        polyTomont(&acc);
        polyAddInPlace(&acc, &e[i]);
        polyCopy(&t[i], &acc);
    }

    i = 0;
    while (i < k) : (i += 1) {
        polyByteEncode(ek[i * 384 .. i * 384 + 384], &t[i], 12);
    }
    copyN(ek[k * 384 .. k * 384 + 32], rho[0..], 32);

    // dk = ByteEncode12(s_hat) || ek || H(ek) || z.
    i = 0;
    while (i < k) : (i += 1) {
        polyByteEncode(dk[i * 384 .. i * 384 + 384], &s[i], 12);
    }
    var ekoff: usize = k * 384;
    copyN(dk[ekoff .. ekoff + ek.len], ek, ek.len);
    var hoff: usize = ekoff + ek.len;
    var h: [32]u8 = undefined;
    shake.sha3_256(ek, &h);
    copyN(dk[hoff .. hoff + 32], h[0..], 32);
    copyN(dk[hoff + 32 .. hoff + 64], z[0..], 32);
}

pub fn mlkemEncapsInternal(ek: []const u8, m: *const [32]u8, ct: []u8, ss: *[32]u8) bool {
    var params: MlKemParams = undefined;
    if (!paramsFromEkLen(ek.len, &params)) return false;
    if (ct.len != @intCast(usize, params.ct_bytes)) return false;

    // (K, r) = G(m || H(ek)).
    var h: [32]u8 = undefined;
    shake.sha3_256(ek, &h);
    var gin: [64]u8 = undefined;
    copyN(gin[0..], m[0..], 32);
    copyN(gin[32..], h[0..], 32);
    var g: [64]u8 = undefined;
    shake.sha3_512(gin[0..], &g);
    var r: [32]u8 = undefined;
    copyN(r[0..], g[32..64], 32);

    if (!pkeEncrypt(ct, ek, m, &r, params)) {
        zeroN(ss[0..]);
        return false;
    }
    copyN(ss[0..], g[0..32], 32);
    return true;
}

pub fn mlkemDecapsInternal(dk: []const u8, ct: []const u8, ss: *[32]u8) void {
    var params: MlKemParams = undefined;
    if (!paramsFromDkLen(dk.len, &params)) {
        zeroN(ss[0..]);
        return;
    }
    var k: usize = @intCast(usize, params.k);
    var zoff: usize = 768 * k + 64;
    var z: [32]u8 = undefined;
    copyN(z[0..], dk[zoff .. zoff + 32], 32);

    // Length mismatch is the only public early reject (A4); output J(z || ct).
    if (ct.len != @intCast(usize, params.ct_bytes)) {
        var jbuf: [2080]u8 = undefined;
        if (ct.len > 2048) {
            zeroN(ss[0..]);
            return;
        }
        copyN(jbuf[0..], z[0..], 32);
        copyN(jbuf[32..], ct, ct.len);
        shake.shake256(jbuf[0 .. 32 + ct.len], ss[0..]);
        return;
    }

    var mp: [32]u8 = undefined;
    pkeDecrypt(&mp, dk[0 .. 384 * k], ct, params);

    var h: [32]u8 = undefined;
    copyN(h[0..], dk[768 * k + 32 .. 768 * k + 64], 32);
    var gin: [64]u8 = undefined;
    copyN(gin[0..], mp[0..], 32);
    copyN(gin[32..], h[0..], 32);
    var g: [64]u8 = undefined;
    shake.sha3_512(gin[0..], &g);
    var kprime: [32]u8 = undefined;
    var rprime: [32]u8 = undefined;
    copyN(kprime[0..], g[0..32], 32);
    copyN(rprime[0..], g[32..64], 32);

    var jbuf: [2080]u8 = undefined;
    copyN(jbuf[0..], z[0..], 32);
    copyN(jbuf[32..], ct, ct.len);
    var kbar: [32]u8 = undefined;
    shake.shake256(jbuf[0 .. 32 + ct.len], kbar[0..]);

    var ekoff: usize = 384 * k;
    var ek: []const u8 = dk[ekoff .. ekoff + @intCast(usize, params.ek_bytes)];
    var cprime: [1568]u8 = undefined;
    var valid: bool = pkeEncrypt(cprime[0..ct.len], ek, &mp, &rprime, params);

    // Constant-time compare (full-length XOR/OR, no early exit) and
    // constant-time implicit-rejection select (no secret-dependent branch).
    var diff: u8 = 0;
    if (!valid) {
        diff = 1;
    } else {
        var i: usize = 0;
        while (i < ct.len) : (i += 1) diff = diff | (cprime[i] ^ ct[i]);
    }
    var nz: u8 = diff;
    nz = nz | (0 -% nz);
    var eq: u8 = (nz >> 7) ^ 1;
    var mask: u8 = 0 -% eq;
    var sss: []u8 = ss[0..];
    var i2: usize = 0;
    while (i2 < 32) : (i2 += 1) {
        sss[i2] = (kprime[i2] & mask) | (kbar[i2] & ~mask);
    }
}

// ---------------------------------------------------------------------------
// Randomized public wrappers (caller supplies xoshiro256** state)
// ---------------------------------------------------------------------------

fn fillRandom(out: []u8, rng: *rand.Xoshiro256) void {
    var i: usize = 0;
    while (i < out.len) : (i += 8) {
        var v: u64 = rand.xoshiroNext(rng);
        out[i] = @intCast(u8, (v >> 56) & 0xFF);
        out[i + 1] = @intCast(u8, (v >> 48) & 0xFF);
        out[i + 2] = @intCast(u8, (v >> 40) & 0xFF);
        out[i + 3] = @intCast(u8, (v >> 32) & 0xFF);
        out[i + 4] = @intCast(u8, (v >> 24) & 0xFF);
        out[i + 5] = @intCast(u8, (v >> 16) & 0xFF);
        out[i + 6] = @intCast(u8, (v >> 8) & 0xFF);
        out[i + 7] = @intCast(u8, v & 0xFF);
    }
}

pub fn mlkemKeygen(params: MlKemParams, rng: *rand.Xoshiro256, ek: []u8, dk: []u8) !void {
    if (!isKnownMlKemParams(params)) return error.Corrupt;
    if (ek.len != @intCast(usize, params.ek_bytes)) return error.Corrupt;
    if (dk.len != @intCast(usize, params.dk_bytes)) return error.Corrupt;
    var d: [32]u8 = undefined;
    var z: [32]u8 = undefined;
    fillRandom(d[0..], rng);
    fillRandom(z[0..], rng);
    try mlkemKeygenInternal(params, &d, &z, ek, dk);
}

pub fn mlkemEncaps(params: MlKemParams, ek: []const u8, rng: *rand.Xoshiro256, ct: []u8, ss: *[32]u8) !void {
    if (!isKnownMlKemParams(params)) return error.Corrupt;
    if (ek.len != @intCast(usize, params.ek_bytes)) return error.Corrupt;
    if (ct.len != @intCast(usize, params.ct_bytes)) return error.Corrupt;
    var m: [32]u8 = undefined;
    fillRandom(m[0..], rng);
    if (!mlkemEncapsInternal(ek, &m, ct, ss)) return error.Corrupt;
}

pub fn mlkemDecaps(params: MlKemParams, dk: []const u8, ct: []const u8, ss: *[32]u8) !void {
    if (!isKnownMlKemParams(params)) return error.Corrupt;
    if (dk.len != @intCast(usize, params.dk_bytes)) return error.Corrupt;
    if (ct.len != @intCast(usize, params.ct_bytes)) return error.Corrupt;
    mlkemDecapsInternal(dk, ct, ss);
}
