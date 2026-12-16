const std = @import("std");
var calls: i32 = 0;

fn bump() void {
    calls = calls + 1;
}

const S = struct { a: i32, v: void };
const TU = union(enum) { none: void, x: i32 };
const UU = union { v: void, x: i32 };

pub fn main() void {
    var s: S = S{ .a = 1, .v = undefined };
    std.io.printInt(s.a);
    std.io.writeByte(' ');
    var s2: S = S{ .a = 2, .v = bump() };
    std.io.printInt(s2.a);
    std.io.writeByte(' ');
    std.io.printInt(calls);
    std.io.writeByte(' ');
    var tu: TU = TU{ .none = undefined };
    _ = tu;
    var uu: UU = UU{ .v = undefined };
    _ = uu;
    std.io.write("void=ok\n");
}
