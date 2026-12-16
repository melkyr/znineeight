const std = @import("std");

fn withParam(Z98_array_result: [3]i32) [3]i32 {
    var out: [3]i32 = Z98_array_result;
    out[0] = out[0] + 1;
    out[1] = out[1] + 1;
    out[2] = out[2] + 1;
    return out;
}

fn withLocal(x: i32) [3]i32 {
    var Z98_array_result: i32 = x + 40;
    var out: [3]i32 = [3]i32{ Z98_array_result, Z98_array_result + 1, Z98_array_result + 2 };
    return out;
}

pub fn main() void {
    const base: [3]i32 = [3]i32{ 4, 5, 6 };
    const r: [3]i32 = withParam(base);
    const l: [3]i32 = withLocal(1);
    std.io.printInt(r[0]);
    std.io.write(" ");
    std.io.printInt(r[1]);
    std.io.write(" ");
    std.io.printInt(r[2]);
    std.io.write(" ");
    std.io.printInt(l[0]);
    std.io.write(" ");
    std.io.printInt(l[1]);
    std.io.write(" ");
    std.io.printInt(l[2]);
    std.io.write("\n");
}
