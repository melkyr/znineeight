// stdlib_owc_literal_xmod — emitted-C literal bound regression (Task 2F).
//
// `std_pq_test.slhdsaKats()` owns four SLH-DSA KAT vectors whose hex strings
// are larger than 65535 bytes (71328 / 99712). OpenWatcom silently truncates a
// single emitted C string literal > 65535 bytes, so the generated C must chunk
// them into adjacent C89 literals. This fixture forces the module (and its
// startup hexDecode initializer) into the translation unit and checks the
// decoded bytes by exact length and byte-sum. The companion
// `scripts/compiler/check_c_string_literal_len.sh` asserts the generated-C
// invariant directly: no single literal token > 65535 bytes.
//
// GREEN (contract): deterministic byte-exact stdout `owc literal ok\n`
// (RUNRC=0). A mismatch increments g_fail and calls @panic.
const std = @import("std");
const pq = @import("std_pq_test.zig");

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

fn findKat(name: []const u8) pq.PqKat {
    var kats = pq.slhdsaKats();
    var i: usize = 0;
    while (i < kats.len) : (i += 1) {
        if (eq(kats[i].name, name)) return kats[i];
    }
    @panic("missing slhdsa kat");
    return kats[0];
}

fn sumBytes(b: []const u8) u32 {
    var s: u32 = 0;
    var i: usize = 0;
    while (i < b.len) : (i += 1) {
        s += @intCast(u32, b[i]);
    }
    return s;
}

fn checkKat(name: []const u8, want_len: usize, want_sum: u32) void {
    var k = findKat(name);
    ck(k.expected.len == want_len, name);
    ck(sumBytes(k.expected) == want_sum, name);
}

pub fn main() void {
    // The four KAT hex strings above 65535 source bytes; decoded lengths are
    // 35664 / 49856 and the sums pin every decoded byte.
    checkKat("slhdsa-sha2-192f-acvp-good", 35664, 4558155);
    checkKat("slhdsa-sha2-256f-acvp-good", 49856, 6360385);
    checkKat("slhdsa-shake-192f-acvp-good", 35664, 4544974);
    checkKat("slhdsa-shake-256f-acvp-good", 49856, 6337174);

    if (g_fail == 0) {
        std.io.write("owc literal ok\n");
    } else {
        std.io.write("owc literal FAIL\n");
    }
}
