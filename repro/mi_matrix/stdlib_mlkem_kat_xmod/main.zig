// stdlib_mlkem_kat_xmod — STDLIB std_mlkem ML-KEM KEM (Task 3) fixture.
//
// std_mlkem.zig now implements FIPS 203 keygen / K-PKE / encaps / decaps with
// the FO transform. This fixture drives the deterministic KAT entry points with
// the committed NIST ACVP subset in std_pq_test.mlkemKats(), asserts the
// ACVP shared secrets and exact ek/dk/ct/ss sizes, plus keygen output
// commitments, then exercises 1000 randomized public-API round-trips and
// malformed-ciphertext implicit rejection (J(z||ct) fallback, no crash).
//
// The keygen KAT `expected` is SHA3-256(ek) || SHA3-256(dk) over the ACVP
// expected key pair; encaps/decaps `expected` are the raw ACVP bytes. Provenance
// is recorded in NOTES.md.
//
// GREEN (contract): deterministic byte-exact stdout `mlkem kat ok\n` (RUNRC=0).
// A mismatch increments g_fail and calls @panic.
const std = @import("std");
const ml = @import("std_mlkem.zig");
const pq = @import("std_pq_test.zig");
const shake = @import("std_shake.zig");
const rand = @import("std_rand.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn nameIs(got: []const u8, want: []const u8) bool {
    return eq(got, want);
}

fn findKat(name: []const u8) pq.PqKat {
    var kats = pq.mlkemKats();
    var i: usize = 0;
    while (i < kats.len) : (i += 1) {
        if (nameIs(kats[i].name, name)) return kats[i];
    }
    @panic("missing mlkem kat");
    return kats[0];
}

fn ekLen(p: ml.MlKemParams) usize {
    return @intCast(usize, p.ek_bytes);
}

fn dkLen(p: ml.MlKemParams) usize {
    return @intCast(usize, p.dk_bytes);
}

fn ctLen(p: ml.MlKemParams) usize {
    return @intCast(usize, p.ct_bytes);
}

fn checkSizes(p: ml.MlKemParams) void {
    ck(@intCast(u32, @sizeOf(ml.Poly)) == 512, "poly size");
    ck(p.ek_bytes == 32 * (12 * p.k + 1), "ek formula");
    ck(p.dk_bytes == 768 * p.k + 96, "dk formula");
    ck(p.ct_bytes == 32 * (p.du * p.k + p.dv), "ct formula");
}

fn checkKeygen(name: []const u8, p: ml.MlKemParams) void {
    var k = findKat(name);
    ck(k.input.len == 64, "keygen input len");
    ck(k.expected.len == 64, "keygen expected len");

    var d: [32]u8 = undefined;
    var z: [32]u8 = undefined;
    var i: usize = 0;
    while (i < 32) : (i += 1) {
        d[i] = k.input[i];
        z[i] = k.input[32 + i];
    }

    var ek: [1568]u8 = undefined;
    var dk: [3168]u8 = undefined;
    ml.mlkemKeygenInternal(p, &d, &z, ek[0..ekLen(p)], dk[0..dkLen(p)]) catch {
        ck(false, "keygen internal");
        return;
    };

    ck(ekLen(p) == 32 * (@intCast(usize, p.k) * 12 + 1), "ek size");
    ck(dkLen(p) == 768 * @intCast(usize, p.k) + 96, "dk size");

    var hek: [32]u8 = undefined;
    var hdk: [32]u8 = undefined;
    shake.sha3_256(ek[0..ekLen(p)], &hek);
    shake.sha3_256(dk[0..dkLen(p)], &hdk);
    ck(eq(hek[0..], k.expected[0..32]), name);
    ck(eq(hdk[0..], k.expected[32..64]), name);
}

fn checkEncaps(name: []const u8, p: ml.MlKemParams) void {
    var k = findKat(name);
    var elen = ekLen(p);
    var clen = ctLen(p);
    ck(k.input.len == elen + 32, "encaps input len");
    ck(k.expected.len == clen + 32, "encaps expected len");

    var ek: [1568]u8 = undefined;
    var m: [32]u8 = undefined;
    var i: usize = 0;
    while (i < elen) : (i += 1) ek[i] = k.input[i];
    i = 0;
    while (i < 32) : (i += 1) m[i] = k.input[elen + i];

    var ct: [1568]u8 = undefined;
    var ss: [32]u8 = undefined;
    ck(ml.mlkemEncapsInternal(ek[0..elen], &m, ct[0..clen], &ss), "encaps ok");
    ck(eq(ct[0..clen], k.expected[0..clen]), name);
    ck(eq(ss[0..], k.expected[clen .. clen + 32]), name);
}

fn checkDecaps(name: []const u8, p: ml.MlKemParams) void {
    var k = findKat(name);
    var dlen = dkLen(p);
    var clen = ctLen(p);
    ck(k.input.len == dlen + clen, "decaps input len");
    ck(k.expected.len == 32, "decaps expected len");

    var dk: [3168]u8 = undefined;
    var ct: [1568]u8 = undefined;
    var i: usize = 0;
    while (i < dlen) : (i += 1) dk[i] = k.input[i];
    i = 0;
    while (i < clen) : (i += 1) ct[i] = k.input[dlen + i];

    var ss: [32]u8 = undefined;
    ml.mlkemDecapsInternal(dk[0..dlen], ct[0..clen], &ss);
    ck(eq(ss[0..], k.expected[0..32]), name);
}

fn roundTrips() void {
    var rng = rand.xoshiroInit(0x9e3779b97f4a7c15);
    var iter: usize = 0;
    while (iter < 1000) : (iter += 1) {
        var which: usize = iter % 3;
        var p: ml.MlKemParams = ml.mlkem768;
        if (which == 0) p = ml.mlkem512;
        if (which == 2) p = ml.mlkem1024;

        var ek: [1568]u8 = undefined;
        var dk: [3168]u8 = undefined;
        var ct: [1568]u8 = undefined;
        var a: [32]u8 = undefined;
        var b: [32]u8 = undefined;
        ml.mlkemKeygen(p, &rng, ek[0..ekLen(p)], dk[0..dkLen(p)]) catch {
            ck(false, "random keygen");
            return;
        };
        ml.mlkemEncaps(p, ek[0..ekLen(p)], &rng, ct[0..ctLen(p)], &a) catch {
            ck(false, "random encaps");
            return;
        };
        ml.mlkemDecaps(p, dk[0..dkLen(p)], ct[0..ctLen(p)], &b) catch {
            ck(false, "random decaps");
            return;
        };
        ck(eq(a[0..], b[0..]), "roundtrip ss");
    }
}

fn implicitRejection(p: ml.MlKemParams, tag: u8) void {
    var d: [32]u8 = undefined;
    var z: [32]u8 = undefined;
    var m: [32]u8 = undefined;
    var i: usize = 0;
    while (i < 32) : (i += 1) {
        d[i] = @intCast(u8, i + tag);
        z[i] = @intCast(u8, 0x80 + i + tag);
        m[i] = @intCast(u8, 0x40 + i);
    }

    var ek: [1568]u8 = undefined;
    var dk: [3168]u8 = undefined;
    var ct: [1568]u8 = undefined;
    var ss: [32]u8 = undefined;
    ml.mlkemKeygenInternal(p, &d, &z, ek[0..ekLen(p)], dk[0..dkLen(p)]) catch {
        ck(false, "keygen internal");
        return;
    };
    ck(ml.mlkemEncapsInternal(ek[0..ekLen(p)], &m, ct[0..ctLen(p)], &ss), "ir encaps");

    // Flip one ciphertext byte (valid length, malformed contents).
    var bad: [1568]u8 = undefined;
    i = 0;
    while (i < ctLen(p)) : (i += 1) bad[i] = ct[i];
    bad[0] = bad[0] ^ 0x01;

    var rej: [32]u8 = undefined;
    ml.mlkemDecapsInternal(dk[0..dkLen(p)], bad[0..ctLen(p)], &rej);
    ck(!eq(ss[0..], rej[0..]), "implicit reject differs");

    // Fallback must equal J(z || c) = SHAKE256(z || c, 32).
    var k: usize = @intCast(usize, p.k);
    var zoff: usize = 768 * k + 64;
    var jbuf: [2080]u8 = undefined;
    i = 0;
    while (i < 32) : (i += 1) jbuf[i] = dk[zoff + i];
    i = 0;
    while (i < ctLen(p)) : (i += 1) jbuf[32 + i] = bad[i];
    var want: [32]u8 = undefined;
    shake.shake256(jbuf[0 .. 32 + ctLen(p)], want[0..]);
    ck(eq(rej[0..], want[0..]), "implicit reject J(z||ct)");

    // Decapsulation is deterministic on the malformed input.
    var rej2: [32]u8 = undefined;
    ml.mlkemDecapsInternal(dk[0..dkLen(p)], bad[0..ctLen(p)], &rej2);
    ck(eq(rej[0..], rej2[0..]), "implicit reject deterministic");
}

pub fn main() void {
    checkSizes(ml.mlkem512);
    checkSizes(ml.mlkem768);
    checkSizes(ml.mlkem1024);
    ck(pq.mlkemKats().len == 9, "mlkem kat count");

    checkKeygen("mlkem512-keygen", ml.mlkem512);
    checkKeygen("mlkem768-keygen", ml.mlkem768);
    checkKeygen("mlkem1024-keygen", ml.mlkem1024);
    checkEncaps("mlkem512-encaps", ml.mlkem512);
    checkEncaps("mlkem768-encaps", ml.mlkem768);
    checkEncaps("mlkem1024-encaps", ml.mlkem1024);
    checkDecaps("mlkem512-decaps", ml.mlkem512);
    checkDecaps("mlkem768-decaps", ml.mlkem768);
    checkDecaps("mlkem1024-decaps", ml.mlkem1024);

    roundTrips();

    implicitRejection(ml.mlkem512, 1);
    implicitRejection(ml.mlkem768, 2);
    implicitRejection(ml.mlkem1024, 3);

    if (g_fail == 0) {
        std.io.write("mlkem kat ok\n");
    } else {
        std.io.write("mlkem kat FAIL\n");
    }
}
