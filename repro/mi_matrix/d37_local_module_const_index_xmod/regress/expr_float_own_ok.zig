const std = @import("std");
const first = @import("expr_float_own_first.zig");
const second = @import("expr_float_own_second.zig");

pub fn main() void {
    second.check();
    _ = first.F;
    std.io.write("float-own-ok\n");
}
