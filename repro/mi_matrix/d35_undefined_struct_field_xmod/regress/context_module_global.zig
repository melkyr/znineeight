const std = @import("std");
const S = struct { a: i32, b: []const u8 };
const gc: S = S{ .a = 11, .b = undefined };
var gv: S = S{ .a = 22, .b = undefined };

pub fn main() void {
    std.io.printInt(gc.a);
    std.io.writeByte(' ');
    std.io.printInt(gv.a);
    std.io.writeByte('\n');
}
