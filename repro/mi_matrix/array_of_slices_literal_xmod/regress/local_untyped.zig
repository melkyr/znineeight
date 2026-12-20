const std = @import("std");

pub fn main() void {
    var a: [2][]const u8 = .{ "alpha\r\n", "beta\r\n" };
    std.io.write(a[0]);
    std.io.writeByte('|');
    std.io.write(a[1]);
}
