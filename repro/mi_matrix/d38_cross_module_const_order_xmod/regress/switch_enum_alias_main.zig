const std = @import("std");
const helper = @import("switch_enum_alias_helper.zig");

const A1: i32 = 77;
const A2: i32 = 88;

fn pick(c: helper.Color) void {
    switch (c) {
        helper.ALIAS => std.io.write("red"),
        else => std.io.write("other"),
    }
}

pub fn main() void {
    _ = A1;
    _ = A2;
    pick(helper.Color.Red);
    std.io.writeByte('\n');
}
