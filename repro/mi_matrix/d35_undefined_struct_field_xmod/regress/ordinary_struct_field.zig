const std = @import("std");
const Inner = struct { x: i32, s: []const u8 };
const Outer = struct { a: i32, b: Inner };

pub fn main() void {
    var o: Outer = Outer{ .a = 1, .b = undefined };
    std.io.printInt(o.a);
    std.io.writeByte('\n');
}
