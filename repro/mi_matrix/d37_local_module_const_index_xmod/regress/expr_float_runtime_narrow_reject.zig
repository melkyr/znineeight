const h = @import("expr_float_shadow_helper.zig");

pub fn main() void {
    var F: f64 = 1.5;
    var small: f32 = F;
    _ = small;
    _ = h.F;
}
