const std = @import("std");
const E = error{Boom};
const S = struct { a: i32, b: E!i32 };

pub fn main() void {
    var s: S = S{ .a = 6, .b = undefined };
    std.io.printInt(s.a);
    std.io.writeByte('\n');
}
