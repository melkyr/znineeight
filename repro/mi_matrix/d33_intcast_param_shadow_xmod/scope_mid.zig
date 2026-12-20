const o = @import("scope_other.zig");
const Image = o.Image;

pub fn f(src: []const u8, max_pixels: i32) i32 {
    _ = src;
    _ = Image{ .w = 1 };
    const npix: i64 = 7;
    if (npix > @intCast(i64, max_pixels)) return 1;
    return 0;
}
