const h = @import("../helper.zig");

const a = h.sub;

pub fn main() void {
    const p = &a;
    _ = p;
}
