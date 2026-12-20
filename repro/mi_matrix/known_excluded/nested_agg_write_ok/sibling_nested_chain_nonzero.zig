// D7.3 nonzero-index regression: the inner array-field index must address the
// real element (`&(*base)[idx]`), not scale the whole array pointer. GREEN
// contract: stdout `7 9\n`, rc 0; baseline prints `0 0\n`.
const std = @import("std");

const Inner = struct { bytes: [2]u8 };
const Mid = struct { inner: Inner };
const Outer = struct { mids: [2]Mid };

var outers: [2]Outer = undefined;

fn fill(dst: []u8, a: u8, b: u8) void {
    dst[0] = a;
    dst[1] = b;
}

pub fn main() void {
    fill(outers[1].mids[1].inner.bytes[0..], 7, 9);
    std.io.printInt(@intCast(i32, outers[1].mids[1].inner.bytes[0]));
    std.io.writeByte(' ');
    std.io.printInt(@intCast(i32, outers[1].mids[1].inner.bytes[1]));
    std.io.writeByte('\n');
}
