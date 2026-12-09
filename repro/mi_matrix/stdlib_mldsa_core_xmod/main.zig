// stdlib_mldsa_core_xmod — STDLIB std_mldsa core (Task 5) fixture.
//
// std_mldsa.zig is a PURE Z98 module implementing the FIPS 204 ML-DSA algebra
// primitives shared by sign and verify: q=8380417 (2^23 - 2^13 + 1) / n=256
// constants, the full 8-layer NTT and its inverse over the FIPS Appendix B
// zetas, pointwise NTT multiplication, Power2Round, Decompose/HighBits/LowBits,
// MakeHint/UseHint, and HintBitUnpack (with the malformed-input rejections).
// The three parameter sets (44/65/87) are pinned; signature verification and
// sampling are Task 6.
//
// GREEN (contract): deterministic byte-exact stdout `mldsa core ok\n` (RUNRC=0).
// A mismatch increments g_fail and calls @panic. The zeta table is validated
// independently here as 1753^BitRev8(k) mod q for every k=1..255; NTT
// multiplication is checked against a schoolbook negacyclic convolution
// (x^256 + 1). Rounding/hint expected values were generated from an
// independent FIPS 204 reference.
const std = @import("std");
const ml = @import("std_mldsa.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn eqPoly(a: *const ml.Poly, b: *const ml.Poly) bool {
    var i: usize = 0;
    while (i < ml.N) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn fillPattern(a: *ml.Poly, mul: i32, add: i32) void {
    var i: usize = 0;
    while (i < ml.N) : (i += 1) {
        a[i] = ml.modQ(mul * @intCast(i32, i) + add);
    }
}

fn bitrev8(x: u32) u32 {
    var r: u32 = 0;
    var i: u32 = 0;
    while (i < 8) : (i += 1) {
        r = (r << 1) | ((x >> i) & 1);
    }
    return r;
}

fn powmod(base: i32, e: u32) i32 {
    var r: i32 = 1;
    var b: i32 = base;
    var n: u32 = e;
    while (n > 0) : (n >>= 1) {
        if ((n & 1) != 0) r = ml.mulModQ(r, b);
        b = ml.mulModQ(b, b);
    }
    return r;
}

fn checkParams() void {
    ck(ml.N == 256, "n");
    ck(ml.Q == 8380417, "q");
    ck(ml.Q == (1 << 23) - (1 << 13) + 1, "q shape");
    ck(ml.D == 13, "d");
    ck(ml.INV_N == 8347681, "inv n");
    ck(ml.ZETA == 1753, "zeta");
    ck(@sizeOf(ml.Poly) == 1024, "poly size");

    ck(ml.mldsa44.k == 4 and ml.mldsa44.l == 4 and ml.mldsa44.eta == 2, "44 dims");
    ck(ml.mldsa44.tau == 39 and ml.mldsa44.beta == 78 and ml.mldsa44.omega == 80, "44 bound");
    ck(ml.mldsa44.gamma1 == 131072 and ml.mldsa44.gamma2 == 95232, "44 gamma");
    ck(ml.mldsa44.challenge_bytes == 32, "44 c");
    ck(ml.mldsa44.pk_bytes == 1312 and ml.mldsa44.sig_bytes == 2420, "44 sizes");

    ck(ml.mldsa65.k == 6 and ml.mldsa65.l == 5 and ml.mldsa65.eta == 4, "65 dims");
    ck(ml.mldsa65.tau == 49 and ml.mldsa65.beta == 196 and ml.mldsa65.omega == 55, "65 bound");
    ck(ml.mldsa65.gamma1 == 524288 and ml.mldsa65.gamma2 == 261888, "65 gamma");
    ck(ml.mldsa65.challenge_bytes == 48, "65 c");
    ck(ml.mldsa65.pk_bytes == 1952 and ml.mldsa65.sig_bytes == 3309, "65 sizes");

    ck(ml.mldsa87.k == 8 and ml.mldsa87.l == 7 and ml.mldsa87.eta == 2, "87 dims");
    ck(ml.mldsa87.tau == 60 and ml.mldsa87.beta == 120 and ml.mldsa87.omega == 75, "87 bound");
    ck(ml.mldsa87.gamma1 == 524288 and ml.mldsa87.gamma2 == 261888, "87 gamma");
    ck(ml.mldsa87.challenge_bytes == 64, "87 c");
    ck(ml.mldsa87.pk_bytes == 2592 and ml.mldsa87.sig_bytes == 4627, "87 sizes");
}

fn checkZetas() void {
    ck(ml.Zetas[0] == 0, "zeta0");
    var k: usize = 1;
    while (k < 256) : (k += 1) {
        ck(ml.Zetas[k] == powmod(ml.ZETA, bitrev8(@intCast(u32, k))), "zeta table");
    }
}

fn checkNttRoundTrip(tag: i32) void {
    var orig: ml.Poly = undefined;
    var p: ml.Poly = undefined;
    fillPattern(&orig, tag * 7 + 3, tag * 11 + 5);
    var i: usize = 0;
    while (i < ml.N) : (i += 1) p[i] = orig[i];

    ml.ntt(&p);
    ml.invNtt(&p);
    ck(eqPoly(&p, &orig), "ntt roundtrip");
}

fn checkNttMul() void {
    var f: ml.Poly = undefined;
    var g: ml.Poly = undefined;
    fillPattern(&f, 9, 3);
    fillPattern(&g, 13, 5);

    // Schoolbook product in Z_q[X]/(X^256 + 1).
    var want: ml.Poly = undefined;
    ml.polyZero(&want);
    var i: usize = 0;
    while (i < ml.N) : (i += 1) {
        var j: usize = 0;
        while (j < ml.N) : (j += 1) {
            var prod: i32 = ml.mulModQ(f[i], g[j]);
            var k: usize = i + j;
            if (k < ml.N) {
                want[k] = ml.modQ(want[k] + prod);
            } else {
                want[k - ml.N] = ml.modQ(want[k - ml.N] - prod);
            }
        }
    }

    var nf: ml.Poly = undefined;
    var ng: ml.Poly = undefined;
    var r: ml.Poly = undefined;
    var a: usize = 0;
    while (a < ml.N) : (a += 1) {
        nf[a] = f[a];
        ng[a] = g[a];
    }
    ml.ntt(&nf);
    ml.ntt(&ng);
    ml.polyMulNtt(&r, &nf, &ng);
    ml.invNtt(&r);
    ck(eqPoly(&r, &want), "ntt multiply negacyclic");
}

fn ckRound(got: ml.Round, hi: i32, lo: i32, what: []const u8) void {
    ck(got.hi == hi and got.lo == lo, what);
}

fn checkRounding() void {
    // Power2Round (d = 13).
    ckRound(ml.power2Round(0), 0, 0, "p2r 0");
    ckRound(ml.power2Round(1), 0, 1, "p2r 1");
    ckRound(ml.power2Round(4095), 0, 4095, "p2r 4095");
    ckRound(ml.power2Round(4096), 0, 4096, "p2r 4096");
    ckRound(ml.power2Round(4097), 1, -4095, "p2r 4097");
    ckRound(ml.power2Round(8191), 1, -1, "p2r 8191");
    ckRound(ml.power2Round(8192), 1, 0, "p2r 8192");
    ckRound(ml.power2Round(524287), 64, -1, "p2r mid low");
    ckRound(ml.power2Round(524288), 64, 0, "p2r mid");
    ckRound(ml.power2Round(524289), 64, 1, "p2r mid high");
    ckRound(ml.power2Round(8376320), 1022, 4096, "p2r top boundary");
    ckRound(ml.power2Round(8376321), 1023, -4095, "p2r top");
    ckRound(ml.power2Round(8380415), 1023, -1, "p2r q-2");
    ckRound(ml.power2Round(8380416), 1023, 0, "p2r q-1");

    var g88: i32 = (ml.Q - 1) / 88;
    var g32: i32 = (ml.Q - 1) / 32;
    ck(g88 == 95232 and g32 == 261888, "gamma2");

    // Decompose / HighBits / LowBits for gamma2 = (q-1)/88 (alpha = 190464).
    ckRound(ml.decompose(0, g88), 0, 0, "dec88 0");
    ckRound(ml.decompose(1, g88), 0, 1, "dec88 1");
    ckRound(ml.decompose(95231, g88), 0, 95231, "dec88 g-1");
    ckRound(ml.decompose(95232, g88), 0, 95232, "dec88 g");
    ckRound(ml.decompose(95233, g88), 1, -95231, "dec88 g+1");
    ckRound(ml.decompose(190463, g88), 1, -1, "dec88 a-1");
    ckRound(ml.decompose(190464, g88), 1, 0, "dec88 a");
    ckRound(ml.decompose(190465, g88), 1, 1, "dec88 a+1");
    ckRound(ml.decompose(8285183, g88), 43, 95231, "dec88 top lo");
    ckRound(ml.decompose(8285184, g88), 43, 95232, "dec88 top");
    ckRound(ml.decompose(8380415, g88), 0, -2, "dec88 q-2");
    ckRound(ml.decompose(8380416, g88), 0, -1, "dec88 q-1");

    // Decompose for gamma2 = (q-1)/32 (alpha = 523776).
    ckRound(ml.decompose(0, g32), 0, 0, "dec32 0");
    ckRound(ml.decompose(1, g32), 0, 1, "dec32 1");
    ckRound(ml.decompose(261887, g32), 0, 261887, "dec32 g-1");
    ckRound(ml.decompose(261888, g32), 0, 261888, "dec32 g");
    ckRound(ml.decompose(261889, g32), 1, -261887, "dec32 g+1");
    ckRound(ml.decompose(523775, g32), 1, -1, "dec32 a-1");
    ckRound(ml.decompose(523776, g32), 1, 0, "dec32 a");
    ckRound(ml.decompose(523777, g32), 1, 1, "dec32 a+1");
    ckRound(ml.decompose(8118527, g32), 15, 261887, "dec32 top lo");
    ckRound(ml.decompose(8118528, g32), 15, 261888, "dec32 top");
    ckRound(ml.decompose(8380416, g32), 0, -1, "dec32 q-1");

    ck(ml.highBits(190464, g88) == 1, "highbits");
    ck(ml.lowBits(190465, g88) == 1, "lowbits");

    // UseHint wraps modulo m = (q-1)/(2*gamma2) = 44 or 16.
    ck(ml.useHint(0, 5, g88) == 0, "usehint h0");
    ck(ml.useHint(1, 5, g88) == 1, "usehint pos");
    ck(ml.useHint(1, 0, g88) == 43, "usehint wrap low");
    ck(ml.useHint(1, 8380416, g88) == 43, "usehint wrap high");
    ck(ml.useHint(1, 261888, g88) == 2, "usehint g88 2");
    ck(ml.useHint(0, 5, g32) == 0, "usehint32 h0");
    ck(ml.useHint(1, 5, g32) == 1, "usehint32 pos");
    ck(ml.useHint(1, 0, g32) == 15, "usehint32 wrap low");
    ck(ml.useHint(1, 8380416, g32) == 15, "usehint32 wrap high");

    // MakeHint: a large positive z shifts the high bits, a +-1 does not.
    ck(ml.makeHint(1, 5, g88) == 0, "makehint small");
    ck(ml.makeHint(-1, 5, g88) == 0, "makehint small neg");
    ck(ml.makeHint(100000, 5, g88) == 1, "makehint big");
    ck(ml.makeHint(1, 190463, g88) == 0, "makehint boundary");
    ck(ml.makeHint(1, 0, g88) == 0, "makehint zero");
}

fn zeroHintBuf(y: []u8) void {
    var i: usize = 0;
    while (i < y.len) : (i += 1) y[i] = 0;
}

fn expectBadHint(y: []const u8, k: usize, omega: usize) void {
    var h: [ml.MLDSA_MAX_K * ml.N]u8 = undefined;
    var bad: bool = false;
    ml.hintBitUnpack(h[0..k * ml.N], y, k, omega) catch {
        bad = true;
    };
    ck(bad, "expected malformed hint");
}

fn checkHints() void {
    var h: [ml.MLDSA_MAX_K * ml.N]u8 = undefined;
    var y: [ml.MAX_OMEGA + ml.MLDSA_MAX_K]u8 = undefined;
    var k: usize = 4;
    var omega: usize = 80;

    // Valid: poly0 = {5}, poly1 = {}, poly2 = {10,20}, poly3 = {200}.
    zeroHintBuf(y[0..omega + k]);
    y[0] = 5;
    y[1] = 10;
    y[2] = 20;
    y[3] = 200;
    y[omega + 0] = 1;
    y[omega + 1] = 1;
    y[omega + 2] = 3;
    y[omega + 3] = 4;
    ml.hintBitUnpack(h[0..k * ml.N], y[0..omega + k], k, omega) catch {
        g_fail += 1;
        @panic("hint valid rejected");
    };
    ck(h[0 * ml.N + 5] == 1 and h[0 * ml.N + 6] == 0, "hint p0");
    ck(h[1 * ml.N + 5] == 0 and h[1 * ml.N + 200] == 0, "hint p1 empty");
    ck(h[2 * ml.N + 10] == 1 and h[2 * ml.N + 20] == 1 and h[2 * ml.N + 0] == 0, "hint p2");
    ck(h[3 * ml.N + 200] == 1 and h[3 * ml.N + 10] == 0, "hint p3");

    var i: usize = 0;
    var total: u32 = 0;
    while (i < k * ml.N) : (i += 1) total += @intCast(u32, h[i]);
    ck(total == 4, "hint total");

    // Malformed: cumulative count exceeds omega.
    zeroHintBuf(y[0..omega + k]);
    y[omega + 0] = 81;
    expectBadHint(y[0..omega + k], k, omega);

    // Malformed: cumulative count decreases.
    zeroHintBuf(y[0..omega + k]);
    y[0] = 5;
    y[1] = 6;
    y[omega + 0] = 2;
    y[omega + 1] = 1;
    expectBadHint(y[0..omega + k], k, omega);

    // Malformed: indices within one polynomial are not strictly increasing.
    zeroHintBuf(y[0..omega + k]);
    y[0] = 5;
    y[1] = 5;
    y[omega + 0] = 2;
    expectBadHint(y[0..omega + k], k, omega);

    // Malformed: unused index bytes after the last used one are nonzero.
    zeroHintBuf(y[0..omega + k]);
    y[0] = 5;
    y[1] = 7;
    y[omega + 0] = 1;
    expectBadHint(y[0..omega + k], k, omega);

    // Malformed: wrong encoded length.
    zeroHintBuf(y[0..omega + k]);
    expectBadHint(y[0..omega + k - 1], k, omega);

    // Norm bound helper: inside/outside the gamma1-beta window.
    var z: ml.Poly = undefined;
    ml.polyZero(&z);
    z[0] = 130000;
    z[1] = -130000;
    ck(ml.polyChkNorm(&z, 131072), "norm in");
    z[255] = 131072;
    ck(!ml.polyChkNorm(&z, 131072), "norm out");
}

pub fn main() void {
    checkParams();
    checkZetas();

    checkNttRoundTrip(ml.mldsa44.k);
    checkNttRoundTrip(ml.mldsa65.k);
    checkNttRoundTrip(ml.mldsa87.k);
    checkNttMul();

    checkRounding();
    checkHints();

    if (g_fail == 0) {
        std.io.write("mldsa core ok\n");
    } else {
        std.io.write("mldsa core FAIL\n");
    }
}
