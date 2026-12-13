// image_common_test.zig — native gate for shared image load/select helpers.
const std = @import("std");
const std_image = @import("std_image.zig");
const load = @import("../image_load.zig");
const sel = @import("../image_select.zig");
var g_fail: u32 = 0;
fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) { std.io.write(" 1\n"); } else { std.io.write(" 0\n"); g_fail += 1; }
}
fn run() void {
    ck("scale_even", sel.scaledDims(100, 50, 2).w == 50 and sel.scaledDims(100, 50, 2).h == 25);
    ck("scale_ceil", sel.scaledDims(101, 51, 2).w == 51 and sel.scaledDims(101, 51, 2).h == 26);
    ck("jpeg_ok", sel.jpegMaxPixelsOk(3000, 2000, 2, 2000000));
    ck("jpeg_no", !sel.jpegMaxPixelsOk(4000, 3000, 2, 2000000));
    ck("jpeg_over", !sel.jpegMaxPixelsOk(4000, 3000, 1, 2000000));
    ck("compose_fill", sel.composeScratchBytes(4000, 3000, 800, 600, false) == 9600000);
    ck("compose_fit", sel.composeScratchBytes(4000, 3000, 800, 600, true) == 9600000);
    ck("compose_fill2", sel.composeScratchBytes(4000, 2000, 800, 800, false) == 12800000);
    ck("compose_fit2", sel.composeScratchBytes(4000, 2000, 800, 800, true) == 6400000);
    ck("compose_copy", sel.composeScratchBytes(10, 10, 10, 10, false) == 0);

    const p5 = [_]u8{ 'P','5','\n','1',' ','1','\n','2','5','5','\n', 0 };
    var a_buf: [65536]u8 = undefined;
    var s_buf: [65536]u8 = undefined;
    var a = std.arena.init(a_buf[0..]);
    var s = std.arena.init(s_buf[0..]);
    var img: std_image.Image = undefined;
    ck("decode_pnm", load.decodeAll(p5[0..], &a, &s, 1000000, &img) == load.DecodeStatus.ok and img.w == 1 and img.h == 1);
    const bad = [_]u8{ 'N','O','P','E' };
    ck("decode_unknown", load.decodeAll(bad[0..], &a, &s, 1000000, &img) == load.DecodeStatus.corrupt);
    if (g_fail != 0) { std.io.write("image_common_test FAIL\n"); std.os.exit(1); }
    std.io.write("image_common_test ok\n");
}
pub fn main() void { run(); }
