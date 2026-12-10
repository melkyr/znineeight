// stdlib_slhdsa_kat_xmod — STDLIB std_slhdsa SLH-DSA verify (Task 8) fixture.
//
// Drives `slhdsaVerifyContext` / `slhdsaVerify` with the committed NIST ACVP
// FIPS 205 SLH-DSA sigVer external-pure good vectors in
// std_pq_test.slhdsaKats(): one passing vector for every SHA2/SHAKE set at
// 128/192/256 and s/f. The registry layout is
// pk || ctx_len(1) || ctx || message; expected is the raw signature.
// The fixture also derives wrong-message, wrong-key and wrong-signature cases
// from every good vector, checks empty/non-empty context handling on
// representative vectors, and checks malformed pk/sig/context lengths for all
// twelve parameter sets. All failures must return error.BadSignature without a
// panic.
//
// GREEN (contract): deterministic byte-exact stdout `slhdsa kat ok\n` (RUNRC=0).
// A mismatch increments g_fail and calls @panic.
const std = @import("std");
// Hostile import-order regression: importing ML-DSA first must not influence
// SLH-DSA's top-level constant resolution (D38), even though only ML-DSA's
// constants enter the symbol table here.
const mldsa = @import("std_mldsa.zig");
const slh = @import("std_slhdsa.zig");
const pq = @import("std_pq_test.zig");

const MAX_PK: usize = 2 * slh.MAX_N;
const MAX_MSG: usize = 8192;
const MAX_CTX: usize = 256;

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

fn copy(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[i] = src[i];
}

fn zero(buf: []u8) void {
    var i: usize = 0;
    while (i < buf.len) : (i += 1) buf[i] = 0;
}

fn findKat(name: []const u8) pq.PqKat {
    var kats = pq.slhdsaKats();
    var i: usize = 0;
    while (i < kats.len) : (i += 1) {
        if (eq(kats[i].name, name)) return kats[i];
    }
    @panic("missing slhdsa kat");
    return kats[0];
}

const V = struct {
    name: []const u8,
    params: slh.SlhParams,
};

const vectors = [_]V{
    .{ .name = "slhdsa-sha2-128s-acvp-good", .params = slh.slh_sha2_128s },
    .{ .name = "slhdsa-sha2-128f-acvp-good", .params = slh.slh_sha2_128f },
    .{ .name = "slhdsa-sha2-192s-acvp-good", .params = slh.slh_sha2_192s },
    .{ .name = "slhdsa-sha2-192f-acvp-good", .params = slh.slh_sha2_192f },
    .{ .name = "slhdsa-sha2-256s-acvp-good", .params = slh.slh_sha2_256s },
    .{ .name = "slhdsa-sha2-256f-acvp-good", .params = slh.slh_sha2_256f },
    .{ .name = "slhdsa-shake-128s-acvp-good", .params = slh.slh_shake_128s },
    .{ .name = "slhdsa-shake-128f-acvp-good", .params = slh.slh_shake_128f },
    .{ .name = "slhdsa-shake-192s-acvp-good", .params = slh.slh_shake_192s },
    .{ .name = "slhdsa-shake-192f-acvp-good", .params = slh.slh_shake_192f },
    .{ .name = "slhdsa-shake-256s-acvp-good", .params = slh.slh_shake_256s },
    .{ .name = "slhdsa-shake-256f-acvp-good", .params = slh.slh_shake_256f },
};

const Vect = struct {
    pk: []const u8,
    ctx: []const u8,
    msg: []const u8,
    sig: []const u8,
};

fn unpack(k: pq.PqKat, p: slh.SlhParams) Vect {
    ck(k.input.len >= p.pk_bytes + 1, "kat input short");
    var pklen: usize = p.pk_bytes;
    var clen: usize = @intCast(usize, k.input[pklen]);
    ck(pklen + 1 + clen <= k.input.len, "kat ctx overrun");
    ck(k.expected.len == p.sig_bytes, "kat sig len");
    return Vect{
        .pk = k.input[0..pklen],
        .ctx = k.input[pklen + 1 .. pklen + 1 + clen],
        .msg = k.input[pklen + 1 + clen ..],
        .sig = k.expected,
    };
}

fn expectBad(p: slh.SlhParams, pk: []const u8, msg: []const u8, ctx: []const u8, sig: []const u8, what: []const u8) void {
    var ok: bool = false;
    slh.slhdsaVerifyContext(p, pk, msg, ctx, sig) catch {
        ok = true;
    };
    ck(ok, what);
}

fn checkGood(name: []const u8, p: slh.SlhParams) void {
    var k = findKat(name);
    var v = unpack(k, p);
    slh.slhdsaVerifyContext(p, v.pk, v.msg, v.ctx, v.sig) catch {
        ck(false, name);
        return;
    };
}

fn checkEmptyContext(name: []const u8, p: slh.SlhParams) void {
    var k = findKat(name);
    var v = unpack(k, p);
    if (v.ctx.len == 0) {
        slh.slhdsaVerify(p, v.pk, v.msg, v.sig) catch {
            ck(false, "empty context good");
            return;
        };
    } else {
        var ok: bool = false;
        slh.slhdsaVerify(p, v.pk, v.msg, v.sig) catch {
            ok = true;
        };
        ck(ok, "nonempty ctx accepted as empty");
    }
}

fn checkWrongMessage(name: []const u8, p: slh.SlhParams) void {
    var k = findKat(name);
    var v = unpack(k, p);
    ck(v.msg.len > 0 and v.msg.len <= MAX_MSG, "msg buffer");
    var m: [MAX_MSG]u8 = undefined;
    copy(m[0..v.msg.len], v.msg);
    m[0] = m[0] ^ 0x01;
    expectBad(p, v.pk, m[0..v.msg.len], v.ctx, v.sig, "wrong message");
}

fn checkWrongKey(name: []const u8, p: slh.SlhParams) void {
    var k = findKat(name);
    var v = unpack(k, p);
    ck(v.pk.len <= MAX_PK, "pk buffer");
    var pk: [MAX_PK]u8 = undefined;
    copy(pk[0..v.pk.len], v.pk);
    pk[0] = pk[0] ^ 0x01;
    expectBad(p, pk[0..v.pk.len], v.msg, v.ctx, v.sig, "wrong key");
}

fn checkWrongSignature(name: []const u8, p: slh.SlhParams) void {
    var k = findKat(name);
    var v = unpack(k, p);
    ck(v.sig.len <= slh.MAX_SIG, "sig buffer");
    var sig: [slh.MAX_SIG]u8 = undefined;
    copy(sig[0..v.sig.len], v.sig);
    sig[0] = sig[0] ^ 0x01;
    expectBad(p, v.pk, v.msg, v.ctx, sig[0..v.sig.len], "wrong signature");
}

fn checkWrongContext(name: []const u8, p: slh.SlhParams) void {
    var k = findKat(name);
    var v = unpack(k, p);
    ck(v.ctx.len <= MAX_CTX, "ctx buffer");
    var ctx: [MAX_CTX]u8 = undefined;
    var n: usize = v.ctx.len;
    copy(ctx[0..n], v.ctx);
    if (n == 0) {
        ctx[0] = 0;
        n = 1;
    } else {
        ctx[0] = ctx[0] ^ 0x01;
    }
    expectBad(p, v.pk, v.msg, ctx[0..n], v.sig, "wrong context");
}

// All twelve sets: length preconditions plus a correct-length all-zero
// signature (a parse-path negative) must return BadSignature, never trap.
fn checkAllSets() void {
    var pk: [MAX_PK + 1]u8 = undefined;
    var sig: [slh.MAX_SIG + 1]u8 = undefined;
    var ctx: [MAX_CTX + 1]u8 = undefined;
    zero(pk[0..]);
    zero(sig[0..]);
    zero(ctx[0..]);
    var i: usize = 0;
    while (i < slh.all_sets.len) : (i += 1) {
        var p = slh.all_sets[i].params;
        var msg = "x";
        ck(p.pk_bytes <= MAX_PK, "pk max");
        ck(p.sig_bytes <= slh.MAX_SIG, "sig max");
        expectBad(p, pk[0..p.pk_bytes], msg, "", sig[0 .. p.sig_bytes - 1], "short sig");
        expectBad(p, pk[0..p.pk_bytes], msg, "", sig[0 .. p.sig_bytes + 1], "long sig");
        expectBad(p, pk[0 .. p.pk_bytes - 1], msg, "", sig[0..p.sig_bytes], "short pk");
        expectBad(p, pk[0 .. p.pk_bytes + 1], msg, "", sig[0..p.sig_bytes], "long pk");
        expectBad(p, pk[0..p.pk_bytes], msg, ctx[0..256], sig[0..p.sig_bytes], "long ctx");
    }
}

// A deliberately inconsistent parameter struct (pk_bytes < n, h < hm, and a
// len that does not match n) must return BadSignature from both verify entry
// points before any pk/sig slicing.
fn checkInvalidParams() void {
    const bad = slh.SlhParams{
        .family = slh.FAMILY_SHA2,
        .n = 16,
        .h = 3,
        .d = 7,
        .hm = 9,
        .a = 12,
        .k = 14,
        .m = 30,
        .len = 1,
        .pk_bytes = 1,
        .sk_bytes = 64,
        .sig_bytes = 32,
        .category = 1,
    };

    var pk: [1]u8 = [_]u8{0};
    var sig: [32]u8 = undefined;
    var i: usize = 0;
    while (i < 32) : (i += 1) sig[i] = 0;

    expectBad(bad, pk[0..], "x", "", sig[0..], "invalid params verify context rejected");

    var ok: bool = false;
    slh.slhdsaVerify(bad, pk[0..], "x", sig[0..]) catch {
        ok = true;
    };
    ck(ok, "invalid params verify rejected");
}

pub fn main() void {
    var i: usize = 0;
    while (i < vectors.len) : (i += 1) {
        checkGood(vectors[i].name, vectors[i].params);
        checkWrongMessage(vectors[i].name, vectors[i].params);
        checkWrongKey(vectors[i].name, vectors[i].params);
        checkWrongSignature(vectors[i].name, vectors[i].params);
    }
    // Empty-context success (the two ACVP vectors whose context is empty).
    checkEmptyContext(vectors[5].name, vectors[5].params);
    checkEmptyContext(vectors[9].name, vectors[9].params);
    // Non-empty ACVP context must not verify through the empty-context entry.
    checkEmptyContext(vectors[1].name, vectors[1].params);
    // Context mutation is rejected (empty -> non-empty and a flipped context).
    checkWrongContext(vectors[5].name, vectors[5].params);
    checkWrongContext(vectors[1].name, vectors[1].params);
    checkAllSets();
    checkInvalidParams();

    if (g_fail == 0) {
        std.io.write("slhdsa kat ok\n");
    } else {
        std.io.write("slhdsa kat FAIL\n");
    }
}
