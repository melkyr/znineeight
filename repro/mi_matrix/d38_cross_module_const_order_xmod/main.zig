const std = @import("std");
const a = @import("mod_a.zig");
const b = @import("mod_b.zig");

pub fn main() void {
    std.io.write("D38=");
    std.io.printInt(@intCast(i32, @sizeOf(a.A)));
    std.io.writeByte(' ');
    std.io.printInt(@intCast(i32, @sizeOf(b.B)));
    std.io.writeByte(' ');
    std.io.printInt(@intCast(i32, a.qval()));
    std.io.writeByte(' ');
    std.io.printInt(@intCast(i32, b.qval()));
    std.io.write("\n");
}
