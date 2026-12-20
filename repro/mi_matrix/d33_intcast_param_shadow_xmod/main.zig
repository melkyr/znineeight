const std = @import("std");
const mid = @import("scope_mid.zig");

pub fn main() void {
    std.io.write("D33=");
    std.io.printInt(mid.f("x", 5));
    std.io.write("\n");
}
