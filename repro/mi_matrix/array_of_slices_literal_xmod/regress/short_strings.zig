const std = @import("std");

var a: [2][]const u8 = .{ "aa", "bb" };

pub fn main() void {
    std.io.write(a[0]);
    std.io.writeByte('|');
    std.io.write(a[1]);
    std.io.writeByte('\n');
}
