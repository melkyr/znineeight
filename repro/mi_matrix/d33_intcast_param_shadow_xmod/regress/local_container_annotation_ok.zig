const std = @import("std");
const helper = @import("local_dim_helper.zig");

fn f() void {
    const M: usize = 3;
    const S = struct {
        a: [M]u8,
    };
    var s: S = undefined;
    _ = s;
    var ann: [M]u8 = undefined;
    _ = ann;
    _ = helper.M;
    std.io.printInt(@intCast(i32, s.a.len));
    std.io.writeByte(' ');
    std.io.printInt(@intCast(i32, ann.len));
    std.io.write("\n");
}

pub fn main() void {
    f();
}
