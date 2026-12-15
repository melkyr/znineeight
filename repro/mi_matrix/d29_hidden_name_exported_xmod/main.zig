const std = @import("std");

export var zT_array_result: i32 = 7;

fn makeRow(x: i32) [3]i32 {
    var out: [3]i32 = [3]i32{ zT_array_result, x, zT_array_result + 1 };
    return out;
}

pub fn main() void {
    var r: [3]i32 = makeRow(2);
    std.io.printInt(r[0]);
    std.io.write(" ");
    std.io.printInt(r[1]);
    std.io.write(" ");
    std.io.printInt(r[2]);
    std.io.write("\n");
}
