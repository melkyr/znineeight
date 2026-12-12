// std_image.zig — Z98 std lib: canonical RGBA8 image model, integer resize /
// fit / crop, rotate / flip, source-over blend, a private 8x16 font, and magic
// sniffing (design §6, §7.8).
//
// Contract: images are top-down, tightly packed RGBA8 (stride = w*4 for
// decoders). Every resize/fit/rotate/flip allocates only from caller-owned
// arenas; the 4,000,000-pixel cap rejects larger results with TooLarge before
// allocating. `fitCrop` writes its final image to `arena` and keeps at most one
// full-size horizontal intermediate in `scratch`, so boxH + boxV + output are
// never live together. Pixel arithmetic is i32/i64 (no u8 overflow traps).
// `std_image` imports no codec module.
//
// Resize conventions (operator-approved):
//   * boxDownscale: horizontal then vertical, per-pass integer average (floor),
//     rejects dw>sw or dh>sh with InvalidSize.
//   * bilinearUpscale: src=(out+0.5)*src_n/dst_n-0.5, clamped to the source,
//     16.16 fixed point with >>16 truncation.
//   * fitCrop modes FIT=0 (opaque-black letterbox), FILL=1 (centered crop with
//     floor origin), STRETCH=2 (box when both axes shrink, else bilinear);
//     final output in `arena`, one horizontal intermediate in `scratch`.
//   * rotate90 dir 0 = clockwise, dir 1 = counter-clockwise.
//
// The 8x16 font table at the bottom is copied from the verified public-domain
// IBM VGA/MCGA VGA8.F16 source; no code imports the example font module.

const std = @import("std");

pub const RGB8: u8 = 0;
pub const RGBA8: u8 = 1;

pub const max_pixels: i32 = 4000000;

pub const FIT: u8 = 0;
pub const FILL: u8 = 1;
pub const STRETCH: u8 = 2;

pub const Image = struct {
    w: i32,
    h: i32,
    stride: usize,
    pixels: []u8,
    fmt: u8,
};

pub const Dim = struct {
    w: i32,
    h: i32,
};

pub const ImageError = error{ InvalidSize, TooLarge, OutOfMemory };

pub const SniffFormat = enum(u8) {
    png,
    jpeg,
    gif,
    bmp,
    tga,
    pnm,
    unsupported,
    unknown,
};

fn checkDims(w: i32, h: i32) ImageError!void {
    if (w <= 0 or h <= 0) return error.InvalidSize;
    const n: i64 = @intCast(i64, w) * @intCast(i64, h);
    if (n > @intCast(i64, max_pixels)) return error.TooLarge;
}

fn checkImage(img: Image) ImageError!void {
    if (img.w <= 0 or img.h <= 0) return error.InvalidSize;
    if (@intCast(i64, img.stride) < @intCast(i64, img.w) * 4) return error.InvalidSize;
    const need: i64 = @intCast(i64, img.stride) * @intCast(i64, img.h);
    if (need < 0) return error.InvalidSize;
    if (@intCast(i64, img.pixels.len) < need) return error.InvalidSize;
}

fn allocImage(w: i32, h: i32, arena: *std.arena.Arena) ImageError!Image {
    try checkDims(w, h);
    const n: i64 = @intCast(i64, w) * @intCast(i64, h);
    const bytes: usize = @intCast(usize, n * 4);
    const p = std.arena.alloc(arena, bytes) catch return error.OutOfMemory;
    return Image{
        .w = w,
        .h = h,
        .stride = @intCast(usize, @intCast(i64, w) * 4),
        .pixels = p[0..bytes],
        .fmt = RGBA8,
    };
}

fn pixOff(img: Image, x: i32, y: i32) usize {
    const off: i64 = @intCast(i64, y) * @intCast(i64, img.stride) + @intCast(i64, x) * 4;
    return @intCast(usize, off);
}

fn copyImage(src: Image, arena: *std.arena.Arena) ImageError!Image {
    try checkImage(src);
    const out = try allocImage(src.w, src.h, arena);
    var y: i32 = 0;
    while (y < src.h) : (y += 1) {
        const so = pixOff(src, 0, y);
        const dst = pixOff(out, 0, y);
        var i: usize = 0;
        const row: usize = @intCast(usize, @intCast(i64, src.w) * 4);
        while (i < row) : (i += 1) {
            out.pixels[dst + i] = src.pixels[so + i];
        }
    }
    return out;
}

// --- box downscale: horizontal pass, then vertical pass, floor each ---

fn boxH(src: Image, dw: i32, arena: *std.arena.Arena) ImageError!Image {
    try checkImage(src);
    const out = try allocImage(dw, src.h, arena);
    var y: i32 = 0;
    while (y < src.h) : (y += 1) {
        var x: i32 = 0;
        while (x < dw) : (x += 1) {
            const x0: i64 = (@intCast(i64, x) * @intCast(i64, src.w)) / @intCast(i64, dw);
            const x1: i64 = ((@intCast(i64, x) + 1) * @intCast(i64, src.w)) / @intCast(i64, dw);
            const cnt: i64 = x1 - x0;
            if (cnt <= 0) return error.InvalidSize;
            var sr: i64 = 0;
            var sg: i64 = 0;
            var sb: i64 = 0;
            var sa: i64 = 0;
            var sx: i64 = x0;
            while (sx < x1) : (sx += 1) {
                const off: usize = @intCast(usize, @intCast(i64, y) * @intCast(i64, src.stride) + sx * 4);
                sr += @intCast(i64, src.pixels[off]);
                sg += @intCast(i64, src.pixels[off + 1]);
                sb += @intCast(i64, src.pixels[off + 2]);
                sa += @intCast(i64, src.pixels[off + 3]);
            }
            const oo = pixOff(out, x, y);
            out.pixels[oo] = @intCast(u8, sr / cnt);
            out.pixels[oo + 1] = @intCast(u8, sg / cnt);
            out.pixels[oo + 2] = @intCast(u8, sb / cnt);
            out.pixels[oo + 3] = @intCast(u8, sa / cnt);
        }
    }
    return out;
}

fn boxV(src: Image, dh: i32, arena: *std.arena.Arena) ImageError!Image {
    try checkImage(src);
    const out = try allocImage(src.w, dh, arena);
    var y: i32 = 0;
    while (y < dh) : (y += 1) {
        const y0: i64 = (@intCast(i64, y) * @intCast(i64, src.h)) / @intCast(i64, dh);
        const y1: i64 = ((@intCast(i64, y) + 1) * @intCast(i64, src.h)) / @intCast(i64, dh);
        const cnt: i64 = y1 - y0;
        if (cnt <= 0) return error.InvalidSize;
        var x: i32 = 0;
        while (x < src.w) : (x += 1) {
            var sr: i64 = 0;
            var sg: i64 = 0;
            var sb: i64 = 0;
            var sa: i64 = 0;
            var sy: i64 = y0;
            while (sy < y1) : (sy += 1) {
                const off: usize = @intCast(usize, sy * @intCast(i64, src.stride) + @intCast(i64, x) * 4);
                sr += @intCast(i64, src.pixels[off]);
                sg += @intCast(i64, src.pixels[off + 1]);
                sb += @intCast(i64, src.pixels[off + 2]);
                sa += @intCast(i64, src.pixels[off + 3]);
            }
            const oo = pixOff(out, x, y);
            out.pixels[oo] = @intCast(u8, sr / cnt);
            out.pixels[oo + 1] = @intCast(u8, sg / cnt);
            out.pixels[oo + 2] = @intCast(u8, sb / cnt);
            out.pixels[oo + 3] = @intCast(u8, sa / cnt);
        }
    }
    return out;
}

pub fn boxDownscale(src: Image, dw: i32, dh: i32, arena: *std.arena.Arena) ImageError!Image {
    try checkImage(src);
    try checkDims(dw, dh);
    if (dw > src.w or dh > src.h) return error.InvalidSize;
    const tmp = try boxH(src, dw, arena);
    return boxV(tmp, dh, arena);
}

// --- bilinear: half-pixel centers in 16.16, clamped, >>16 each pass ---

fn coordFixed(out: i32, src_n: i32, dst_n: i32) i64 {
    const num: i64 = (@intCast(i64, out) * 2 + 1) * @intCast(i64, src_n) * 32768;
    return (num / @intCast(i64, dst_n)) - 32768;
}

fn clampCoord(v: i64, n: i32) i64 {
    const hi: i64 = (@intCast(i64, n) - 1) * 65536;
    if (v < 0) return 0;
    if (v > hi) return hi;
    return v;
}

fn bilinearH(src: Image, dw: i32, arena: *std.arena.Arena) ImageError!Image {
    try checkImage(src);
    const out = try allocImage(dw, src.h, arena);
    var y: i32 = 0;
    while (y < src.h) : (y += 1) {
        var x: i32 = 0;
        while (x < dw) : (x += 1) {
            const cf = clampCoord(coordFixed(x, src.w, dw), src.w);
            const x0: i32 = @intCast(i32, cf >> 16);
            var x1: i32 = x0 + 1;
            if (x1 >= src.w) x1 = src.w - 1;
            const fx: i64 = cf & 65535;
            const inv: i64 = 65536 - fx;
            const o0 = pixOff(src, x0, y);
            const o1 = pixOff(src, x1, y);
            const oo = pixOff(out, x, y);
            var c: usize = 0;
            while (c < 4) : (c += 1) {
                const a: i64 = @intCast(i64, src.pixels[o0 + c]);
                const b: i64 = @intCast(i64, src.pixels[o1 + c]);
                out.pixels[oo + c] = @intCast(u8, (a * inv + b * fx) >> 16);
            }
        }
    }
    return out;
}

fn bilinearV(src: Image, dh: i32, arena: *std.arena.Arena) ImageError!Image {
    try checkImage(src);
    const out = try allocImage(src.w, dh, arena);
    var y: i32 = 0;
    while (y < dh) : (y += 1) {
        const cf = clampCoord(coordFixed(y, src.h, dh), src.h);
        const y0: i32 = @intCast(i32, cf >> 16);
        var y1: i32 = y0 + 1;
        if (y1 >= src.h) y1 = src.h - 1;
        const fy: i64 = cf & 65535;
        const inv: i64 = 65536 - fy;
        var x: i32 = 0;
        while (x < src.w) : (x += 1) {
            const o0 = pixOff(src, x, y0);
            const o1 = pixOff(src, x, y1);
            const oo = pixOff(out, x, y);
            var c: usize = 0;
            while (c < 4) : (c += 1) {
                const a: i64 = @intCast(i64, src.pixels[o0 + c]);
                const b: i64 = @intCast(i64, src.pixels[o1 + c]);
                out.pixels[oo + c] = @intCast(u8, (a * inv + b * fy) >> 16);
            }
        }
    }
    return out;
}

pub fn bilinearUpscale(src: Image, dw: i32, dh: i32, arena: *std.arena.Arena) ImageError!Image {
    const tmp = try bilinearH(src, dw, arena);
    return bilinearV(tmp, dh, arena);
}

// --- fit / fill / stretch ---

fn fillBlack(out: Image) void {
    var i: usize = 0;
    while (i < out.pixels.len) : (i += 4) {
        out.pixels[i] = 0;
        out.pixels[i + 1] = 0;
        out.pixels[i + 2] = 0;
        out.pixels[i + 3] = 255;
    }
}

fn copyInto(src: Image, crop_x: i32, crop_y: i32, out_w: i32, out_h: i32,
    dst: Image, ox: i32, oy: i32) void {
    var y: i32 = 0;
    while (y < out_h) : (y += 1) {
        var x: i32 = 0;
        while (x < out_w) : (x += 1) {
            const so = pixOff(src, crop_x + x, crop_y + y);
            const oo = pixOff(dst, ox + x, oy + y);
            dst.pixels[oo] = src.pixels[so];
            dst.pixels[oo + 1] = src.pixels[so + 1];
            dst.pixels[oo + 2] = src.pixels[so + 2];
            dst.pixels[oo + 3] = src.pixels[so + 3];
        }
    }
}

fn boxVInto(src: Image, scaled_h: i32, crop_x: i32, crop_y: i32,
    dst: Image, ox: i32, oy: i32, out_w: i32, out_h: i32) ImageError!void {
    var r: i32 = 0;
    while (r < out_h) : (r += 1) {
        const sy: i64 = @intCast(i64, crop_y) + @intCast(i64, r);
        const y0: i64 = (sy * @intCast(i64, src.h)) / @intCast(i64, scaled_h);
        const y1: i64 = ((sy + 1) * @intCast(i64, src.h)) / @intCast(i64, scaled_h);
        const cnt: i64 = y1 - y0;
        if (cnt <= 0) return error.InvalidSize;
        var c: i32 = 0;
        while (c < out_w) : (c += 1) {
            const sx: i64 = @intCast(i64, crop_x) + @intCast(i64, c);
            var sr: i64 = 0;
            var sg: i64 = 0;
            var sb: i64 = 0;
            var sa: i64 = 0;
            var yy: i64 = y0;
            while (yy < y1) : (yy += 1) {
                const off: usize = @intCast(usize,
                    yy * @intCast(i64, src.stride) + sx * 4);
                sr += @intCast(i64, src.pixels[off]);
                sg += @intCast(i64, src.pixels[off + 1]);
                sb += @intCast(i64, src.pixels[off + 2]);
                sa += @intCast(i64, src.pixels[off + 3]);
            }
            const oo = pixOff(dst, ox + c, oy + r);
            dst.pixels[oo] = @intCast(u8, sr / cnt);
            dst.pixels[oo + 1] = @intCast(u8, sg / cnt);
            dst.pixels[oo + 2] = @intCast(u8, sb / cnt);
            dst.pixels[oo + 3] = @intCast(u8, sa / cnt);
        }
    }
}

fn bilinearVInto(src: Image, scaled_h: i32, crop_x: i32, crop_y: i32,
    dst: Image, ox: i32, oy: i32, out_w: i32, out_h: i32) void {
    var r: i32 = 0;
    while (r < out_h) : (r += 1) {
        const sy: i32 = crop_y + r;
        const cf = clampCoord(coordFixed(sy, src.h, scaled_h), src.h);
        const y0: i32 = @intCast(i32, cf >> 16);
        var y1: i32 = y0 + 1;
        if (y1 >= src.h) y1 = src.h - 1;
        const fy: i64 = cf & 65535;
        const inv: i64 = 65536 - fy;
        var c: i32 = 0;
        while (c < out_w) : (c += 1) {
            const sx: i32 = crop_x + c;
            const o0 = pixOff(src, sx, y0);
            const o1 = pixOff(src, sx, y1);
            const oo = pixOff(dst, ox + c, oy + r);
            var k: usize = 0;
            while (k < 4) : (k += 1) {
                const a: i64 = @intCast(i64, src.pixels[o0 + k]);
                const b: i64 = @intCast(i64, src.pixels[o1 + k]);
                dst.pixels[oo + k] = @intCast(u8, (a * inv + b * fy) >> 16);
            }
        }
    }
}

fn scaleInto(src: Image, nw: i32, nh: i32,
    crop_x: i32, crop_y: i32, out_w: i32, out_h: i32,
    dst: Image, ox: i32, oy: i32,
    scratch: *std.arena.Arena) ImageError!void {
    if (nw == src.w and nh == src.h) {
        copyInto(src, crop_x, crop_y, out_w, out_h, dst, ox, oy);
        return;
    }
    const use_box: bool = (nw <= src.w and nh <= src.h);
    var h: Image = undefined;
    if (use_box) {
        h = try boxH(src, nw, scratch);
    } else {
        h = try bilinearH(src, nw, scratch);
    }
    if (use_box) {
        try boxVInto(h, nh, crop_x, crop_y, dst, ox, oy, out_w, out_h);
    } else {
        bilinearVInto(h, nh, crop_x, crop_y, dst, ox, oy, out_w, out_h);
    }
}

pub fn fitCrop(src: Image, dw: i32, dh: i32, mode: u8, arena: *std.arena.Arena,
    scratch: *std.arena.Arena) ImageError!Image {
    try checkImage(src);
    try checkDims(dw, dh);
    const lhs: i64 = @intCast(i64, src.w) * @intCast(i64, dh);
    const rhs: i64 = @intCast(i64, src.h) * @intCast(i64, dw);

    if (mode == FIT) {
        var nw: i32 = 0;
        var nh: i32 = 0;
        if (lhs > rhs) {
            nw = dw;
            nh = @intCast(i32, (@intCast(i64, src.h) * @intCast(i64, dw)) / @intCast(i64, src.w));
        } else {
            nh = dh;
            nw = @intCast(i32, (@intCast(i64, src.w) * @intCast(i64, dh)) / @intCast(i64, src.h));
        }
        if (nw < 1) nw = 1;
        if (nh < 1) nh = 1;
        const out = try allocImage(dw, dh, arena);
        fillBlack(out);
        const ox: i32 = (dw - nw) / 2;
        const oy: i32 = (dh - nh) / 2;
        try scaleInto(src, nw, nh, 0, 0, nw, nh, out, ox, oy, scratch);
        return out;
    }

    if (mode == FILL) {
        var nw: i32 = 0;
        var nh: i32 = 0;
        if (lhs > rhs) {
            nh = dh;
            nw = @intCast(i32, (@intCast(i64, src.w) * @intCast(i64, dh)) / @intCast(i64, src.h));
        } else {
            nw = dw;
            nh = @intCast(i32, (@intCast(i64, src.h) * @intCast(i64, dw)) / @intCast(i64, src.w));
        }
        if (nw < dw) nw = dw;
        if (nh < dh) nh = dh;
        const ox: i32 = (nw - dw) / 2;
        const oy: i32 = (nh - dh) / 2;
        const out = try allocImage(dw, dh, arena);
        try scaleInto(src, nw, nh, ox, oy, dw, dh, out, 0, 0, scratch);
        return out;
    }

    if (mode == STRETCH) {
        const out = try allocImage(dw, dh, arena);
        try scaleInto(src, dw, dh, 0, 0, dw, dh, out, 0, 0, scratch);
        return out;
    }

    return error.InvalidSize;
}

// --- rotate / flip ---

pub fn rotate90(src: Image, dir: u8, arena: *std.arena.Arena) ImageError!Image {
    try checkImage(src);
    if (dir != 0 and dir != 1) return error.InvalidSize;
    const out = try allocImage(src.h, src.w, arena);
    var y: i32 = 0;
    while (y < out.h) : (y += 1) {
        var x: i32 = 0;
        while (x < out.w) : (x += 1) {
            var sx: i32 = 0;
            var sy: i32 = 0;
            if (dir == 0) {
                sx = y;
                sy = src.h - 1 - x;
            } else {
                sx = src.w - 1 - y;
                sy = x;
            }
            const so = pixOff(src, sx, sy);
            const oo = pixOff(out, x, y);
            out.pixels[oo] = src.pixels[so];
            out.pixels[oo + 1] = src.pixels[so + 1];
            out.pixels[oo + 2] = src.pixels[so + 2];
            out.pixels[oo + 3] = src.pixels[so + 3];
        }
    }
    return out;
}

pub fn flipH(src: Image, arena: *std.arena.Arena) ImageError!Image {
    try checkImage(src);
    const out = try allocImage(src.w, src.h, arena);
    var y: i32 = 0;
    while (y < src.h) : (y += 1) {
        var x: i32 = 0;
        while (x < src.w) : (x += 1) {
            const so = pixOff(src, src.w - 1 - x, y);
            const oo = pixOff(out, x, y);
            out.pixels[oo] = src.pixels[so];
            out.pixels[oo + 1] = src.pixels[so + 1];
            out.pixels[oo + 2] = src.pixels[so + 2];
            out.pixels[oo + 3] = src.pixels[so + 3];
        }
    }
    return out;
}

pub fn flipV(src: Image, arena: *std.arena.Arena) ImageError!Image {
    try checkImage(src);
    const out = try allocImage(src.w, src.h, arena);
    var y: i32 = 0;
    while (y < src.h) : (y += 1) {
        var x: i32 = 0;
        while (x < src.w) : (x += 1) {
            const so = pixOff(src, x, src.h - 1 - y);
            const oo = pixOff(out, x, y);
            out.pixels[oo] = src.pixels[so];
            out.pixels[oo + 1] = src.pixels[so + 1];
            out.pixels[oo + 2] = src.pixels[so + 2];
            out.pixels[oo + 3] = src.pixels[so + 3];
        }
    }
    return out;
}

// --- blend ---

pub fn blendOver(dst: []u8, src: []const u8, w: i32, h: i32) void {
    if (w <= 0 or h <= 0) return;
    const n64: i64 = @intCast(i64, w) * @intCast(i64, h) * 4;
    if (n64 <= 0) return;
    const n: usize = @intCast(usize, n64);
    if (dst.len < n or src.len < n) return;
    var i: usize = 0;
    while (i < n) : (i += 4) {
        const sa: i64 = @intCast(i64, src[i + 3]);
        const inv: i64 = 255 - sa;
        const dr: i64 = @intCast(i64, dst[i]);
        const dg: i64 = @intCast(i64, dst[i + 1]);
        const db: i64 = @intCast(i64, dst[i + 2]);
        dst[i] = @intCast(u8, (@intCast(i64, src[i]) * sa + dr * inv) / 255);
        dst[i + 1] = @intCast(u8, (@intCast(i64, src[i + 1]) * sa + dg * inv) / 255);
        dst[i + 2] = @intCast(u8, (@intCast(i64, src[i + 2]) * sa + db * inv) / 255);
        dst[i + 3] = 255;
    }
}

// --- private 8x16 font + text drawing ---

// font8x16.zig — 8x16 1bpp bitmap font, ASCII 32..126 (95 glyphs).
//
// Source: IBM VGA/MCGA ROM 8x16 font, file VGA8.F16 from the public-domain
// VGA text-mode font collection by VileR:
//   https://raw.githubusercontent.com/viler-int10h/vga-text-mode-fonts/master/FONTS/PC-IBM/VGA8.F16
//   sha256 a8bad6fd78475a6bc2a05438c19207a9bb8c0f4f4099f60384e158cdc3eba580
//   Collection notes: FONTS.TXT lists VGA8.F16 as "IBM VGA/MCGA, 8x16".
// Licence: IBM PC/VGA BIOS ROM font, public domain.
//
// Storage is one byte per scanline, MSB = leftmost pixel. Element 0 is the
// space (ASCII 32); element 94 is '~' (ASCII 126).

pub const GLYPH_COUNT: usize = 95;

pub const GLYPHS = [95][16]u8{
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x18, 0x3C, 0x3C, 0x3C, 0x18, 0x18, 0x18, 0x00, 0x18, 0x18, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x66, 0x66, 0x66, 0x24, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x6C, 0x6C, 0xFE, 0x6C, 0x6C, 0x6C, 0xFE, 0x6C, 0x6C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x18, 0x18, 0x7C, 0xC6, 0xC2, 0xC0, 0x7C, 0x06, 0x06, 0x86, 0xC6, 0x7C, 0x18, 0x18, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0xC2, 0xC6, 0x0C, 0x18, 0x30, 0x60, 0xC6, 0x86, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x38, 0x6C, 0x6C, 0x38, 0x76, 0xDC, 0xCC, 0xCC, 0xCC, 0x76, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x30, 0x30, 0x30, 0x60, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x0C, 0x18, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30, 0x18, 0x0C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x30, 0x18, 0x0C, 0x0C, 0x0C, 0x0C, 0x0C, 0x0C, 0x18, 0x30, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x66, 0x3C, 0xFF, 0x3C, 0x66, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x18, 0x18, 0x7E, 0x18, 0x18, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x18, 0x18, 0x18, 0x30, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFE, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x18, 0x18, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x02, 0x06, 0x0C, 0x18, 0x30, 0x60, 0xC0, 0x80, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x38, 0x6C, 0xC6, 0xC6, 0xD6, 0xD6, 0xC6, 0xC6, 0x6C, 0x38, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x18, 0x38, 0x78, 0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0x7E, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x7C, 0xC6, 0x06, 0x0C, 0x18, 0x30, 0x60, 0xC0, 0xC6, 0xFE, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x7C, 0xC6, 0x06, 0x06, 0x3C, 0x06, 0x06, 0x06, 0xC6, 0x7C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x0C, 0x1C, 0x3C, 0x6C, 0xCC, 0xFE, 0x0C, 0x0C, 0x0C, 0x1E, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xFE, 0xC0, 0xC0, 0xC0, 0xFC, 0x06, 0x06, 0x06, 0xC6, 0x7C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x38, 0x60, 0xC0, 0xC0, 0xFC, 0xC6, 0xC6, 0xC6, 0xC6, 0x7C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xFE, 0xC6, 0x06, 0x06, 0x0C, 0x18, 0x30, 0x30, 0x30, 0x30, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x7C, 0xC6, 0xC6, 0xC6, 0x7C, 0xC6, 0xC6, 0xC6, 0xC6, 0x7C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x7C, 0xC6, 0xC6, 0xC6, 0x7E, 0x06, 0x06, 0x06, 0x0C, 0x78, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x18, 0x18, 0x00, 0x00, 0x00, 0x18, 0x18, 0x00, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x18, 0x18, 0x00, 0x00, 0x00, 0x18, 0x18, 0x30, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x06, 0x0C, 0x18, 0x30, 0x60, 0x30, 0x18, 0x0C, 0x06, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x7E, 0x00, 0x00, 0x7E, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x60, 0x30, 0x18, 0x0C, 0x06, 0x0C, 0x18, 0x30, 0x60, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x7C, 0xC6, 0xC6, 0x0C, 0x18, 0x18, 0x18, 0x00, 0x18, 0x18, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x7C, 0xC6, 0xC6, 0xDE, 0xDE, 0xDE, 0xDC, 0xC0, 0x7C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x10, 0x38, 0x6C, 0xC6, 0xC6, 0xFE, 0xC6, 0xC6, 0xC6, 0xC6, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xFC, 0x66, 0x66, 0x66, 0x7C, 0x66, 0x66, 0x66, 0x66, 0xFC, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x3C, 0x66, 0xC2, 0xC0, 0xC0, 0xC0, 0xC0, 0xC2, 0x66, 0x3C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xF8, 0x6C, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x6C, 0xF8, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xFE, 0x66, 0x62, 0x68, 0x78, 0x68, 0x60, 0x62, 0x66, 0xFE, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xFE, 0x66, 0x62, 0x68, 0x78, 0x68, 0x60, 0x60, 0x60, 0xF0, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x3C, 0x66, 0xC2, 0xC0, 0xC0, 0xDE, 0xC6, 0xC6, 0x66, 0x3A, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xC6, 0xC6, 0xC6, 0xC6, 0xFE, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x3C, 0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0x3C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x1E, 0x0C, 0x0C, 0x0C, 0x0C, 0x0C, 0xCC, 0xCC, 0xCC, 0x78, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xE6, 0x66, 0x66, 0x6C, 0x78, 0x78, 0x6C, 0x66, 0x66, 0xE6, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xF0, 0x60, 0x60, 0x60, 0x60, 0x60, 0x60, 0x62, 0x66, 0xFE, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xC6, 0xEE, 0xFE, 0xFE, 0xD6, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xC6, 0xE6, 0xF6, 0xFE, 0xDE, 0xCE, 0xC6, 0xC6, 0xC6, 0xC6, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x7C, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0x7C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xFC, 0x66, 0x66, 0x66, 0x7C, 0x60, 0x60, 0x60, 0x60, 0xF0, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x7C, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0xD6, 0xDE, 0x7C, 0x0C, 0x0E, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xFC, 0x66, 0x66, 0x66, 0x7C, 0x6C, 0x66, 0x66, 0x66, 0xE6, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x7C, 0xC6, 0xC6, 0x60, 0x38, 0x0C, 0x06, 0xC6, 0xC6, 0x7C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x7E, 0x7E, 0x5A, 0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0x3C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0x7C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0x6C, 0x38, 0x10, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xC6, 0xC6, 0xC6, 0xC6, 0xD6, 0xD6, 0xD6, 0xFE, 0xEE, 0x6C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xC6, 0xC6, 0x6C, 0x7C, 0x38, 0x38, 0x7C, 0x6C, 0xC6, 0xC6, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x66, 0x66, 0x66, 0x66, 0x3C, 0x18, 0x18, 0x18, 0x18, 0x3C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xFE, 0xC6, 0x86, 0x0C, 0x18, 0x30, 0x60, 0xC2, 0xC6, 0xFE, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x3C, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30, 0x3C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x80, 0xC0, 0xE0, 0x70, 0x38, 0x1C, 0x0E, 0x06, 0x02, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x3C, 0x0C, 0x0C, 0x0C, 0x0C, 0x0C, 0x0C, 0x0C, 0x0C, 0x3C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x10, 0x38, 0x6C, 0xC6, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0x00, 0x00 },
    [16]u8{ 0x30, 0x30, 0x18, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x78, 0x0C, 0x7C, 0xCC, 0xCC, 0xCC, 0x76, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0xE0, 0x60, 0x60, 0x78, 0x6C, 0x66, 0x66, 0x66, 0x66, 0x7C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x7C, 0xC6, 0xC0, 0xC0, 0xC0, 0xC6, 0x7C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x1C, 0x0C, 0x0C, 0x3C, 0x6C, 0xCC, 0xCC, 0xCC, 0xCC, 0x76, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x7C, 0xC6, 0xFE, 0xC0, 0xC0, 0xC6, 0x7C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x38, 0x6C, 0x64, 0x60, 0xF0, 0x60, 0x60, 0x60, 0x60, 0xF0, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x76, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0x7C, 0x0C, 0xCC, 0x78, 0x00 },
    [16]u8{ 0x00, 0x00, 0xE0, 0x60, 0x60, 0x6C, 0x76, 0x66, 0x66, 0x66, 0x66, 0xE6, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x18, 0x18, 0x00, 0x38, 0x18, 0x18, 0x18, 0x18, 0x18, 0x3C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x06, 0x06, 0x00, 0x0E, 0x06, 0x06, 0x06, 0x06, 0x06, 0x06, 0x66, 0x66, 0x3C, 0x00 },
    [16]u8{ 0x00, 0x00, 0xE0, 0x60, 0x60, 0x66, 0x6C, 0x78, 0x78, 0x6C, 0x66, 0xE6, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x38, 0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0x3C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0xEC, 0xFE, 0xD6, 0xD6, 0xD6, 0xD6, 0xC6, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0xDC, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x7C, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0x7C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0xDC, 0x66, 0x66, 0x66, 0x66, 0x66, 0x7C, 0x60, 0x60, 0xF0, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x76, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0x7C, 0x0C, 0x0C, 0x1E, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0xDC, 0x76, 0x66, 0x60, 0x60, 0x60, 0xF0, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x7C, 0xC6, 0x60, 0x38, 0x0C, 0xC6, 0x7C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x10, 0x30, 0x30, 0xFC, 0x30, 0x30, 0x30, 0x30, 0x36, 0x1C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0x76, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0x66, 0x66, 0x66, 0x66, 0x66, 0x3C, 0x18, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0xC6, 0xC6, 0xD6, 0xD6, 0xD6, 0xFE, 0x6C, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0xC6, 0x6C, 0x38, 0x38, 0x38, 0x6C, 0xC6, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0xC6, 0x7E, 0x06, 0x0C, 0xF8, 0x00 },
    [16]u8{ 0x00, 0x00, 0x00, 0x00, 0x00, 0xFE, 0xCC, 0x18, 0x30, 0x60, 0xC6, 0xFE, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x0E, 0x18, 0x18, 0x18, 0x70, 0x18, 0x18, 0x18, 0x18, 0x0E, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x18, 0x18, 0x18, 0x18, 0x00, 0x18, 0x18, 0x18, 0x18, 0x18, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x70, 0x18, 0x18, 0x18, 0x0E, 0x18, 0x18, 0x18, 0x18, 0x70, 0x00, 0x00, 0x00, 0x00 },
    [16]u8{ 0x00, 0x00, 0x76, 0xDC, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 },
};

pub fn drawText8x16(dst: []u8, w: i32, h: i32, stride: usize, x: i32, y: i32,
    text: []const u8, scale: i32, rgb: u32, alpha: u8) void {
    if (scale <= 0 or w <= 0 or h <= 0) return;
    if (@intCast(i64, stride) < @intCast(i64, w) * 4) return;
    const need: i64 = @intCast(i64, stride) * @intCast(i64, h);
    if (need < 0) return;
    if (@intCast(i64, dst.len) < need) return;

    const cr: u8 = @intCast(u8, rgb & 255);
    const cg: u8 = @intCast(u8, (rgb >> 8) & 255);
    const cb: u8 = @intCast(u8, (rgb >> 16) & 255);
    const al: i64 = @intCast(i64, alpha);
    const inv: i64 = 255 - al;

    var ci: usize = 0;
    while (ci < text.len) : (ci += 1) {
        var code: u8 = text[ci];
        if (code < 32 or code > 126) code = 32;
        const gi: usize = @intCast(usize, code - 32);
        var gy: i32 = 0;
        while (gy < 16) : (gy += 1) {
            const bits: u8 = GLYPHS[gi][@intCast(usize, gy)];
            if (bits == 0) continue;
            var mask: u8 = 0x80;
            var gx: i32 = 0;
            while (gx < 8) : (gx += 1) {
                if ((bits & mask) != 0) {
                    var sy: i32 = 0;
                    while (sy < scale) : (sy += 1) {
                        var sx: i32 = 0;
                        while (sx < scale) : (sx += 1) {
                            const px: i64 = @intCast(i64, x)
                                + @intCast(i64, ci) * 8 * @intCast(i64, scale)
                                + @intCast(i64, gx) * @intCast(i64, scale)
                                + @intCast(i64, sx);
                            const py: i64 = @intCast(i64, y)
                                + @intCast(i64, gy) * @intCast(i64, scale)
                                + @intCast(i64, sy);
                            if (px < 0 or px >= @intCast(i64, w)) continue;
                            if (py < 0 or py >= @intCast(i64, h)) continue;
                            const off: usize = @intCast(usize, py * @intCast(i64, stride) + px * 4);
                            const dr: i64 = @intCast(i64, dst[off]);
                            const dg: i64 = @intCast(i64, dst[off + 1]);
                            const db: i64 = @intCast(i64, dst[off + 2]);
                            const da: i64 = @intCast(i64, dst[off + 3]);
                            const tmp_da: i64 = (da * inv) / 255;
                            const out_a: i64 = al + tmp_da;
                            if (out_a == 0) {
                                dst[off] = 0;
                                dst[off + 1] = 0;
                                dst[off + 2] = 0;
                                dst[off + 3] = 0;
                            } else {
                                dst[off] = @intCast(u8, (@intCast(i64, cr) * al + (dr * tmp_da) / 255) / out_a);
                                dst[off + 1] = @intCast(u8, (@intCast(i64, cg) * al + (dg * tmp_da) / 255) / out_a);
                                dst[off + 2] = @intCast(u8, (@intCast(i64, cb) * al + (db * tmp_da) / 255) / out_a);
                                dst[off + 3] = @intCast(u8, out_a);
                            }
                        }
                    }
                }
                mask = mask >> 1;
            }
        }
    }
}

// --- magic sniffing ---

fn hasAt(src: []const u8, off: usize, pat: []const u8) bool {
    if (off + pat.len > src.len) return false;
    var i: usize = 0;
    while (i < pat.len) : (i += 1) {
        if (src[off + i] != pat[i]) return false;
    }
    return true;
}

fn isTgaHeader(src: []const u8) bool {
    if (src.len < 18) return false;
    const cmap = src[1];
    if (cmap != 0 and cmap != 1) return false;
    const typ = src[2];
    if (!(typ == 1 or typ == 2 or typ == 3 or typ == 9 or typ == 10 or typ == 11)) return false;
    const depth = src[16];
    if (!(depth == 8 or depth == 15 or depth == 16 or depth == 24 or depth == 32)) return false;
    return true;
}

pub fn sniff(src: []const u8) SniffFormat {
    if (src.len >= 8 and src[0] == 0x89 and src[1] == 'P' and src[2] == 'N'
        and src[3] == 'G' and src[4] == 0x0D and src[5] == 0x0A
        and src[6] == 0x1A and src[7] == 0x0A) {
        return SniffFormat.png;
    }
    if (src.len >= 3 and src[0] == 0xFF and src[1] == 0xD8 and src[2] == 0xFF) {
        return SniffFormat.jpeg;
    }
    if (src.len >= 6 and (hasAt(src, 0, "GIF87a") or hasAt(src, 0, "GIF89a"))) {
        return SniffFormat.gif;
    }
    if (src.len >= 2 and src[0] == 'B' and src[1] == 'M') return SniffFormat.bmp;
    if (src.len >= 2 and src[0] == 'P' and (src[1] == '5' or src[1] == '6')) {
        return SniffFormat.pnm;
    }
    if (src.len >= 12 and hasAt(src, 0, "RIFF") and hasAt(src, 8, "WEBP")) {
        return SniffFormat.unsupported;
    }
    if (src.len >= 12 and hasAt(src, 4, "ftyp")) {
        if (hasAt(src, 8, "avif") or hasAt(src, 8, "avis")
            or hasAt(src, 8, "heic") or hasAt(src, 8, "heix")
            or hasAt(src, 8, "hevc") or hasAt(src, 8, "mif1")) {
            return SniffFormat.unsupported;
        }
    }
    if (src.len >= 2 and src[0] == 0xFF and src[1] == 0x0A) {
        return SniffFormat.unsupported;
    }
    if (src.len >= 8 and hasAt(src, 4, "JXL ")) return SniffFormat.unsupported;
    if (src.len >= 12 and hasAt(src, 8, "JXL ")) return SniffFormat.unsupported;
    if (isTgaHeader(src)) return SniffFormat.tga;
    return SniffFormat.unknown;
}
