const std = @import("std");
const foreign = @import("expr_untyped_module_foreign.zig");
const own = @import("expr_untyped_module_own.zig");

pub fn main() void {
    _ = foreign.big;
    own.get();
    std.io.write("\n");
}
