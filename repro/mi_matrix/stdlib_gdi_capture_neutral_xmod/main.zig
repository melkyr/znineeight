// stdlib_gdi_capture_neutral_xmod — STDLIB neutral GDI capture GREEN fixture.
//
// Compiles and runs on Linux without <windows.h>. Asserts the public neutral
// API: screen/screenMetrics return error.ScreenFailed, drawCursor returns
// error.CursorFailed, and release clears every Capture field on all targets.
//
// GREEN (contract): deterministic byte-exact stdout (RUNRC=0), ending
// `gdi capture neutral ok`.
const std = @import("std");
const arena_mod = @import("std_arena.zig");
const cap = @import("std_gdi_capture.zig");

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn screenFails(arena: *arena_mod.Arena) bool {
    const c = cap.screen(arena) catch |e| {
        return e == error.ScreenFailed;
    };
    _ = c;
    return false;
}

fn metricsFail() bool {
    const m = cap.screenMetrics() catch |e| {
        return e == error.ScreenFailed;
    };
    _ = m;
    return false;
}

fn cursorFails(c: *cap.Capture) bool {
    cap.drawCursor(c) catch |e| {
        return e == error.CursorFailed;
    };
    return false;
}

pub fn main() void {
    var abuf: [64]u8 = undefined;
    var arena = arena_mod.init(abuf[0..]);
    ck(screenFails(&arena), "screen must return ScreenFailed off Windows");
    std.io.write("screen ScreenFailed\n");

    ck(metricsFail(), "screenMetrics must return ScreenFailed off Windows");
    std.io.write("screenMetrics ScreenFailed\n");

    var sentinel: [4]u8 = [4]u8{ 1, 2, 3, 4 };
    var c = cap.Capture{
        .dib = @ptrCast(*void, &sentinel[0]),
        .pixels = @ptrCast([*]u8, &sentinel[0]),
        .width = 640,
        .height = 480,
        .stride = 1920,
    };
    ck(cursorFails(&c), "drawCursor must return CursorFailed off Windows");
    std.io.write("drawCursor CursorFailed\n");

    cap.release(&c);
    ck(@ptrToInt(c.dib) == 0, "release dib");
    ck(@ptrToInt(c.pixels) == 0, "release pixels");
    ck(c.width == 0 and c.height == 0 and c.stride == 0, "release dimensions");
    std.io.write("release cleared\n");
    std.io.write("gdi capture neutral ok\n");
}
