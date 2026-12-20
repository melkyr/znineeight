const std = @import("std");
const S = struct { a: i32, b: []const u8 };

pub fn main() void {
    var s: S = undefined;
    s = S{ .a = 1, .b = undefined };
    std.io.printInt(s.a);
    std.io.writeByte('\n');
}
