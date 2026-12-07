// win_m3_px_variable_xmod — Windows-only cross/Wine evidence for the v163
// variable-size windowed px open (P5-M3 Task 11b, spec §8.1).
//
// Opens gfxPxOpen at 800x600 and 1024x768, locks, fills two corner pixels,
// unlocks, presents the full frame through the px present path, checks the
// memory-only dump guard, then closes. It also calls the GDI 565 present
// directly at full frame size so the GDI-fallback BGRX DIB capacity is
// exercised even when the Wine primary is a non-565 format. Every step must
// succeed or the program panics; a clean run prints deterministic lines and
// exits 0.
//
// This is a Windows cross fixture, not part of the native fixture gate and not
// an expected_dirs.txt entry.
const px = @import("std_gfx_px.zig");
const pal = @import("std_gfx_pal.zig");
const io = @import("std_io.zig");
const os = @import("std_os.zig");

fn report(tag: []const u8, w: u32, h: u32) void {
    io.write("pxvar ");
    io.write(tag);
    io.write(" ");
    io.printInt(@intCast(i32, w));
    io.write("x");
    io.printInt(@intCast(i32, h));
    io.write("\n");
}

fn run(w: u32, h: u32) void {
    const g = px.gfxPxOpen("Z98 PX VARIABLE PROBE", w, h) catch @panic("gfxPxOpen");
    report("open", w, h);

    const sf = px.gfxPxLock(g) catch @panic("gfxPxLock");
    var row0 = sf.pixels;
    row0[0] = 0x1F;
    row0[1] = 0x00;
    const last = @intCast(usize, h - 1) * @intCast(usize, sf.pitch) +
        @intCast(usize, w - 1) * 2;
    sf.pixels[last] = 0x00;
    sf.pixels[last + 1] = 0xF8;
    px.gfxPxUnlock(g);
    report("fill", w, h);

    px.gfxPxPresent(g, 0, 0, @intCast(i32, w), @intCast(i32, h));
    report("present", w, h);

    if (!pal.pxGdiPresent565(g.opaque.win, g.opaque.px_surface, 0, 0,
        @intCast(i32, w), @intCast(i32, h))) {
        @panic("pxGdiPresent565");
    }
    report("gdi", w, h);

    if (px.gfxPxDump(g).len != 0) @panic("windowed dump");
    report("dump-memory-only", w, h);

    px.gfxPxClose(g);
    report("close", w, h);
}

pub fn main() void {
    run(800, 600);
    run(1024, 768);
    io.write("px variable ok\n");
    os.exit(0);
}
