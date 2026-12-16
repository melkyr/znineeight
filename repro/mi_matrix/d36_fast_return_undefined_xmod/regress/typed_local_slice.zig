const std = @import("std");

fn f() []const u8 {
    var x: []const u8 = undefined;
    return x;
}

pub fn main() void {
    const s = f();
    _ = s;
    std.io.write("typed_local_slice=ok\n");
}
