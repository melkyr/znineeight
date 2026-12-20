const std = @import("std");
const a = @import("qualified_nested_a.zig");

var arr: [a.b.C]u8 = undefined;

pub fn main() void {
    _ = arr;
    std.io.printInt(@intCast(i32, @sizeOf(a.b.T)));
    std.io.write("\n");
}
