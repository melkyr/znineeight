const std = @import("std");
const S = struct { a: i32, b: ?i32 };

pub fn main() void {
    var s: S = S{ .a = 5, .b = undefined };
    std.io.printInt(s.a);
    std.io.writeByte('\n');
}
