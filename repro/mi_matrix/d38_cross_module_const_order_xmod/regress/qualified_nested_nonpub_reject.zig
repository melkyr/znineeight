const a = @import("qualified_nested_nonpub_a.zig");

var arr: [a.b.C]u8 = undefined;

pub fn main() void {
    _ = arr;
}
