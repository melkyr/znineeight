// mingw_longlong_c89_xmod — P5-M2 I2 C89 warning-policy repro.
//
// PURPOSE: force 64-bit Z98 literals/types into a `-osw` dump so the emitted C
// carries `long long` / `unsigned long long` and `ULL` constant suffixes. Under
// `-std=c89 -pedantic -Wall`, MinGW gcc reports only `-Wlong-long` for these
// constructs; under `-std=c89 -pedantic -Wall -Wno-long-long` the same file is
// clean. This fixture pins the sanctioned-extension boundary; it is not a
// blanket warning-suppression test.
//
// The 32-bit frozen layout (i64/u64/f64 = size 8, align 8) has no C89 type, so
// the compiler uses `long long` deliberately. This is the sanctioned 64-bit
// extension; the warning policy documents it and gates it, rather than hiding
// unrelated diagnostics.
//
// Dump:
//   <zig1> -osw --output-dir <out> \
//     repro/mi_matrix/mingw_longlong_c89_xmod/main.zig
const std = @import("std");

pub fn main() void {
    var x: u64 = 0x9E3779B97F4A7C15;
    x = x *% 2685821657736338717;
    x ^= x >> 33;
    if (x == 0) {
        std.os.exit(1);
    }
    const y: i64 = @bitCast(i64, x);
    if (y < 0) {
        std.io.write("neg\n");
    } else {
        std.io.write("pos\n");
    }
}
