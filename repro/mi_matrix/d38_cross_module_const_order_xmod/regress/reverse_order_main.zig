const std = @import("std");
const b = @import("reverse_order_mod_b.zig");
const a = @import("reverse_order_mod_a.zig");

pub fn main() void {
    std.io.write("D38rev=");
    std.io.printInt(@intCast(i32, @sizeOf(a.A)));
    std.io.writeByte(' ');
    std.io.printInt(@intCast(i32, @sizeOf(b.B)));
    std.io.writeByte(' ');
    std.io.printInt(@intCast(i32, a.qval()));
    std.io.writeByte(' ');
    std.io.printInt(@intCast(i32, b.qval()));
    std.io.write("\n");
}
