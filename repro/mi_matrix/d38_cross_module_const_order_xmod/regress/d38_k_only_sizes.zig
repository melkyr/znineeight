const std = @import("std");
const a = @import("d38_k_only_mod_a.zig");
const b = @import("d38_k_only_mod_b.zig");

pub fn main() void {
    std.io.printInt(@intCast(i32, @sizeOf(a.A)));
    std.io.writeByte(' ');
    std.io.printInt(@intCast(i32, @sizeOf(b.B)));
    std.io.write("\n");
}
