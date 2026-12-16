const std = @import("std");
const helper = @import("local_dim_helper.zig");

fn f() void {
    const M: usize = 3;
    var a = [_][M]u8{
        [_]u8{ 1, 2, 3 },
        [_]u8{ 4, 5, 6 },
    };
    _ = a;
    _ = helper.M;
    std.io.printInt(@intCast(i32, a.len));
    std.io.writeByte(' ');
    std.io.printInt(@intCast(i32, a[0].len));
    std.io.write("\n");
}

pub fn main() void {
    f();
}
