const helper = @import("local_dim_helper.zig");

fn f(M: usize) void {
    var a: [M]u8 = undefined;
    _ = a;
    _ = helper.M;
}

pub fn main() void {
    f(3);
}
