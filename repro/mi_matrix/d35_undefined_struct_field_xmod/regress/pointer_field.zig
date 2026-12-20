const std = @import("std");
const S = struct { a: i32, p: *const u8, m: *u8, mp: [*]u8 };

pub fn main() void {
    var s: S = S{ .a = 1, .p = undefined, .m = undefined, .mp = undefined };
    std.io.printInt(s.a);
    std.io.writeByte('\n');
}
