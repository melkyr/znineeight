// stdlib_mlkem_core_xmod — STDLIB std_mlkem core (Task 2) fixture.
//
// std_mlkem.zig is a PURE (no imports, no allocation) Z98 module implementing
// the FIPS 203 ML-KEM algebra primitives: q=3329 / n=256 constants, the
// incomplete 7-layer NTT, pointwise base multiplication, CBD sampling,
// SampleNTT rejection sampling, compress/decompress, and the published
// Montgomery/Barrett constants. Keygen/encaps/decaps and KAT entry points are
// Task 3.
//
// GREEN (contract): deterministic byte-exact stdout `mlkem core ok\n` (RUNRC=0).
// A mismatch increments g_fail and calls @panic. Expected values below were
// generated with an independent Python FIPS 203 reference (normal-domain zetas,
// CBD/SampleNTT/compress definitions, and reference Montgomery/Barrett
// reductions); the zeta table was cross-checked against the published Kyber
// zetas[] Montgomery table.
const std = @import("std");
const ml = @import("std_mlkem.zig");
const rand = @import("std_rand.zig");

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

fn fillPattern(a: *ml.Poly, mul: u32, add: u32) void {
    var i: usize = 0;
    while (i < ml.N) : (i += 1) {
        var v: u32 = (@intCast(u32, i) * mul + add) % ml.MLKEM_Q;
        a[i] = @intCast(u16, v);
    }
}

fn addm(a: u32, b: u32) u32 {
    return (a + b) % ml.MLKEM_Q;
}

fn subm(a: u32, b: u32) u32 {
    return (a + ml.MLKEM_Q - b) % ml.MLKEM_Q;
}

fn checkParams() void {
    ck(ml.N == 256, "n");
    ck(ml.MLKEM_Q == 3329, "q");
    ck(@sizeOf(ml.Poly) == 512, "poly size");
    ck(@sizeOf(u16) == 2, "u16 size");

    ck(ml.mlkem512.k == 2 and ml.mlkem512.eta1 == 3 and ml.mlkem512.eta2 == 2, "512 eta");
    ck(ml.mlkem512.du == 10 and ml.mlkem512.dv == 4, "512 d");
    ck(ml.mlkem512.ek_bytes == 800 and ml.mlkem512.dk_bytes == 1632 and ml.mlkem512.ct_bytes == 768, "512 sizes");

    ck(ml.mlkem768.k == 3 and ml.mlkem768.eta1 == 2 and ml.mlkem768.eta2 == 2, "768 eta");
    ck(ml.mlkem768.du == 10 and ml.mlkem768.dv == 4, "768 d");
    ck(ml.mlkem768.ek_bytes == 1184 and ml.mlkem768.dk_bytes == 2400 and ml.mlkem768.ct_bytes == 1088, "768 sizes");

    ck(ml.mlkem1024.k == 4 and ml.mlkem1024.eta1 == 2 and ml.mlkem1024.eta2 == 2, "1024 eta");
    ck(ml.mlkem1024.du == 11 and ml.mlkem1024.dv == 5, "1024 d");
    ck(ml.mlkem1024.ek_bytes == 1568 and ml.mlkem1024.dk_bytes == 3168 and ml.mlkem1024.ct_bytes == 1568, "1024 sizes");
}

fn checkConstants() void {
    ck(ml.QINV == 62209, "qinv");
    ck(ml.QINV_SIGNED == -3327, "qinv signed");
    ck(ml.MONT == -1044, "mont");
    ck(ml.R_MOD_Q == 2285, "r mod q");
    ck(ml.BARRETT_V == 20159, "barrett v");
    ck(ml.INV_NTT_SCALE == 1441, "inv ntt mont scale");
    ck(ml.INV_128 == 3303, "inv128");

    ck(ml.Zetas[1] == -758, "zeta1");
    ck(ml.Zetas[2] == -359, "zeta2");
    ck(ml.Zetas[64] == -1103, "zeta64");
    ck(ml.Zetas[127] == 1628, "zeta127");

    ck(ml.barrettReduce(-3328) == 1, "barrett -3328");
    ck(ml.barrettReduce(-1044) == -1044, "barrett -1044");
    ck(ml.barrettReduce(-1000) == -1000, "barrett -1000");
    ck(ml.barrettReduce(-1) == -1, "barrett -1");
    ck(ml.barrettReduce(0) == 0, "barrett 0");
    ck(ml.barrettReduce(1) == 1, "barrett 1");
    ck(ml.barrettReduce(1234) == 1234, "barrett 1234");
    ck(ml.barrettReduce(1664) == 1664, "barrett 1664");
    ck(ml.barrettReduce(3328) == -1, "barrett 3328");
    ck(ml.barrettReduce(10000) == 13, "barrett 10000");
    ck(ml.barrettReduce(-20000) == -26, "barrett -20000");
    ck(ml.barrettReduce(32767) == -523, "barrett 32767");
    ck(ml.barrettReduce(-32768) == 522, "barrett -32768");

    ck(ml.montgomeryReduce(-3328) == 169, "mont -3328");
    ck(ml.montgomeryReduce(-1044) == 1, "mont -1044");
    ck(ml.montgomeryReduce(-1000) == 779, "mont -1000");
    ck(ml.montgomeryReduce(-1) == -169, "mont -1");
    ck(ml.montgomeryReduce(0) == 0, "mont 0");
    ck(ml.montgomeryReduce(1) == 169, "mont 1");
    ck(ml.montgomeryReduce(1234) == -1181, "mont 1234");
    ck(ml.montgomeryReduce(1664) == 1580, "mont 1664");
    ck(ml.montgomeryReduce(3328) == -169, "mont 3328");
    ck(ml.montgomeryReduce(10000) == -1132, "mont 10000");
    ck(ml.montgomeryReduce(-20000) == -1065, "mont -20000");
    ck(ml.montgomeryReduce(32767) == 1496, "mont 32767");
    ck(ml.montgomeryReduce(-32768) == 1664, "mont -32768");
}

fn checkNttRoundTrip(tag: u32) void {
    var p: ml.Poly = undefined;
    var want: ml.Poly = undefined;
    fillPattern(&p, tag * 7 + 3, tag * 11 + 5);
    // invntt_tomont returns R * NTT^-1, so the round-trip target is f * R.
    var i: usize = 0;
    while (i < ml.N) : (i += 1) {
        var scaled: u32 = (@intCast(u32, p[i]) * ml.R_MOD_Q) % ml.MLKEM_Q;
        want[i] = @intCast(u16, scaled);
    }

    ml.ntt(&p);
    ml.invNtt(&p);
    ck(eqPoly(&p, &want), "ntt roundtrip");
}

fn checkNttMul() void {
    var f: ml.Poly = undefined;
    var g: ml.Poly = undefined;
    fillPattern(&f, 7, 3);
    fillPattern(&g, 13, 5);

    var want: ml.Poly = undefined;
    ml.polyZero(&want);
    var i: usize = 0;
    while (i < ml.N) : (i += 1) {
        var j: usize = 0;
        while (j < ml.N) : (j += 1) {
            var prod: u32 = (@intCast(u32, f[i]) * @intCast(u32, g[j])) % ml.MLKEM_Q;
            var k: usize = i + j;
            if (k < ml.N) {
                want[k] = @intCast(u16, addm(@intCast(u32, want[k]), prod));
            } else {
                want[k - ml.N] = @intCast(u16, subm(@intCast(u32, want[k - ml.N]), prod));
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

fn checkCbd() void {
    var buf2: [128]u8 = undefined;
    var buf3: [192]u8 = undefined;
    var i: usize = 0;
    while (i < 128) : (i += 1) buf2[i] = @intCast(u8, (i * 37 + 11) & 0xFF);
    i = 0;
    while (i < 192) : (i += 1) buf3[i] = @intCast(u8, (i * 89 + 23) & 0xFF);

    var zero2: [128]u8 = undefined;
    var zero3: [192]u8 = undefined;
    var ff2: [128]u8 = undefined;
    var ff3: [192]u8 = undefined;
    i = 0;
    while (i < 192) : (i += 1) {
        zero3[i] = 0;
        ff3[i] = 0xFF;
        if (i < 128) {
            zero2[i] = 0;
            ff2[i] = 0xFF;
        }
    }

    var p: ml.Poly = undefined;

    ml.cbd(&p, zero2[0..], 2);
    i = 0;
    while (i < ml.N) : (i += 1) ck(p[i] == 0, "cbd eta2 zero");
    ml.cbd(&p, ff2[0..], 2);
    i = 0;
    while (i < ml.N) : (i += 1) ck(p[i] == 0, "cbd eta2 ff");
    ml.cbd(&p, zero3[0..], 3);
    i = 0;
    while (i < ml.N) : (i += 1) ck(p[i] == 0, "cbd eta3 zero");
    ml.cbd(&p, ff3[0..], 3);
    i = 0;
    while (i < ml.N) : (i += 1) ck(p[i] == 0, "cbd eta3 ff");

    ml.cbd(&p, buf2[0..], 2);
    ck(p[0] == 1 and p[1] == 0 and p[2] == 0 and p[3] == 2, "cbd eta2 head");
    ck(p[4] == 0 and p[5] == 0 and p[6] == 0 and p[7] == 1, "cbd eta2 head2");
    ck(p[255] == 0, "cbd eta2 tail");

    ml.cbd(&p, buf3[0..], 3);
    ck(p[0] == 2 and p[1] == 0 and p[2] == 2 and p[3] == 3328, "cbd eta3 head");
    ck(p[4] == 0 and p[5] == 3328 and p[6] == 3 and p[7] == 0, "cbd eta3 head2");
    ck(p[255] == 1, "cbd eta3 tail");
}

fn checkParse() void {
    var buf: [900]u8 = undefined;
    var i: usize = 0;
    while (i < 900) : (i += 1) buf[i] = @intCast(u8, (i * 53 + 7) & 0xFF);

    var p: ml.Poly = undefined;
    var res = ml.parse(&p, buf[0..]);
    ck(res.full, "parse full");
    ck(res.consumed == 468, "parse consumed");
    ck(p[0] == 3079 and p[1] == 1811 and p[2] == 2982 and p[3] == 269, "parse head");
    ck(p[4] == 2629 and p[5] == 2807 and p[6] == 2532 and p[7] == 1249, "parse head2");
    ck(p[255] == 332, "parse tail");

    // First group: d1 = 1 + 256*13 = 3329 (rejected), d2 = 0 (accepted).
    // Second group: d1 = 2 (accepted), d2 = 0 (accepted).
    var small = [6]u8{ 0x01, 0x0D, 0x00, 0x02, 0x00, 0x00 };
    var q: ml.Poly = undefined;
    var r2 = ml.parse(&q, small[0..]);
    ck(!r2.full, "parse small not full");
    ck(r2.consumed == 6, "parse small consumed");
    ck(q[0] == 0 and q[1] == 2 and q[2] == 0, "parse rejection order");
}

fn checkCompress() void {
    var d: u32 = 4;
    while (d <= 11) : (d += 1) {
        if (d == 6 or d == 7 or d == 8 or d == 9) continue;
        var one: u32 = 1;
        var lim: u32 = one << d;
        var y: u32 = 0;
        while (y < lim) : (y += 1) {
            var x: u32 = ml.decompress(y, d);
            ck(x < ml.MLKEM_Q, "decompress range");
            ck(ml.compress(x, d) == y, "compress(decompress) id");
            ck(ml.decompress(ml.compress(x, d), d) == x, "decompress fixed point");
        }
    }

    ck(ml.compress(0, 10) == 0 and ml.compress(2, 10) == 1, "compress d10 low");
    ck(ml.compress(1664, 10) == 512 and ml.compress(3328, 10) == 0, "compress d10 high");
    ck(ml.compress(1, 11) == 1 and ml.compress(3328, 11) == 2047, "compress d11");

    ck(ml.decompress(0, 4) == 0, "decompress d4 0");
    ck(ml.decompress(8, 4) == 1665, "decompress d4 mid");
    ck(ml.decompress(16, 5) == 1665, "decompress d5 mid");
    ck(ml.decompress(512, 10) == 1665, "decompress d10 mid");
    ck(ml.decompress(1024, 11) == 1665, "decompress d11 mid");
}

// A deliberately inconsistent parameter struct (k=5 is past MLKEM_MAX_K, eta1=99 is
// not a FIPS 203 value, and ek_bytes=800 belongs to k=2) must be rejected by
// every public entry point before any work, never trapping or writing OOB.
fn checkInvalidParams() void {
    const bad = ml.MlKemParams{
        .k = 5,
        .eta1 = 99,
        .eta2 = 2,
        .du = 10,
        .dv = 4,
        .ek_bytes = 800,
        .dk_bytes = 1632,
        .ct_bytes = 768,
    };

    var rng = rand.xoshiroInit(0x11c0ffee);
    var ek: [1568]u8 = undefined;
    var dk: [3168]u8 = undefined;
    var ct: [1568]u8 = undefined;
    var ss: [32]u8 = undefined;
    var ok: bool = false;

    ml.mlkemKeygen(bad, &rng, ek[0..800], dk[0..1632]) catch {
        ok = true;
    };
    ck(ok, "invalid keygen params rejected");

    ok = false;
    ml.mlkemEncaps(bad, ek[0..800], &rng, ct[0..768], &ss) catch {
        ok = true;
    };
    ck(ok, "invalid encaps params rejected");

    ok = false;
    ml.mlkemDecaps(bad, dk[0..1632], ct[0..768], &ss) catch {
        ok = true;
    };
    ck(ok, "invalid decaps params rejected");

    // The deterministic keygen entry must reject the same struct directly.
    var d: [32]u8 = undefined;
    var z: [32]u8 = undefined;
    var i: usize = 0;
    while (i < 32) : (i += 1) {
        d[i] = 0;
        z[i] = 0;
    }
    ok = false;
    ml.mlkemKeygenInternal(bad, &d, &z, ek[0..800], dk[0..1632]) catch {
        ok = true;
    };
    ck(ok, "invalid keygen internal params rejected");
}

pub fn main() void {
    checkParams();
    checkConstants();

    checkNttRoundTrip(ml.mlkem512.k);
    checkNttRoundTrip(ml.mlkem768.k);
    checkNttRoundTrip(ml.mlkem1024.k);
    checkNttMul();

    checkCbd();
    checkParse();
    checkCompress();
    checkInvalidParams();

    if (g_fail == 0) {
        std.io.write("mlkem core ok\n");
    } else {
        std.io.write("mlkem core FAIL\n");
    }
}
