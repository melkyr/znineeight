// pixel_source_win.zig — Windows GDI primary-screen PixelSource PAL.
//
// This is the only app-common pixel module that reaches Win32 (through the
// std_gdi_capture owner, which carries <windows.h>). The neutral
// `pixel_source.zig` holds the PixelSource contract and the PNM file source;
// z98shot uses both, while z98print stays file-only.

const pixel_source = @import("pixel_source.zig");
const cap = @import("std_gdi_capture.zig");
const arena_mod = @import("std_arena.zig");

pub const ScreenSource = struct {
    capture: cap.Capture,
};

pub fn openScreen(arena: *arena_mod.Arena) pixel_source.PixelError!ScreenSource {
    const c = cap.screen(arena) catch |e| {
        if (e == error.TooLarge) return error.TooLarge;
        return error.OpenFailed;
    };
    return ScreenSource{ .capture = c };
}

pub fn close(src: *ScreenSource) void {
    cap.release(&src.capture);
}

fn screenSize(ctx: *void, w: *i32, h: *i32) bool {
    const src: *ScreenSource = @ptrCast(*ScreenSource, ctx);
    w.* = src.capture.width;
    h.* = src.capture.height;
    return true;
}

fn screenRow(ctx: *void, y: i32, out: []u8) bool {
    const src: *ScreenSource = @ptrCast(*ScreenSource, ctx);
    if (y < 0 or y >= src.capture.height) return false;
    const width: usize = @intCast(usize, src.capture.width);
    const need = width * 3;
    if (out.len < need) return false;
    const stride: usize = @intCast(usize, src.capture.stride);
    const base = @intCast(usize, y) * stride;
    var i: usize = 0;
    while (i < width) : (i += 1) {
        const p = base + i * 3;
        out[i * 3] = src.capture.pixels[p + 2];
        out[i * 3 + 1] = src.capture.pixels[p + 1];
        out[i * 3 + 2] = src.capture.pixels[p];
    }
    return true;
}

pub fn pixelSource(src: *ScreenSource) pixel_source.PixelSource {
    return pixel_source.PixelSource{
        .ctx = @ptrCast(*void, src),
        .size = screenSize,
        .row = screenRow,
    };
}
