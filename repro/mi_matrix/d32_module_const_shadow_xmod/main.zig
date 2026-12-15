const std = @import("std");
const lib = @import("lib.zig");

const MAX_CELLS: usize = 1;

pub fn main() void {
    std.io.write("D32 main=");
    std.io.printInt(@sizeOf(lib.S));
    std.io.write("\n");
}
