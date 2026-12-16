const std = @import("std");
const U = union(enum) { x: i32, s: []const u8 };
const U2 = union(enum) { a: []const u8, b: []const u8 };

pub fn main() void {
    var u1: U = U{ .x = undefined };
    _ = u1;
    var u2: U = U{ .s = undefined };
    _ = u2;
    var u3: U2 = U2{ .b = undefined };
    _ = u3;
    std.io.write("tagged=ok\n");
}
