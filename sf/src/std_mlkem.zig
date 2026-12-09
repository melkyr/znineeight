// std_mlkem.zig — Z98 std lib: FIPS 203 ML-KEM core arithmetic (Task 2).
//
// Contract: alloc no | errors no | coroutine no. Pure (no imports) and fixed
// arrays only: every polynomial is a caller-provided value or pointer. This
// Task 2 module owns only the algebra primitives; keygen/encaps/decaps and the
// deterministic `d,z,m` KAT entry points are added by Task 3.
//
// Parameters (FIPS 203):
//   q = 3329, n = 256, incomplete 7-layer NTT (len 128..2), 128 zeta values.
//   mlkem512   k=2 eta1=3 eta2=2 du=10 dv=4 ek=800  dk=1632 ct=768
//   mlkem768   k=3 eta1=2 eta2=2 du=10 dv=4 ek=1184 dk=2400 ct=1088
//   mlkem1024  k=4 eta1=2 eta2=2 du=11 dv=5 ek=1568 dk=3168 ct=1568
//
// Field arithmetic is plain canonical 32-bit modular arithmetic with explicit
// casts (u32 intermediates, u16 storage). addQ/subQ are branchless so no
// coefficient value controls a branch. Zetas are the normal-domain powers
// 17^BitRev7(i) mod q (i = 1..127) used directly by the incomplete NTT.
//
// Published Montgomery/Barrett constants are exported for the reference
// helpers and for the later FO transform: QINV = q^-1 mod 2^16, MONT = 2^16
// mod q (signed), R_MOD_Q = 2^16 mod q (unsigned), BARRETT_V = 20159 =
// ((1<<26)+q/2)/q, INV_NTT_SCALE = 128^-1 mod q = 3303.
//
// All left shifts are small constant sizes (d <= 11, coefficient products
// < q^2), so the default -fsafe build never traps.

pub const N: usize = 256;
pub const Q: u32 = 3329;
pub const MAX_K: usize = 4;

// Published constants (Kyber/ML-KEM reference).
pub const QINV: u32 = 62209; // q^-1 mod 2^16 (unsigned)
pub const QINV_SIGNED: i32 = -3327; // same, signed 16-bit
pub const MONT: i32 = -1044; // 2^16 mod q, signed
pub const R_MOD_Q: u32 = 2285; // 2^16 mod q, unsigned
pub const BARRETT_V: u32 = 20159; // ((1<<26) + q/2) / q
pub const INV_NTT_SCALE: u32 = 3303; // 128^-1 mod q

const Q_I32: i32 = 3329;

// Normal-domain zetas: Zetas[i] = 17^BitRev7(i) mod q, i = 1..127. Index 0 is
// unused. The Montgomery representation (zeta * 2^16 mod q, signed) of this
// table is exactly the published Kyber zetas[] table.
pub const Zetas: [128]u16 = [_]u16{
    0, 1729, 2580, 3289, 2642, 630, 1897, 848,
    1062, 1919, 193, 797, 2786, 3260, 569, 1746,
    296, 2447, 1339, 1476, 3046, 56, 2240, 1333,
    1426, 2094, 535, 2882, 2393, 2879, 1974, 821,
    289, 331, 3253, 1756, 1197, 2304, 2277, 2055,
    650, 1977, 2513, 632, 2865, 33, 1320, 1915,
    2319, 1435, 807, 452, 1438, 2868, 1534, 2402,
    2647, 2617, 1481, 648, 2474, 3110, 1227, 910,
    17, 2761, 583, 2649, 1637, 723, 2288, 1100,
    1409, 2662, 3281, 233, 756, 2156, 3015, 3050,
    1703, 1651, 2789, 1789, 1847, 952, 1461, 2687,
    939, 2308, 2437, 2388, 733, 2337, 268, 641,
    1584, 2298, 2037, 3220, 375, 2549, 2090, 1645,
    1063, 319, 2773, 757, 2099, 561, 2466, 2594,
    2804, 1092, 403, 1026, 1143, 2150, 2775, 886,
    1722, 1212, 1874, 1029, 2110, 2935, 885, 2154,
};

pub const Poly = [N]u16;

// Maximum-size polynomial vector (k = 4). Callers use the first `params.k`
// entries.
pub const PolyVec = [MAX_K]Poly;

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
    var d: u32 = s -% Q;
    var mask: u32 = 0 -% (d >> 31);
    return (s & mask) | (d & ~mask);
}

// Branchless canonical subtract: assumes a,b < q; returns (a-b) mod q.
fn subQ(a: u32, b: u32) u32 {
    var d: u32 = a -% b;
    var borrow: u32 = d >> 31;
    return d +% (borrow *% Q);
}

// Canonical multiply: assumes a,b < q (product < q^2 < 2^32).
fn mulQ(a: u32, b: u32) u32 {
    var p: u32 = a *% b;
    return p % Q;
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

// Incomplete 7-layer forward NTT (FIPS 203 Algorithm 9): len = 128, 64, ..., 2.
pub fn ntt(a: *Poly) void {
    var k: usize = 1;
    var len: usize = 128;
    while (len >= 2) : (len >>= 1) {
        var start: usize = 0;
        while (start < N) : (start += 2 * len) {
            var zeta: u32 = @intCast(u32, Zetas[k]);
            k += 1;
            var j: usize = start;
            while (j < start + len) : (j += 1) {
                var x: u32 = @intCast(u32, a[j]);
                var t: u32 = mulQ(zeta, @intCast(u32, a[j + len]));
                a[j] = @intCast(u16, addQ(x, t));
                a[j + len] = @intCast(u16, subQ(x, t));
            }
        }
    }
}

// Incomplete 7-layer inverse NTT (FIPS 203 Algorithm 10): len = 2, 4, ..., 128
// then multiply every coefficient by 128^-1 mod q.
pub fn invNtt(a: *Poly) void {
    var k: usize = 127;
    var len: usize = 2;
    while (len <= 128) : (len <<= 1) {
        var start: usize = 0;
        while (start < N) : (start += 2 * len) {
            var zeta: u32 = @intCast(u32, Zetas[k]);
            k -= 1;
            var j: usize = start;
            while (j < start + len) : (j += 1) {
                var t: u32 = @intCast(u32, a[j]);
                var u: u32 = @intCast(u32, a[j + len]);
                a[j] = @intCast(u16, addQ(t, u));
                a[j + len] = @intCast(u16, mulQ(zeta, subQ(u, t)));
            }
        }
    }
    var i: usize = 0;
    while (i < N) : (i += 1) {
        a[i] = @intCast(u16, mulQ(@intCast(u32, a[i]), INV_NTT_SCALE));
    }
}

// Base-case multiplication of two NTT-domain polynomial pairs, using the
// reference basemul layout: pairs (4i,4i+1) with zeta[64+i], pairs
// (4i+2,4i+3) with -zeta[64+i].
fn basemul(r: *Poly, a: *const Poly, b: *const Poly, off: usize, z: u32) void {
    var a0: u32 = @intCast(u32, a[off]);
    var a1: u32 = @intCast(u32, a[off + 1]);
    var b0: u32 = @intCast(u32, b[off]);
    var b1: u32 = @intCast(u32, b[off + 1]);
    r[off] = @intCast(u16, addQ(mulQ(a0, b0), mulQ(z, mulQ(a1, b1))));
    r[off + 1] = @intCast(u16, addQ(mulQ(a0, b1), mulQ(a1, b0)));
}

// Pointwise NTT-domain multiply: r = a o b (does not run the NTT). Inputs and
// output are in the 7-layer incomplete NTT domain.
pub fn polyMulNtt(r: *Poly, a: *const Poly, b: *const Poly) void {
    var i: usize = 0;
    while (i < 64) : (i += 1) {
        var z: u32 = @intCast(u32, Zetas[64 + i]);
        basemul(r, a, b, i * 4, z);
        basemul(r, a, b, i * 4 + 2, subQ(0, z));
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
        if (d1 < Q) {
            a[j] = @intCast(u16, d1);
            j += 1;
        }
        if (j < N and d2 < Q) {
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
    var rounded: u32 = (x << d) + (Q / 2);
    var c: u32 = rounded / Q;
    return c & (scale - 1);
}

// Decompress_d(y) = round(q * y / 2^d) (FIPS 203 Section 4.2).
pub fn decompress(y: u32, d: u32) u32 {
    var one: u32 = 1;
    var rounded: u32 = y * Q + (one << (d - 1));
    return rounded >> d;
}

// Reference Barrett reduction for an int16-range input.
pub fn barrettReduce(a: i32) i32 {
    var va: i32 = @intCast(i32, BARRETT_V) * a;
    var t: i32 = va >> 26;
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
