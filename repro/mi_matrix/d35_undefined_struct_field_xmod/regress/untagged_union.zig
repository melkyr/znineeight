const std = @import("std");
const U = union { s: []const u8, x: i32 };
const UA = union { arr: [4]u8, x: i32 };

pub fn main() void {
    var u: U = U{ .s = undefined };
    _ = u;
    var ua: UA = UA{ .arr = undefined };
    _ = ua;
    std.io.write("untagged=ok\n");
}
