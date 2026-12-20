const std = @import("std");
const S = struct { a: i32 };
fn f() error{Bad}!S {
    return error.Bad;
}
var pending = f();
var got = f() catch makeValue();
fn makeValue() S {
    return S{ .a = 9 };
}
pub fn main() void {
    _ = pending;
    std.io.write("s=");
    std.io.printInt(@intCast(i32, got.a));
}
