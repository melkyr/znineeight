const std = @import("std");
const foreign = @import("expr_param_foreign.zig");

fn printParam(big: i32) void {
    var x = big;
    x = 3000000000;
    std.io.print("{}", .{x});
}

fn printLocal() void {
    var big: i32 = 5;
    var x = big;
    x = 3000000000;
    std.io.print("{}", .{x});
}

pub fn main() void {
    _ = foreign.big;
    printParam(5);
    std.io.writeByte(' ');
    printLocal();
    std.io.writeByte('\n');
}
