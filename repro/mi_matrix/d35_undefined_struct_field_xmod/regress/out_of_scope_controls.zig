const std = @import("std");
const SP = struct { a: i32, p: *const u8 };
const T = struct { i32, i32 };

pub fn main() void {
    var s: SP = undefined;
    s.a = 1;
    s.p = undefined;
    std.io.printInt(s.a);
    std.io.writeByte(' ');
    var t: T = .{ 1, undefined };
    std.io.printInt(t._0);
    std.io.writeByte('\n');
}
