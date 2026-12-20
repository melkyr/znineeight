const std = @import("std");
const S = struct { a: i32, b: []const u8 };
const Inner = struct { x: i32, s: []const u8 };
const Outer = struct { a: i32, inner: Inner };

pub fn main() void {
    var o: Outer = Outer{ .a = 1, .inner = Inner{ .x = 2, .s = undefined } };
    std.io.printInt(o.a);
    std.io.writeByte(' ');
    std.io.printInt(o.inner.x);
    std.io.writeByte(' ');
    var s: S = .{ .a = 3, .b = undefined };
    std.io.printInt(s.a);
    std.io.writeByte('\n');
}
