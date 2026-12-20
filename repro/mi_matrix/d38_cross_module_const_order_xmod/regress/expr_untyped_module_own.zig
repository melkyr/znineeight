const std = @import("std");
const big = 7;
var x = big;

pub fn get() void {
    x = 3000000000;
    std.io.print("{}", .{x});
}
