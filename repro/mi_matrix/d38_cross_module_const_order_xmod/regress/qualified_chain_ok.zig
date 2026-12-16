const std = @import("std");
const mod_b = @import("qualified_chain_mod_b.zig");

const K: usize = 1;

var g: [mod_b.N]u8 = undefined;

pub fn main() void {
    var a: [mod_b.N]u8 = undefined;
    _ = a;
    _ = g;
    std.io.printInt(@intCast(i32, @sizeOf(mod_b.Arr)));
    std.io.write("\n");
}
