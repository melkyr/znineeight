const std = @import("std");
const S = struct { a: i32 };
var h: i32 = 0;
fn f(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 7 };
}
fn g(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 8 };
}
fn vv() void { h += 1; }
pub fn main() void {
    _ = f(true) catch g(true) catch { vv(); };
    std.io.write("h=");
    std.io.printInt(h);
}
