const std = @import("std");
const helper = @import("switch_hidden_helper.zig");

fn pick(x: i32) void {
    switch (x) {
        helper.HIDDEN => std.io.write("hidden"),
        else => std.io.write("other"),
    }
}

pub fn main() void {
    pick(7);
    std.io.writeByte('\n');
}
