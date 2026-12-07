// win_m3_screen_metrics_xmod — Windows-only cross/Wine evidence for spec §7.10.
//
// Calls std_gdi_capture.screenMetrics and asserts the primary screen has a
// non-zero width and height. The result depends on the Xvfb/Wine display; only
// non-zero dimensions are asserted, never a specific resolution. This program
// is cross-built, not part of the native fixture gate and not an
// expected_dirs.txt entry.
const io = @import("std_io.zig");
const cap = @import("std_gdi_capture.zig");

pub fn main() void {
    const m = cap.screenMetrics() catch @panic("screenMetrics");

    if (m.width <= 0) @panic("width");
    if (m.height <= 0) @panic("height");

    io.write("screenMetrics ");
    io.printInt(m.width);
    io.write("x");
    io.printInt(m.height);
    io.writeByte('\n');
    io.write("screen metrics ok\n");
}
