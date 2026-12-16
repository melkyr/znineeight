const std = @import("std");
const S = struct { a: i32, b: []const u8 };

fn make() S {
    return S{ .a = 7, .b = undefined };
}

pub fn main() void {
    const s = make();
    std.io.printInt(s.a);
    std.io.writeByte('\n');
}
