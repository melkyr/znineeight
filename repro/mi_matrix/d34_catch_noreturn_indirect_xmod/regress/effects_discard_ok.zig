const std = @import("std");
const S = struct { a: i32 };
var ops: i32 = 0;
var handlers: i32 = 0;
fn f(bad: bool) error{Bad}!S {
    ops += 1;
    if (bad) return error.Bad;
    return S{ .a = 7 };
}
fn h() void {
    handlers += 1;
}
pub fn main() void {
    _ = f(false) catch { h(); };
    _ = f(true) catch { h(); };
    std.io.write("after:");
    std.io.printInt(ops);
    std.io.write(",");
    std.io.printInt(handlers);
}
