// wall.zig — z98wall composition policy, deterministic watermark, BMP output.
//
// The app owns the wallpaper style policy (spec §5/§8.2): z98wall composes with
// FILL (cover the screen, center-crop the overflow) so a screen-sized BMP never
// depends on Windows stretching. The watermark uses std_image's private 8x16
// font with deterministic compile-time date/credit strings for Task 13;
// Task 14 may wire configured values.
//
// Watermark policy (documented in README.md/WIN98.md):
//   scale  = 1 when screen width <= 800, else 2;
//   margin = max(8, width/64) (integer division);
//   block  = DATE line, 2*scale gap, CREDIT line, bottom-left anchored so the
//            block bottom sits `margin` above the screen bottom.
//
// This module is headless/native-testable: it imports only std_image, std_bmp,
// and std_file (no Windows calls). main.zig owns decode, GPA stages, screen
// metrics, and std_shell.setWallpaper.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const image = @import("std_image.zig");
const bmp = @import("std_bmp.zig");
const file_mod = @import("std_file.zig");

pub const DATE: []const u8 = "1998-06-25";
pub const CREDIT: []const u8 = "Z98 P5-M3";

// FILL = cover/crop. FIT (letterbox) is the documented alternative; the app
// selects FILL for wallpaper.
pub const MODE: u8 = image.FILL;

pub const WATERMARK_RGB: u32 = 0x00FFFFFF;
pub const WATERMARK_ALPHA: u8 = 255;

// Widest screen in the M3 matrix (1600) at 24 bpp, 4-byte padded.
pub const MAX_ROW_BYTES: usize = ((1600 * 24 + 31) / 32) * 4;

pub const Layout = struct {
    scale: i32,
    margin: i32,
    date_x: i32,
    date_y: i32,
    credit_x: i32,
    credit_y: i32,
};

pub const WallError = error{ OpenFailed, WriteFailed, InvalidSize, OutOfMemory };

pub fn watermarkScale(w: i32) i32 {
    if (w <= 800) return 1;
    return 2;
}

pub fn watermarkMargin(w: i32) i32 {
    const m: i32 = w / 64;
    if (m < 8) return 8;
    return m;
}

pub fn watermarkLayout(w: i32, h: i32) Layout {
    const scale = watermarkScale(w);
    const margin = watermarkMargin(w);
    const line_h: i32 = 16 * scale;
    const gap: i32 = 2 * scale;
    const block_h: i32 = 2 * line_h + gap;
    const x: i32 = margin;
    const y: i32 = h - margin - block_h;
    return Layout{
        .scale = scale,
        .margin = margin,
        .date_x = x,
        .date_y = y,
        .credit_x = x,
        .credit_y = y + line_h + gap,
    };
}

// Fit/fill the decoded image to exactly screen_w x screen_h and stamp the
// date/credit watermark. `arena` receives the composed screen image; `scratch`
// is the single fit intermediate.
pub fn compose(screen_w: i32, screen_h: i32, src: image.Image,
    arena: *arena_mod.Arena, scratch: *arena_mod.Arena) image.ImageError!image.Image {
    const out = try image.fitCrop(src, screen_w, screen_h, MODE, arena, scratch);
    const l = watermarkLayout(screen_w, screen_h);
    image.drawText8x16(out.pixels, out.w, out.h, out.stride,
        l.date_x, l.date_y, DATE, l.scale, WATERMARK_RGB, WATERMARK_ALPHA);
    image.drawText8x16(out.pixels, out.w, out.h, out.stride,
        l.credit_x, l.credit_y, CREDIT, l.scale, WATERMARK_RGB, WATERMARK_ALPHA);
    return out;
}

// Stream a bottom-up 24-bit BI_RGB BMP (40-byte BITMAPINFOHEADER, offset 54,
// rows written bottom-to-top) from an RGBA8 image. Only one row lives in
// `row_buf`, so the full BMP never coexists with the screen image.
pub fn writeBmp(path: []const u8, img: image.Image, row_buf: []u8,
    arena: *arena_mod.Arena) WallError!void {
    const stride64: i64 = ((@intCast(i64, img.w) * 24 + 31) / 32) * 4;
    if (img.w <= 0 or img.h <= 0 or stride64 <= 0) return error.InvalidSize;
    if (@intCast(usize, stride64) > row_buf.len) return error.InvalidSize;
    const stride: usize = @intCast(usize, stride64);

    var file = file_mod.open(arena, path, file_mod.Mode.Write) catch {
        return error.OpenFailed;
    };
    var w = bmp.BmpWriter{
        .file = &file,
        .width = 0,
        .height = 0,
        .bpp = 0,
        .row_stride = 0,
        .rows_written = 0,
    };
    bmp.write24Header(&w, img.w, img.h) catch {
        file_mod.close(&file);
        file_mod.remove(path) catch {};
        return error.WriteFailed;
    };

    var y: i32 = img.h - 1;
    while (y >= 0) : (y -= 1) {
        const srow: usize = @intCast(usize, y) * img.stride;
        var x: i32 = 0;
        while (x < img.w) : (x += 1) {
            const off: usize = srow + @intCast(usize, x) * 4;
            const dst: usize = @intCast(usize, x) * 3;
            row_buf[dst] = img.pixels[off + 2];
            row_buf[dst + 1] = img.pixels[off + 1];
            row_buf[dst + 2] = img.pixels[off];
        }
        var p: usize = @intCast(usize, img.w) * 3;
        while (p < stride) : (p += 1) row_buf[p] = 0;
        bmp.writeRow(&w, row_buf[0..stride]) catch {
            file_mod.close(&file);
            file_mod.remove(path) catch {};
            return error.WriteFailed;
        };
    }

    bmp.finish(&w) catch {
        file_mod.close(&file);
        file_mod.remove(path) catch {};
        return error.WriteFailed;
    };
    file_mod.close(&file);
}
