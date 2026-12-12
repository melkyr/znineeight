// stdlib_tga_decode_xmod — STDLIB std_tga (M3 spec §6, §7.7) decoder GREEN fixture.
//
// Contract: `decode(src, arena, max_pixels)` decodes TGA image types 1/2/3 and
// RLE types 9/10/11 at 8/16/24/32-bit into canonical top-down tightly packed
// RGBA8 (stride = w*4). Colour-mapped input (8-bit indices) uses 24- or 32-bit
// BGR/BGRA palettes; true-colour input is BGR (24), BGRA (32), or 1-bit-alpha
// 5551 (16); grayscale is 8-bit gray or 16-bit gray+alpha. The image-descriptor
// origin bits are honoured both vertically (bottom-up / top-down) and
// horizontally (right-to-left). A trailing TGA 2.0 footer is ignored.
//
// Every TGA below is generated in-fixture (18-byte header, optional image ID,
// optional colour map, encoded pixel stream). Small images are compared byte
// for byte against an explicit RGBA8 source and dumped as `name WxH rrggbbaa...`;
// the 4,000,000 / 4,000,001 cap boundary is condensed. RLE packets deliberately
// cross scanlines: an all-equal stream becomes one run packet longer than a row,
// and an alternating stream becomes one raw packet longer than a row.
//
// GREEN (contract): deterministic byte-exact stdout with RUNRC=0, ending in
// `tga decode ok`.
const std = @import("std");
const tga = @import("std_tga.zig");
const image = @import("std_image.zig");

const MAX_PIXELS: i32 = 4000000;

var g_tga: [4096]u8 = undefined;
var g_flat: [4096]u8 = undefined;
var g_big_src: [12000018]u8 = undefined;
var g_big_out: [16000000]u8 = undefined;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn writeHex2(v: u8) void {
    const digits: []const u8 = "0123456789abcdef";
    var b: [2]u8 = undefined;
    b[0] = digits[@intCast(usize, v >> 4)];
    b[1] = digits[@intCast(usize, v & 15)];
    std.io.write(b[0..]);
}

fn writeUnsigned(v: u64) void {
    if (v == 0) {
        std.io.writeByte('0');
        return;
    }
    var buf: [20]u8 = undefined;
    var n: usize = 0;
    var x = v;
    while (x > 0) {
        buf[n] = '0' + @intCast(u8, x % 10);
        n += 1;
        x = x / 10;
    }
    while (n > 0) {
        n -= 1;
        std.io.writeByte(buf[n]);
    }
}

fn errorName(e: tga.TgaError) []const u8 {
    if (e == error.BadHeader) {
        var v: []const u8 = "BadHeader";
        return v;
    }
    if (e == error.Unsupported) {
        var v: []const u8 = "Unsupported";
        return v;
    }
    if (e == error.TooLarge) {
        var v: []const u8 = "TooLarge";
        return v;
    }
    var v: []const u8 = "OutOfMemory";
    return v;
}

fn dump(label: []const u8, im: image.Image) void {
    std.io.write(label);
    std.io.write(" ");
    std.io.printInt(im.w);
    std.io.write("x");
    std.io.printInt(im.h);
    std.io.write(" ");
    var i: usize = 0;
    while (i < im.pixels.len) : (i += 1) writeHex2(im.pixels[i]);
    std.io.write("\n");
}

fn dumpCap(label: []const u8, im: image.Image) void {
    std.io.write(label);
    std.io.write(" w ");
    writeUnsigned(@intCast(u64, im.w));
    std.io.write(" h ");
    writeUnsigned(@intCast(u64, im.h));
    std.io.write(" stride ");
    writeUnsigned(@intCast(u64, im.stride));
    std.io.write(" p0 ");
    writeHex2(im.pixels[0]);
    writeHex2(im.pixels[1]);
    writeHex2(im.pixels[2]);
    writeHex2(im.pixels[3]);
    const last: usize = @intCast(usize,
        (@intCast(i64, im.h) - 1) * @intCast(i64, im.stride)
            + (@intCast(i64, im.w) - 1) * 4);
    std.io.write(" pend ");
    writeHex2(im.pixels[last]);
    writeHex2(im.pixels[last + 1]);
    writeHex2(im.pixels[last + 2]);
    writeHex2(im.pixels[last + 3]);
    std.io.write("\n");
}

fn expectError(label: []const u8, src: []const u8, ar: *std.arena.Arena,
    want: tga.TgaError) void {
    const im = tga.decode(src, ar, MAX_PIXELS) catch |e| {
        ck(e == want, label);
        std.io.write(label);
        std.io.write(" ");
        std.io.write(errorName(e));
        std.io.write("\n");
        return;
    };
    _ = im;
    ck(false, label);
}

fn expectErrorCap(label: []const u8, src: []const u8, ar: *std.arena.Arena,
    cap: i32, want: tga.TgaError) void {
    const im = tga.decode(src, ar, cap) catch |e| {
        ck(e == want, label);
        std.io.write(label);
        std.io.write(" ");
        std.io.write(errorName(e));
        std.io.write("\n");
        return;
    };
    _ = im;
    ck(false, label);
}

fn ckImage(label: []const u8, im: image.Image, rgba: []const u8, w: i32,
    h: i32) void {
    ck(im.w == w and im.h == h, label);
    ck(im.stride == @intCast(usize, w) * 4, label);
    ck(im.pixels.len == @intCast(usize, w) * @intCast(usize, h) * 4, label);
    ck(im.pixels.len == rgba.len, label);
    var i: usize = 0;
    while (i < rgba.len) : (i += 1) ck(im.pixels[i] == rgba[i], label);
}

// --- in-fixture TGA writer ---------------------------------------------------

fn putU16LE(out: []u8, off: usize, v: u16) void {
    out[off] = @intCast(u8, v & 255);
    out[off + 1] = @intCast(u8, (v >> 8) & 255);
}

fn tgaHeader(out: []u8, itype: u8, cmap_type: u8, cmap_first: u16,
    cmap_len: u16, cmap_bits: u8, id_len: u8, w: u16, h: u16, depth: u8,
    desc: u8) usize {
    out[0] = id_len;
    out[1] = cmap_type;
    out[2] = itype;
    putU16LE(out, 3, cmap_first);
    putU16LE(out, 5, cmap_len);
    out[7] = cmap_bits;
    putU16LE(out, 8, 0);
    putU16LE(out, 10, 0);
    putU16LE(out, 12, w);
    putU16LE(out, 14, h);
    out[16] = depth;
    out[17] = desc;
    return 18;
}

fn encColor(out: []u8, pos: usize, base: u8, depth: u8, r: u8, g: u8,
    b: u8, a: u8) usize {
    if (base == 2) {
        if (depth == 24) {
            out[pos] = b;
            out[pos + 1] = g;
            out[pos + 2] = r;
            return pos + 3;
        }
        if (depth == 32) {
            out[pos] = b;
            out[pos + 1] = g;
            out[pos + 2] = r;
            out[pos + 3] = a;
            return pos + 4;
        }
        var v: u16 = (@intCast(u16, r >> 3) << 10)
            | (@intCast(u16, g >> 3) << 5)
            | @intCast(u16, b >> 3);
        if (a >= 128) v |= 0x8000;
        putU16LE(out, pos, v);
        return pos + 2;
    }
    if (depth == 8) {
        out[pos] = r;
        return pos + 1;
    }
    out[pos] = r;
    out[pos + 1] = a;
    return pos + 2;
}

fn encodeFlat(out: []u8, pos0: usize, rgba: []const u8, w: usize, h: usize,
    top: bool, right: bool, base: u8, depth: u8) usize {
    var pos = pos0;
    var fy: usize = 0;
    while (fy < h) : (fy += 1) {
        const ly: usize = if (top) fy else h - 1 - fy;
        var fx: usize = 0;
        while (fx < w) : (fx += 1) {
            const lx: usize = if (right) w - 1 - fx else fx;
            const si: usize = (ly * w + lx) * 4;
            pos = encColor(out, pos, base, depth, rgba[si], rgba[si + 1],
                rgba[si + 2], rgba[si + 3]);
        }
    }
    return pos;
}

fn encodeIndexFlat(out: []u8, pos0: usize, idx: []const u8, w: usize,
    h: usize, top: bool, right: bool) usize {
    var pos = pos0;
    var fy: usize = 0;
    while (fy < h) : (fy += 1) {
        const ly: usize = if (top) fy else h - 1 - fy;
        var fx: usize = 0;
        while (fx < w) : (fx += 1) {
            const lx: usize = if (right) w - 1 - fx else fx;
            out[pos] = idx[ly * w + lx];
            pos += 1;
        }
    }
    return pos;
}

fn pixEq(flat: []const u8, a: usize, b: usize, pb: usize) bool {
    var k: usize = 0;
    while (k < pb) : (k += 1) {
        if (flat[a * pb + k] != flat[b * pb + k]) return false;
    }
    return true;
}

fn pixCopy(flat: []const u8, idx: usize, out: []u8, o: usize, pb: usize) void {
    var k: usize = 0;
    while (k < pb) : (k += 1) out[o + k] = flat[idx * pb + k];
}

fn rleEncode(out: []u8, pos0: usize, flat: []const u8, npix: usize,
    pb: usize) usize {
    var i: usize = 0;
    var o: usize = pos0;
    while (i < npix) {
        var run: usize = 1;
        while (i + run < npix and run < 128 and pixEq(flat, i, i + run, pb)) {
            run += 1;
        }
        if (run >= 2) {
            out[o] = @intCast(u8, 0x80 | (run - 1));
            o += 1;
            pixCopy(flat, i, out, o, pb);
            o += pb;
            i += run;
        } else {
            const start = i;
            var j: usize = i + 1;
            while (j < npix and (j - start) < 128) {
                if (j + 1 < npix and pixEq(flat, j, j + 1, pb)) break;
                j += 1;
            }
            const cnt: usize = j - start;
            out[o] = @intCast(u8, cnt - 1);
            o += 1;
            var k: usize = start;
            while (k < j) : (k += 1) {
                pixCopy(flat, k, out, o, pb);
                o += pb;
            }
            i = j;
        }
    }
    return o;
}

fn buildTrue(out: []u8, w: usize, h: usize, depth: u8, top: bool,
    right: bool, rgba: []const u8) usize {
    var desc: u8 = 0;
    if (top) desc |= 0x20;
    if (right) desc |= 0x10;
    const pos = tgaHeader(out, 2, 0, 0, 0, 0, 0, @intCast(u16, w),
        @intCast(u16, h), depth, desc);
    return encodeFlat(out, pos, rgba, w, h, top, right, 2, depth);
}

fn buildGray(out: []u8, w: usize, h: usize, depth: u8, top: bool,
    rgba: []const u8) usize {
    const desc: u8 = if (top) 0x20 else 0;
    const pos = tgaHeader(out, 3, 0, 0, 0, 0, 0, @intCast(u16, w),
        @intCast(u16, h), depth, desc);
    return encodeFlat(out, pos, rgba, w, h, top, false, 3, depth);
}

fn buildRleTrue(out: []u8, w: usize, h: usize, depth: u8, top: bool,
    rgba: []const u8) usize {
    const desc: u8 = if (top) 0x20 else 0;
    const pos = tgaHeader(out, 10, 0, 0, 0, 0, 0, @intCast(u16, w),
        @intCast(u16, h), depth, desc);
    const pb: usize = depth / 8;
    const flen = encodeFlat(g_flat[0..], 0, rgba, w, h, top, false, 2, depth);
    return rleEncode(out, pos, g_flat[0..flen], w * h, pb);
}

fn buildRleGray(out: []u8, w: usize, h: usize, depth: u8, top: bool,
    rgba: []const u8) usize {
    const desc: u8 = if (top) 0x20 else 0;
    const pos = tgaHeader(out, 11, 0, 0, 0, 0, 0, @intCast(u16, w),
        @intCast(u16, h), depth, desc);
    const pb: usize = depth / 8;
    const flen = encodeFlat(g_flat[0..], 0, rgba, w, h, top, false, 3, depth);
    return rleEncode(out, pos, g_flat[0..flen], w * h, pb);
}

pub fn main() void {
    var backing: [1048576]u8 = undefined;
    var ar = std.arena.init(backing[0..]);

    // --- 8-bit colour-mapped, 24-bit BGR palette, image-ID field skipped ---
    var cmap24: [12]u8 = undefined;
    const pal24 = [_]u8{
        10,  20,  30,  255,
        40,  50,  60,  255,
        70,  80,  90,  255,
        100, 110, 120, 255,
    };
    var k: usize = 0;
    while (k < 4) : (k += 1) {
        cmap24[k * 3] = pal24[k * 4 + 2];
        cmap24[k * 3 + 1] = pal24[k * 4 + 1];
        cmap24[k * 3 + 2] = pal24[k * 4];
    }
    const idx24 = [_]u8{ 0, 1, 2, 3, 1, 0 };
    var n = tgaHeader(g_tga[0..], 1, 1, 0, 4, 24, 5, 3, 2, 8, 0x20);
    g_tga[n] = 'A';
    g_tga[n + 1] = 'B';
    g_tga[n + 2] = 'C';
    g_tga[n + 3] = 'D';
    g_tga[n + 4] = 'E';
    n += 5;
    k = 0;
    while (k < cmap24.len) : (k += 1) {
        g_tga[n] = cmap24[k];
        n += 1;
    }
    n = encodeIndexFlat(g_tga[0..], n, idx24[0..], 3, 2, true, false);
    const want_cmap24 = [_]u8{
        10,  20,  30,  255, 40,  50,  60,  255, 70,  80,  90,  255,
        100, 110, 120, 255, 40,  50,  60,  255, 10,  20,  30,  255,
    };
    const im_cmap24 = tga.decode(g_tga[0..n], &ar, MAX_PIXELS) catch @panic("cmap24");
    ckImage("cmap24", im_cmap24, want_cmap24[0..], 3, 2);
    dump("cmap24", im_cmap24);
    std.arena.reset(&ar);

    // --- 8-bit colour-mapped, 32-bit BGRA palette (alpha preserved) ---
    const pal32 = [_]u8{
        1,  2,  3,  0,
        4,  5,  6,  128,
        7,  8,  9,  255,
        10, 11, 12, 255,
    };
    const idx32 = [_]u8{ 3, 2, 1, 0 };
    n = tgaHeader(g_tga[0..], 1, 1, 0, 4, 32, 0, 2, 2, 8, 0x20);
    k = 0;
    while (k < 4) : (k += 1) {
        g_tga[n] = pal32[k * 4 + 2];
        g_tga[n + 1] = pal32[k * 4 + 1];
        g_tga[n + 2] = pal32[k * 4];
        g_tga[n + 3] = pal32[k * 4 + 3];
        n += 4;
    }
    n = encodeIndexFlat(g_tga[0..], n, idx32[0..], 2, 2, true, false);
    const want_cmap32 = [_]u8{
        10, 11, 12, 255, 7, 8, 9, 255,
        4,  5,  6,  128, 1, 2, 3, 0,
    };
    const im_cmap32 = tga.decode(g_tga[0..n], &ar, MAX_PIXELS) catch @panic("cmap32");
    ckImage("cmap32", im_cmap32, want_cmap32[0..], 2, 2);
    dump("cmap32", im_cmap32);
    std.arena.reset(&ar);

    // --- type-3 grayscale, 8-bit ---
    const gray8 = [_]u8{
        0,   0,   0,   255, 64,  64,  64,  255, 128, 128, 128, 255,
        192, 192, 192, 255, 224, 224, 224, 255, 255, 255, 255, 255,
    };
    n = buildGray(g_tga[0..], 3, 2, 8, true, gray8[0..]);
    const im_gray8 = tga.decode(g_tga[0..n], &ar, MAX_PIXELS) catch @panic("gray8");
    ckImage("gray8", im_gray8, gray8[0..], 3, 2);
    dump("gray8", im_gray8);
    std.arena.reset(&ar);

    // --- type-3 grayscale, 16-bit gray+alpha ---
    const gray16 = [_]u8{
        10, 10, 10, 0,   20, 20, 20, 128,
        30, 30, 30, 255, 40, 40, 40, 7,
    };
    n = buildGray(g_tga[0..], 2, 2, 16, true, gray16[0..]);
    const im_gray16 = tga.decode(g_tga[0..n], &ar, MAX_PIXELS) catch @panic("gray16");
    ckImage("gray16", im_gray16, gray16[0..], 2, 2);
    dump("gray16", im_gray16);
    std.arena.reset(&ar);

    // --- 24-bit BGR, bottom-up origin ---
    const rgb_bu = [_]u8{
        1,  2,  3,  255, 4,  5,  6,  255, 7,  8,  9,  255,
        10, 11, 12, 255, 13, 14, 15, 255, 16, 17, 18, 255,
    };
    n = buildTrue(g_tga[0..], 3, 2, 24, false, false, rgb_bu[0..]);
    const im_bu = tga.decode(g_tga[0..n], &ar, MAX_PIXELS) catch @panic("rgb bottom-up");
    ckImage("rgb24 bottom-up", im_bu, rgb_bu[0..], 3, 2);
    dump("rgb24 bottom-up", im_bu);
    std.arena.reset(&ar);

    // --- 24-bit BGR, top-down origin (same logical pixels as above) ---
    n = buildTrue(g_tga[0..], 3, 2, 24, true, false, rgb_bu[0..]);
    const im_td = tga.decode(g_tga[0..n], &ar, MAX_PIXELS) catch @panic("rgb top-down");
    ckImage("rgb24 top-down", im_td, rgb_bu[0..], 3, 2);
    dump("rgb24 top-down", im_td);
    std.arena.reset(&ar);

    // --- 24-bit BGR, right-to-left horizontal origin ---
    const rgb_right = [_]u8{
        1, 11, 21, 255, 2, 12, 22, 255, 3, 13, 23, 255,
    };
    n = buildTrue(g_tga[0..], 3, 1, 24, true, true, rgb_right[0..]);
    const im_right = tga.decode(g_tga[0..n], &ar, MAX_PIXELS) catch @panic("right origin");
    ckImage("rgb24 right origin", im_right, rgb_right[0..], 3, 1);
    dump("rgb24 right origin", im_right);
    std.arena.reset(&ar);

    // --- 32-bit BGRA (alpha preserved) ---
    const rgba32 = [_]u8{
        1,  2,  3,  0,   4,  5,  6,  128,
        7,  8,  9,  255, 10, 11, 12, 40,
    };
    n = buildTrue(g_tga[0..], 2, 2, 32, true, false, rgba32[0..]);
    const im_rgba = tga.decode(g_tga[0..n], &ar, MAX_PIXELS) catch @panic("rgba32");
    ckImage("rgba32", im_rgba, rgba32[0..], 2, 2);
    dump("rgba32", im_rgba);
    std.arena.reset(&ar);

    // --- 16-bit 5551 with 1-bit alpha (bit replication expansion) ---
    const want_5551 = [_]u8{
        255, 0,   140, 255,
        0,   255, 0,   0,
        82,  165, 255, 255,
        8,   16,  24,  0,
    };
    n = buildTrue(g_tga[0..], 2, 2, 16, true, false, want_5551[0..]);
    const im_5551 = tga.decode(g_tga[0..n], &ar, MAX_PIXELS) catch @panic("5551");
    ckImage("rgb16 5551", im_5551, want_5551[0..], 2, 2);
    dump("rgb16 5551", im_5551);
    std.arena.reset(&ar);

    // --- RLE type 9: one run packet longer than a row crosses scanlines ---
    var cmap1: [3]u8 = undefined;
    cmap1[0] = 56;
    cmap1[1] = 34;
    cmap1[2] = 12;
    const idx_run = [_]u8{ 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 };
    n = tgaHeader(g_tga[0..], 9, 1, 0, 2, 24, 0, 2, 6, 8, 0x20);
    g_tga[n] = 0;
    g_tga[n + 1] = 0;
    g_tga[n + 2] = 0;
    n += 3;
    k = 0;
    while (k < 3) : (k += 1) {
        g_tga[n] = cmap1[k];
        n += 1;
    }
    n = rleEncode(g_tga[0..], n, idx_run[0..], 12, 1);
    const want_rle9 = [_]u8{
        12, 34, 56, 255, 12, 34, 56, 255, 12, 34, 56, 255,
        12, 34, 56, 255, 12, 34, 56, 255, 12, 34, 56, 255,
        12, 34, 56, 255, 12, 34, 56, 255, 12, 34, 56, 255,
        12, 34, 56, 255, 12, 34, 56, 255, 12, 34, 56, 255,
    };
    const im_rle9 = tga.decode(g_tga[0..n], &ar, MAX_PIXELS) catch @panic("rle9");
    ckImage("rle9 cmap run", im_rle9, want_rle9[0..], 2, 6);
    dumpCap("rle9 cmap run", im_rle9);
    std.arena.reset(&ar);

    // --- RLE type 10: one run packet longer than a row crosses scanlines ---
    const rle10 = [_]u8{
        200, 100, 50, 255, 200, 100, 50, 255, 200, 100, 50, 255,
        200, 100, 50, 255, 200, 100, 50, 255, 200, 100, 50, 255,
        200, 100, 50, 255, 200, 100, 50, 255, 200, 100, 50, 255,
        200, 100, 50, 255, 200, 100, 50, 255, 200, 100, 50, 255,
    };
    n = buildRleTrue(g_tga[0..], 3, 4, 24, true, rle10[0..]);
    const im_rle10 = tga.decode(g_tga[0..n], &ar, MAX_PIXELS) catch @panic("rle10");
    ckImage("rle10 rgb run", im_rle10, rle10[0..], 3, 4);
    dumpCap("rle10 rgb run", im_rle10);
    std.arena.reset(&ar);

    // --- RLE type 11: one raw packet longer than a row crosses scanlines ---
    var rle11: [48]u8 = undefined;
    var i: usize = 0;
    while (i < 12) : (i += 1) {
        const gval: u8 = if ((i & 1) == 0) 10 else 200;
        rle11[i * 4] = gval;
        rle11[i * 4 + 1] = gval;
        rle11[i * 4 + 2] = gval;
        rle11[i * 4 + 3] = 255;
    }
    n = buildRleGray(g_tga[0..], 3, 4, 8, true, rle11[0..]);
    const im_rle11 = tga.decode(g_tga[0..n], &ar, MAX_PIXELS) catch @panic("rle11");
    ckImage("rle11 gray raw", im_rle11, rle11[0..], 3, 4);
    dumpCap("rle11 gray raw", im_rle11);
    std.arena.reset(&ar);

    // --- TGA 2.0 footer is skipped/ignored ---
    const footer_src = [_]u8{
        5, 6, 7, 255, 8, 9, 10, 255,
        11, 12, 13, 255, 14, 15, 16, 255,
    };
    n = buildTrue(g_tga[0..], 2, 2, 24, true, false, footer_src[0..]);
    const footer = [_]u8{
        0, 0, 0, 0, 0, 0, 0, 0, 'T', 'R', 'U', 'E', 'V',
        'I', 'S', 'I', 'O', 'N', '-', 'X', 'F', 'I', 'L', 'E', '.', 0,
    };
    k = 0;
    while (k < footer.len) : (k += 1) {
        g_tga[n] = footer[k];
        n += 1;
    }
    const im_footer = tga.decode(g_tga[0..n], &ar, MAX_PIXELS) catch @panic("footer");
    ckImage("tga 2.0 footer", im_footer, footer_src[0..], 2, 2);
    dump("tga 2.0 footer", im_footer);
    std.arena.reset(&ar);

    // --- passed cap 3: a valid 4x1 (4 pixels) is TooLarge below 4M ---
    const low_rgba = [_]u8{
        1, 2, 3, 255, 4, 5, 6, 255, 7, 8, 9, 255, 10, 11, 12, 255,
    };
    n = buildTrue(g_tga[0..], 4, 1, 24, true, false, low_rgba[0..]);
    expectErrorCap("low cap 3", g_tga[0..n], &ar, 3, error.TooLarge);

    // --- 4,000,000 pixels accepted (4000x1000, 24-bit black) ---
    i = 0;
    while (i < g_big_src.len) : (i += 1) g_big_src[i] = 0;
    _ = tgaHeader(g_big_src[0..], 2, 0, 0, 0, 0, 0, 4000, 1000, 24, 0x20);
    var big_ar = std.arena.init(g_big_out[0..]);
    const im_big = tga.decode(g_big_src[0..12000018], &big_ar, MAX_PIXELS) catch @panic("cap accept");
    ck(im_big.w == 4000 and im_big.h == 1000 and im_big.stride == 16000, "cap dims");
    dumpCap("cap 4000000", im_big);

    // --- 4,000,001 pixels -> TooLarge before reading pixel data ---
    var hdr: [18]u8 = undefined;
    _ = tgaHeader(hdr[0..], 2, 0, 0, 0, 0, 0, 4001, 1000, 24, 0x20);
    expectError("cap 4000001", hdr[0..18], &ar, error.TooLarge);

    // --- error probes ---
    expectError("short header", hdr[0..17], &ar, error.BadHeader);
    _ = tgaHeader(hdr[0..], 4, 0, 0, 0, 0, 0, 1, 1, 24, 0x20);
    expectError("bad type", hdr[0..18], &ar, error.Unsupported);
    _ = tgaHeader(hdr[0..], 3, 0, 0, 0, 0, 0, 1, 1, 24, 0x20);
    expectError("bad depth", hdr[0..18], &ar, error.Unsupported);
    n = tgaHeader(g_tga[0..], 2, 0, 0, 0, 0, 0, 2, 2, 24, 0x20);
    g_tga[n] = 0;
    n += 1;
    expectError("truncated pixels", g_tga[0..n], &ar, error.BadHeader);

    std.io.write("tga decode ok\n");
}
