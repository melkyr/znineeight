const std = @import("std");
const helper = @import("switch_unqualified_helper.zig");

fn pick(x: i32) void {
    switch (x) {
        TAG => std.io.write("case"),
        else => std.io.write("else"),
    }
}

pub fn main() void {
    _ = helper.TAG;
    pick(1);
    std.io.writeByte('\n');
}
