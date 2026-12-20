const std = @import("std");
const S = struct { a: i32 };
fn f() error{Bad}!S {
    return error.Bad;
}
var got: S = f() catch makeValue();
fn makeValue() S {
    return S{ .a = 9 };
}
pub fn main() void {
    std.io.write("s=");
    std.io.printInt(@intCast(i32, got.a));
}
