const std = @import("std");
const P = packed struct { a: u3, b: u3 };
const S = struct { n: i32, p: P };

pub fn main() void {
    var s: S = S{ .n = 1, .p = undefined };
    std.io.printInt(s.n);
    std.io.writeByte(' ');
    var s2: S = S{ .n = 2, .p = P{ .a = 1, .b = 2 } };
    std.io.printInt(s2.n);
    std.io.writeByte(' ');
    if (s2.p.a == 1 and s2.p.b == 2) {
        std.io.write("packed_field=ok\n");
    }
}
