const std = @import("std");
const S = struct { a: i32, b: i32 };
fn f() S { return undefined; }
pub fn main() void {
    const s = f();
    if (s.a == 123456) {}
    std.io.write("D36=ok\n");
}
