const std = @import("std");

const S = struct { a: i32, b: i32 };

fn f() S {
    return undefined;
}

pub fn main() void {
    const s = f();
    _ = s;
    std.io.write("direct_struct=ok\n");
}
