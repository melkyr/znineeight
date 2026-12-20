const std = @import("std");
const S = struct { a: i32, cb: fn(i32) i32 };

fn ident(x: i32) i32 {
    return x;
}

pub fn main() void {
    var s: S = S{ .a = 1, .cb = undefined };
    std.io.printInt(s.a);
    std.io.writeByte(' ');
    std.io.printInt(ident(7));
    std.io.writeByte('\n');
}
