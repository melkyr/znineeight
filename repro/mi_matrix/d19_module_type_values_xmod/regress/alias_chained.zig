const h = @import("../helper.zig");
const a = h.sub;
const b = a;

pub fn main() void {
    const v: i32 = b.x;
    if (v != 1) {
        @panic("alias_chained: x mismatch");
    }
}
