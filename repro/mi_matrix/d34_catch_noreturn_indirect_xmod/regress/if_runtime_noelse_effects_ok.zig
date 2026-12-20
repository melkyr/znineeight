const std = @import("std");
const S = struct { a: i32 };
var h: i32 = 0;
fn f(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 7 };
}
fn hug() void { h += 1; }
pub fn main() void {
    var c: bool = false;
    _ = c;
    _ = f(true) catch if (c) hug();
    std.io.write("h=");
    std.io.printInt(h);
}
