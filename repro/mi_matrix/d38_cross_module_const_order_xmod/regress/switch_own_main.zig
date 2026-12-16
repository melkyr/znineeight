const std = @import("std");

const OWN: i32 = 2;

fn pick(x: i32) void {
    switch (x) {
        OWN => std.io.write("own"),
        else => std.io.write("other"),
    }
}

pub fn main() void {
    pick(2);
    std.io.writeByte('\n');
}
