const std = @import("std");
const S = struct { a: i32, b: [4]u8 };
const SA = struct { b: [4]u8 };
const TU = union(enum) { arr: [4]u8, x: i32 };

pub fn main() void {
    var s: S = S{ .a = 1, .b = undefined };
    std.io.printInt(s.a);
    std.io.writeByte(' ');
    var sa: SA = SA{ .b = undefined };
    _ = sa;
    var tu: TU = TU{ .arr = undefined };
    _ = tu;
    std.io.write("array=ok\n");
}
