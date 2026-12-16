const std = @import("std");
const S = struct { a: i32 };
fn f(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 7 };
}
pub fn main() void {
    _ = f(true) catch {};
    std.io.write("ok");
}
