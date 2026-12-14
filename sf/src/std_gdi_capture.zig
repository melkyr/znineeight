// std_gdi_capture.zig — Z98 std lib target-neutral Windows GDI full-screen
// capture API (P5-M2 spec §8.7).
//
// The public CapError/Capture/ScreenMetrics types and screen/screenMetrics/
// release/drawCursor entry points are target-neutral and carry no Windows
// headers. The Win32/GDI implementation lives in std_gdi_capture_pal.zig and
// is imported only for the Windows target. Off Windows, screen and
// screenMetrics return error.ScreenFailed, drawCursor returns
// error.CursorFailed, and release clears all fields.

const arena_mod = @import("std_arena.zig");

const pal = if (@isWindows()) @import("std_gdi_capture_pal.zig") else @import("std_arena.zig");

pub const CapError = error{ ScreenFailed, TooLarge, DibFailed, BltFailed, CursorFailed };

pub const Capture = struct {
    dib: *void,
    pixels: [*]u8,
    width: i32,
    height: i32,
    stride: i32,
};

pub const ScreenMetrics = struct { width: i32, height: i32 };

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

pub fn screen(arena: *arena_mod.Arena) CapError!Capture {
    if (!@isWindows()) {
        _ = arena;
        return error.ScreenFailed;
    } else {
        const pc = pal.screen(arena) catch |e| {
            if (e == error.TooLarge) return error.TooLarge;
            if (e == error.ScreenFailed) return error.ScreenFailed;
            if (e == error.DibFailed) return error.DibFailed;
            if (e == error.BltFailed) return error.BltFailed;
            if (e == error.CursorFailed) return error.CursorFailed;
            return error.ScreenFailed;
        };
        return Capture{
            .dib = pc.dib,
            .pixels = pc.pixels,
            .width = pc.width,
            .height = pc.height,
            .stride = pc.stride,
        };
    }
}

// Primary screen dimensions only. The wallpaper composer sizes its BMP from
// these and never needs a capture DC (spec §7.10): two local GetSystemMetrics
// queries, no GetDeviceCaps and no GetDC/ReleaseDC.
pub fn screenMetrics() CapError!ScreenMetrics {
    if (!@isWindows()) {
        return error.ScreenFailed;
    } else {
        const m = pal.screenMetrics() catch |e| {
            if (e == error.TooLarge) return error.TooLarge;
            if (e == error.ScreenFailed) return error.ScreenFailed;
            if (e == error.DibFailed) return error.DibFailed;
            if (e == error.BltFailed) return error.BltFailed;
            if (e == error.CursorFailed) return error.CursorFailed;
            return error.ScreenFailed;
        };
        return ScreenMetrics{ .width = m.width, .height = m.height };
    }
}

pub fn release(c: *Capture) void {
    if (@isWindows()) {
        pal.release(@ptrCast(*pal.Capture, c));
    } else {
        c.dib = nullVoid();
        c.pixels = @ptrCast([*]u8, @intToPtr(*void, 0));
        c.width = 0;
        c.height = 0;
        c.stride = 0;
    }
}

pub fn drawCursor(c: *Capture) CapError!void {
    if (!@isWindows()) {
        return error.CursorFailed;
    } else {
        pal.drawCursor(@ptrCast(*pal.Capture, c)) catch |e| {
            if (e == error.CursorFailed) return error.CursorFailed;
            if (e == error.ScreenFailed) return error.ScreenFailed;
            if (e == error.TooLarge) return error.TooLarge;
            if (e == error.DibFailed) return error.DibFailed;
            if (e == error.BltFailed) return error.BltFailed;
            return error.CursorFailed;
        };
        return;
    }
}
