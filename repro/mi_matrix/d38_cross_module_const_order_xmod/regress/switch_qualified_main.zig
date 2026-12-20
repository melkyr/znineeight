const std = @import("std");
const helper = @import("switch_qualified_helper.zig");

const BASE: i32 = 99;

fn pick(x: i32) void {
    switch (x) {
        helper.DERIVED => std.io.write("derived"),
        else => std.io.write("other"),
    }
}

fn tag(x: i32) void {
    switch (x) {
        helper.TAG => std.io.write("tag"),
        else => std.io.write("other"),
    }
}

pub fn main() void {
    _ = BASE;
    pick(11);
    std.io.writeByte(' ');
    tag(1);
    std.io.writeByte('\n');
}
