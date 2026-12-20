const std = @import("std");
const lib = @import("d32_owner_lib.zig");

const MAX_CELLS: usize = 1;

const Own = struct {
    cells: [MAX_CELLS]u8,
    n: u8,
};

pub fn main() void {
    std.io.printInt(@intCast(i32, @sizeOf(lib.S)));
    std.io.writeByte(' ');
    std.io.printInt(@intCast(i32, @sizeOf(Own)));
    std.io.write("\n");
}
