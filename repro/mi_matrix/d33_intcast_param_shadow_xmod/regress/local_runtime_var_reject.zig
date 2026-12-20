const helper = @import("local_dim_helper.zig");

fn f() void {
    var M: usize = 3;
    M = 4;
    var a: [M]u8 = undefined;
    _ = a;
    _ = helper.M;
}

pub fn main() void {
    f();
}
