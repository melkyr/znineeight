const h = @import("../helper.zig");
const a = if (true) h else h;

pub fn main() void {
    const v: i32 = a.sub.x;
    if (v != 1) {
        @panic("alias_conditional_module: x mismatch");
    }
}
