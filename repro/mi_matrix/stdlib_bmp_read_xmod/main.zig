// stdlib_bmp_read_xmod — STDLIB std_bmp (M3 spec §7.9) reader GREEN fixture.
//
// Contract: `read(src, arena, max_pixels)` decodes uncompressed BI_RGB BMPs at
// 1/4/8/24/32 bpp, bottom-up (positive height) and top-down (negative height),
// with 4-byte odd-row padding, into canonical top-down tightly packed RGBA8.
// 32-bit input is BGRX: the fourth byte is ignored and alpha is forced to 255.
// Indexed 1/4/8-bit input is palette validated: the palette must fit before the
// pixel offset and every decoded index must be < the palette entry count, else
// BadHeader. RLE4/RLE8, BI_BITFIELDS, compressed, and out-of-profile bit depths
// (16bpp BI_RGB) are Unsupported. w/h <= 0 and malformed sizes are BadHeader;
// w*h > max_pixels is TooLarge before any pixel allocation.
//
// The BMPs below are generated in-fixture (headers, palettes, and pixel rows);
// small images are fully dumped as hex bytes, and the 4,000,000 / 4,000,001 cap
// boundary is condensed. GREEN (contract): deterministic byte-exact stdout with
// RUNRC=0, ending in `bmp read ok`.
const std = @import("std");
const bmp = @import("std_bmp.zig");
const image = @import("std_image.zig");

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

fn errName(e: bmp.BmpReadError) []const u8 {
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

fn readOk(label: []const u8, src: []const u8, ar: *std.arena.Arena) image.Image {
    return bmp.read(src, ar, image.max_pixels) catch @panic(label);
}

fn reportErr(label: []const u8, e: bmp.BmpReadError, want: bmp.BmpReadError) void {
    ck(e == want, label);
    std.io.write(label);
    std.io.write(" ");
    std.io.write(errName(e));
    std.io.write("\n");
}

fn expectErr(label: []const u8, src: []const u8, ar: *std.arena.Arena,
    want: bmp.BmpReadError) void {
    const im = bmp.read(src, ar, image.max_pixels) catch |e| return reportErr(label, e, want);
    _ = im;
    ck(false, label);
}

fn expectErrCap(label: []const u8, src: []const u8, ar: *std.arena.Arena,
    cap: i32, want: bmp.BmpReadError) void {
    const im = bmp.read(src, ar, cap) catch |e| return reportErr(label, e, want);
    _ = im;
    ck(false, label);
}

fn putU16(b: []u8, off: usize, v: u16) void {
    b[off] = @intCast(u8, v & 255);
    b[off + 1] = @intCast(u8, (v >> 8) & 255);
}

fn putU32(b: []u8, off: usize, v: u32) void {
    b[off] = @intCast(u8, v & 255);
    b[off + 1] = @intCast(u8, (v >> 8) & 255);
    b[off + 2] = @intCast(u8, (v >> 16) & 255);
    b[off + 3] = @intCast(u8, (v >> 24) & 255);
}

fn putI32(b: []u8, off: usize, v: i32) void {
    putU32(b, off, @bitCast(u32, v));
}

fn makeHeader(b: []u8, w: i32, h: i32, bpp: u16, comp: u32,
    offbits: u32, clr_used: u32, file_size: u32) void {
    b[0] = 'B';
    b[1] = 'M';
    putU32(b, 2, file_size);
    putU16(b, 6, 0);
    putU16(b, 8, 0);
    putU32(b, 10, offbits);
    putU32(b, 14, 40);
    putI32(b, 18, w);
    putI32(b, 22, h);
    putU16(b, 26, 1);
    putU16(b, 28, bpp);
    putU32(b, 30, comp);
    putU32(b, 34, 0);
    putU32(b, 38, 0);
    putU32(b, 42, 0);
    putU32(b, 46, clr_used);
    putU32(b, 50, 0);
}

// Fill palette entries with B=G=R=index and reserved 0 (BGRA on disk).
fn fillPal(b: []u8, start: usize, n: usize) void {
    var i: usize = 0;
    while (i < n) : (i += 1) {
        b[start + i * 4] = @intCast(u8, i);
        b[start + i * 4 + 1] = @intCast(u8, i);
        b[start + i * 4 + 2] = @intCast(u8, i);
        b[start + i * 4 + 3] = 0;
    }
}

var g_cap: [16000000]u8 = undefined;
var g_big: [500100]u8 = undefined;

pub fn main() void {
    var backing: [8192]u8 = undefined;
    var ar = std.arena.init(backing[0..]);
    var buf: [4096]u8 = undefined;

    // --- 1bpp bottom-up 3x2, black/white palette, odd row padding ---
    makeHeader(buf[0..], 3, 2, 1, 0, 62, 0, 70);
    buf[54] = 0;
    buf[55] = 0;
    buf[56] = 0;
    buf[57] = 0;
    buf[58] = 255;
    buf[59] = 255;
    buf[60] = 255;
    buf[61] = 0;
    buf[62] = 0x00;
    buf[63] = 0x00;
    buf[64] = 0x00;
    buf[65] = 0x00;
    buf[66] = 0xA0;
    buf[67] = 0x00;
    buf[68] = 0x00;
    buf[69] = 0x00;
    const im1 = readOk("1bpp", buf[0..70], &ar);
    dump("img 1bpp bottom-up", im1);

    // --- 4bpp bottom-up 3x2, 16-entry palette, odd row padding ---
    makeHeader(buf[0..], 3, 2, 4, 0, 118, 0, 126);
    fillPal(buf[0..], 54, 16);
    buf[118] = 0x45;
    buf[119] = 0x60;
    buf[120] = 0x00;
    buf[121] = 0x00;
    buf[122] = 0x12;
    buf[123] = 0x30;
    buf[124] = 0x00;
    buf[125] = 0x00;
    const im4 = readOk("4bpp", buf[0..126], &ar);
    dump("img 4bpp bottom-up", im4);

    // --- 8bpp top-down 3x2 (negative height), 256-entry palette ---
    makeHeader(buf[0..], 3, -2, 8, 0, 1078, 0, 1086);
    fillPal(buf[0..], 54, 256);
    buf[1078] = 1;
    buf[1079] = 2;
    buf[1080] = 3;
    buf[1081] = 0x00;
    buf[1082] = 4;
    buf[1083] = 5;
    buf[1084] = 6;
    buf[1085] = 0x00;
    const im8 = readOk("8bpp", buf[0..1086], &ar);
    dump("img 8bpp top-down", im8);

    // --- 24bpp bottom-up 3x2, BGR order, 3-byte odd row padding ---
    makeHeader(buf[0..], 3, 2, 24, 0, 54, 0, 78);
    buf[54] = 12;
    buf[55] = 11;
    buf[56] = 10;
    buf[57] = 15;
    buf[58] = 14;
    buf[59] = 13;
    buf[60] = 18;
    buf[61] = 17;
    buf[62] = 16;
    buf[63] = 0;
    buf[64] = 0;
    buf[65] = 0;
    buf[66] = 3;
    buf[67] = 2;
    buf[68] = 1;
    buf[69] = 6;
    buf[70] = 5;
    buf[71] = 4;
    buf[72] = 9;
    buf[73] = 8;
    buf[74] = 7;
    buf[75] = 0;
    buf[76] = 0;
    buf[77] = 0;
    const im24 = readOk("24bpp", buf[0..78], &ar);
    dump("img 24bpp bottom-up", im24);

    // --- 32bpp top-down 2x2, BGRX: X ignored, alpha forced to 255 ---
    makeHeader(buf[0..], 2, -2, 32, 0, 54, 0, 70);
    buf[54] = 1;
    buf[55] = 2;
    buf[56] = 3;
    buf[57] = 0x77;
    buf[58] = 4;
    buf[59] = 5;
    buf[60] = 6;
    buf[61] = 0x88;
    buf[62] = 7;
    buf[63] = 8;
    buf[64] = 9;
    buf[65] = 0x99;
    buf[66] = 10;
    buf[67] = 11;
    buf[68] = 12;
    buf[69] = 0xAA;
    const im32 = readOk("32bpp", buf[0..70], &ar);
    dump("img 32bpp top-down", im32);

    // --- palette validation: index past biClrUsed=4 rejects ---
    makeHeader(buf[0..], 2, 1, 8, 0, 70, 4, 74);
    fillPal(buf[0..], 54, 4);
    buf[70] = 0;
    buf[71] = 5;
    buf[72] = 0;
    buf[73] = 0;
    expectErr("palette oob", buf[0..74], &ar, error.BadHeader);

    // --- palette validation: 256 entries cannot fit before EOF ---
    makeHeader(buf[0..], 1, 1, 8, 0, 54, 0, 54);
    expectErr("palette short", buf[0..54], &ar, error.BadHeader);

    // --- rejects: RLE8, RLE4, BI_BITFIELDS, 16bpp BI_RGB ---
    makeHeader(buf[0..], 1, 1, 8, 1, 54, 0, 54);
    expectErr("rle8", buf[0..54], &ar, error.Unsupported);
    makeHeader(buf[0..], 1, 1, 4, 2, 54, 0, 54);
    expectErr("rle4", buf[0..54], &ar, error.Unsupported);
    makeHeader(buf[0..], 1, 1, 32, 3, 54, 0, 54);
    expectErr("bitfields", buf[0..54], &ar, error.Unsupported);
    makeHeader(buf[0..], 1, 1, 16, 0, 54, 0, 54);
    expectErr("16bpp", buf[0..54], &ar, error.Unsupported);

    // --- BadHeader: signature, dims, truncated header, bad biSize, data ---
    makeHeader(buf[0..], 1, 1, 24, 0, 54, 0, 58);
    buf[0] = 'X';
    expectErr("bad signature", buf[0..54], &ar, error.BadHeader);
    makeHeader(buf[0..], 0, 1, 24, 0, 54, 0, 58);
    expectErr("zero width", buf[0..54], &ar, error.BadHeader);
    makeHeader(buf[0..], 1, 0, 24, 0, 54, 0, 58);
    expectErr("zero height", buf[0..54], &ar, error.BadHeader);
    makeHeader(buf[0..], 1, 1, 24, 0, 54, 0, 58);
    expectErr("truncated file header", buf[0..10], &ar, error.BadHeader);
    makeHeader(buf[0..], 1, 1, 24, 0, 54, 0, 58);
    putU32(buf[0..], 14, 1000);
    expectErr("bad biSize", buf[0..54], &ar, error.BadHeader);
    makeHeader(buf[0..], 3, 2, 24, 0, 54, 0, 78);
    expectErr("truncated pixels", buf[0..54], &ar, error.BadHeader);

    // --- cap: 4,000,000x1 1bpp accepted ---
    std.arena.reset(&ar);
    makeHeader(g_big[0..], 4000000, 1, 1, 0, 62, 0, 500062);
    g_big[54] = 0;
    g_big[55] = 0;
    g_big[56] = 0;
    g_big[57] = 0;
    g_big[58] = 255;
    g_big[59] = 255;
    g_big[60] = 255;
    g_big[61] = 0;
    var z: usize = 62;
    while (z < 500062) : (z += 1) g_big[z] = 0;
    var cap_ar = std.arena.init(g_cap[0..]);
    const im_cap = readOk("cap accept", g_big[0..500062], &cap_ar);
    dumpCap("cap 4000000", im_cap);

    // --- passed cap 3: a valid 4x1 24bpp image is TooLarge below the 4M const ---
    makeHeader(buf[0..], 4, 1, 24, 0, 54, 0, 66);
    var lc: usize = 54;
    while (lc < 66) : (lc += 1) buf[lc] = 0;
    expectErrCap("low cap 3", buf[0..66], &ar, 3, error.TooLarge);

    // --- cap: 4,000,001x1 1bpp TooLarge before pixel allocation ---
    makeHeader(buf[0..], 4000001, 1, 1, 0, 62, 0, 500074);
    buf[54] = 0;
    buf[55] = 0;
    buf[56] = 0;
    buf[57] = 0;
    buf[58] = 255;
    buf[59] = 255;
    buf[60] = 255;
    buf[61] = 0;
    expectErr("cap 4000001", buf[0..62], &cap_ar, error.TooLarge);

    std.io.write("bmp read ok\n");
}
