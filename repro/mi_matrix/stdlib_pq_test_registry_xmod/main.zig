// stdlib_pq_test_registry_xmod — STDLIB std_pq_test (L5) registry GREEN fixture.
//
// std_pq_test.zig is a PURE (no imports, no allocation) Z98 module that owns
// the committed PQ KAT/downgrade/root byte vectors. This fixture asserts the
// registry interface: PqKat plus the five accessors (shakeKats, mlkemKats,
// mldsaKats, slhdsaKats, hybridKats) return deterministic []const PqKat
// slices, and no KAT name is duplicated within a set.
//
// Empty slices are correct at this stage: later KAT tasks append vectors in
// the same commit as their fixture, and the plan's final gate asserts the
// populated accessors are non-empty. This fixture therefore accepts empty
// slices but fails on nondeterministic content or duplicate names.
//
// GREEN (contract): deterministic byte-exact stdout `pq registry ok\n`
// (RUNRC=0). A mismatch increments g_fail and calls @panic; the final
// `pq registry ok` line is emitted only when g_fail == 0.
const std = @import("std");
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

// checkSet compares two independent calls for byte-identical content and
// rejects any duplicate KAT name within the set. Empty sets pass.
fn checkSet(what: []const u8, a: []const pq.PqKat, b: []const pq.PqKat) void {
    ck(a.len == b.len, what);
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        ck(eqBytes(a[i].name, b[i].name), what);
        ck(eqBytes(a[i].input, b[i].input), what);
        ck(eqBytes(a[i].expected, b[i].expected), what);
        var j: usize = i + 1;
        while (j < a.len) : (j += 1) {
            ck(!eqBytes(a[i].name, b[j].name), what);
        }
    }
}

pub fn main() void {
    checkSet("shake deterministic/unique", pq.shakeKats(), pq.shakeKats());
    checkSet("mlkem deterministic/unique", pq.mlkemKats(), pq.mlkemKats());
    checkSet("mldsa deterministic/unique", pq.mldsaKats(), pq.mldsaKats());
    checkSet("slhdsa deterministic/unique", pq.slhdsaKats(), pq.slhdsaKats());
    checkSet("hybrid deterministic/unique", pq.hybridKats(), pq.hybridKats());

    if (g_fail == 0) {
        std.io.write("pq registry ok\n");
    } else {
        std.io.write("pq registry FAIL\n");
    }
}
