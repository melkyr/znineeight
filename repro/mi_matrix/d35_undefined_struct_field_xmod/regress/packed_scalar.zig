const std = @import("std");
const P = packed struct { a: u3, b: u3 };
const PU = packed union { a: u3, b: u3 };

pub fn main() void {
    var p: P = P{ .a = undefined, .b = 1 };
    var pu: PU = PU{ .a = undefined };
    _ = pu;
    if (p.b == 1) {
        std.io.write("packed=");
        std.io.printInt(1);
        std.io.writeByte('\n');
    }
}
