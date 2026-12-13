// image_load.zig — shared image decode dispatch for the Z98 apps (P5-P1 29A).
//
// Only the identical view/wall decode call matrix and status mapping live here:
// PNG/JPEG/GIF/BMP/TGA/PNM sniff dispatch, the six decode entry points, and the
// PNG/JPEG dimension probes. Per-app scale-search policy, pixel caps, logs, and
// failure text stay app-local; callers map DecodeStatus themselves.
//
// decodeAll writes the decoded image through `out` and returns a status rather
// than a struct, so no call path carries an undefined Image field. TooLarge,
// OutOfMemory, and Unsupported map to their statuses; every other decode error
// and an unknown sniff are `corrupt`. dims probes PNG/JPEG only; unsupported
// magic is `unsupported` and anything else is `corrupt`.
//
// Z98 subset only; direct imports (no std barrel except std).

const std_image = @import("std_image.zig");
const std_png = @import("std_png.zig");
const std_jpeg = @import("std_jpeg.zig");
const std_gif = @import("std_gif.zig");
const bmp = @import("std_bmp.zig");
const std_tga = @import("std_tga.zig");
const std_pnm = @import("std_pnm.zig");
const arena_mod = @import("std_arena.zig");

pub const DecodeStatus = enum { ok, too_large, oom, unsupported, corrupt };

fn statusFor(too_large: bool, oom: bool, unsupported: bool) DecodeStatus {
    if (oom) return .oom;
    if (too_large) return .too_large;
    if (unsupported) return .unsupported;
    return .corrupt;
}

pub fn decodeAll(src: []const u8, arena: *arena_mod.Arena,
    scratch: *arena_mod.Arena, max_px: i32,
    out: *std_image.Image) DecodeStatus {
    const fmt = std_image.sniff(src);
    switch (fmt) {
        .png => {
            out.* = std_png.decode(src, arena, scratch, max_px) catch |e| return statusFor(e == error.TooLarge, e == error.OutOfMemory, e == error.Unsupported);
            return .ok;
        },
        .jpeg => {
            out.* = std_jpeg.decode(src, arena, scratch, max_px) catch |e| return statusFor(e == error.TooLarge, e == error.OutOfMemory, e == error.Unsupported);
            return .ok;
        },
        .gif => {
            out.* = std_gif.decode(src, arena, max_px) catch |e| return statusFor(e == error.TooLarge, e == error.OutOfMemory, e == error.Unsupported);
            return .ok;
        },
        .bmp => {
            out.* = bmp.read(src, arena, max_px) catch |e| return statusFor(e == error.TooLarge, e == error.OutOfMemory, e == error.Unsupported);
            return .ok;
        },
        .tga => {
            out.* = std_tga.decode(src, arena, max_px) catch |e| return statusFor(e == error.TooLarge, e == error.OutOfMemory, e == error.Unsupported);
            return .ok;
        },
        .pnm => {
            out.* = std_pnm.decode(src, arena, max_px) catch |e| return statusFor(e == error.TooLarge, e == error.OutOfMemory, e == error.Unsupported);
            return .ok;
        },
        .unsupported => return .unsupported,
        .unknown => return .corrupt,
        else => return .corrupt,
    }
}

pub fn dims(src: []const u8, out: *std_image.Dim) DecodeStatus {
    const fmt = std_image.sniff(src);
    switch (fmt) {
        .png => {
            out.* = std_png.pngDimensions(src) catch |e| return statusFor(e == error.TooLarge, e == error.OutOfMemory, e == error.Unsupported);
            return .ok;
        },
        .jpeg => {
            out.* = std_jpeg.jpegDimensions(src) catch |e| return statusFor(e == error.TooLarge, e == error.OutOfMemory, e == error.Unsupported);
            return .ok;
        },
        .unsupported => return .unsupported,
        else => return .corrupt,
    }
}
