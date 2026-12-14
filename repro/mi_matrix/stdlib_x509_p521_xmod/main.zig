// stdlib_x509_p521_xmod — STDLIB std_x509 P-521/ECDSA-SHA512 parse + verify (Task 32Bb).
//
// Pins:
//   - secp521r1 SPKI parses to PkAlg.ec_p521
//   - ECDSA-with-SHA512 leaf/root parse to SigAlg.ecdsa_sha512
//   - P-521 leaf signed by P-521 root verifies through x509VerifyChain
//   - flip of the leaf ECDSA signature -> BadSignature
//
// Certificates were generated once with host OpenSSL (root and leaf keys on
// secp521r1, both signatures ecdsa-with-SHA512).
//
// GREEN (contract): deterministic byte-exact stdout `x509 p521 ok\n` (RUNRC=0).
const std = @import("std");
const x509 = @import("std_x509.zig");

const NOW: i64 = 1800000000; // 2027-01-15T08:00:00Z, inside both certs.

const ROOT_HEX = "3082020a3082016da003020102021449504cfcca42d35593e4c356a255985c5a576092300a06082a8648ce3d0403043020311e301c06035504030c155a39382033324262205035323120526f6f74204341301e170d3236313231343137313131385a170d3336313231313137313131385a3020311e301c06035504030c155a39382033324262205035323120526f6f7420434130819b301006072a8648ce3d020106052b81040023038186000400f609a77bd167fd9ac3082db8e44a10fab905d02f8eb5899cf5d20dd39a0a14dcd535bb4ea2feba2693ca3acb6aad29feafbfb25dc353ecd15593e2bf975ed10f12014765565269a545f7f3d90547df4b3dc10eadead3efeb362d2d2dd7667080f73dae20927cf87f8d5624b71896f0441bc49932d570e8f287a903864939d1330d58d5a3423040300f0603551d130101ff040530030101ff300e0603551d0f0101ff040403020106301d0603551d0e041604141d28aaa268dd541f1c2affd6067f99ae868d982a300a06082a8648ce3d04030403818a0030818602417bc505e83910b17ddc2893d26ce55eff6bda19f9d904b0fc26f24d60f545e485e06434f9a03559689302df8c7e0e421b2e4ee563832cddb780b9ce82022ee3529202415ce7e23a9e23998a6b65538918ba12d1988793b3c6dd11bae11155b127b87853db0e0b1f94eceb832e0731b66c4ba58afbc7c2f0e4d3af68a9bb78ed0898ac3d66";
const LEAF_HEX = "30820244308201a6a003020102021471677599cfbd6a547bf087b50fac5e557fb3f796300a06082a8648ce3d0403043020311e301c06035504030c155a39382033324262205035323120526f6f74204341301e170d3236313231343137313131385a170d3336313231313137313131385a30143112301006035504030c096c6f63616c686f737430819b301006072a8648ce3d020106052b81040023038186000401ba26568438625595d72495a420349ff1c6285bd0dbbf56cb2cc94f699013cf161135f3b03a6be043997ae6deae45523ca2b9b3f7afcc3cf735c79c9b20823696cb00bdcd7b738b072415d9981c0f1804c98a3b312c9c3827a868c1e8ffdfb2e80f6f8a2d36a37de93abdcccf818b3bcd6b1003cfddcd5695d39c7dd5fd33c83e9c636ea3818630818330090603551d1304023000300b0603551d0f04040302078030130603551d25040c300a06082b0601050507030130140603551d11040d300b82096c6f63616c686f7374301d0603551d0e04160414c17f04a104354aa8feff011fbc1c59d9cf05968c301f0603551d230418301680141d28aaa268dd541f1c2affd6067f99ae868d982a300a06082a8648ce3d04030403818b00308187024108d397925a57bc8bb4361d3dde8aedb0a6f2da8559381dadb77e4eb3b088e27447203fa4a39231fc535b1c3b3e0c2988311cee5bdb4e020396a56b1c2e8d2dcb56024200f13d4145606d56dcf7b450e1a701ab051915bef7254fe24171431248b10811ac6bd666aca17a021a578454d5d81cb44c72a3657e5f4398988f5ebe5a17955907ec";

var g_root: [600]u8 = undefined;
var g_root_len: usize = 0;
var g_leaf: [700]u8 = undefined;
var g_leaf_len: usize = 0;
var g_fail: u32 = 0;

var g_raw_store: [4096]u8 = undefined;
var g_store_buf: [8192]u8 = undefined;
var g_store_arena = std.arena.init(g_store_buf[0..]);
var g_store: x509.TrustStore = undefined;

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

fn writeU16Le(out: []u8, off: usize, v: usize) void {
    out[off] = @intCast(u8, v & 0xff);
    out[off + 1] = @intCast(u8, (v >> 8) & 0xff);
}

fn writeU32Le(out: []u8, off: usize, v: i64) void {
    const u = @intCast(u32, v);
    out[off] = @intCast(u8, u & 0xff);
    out[off + 1] = @intCast(u8, (u >> 8) & 0xff);
    out[off + 2] = @intCast(u8, (u >> 16) & 0xff);
    out[off + 3] = @intCast(u8, (u >> 24) & 0xff);
}

fn buildStore(c: *const x509.Cert, out: []u8) usize {
    const total = 16 + 12 + c.subject.len + c.spki.len;
    ck(total <= out.len, "store size");
    out[0] = 'Z';
    out[1] = '9';
    out[2] = '8';
    out[3] = 'C';
    out[4] = 'A';
    out[5] = '1';
    out[6] = '0';
    out[7] = '0';
    writeU32Le(out, 8, 1);
    writeU32Le(out, 12, @intCast(i64, total));
    writeU16Le(out, 16, c.subject.len);
    writeU16Le(out, 18, c.spki.len);
    writeU32Le(out, 20, c.not_before);
    writeU32Le(out, 24, c.not_after);
    var i: usize = 0;
    while (i < c.subject.len) : (i += 1) out[28 + i] = c.subject[i];
    i = 0;
    while (i < c.spki.len) : (i += 1) out[28 + c.subject.len + i] = c.spki[i];
    return total;
}

fn expectBadSig(der: []const u8, what: []const u8) void {
    var none: [1][]const u8 = undefined;
    var saw = false;
    x509.x509VerifyChainPolicy(&g_store_arena, der, none[0..0], &g_store, "localhost", NOW, x509.strict_policy) catch |e| {
        ck(e == error.BadSignature, what);
        saw = true;
        return;
    };
    ck(saw, what);
}

pub fn main() void {
    g_root_len = unhex(ROOT_HEX, g_root[0..]);
    g_leaf_len = unhex(LEAF_HEX, g_leaf[0..]);
    ck(g_root_len == 526 and g_leaf_len == 584, "der lengths");

    var root: x509.Cert = undefined;
    x509.x509Parse(g_root[0..g_root_len], &root) catch @panic("root parse");
    ck(root.pk_alg == x509.PkAlg.ec_p521, "root pk ec_p521");
    ck(root.sig_alg == x509.SigAlg.ecdsa_sha512, "root sig ecdsa_sha512");
    ck(root.subject_cn.len == 21, "root cn length");
    ck(root.is_ca, "root is_ca");

    var leaf: x509.Cert = undefined;
    x509.x509Parse(g_leaf[0..g_leaf_len], &leaf) catch @panic("leaf parse");
    ck(leaf.pk_alg == x509.PkAlg.ec_p521, "leaf pk ec_p521");
    ck(leaf.sig_alg == x509.SigAlg.ecdsa_sha512, "leaf sig ecdsa_sha512");
    ck(leaf.subject_cn.len == 9, "leaf cn length");
    ck(!leaf.is_ca, "leaf not ca");
    ck(leaf.spki.len == 158, "leaf spki length");

    const n = buildStore(&root, g_raw_store[0..]);
    x509.trustStoreLoad(&g_store_arena, g_raw_store[0..n], &g_store) catch @panic("store load");
    ck(g_store.anchors.len == 1, "store anchor count");

    var none: [1][]const u8 = undefined;
    x509.x509VerifyChainPolicy(&g_store_arena, g_leaf[0..g_leaf_len], none[0..0],
        &g_store, "localhost", NOW, x509.strict_policy) catch @panic("p521 chain verify");
    x509.x509VerifyChainPolicy(&g_store_arena, g_leaf[0..g_leaf_len], none[0..0],
        &g_store, "LOCALHOST", NOW, x509.strict_policy) catch @panic("p521 chain verify case");

    var tampered: [700]u8 = undefined;
    var i: usize = 0;
    while (i < g_leaf_len) : (i += 1) tampered[i] = g_leaf[i];
    tampered[g_leaf_len - 1] = tampered[g_leaf_len - 1] ^ 0x01;
    expectBadSig(tampered[0..g_leaf_len], "p521 leaf bad signature");

    if (g_fail == 0) {
        std.io.write("x509 p521 ok\n");
    } else {
        std.io.write("x509 p521 FAIL\n");
    }
}
