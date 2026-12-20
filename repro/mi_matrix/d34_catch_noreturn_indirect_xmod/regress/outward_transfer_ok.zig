const std = @import("std");
const S = struct { a: i32 };
fn f(bad: bool) error{Bad}!S {
    if (bad) return error.Bad;
    return S{ .a = 7 };
}
pub fn main() void {
    var i: i32 = 0;
    while (i < 1) {
        var s: S = f(true) catch { break; };
        _ = s;
        i += 1;
    }
    var j: i32 = 0;
    while (j < 2) {
        j += 1;
        var t: S = f(true) catch { continue; };
        _ = t;
    }
    std.io.write("outward");
}
