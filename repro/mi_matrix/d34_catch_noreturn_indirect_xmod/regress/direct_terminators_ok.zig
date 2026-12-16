const std = @import("std");
const S = struct { a: i32 };
fn f(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 7 };
}
pub fn main() void {
    var s: S = f(false) catch { @exit(23); };
    if (s.a != 7) @exit(1);
    s = f(false) catch { @panic("no"); };
    if (s.a != 7) @exit(1);
    s = f(false) catch { unreachable; };
    if (s.a != 7) @exit(1);
    std.io.write("direct-ok");
}
