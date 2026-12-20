// std_pq_hybrid.zig — Z98 std lib: RFC 10024 hybrid key-exchange combiners.
//
// Contract: alloc no | coroutine no. Fixed arrays only; the caller supplies the
// client/server share and shared-secret buffers. Imports the pure primitives
// `std_mlkem` (ML-KEM-768) and `std_ecc` (X25519, P-256 ECDH); the randomized
// key generation takes a caller-supplied `std_rand.xoshiro256**` state.
//
// Two RFC 10024 registered groups are implemented exactly as specified (no
// custom combiner):
//   X25519MLKEM768    group 0x11EC
//     client share 1216 = ML-KEM ek(1184) || X25519(32)
//     server share 1120 = ML-KEM ct(1088) || X25519(32)
//     shared secret 64  = ML-KEM ss(32)  || X25519 ss(32)   (ML-KEM first)
//   SecP256r1MLKEM768 group 0x11EB
//     client share 1249 = P-256(65) || ML-KEM ek(1184)
//     server share 1153 = P-256(65) || ML-KEM ct(1088)
//     shared secret 64  = P-256 ss(32) || ML-KEM ss(32)     (ECDHE first)
//
// The group codepoints and field orders are module-level constants; callers
// must not reverse them. Handshake wiring lives in std_tls (Task 11).
const mlkem = @import("std_mlkem.zig");
const ecc = @import("std_ecc.zig");
const rand = @import("std_rand.zig");

pub const group_x25519_mlkem768: u16 = 0x11EC;
pub const group_secp256r1_mlkem768: u16 = 0x11EB;

const mlkem768_ek_len: usize = @intCast(usize, mlkem.mlkem768.ek_bytes);
const mlkem768_ct_len: usize = @intCast(usize, mlkem.mlkem768.ct_bytes);
const mlkem768_dk_len: usize = @intCast(usize, mlkem.mlkem768.dk_bytes);
const mlkem768_ss_len: usize = 32;
const x25519_len: usize = 32;
const p256_pub_len: usize = 65;
const p256_priv_len: usize = 32;

pub const x25519_mlkem768_client_share_len: usize = mlkem768_ek_len + x25519_len;
pub const x25519_mlkem768_server_share_len: usize = mlkem768_ct_len + x25519_len;
pub const x25519_mlkem768_shared_secret_len: usize = mlkem768_ss_len + x25519_len;

pub const secp256r1_mlkem768_client_share_len: usize = p256_pub_len + mlkem768_ek_len;
pub const secp256r1_mlkem768_server_share_len: usize = p256_pub_len + mlkem768_ct_len;
pub const secp256r1_mlkem768_shared_secret_len: usize = mlkem768_ss_len + p256_priv_len;

pub const X25519MlKem768State = struct {
    mlkem_dk: [2400]u8,
    x25519_private: [32]u8,
};

pub const SecP256r1MlKem768State = struct {
    mlkem_dk: [2400]u8,
    p256_private: [32]u8,
};

fn copyBytes(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < dst.len) : (i += 1) dst[i] = src[i];
}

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

// --- X25519MLKEM768: ML-KEM-first shares and secret -------------------------

pub fn x25519MlKem768ClientShare(out: *[1216]u8, ek: *const [1184]u8, x25519_public: *const [32]u8) void {
    var o = out[0..];
    copyBytes(o[0..1184], ek[0..]);
    copyBytes(o[1184..1216], x25519_public[0..]);
}

pub fn x25519MlKem768ServerShare(out: *[1120]u8, ct: *const [1088]u8, x25519_public: *const [32]u8) void {
    var o = out[0..];
    copyBytes(o[0..1088], ct[0..]);
    copyBytes(o[1088..1120], x25519_public[0..]);
}

pub fn x25519MlKem768ParseClientShare(share: *const [1216]u8, ek_out: *[1184]u8, x25519_out: *[32]u8) void {
    var s = share[0..];
    copyBytes(ek_out[0..], s[0..1184]);
    copyBytes(x25519_out[0..], s[1184..1216]);
}

pub fn x25519MlKem768ParseServerShare(share: *const [1120]u8, ct_out: *[1088]u8, x25519_out: *[32]u8) void {
    var s = share[0..];
    copyBytes(ct_out[0..], s[0..1088]);
    copyBytes(x25519_out[0..], s[1088..1120]);
}

// RFC 10024 combiner: the ML-KEM secret first, then the X25519 secret.
pub fn hybridX25519MlKem768(out: *[64]u8, mlkem_ss: *const [32]u8, x25519_ss: *const [32]u8) void {
    var o = out[0..];
    copyBytes(o[0..32], mlkem_ss[0..]);
    copyBytes(o[32..64], x25519_ss[0..]);
}

pub fn hybridX25519MlKem768ClientKeygen(rng: *rand.Xoshiro256, client_share: *[1216]u8, state: *X25519MlKem768State) !void {
    var ek: [1184]u8 = undefined;
    var dk: [2400]u8 = undefined;
    var xpriv: [32]u8 = undefined;
    var xpub: [32]u8 = undefined;

    fillRandom(xpriv[0..], rng);
    ecc.x25519Base(&xpriv, &xpub) catch return error.WeakPrivateKey;
    mlkem.mlkemKeygen(mlkem.mlkem768, rng, ek[0..], dk[0..]) catch return error.InvalidParameters;

    x25519MlKem768ClientShare(client_share, &ek, &xpub);
    copyBytes(state.mlkem_dk[0..], dk[0..]);
    copyBytes(state.x25519_private[0..], xpriv[0..]);
}

pub fn hybridX25519MlKem768ServerExchange(rng: *rand.Xoshiro256, client_share: *const [1216]u8, server_share: *[1120]u8, shared_secret: *[64]u8) !void {
    var ek: [1184]u8 = undefined;
    var peer_x: [32]u8 = undefined;
    var ct: [1088]u8 = undefined;
    var mlss: [32]u8 = undefined;
    var xpriv: [32]u8 = undefined;
    var xpub: [32]u8 = undefined;
    var xss: [32]u8 = undefined;

    x25519MlKem768ParseClientShare(client_share, &ek, &peer_x);
    mlkem.mlkemEncaps(mlkem.mlkem768, ek[0..], rng, ct[0..], &mlss) catch return error.InvalidParameters;

    fillRandom(xpriv[0..], rng);
    ecc.x25519Base(&xpriv, &xpub) catch return error.WeakPrivateKey;
    ecc.x25519(&xpriv, &peer_x, &xss) catch return error.WeakPublicKey;

    x25519MlKem768ServerShare(server_share, &ct, &xpub);
    hybridX25519MlKem768(shared_secret, &mlss, &xss);
}

pub fn hybridX25519MlKem768ClientFinish(state: *const X25519MlKem768State, server_share: *const [1120]u8, shared_secret: *[64]u8) !void {
    var dk: [2400]u8 = undefined;
    var xpriv: [32]u8 = undefined;
    var ct: [1088]u8 = undefined;
    var peer_x: [32]u8 = undefined;
    var mlss: [32]u8 = undefined;
    var xss: [32]u8 = undefined;

    copyBytes(dk[0..], state.mlkem_dk[0..]);
    copyBytes(xpriv[0..], state.x25519_private[0..]);
    x25519MlKem768ParseServerShare(server_share, &ct, &peer_x);
    mlkem.mlkemDecaps(mlkem.mlkem768, dk[0..], ct[0..], &mlss) catch return error.InvalidParameters;
    ecc.x25519(&xpriv, &peer_x, &xss) catch return error.WeakPublicKey;

    hybridX25519MlKem768(shared_secret, &mlss, &xss);
}

// --- SecP256r1MLKEM768: ECDHE-first shares and secret -----------------------

pub fn secp256r1MlKem768ClientShare(out: *[1249]u8, p256_public: *const [65]u8, ek: *const [1184]u8) void {
    var o = out[0..];
    copyBytes(o[0..65], p256_public[0..]);
    copyBytes(o[65..1249], ek[0..]);
}

pub fn secp256r1MlKem768ServerShare(out: *[1153]u8, p256_public: *const [65]u8, ct: *const [1088]u8) void {
    var o = out[0..];
    copyBytes(o[0..65], p256_public[0..]);
    copyBytes(o[65..1153], ct[0..]);
}

pub fn secp256r1MlKem768ParseClientShare(share: *const [1249]u8, p256_out: *[65]u8, ek_out: *[1184]u8) void {
    var s = share[0..];
    copyBytes(p256_out[0..], s[0..65]);
    copyBytes(ek_out[0..], s[65..1249]);
}

pub fn secp256r1MlKem768ParseServerShare(share: *const [1153]u8, p256_out: *[65]u8, ct_out: *[1088]u8) void {
    var s = share[0..];
    copyBytes(p256_out[0..], s[0..65]);
    copyBytes(ct_out[0..], s[65..1153]);
}

// RFC 10024 combiner: the P-256 secret first, then the ML-KEM secret.
pub fn hybridP256MlKem768(out: *[64]u8, p256_ss: *const [32]u8, mlkem_ss: *const [32]u8) void {
    var o = out[0..];
    copyBytes(o[0..32], p256_ss[0..]);
    copyBytes(o[32..64], mlkem_ss[0..]);
}

pub fn hybridP256MlKem768ClientKeygen(rng: *rand.Xoshiro256, client_share: *[1249]u8, state: *SecP256r1MlKem768State) !void {
    var ek: [1184]u8 = undefined;
    var dk: [2400]u8 = undefined;
    var ppriv: [32]u8 = undefined;
    var ppub: [65]u8 = undefined;

    ecc.p256Generate(rng, &ppriv, &ppub);
    mlkem.mlkemKeygen(mlkem.mlkem768, rng, ek[0..], dk[0..]) catch return error.InvalidParameters;

    secp256r1MlKem768ClientShare(client_share, &ppub, &ek);
    copyBytes(state.mlkem_dk[0..], dk[0..]);
    copyBytes(state.p256_private[0..], ppriv[0..]);
}

pub fn hybridP256MlKem768ServerExchange(rng: *rand.Xoshiro256, client_share: *const [1249]u8, server_share: *[1153]u8, shared_secret: *[64]u8) !void {
    var peer_pub: [65]u8 = undefined;
    var ek: [1184]u8 = undefined;
    var ct: [1088]u8 = undefined;
    var mlss: [32]u8 = undefined;
    var ppriv: [32]u8 = undefined;
    var ppub: [65]u8 = undefined;
    var pss: [32]u8 = undefined;

    secp256r1MlKem768ParseClientShare(client_share, &peer_pub, &ek);
    mlkem.mlkemEncaps(mlkem.mlkem768, ek[0..], rng, ct[0..], &mlss) catch return error.InvalidParameters;

    ecc.p256Generate(rng, &ppriv, &ppub);
    ecc.p256Ecdh(&ppriv, &peer_pub, &pss) catch return error.WeakPublicKey;

    secp256r1MlKem768ServerShare(server_share, &ppub, &ct);
    hybridP256MlKem768(shared_secret, &pss, &mlss);
}

pub fn hybridP256MlKem768ClientFinish(state: *const SecP256r1MlKem768State, server_share: *const [1153]u8, shared_secret: *[64]u8) !void {
    var dk: [2400]u8 = undefined;
    var ppriv: [32]u8 = undefined;
    var peer_pub: [65]u8 = undefined;
    var ct: [1088]u8 = undefined;
    var mlss: [32]u8 = undefined;
    var pss: [32]u8 = undefined;

    copyBytes(dk[0..], state.mlkem_dk[0..]);
    copyBytes(ppriv[0..], state.p256_private[0..]);
    secp256r1MlKem768ParseServerShare(server_share, &peer_pub, &ct);
    mlkem.mlkemDecaps(mlkem.mlkem768, dk[0..], ct[0..], &mlss) catch return error.InvalidParameters;
    ecc.p256Ecdh(&ppriv, &peer_pub, &pss) catch return error.WeakPublicKey;

    hybridP256MlKem768(shared_secret, &pss, &mlss);
}
