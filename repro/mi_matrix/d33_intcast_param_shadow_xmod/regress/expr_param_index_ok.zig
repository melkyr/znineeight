const std = @import("std");
const h = @import("expr_param_index_helper.zig");

fn touch(p: usize) void {
    var arr: [2]u8 = undefined;
    arr[p] = 7;
    _ = arr;
    _ = h.p;
}

pub fn main() void {
    touch(1);
    std.io.write("param-index-ok\n");
}
