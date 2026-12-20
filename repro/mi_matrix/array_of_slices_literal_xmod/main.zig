// array_of_slices_literal_xmod — D30 compile-FAIL fixture (check/dump rc=0, gcc FAIL).
//
// D30: a string-literal element expected as a slice (`[]const u8`) in an untyped
// array literal is not coerced to a slice. Canonical shape:
//   var a: [2][]const u8 = .{ "alpha\r\n", "beta\r\n" };
//
// Seed v179 commands:
//   ZIG=/tmp/p5post_v179/zig1_5_clean
//   "$ZIG" --check -ffast repro/mi_matrix/array_of_slices_literal_xmod/main.zig
//   # rc=0, no diagnostic
//   "$ZIG" -ffast --dump-c89 --output-dir /tmp/d30_dump \
//     repro/mi_matrix/array_of_slices_literal_xmod/main.zig
//   # rc=0, no diagnostic; emitted main_*.c assigns string pointer temps into
//   # slice-element array in __module_init: zT_0[zT_2] = zT_1; (slice = unsigned char*)
//   gcc -m32 -std=c89 -O0 -Wall -Wno-long-long -Wno-pointer-sign \
//     -Wno-implicit-function-declaration -I /tmp/d30_dump \
//     -c /tmp/d30_dump/main_3F2C7C11.c -o /tmp/d30_main.o
//   # rc=1: incompatible types when assigning to type
//   # 'zT_8F083A69_Slice_zT_0B42B2F8_u' from type 'unsigned char *'
//   # (the older bare-array-assignment symptom no longer emits on v179;
//   # array-copy transport now uses a forced-byte loop — see NOTES.md ladder)
//   bash scripts/stdlib/run_fixtures.sh "$ZIG" \
//     repro/mi_matrix/array_of_slices_literal_xmod
//   # FAIL ... (GCCFAIL)
//
// RED = GCCFAIL (dump rc=0). GREEN = dump/gcc/build/run rc=0; stdout bytes
// `alpha\r\n|beta\r\n`. Recorded in EXPECTED_FAIL.md.
const std = @import("std");

var a: [2][]const u8 = .{ "alpha\r\n", "beta\r\n" };

pub fn main() void {
    std.io.write(a[0]);
    std.io.writeByte('|');
    std.io.write(a[1]);
}
