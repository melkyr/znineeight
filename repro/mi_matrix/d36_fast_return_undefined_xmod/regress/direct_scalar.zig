const std = @import("std");

fn f() i32 {
    return undefined;
}

pub fn main() void {
    const x = f();
    _ = x;
    std.io.write("direct_scalar=ok\n");
}
