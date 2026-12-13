// format.zig — z98print document preparation (design §7.4 / Task 18).
//
// Text files become Level 2 PostScript through std_ps (text-only). Image files
// are validated by their frozen std_image decoder and then prepared as PNG
// (std_pngenc), pass-through JPEG, or PWG Raster (std_pwg row streaming).
// The PWG path allocates no full-page buffer: one RGB row is filled from the
// RGBA source and encoded directly. The frozen std_png decoder rejects bytes
// after IEND as a bad chunk and rejects truncated PNGs; that policy is surfaced
// verbatim (see README). No allocation outside the caller's arenas.

const std = @import("std");
const std_image = @import("std_image.zig");
const std_png = @import("std_png.zig");
const std_jpeg = @import("std_jpeg.zig");
const std_pnm = @import("std_pnm.zig");
const std_pngenc = @import("std_pngenc.zig");
const std_ps = @import("std_ps.zig");
const std_pwg = @import("std_pwg.zig");
const arena_mod = @import("std_arena.zig");

const Image = std_image.Image;

pub const Kind = enum(u8) { text, png, jpeg, pnm, unsupported };

pub const PS_WIDTH_PT: u32 = 612;
pub const PS_HEIGHT_PT: u32 = 792;
pub const PS_CELL_W_PT: u32 = 7;
pub const PS_CELL_H_PT: u32 = 12;
pub const PS_FONT_PT: u32 = 10;
pub const PS_MAX_LINES: u32 = 60;

pub const pwg_max_width: u32 = 5100;
pub const pwg_max_height: u32 = 6600;
pub const pwg_dpi: u32 = 600;

pub fn detect(src: []const u8) Kind {
    const f = std_image.sniff(src);
    if (f == .png) return .png;
    if (f == .jpeg) return .jpeg;
    if (f == .pnm) return .pnm;
    if (f == .gif or f == .bmp or f == .tga or f == .unsupported) return .unsupported;
    return .text;
}

pub fn isImage(k: Kind) bool {
    return k == .png or k == .jpeg or k == .pnm;
}

pub fn formatName(k: Kind) []const u8 {
    if (k == .png) return "image/png";
    if (k == .jpeg) return "image/jpeg";
    if (k == .pnm) return "image/pnm";
    if (k == .text) return "text/plain";
    return "application/octet-stream";
}

fn append(dst: []u8, at: *usize, src: []const u8) bool {
    if (at.* > dst.len) return false;
    if (src.len > dst.len - at.*) return false;
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[at.* + i] = src[i];
    at.* += src.len;
    return true;
}

// Level 2 text PostScript. One psText line per source line, top-left cell (0,y).
// `limited` reports that at least one source line did not fit the 60-line page.
pub fn renderTextPs(src: []const u8, out: []u8, limited: *bool) ?usize {
    limited.* = false;
    const page = std_ps.PsPage{
        .width_pt = PS_WIDTH_PT,
        .height_pt = PS_HEIGHT_PT,
        .cell_w_pt = PS_CELL_W_PT,
        .cell_h_pt = PS_CELL_H_PT,
        .font_size_pt = PS_FONT_PT,
    };
    var used: usize = 0;
    const begin = std_ps.psBegin(page, out[used..]) orelse return null;
    used += begin;

    var pos: usize = 0;
    var line_no: u32 = 0;
    while (pos < src.len and line_no < PS_MAX_LINES) {
        const start = pos;
        while (pos < src.len and src[pos] != '\n') : (pos += 1) {}
        var line = src[start..pos];
        if (pos < src.len) pos += 1;
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        const n = std_ps.psText(page, 0, line_no, line, out[used..]) orelse return null;
        used += n;
        line_no += 1;
    }
    if (pos < src.len) limited.* = true;
    const end = std_ps.psEnd(out[used..]) orelse return null;
    used += end;
    return used;
}

pub fn decodeImage(src: []const u8, arena: *arena_mod.Arena,
    scratch: *arena_mod.Arena, max_px: i32) ?Image
{
    const k = detect(src);
    if (k == .png) {
        return std_png.decode(src, arena, scratch, max_px) catch return null;
    }
    if (k == .jpeg) {
        return std_jpeg.decode(src, arena, scratch, max_px) catch return null;
    }
    if (k == .pnm) {
        return std_pnm.decode(src, arena, max_px) catch return null;
    }
    return null;
}

pub fn encodePng(img: Image, out: []u8) ?usize {
    return std_pngenc.encode(img, out) catch return null;
}

fn copyRgbaRow(img: Image, y: i32, rgb: []u8) void {
    var x: i32 = 0;
    while (x < img.w) : (x += 1) {
        const off: usize = @intCast(usize, y) * img.stride + @intCast(usize, x) * 4;
        const o: usize = @intCast(usize, x) * 3;
        rgb[o] = img.pixels[off];
        rgb[o + 1] = img.pixels[off + 1];
        rgb[o + 2] = img.pixels[off + 2];
    }
}

// PWG Raster: "RaS2" sync word, one 1796-byte page header, then one encoded
// row per scanline. A single caller row buffer is reused for every row.
pub fn pwgEncode(img_in: Image, arena: *arena_mod.Arena,
    scratch: *arena_mod.Arena, out: []u8) ?usize
{
    var img = img_in;
    if (img.w > @intCast(i32, pwg_max_width) or img.h > @intCast(i32, pwg_max_height)) {
        var factor: i32 = 1;
        while (img.w / factor > @intCast(i32, pwg_max_width) or
            img.h / factor > @intCast(i32, pwg_max_height)) : (factor += 1)
        {}
        var dw = img.w / factor;
        var dh = img.h / factor;
        if (dw < 1) dw = 1;
        if (dh < 1) dh = 1;
        img = std_image.boxDownscale(img, dw, dh, arena) catch return null;
    }
    if (img.w <= 0 or img.h <= 0) return null;

    const page = std_pwg.PwgPage{
        .width = @intCast(u32, img.w),
        .height = @intCast(u32, img.h),
        .dpi = pwg_dpi,
    };
    var used: usize = 0;
    if (!append(out, &used, "RaS2")) return null;
    const hdr = std_pwg.pwgHeader(page, out[used..]);
    if (hdr == 0) return null;
    used += hdr;

    var row_buf: [pwg_max_width * 3]u8 = undefined;
    var y: i32 = 0;
    while (y < img.h) : (y += 1) {
        const row_len: usize = @intCast(usize, img.w) * 3;
        copyRgbaRow(img, y, row_buf[0..row_len]);
        const n = std_pwg.pwgRow(page, @intCast(u32, y), row_buf[0..row_len], out[used..]);
        if (n == 0) return null;
        used += n;
    }
    _ = scratch;
    return used;
}
