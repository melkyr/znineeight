const std = @import("std");

const S = struct { a: i32, b: i32 };

fn f() S {
    var x: S = undefined;
    return x;
}

pub fn main() void {
    const s = f();
    _ = s;
    std.io.write("typed_local_struct=ok\n");
}
