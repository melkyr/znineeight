const std = @import("std");
const h = @import("expr_constinit_helper.zig");
const K: u32 = 1;
const X: u32 = h.N;

pub fn main() void {
    std.io.printInt(@intCast(i32, X));
    std.io.write("\n");
}
