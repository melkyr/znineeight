// stdlib_shake_kat_xmod — STDLIB std_shake (L5) SHAKE/SHA3 KAT fixture.
//
// std_shake.zig is a PURE (no imports, no allocation) Z98 module. This fixture
// imports it by module basename and checks the committed vectors in
// std_pq_test.shakeKats(): SHAKE128/256 streaming and one-shot, SHA3-256/512,
// empty/one-byte/block-boundary/long-XOF inputs, chunked absorb and continued
// XOF squeeze, and the 32-bit interleaved Keccak-f[1600] state layout.
//
// GREEN (contract): deterministic byte-exact stdout `shake kat ok\n` (RUNRC=0).
// A mismatch increments g_fail and calls @panic.
const std = @import("std");
const shake = @import("std_shake.zig");
const pq = @import("std_pq_test.zig");

var g_fail: u32 = 0;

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

fn ckBytes(got: []const u8, want: []const u8, what: []const u8) void {
    ck(got.len == want.len, what);
    var i: usize = 0;
    while (i < got.len) : (i += 1) {
        ck(got[i] == want[i], what);
    }
}

fn findKat(name: []const u8) pq.PqKat {
    var kats = pq.shakeKats();
    var i: usize = 0;
    while (i < kats.len) : (i += 1) {
        if (eqBytes(kats[i].name, name)) return kats[i];
    }
    @panic("missing kat");
    return kats[0];
}

fn checkShake128(name: []const u8) void {
    var k = findKat(name);
    var got: [400]u8 = undefined;

    shake.shake128(k.input, got[0..k.expected.len]);
    ckBytes(got[0..k.expected.len], k.expected, name);

    var s = shake.shake128Init();
    var i: usize = 0;
    while (i < k.input.len) : (i += 1) {
        shake.shake128Update(&s, k.input[i .. i + 1]);
    }
    var g1: [400]u8 = undefined;
    shake.shake128Final(&s, g1[0..k.expected.len]);
    ckBytes(g1[0..k.expected.len], k.expected, name);

    var s2 = shake.shake128Init();
    shake.shake128Update(&s2, k.input);
    var g2: [400]u8 = undefined;
    var first: usize = 7;
    if (first > k.expected.len) first = k.expected.len;
    shake.shake128Final(&s2, g2[0..first]);
    shake.shake128Final(&s2, g2[first..k.expected.len]);
    ckBytes(g2[0..k.expected.len], k.expected, name);
}

fn checkShake256(name: []const u8) void {
    var k = findKat(name);
    var got: [400]u8 = undefined;

    shake.shake256(k.input, got[0..k.expected.len]);
    ckBytes(got[0..k.expected.len], k.expected, name);

    var s = shake.shake256Init();
    var i: usize = 0;
    while (i < k.input.len) {
        var end: usize = i + 7;
        if (end > k.input.len) end = k.input.len;
        shake.shake256Update(&s, k.input[i..end]);
        i = end;
    }
    var g1: [400]u8 = undefined;
    shake.shake256Final(&s, g1[0..k.expected.len]);
    ckBytes(g1[0..k.expected.len], k.expected, name);

    var s2 = shake.shake256Init();
    shake.shake256Update(&s2, k.input);
    var g2: [400]u8 = undefined;
    var first: usize = 9;
    if (first > k.expected.len) first = k.expected.len;
    shake.shake256Final(&s2, g2[0..first]);
    shake.shake256Final(&s2, g2[first..k.expected.len]);
    ckBytes(g2[0..k.expected.len], k.expected, name);
}

fn checkSha3_256(name: []const u8) void {
    var k = findKat(name);
    var got: [32]u8 = undefined;

    shake.sha3_256(k.input, &got);
    ckBytes(got[0..], k.expected, name);

    var s = shake.sha3_256Init();
    var i: usize = 0;
    while (i < k.input.len) : (i += 1) {
        shake.sha3_256Update(&s, k.input[i .. i + 1]);
    }
    var g1: [32]u8 = undefined;
    shake.sha3_256Final(&s, &g1);
    ckBytes(g1[0..], k.expected, name);
}

fn checkSha3_512(name: []const u8) void {
    var k = findKat(name);
    var got: [64]u8 = undefined;

    shake.sha3_512(k.input, &got);
    ckBytes(got[0..], k.expected, name);

    var s = shake.sha3_512Init();
    var i: usize = 0;
    while (i < k.input.len) {
        var end: usize = i + 13;
        if (end > k.input.len) end = k.input.len;
        shake.sha3_512Update(&s, k.input[i..end]);
        i = end;
    }
    var g1: [64]u8 = undefined;
    shake.sha3_512Final(&s, &g1);
    ckBytes(g1[0..], k.expected, name);
}

fn checkKeccakZero() void {
    var k = findKat("keccak-f1600-zero");
    ck(pq.shakeKats().len == 16, "shake kat count");
    ck(@sizeOf(shake.State) == 200, "state size");
    ck(@alignOf(shake.State) == 4, "state align");
    ck(@sizeOf(u32) == 4, "u32 size");

    var st: shake.State = undefined;
    var i: usize = 0;
    while (i < 50) : (i += 1) st[i] = 0;
    shake.keccakF1600(&st);

    var got: [200]u8 = undefined;
    i = 0;
    while (i < 50) : (i += 1) {
        got[i * 4] = @intCast(u8, st[i] & 0xFF);
        got[i * 4 + 1] = @intCast(u8, (st[i] >> 8) & 0xFF);
        got[i * 4 + 2] = @intCast(u8, (st[i] >> 16) & 0xFF);
        got[i * 4 + 3] = @intCast(u8, (st[i] >> 24) & 0xFF);
    }
    ckBytes(got[0..], k.expected, "keccak-f1600 zero");
}

pub fn main() void {
    checkKeccakZero();

    checkShake128("shake128-empty-32");
    checkShake128("shake128-abc-32");
    checkShake128("shake128-167-32");
    checkShake128("shake128-168-32");
    checkShake128("shake128-169-32");
    checkShake128("shake128-empty-400");

    checkShake256("shake256-empty-64");
    checkShake256("shake256-a-32");
    checkShake256("shake256-136-32");

    checkSha3_256("sha3-256-empty");
    checkSha3_256("sha3-256-abc");
    checkSha3_256("sha3-256-136");

    checkSha3_512("sha3-512-empty");
    checkSha3_512("sha3-512-abc");
    checkSha3_512("sha3-512-72");

    if (g_fail == 0) {
        std.io.write("shake kat ok\n");
    } else {
        std.io.write("shake kat FAIL\n");
    }
}
