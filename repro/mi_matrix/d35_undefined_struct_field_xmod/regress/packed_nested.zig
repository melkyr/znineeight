const std = @import("std");
const Inner = packed struct { x: u2, y: u3 };
const Outer = packed struct { first: u3, inner: Inner, last: u1 };
const PUnion = packed union { a: u3, inner: Inner };

pub fn main() void {
    var o: Outer = Outer{ .first = 0, .inner = undefined, .last = 0 };
    var u: PUnion = PUnion{ .inner = undefined };
    _ = u;
    if (o.first == 0 and o.last == 0) {
        std.io.write("packed_nested=ok\n");
    }
}
