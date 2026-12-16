const std = @import("std");
const S = struct { a: i32 };
var h: i32 = 0;
fn f(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 7 };
}
fn rv() S { return S{ .a = 9 }; }
fn vv() void { h += 1; }
pub fn main() void {
    var n: i32 = 1;
    _ = n;
    _ = f(true) catch switch (n) {
        0 => rv(),
        else => vv(),
    };
    std.io.write("h=");
    std.io.printInt(h);
}
