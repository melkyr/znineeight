// stdlib_pq_test_registry_xmod — STDLIB std_pq_test (L5) registry GREEN fixture.
//
// std_pq_test.zig is a PURE (no imports, no allocation) Z98 module that owns
// the committed PQ KAT/downgrade/root byte vectors. This fixture asserts the
// registry interface: PqKat plus the five accessors (shakeKats, mlkemKats,
// mldsaKats, slhdsaKats, hybridKats) return deterministic []const PqKat
// slices, and no KAT name is duplicated within a set.
//
// Task 3 adds the malformed-vector contract: hexDecode rejects an invalid hex
// nibble, a truncated source, and a wrong decoded length with a clean status
// (never a trap), and hexNibble returns 0xFF for non-hex bytes.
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

// decodeOk asserts a valid hex string decodes to the requested byte length.
fn decodeOk(src: []const u8, out: []u8, want_len: usize, what: []const u8) void {
    var r = pq.hexDecode(src, out);
    ck(r.status == .ok, what);
    ck(r.len == want_len, what);
}

// decodeFails asserts malformed input reports the expected status, a zero
// decoded length, and does not trap.
fn decodeFails(src: []const u8, out: []u8, want: pq.HexDecodeStatus, what: []const u8) void {
    var r = pq.hexDecode(src, out);
    ck(r.status == want, what);
    ck(r.len == 0, what);
}

pub fn main() void {
    checkSet("shake deterministic/unique", pq.shakeKats(), pq.shakeKats());
    checkSet("mlkem deterministic/unique", pq.mlkemKats(), pq.mlkemKats());
    checkSet("mldsa deterministic/unique", pq.mldsaKats(), pq.mldsaKats());
    checkSet("slhdsa deterministic/unique", pq.slhdsaKats(), pq.slhdsaKats());
    checkSet("hybrid deterministic/unique", pq.hybridKats(), pq.hybridKats());

    // Task 3 hardening: malformed vector data must return a clean status and
    // never trap (invalid nibble, truncated source, wrong decoded length).
    ck(pq.hexNibble('0') == 0, "nibble 0");
    ck(pq.hexNibble('9') == 9, "nibble 9");
    ck(pq.hexNibble('a') == 10, "nibble a");
    ck(pq.hexNibble('F') == 15, "nibble F");
    ck(pq.hexNibble('g') == 0xFF, "nibble g invalid");
    ck(pq.hexNibble(0) == 0xFF, "nibble NUL invalid");

    var good: [4]u8 = undefined;
    decodeOk("deadbeef", good[0..], 4, "decode deadbeef");
    ck(good[0] == 0xde and good[1] == 0xad and good[2] == 0xbe and good[3] == 0xef,
        "decode deadbeef bytes");

    var empty_out: [1]u8 = undefined;
    var empty_r = pq.hexDecode("", empty_out[0..0]);
    ck(empty_r.status == .ok, "empty decode ok");
    ck(empty_r.len == 0, "empty decode len");

    var one: [1]u8 = undefined;
    decodeFails("0g", one[0..], .invalid_nibble, "invalid nibble g");
    decodeFails("zz", one[0..], .invalid_nibble, "invalid nibble z");
    decodeFails("0 ", one[0..], .invalid_nibble, "invalid nibble space");

    var four: [4]u8 = undefined;
    decodeFails("dead", four[0..], .truncated, "truncated source");

    var two: [2]u8 = undefined;
    decodeFails("deadbeef", two[0..], .wrong_length, "wrong decoded length");
    decodeFails("abc", two[0..], .wrong_length, "odd source length");

    if (g_fail == 0) {
        std.io.write("pq registry ok\n");
    } else {
        std.io.write("pq registry FAIL\n");
    }
}
