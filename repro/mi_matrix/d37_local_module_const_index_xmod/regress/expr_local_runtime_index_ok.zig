const std = @import("std");
const h = @import("expr_index_helper.zig");

pub fn main() void {
    var arr: [2]u8 = undefined;
    var i: usize = 1;
    arr[i] = 7;
    _ = arr;
    _ = h.i;
    std.io.write("runtime-index-ok\n");
}
