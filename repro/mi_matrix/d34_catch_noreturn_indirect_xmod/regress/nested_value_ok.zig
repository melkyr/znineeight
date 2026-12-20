const std = @import("std");
const S = struct { a: i32 };
fn f(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 7 };
}
fn g(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 8 };
}
fn rv() S {
    return S{ .a = 9 };
}
pub fn main() void {
    var s: S = undefined;
    s = f(true) catch { (g(true) catch { rv(); }); };
    std.io.write("s=");
    std.io.printInt(@intCast(i32, s.a));
}
