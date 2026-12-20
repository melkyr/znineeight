// stdlib_ecc_p521_xmod — STDLIB std_ecc P-521 KAT (Task 32Bb).
//
// Pins:
//   - G*1 ECDH shared coordinate and fixed-scalar cross-ECDH (2*P3 == 3*P2)
//   - deterministic p521Generate priv/pub (66/133 bytes) against a fixed seed
//   - p521Ecdh symmetry and invalid private/public rejection
//   - ECDSA P-521/SHA-512 verify: OpenSSL-generated good vector plus negatives
//     (wrong hash, r/s range violations, wrong tag/off-curve/coord >= p)
//
// GREEN (contract): deterministic byte-exact stdout `ecc p521 ok\n` (RUNRC=0).
const std = @import("std");
const ecc = @import("std_ecc.zig");
const rand = @import("std_rand.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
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

fn ckEq(got: []const u8, want: []const u8, what: []const u8) void {
    ck(got.len == want.len, what);
    var i: usize = 0;
    while (i < got.len) : (i += 1) ck(got[i] == want[i], what);
}

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

const G_PUB_HEX = "0400c6858e06b70404e9cd9e3ecb662395b4429c648139053fb521f828af606b4d3dbaa14b5e77efe75928fe1dc127a2ffa8de3348b3c1856a429bf97e7e31c2e5bd66011839296a789a3bc0045c8a5fb42c7d1bd998f54449579b446817afbd17273e662c97ee72995ef42640c550b9013fad0761353c7086a272c24088be94769fd16650";
const GX_HEX = "00c6858e06b70404e9cd9e3ecb662395b4429c648139053fb521f828af606b4d3dbaa14b5e77efe75928fe1dc127a2ffa8de3348b3c1856a429bf97e7e31c2e5bd66";
const PRIV2_HEX = "000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000002";
const PUB2_HEX = "0400433c219024277e7e682fcb288148c282747403279b1ccc06352c6e5505d769be97b3b204da6ef55507aa104a3a35c5af41cf2fa364d60fd967f43e3933ba6d783d00f4bb8cc7f86db26700a7f3eceeeed3f0b5c6b5107c4da97740ab21a29906c42dbbb3e377de9f251f6b93937fa99a3248f4eafcbe95edc0f4f71be356d661f41b02";
const PRIV3_HEX = "000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000003";
const PUB3_HEX = "0401a73d352443de29195dd91d6a64b5959479b52a6e5b123d9ab9e5ad7a112d7a8dd1ad3f164a3a4832051da6bd16b59fe21baeb490862c32ea05a5919d2ede37ad7d013e9b03b97dfa62ddd9979f86c6cab814f2f1557fa82a9d0317d2f8ab1fa355ceec2e2dd4cf8dc575b02d5aced1dec3c70cf105c9bc93a590425f588ca1ee86c0e5";
const SHARED6_HEX = "01ee4569d6cdb59219532eff34f94480d195623d30977fd71cf3981506ade4ab01525fbcca16153f7394e0727a239531be8c2f66e95657f380ae23731bedf79206b9";

const GEN_PRIV_HEX = "003d67aaf741dcb217757e0c3f776e3ec2bc47da28b44cf11b2e4e26fd4d3fc918423b3022597c8c4af26722a1bce97ea7d17dc7caf5128ab0062cd90953288a3b5a";
const GEN_PUB_HEX = "040063262cb9d3a3083aa156a4702a1e0f8d57ed30308eb5247be003d7284bc2251a3a68a7f31380fbf661bda195b9d9b1f6991fa3c26b9314c7d2b987b0577851518801b13670679de59e3271b0b54b492970a274a33e7f5ccbd6947af4642ff3f215113fa7e21f7c3f714f8057bccfa6aba63d4a556f1769250a00a387d48dced726aa42";

const LEAF_PUB_HEX = "0401ba26568438625595d72495a420349ff1c6285bd0dbbf56cb2cc94f699013cf161135f3b03a6be043997ae6deae45523ca2b9b3f7afcc3cf735c79c9b20823696cb00bdcd7b738b072415d9981c0f1804c98a3b312c9c3827a868c1e8ffdfb2e80f6f8a2d36a37de93abdcccf818b3bcd6b1003cfddcd5695d39c7dd5fd33c83e9c636e";
const MSG_HASH_HEX = "eeda028f4a3d267a29bed0365ceed1f59ba38dd421284ea8f58dde00af1d333c9f81d527d62275fce8d0b3aaecc6b16b9831729937c1fa86ab83f13543a88dc5";
const SIG_R_HEX = "00bbd4d036e5bba8a673d0db7e13f1562d8cc031a4ffebdf082ac38d784e9e6789ad2a01ee475f5154ff71e0350c409cb1dab98aac78543ea0ccbe94d128653a9c19";
const SIG_S_HEX = "005f35de738011b5ad3c580465381918490540b706bf6d72fe11343ba975dca33c3f278351451122a76a51216b006d1bbe920c3f780e4cd737d3e85761aba63ecde3";

fn ecdh(priv_hex: []const u8, peer_hex: []const u8, want_hex: []const u8, what: []const u8) void {
    var priv: [66]u8 = undefined;
    var peer: [133]u8 = undefined;
    var want: [66]u8 = undefined;
    var got: [66]u8 = undefined;
    fill(priv_hex, priv[0..]);
    fill(peer_hex, peer[0..]);
    fill(want_hex, want[0..]);
    ecc.p521Ecdh(&priv, &peer, &got) catch @panic(what);
    ckEq(got[0..], want[0..], what);
}

fn goodVerify(pub_hex: []const u8, hash_hex: []const u8, r_hex: []const u8, s_hex: []const u8, what: []const u8) void {
    var pub_key: [133]u8 = undefined;
    var hash: [64]u8 = undefined;
    var r: [66]u8 = undefined;
    var s: [66]u8 = undefined;
    fill(pub_hex, pub_key[0..]);
    fill(hash_hex, hash[0..]);
    fill(r_hex, r[0..]);
    fill(s_hex, s[0..]);
    ck(ecc.p521EcdsaVerify(&pub_key, &hash, &r, &s), what);
}

fn badVerify(pub_hex: []const u8, hash_hex: []const u8, r_hex: []const u8, s_hex: []const u8, what: []const u8) void {
    var pub_key: [133]u8 = undefined;
    var hash: [64]u8 = undefined;
    var r: [66]u8 = undefined;
    var s: [66]u8 = undefined;
    fill(pub_hex, pub_key[0..]);
    fill(hash_hex, hash[0..]);
    fill(r_hex, r[0..]);
    fill(s_hex, s[0..]);
    ck(!ecc.p521EcdsaVerify(&pub_key, &hash, &r, &s), what);
}

fn badVerifyMut(pub_hex: []const u8, hash_hex: []const u8, r_hex: []const u8, s_hex: []const u8, mode: u32, what: []const u8) void {
    var pub_key: [133]u8 = undefined;
    var hash: [64]u8 = undefined;
    var r: [66]u8 = undefined;
    var s: [66]u8 = undefined;
    fill(pub_hex, pub_key[0..]);
    fill(hash_hex, hash[0..]);
    fill(r_hex, r[0..]);
    fill(s_hex, s[0..]);
    if (mode == 0) {
        pub_key[0] = 0x05;
    } else if (mode == 1) {
        pub_key[132] = pub_key[132] ^ 1;
    } else {
        var pbytes: [66]u8 = undefined;
        fill("01ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff", pbytes[0..]);
        var i: usize = 0;
        while (i < 66) : (i += 1) {
            if (mode == 2) {
                pub_key[1 + i] = pbytes[i];
            } else {
                pub_key[67 + i] = pbytes[i];
            }
        }
    }
    ck(!ecc.p521EcdsaVerify(&pub_key, &hash, &r, &s), what);
}

fn badPriv(priv_hex: []const u8, peer_hex: []const u8, what: []const u8) void {
    var priv: [66]u8 = undefined;
    var peer: [133]u8 = undefined;
    var out: [66]u8 = undefined;
    fill(priv_hex, priv[0..]);
    fill(peer_hex, peer[0..]);
    var saw: bool = false;
    ecc.p521Ecdh(&priv, &peer, &out) catch |err| {
        ck(err == error.InvalidPrivateKey, what);
        saw = true;
    };
    ck(saw, what);
}

fn badPeer(priv_hex: []const u8, peer_hex: []const u8, mode: u32, what: []const u8) void {
    var priv: [66]u8 = undefined;
    var peer: [133]u8 = undefined;
    var out: [66]u8 = undefined;
    fill(priv_hex, priv[0..]);
    fill(peer_hex, peer[0..]);
    if (mode == 0) {
        peer[0] = 0x05;
    } else if (mode == 1) {
        peer[132] = peer[132] ^ 1;
    } else {
        var pbytes: [66]u8 = undefined;
        fill("01ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff", pbytes[0..]);
        var i: usize = 0;
        while (i < 66) : (i += 1) peer[1 + i] = pbytes[i];
    }
    var saw: bool = false;
    ecc.p521Ecdh(&priv, &peer, &out) catch |err| {
        ck(err == error.InvalidPublicKey, what);
        saw = true;
    };
    ck(saw, what);
}

pub fn main() void {
    ecdh("000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000001", G_PUB_HEX, GX_HEX, "p521 G*1 shared");
    ecdh(PRIV2_HEX, PUB3_HEX, SHARED6_HEX, "p521 2*P3 shared");
    ecdh(PRIV3_HEX, PUB2_HEX, SHARED6_HEX, "p521 3*P2 shared");

    badPriv("000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000", G_PUB_HEX, "p521 zero priv rejected");
    badPriv("01fffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffa51868783bf2f966b7fcc0148f709a5d03bb5c9b8899c47aebb6fb71e91386409", G_PUB_HEX, "p521 priv=n rejected");
    badPeer(PRIV2_HEX, G_PUB_HEX, 0, "p521 pub bad tag");
    badPeer(PRIV2_HEX, G_PUB_HEX, 1, "p521 pub off curve");
    badPeer(PRIV2_HEX, G_PUB_HEX, 2, "p521 pub x>=p");

    // Deterministic keygen KAT (seed 0x0123456789abcdef).
    var rng1 = rand.xoshiroInit(0x0123456789abcdef);
    var rng2 = rand.xoshiroInit(0x0123456789abcdef);
    var rng3 = rand.xoshiroInit(0x0fedcba987654321);
    var priv_a: [66]u8 = undefined;
    var priv_a2: [66]u8 = undefined;
    var pub_a: [133]u8 = undefined;
    var pub_a2: [133]u8 = undefined;
    var priv_b: [66]u8 = undefined;
    var pub_b: [133]u8 = undefined;
    ecc.p521Generate(&rng1, &priv_a, &pub_a);
    ecc.p521Generate(&rng2, &priv_a2, &pub_a2);
    ecc.p521Generate(&rng3, &priv_b, &pub_b);
    var want_priv: [66]u8 = undefined;
    var want_pub: [133]u8 = undefined;
    fill(GEN_PRIV_HEX, want_priv[0..]);
    fill(GEN_PUB_HEX, want_pub[0..]);
    ckEq(priv_a[0..], want_priv[0..], "p521 keygen KAT priv");
    ckEq(pub_a[0..], want_pub[0..], "p521 keygen KAT pub");
    ckEq(priv_a[0..], priv_a2[0..], "p521 keygen deterministic priv");
    ckEq(pub_a[0..], pub_a2[0..], "p521 keygen deterministic pub");
    ck(!eqBytes(priv_a[0..], priv_b[0..]), "p521 keygen distinct keys");

    var ss1: [66]u8 = undefined;
    var ss2: [66]u8 = undefined;
    ecc.p521Ecdh(&priv_a, &pub_b, &ss1) catch @panic("p521 ecdh ab");
    ecc.p521Ecdh(&priv_b, &pub_a, &ss2) catch @panic("p521 ecdh ba");
    ckEq(ss1[0..], ss2[0..], "p521 ecdh symmetry");
    var nonzero: u8 = 0;
    var i: usize = 0;
    while (i < 66) : (i += 1) nonzero |= ss1[i];
    ck(nonzero != 0, "p521 shared nonzero");

    goodVerify(LEAF_PUB_HEX, MSG_HASH_HEX, SIG_R_HEX, SIG_S_HEX, "p521 ecdsa sha512 good");
    badVerifyMut(LEAF_PUB_HEX, MSG_HASH_HEX, SIG_R_HEX, SIG_S_HEX, 0, "p521 pub bad tag");
    badVerifyMut(LEAF_PUB_HEX, MSG_HASH_HEX, SIG_R_HEX, SIG_S_HEX, 1, "p521 pub off curve");
    badVerifyMut(LEAF_PUB_HEX, MSG_HASH_HEX, SIG_R_HEX, SIG_S_HEX, 2, "p521 pub x>=p");
    badVerifyMut(LEAF_PUB_HEX, MSG_HASH_HEX, SIG_R_HEX, SIG_S_HEX, 3, "p521 pub y>=p");
    badVerify(LEAF_PUB_HEX,
        "eeda028f4a3d267a29bed0365ceed1f59ba38dd421284ea8f58dde00af1d333c9f81d527d62275fce8d0b3aaecc6b16b9831729937c1fa86ab83f13543a88dc4",
        SIG_R_HEX, SIG_S_HEX, "p521 ecdsa wrong hash");
    badVerify(LEAF_PUB_HEX, MSG_HASH_HEX,
        "000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000",
        SIG_S_HEX, "p521 ecdsa r=0");
    badVerify(LEAF_PUB_HEX, MSG_HASH_HEX, SIG_R_HEX,
        "000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000",
        "p521 ecdsa s=0");
    badVerify(LEAF_PUB_HEX, MSG_HASH_HEX, SIG_R_HEX,
        "01fffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffa51868783bf2f966b7fcc0148f709a5d03bb5c9b8899c47aebb6fb71e91386409",
        "p521 ecdsa s=n");

    if (g_fail == 0) {
        std.io.write("ecc p521 ok\n");
    } else {
        std.io.write("ecc p521 FAIL\n");
    }
}
