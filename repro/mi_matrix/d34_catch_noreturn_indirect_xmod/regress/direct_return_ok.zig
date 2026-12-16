const std = @import("std");
const S = struct { a: i32 };
fn f(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 7 };
}
fn decode(out: *S) void {
    out.* = f(true) catch {
        std.io.write("void-return ");
        return;
    };
}
pub fn main() void {
    var s: S = S{ .a = 41 };
    decode(&s);
    std.io.write("s=");
    std.io.printInt(@intCast(i32, s.a));
}
