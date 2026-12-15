const std = @import("std");
const h = @import("helper.zig");

pub fn main() void {
    var out: [8]u32 = undefined;
    var all: [8]u32 = undefined;
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        all[i] = @intCast(u32, i + 1);
    }
    var count: usize = 0;
    i = 0;
    while (i < 8) : (i += 1) {
        out[count] = all[i];
        count += 1;
    }
    var sum: u32 = 0;
    i = 0;
    while (i < 8) : (i += 1) {
        sum += out[i];
    }
    std.io.write("D37=");
    std.io.printInt(@intCast(i32, count));
    std.io.writeByte(' ');
    std.io.printInt(@intCast(i32, sum));
    std.io.writeByte(' ');
    std.io.printInt(@intCast(i32, h.count));
    std.io.write("\n");
}
