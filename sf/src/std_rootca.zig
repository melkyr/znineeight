// std_rootca.zig — Z98 std lib: bundled classical root trust store and TLS
// time gate (M1 spec §8.5).
//
// Contract: bundle() returns the shipped Z98CA100 byte array generated from
// examples/z98/demo/tls_demo/ca_store.bin (118 classical anchors, 55,710 B).
// anchorCount() reports the shipped anchor count. loadStore() wraps the
// existing std_x509.trustStoreLoad over that bundle; it needs the caller's
// arena for the TrustAnchor records and the copied subject/SPKI bytes (the
// focused fixture uses 512 KiB). timeGate is the inclusive
// 2026-01-01T00:00:00Z..2038-01-19T03:14:07Z window (1767225600..2147483647).
//
// This module does not add a DER-root list and does not change TLS certificate
// policy: std_tls still performs the not-before/not-after validity check using
// a caller-supplied now_unix.
const x509 = @import("std_x509.zig");
const arena_mod = @import("std_arena.zig");
const data = @import("std_rootca_data.zig");
const pq_test = @import("std_pq_test.zig");

pub const RootCaError = error{ Corrupt, OutOfMemory };

pub fn bundle() []const u8 {
    return data.bytes[0..];
}

pub fn anchorCount() u32 {
    return 118;
}

// Test-only PQ trust roots (M4B Task 12). These forward to the committed
// vectors in `std_pq_test`; they are NOT production PQ roots, do not extend
// the shipped classical bundle, and do not change `anchorCount()`.
pub fn pqTestBundle() []const u8 {
    return pq_test.pqTestBundle();
}

pub fn pqTestAnchorCount() u32 {
    return pq_test.pqTestAnchorCount();
}

pub fn loadStore(arena: *arena_mod.Arena, out: *x509.TrustStore) RootCaError!void {
    try x509.trustStoreLoad(arena, bundle(), out);
}

pub fn timeGate(unix: i64) bool {
    if (unix < 1767225600) return false;
    if (unix > 2147483647) return false;
    return true;
}
