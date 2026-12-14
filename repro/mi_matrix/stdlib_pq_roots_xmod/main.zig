// stdlib_pq_roots_xmod — STDLIB PQ test roots (M4B Task 12).
//
// Consumes the test-only PQ trust root bundle owned directly by `std_pq_test`
// through `pq.pqTestBundle()` / `pq.pqTestAnchorCount()`. The bundle is a pinned
// `Z98CA100` trust-store vector whose single anchor is an SLH-DSA-SHA2-128f
// SPKI. The fixture reconstructs that same test key from fixed seeds, checks
// the bundle's SPKI matches the derived key (provenance), then builds a leaf
// certificate signed by the test root with the fixture-local FIPS 205 signer.
//
// Coverage:
//   - PQ test chain: leaf -> pinned PQ root anchor verifies.
//   - Bad PQ signature: a bit-flipped leaf signature is rejected `BadSignature`.
//   - Wrong root: the same leaf against the classical 118-anchor store is
//     rejected `UnknownIssuer`.
//   - Classical chain: committed ECDSA leaf -> intermediate -> root verifies
//     under an anchor parsed from its own root certificate.
//   - Classical store: `std_rootca.bundle()`/`anchorCount()` stay 55,710 B/118.
//   - Hybrid local handshake: X25519MLKEM768 and SecP256r1MLKEM768 client and
//     server exchanges agree on the 64-byte hybrid secret.
//   - `std_pq_test` KAT accessors are populated and deterministic; the TLS
//     downgrade sentinel helper accepts only the RFC 8446 marker.
//
// GREEN (contract): deterministic byte-exact stdout ending `pq roots ok\n`
// with RUNRC=0.
const std = @import("std");
const rootca = @import("std_rootca.zig");
const x509 = @import("std_x509.zig");
const arena_mod = @import("std_arena.zig");
const slh = @import("std_slhdsa.zig");
const hy = @import("std_pq_hybrid.zig");
const rand = @import("std_rand.zig");
const pq = @import("std_pq_test.zig");
const tls = @import("std_tls.zig");

const P = slh.slh_sha2_128f;
const HOST: []const u8 = "pq-roots.test";
const NOW: i64 = 1800000000;
const CN_OID = [_]u8{ 0x55, 0x04, 0x03 };
const SAN_OID = [_]u8{ 0x55, 0x1d, 0x11 };
const OID_SLH = [_]u8{ 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x15 };

var g_fail: u32 = 0;
var g_root_sk: [16]u8 = undefined;
var g_root_pkseed: [16]u8 = undefined;
var g_root_pk: [32]u8 = undefined;
var g_leaf_pk: [32]u8 = undefined;
var g_sig: [slh.MAX_SIG]u8 = undefined;

var g_pq_store_buf: [8192]u8 = undefined;
var g_pq_arena = arena_mod.init(g_pq_store_buf[0..]);
var g_pq_store: x509.TrustStore = undefined;

var g_cls_store_buf: [262144]u8 = undefined;
var g_cls_arena = arena_mod.init(g_cls_store_buf[0..]);
var g_cls_rootca: x509.TrustStore = undefined;

var g_chain_anchor: [1]x509.TrustAnchor = undefined;
var g_chain_store: x509.TrustStore = undefined;

const ecdsa_int_der = [_]u8{
    0x30, 0x82, 0x01, 0xb9, 0x30, 0x82, 0x01, 0x3f, 0xa0, 0x03, 0x02, 0x01,
    0x02, 0x02, 0x02, 0x10, 0x00, 0x30, 0x0a, 0x06, 0x08, 0x2a, 0x86, 0x48,
    0xce, 0x3d, 0x04, 0x03, 0x03, 0x30, 0x15, 0x31, 0x13, 0x30, 0x11, 0x06,
    0x03, 0x55, 0x04, 0x03, 0x0c, 0x0a, 0x65, 0x63, 0x64, 0x73, 0x61, 0x5f,
    0x72, 0x6f, 0x6f, 0x74, 0x30, 0x1e, 0x17, 0x0d, 0x32, 0x34, 0x30, 0x31,
    0x30, 0x31, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30, 0x5a, 0x17, 0x0d, 0x33,
    0x30, 0x30, 0x31, 0x30, 0x31, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30, 0x5a,
    0x30, 0x14, 0x31, 0x12, 0x30, 0x10, 0x06, 0x03, 0x55, 0x04, 0x03, 0x0c,
    0x09, 0x65, 0x63, 0x64, 0x73, 0x61, 0x5f, 0x69, 0x6e, 0x74, 0x30, 0x76,
    0x30, 0x10, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01, 0x06,
    0x05, 0x2b, 0x81, 0x04, 0x00, 0x22, 0x03, 0x62, 0x00, 0x04, 0xbc, 0x88,
    0x46, 0x60, 0xee, 0x6b, 0xd0, 0x98, 0x53, 0xc1, 0x29, 0xbc, 0x2e, 0x32,
    0x15, 0x8c, 0xfe, 0xd0, 0x5e, 0x41, 0x63, 0xa0, 0xc0, 0x86, 0x27, 0xc3,
    0x98, 0xdb, 0xa7, 0x2f, 0x35, 0x9f, 0x11, 0x60, 0xa5, 0x56, 0x51, 0x71,
    0xaf, 0x19, 0xab, 0x14, 0x6f, 0x92, 0x8e, 0x9a, 0xb7, 0x81, 0x46, 0x46,
    0x36, 0xc5, 0xed, 0x7d, 0x48, 0x79, 0xde, 0x20, 0xb9, 0xd7, 0xf4, 0xda,
    0x3e, 0x85, 0xe7, 0x1c, 0xc3, 0x41, 0x49, 0x52, 0x77, 0x07, 0xa9, 0x05,
    0x4f, 0x76, 0x7a, 0xed, 0x38, 0x09, 0x26, 0x6a, 0x18, 0xa6, 0x9a, 0x23,
    0x0b, 0xf2, 0xcc, 0x23, 0x16, 0xdd, 0xf2, 0x6b, 0x5b, 0xce, 0xa3, 0x63,
    0x30, 0x61, 0x30, 0x0f, 0x06, 0x03, 0x55, 0x1d, 0x13, 0x01, 0x01, 0xff,
    0x04, 0x05, 0x30, 0x03, 0x01, 0x01, 0xff, 0x30, 0x0e, 0x06, 0x03, 0x55,
    0x1d, 0x0f, 0x01, 0x01, 0xff, 0x04, 0x04, 0x03, 0x02, 0x01, 0x06, 0x30,
    0x1d, 0x06, 0x03, 0x55, 0x1d, 0x0e, 0x04, 0x16, 0x04, 0x14, 0x06, 0x77,
    0xe6, 0x2a, 0x38, 0x9a, 0x47, 0xcc, 0x41, 0x0c, 0x51, 0x76, 0x3e, 0xac,
    0x0b, 0x19, 0x4b, 0x5e, 0x82, 0x38, 0x30, 0x1f, 0x06, 0x03, 0x55, 0x1d,
    0x23, 0x04, 0x18, 0x30, 0x16, 0x80, 0x14, 0x0d, 0x9c, 0x04, 0xeb, 0x83,
    0x29, 0xc8, 0xac, 0x58, 0xcc, 0x77, 0x0e, 0x00, 0xce, 0xe4, 0x8f, 0x51,
    0x30, 0xa2, 0xb6, 0x30, 0x0a, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d,
    0x04, 0x03, 0x03, 0x03, 0x68, 0x00, 0x30, 0x65, 0x02, 0x30, 0x4a, 0xa1,
    0xce, 0xec, 0xbf, 0x48, 0x9a, 0x0c, 0x73, 0x6f, 0xa6, 0x20, 0x16, 0x44,
    0x35, 0x7e, 0xbb, 0x02, 0x43, 0x23, 0xe9, 0xfb, 0x3d, 0xa9, 0x05, 0xab,
    0xd4, 0x27, 0xf9, 0xd4, 0xc1, 0x9f, 0x75, 0x56, 0xfa, 0x12, 0x06, 0x0a,
    0x86, 0xb0, 0x80, 0xbf, 0x16, 0x53, 0x7a, 0x70, 0x60, 0xd7, 0x02, 0x31,
    0x00, 0xfc, 0xab, 0x85, 0x17, 0xb7, 0x5e, 0x34, 0x27, 0x13, 0x04, 0x09,
    0x61, 0xc8, 0xfc, 0x3e, 0xa6, 0xa6, 0x29, 0x00, 0x65, 0x8f, 0x94, 0xc3,
    0xf9, 0x06, 0xf8, 0xd4, 0x25, 0xfe, 0xbc, 0x7a, 0x81, 0x85, 0xe4, 0x97,
    0x30, 0x00, 0xef, 0xe8, 0x46, 0x4e, 0x3b, 0xd4, 0xa6, 0x7f, 0x6b, 0x25,
    0x44,
};

const ecdsa_leaf_der = [_]u8{
    0x30, 0x82, 0x01, 0xae, 0x30, 0x82, 0x01, 0x34, 0xa0, 0x03, 0x02, 0x01,
    0x02, 0x02, 0x02, 0x10, 0x00, 0x30, 0x0a, 0x06, 0x08, 0x2a, 0x86, 0x48,
    0xce, 0x3d, 0x04, 0x03, 0x03, 0x30, 0x14, 0x31, 0x12, 0x30, 0x10, 0x06,
    0x03, 0x55, 0x04, 0x03, 0x0c, 0x09, 0x65, 0x63, 0x64, 0x73, 0x61, 0x5f,
    0x69, 0x6e, 0x74, 0x30, 0x1e, 0x17, 0x0d, 0x32, 0x34, 0x30, 0x31, 0x30,
    0x31, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30, 0x5a, 0x17, 0x0d, 0x33, 0x30,
    0x30, 0x31, 0x30, 0x31, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30, 0x5a, 0x30,
    0x15, 0x31, 0x13, 0x30, 0x11, 0x06, 0x03, 0x55, 0x04, 0x03, 0x0c, 0x0a,
    0x65, 0x63, 0x64, 0x73, 0x61, 0x5f, 0x6c, 0x65, 0x61, 0x66, 0x30, 0x59,
    0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01, 0x06,
    0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07, 0x03, 0x42, 0x00,
    0x04, 0xd5, 0x49, 0x0e, 0xaf, 0x65, 0xb4, 0xb2, 0x3c, 0x7e, 0x2f, 0x6d,
    0xb4, 0xca, 0x20, 0xb3, 0x4a, 0x6c, 0x85, 0x22, 0xd6, 0x63, 0x73, 0x62,
    0x9f, 0x28, 0x9a, 0xdd, 0xf2, 0x8c, 0x69, 0x59, 0x53, 0xda, 0xe5, 0x3c,
    0x90, 0x8e, 0x0e, 0x5c, 0xfd, 0x14, 0x6c, 0xca, 0xc3, 0xb2, 0x9c, 0xda,
    0x0f, 0x8d, 0x83, 0x83, 0x83, 0x2b, 0x8e, 0x0d, 0x7b, 0x34, 0xba, 0xce,
    0x30, 0x10, 0xd5, 0x5d, 0x02, 0xa3, 0x75, 0x30, 0x73, 0x30, 0x23, 0x06,
    0x03, 0x55, 0x1d, 0x11, 0x04, 0x1c, 0x30, 0x1a, 0x82, 0x18, 0x6c, 0x65,
    0x61, 0x66, 0x2d, 0x76, 0x65, 0x72, 0x69, 0x66, 0x79, 0x2e, 0x65, 0x78,
    0x61, 0x6d, 0x70, 0x6c, 0x65, 0x2e, 0x74, 0x65, 0x73, 0x74, 0x30, 0x0c,
    0x06, 0x03, 0x55, 0x1d, 0x13, 0x01, 0x01, 0xff, 0x04, 0x02, 0x30, 0x00,
    0x30, 0x1d, 0x06, 0x03, 0x55, 0x1d, 0x0e, 0x04, 0x16, 0x04, 0x14, 0x85,
    0x97, 0x33, 0xfd, 0x62, 0x3c, 0x15, 0x83, 0x39, 0x73, 0xaf, 0x24, 0x1c,
    0x0f, 0x60, 0x0e, 0xb6, 0x5c, 0x41, 0x77, 0x30, 0x1f, 0x06, 0x03, 0x55,
    0x1d, 0x23, 0x04, 0x18, 0x30, 0x16, 0x80, 0x14, 0x06, 0x77, 0xe6, 0x2a,
    0x38, 0x9a, 0x47, 0xcc, 0x41, 0x0c, 0x51, 0x76, 0x3e, 0xac, 0x0b, 0x19,
    0x4b, 0x5e, 0x82, 0x38, 0x30, 0x0a, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce,
    0x3d, 0x04, 0x03, 0x03, 0x03, 0x68, 0x00, 0x30, 0x65, 0x02, 0x31, 0x00,
    0xe4, 0x12, 0x6f, 0xd0, 0xef, 0x9e, 0x4f, 0xc3, 0x1f, 0x3e, 0x63, 0xd9,
    0xe1, 0xe0, 0x18, 0xdc, 0x02, 0xbd, 0x4a, 0x64, 0x21, 0xa3, 0x38, 0xef,
    0xb5, 0xcd, 0x84, 0x44, 0x3a, 0x1b, 0x06, 0x17, 0xf6, 0x07, 0x7f, 0x3c,
    0x69, 0x7e, 0xa7, 0x10, 0x91, 0xa8, 0x4d, 0x7d, 0x81, 0x31, 0x92, 0x18,
    0x02, 0x30, 0x05, 0xf2, 0x22, 0x79, 0xf5, 0xa4, 0x00, 0x0d, 0x4c, 0xde,
    0xd2, 0x9c, 0xdd, 0x20, 0x80, 0xdf, 0xc4, 0x3d, 0xc6, 0x39, 0x30, 0xfa,
    0xcd, 0xb1, 0xa9, 0xc6, 0x48, 0xdb, 0xca, 0xf3, 0xff, 0xb7, 0x9b, 0x08,
    0x95, 0xb2, 0x5f, 0x67, 0x81, 0x86, 0xb4, 0xde, 0x6d, 0x94, 0x66, 0x33,
    0x06, 0x68,
};

const ecdsa_root_der = [_]u8{
    0x30, 0x82, 0x01, 0x9a, 0x30, 0x82, 0x01, 0x1f, 0xa0, 0x03, 0x02, 0x01,
    0x02, 0x02, 0x02, 0x10, 0x00, 0x30, 0x0a, 0x06, 0x08, 0x2a, 0x86, 0x48,
    0xce, 0x3d, 0x04, 0x03, 0x03, 0x30, 0x15, 0x31, 0x13, 0x30, 0x11, 0x06,
    0x03, 0x55, 0x04, 0x03, 0x0c, 0x0a, 0x65, 0x63, 0x64, 0x73, 0x61, 0x5f,
    0x72, 0x6f, 0x6f, 0x74, 0x30, 0x1e, 0x17, 0x0d, 0x32, 0x30, 0x30, 0x31,
    0x30, 0x31, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30, 0x5a, 0x17, 0x0d, 0x33,
    0x35, 0x30, 0x31, 0x30, 0x31, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30, 0x5a,
    0x30, 0x15, 0x31, 0x13, 0x30, 0x11, 0x06, 0x03, 0x55, 0x04, 0x03, 0x0c,
    0x0a, 0x65, 0x63, 0x64, 0x73, 0x61, 0x5f, 0x72, 0x6f, 0x6f, 0x74, 0x30,
    0x76, 0x30, 0x10, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01,
    0x06, 0x05, 0x2b, 0x81, 0x04, 0x00, 0x22, 0x03, 0x62, 0x00, 0x04, 0x11,
    0x02, 0x91, 0xed, 0xaa, 0xa8, 0x3e, 0x80, 0xd7, 0xe5, 0xf3, 0x69, 0x03,
    0x6e, 0xec, 0xa4, 0xb3, 0x09, 0x4b, 0x84, 0xfa, 0x68, 0x89, 0x65, 0x73,
    0xe9, 0x47, 0x42, 0xad, 0x37, 0x2d, 0x66, 0xf2, 0x20, 0xf2, 0x04, 0x31,
    0xe4, 0xeb, 0x56, 0x82, 0x4c, 0x88, 0xc3, 0x1f, 0xc8, 0x39, 0x74, 0x4d,
    0xcb, 0x4f, 0xf4, 0x2d, 0x38, 0xc7, 0xcd, 0xbd, 0x6f, 0xab, 0x50, 0x39,
    0x19, 0x98, 0x09, 0x9b, 0x6d, 0xc4, 0x3b, 0xa3, 0x85, 0xe3, 0x44, 0x52,
    0x50, 0x46, 0x84, 0xd9, 0xb5, 0x9e, 0x47, 0xf3, 0xea, 0x77, 0xef, 0x73,
    0x0e, 0x93, 0xf2, 0xe1, 0x1b, 0xde, 0xd5, 0xfa, 0x5b, 0xe8, 0x8c, 0xa3,
    0x42, 0x30, 0x40, 0x30, 0x0f, 0x06, 0x03, 0x55, 0x1d, 0x13, 0x01, 0x01,
    0xff, 0x04, 0x05, 0x30, 0x03, 0x01, 0x01, 0xff, 0x30, 0x0e, 0x06, 0x03,
    0x55, 0x1d, 0x0f, 0x01, 0x01, 0xff, 0x04, 0x04, 0x03, 0x02, 0x01, 0x06,
    0x30, 0x1d, 0x06, 0x03, 0x55, 0x1d, 0x0e, 0x04, 0x16, 0x04, 0x14, 0x0d,
    0x9c, 0x04, 0xeb, 0x83, 0x29, 0xc8, 0xac, 0x58, 0xcc, 0x77, 0x0e, 0x00,
    0xce, 0xe4, 0x8f, 0x51, 0x30, 0xa2, 0xb6, 0x30, 0x0a, 0x06, 0x08, 0x2a,
    0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x03, 0x03, 0x69, 0x00, 0x30, 0x66,
    0x02, 0x31, 0x00, 0x9b, 0xfd, 0x58, 0x5c, 0x17, 0xcd, 0xa9, 0x47, 0xeb,
    0xdf, 0x04, 0x63, 0xbe, 0x9f, 0x3b, 0x89, 0x4d, 0x5c, 0xc6, 0xad, 0xbb,
    0x74, 0xc8, 0xa9, 0xed, 0x61, 0x28, 0x14, 0x01, 0x42, 0xbb, 0xb2, 0xe1,
    0xc1, 0xc6, 0x06, 0x79, 0xc4, 0xe9, 0x00, 0xc9, 0x89, 0xc7, 0x53, 0xea,
    0x96, 0x41, 0x44, 0x02, 0x31, 0x00, 0xbd, 0x9b, 0xdb, 0x7d, 0xc1, 0xd4,
    0x11, 0x60, 0xeb, 0x29, 0x0b, 0xa2, 0xd5, 0x46, 0xe7, 0xd1, 0xa9, 0x7d,
    0x91, 0x9f, 0xab, 0xe9, 0x5d, 0x03, 0x6f, 0x8d, 0xd3, 0xab, 0xba, 0x9f,
    0xe8, 0x48, 0xe7, 0xcc, 0xa0, 0x5a, 0xe1, 0x4d, 0x27, 0x5a, 0xa3, 0x77,
    0xee, 0x9b, 0xf1, 0x9f, 0x88, 0x1f,
};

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

fn writeUnsigned(v: u64) void {
    if (v == 0) {
        std.io.writeByte('0');
        return;
    }
    var buf: [20]u8 = undefined;
    var n: usize = 0;
    var x = v;
    while (x > 0) {
        buf[n] = '0' + @intCast(u8, x % 10);
        n += 1;
        x = x / 10;
    }
    while (n > 0) {
        n -= 1;
        std.io.writeByte(buf[n]);
    }
}

fn copy(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[i] = src[i];
}

fn zero(dst: []u8) void {
    var i: usize = 0;
    while (i < dst.len) : (i += 1) dst[i] = 0;
}

fn load16(in: []const u8, off: usize) usize {
    return (@intCast(usize, in[off]) << 8) | @intCast(usize, in[off + 1]);
}

fn load24(in: []const u8, off: usize) usize {
    return (@intCast(usize, in[off]) << 16) |
        (@intCast(usize, in[off + 1]) << 8) |
        @intCast(usize, in[off + 2]);
}

fn readBe64(bytes: []const u8) u64 {
    var v: u64 = 0;
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) v = (v << 8) | @intCast(u64, bytes[i]);
    return v;
}

fn lowMask(bits: u32) u64 {
    if (bits >= 64) return ~@as(u64, 0);
    return (@as(u64, 1) << @intCast(u64, bits)) - 1;
}

fn derivePk(sk_seed: []const u8, pk_seed: []const u8, out: []u8) void {
    var adrs: slh.Adrs = undefined;
    slh.adrsZero(adrs[0..]);
    slh.adrsSetLayer(adrs[0..], @intCast(u32, P.d - 1));
    slh.adrsSetTree(adrs[0..], 0);
    var root: [slh.MAX_N]u8 = undefined;
    slh.xmssNode(root[0..P.n], sk_seed, 0, @intCast(u32, P.hm), pk_seed, adrs[0..], P);
    copy(out[0..P.n], pk_seed[0..P.n]);
    copy(out[P.n .. 2 * P.n], root[0..P.n]);
}

// FIPS 205 pure SLH-DSA sign (test-only) over the X.509 empty context.
fn signSlh(msg: []const u8, sig: []u8) void {
    var r: [slh.MAX_N]u8 = undefined;
    var i: usize = 0;
    while (i < P.n) : (i += 1) r[i] = @intCast(u8, 0x40 + i);
    var enc: [8192]u8 = undefined;
    enc[0] = 0;
    enc[1] = 0;
    copy(enc[2 .. 2 + msg.len], msg);
    var digest: [slh.MAX_M]u8 = undefined;
    slh.hMsg(P, r[0..P.n], g_root_pkseed[0..], g_root_pk[P.n .. 2 * P.n], enc[0 .. 2 + msg.len], digest[0..P.m]);
    var md_len: usize = (P.k * P.a + 7) / 8;
    var tree_len: usize = (P.h - P.hm + 7) / 8;
    var leaf_len: usize = (P.hm + 7) / 8;
    var tree_id: u64 = readBe64(digest[md_len .. md_len + tree_len]) & lowMask(@intCast(u32, P.h - P.hm));
    var leaf_id: u32 = @intCast(u32, readBe64(digest[md_len + tree_len .. md_len + tree_len + leaf_len]) & lowMask(@intCast(u32, P.hm)));
    copy(sig[0..P.n], r[0..P.n]);
    var fors_len: usize = P.k * (P.a + 1) * P.n;
    var adrs: slh.Adrs = undefined;
    slh.adrsZero(adrs[0..]);
    slh.adrsSetTree(adrs[0..], tree_id);
    slh.adrsSetTypeClear(adrs[0..], slh.ADRS_FORS_TREE);
    slh.adrsSetKeypair(adrs[0..], leaf_id);
    slh.forsSign(sig[P.n .. P.n + fors_len], digest[0..md_len], g_root_sk[0..], g_root_pkseed[0..], adrs[0..], P);
    var pk_fors: [slh.MAX_N]u8 = undefined;
    slh.forsPkFromSig(pk_fors[0..P.n], sig[P.n .. P.n + fors_len], digest[0..md_len], g_root_pkseed[0..], adrs[0..], P);
    var ht_len: usize = (P.h + P.d * P.len) * P.n;
    slh.htSign(sig[P.n + fors_len .. P.n + fors_len + ht_len], pk_fors[0..P.n], g_root_sk[0..], g_root_pkseed[0..], tree_id, leaf_id, P);
}

const W = struct { b: []u8, n: usize };

fn wByte(w: *W, c: u8) void {
    w.b[w.n] = c;
    w.n += 1;
}

fn wBytes(w: *W, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) w.b[w.n + i] = s[i];
    w.n += s.len;
}

fn wHeader(w: *W, tag: u8, n: usize) void {
    wByte(w, tag);
    if (n < 0x80) {
        wByte(w, @intCast(u8, n));
    } else if (n <= 0xff) {
        wByte(w, 0x81);
        wByte(w, @intCast(u8, n));
    } else if (n <= 0xffff) {
        wByte(w, 0x82);
        wByte(w, @intCast(u8, n >> 8));
        wByte(w, @intCast(u8, n & 0xff));
    } else {
        wByte(w, 0x83);
        wByte(w, @intCast(u8, (n >> 16) & 0xff));
        wByte(w, @intCast(u8, (n >> 8) & 0xff));
        wByte(w, @intCast(u8, n & 0xff));
    }
}

fn wTlv(w: *W, tag: u8, content: []const u8) void {
    wHeader(w, tag, content.len);
    wBytes(w, content);
}

fn makeName(out: []u8, cn: []const u8) usize {
    var atv_buf: [96]u8 = undefined;
    var atv = W{ .b = atv_buf[0..], .n = 0 };
    wTlv(&atv, 0x06, CN_OID[0..]);
    wTlv(&atv, 0x0c, cn);
    var set_buf: [128]u8 = undefined;
    var set = W{ .b = set_buf[0..], .n = 0 };
    wTlv(&set, 0x31, atv.b[0..atv.n]);
    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, set.b[0..set.n]);
    return w.n;
}

fn makeAlgId(out: []u8, oid: []const u8) usize {
    var inner_buf: [32]u8 = undefined;
    var inner = W{ .b = inner_buf[0..], .n = 0 };
    wTlv(&inner, 0x06, oid);
    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, inner.b[0..inner.n]);
    return w.n;
}

fn makeSpki(out: []u8, oid: []const u8, key: []const u8) usize {
    var alg_buf: [48]u8 = undefined;
    const alg = makeAlgId(alg_buf[0..], oid);
    var bits_buf: [64]u8 = undefined;
    var bits = W{ .b = bits_buf[0..], .n = 0 };
    wHeader(&bits, 0x03, key.len + 1);
    wByte(&bits, 0);
    wBytes(&bits, key);
    var w = W{ .b = out, .n = 0 };
    wHeader(&w, 0x30, alg + bits.n);
    wBytes(&w, alg_buf[0..alg]);
    wBytes(&w, bits.b[0..bits.n]);
    return w.n;
}

fn makeValidity(out: []u8) usize {
    var w = W{ .b = out, .n = 0 };
    wHeader(&w, 0x30, 30);
    wTlv(&w, 0x17, "240101000000Z");
    wTlv(&w, 0x17, "300101000000Z");
    return w.n;
}

fn makeSan(out: []u8, dns: []const u8) usize {
    var gn_buf: [64]u8 = undefined;
    var gn = W{ .b = gn_buf[0..], .n = 0 };
    wHeader(&gn, 0x82, dns.len);
    wBytes(&gn, dns);
    var seq_buf: [96]u8 = undefined;
    var seq = W{ .b = seq_buf[0..], .n = 0 };
    wTlv(&seq, 0x30, gn.b[0..gn.n]);
    var oct_buf: [128]u8 = undefined;
    var oct = W{ .b = oct_buf[0..], .n = 0 };
    wTlv(&oct, 0x04, seq.b[0..seq.n]);
    var ext_content_buf: [160]u8 = undefined;
    var ext_content = W{ .b = ext_content_buf[0..], .n = 0 };
    wTlv(&ext_content, 0x06, SAN_OID[0..]);
    wBytes(&ext_content, oct.b[0..oct.n]);
    var ext_buf: [176]u8 = undefined;
    var ext = W{ .b = ext_buf[0..], .n = 0 };
    wTlv(&ext, 0x30, ext_content.b[0..ext_content.n]);
    var exts_buf: [192]u8 = undefined;
    var exts = W{ .b = exts_buf[0..], .n = 0 };
    wHeader(&exts, 0x30, ext.n);
    wBytes(&exts, ext.b[0..ext.n]);
    var wrap_buf: [208]u8 = undefined;
    var wrap = W{ .b = wrap_buf[0..], .n = 0 };
    wTlv(&wrap, 0xa3, exts.b[0..exts.n]);
    copy(out[0..wrap.n], wrap.b[0..wrap.n]);
    return wrap.n;
}

fn makeTbs(out: []u8, issuer: []const u8, subject: []const u8, spki: []const u8) usize {
    var ver_buf: [16]u8 = undefined;
    var ver = W{ .b = ver_buf[0..], .n = 0 };
    var int_two: [1]u8 = undefined;
    int_two[0] = 2;
    wTlv(&ver, 0x02, int_two[0..]);
    var ver_wrap_buf: [24]u8 = undefined;
    var ver_wrap = W{ .b = ver_wrap_buf[0..], .n = 0 };
    wTlv(&ver_wrap, 0xa0, ver.b[0..ver.n]);

    var serial_buf: [8]u8 = undefined;
    var serial = W{ .b = serial_buf[0..], .n = 0 };
    var int_one: [1]u8 = undefined;
    int_one[0] = 1;
    wTlv(&serial, 0x02, int_one[0..]);

    var alg_buf: [48]u8 = undefined;
    const alg = makeAlgId(alg_buf[0..], OID_SLH[0..]);

    var validity_buf: [64]u8 = undefined;
    const validity = makeValidity(validity_buf[0..]);

    var san_buf: [256]u8 = undefined;
    const san = makeSan(san_buf[0..], HOST);

    var content_buf: [2048]u8 = undefined;
    var c = W{ .b = content_buf[0..], .n = 0 };
    wBytes(&c, ver_wrap.b[0..ver_wrap.n]);
    wBytes(&c, serial.b[0..serial.n]);
    wBytes(&c, alg_buf[0..alg]);
    wBytes(&c, issuer);
    wBytes(&c, validity_buf[0..validity]);
    wBytes(&c, subject);
    wBytes(&c, spki);
    wBytes(&c, san_buf[0..san]);

    var w = W{ .b = out, .n = 0 };
    wTlv(&w, 0x30, c.b[0..c.n]);
    return w.n;
}

fn makeCert(out: []u8, tbs: []const u8, sig: []const u8) usize {
    var alg_buf: [48]u8 = undefined;
    const alg = makeAlgId(alg_buf[0..], OID_SLH[0..]);
    var bits_buf: [slh.MAX_SIG + 8]u8 = undefined;
    var bits = W{ .b = bits_buf[0..], .n = 0 };
    wHeader(&bits, 0x03, sig.len + 1);
    wByte(&bits, 0);
    wBytes(&bits, sig);
    var w = W{ .b = out, .n = 0 };
    wHeader(&w, 0x30, tbs.len + alg + bits.n);
    wBytes(&w, tbs);
    wBytes(&w, alg_buf[0..alg]);
    wBytes(&w, bits.b[0..bits.n]);
    return w.n;
}

fn initRootIdentity() void {
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        g_root_sk[i] = @intCast(u8, 0x11 + i);
        g_root_pkseed[i] = @intCast(u8, 0x40 + i);
    }
    var leaf_sk: [16]u8 = undefined;
    var leaf_pkseed: [16]u8 = undefined;
    i = 0;
    while (i < 16) : (i += 1) {
        leaf_sk[i] = @intCast(u8, 0x31 + i);
        leaf_pkseed[i] = @intCast(u8, 0x60 + i);
    }
    derivePk(g_root_sk[0..], g_root_pkseed[0..], g_root_pk[0..]);
    derivePk(leaf_sk[0..], leaf_pkseed[0..], g_leaf_pk[0..]);
}

fn checkRootBundle() void {
    const rb = pq.pqTestBundle();
    ck(rb.len == 106, "pq test bundle length");
    ck(pq.pqTestAnchorCount() == 1, "pq test anchor count");
    ck(rootca.anchorCount() == 118, "classical anchor count unchanged");
    ck(rootca.bundle().len == 55710, "classical bundle unchanged");

    x509.trustStoreLoad(&g_pq_arena, rb, &g_pq_store) catch @panic("pq test store load");
    ck(g_pq_store.anchors.len == 1, "pq test store anchor count");
    const a = g_pq_store.anchors[0];
    ck(a.not_before == 1704067200, "pq root not_before");
    ck(a.not_after == 1893456000, "pq root not_after");

    var spki_buf: [64]u8 = undefined;
    const spki_len = makeSpki(spki_buf[0..], OID_SLH[0..], g_root_pk[0..]);
    ck(spki_len == 50, "derived root spki length");
    ck(eq(a.spki, spki_buf[0..spki_len]), "pq root spki provenance");

    std.io.write("pqroots bundle ");
    writeUnsigned(@intCast(u64, rb.len));
    std.io.write(" anchors ");
    writeUnsigned(@intCast(u64, pq.pqTestAnchorCount()));
    std.io.writeByte('\n');
}

fn buildLeaf(out: []u8) usize {
    const a = g_pq_store.anchors[0];
    var leaf_subject_buf: [128]u8 = undefined;
    const leaf_subject_len = makeName(leaf_subject_buf[0..], HOST);
    var leaf_spki_buf: [64]u8 = undefined;
    const leaf_spki_len = makeSpki(leaf_spki_buf[0..], OID_SLH[0..], g_leaf_pk[0..]);

    var tbs_buf: [4096]u8 = undefined;
    const tbs_len = makeTbs(tbs_buf[0..], a.subject, leaf_subject_buf[0..leaf_subject_len], leaf_spki_buf[0..leaf_spki_len]);
    signSlh(tbs_buf[0..tbs_len], g_sig[0..P.sig_bytes]);
    return makeCert(out, tbs_buf[0..tbs_len], g_sig[0..P.sig_bytes]);
}

fn checkPqChain() void {
    var leaf_buf: [32768]u8 = undefined;
    const leaf_len = buildLeaf(leaf_buf[0..]);

    var one: [1][]const u8 = undefined;
    const no_inters = one[0..0];

    x509.x509VerifyChainPolicy(&g_pq_arena, leaf_buf[0..leaf_len], no_inters, &g_pq_store, HOST, NOW, x509.strict_policy) catch @panic("pq chain verify");

    var bad_buf: [32768]u8 = undefined;
    copy(bad_buf[0..leaf_len], leaf_buf[0..leaf_len]);
    bad_buf[leaf_len - 1] = bad_buf[leaf_len - 1] ^ 0x01;
    var got_bad: bool = false;
    x509.x509VerifyChainPolicy(&g_pq_arena, bad_buf[0..leaf_len], no_inters, &g_pq_store, HOST, NOW, x509.strict_policy) catch |e| {
        got_bad = e == error.BadSignature;
    };
    ck(got_bad, "bad pq signature rejected");

    var got_wrong: bool = false;
    x509.x509VerifyChainPolicy(&g_pq_arena, leaf_buf[0..leaf_len], no_inters, &g_cls_rootca, HOST, NOW, x509.strict_policy) catch |e| {
        got_wrong = e == error.UnknownIssuer;
    };
    ck(got_wrong, "wrong root rejected");

    std.io.write("pq_chain 1\npq_bad_sig 1\npq_wrong_root 1\n");
}

fn checkClassicalChain() void {
    rootca.loadStore(&g_cls_arena, &g_cls_rootca) catch @panic("classical store load");
    ck(g_cls_rootca.anchors.len == 118, "classical store anchors");

    var root_cert: x509.Cert = undefined;
    x509.x509Parse(ecdsa_root_der[0..], &root_cert) catch @panic("classical root parse");
    g_chain_anchor[0] = x509.TrustAnchor{
        .subject = root_cert.subject,
        .spki = root_cert.spki,
        .not_before = root_cert.not_before,
        .not_after = root_cert.not_after,
    };
    g_chain_store = x509.TrustStore{ .anchors = g_chain_anchor[0..] };

    var inters = [_][]const u8{ecdsa_int_der[0..]};
    x509.x509VerifyChainPolicy(&g_cls_arena, ecdsa_leaf_der[0..], inters[0..], &g_chain_store, "leaf-verify.example.test", 1735689600, x509.strict_policy) catch @panic("classical chain verify");

    std.io.write("classical_chain 1\n");
}

fn checkHybrid() void {
    var rng_x = rand.xoshiroInit(0x7839000000000001);
    var x_client_share: [1216]u8 = undefined;
    var x_state: hy.X25519MlKem768State = undefined;
    hy.hybridX25519MlKem768ClientKeygen(&rng_x, &x_client_share, &x_state) catch @panic("x hybrid keygen");
    var x_server_share: [1120]u8 = undefined;
    var x_server_ss: [64]u8 = undefined;
    hy.hybridX25519MlKem768ServerExchange(&rng_x, &x_client_share, &x_server_share, &x_server_ss) catch @panic("x hybrid server");
    var x_client_ss: [64]u8 = undefined;
    hy.hybridX25519MlKem768ClientFinish(&x_state, &x_server_share, &x_client_ss) catch @panic("x hybrid client");
    ck(eq(x_server_ss[0..], x_client_ss[0..]), "x hybrid handshake secret");

    var rng_p = rand.xoshiroInit(0x7839000000000002);
    var p_client_share: [1249]u8 = undefined;
    var p_state: hy.SecP256r1MlKem768State = undefined;
    hy.hybridP256MlKem768ClientKeygen(&rng_p, &p_client_share, &p_state) catch @panic("p hybrid keygen");
    var p_server_share: [1153]u8 = undefined;
    var p_server_ss: [64]u8 = undefined;
    hy.hybridP256MlKem768ServerExchange(&rng_p, &p_client_share, &p_server_share, &p_server_ss) catch @panic("p hybrid server");
    var p_client_ss: [64]u8 = undefined;
    hy.hybridP256MlKem768ClientFinish(&p_state, &p_server_share, &p_client_ss) catch @panic("p hybrid client");
    ck(eq(p_server_ss[0..], p_client_ss[0..]), "p hybrid handshake secret");

    std.io.write("hybrid_x25519 1\nhybrid_p256 1\n");
}

fn checkKats() void {
    const sk = pq.shakeKats();
    const mk = pq.mlkemKats();
    const dk = pq.mldsaKats();
    const lk = pq.slhdsaKats();
    const hk = pq.hybridKats();
    ck(sk.len == 16, "shake kat count");
    ck(mk.len == 9, "mlkem kat count");
    ck(dk.len == 6, "mldsa kat count");
    ck(lk.len == 12, "slhdsa kat count");
    ck(hk.len == 2, "hybrid kat count");
    ck(pq.shakeKats().len == sk.len, "shake deterministic");
    ck(pq.mlkemKats().len == mk.len, "mlkem deterministic");
    ck(pq.mldsaKats().len == dk.len, "mldsa deterministic");
    ck(pq.slhdsaKats().len == lk.len, "slhdsa deterministic");
    ck(pq.hybridKats().len == hk.len, "hybrid deterministic");
    ck(sk[0].name.len != 0 and mk[0].name.len != 0, "kat names present");
    ck(dk[0].name.len != 0 and lk[0].name.len != 0, "kat names present 2");
    ck(hk[0].name.len != 0, "kat names present 3");

    std.io.write("kats ");
    writeUnsigned(@intCast(u64, sk.len));
    std.io.writeByte(' ');
    writeUnsigned(@intCast(u64, mk.len));
    std.io.writeByte(' ');
    writeUnsigned(@intCast(u64, dk.len));
    std.io.writeByte(' ');
    writeUnsigned(@intCast(u64, lk.len));
    std.io.writeByte(' ');
    writeUnsigned(@intCast(u64, hk.len));
    std.io.writeByte('\n');
}

fn checkDowngrade() void {
    var random: [32]u8 = undefined;
    zero(random[0..]);
    random[24] = 0x44;
    random[25] = 0x4f;
    random[26] = 0x57;
    random[27] = 0x4e;
    random[28] = 0x47;
    random[29] = 0x52;
    random[30] = 0x44;
    random[31] = 0x01;
    ck(tls.hasDowngradeSentinel(random[0..]), "downgrade sentinel detected");
    random[31] = 0x00;
    ck(!tls.hasDowngradeSentinel(random[0..]), "downgrade sentinel absent");

    std.io.write("downgrade 1\n");
}

pub fn main() void {
    initRootIdentity();
    checkRootBundle();
    checkClassicalChain();
    checkPqChain();
    checkHybrid();
    checkKats();
    checkDowngrade();

    std.io.write("pq roots ok\n");
}
