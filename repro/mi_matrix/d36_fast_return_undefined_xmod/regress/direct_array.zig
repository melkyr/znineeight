const std = @import("std");

fn f() [4]u8 {
    return undefined;
}

pub fn main() void {
    const a = f();
    _ = a;
    std.io.write("direct_array=ok\n");
}
