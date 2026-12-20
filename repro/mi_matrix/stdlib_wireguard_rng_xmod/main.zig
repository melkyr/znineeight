// stdlib_wireguard_rng_xmod — STDLIB std_wireguard explicit-seed contract.
//
// `wgInit(dev, iface_priv, seed)` must seed the device xoshiro256** from the
// caller seed. The pre-fix API seeded `xoshiroInit(0)` silently, so a caller
// that forgot to re-seed got a fixed, public ephemeral stream.
//
// Asserts:
//   - the seeded RNG state is exactly `std_rand.xoshiroInit(seed)` (no offset,
//     no extra draws)
//   - the same seed reproduces byte-identical initiation output
//   - different seeds produce different initiation output
//   - a nonzero caller seed is not silently reset to zero: seed!=0 output
//     differs from seed==0 output
//
// GREEN (contract): deterministic byte-exact stdout `wireguard rng ok\n`
// (RUNRC=0). Any mismatch calls @panic.
const std = @import("std");
const wg = @import("std_wireguard.zig");
const rand = @import("std_rand.zig");

const PRIV_I_HEX = "77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a";
const PUB_R_HEX = "de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f";

const WALL_NS: u64 = 1800000000123456789;
const SEED_A: u64 = 0x0123456789ABCDEF;
const SEED_B: u64 = 0x0F1E2D3C4B5A6978;

var g_fail: u32 = 0;
var g_peer: wg.WgPeer = undefined;
var g_peers: [1]wg.WgPeer = undefined;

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

fn unhex(s: []const u8, out: []u8) void {
    var i: usize = 0;
    while (i * 2 + 1 < s.len) : (i += 1) {
        out[i] = (hexNib(s[i * 2]) << 4) | hexNib(s[i * 2 + 1]);
    }
}

fn fill32(p: *[32]u8, v: u8) void {
    var i: usize = 0;
    while (i < 32) : (i += 1) p[i] = v;
}

fn resetPeer() void {
    fill32(&g_peer.static_priv, 0);
    fill32(&g_peer.remote_static_pub, 0);
    fill32(&g_peer.preshared_key, 0);
    g_peer.endpoint_ip = 0;
    g_peer.endpoint_port = 0;
    g_peer.allowed_ip_count = 0;
    fill32(&g_peer.public_key_dh, 0);
    fill32(&g_peer.label_mac1_key, 0);
    fill32(&g_peer.label_cookie_key, 0);
    g_peer.hs_valid = false;
    g_peer.hs_initiator = false;
    g_peer.local_index = 0;
    g_peer.remote_index = 0;
    g_peer.pending_local_index = 0;
    fill32(&g_peer.ephemeral_priv, 0);
    fill32(&g_peer.remote_ephemeral, 0);
    fill32(&g_peer.hash, 0);
    fill32(&g_peer.chaining_key, 0);
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        g_peer.last_mac1[i] = 0;
        g_peer.cookie[i] = 0;
    }
    g_peer.has_mac1 = false;
    g_peer.cookie_valid = false;
    fill32(&g_peer.tx_key, 0);
    fill32(&g_peer.rx_key, 0);
    g_peer.session_valid = false;
    g_peer.last_handshake_sent_ms = 0;
    g_peer.last_handshake_received_ms = 0;
    g_peer.session_created_ms = 0;
    g_peer.handshake_attempts = 0;
}

fn setup(dev: *wg.WgDevice, priv_i: *const [32]u8, seed: u64) void {
    dev.peers = g_peers[0..];
    wg.wgInit(dev, priv_i, seed);
    wg.wgAddPeer(dev, &g_peer) catch @panic("add peer");
}

fn initiation(seed: u64, priv_i: *const [32]u8, out: *[wg.WG_INITIATION_LEN]u8) void {
    var dev: wg.WgDevice = undefined;
    setup(&dev, priv_i, seed);
    const n = wg.wgCreateInitiation(&dev, &dev.peers[0], WALL_NS, out[0..]) catch @panic("create initiation");
    ck(n == wg.WG_INITIATION_LEN, "initiation length");
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

pub fn main() void {
    var priv_i: [32]u8 = undefined;
    unhex(PRIV_I_HEX, priv_i[0..]);
    resetPeer();
    unhex(PRIV_I_HEX, g_peer.static_priv[0..]);
    unhex(PUB_R_HEX, g_peer.remote_static_pub[0..]);

    // wgInit draws nothing: the RNG state must be exactly xoshiroInit(seed).
    var dev: wg.WgDevice = undefined;
    setup(&dev, &priv_i, SEED_A);
    var expect = rand.xoshiroInit(SEED_A);
    ck(rand.xoshiroNext(&dev.rng) == rand.xoshiroNext(&expect), "wgInit seeds rng from caller seed");

    // Nonzero seed is not silently reset to zero: a nonzero-seeded device and a
    // zero-seeded device must start from different xoshiro states.
    var dev_z: wg.WgDevice = undefined;
    setup(&dev_z, &priv_i, 0);
    var expect_z = rand.xoshiroInit(0);
    ck(rand.xoshiroNext(&dev_z.rng) == rand.xoshiroNext(&expect_z), "zero seed matches xoshiroInit(0)");
    var dev_a2: wg.WgDevice = undefined;
    setup(&dev_a2, &priv_i, SEED_A);
    ck(rand.xoshiroNext(&dev_a2.rng) != rand.xoshiroNext(&expect_z), "nonzero seed is not reset to zero");

    var a: [wg.WG_INITIATION_LEN]u8 = undefined;
    var b: [wg.WG_INITIATION_LEN]u8 = undefined;
    var c: [wg.WG_INITIATION_LEN]u8 = undefined;
    var z: [wg.WG_INITIATION_LEN]u8 = undefined;
    initiation(SEED_A, &priv_i, &a);
    initiation(SEED_A, &priv_i, &b);
    initiation(SEED_B, &priv_i, &c);
    initiation(0, &priv_i, &z);

    ck(eq(a[0..], b[0..]), "same seed reproduces identical output");
    ck(!eq(a[0..], c[0..]), "different seeds produce different output");
    ck(!eq(a[0..], z[0..]), "nonzero seed differs from zero seed");
    ck(!eq(c[0..], z[0..]), "second nonzero seed differs from zero seed");

    if (g_fail == 0) {
        std.io.write("wireguard rng ok\n");
    } else {
        std.io.write("wireguard rng FAIL\n");
    }
}
