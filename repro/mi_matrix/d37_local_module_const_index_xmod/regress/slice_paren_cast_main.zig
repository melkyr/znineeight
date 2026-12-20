const std = @import("std");
const helper = @import("slice_paren_helper.zig");

var backing: [4]u8 = [_]u8{ 1, 2, 3, 4 };

pub fn main() void {
    _ = helper.idx;
    var idx: usize = 9;
    var s: []u8 = backing[(@intCast(usize, idx))..];
    std.io.writeStr("len=");
    std.io.printInt(@intCast(i32, s.len));
    std.io.writeByte('\n');
}
