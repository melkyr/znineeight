const std = @import("std");
const S = struct { a: i32 };
fn f() error{Bad}!S {
    return S{ .a = 7 };
}
var got = pending catch makeValue();
var pending = f();
fn makeValue() S {
    return S{ .a = 9 };
}
pub fn main() void {
    std.io.write("s=");
    std.io.printInt(@intCast(i32, got.a));
}
