const h = @import("../helper.zig");
const c = (h.sub);

pub fn main() void {
    const v: i32 = c.x;
    if (v != 1) {
        @panic("alias_parenthesized: x mismatch");
    }
}
