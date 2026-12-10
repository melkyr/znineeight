// stdlib_mldsa_kat_xmod — STDLIB std_mldsa ML-DSA verify (Task 6) fixture.
//
// Drives `mldsaVerifyContext` / `mldsaVerify` with the committed NIST ACVP
// FIPS 204 sigVer vectors in std_pq_test.mldsaKats(): one passing and one
// failing external-pure vector per parameter set (ML-DSA-44/65/87). The
// registry layout is pk || ctx_len(1) || ctx || message; expected is the raw
// signature. The fixture also derives wrong-message, wrong-key, wrong-context,
// malformed-signature, and wrong-length cases from the good vectors. All
// failures must return error.BadSignature without a panic.
//
// GREEN (contract): deterministic byte-exact stdout `mldsa kat ok\n` (RUNRC=0).
// A mismatch increments g_fail and calls @panic.
const std = @import("std");
// Hostile import-order regression: importing ML-KEM first must not influence
// ML-DSA's top-level constant resolution (D38), even though only ML-KEM's
// constants enter the symbol table here.
const mlkem = @import("std_mlkem.zig");
const ml = @import("std_mldsa.zig");
const pq = @import("std_pq_test.zig");

const MAX_PK: usize = 2592;
const MAX_SIG: usize = 4627;
const MAX_MSG: usize = 8192;
const MAX_CTX: usize = 256;

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn copy(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[i] = src[i];
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn findKat(name: []const u8) pq.PqKat {
    var kats = pq.mldsaKats();
    var i: usize = 0;
    while (i < kats.len) : (i += 1) {
        if (eq(kats[i].name, name)) return kats[i];
    }
    @panic("missing mldsa kat");
    return kats[0];
}

const V = struct {
    pk: []const u8,
    ctx: []const u8,
    msg: []const u8,
    sig: []const u8,
};

fn unpack(k: pq.PqKat, p: ml.MlDsaParams) V {
    ck(k.input.len >= p.pk_bytes + 1, "kat input short");
    var pklen: usize = p.pk_bytes;
    var clen: usize = @intCast(usize, k.input[pklen]);
    ck(pklen + 1 + clen <= k.input.len, "kat ctx overrun");
    ck(k.expected.len == p.sig_bytes, "kat sig len");
    return V{
        .pk = k.input[0..pklen],
        .ctx = k.input[pklen + 1 .. pklen + 1 + clen],
        .msg = k.input[pklen + 1 + clen ..],
        .sig = k.expected,
    };
}

fn checkGood(name: []const u8, p: ml.MlDsaParams) void {
    var k = findKat(name);
    var v = unpack(k, p);
    ml.mldsaVerifyContext(p, v.pk, v.msg, v.ctx, v.sig) catch {
        ck(false, name);
        return;
    };
}

fn checkBad(name: []const u8, p: ml.MlDsaParams) void {
    var k = findKat(name);
    var v = unpack(k, p);
    var ok: bool = false;
    ml.mldsaVerifyContext(p, v.pk, v.msg, v.ctx, v.sig) catch {
        ok = true;
    };
    ck(ok, name);
}

fn checkWrongMessage(name: []const u8, p: ml.MlDsaParams) void {
    var k = findKat(name);
    var v = unpack(k, p);
    ck(v.msg.len <= MAX_MSG, "msg buffer");
    var m: [MAX_MSG]u8 = undefined;
    copy(m[0..v.msg.len], v.msg);
    m[0] = m[0] ^ 0x01;
    var ok: bool = false;
    ml.mldsaVerifyContext(p, v.pk, m[0..v.msg.len], v.ctx, v.sig) catch {
        ok = true;
    };
    ck(ok, "wrong message");
}

fn checkWrongKey(name: []const u8, p: ml.MlDsaParams) void {
    var k = findKat(name);
    var v = unpack(k, p);
    ck(v.pk.len <= MAX_PK, "pk buffer");
    var pk: [MAX_PK]u8 = undefined;
    copy(pk[0..v.pk.len], v.pk);
    pk[0] = pk[0] ^ 0x01;
    var ok: bool = false;
    ml.mldsaVerifyContext(p, pk[0..v.pk.len], v.msg, v.ctx, v.sig) catch {
        ok = true;
    };
    ck(ok, "wrong key");
}

fn checkWrongContext(name: []const u8, p: ml.MlDsaParams) void {
    var k = findKat(name);
    var v = unpack(k, p);
    ck(v.ctx.len > 0 and v.ctx.len <= MAX_CTX, "ctx buffer");
    var ctx: [MAX_CTX]u8 = undefined;
    copy(ctx[0..v.ctx.len], v.ctx);
    ctx[0] = ctx[0] ^ 0x01;
    var ok: bool = false;
    ml.mldsaVerifyContext(p, v.pk, v.msg, ctx[0..v.ctx.len], v.sig) catch {
        ok = true;
    };
    ck(ok, "wrong context");

    ok = false;
    ml.mldsaVerify(p, v.pk, v.msg, v.sig) catch {
        ok = true;
    };
    ck(ok, "empty context rejected");
}

fn checkMalformedSignature(name: []const u8, p: ml.MlDsaParams) void {
    var k = findKat(name);
    var v = unpack(k, p);
    ck(v.sig.len <= MAX_SIG, "sig buffer");

    var sig: [MAX_SIG]u8 = undefined;
    copy(sig[0..v.sig.len], v.sig);
    sig[0] = sig[0] ^ 0x01;
    var ok: bool = false;
    ml.mldsaVerifyContext(p, v.pk, v.msg, v.ctx, sig[0..v.sig.len]) catch {
        ok = true;
    };
    ck(ok, "bad challenge");

    copy(sig[0..v.sig.len], v.sig);
    sig[@intCast(usize, p.challenge_bytes)] = sig[@intCast(usize, p.challenge_bytes)] ^ 0x80;
    ok = false;
    ml.mldsaVerifyContext(p, v.pk, v.msg, v.ctx, sig[0..v.sig.len]) catch {
        ok = true;
    };
    ck(ok, "bad z");

    copy(sig[0..v.sig.len], v.sig);
    sig[v.sig.len - 1] = 0xFF;
    ok = false;
    ml.mldsaVerifyContext(p, v.pk, v.msg, v.ctx, sig[0..v.sig.len]) catch {
        ok = true;
    };
    ck(ok, "bad hint count");
}

fn checkLengths(name: []const u8, p: ml.MlDsaParams) void {
    var k = findKat(name);
    var v = unpack(k, p);

    var pk: [MAX_PK + 1]u8 = undefined;
    copy(pk[0..v.pk.len], v.pk);

    var ok: bool = false;
    ml.mldsaVerifyContext(p, v.pk[0 .. v.pk.len - 1], v.msg, v.ctx, v.sig) catch {
        ok = true;
    };
    ck(ok, "short pk");

    ok = false;
    ml.mldsaVerifyContext(p, pk[0 .. v.pk.len + 1], v.msg, v.ctx, v.sig) catch {
        ok = true;
    };
    ck(ok, "long pk");

    var sig: [MAX_SIG + 1]u8 = undefined;
    copy(sig[0..v.sig.len], v.sig);

    ok = false;
    ml.mldsaVerifyContext(p, v.pk, v.msg, v.ctx, v.sig[0 .. v.sig.len - 1]) catch {
        ok = true;
    };
    ck(ok, "short sig");

    ok = false;
    ml.mldsaVerifyContext(p, v.pk, v.msg, v.ctx, sig[0 .. v.sig.len + 1]) catch {
        ok = true;
    };
    ck(ok, "long sig");
}

// A deliberately inconsistent parameter struct (pk_bytes=1 with k=8 and a
// sig_bytes that does not correspond to the ML-DSA-87 sizes) must return
// BadSignature from both verify entry points before any pk/sig slicing.
fn checkInvalidParams() void {
    const bad = ml.MlDsaParams{
        .k = 8,
        .l = 7,
        .eta = 2,
        .tau = 60,
        .beta = 120,
        .gamma1 = 524288,
        .gamma2 = 261888,
        .omega = 75,
        .challenge_bytes = 64,
        .pk_bytes = 1,
        .sig_bytes = MAX_SIG,
    };

    var pk: [1]u8 = [_]u8{0};
    var sig: [MAX_SIG]u8 = undefined;
    var i: usize = 0;
    while (i < MAX_SIG) : (i += 1) sig[i] = 0;

    var ok: bool = false;
    ml.mldsaVerify(bad, pk[0..], "x", sig[0..]) catch {
        ok = true;
    };
    ck(ok, "invalid params verify rejected");

    ok = false;
    ml.mldsaVerifyContext(bad, pk[0..], "x", "", sig[0..]) catch {
        ok = true;
    };
    ck(ok, "invalid params verify context rejected");

    // Exactness: a valid ML-DSA-44 vector with a perturbed (verify-unused in the
    // pre-guard code) eta field must still be rejected as an unknown set.
    var k = findKat("mldsa44-acvp-good");
    var v = unpack(k, ml.mldsa44);
    var near = ml.mldsa44;
    near.eta = 99;
    ok = false;
    ml.mldsaVerifyContext(near, v.pk, v.msg, v.ctx, v.sig) catch {
        ok = true;
    };
    ck(ok, "invalid eta rejected");
}

pub fn main() void {
    ck(pq.mldsaKats().len == 6, "mldsa kat count");

    checkGood("mldsa44-acvp-good", ml.mldsa44);
    checkBad("mldsa44-acvp-bad", ml.mldsa44);
    checkGood("mldsa65-acvp-good", ml.mldsa65);
    checkBad("mldsa65-acvp-bad", ml.mldsa65);
    checkGood("mldsa87-acvp-good", ml.mldsa87);
    checkBad("mldsa87-acvp-bad", ml.mldsa87);

    checkWrongMessage("mldsa44-acvp-good", ml.mldsa44);
    checkWrongMessage("mldsa65-acvp-good", ml.mldsa65);
    checkWrongMessage("mldsa87-acvp-good", ml.mldsa87);
    checkWrongKey("mldsa44-acvp-good", ml.mldsa44);
    checkWrongKey("mldsa65-acvp-good", ml.mldsa65);
    checkWrongKey("mldsa87-acvp-good", ml.mldsa87);
    checkWrongContext("mldsa44-acvp-good", ml.mldsa44);
    checkWrongContext("mldsa65-acvp-good", ml.mldsa65);
    checkWrongContext("mldsa87-acvp-good", ml.mldsa87);
    checkMalformedSignature("mldsa44-acvp-good", ml.mldsa44);
    checkMalformedSignature("mldsa65-acvp-good", ml.mldsa65);
    checkMalformedSignature("mldsa87-acvp-good", ml.mldsa87);
    checkLengths("mldsa44-acvp-good", ml.mldsa44);
    checkLengths("mldsa65-acvp-good", ml.mldsa65);
    checkLengths("mldsa87-acvp-good", ml.mldsa87);
    checkInvalidParams();

    if (g_fail == 0) {
        std.io.write("mldsa kat ok\n");
    } else {
        std.io.write("mldsa kat FAIL\n");
    }
}
