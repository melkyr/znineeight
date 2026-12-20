const std = @import("std");
const S = struct { a: i32 };
fn f(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 7 };
}
fn rv() S { return S{ .a = 9 }; }
pub fn main() void {
    var c: bool = true;
    _ = c;
    var s: S = f(true) catch if (c) rv() else @exit(23);
    std.io.write("s=");
    std.io.printInt(@intCast(i32, s.a));
}
