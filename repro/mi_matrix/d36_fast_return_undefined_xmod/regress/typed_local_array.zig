const std = @import("std");

fn f() [4]u8 {
    var x: [4]u8 = undefined;
    return x;
}

pub fn main() void {
    const a = f();
    _ = a;
    std.io.write("typed_local_array=ok\n");
}
