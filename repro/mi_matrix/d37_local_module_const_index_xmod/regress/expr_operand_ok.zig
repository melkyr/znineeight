const std = @import("std");
const foreign = @import("expr_operand_foreign.zig");
const own = @import("expr_operand_own.zig");

pub fn main() void {
    _ = foreign.K;
    std.io.write("operand-ok\n");
}
