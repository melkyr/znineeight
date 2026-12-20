const std = @import("std");

var a: [2][]const u8 = .{ "alpha\r\n", "beta\r\n" };

fn show(x: [2][]const u8) void {
    std.io.write(x[0]);
    std.io.writeByte('|');
    std.io.write(x[1]);
}

pub fn main() void {
    show(a);
}
