// stdlib_pq_hybrid_xmod — STDLIB std_pq_hybrid (Task 4) fixture.
//
// std_pq_hybrid.zig implements the RFC 10024 registered hybrid key-exchange
// combiners over the existing pure primitives (`std_ecc.x25519`,
// `std_ecc.p256Ecdh`, `std_mlkem`). This fixture asserts:
//   - the pinned group codepoints (0x11EC / 0x11EB) and share/secret lengths;
//   - the exact client-share, server-share, and shared-secret concatenation
//     orders (X25519MLKEM768 is ML-KEM-first; SecP256r1MLKEM768 is ECDHE-first);
//   - a locally-derived transcript vector for each group (SHA3-256 transcript
//     digest + 64-byte hybrid shared secret), labelled derived because RFC 10024
//     publishes no transcript vectors;
//   - a full deterministic client/server exchange round-trip for both groups.
//
// GREEN (contract): deterministic byte-exact stdout `pq hybrid ok\n` (RUNRC=0).
// A mismatch increments g_fail and calls @panic.
const std = @import("std");
const ecc = @import("std_ecc.zig");
const ml = @import("std_mlkem.zig");
const pq = @import("std_pq_test.zig");
const hy = @import("std_pq_hybrid.zig");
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

fn fillByte(out: []u8, v: u8) void {
    var i: usize = 0;
    while (i < out.len) : (i += 1) out[i] = v;
}

fn eqByte(out: []const u8, v: u8) bool {
    var i: usize = 0;
    while (i < out.len) : (i += 1) {
        if (out[i] != v) return false;
    }
    return true;
}

fn hexNib(c: u8) u8 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'f') return c - 'a' + 10;
    return c - 'A' + 10;
}

fn unhex(s: []const u8, out: []u8) usize {
    var i: usize = 0;
    while (i * 2 + 1 < s.len) : (i += 1) {
        out[i] = (hexNib(s[i * 2]) << 4) | hexNib(s[i * 2 + 1]);
    }
    return i;
}

fn fill(hex: []const u8, out: []u8) void {
    var i: usize = 0;
    while (i < out.len) : (i += 1) out[i] = 0;
    _ = unhex(hex, out);
}

fn findKat(name: []const u8) pq.PqKat {
    var kats = pq.hybridKats();
    var i: usize = 0;
    while (i < kats.len) : (i += 1) {
        if (eq(kats[i].name, name)) return kats[i];
    }
    @panic("missing hybrid kat");
    return kats[0];
}

fn mlkemKat(name: []const u8) pq.PqKat {
    var kats = pq.mlkemKats();
    var i: usize = 0;
    while (i < kats.len) : (i += 1) {
        if (eq(kats[i].name, name)) return kats[i];
    }
    @panic("missing mlkem kat");
    return kats[0];
}

fn checkConstants() void {
    ck(hy.group_x25519_mlkem768 == 0x11EC, "x group codepoint");
    ck(hy.group_secp256r1_mlkem768 == 0x11EB, "p256 group codepoint");

    ck(hy.x25519_mlkem768_client_share_len == 1216, "x client len");
    ck(hy.x25519_mlkem768_server_share_len == 1120, "x server len");
    ck(hy.x25519_mlkem768_shared_secret_len == 64, "x ss len");

    ck(hy.secp256r1_mlkem768_client_share_len == 1249, "p client len");
    ck(hy.secp256r1_mlkem768_server_share_len == 1153, "p server len");
    ck(hy.secp256r1_mlkem768_shared_secret_len == 64, "p ss len");
}

// Layout checks use distinct fill bytes so any reversed field order is loud.
fn checkX25519Layout() void {
    var ek: [1184]u8 = undefined;
    var xp: [32]u8 = undefined;
    fillByte(ek[0..], 0xA5);
    fillByte(xp[0..], 0x5A);

    var cs: [1216]u8 = undefined;
    hy.x25519MlKem768ClientShare(&cs, &ek, &xp);
    ck(eqByte(cs[0..1184], 0xA5), "x client mlkem-first");
    ck(eqByte(cs[1184..1216], 0x5A), "x client x25519-second");

    var ek2: [1184]u8 = undefined;
    var xp2: [32]u8 = undefined;
    hy.x25519MlKem768ParseClientShare(&cs, &ek2, &xp2);
    ck(eqByte(ek2[0..], 0xA5), "x parse ek");
    ck(eqByte(xp2[0..], 0x5A), "x parse x25519");

    var ct: [1088]u8 = undefined;
    var xp3: [32]u8 = undefined;
    fillByte(ct[0..], 0xC3);
    fillByte(xp3[0..], 0x3C);
    var ss_share: [1120]u8 = undefined;
    hy.x25519MlKem768ServerShare(&ss_share, &ct, &xp3);
    ck(eqByte(ss_share[0..1088], 0xC3), "x server mlkem-first");
    ck(eqByte(ss_share[1088..1120], 0x3C), "x server x25519-second");

    var ct2: [1088]u8 = undefined;
    var xp4: [32]u8 = undefined;
    hy.x25519MlKem768ParseServerShare(&ss_share, &ct2, &xp4);
    ck(eqByte(ct2[0..], 0xC3), "x parse ct");
    ck(eqByte(xp4[0..], 0x3C), "x parse server x25519");

    var mlss: [32]u8 = undefined;
    var xss: [32]u8 = undefined;
    var out: [64]u8 = undefined;
    fillByte(mlss[0..], 0x11);
    fillByte(xss[0..], 0x22);
    hy.hybridX25519MlKem768(&out, &mlss, &xss);
    ck(eqByte(out[0..32], 0x11), "x ss mlkem-first");
    ck(eqByte(out[32..64], 0x22), "x ss x25519-second");
}

fn checkP256Layout() void {
    var pub_key: [65]u8 = undefined;
    var ek: [1184]u8 = undefined;
    fillByte(pub_key[0..], 0x77);
    fillByte(ek[0..], 0x88);

    var cs: [1249]u8 = undefined;
    hy.secp256r1MlKem768ClientShare(&cs, &pub_key, &ek);
    ck(eqByte(cs[0..65], 0x77), "p client p256-first");
    ck(eqByte(cs[65..1249], 0x88), "p client mlkem-second");

    var pub2: [65]u8 = undefined;
    var ek2: [1184]u8 = undefined;
    hy.secp256r1MlKem768ParseClientShare(&cs, &pub2, &ek2);
    ck(eqByte(pub2[0..], 0x77), "p parse pub");
    ck(eqByte(ek2[0..], 0x88), "p parse ek");

    var ct: [1088]u8 = undefined;
    var pub3: [65]u8 = undefined;
    fillByte(ct[0..], 0x99);
    fillByte(pub3[0..], 0x66);
    var ss_share: [1153]u8 = undefined;
    hy.secp256r1MlKem768ServerShare(&ss_share, &pub3, &ct);
    ck(eqByte(ss_share[0..65], 0x66), "p server p256-first");
    ck(eqByte(ss_share[65..1153], 0x99), "p server mlkem-second");

    var pub4: [65]u8 = undefined;
    var ct2: [1088]u8 = undefined;
    hy.secp256r1MlKem768ParseServerShare(&ss_share, &pub4, &ct2);
    ck(eqByte(pub4[0..], 0x66), "p parse server pub");
    ck(eqByte(ct2[0..], 0x99), "p parse server ct");

    var pss: [32]u8 = undefined;
    var mlss: [32]u8 = undefined;
    var out: [64]u8 = undefined;
    fillByte(pss[0..], 0x33);
    fillByte(mlss[0..], 0x44);
    hy.hybridP256MlKem768(&out, &pss, &mlss);
    ck(eqByte(out[0..32], 0x33), "p ss p256-first");
    ck(eqByte(out[32..64], 0x44), "p ss mlkem-second");
}

// Derived local transcript vector: fixed ML-KEM d,z,m plus the RFC 7748
// X25519 key pairs. The transcript digest is SHA3-256(client || server); the
// expected secret is the RFC 10024 concatenation. No RFC 10024 transcript
// vectors exist, so this vector is derived, not published.
fn checkX25519Vector() void {
    var kat = findKat("x25519mlkem768-derived-transcript");
    ck(kat.input.len == 32, "x vector input len");
    ck(kat.expected.len == 64, "x vector expected len");

    var keygen = mlkemKat("mlkem768-keygen");
    var enc = mlkemKat("mlkem768-encaps");
    ck(keygen.input.len == 64, "x keygen kat len");
    ck(enc.input.len == 1184 + 32, "x encaps kat len");

    var d: [32]u8 = undefined;
    var z: [32]u8 = undefined;
    var m: [32]u8 = undefined;
    var i: usize = 0;
    while (i < 32) : (i += 1) {
        d[i] = keygen.input[i];
        z[i] = keygen.input[32 + i];
        m[i] = enc.input[1184 + i];
    }

    var ek: [1184]u8 = undefined;
    var dk: [2400]u8 = undefined;
    ml.mlkemKeygenInternal(ml.mlkem768, &d, &z, ek[0..], dk[0..]) catch @panic("mlkem keygen internal");
    var ct: [1088]u8 = undefined;
    var mlss: [32]u8 = undefined;
    ck(ml.mlkemEncapsInternal(ek[0..], &m, ct[0..], &mlss), "x encaps");
    var mlss2: [32]u8 = undefined;
    ml.mlkemDecapsInternal(dk[0..], ct[0..], &mlss2);
    ck(eq(mlss[0..], mlss2[0..]), "x mlkem decaps agrees");

    var alice: [32]u8 = undefined;
    var bob: [32]u8 = undefined;
    fill("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a", alice[0..]);
    fill("5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb", bob[0..]);
    var alice_pub: [32]u8 = undefined;
    var bob_pub: [32]u8 = undefined;
    ecc.x25519Base(&alice, &alice_pub) catch @panic("x alice base");
    ecc.x25519Base(&bob, &bob_pub) catch @panic("x bob base");
    var xss: [32]u8 = undefined;
    ecc.x25519(&alice, &bob_pub, &xss) catch @panic("x shared");

    var client_share: [1216]u8 = undefined;
    var server_share: [1120]u8 = undefined;
    hy.x25519MlKem768ClientShare(&client_share, &ek, &alice_pub);
    hy.x25519MlKem768ServerShare(&server_share, &ct, &bob_pub);

    var transcript: [2336]u8 = undefined;
    i = 0;
    while (i < 1216) : (i += 1) transcript[i] = client_share[i];
    i = 0;
    while (i < 1120) : (i += 1) transcript[1216 + i] = server_share[i];
    var digest: [32]u8 = undefined;
    shake.sha3_256(transcript[0..2336], &digest);
    ck(eq(digest[0..], kat.input[0..]), "x transcript digest");

    var want: [64]u8 = undefined;
    i = 0;
    while (i < 32) : (i += 1) {
        want[i] = mlss[i];
        want[32 + i] = xss[i];
    }
    ck(eq(want[0..], kat.expected[0..]), "x derived secret");
}

fn checkP256Vector() void {
    var kat = findKat("secp256r1mlkem768-derived-transcript");
    ck(kat.input.len == 32, "p vector input len");
    ck(kat.expected.len == 64, "p vector expected len");

    var keygen = mlkemKat("mlkem768-keygen");
    var enc = mlkemKat("mlkem768-encaps");
    ck(keygen.input.len == 64, "p keygen kat len");
    ck(enc.input.len == 1184 + 32, "p encaps kat len");

    var d: [32]u8 = undefined;
    var z: [32]u8 = undefined;
    var m: [32]u8 = undefined;
    var i: usize = 0;
    while (i < 32) : (i += 1) {
        d[i] = keygen.input[i];
        z[i] = keygen.input[32 + i];
        m[i] = enc.input[1184 + i];
    }

    var ek: [1184]u8 = undefined;
    var dk: [2400]u8 = undefined;
    ml.mlkemKeygenInternal(ml.mlkem768, &d, &z, ek[0..], dk[0..]) catch @panic("mlkem keygen internal");
    var ct: [1088]u8 = undefined;
    var mlss: [32]u8 = undefined;
    ck(ml.mlkemEncapsInternal(ek[0..], &m, ct[0..], &mlss), "p encaps");

    var rng_a = rand.xoshiroInit(0x5eed000000000001);
    var rng_b = rand.xoshiroInit(0x5eed000000000002);
    var priv_a: [32]u8 = undefined;
    var pub_a: [65]u8 = undefined;
    var priv_b: [32]u8 = undefined;
    var pub_b: [65]u8 = undefined;
    ecc.p256Generate(&rng_a, &priv_a, &pub_a);
    ecc.p256Generate(&rng_b, &priv_b, &pub_b);
    var pss: [32]u8 = undefined;
    var pss2: [32]u8 = undefined;
    ecc.p256Ecdh(&priv_a, &pub_b, &pss) catch @panic("p shared ab");
    ecc.p256Ecdh(&priv_b, &pub_a, &pss2) catch @panic("p shared ba");
    ck(eq(pss[0..], pss2[0..]), "p ecdh agrees");

    var client_share: [1249]u8 = undefined;
    var server_share: [1153]u8 = undefined;
    hy.secp256r1MlKem768ClientShare(&client_share, &pub_a, &ek);
    hy.secp256r1MlKem768ServerShare(&server_share, &pub_b, &ct);

    var transcript: [2402]u8 = undefined;
    i = 0;
    while (i < 1249) : (i += 1) transcript[i] = client_share[i];
    i = 0;
    while (i < 1153) : (i += 1) transcript[1249 + i] = server_share[i];
    var digest: [32]u8 = undefined;
    shake.sha3_256(transcript[0..2402], &digest);
    ck(eq(digest[0..], kat.input[0..]), "p transcript digest");

    var want: [64]u8 = undefined;
    i = 0;
    while (i < 32) : (i += 1) {
        want[i] = pss[i];
        want[32 + i] = mlss[i];
    }
    ck(eq(want[0..], kat.expected[0..]), "p derived secret");
}

fn checkX25519Exchange() void {
    var rng = rand.xoshiroInit(0x7839000000000001);
    var client_share: [1216]u8 = undefined;
    var state: hy.X25519MlKem768State = undefined;
    hy.hybridX25519MlKem768ClientKeygen(&rng, &client_share, &state) catch @panic("x client keygen");

    var server_share: [1120]u8 = undefined;
    var server_ss: [64]u8 = undefined;
    hy.hybridX25519MlKem768ServerExchange(&rng, &client_share, &server_share, &server_ss) catch @panic("x server exchange");

    var client_ss: [64]u8 = undefined;
    hy.hybridX25519MlKem768ClientFinish(&state, &server_share, &client_ss) catch @panic("x client finish");

    ck(eq(server_ss[0..], client_ss[0..]), "x exchange secret");
}

fn checkP256Exchange() void {
    var rng = rand.xoshiroInit(0x7839000000000002);
    var client_share: [1249]u8 = undefined;
    var state: hy.SecP256r1MlKem768State = undefined;
    hy.hybridP256MlKem768ClientKeygen(&rng, &client_share, &state) catch @panic("p client keygen");

    var server_share: [1153]u8 = undefined;
    var server_ss: [64]u8 = undefined;
    hy.hybridP256MlKem768ServerExchange(&rng, &client_share, &server_share, &server_ss) catch @panic("p server exchange");

    var client_ss: [64]u8 = undefined;
    hy.hybridP256MlKem768ClientFinish(&state, &server_share, &client_ss) catch @panic("p client finish");

    ck(eq(server_ss[0..], client_ss[0..]), "p exchange secret");
}

pub fn main() void {
    ck(pq.hybridKats().len == 2, "hybrid kat count");

    checkConstants();
    checkX25519Layout();
    checkP256Layout();
    checkX25519Vector();
    checkP256Vector();
    checkX25519Exchange();
    checkP256Exchange();

    if (g_fail == 0) {
        std.io.write("pq hybrid ok\n");
    } else {
        std.io.write("pq hybrid FAIL\n");
    }
}
