// std_mldsa.zig — Z98 std lib: FIPS 204 ML-DSA core primitives.
//
// Contract: alloc no | errors only from malformed hint decoding | coroutine no.
// Fixed arrays only: every polynomial is a caller-provided value or pointer.
// Task 5 owns the algebra core; Task 6 adds pk/sig decoding, sampling, and
// `mldsaVerify`. The only import is the pure `std_shake` (used by Task 6).
//
// Parameters (FIPS 204 Table 1):
//   q = 8380417 = 2^23 - 2^13 + 1, n = 256, d = 13, zeta = 1753 (512th root).
//   ml-dsa-44  k=4 l=4 eta=2 tau=39 beta=78  gamma1=2^17 gamma2=(q-1)/88
//   ml-dsa-65  k=6 l=5 eta=4 tau=49 beta=196 gamma1=2^19 gamma2=(q-1)/32
//   ml-dsa-87  k=8 l=7 eta=2 tau=60 beta=120 gamma1=2^19 gamma2=(q-1)/32
// The source-spec typo `8380928` is not used anywhere; the modulus is always
// 8380417.
//
// Arithmetic uses plain modular reduction. The product boundary (`mulModQ`)
// widens to i64 in a local and casts explicitly back to i32; there are no
// 64-bit hot-loop counters or 64-bit accumulators. All i32 additions and
// subtractions are on canonical values < q, so the default -fsafe build never
// traps. The NTT uses the FIPS 204 Appendix B zetas (plain, not Montgomery):
// forward is len = 128..1, inverse is len = 1..128 with -zetas[m] and a final
// multiply by 256^-1 mod q. `invNtt` is the exact inverse of `ntt`.
//
// `hintBitUnpack` takes a flat `out` buffer of at least k*N bytes (set to 0/1
// per coefficient) and y of exactly omega+k bytes; it rejects cumulative-count
// overflow, decreasing counts, non-increasing indices, nonzero leftover index
// bytes, and a wrong encoded length. A `[]const u8` is used (not
// `*const [N]u8`) so the C emitter indexes the parameter correctly.

const shake = @import("std_shake.zig");

pub const N: usize = 256;
pub const Q: i32 = 8380417;
pub const D: i32 = 13;
pub const ZETA: i32 = 1753;
pub const INV_N: i32 = 8347681; // 256^-1 mod q
pub const MAX_K: usize = 8;
pub const MAX_L: usize = 7;
pub const MAX_OMEGA: usize = 80;

const Q64: i64 = 8380417;
const TWO_D: i32 = 8192; // 2^13
const HALF_D: i32 = 4096; // 2^12

// FIPS 204 Appendix B: zetas[k] = 1753^BitRev8(k) mod q for k = 0..255.
pub const Zetas: [256]i32 = [_]i32{
    0, 4808194, 3765607, 3761513, 5178923, 5496691, 5234739, 5178987,
    7778734, 3542485, 2682288, 2129892, 3764867, 7375178, 557458, 7159240,
    5010068, 4317364, 2663378, 6705802, 4855975, 7946292, 676590, 7044481,
    5152541, 1714295, 2453983, 1460718, 7737789, 4795319, 2815639, 2283733,
    3602218, 3182878, 2740543, 4793971, 5269599, 2101410, 3704823, 1159875,
    394148, 928749, 1095468, 4874037, 2071829, 4361428, 3241972, 2156050,
    3415069, 1759347, 7562881, 4805951, 3756790, 6444618, 6663429, 4430364,
    5483103, 3192354, 556856, 3870317, 2917338, 1853806, 3345963, 1858416,
    3073009, 1277625, 5744944, 3852015, 4183372, 5157610, 5258977, 8106357,
    2508980, 2028118, 1937570, 4564692, 2811291, 5396636, 7270901, 4158088,
    1528066, 482649, 1148858, 5418153, 7814814, 169688, 2462444, 5046034,
    4213992, 4892034, 1987814, 5183169, 1736313, 235407, 5130263, 3258457,
    5801164, 1787943, 5989328, 6125690, 3482206, 4197502, 7080401, 6018354,
    7062739, 2461387, 3035980, 621164, 3901472, 7153756, 2925816, 3374250,
    1356448, 5604662, 2683270, 5601629, 4912752, 2312838, 7727142, 7921254,
    348812, 8052569, 1011223, 6026202, 4561790, 6458164, 6143691, 1744507,
    1753, 6444997, 5720892, 6924527, 2660408, 6600190, 8321269, 2772600,
    1182243, 87208, 636927, 4415111, 4423672, 6084020, 5095502, 4663471,
    8352605, 822541, 1009365, 5926272, 6400920, 1596822, 4423473, 4620952,
    6695264, 4969849, 2678278, 4611469, 4829411, 635956, 8129971, 5925040,
    4234153, 6607829, 2192938, 6653329, 2387513, 4768667, 8111961, 5199961,
    3747250, 2296099, 1239911, 4541938, 3195676, 2642980, 1254190, 8368000,
    2998219, 141835, 8291116, 2513018, 7025525, 613238, 7070156, 6161950,
    7921677, 6458423, 4040196, 4908348, 2039144, 6500539, 7561656, 6201452,
    6757063, 2105286, 6006015, 6346610, 586241, 7200804, 527981, 5637006,
    6903432, 1994046, 2491325, 6987258, 507927, 7192532, 7655613, 6545891,
    5346675, 8041997, 2647994, 3009748, 5767564, 4148469, 749577, 4357667,
    3980599, 2569011, 6764887, 1723229, 1665318, 2028038, 1163598, 5011144,
    3994671, 8368538, 7009900, 3020393, 3363542, 214880, 545376, 7609976,
    3105558, 7277073, 508145, 7826699, 860144, 3430436, 140244, 6866265,
    6195333, 3123762, 2358373, 6187330, 5365997, 6663603, 2926054, 7987710,
    8077412, 3531229, 4405932, 4606686, 1900052, 7598542, 1054478, 7648983,
};

pub const Poly = [N]i32;

pub const MlDsaParams = struct {
    k: usize,
    l: usize,
    eta: i32,
    tau: i32,
    beta: i32,
    gamma1: i32,
    gamma2: i32,
    omega: usize,
    challenge_bytes: usize,
    pk_bytes: usize,
    sig_bytes: usize,
};

pub const mldsa44 = MlDsaParams{
    .k = 4,
    .l = 4,
    .eta = 2,
    .tau = 39,
    .beta = 78,
    .gamma1 = 131072,
    .gamma2 = 95232,
    .omega = 80,
    .challenge_bytes = 32,
    .pk_bytes = 1312,
    .sig_bytes = 2420,
};

pub const mldsa65 = MlDsaParams{
    .k = 6,
    .l = 5,
    .eta = 4,
    .tau = 49,
    .beta = 196,
    .gamma1 = 524288,
    .gamma2 = 261888,
    .omega = 55,
    .challenge_bytes = 48,
    .pk_bytes = 1952,
    .sig_bytes = 3309,
};

pub const mldsa87 = MlDsaParams{
    .k = 8,
    .l = 7,
    .eta = 2,
    .tau = 60,
    .beta = 120,
    .gamma1 = 524288,
    .gamma2 = 261888,
    .omega = 75,
    .challenge_bytes = 64,
    .pk_bytes = 2592,
    .sig_bytes = 4627,
};

// Canonical representative in [0, q). Inputs in this module stay within a few
// multiples of q, so lifting the (at most one) negative multiple first keeps
// the remainder operand nonnegative. That matters because the C emitter
// promotes the signed constant to `unsigned int`, which would otherwise turn
// `%` into unsigned arithmetic for negative inputs.
pub fn modQ(a: i32) i32 {
    var r: i32 = a;
    while (r < 0) r += Q;
    return r % Q;
}

// a * b mod q. The i64 product lives only in this local and is cast back to
// i32 before it leaves the boundary.
pub fn mulModQ(a: i32, b: i32) i32 {
    var p: i64 = @intCast(i64, a) * @intCast(i64, b);
    var r: i64 = p % Q64;
    if (r < 0) r += Q64;
    return @intCast(i32, r);
}

pub fn polyZero(a: *Poly) void {
    var i: usize = 0;
    while (i < N) : (i += 1) a[i] = 0;
}

pub fn polyCopy(dst: *Poly, src: *const Poly) void {
    var i: usize = 0;
    while (i < N) : (i += 1) dst[i] = src[i];
}

pub fn polyAdd(a: *Poly, b: *const Poly) void {
    var i: usize = 0;
    while (i < N) : (i += 1) a[i] = modQ(a[i] + b[i]);
}

pub fn polySub(a: *Poly, b: *const Poly) void {
    var i: usize = 0;
    while (i < N) : (i += 1) a[i] = modQ(a[i] - b[i]);
}

// Forward NTT (FIPS 204 Algorithm 41): len = 128, 64, ..., 1.
pub fn ntt(a: *Poly) void {
    var m: usize = 0;
    var len: usize = 128;
    while (len >= 1) : (len >>= 1) {
        var start: usize = 0;
        while (start < N) : (start += 2 * len) {
            m += 1;
            var z: i32 = Zetas[m];
            var j: usize = start;
            while (j < start + len) : (j += 1) {
                var t: i32 = mulModQ(z, a[j + len]);
                a[j + len] = modQ(a[j] - t);
                a[j] = modQ(a[j] + t);
            }
        }
    }
}

// Inverse NTT (FIPS 204 Algorithm 42): len = 1, 2, ..., 128 using -zetas[m],
// then multiply every coefficient by 256^-1 mod q.
pub fn invNtt(a: *Poly) void {
    var m: usize = 256;
    var len: usize = 1;
    while (len < N) : (len <<= 1) {
        var start: usize = 0;
        while (start < N) : (start += 2 * len) {
            m -= 1;
            var z: i32 = modQ(0 - Zetas[m]);
            var j: usize = start;
            while (j < start + len) : (j += 1) {
                var t: i32 = a[j];
                a[j] = modQ(t + a[j + len]);
                a[j + len] = mulModQ(z, modQ(t - a[j + len]));
            }
        }
    }
    var i: usize = 0;
    while (i < N) : (i += 1) {
        a[i] = mulModQ(INV_N, a[i]);
    }
}

// Pointwise NTT-domain product (FIPS 204 Algorithm 45), no transform.
pub fn polyMulNtt(r: *Poly, a: *const Poly, b: *const Poly) void {
    var i: usize = 0;
    while (i < N) : (i += 1) {
        r[i] = mulModQ(a[i], b[i]);
    }
}

// Infinity-norm bound check used by verification: true iff every coefficient
// is strictly inside (-bound, bound).
pub fn polyChkNorm(a: *const Poly, bound: i32) bool {
    var i: usize = 0;
    while (i < N) : (i += 1) {
        if (a[i] >= bound or a[i] <= -bound) return false;
    }
    return true;
}

pub const Round = struct {
    hi: i32,
    lo: i32,
};

// Power2Round (FIPS 204 Algorithm 35):
// r mod+ q = hi * 2^d + lo with lo = (r mod+ q) mod+/- 2^d.
pub fn power2Round(r: i32) Round {
    var rp: i32 = modQ(r);
    var lo: i32 = rp % TWO_D;
    if (lo > HALF_D) lo -= TWO_D;
    var hi: i32 = (rp - lo) / TWO_D;
    return Round{ .hi = hi, .lo = lo };
}

// Decompose (FIPS 204 Algorithm 36):
// r mod+ q = hi * (2*gamma2) + lo, with the r = q-1 special case hi = 0.
pub fn decompose(r: i32, gamma2: i32) Round {
    var rp: i32 = modQ(r);
    var alpha: i32 = 2 * gamma2;
    var lo: i32 = rp % alpha;
    if (lo > gamma2) lo -= alpha;
    if (rp - lo == Q - 1) {
        return Round{ .hi = 0, .lo = lo - 1 };
    }
    return Round{ .hi = (rp - lo) / alpha, .lo = lo };
}

pub fn highBits(r: i32, gamma2: i32) i32 {
    return decompose(r, gamma2).hi;
}

pub fn lowBits(r: i32, gamma2: i32) i32 {
    return decompose(r, gamma2).lo;
}

// MakeHint (FIPS 204 Algorithm 39): 1 iff adding z changes r's high bits.
pub fn makeHint(z: i32, r: i32, gamma2: i32) u8 {
    var rr: i32 = modQ(r);
    var shifted: i32 = modQ(rr + modQ(z));
    if (highBits(rr, gamma2) != highBits(shifted, gamma2)) return 1;
    return 0;
}

// UseHint (FIPS 204 Algorithm 40): correct the high bits of r.
pub fn useHint(h: u8, r: i32, gamma2: i32) i32 {
    var dp: Round = decompose(r, gamma2);
    var m: i32 = (Q - 1) / (2 * gamma2);
    if (h == 1 and dp.lo > 0) {
        var up: i32 = dp.hi + 1;
        if (up >= m) up -= m;
        return up;
    }
    if (h == 1 and dp.lo <= 0) {
        var down: i32 = dp.hi - 1;
        if (down < 0) down += m;
        return down;
    }
    return dp.hi;
}

pub const HintError = error{BadHint};

// HintBitUnpack (FIPS 204 Algorithm 21). `out` is (k*N) bytes (0/1 per
// coefficient); `y` is exactly omega+k bytes: the first omega are indices and
// the last k are cumulative counts. Malformed encodings return BadHint before
// indexing beyond y.
pub fn hintBitUnpack(out: []u8, y: []const u8, k: usize, omega: usize) HintError!void {
    if (k > MAX_K or omega > MAX_OMEGA) return HintError.BadHint;
    if (y.len != omega + k) return HintError.BadHint;
    if (out.len < k * N) return HintError.BadHint;

    var z: usize = 0;
    while (z < k * N) : (z += 1) out[z] = 0;

    var index: usize = 0;
    var poly: usize = 0;
    while (poly < k) : (poly += 1) {
        var cum: usize = @intCast(usize, y[omega + poly]);
        if (cum < index or cum > omega) return HintError.BadHint;
        var first: usize = index;
        while (index < cum) : (index += 1) {
            if (index > first) {
                if (y[index - 1] >= y[index]) return HintError.BadHint;
            }
            var idx: usize = @intCast(usize, y[index]);
            out[poly * N + idx] = 1;
        }
    }

    var j: usize = index;
    while (j < omega) : (j += 1) {
        if (y[j] != 0) return HintError.BadHint;
    }
}
