// std_bmp.zig — Z98 std lib L5: streaming 1-bit / 24-bit BMP writer (M1 §8.7).
//
// Contract: the caller opens a writable std_file.File and stores it in
// BmpWriter.file; the header function sets width, height, bpp, row_stride and
// rows_written = 0. writeRow requires row.len == row_stride and
// rows_written < height, then increments rows_written. finish requires
// rows_written == height and flushes the caller's file without closing it.
//
// Format: 14-byte BITMAPFILEHEADER + 40-byte BITMAPINFOHEADER; little-endian
// fields; positive height (bottom-up rows supplied by the caller); row stride
// ((width * bpp + 31) / 32) * 4; 1-bit pixels MSB-first with a black/white
// palette; 24-bit rows BGR zero-padded to 4 bytes. No allocation; any file
// write/flush failure maps to WriteFailed, and contract violations map to
// InvalidSize. OutOfMemory is in the spec error set but the writer never
// allocates.

const std_file = @import("std_file.zig");
const std = @import("std");
const std_image = @import("std_image.zig");

const Arena = std.arena.Arena;
const Image = std_image.Image;

pub const BmpError = error{ WriteFailed, InvalidSize, OutOfMemory };

pub const BmpWriter = struct {
    file: *std_file.File,
    width: i32,
    height: i32,
    bpp: u8,
    row_stride: i32,
    rows_written: i32,
};

fn writeAll(w: *BmpWriter, bytes: []const u8) BmpError!void {
    var off: usize = 0;
    while (off < bytes.len) {
        const n = std_file.write(w.file, bytes[off..]) catch return error.WriteFailed;
        if (n == 0) return error.WriteFailed;
        off += n;
    }
}

fn putU16(out: []u8, off: usize, v: u16) void {
    out[off] = @intCast(u8, v & 255);
    out[off + 1] = @intCast(u8, (v >> 8) & 255);
}

fn putU32(out: []u8, off: usize, v: u32) void {
    out[off] = @intCast(u8, v & 255);
    out[off + 1] = @intCast(u8, (v >> 8) & 255);
    out[off + 2] = @intCast(u8, (v >> 16) & 255);
    out[off + 3] = @intCast(u8, (v >> 24) & 255);
}

// Validate the dimensions, set the caller-contract fields, and derive the
// 4-byte-padded row stride with a 64-bit intermediate.
fn setup(w: *BmpWriter, width: i32, height: i32, bpp: u8) BmpError!void {
    if (width <= 0 or height <= 0) return error.InvalidSize;
    const bits: i64 = @intCast(i64, width) * @intCast(i64, bpp);
    const stride: i64 = ((bits + 31) / 32) * 4;
    if (stride > 2147483647) return error.InvalidSize;
    w.width = width;
    w.height = height;
    w.bpp = bpp;
    w.row_stride = @intCast(i32, stride);
    w.rows_written = 0;
}

fn writeHeader(w: *BmpWriter) BmpError!void {
    var offbits: u32 = 54;
    if (w.bpp == 1) offbits = 62;

    const image64: i64 = @intCast(i64, w.row_stride) * @intCast(i64, w.height);
    if (image64 < 0 or image64 > 4294967295) return error.InvalidSize;
    const image: u32 = @intCast(u32, image64);
    const file_size: u32 = offbits + image;

    var fh: [14]u8 = undefined;
    fh[0] = 'B';
    fh[1] = 'M';
    putU32(fh[0..], 2, file_size);
    putU16(fh[0..], 6, 0);
    putU16(fh[0..], 8, 0);
    putU32(fh[0..], 10, offbits);

    var ih: [40]u8 = undefined;
    putU32(ih[0..], 0, 40);
    putU32(ih[0..], 4, @intCast(u32, w.width));
    putU32(ih[0..], 8, @intCast(u32, w.height));
    putU16(ih[0..], 12, 1);
    putU16(ih[0..], 14, @intCast(u16, w.bpp));
    putU32(ih[0..], 16, 0);
    putU32(ih[0..], 20, image);
    putU32(ih[0..], 24, 0);
    putU32(ih[0..], 28, 0);
    var clr_used: u32 = 0;
    if (w.bpp == 1) clr_used = 2;
    putU32(ih[0..], 32, clr_used);
    putU32(ih[0..], 36, 0);

    try writeAll(w, fh[0..]);
    try writeAll(w, ih[0..]);
    if (w.bpp == 1) {
        const palette = [_]u8{ 0, 0, 0, 0, 255, 255, 255, 0 };
        try writeAll(w, palette[0..]);
    }
}

pub fn write1BitHeader(w: *BmpWriter, width: i32, height: i32) BmpError!void {
    try setup(w, width, height, 1);
    try writeHeader(w);
}

pub fn write24Header(w: *BmpWriter, width: i32, height: i32) BmpError!void {
    try setup(w, width, height, 24);
    try writeHeader(w);
}

pub fn writeRow(w: *BmpWriter, row: []const u8) BmpError!void {
    if (w.row_stride <= 0) return error.InvalidSize;
    if (row.len != @intCast(usize, w.row_stride)) return error.InvalidSize;
    if (w.rows_written >= w.height) return error.InvalidSize;
    try writeAll(w, row);
    w.rows_written += 1;
}

pub fn finish(w: *BmpWriter) BmpError!void {
    if (w.rows_written != w.height) return error.InvalidSize;
    std_file.flush(w.file) catch {
        return error.WriteFailed;
    };
}

// --- reader (M3 §7.9) -------------------------------------------------------

pub const BmpReadError = error{ BadHeader, Unsupported, TooLarge, OutOfMemory };

fn getU16(src: []const u8, off: usize) u16 {
    return @intCast(u16, src[off]) | (@intCast(u16, src[off + 1]) << 8);
}

fn getU32(src: []const u8, off: usize) u32 {
    var v: u32 = @intCast(u32, src[off]);
    v = v | (@intCast(u32, src[off + 1]) << 8);
    v = v | (@intCast(u32, src[off + 2]) << 16);
    v = v | (@intCast(u32, src[off + 3]) << 24);
    return v;
}

fn getI32(src: []const u8, off: usize) i32 {
    return @bitCast(i32, getU32(src, off));
}

fn putRgbaFromBgra(src: []const u8, so: usize, dst: []u8, o: usize) void {
    dst[o] = src[so + 2];
    dst[o + 1] = src[so + 1];
    dst[o + 2] = src[so];
    dst[o + 3] = 255;
}

// Decode one uncompressed BI_RGB BMP into top-down tightly packed RGBA8.
// Indexed 1/4/8-bit input is palette validated (palette fits before the pixel
// offset and every index is in range) and 32-bit input is treated as BGRX.
pub fn read(src: []const u8, arena: *Arena, max_pixels: i32) BmpReadError!Image {
    if (src.len < 54) return error.BadHeader;
    if (src[0] != 'B' or src[1] != 'M') return error.BadHeader;

    const off_bits: u32 = getU32(src, 10);
    const bi_size: u32 = getU32(src, 14);
    if (bi_size < 40) return error.BadHeader;
    const header_end: i64 = 14 + @intCast(i64, bi_size);
    if (header_end > @intCast(i64, src.len)) return error.BadHeader;

    const w: i32 = getI32(src, 18);
    if (w <= 0) return error.BadHeader;
    const raw_h: i32 = getI32(src, 22);
    if (raw_h == 0) return error.BadHeader;
    const top_down = raw_h < 0;
    var h64: i64 = @intCast(i64, raw_h);
    if (h64 < 0) h64 = -h64;
    if (h64 > 2147483647) return error.BadHeader;
    const h: i32 = @intCast(i32, h64);

    if (getU16(src, 26) != 1) return error.BadHeader;
    const bpp: u16 = getU16(src, 28);
    const compression: u32 = getU32(src, 30);
    if (compression != 0) return error.Unsupported;
    if (!(bpp == 1 or bpp == 4 or bpp == 8 or bpp == 24 or bpp == 32)) {
        return error.Unsupported;
    }

    const npix: i64 = @intCast(i64, w) * h64;
    if (npix > @intCast(i64, max_pixels)) return error.TooLarge;

    var pal_entries: i64 = 0;
    const pal_start: i64 = header_end;
    if (bpp <= 8) {
        const clr_used: u32 = getU32(src, 46);
        if (clr_used != 0) {
            pal_entries = @intCast(i64, clr_used);
        } else if (bpp == 1) {
            pal_entries = 2;
        } else if (bpp == 4) {
            pal_entries = 16;
        } else {
            pal_entries = 256;
        }
        if (pal_entries <= 0 or pal_entries > 256) return error.BadHeader;
        const pal_end: i64 = pal_start + pal_entries * 4;
        if (pal_end > @intCast(i64, src.len)) return error.BadHeader;
        if (pal_end > @intCast(i64, off_bits)) return error.BadHeader;
    }

    const bits: i64 = @intCast(i64, w) * @intCast(i64, bpp);
    const stride64: i64 = ((bits + 31) / 32) * 4;
    if (stride64 <= 0 or stride64 > 2147483647) return error.BadHeader;
    const data_start: i64 = @intCast(i64, off_bits);
    if (data_start < header_end) return error.BadHeader;
    if (data_start > @intCast(i64, src.len)) return error.BadHeader;
    const need: i64 = data_start + stride64 * h64;
    if (need > @intCast(i64, src.len)) return error.BadHeader;

    const out_bytes: usize = @intCast(usize, npix * 4);
    const p = std.arena.alloc(arena, out_bytes) catch return error.OutOfMemory;
    const img = Image{
        .w = w,
        .h = h,
        .stride = @intCast(usize, @intCast(i64, w) * 4),
        .pixels = p[0..out_bytes],
        .fmt = std_image.RGBA8,
    };

    const dstart: usize = @intCast(usize, data_start);
    const ps: usize = @intCast(usize, pal_start);
    const entries: usize = @intCast(usize, pal_entries);

    var y: i32 = 0;
    while (y < h) : (y += 1) {
        var file_row: i64 = @intCast(i64, y);
        if (!top_down) file_row = h64 - 1 - file_row;
        const src_off: usize = dstart + @intCast(usize, file_row * stride64);
        const dst_off: usize = @intCast(usize, @intCast(i64, y) * @intCast(i64, img.stride));
        var x: i32 = 0;
        while (x < w) : (x += 1) {
            const o: usize = dst_off + @intCast(usize, @intCast(i64, x) * 4);
            if (bpp == 24) {
                const so: usize = src_off + @intCast(usize, @intCast(i64, x) * 3);
                putRgbaFromBgra(src, so, img.pixels, o);
            } else if (bpp == 32) {
                const so: usize = src_off + @intCast(usize, @intCast(i64, x) * 4);
                putRgbaFromBgra(src, so, img.pixels, o);
            } else {
                var idx: usize = 0;
                if (bpp == 8) {
                    idx = @intCast(usize, src[src_off + @intCast(usize, x)]);
                } else if (bpp == 4) {
                    const xb: usize = @intCast(usize, x);
                    const byte = src[src_off + xb / 2];
                    if ((xb & 1) == 0) {
                        idx = @intCast(usize, byte >> 4);
                    } else {
                        idx = @intCast(usize, byte & 15);
                    }
                } else {
                    const xb: usize = @intCast(usize, x);
                    const byte = src[src_off + xb / 8];
                    const sh: u32 = @intCast(u32, 7 - @intCast(i32, xb & 7));
                    idx = @intCast(usize, (byte >> sh) & 1);
                }
                if (idx >= entries) return error.BadHeader;
                putRgbaFromBgra(src, ps + idx * 4, img.pixels, o);
            }
        }
    }
    return img;
}
