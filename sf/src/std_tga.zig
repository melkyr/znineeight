// std_tga.zig — Z98 std lib: TGA decoder (design §6, §7.7).
//
// Contract: `decode(src, arena, max_pixels) TgaError!Image`. Accepts image types
// 1/2/3 and RLE types 9/10/11 at 8/16/24/32-bit and writes canonical top-down
// tightly packed RGBA8 (stride = w*4). Colour-mapped pixels (8- or 16-bit
// indices) use 15/16/24/32-bit BGR/BGRA/5551 palettes; true-colour pixels are
// BGR (24), BGRA (32), or 1-bit-alpha 5551 (16); grayscale is 8-bit gray or
// 16-bit gray+alpha. The image-descriptor origin bits are honoured both ways
// vertically (bottom-up / top-down) and horizontally (right-to-left).
//
// RLE packets may cross scanlines: the packet cursor is independent of the row
// loop and every row consumes exactly `w` pixels, so a run or raw packet longer
// than a row is decoded row-wise without a whole-image intermediate. A trailing
// TGA 2.0 footer (and any other bytes past the pixel data) is ignored.
//
// Only the output image is allocated, from the caller's arena; `w*h >
// max_pixels` is `TooLarge` before allocation and there is no hidden heap.
// §6's 16 KiB row-buffer cap names PNG/GIF only and is not applied here.

const std = @import("std");
const std_image = @import("std_image.zig");

const Arena = std.arena.Arena;
const Image = std_image.Image;

pub const TgaError = error{ BadHeader, Unsupported, TooLarge, OutOfMemory };

fn getU16(src: []const u8, off: usize) u16 {
    return @intCast(u16, src[off]) | (@intCast(u16, src[off + 1]) << 8);
}

fn rawU16(b: []const u8) u16 {
    return @intCast(u16, b[0]) | (@intCast(u16, b[1]) << 8);
}

fn expand5(v: u32) u8 {
    const x = v & 31;
    return @intCast(u8, (x << 3) | (x >> 2));
}

fn cmapEntryBytes(bits: u8) usize {
    if (bits == 24) return 3;
    if (bits == 32) return 4;
    return 2;
}

// Yields pixel bytes in file scanline order, either directly or by expanding
// RLE packets. A packet's remaining count survives the row boundary.
const PixelReader = struct {
    src: []const u8,
    pos: usize,
    rle: bool,
    pb: usize,
    remaining: usize,
    run: bool,
    stored: [4]u8,
};

fn nextPixel(r: *PixelReader, out: []u8) TgaError!void {
    if (r.rle) {
        if (r.remaining == 0) {
            if (r.pos >= r.src.len) return error.BadHeader;
            const h = r.src[r.pos];
            r.pos += 1;
            r.remaining = @intCast(usize, @intCast(u32, h & 0x7f)) + 1;
            r.run = (h & 0x80) != 0;
            if (r.run) {
                if (r.pb > r.src.len - r.pos) return error.BadHeader;
                var k: usize = 0;
                while (k < r.pb) : (k += 1) r.stored[k] = r.src[r.pos + k];
                r.pos += r.pb;
            }
        }
        if (r.run) {
            var k: usize = 0;
            while (k < r.pb) : (k += 1) out[k] = r.stored[k];
        } else {
            if (r.pb > r.src.len - r.pos) return error.BadHeader;
            var k: usize = 0;
            while (k < r.pb) : (k += 1) out[k] = r.src[r.pos + k];
            r.pos += r.pb;
        }
        r.remaining -= 1;
        return;
    }
    if (r.pb > r.src.len - r.pos) return error.BadHeader;
    var k: usize = 0;
    while (k < r.pb) : (k += 1) out[k] = r.src[r.pos + k];
    r.pos += r.pb;
}

fn putOne(src: []const u8, base: u8, depth: u8, cmap_off: usize,
    cmap_len: usize, cmap_first: usize, cmap_bits: u8, raw: []const u8,
    out: []u8, o: usize) TgaError!void {
    if (base == 1) {
        var idx: usize = 0;
        if (depth == 8) {
            idx = @intCast(usize, raw[0]);
        } else {
            idx = @intCast(usize, rawU16(raw));
        }
        if (idx < cmap_first) return error.BadHeader;
        const rel = idx - cmap_first;
        if (rel >= cmap_len) return error.BadHeader;
        const so = cmap_off + rel * cmapEntryBytes(cmap_bits);
        if (cmap_bits == 24) {
            out[o] = src[so + 2];
            out[o + 1] = src[so + 1];
            out[o + 2] = src[so];
            out[o + 3] = 255;
        } else if (cmap_bits == 32) {
            out[o] = src[so + 2];
            out[o + 1] = src[so + 1];
            out[o + 2] = src[so];
            out[o + 3] = src[so + 3];
        } else {
            const v = getU16(src, so);
            out[o] = expand5(@intCast(u32, (v >> 10) & 31));
            out[o + 1] = expand5(@intCast(u32, (v >> 5) & 31));
            out[o + 2] = expand5(@intCast(u32, v & 31));
            out[o + 3] = if (cmap_bits == 16 and (v & 0x8000) == 0) 0 else 255;
        }
        return;
    }
    if (base == 2) {
        if (depth == 24) {
            out[o] = raw[2];
            out[o + 1] = raw[1];
            out[o + 2] = raw[0];
            out[o + 3] = 255;
        } else if (depth == 32) {
            out[o] = raw[2];
            out[o + 1] = raw[1];
            out[o + 2] = raw[0];
            out[o + 3] = raw[3];
        } else {
            const v = rawU16(raw);
            out[o] = expand5(@intCast(u32, (v >> 10) & 31));
            out[o + 1] = expand5(@intCast(u32, (v >> 5) & 31));
            out[o + 2] = expand5(@intCast(u32, v & 31));
            out[o + 3] = if ((v & 0x8000) == 0) 0 else 255;
        }
        return;
    }
    if (depth == 8) {
        out[o] = raw[0];
        out[o + 1] = raw[0];
        out[o + 2] = raw[0];
        out[o + 3] = 255;
    } else {
        out[o] = raw[0];
        out[o + 1] = raw[0];
        out[o + 2] = raw[0];
        out[o + 3] = raw[1];
    }
}

// Decode a TGA stream into top-down tightly packed RGBA8.
pub fn decode(src: []const u8, arena: *Arena, max_pixels: i32) TgaError!Image {
    if (src.len < 18) return error.BadHeader;

    const id_len: usize = @intCast(usize, src[0]);
    const cmap_type: u8 = src[1];
    const itype: u8 = src[2];
    const cmap_first: usize = @intCast(usize, getU16(src, 3));
    const cmap_len: usize = @intCast(usize, getU16(src, 5));
    const cmap_bits: u8 = src[7];
    const w16 = getU16(src, 12);
    const h16 = getU16(src, 14);
    const depth: u8 = src[16];
    const desc: u8 = src[17];

    var base: u8 = 0;
    var rle = false;
    if (itype == 1) {
        base = 1;
    } else if (itype == 9) {
        base = 1;
        rle = true;
    } else if (itype == 2) {
        base = 2;
    } else if (itype == 10) {
        base = 2;
        rle = true;
    } else if (itype == 3) {
        base = 3;
    } else if (itype == 11) {
        base = 3;
        rle = true;
    } else {
        return error.Unsupported;
    }

    if (base == 1) {
        if (cmap_type != 1 or cmap_len == 0) return error.BadHeader;
    } else {
        if (cmap_type != 0) return error.BadHeader;
    }

    if (w16 == 0 or h16 == 0) return error.BadHeader;
    const w: usize = @intCast(usize, w16);
    const h: usize = @intCast(usize, h16);
    const npix: i64 = @intCast(i64, w) * @intCast(i64, h);
    if (npix > @intCast(i64, max_pixels)) return error.TooLarge;

    var pb: usize = 0;
    if (base == 1) {
        if (depth != 8 and depth != 16) return error.Unsupported;
        pb = @intCast(usize, depth / 8);
        if (!(cmap_bits == 15 or cmap_bits == 16 or cmap_bits == 24
            or cmap_bits == 32)) {
            return error.Unsupported;
        }
    } else if (base == 2) {
        if (depth != 16 and depth != 24 and depth != 32) return error.Unsupported;
        pb = @intCast(usize, depth / 8);
    } else {
        if (depth != 8 and depth != 16) return error.Unsupported;
        pb = @intCast(usize, depth / 8);
    }

    var pos: usize = 18;
    if (id_len > src.len - pos) return error.BadHeader;
    pos += id_len;

    var cmap_off: usize = 0;
    if (base == 1) {
        const map_bytes: usize = cmap_len * cmapEntryBytes(cmap_bits);
        if (map_bytes > src.len - pos) return error.BadHeader;
        cmap_off = pos;
        pos += map_bytes;
    }

    const stride: usize = w * 4;
    const out_bytes: usize = @intCast(usize, npix) * 4;
    const raw_out = std.arena.alloc(arena, out_bytes) catch return error.OutOfMemory;
    const out = raw_out[0..out_bytes];

    var reader = PixelReader{
        .src = src,
        .pos = pos,
        .rle = rle,
        .pb = pb,
        .remaining = 0,
        .run = false,
        .stored = [4]u8{ 0, 0, 0, 0 },
    };

    const top = (desc & 0x20) != 0;
    const right = (desc & 0x10) != 0;
    var fy: usize = 0;
    while (fy < h) : (fy += 1) {
        const dy: usize = if (top) fy else h - 1 - fy;
        var fx: usize = 0;
        while (fx < w) : (fx += 1) {
            var raw: [4]u8 = undefined;
            try nextPixel(&reader, raw[0..]);
            const dx: usize = if (right) w - 1 - fx else fx;
            const o: usize = dy * stride + dx * 4;
            try putOne(src, base, depth, cmap_off, cmap_len, cmap_first,
                cmap_bits, raw[0..], out, o);
        }
    }

    return Image{
        .w = @intCast(i32, w16),
        .h = @intCast(i32, h16),
        .stride = stride,
        .pixels = out,
        .fmt = std_image.RGBA8,
    };
}
