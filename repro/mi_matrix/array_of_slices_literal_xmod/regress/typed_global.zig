const std = @import("std");

var a: [2][]const u8 = [2][]const u8{ "alpha\r\n", "beta\r\n" };

pub fn main() void {
    std.io.write(a[0]);
    std.io.writeByte('|');
    std.io.write(a[1]);
}
