const std = @import("std");

fn addOne(zT_array_result: [3]i32) [3]i32 {
    var out: [3]i32 = zT_array_result;
    out[0] = out[0] + 1;
    out[1] = out[1] + 1;
    out[2] = out[2] + 1;
    return out;
}

pub fn main() void {
    var base: [3]i32 = [3]i32{ 4, 5, 6 };
    var r: [3]i32 = addOne(base);
    std.io.printInt(r[0]);
    std.io.write(" ");
    std.io.printInt(r[1]);
    std.io.write(" ");
    std.io.printInt(r[2]);
    std.io.write("\n");
}
