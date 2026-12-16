const std = @import("std");
const Pair = struct { i32, i32 };
const S = struct { a: i32, t: Pair };

pub fn main() void {
    var s: S = S{ .a = 8, .t = undefined };
    std.io.printInt(s.a);
    std.io.writeByte('\n');
}
