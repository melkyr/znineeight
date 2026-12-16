const h = @import("expr_float_cond_helper.zig");

pub fn main() void {
    var F: f64 = -1.5;
    var small: f32 = if (F > 0.0) 1.5 else F;
    _ = small;
    _ = h.F;
}
