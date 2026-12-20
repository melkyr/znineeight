const h = @import("../helper.zig");
const a = h.sub;

pub fn main() void {
    const v: i32 = a.x;
    if (v != 1) {
        @panic("alias_legal_read: x mismatch");
    }
}
