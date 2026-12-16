const std = @import("std");
const S = struct { a: i32 };
var handlers: i32 = 0;
fn f(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 7 };
}
fn h() void {
    handlers += 1;
}
pub fn main() void {
    _ = (f(false) catch { h(); });
    f(true) catch { h(); };
    std.io.write("effects:");
    std.io.printInt(handlers);
}
