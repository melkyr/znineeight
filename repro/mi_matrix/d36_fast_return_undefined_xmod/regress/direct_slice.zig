const std = @import("std");

fn f() []const u8 {
    return undefined;
}

pub fn main() void {
    const s = f();
    _ = s;
    std.io.write("direct_slice=ok\n");
}
