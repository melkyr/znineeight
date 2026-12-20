const std = @import("std");
const S = struct { a: i32 };
fn fall(i: i32) error{Bad}!i32 {
    if (i < 0) return error.Bad;
    return i;
}
fn viaTry(i: i32) error{Bad}!i32 {
    const v = try fall(i);
    return v + 1;
}
fn viaOrelse(opt: ?i32) i32 {
    return opt orelse 5;
}
pub fn main() void {
    const a = viaTry(1) catch 0;
    const b = viaOrelse(null);
    std.io.write("a=");
    std.io.printInt(@intCast(i32, a));
    std.io.write(" b=");
    std.io.printInt(@intCast(i32, b));
}
