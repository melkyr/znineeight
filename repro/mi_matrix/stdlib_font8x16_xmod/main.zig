// stdlib_font8x16_xmod — STDLIB shared 8x16 font boundary GREEN fixture.
//
// Imports std_font8x16 directly: GLYPH_COUNT == 95, FNV-1a over the 95x16
// GLYPHS bytes == 0xc64527e1, direct drawText8x16 RGBA output, and table/draw
// parity through the std_image re-exports.
//
// GREEN (contract): deterministic byte-exact stdout (RUNRC=0), ending
// `font8x16 ok`.
const std = @import("std");
const font = @import("std_font8x16.zig");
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

fn writeHex32(v: u32) void {
    var shift: u32 = 32;
    while (shift > 0) {
        shift -= 8;
        const byte: u8 = @intCast(u8, (v >> @intCast(u32, shift)) & 255);
        writeHex2(byte);
    }
}

fn pixOff(im: image.Image, x: i32, y: i32) usize {
    const off: i64 = @intCast(i64, y) * @intCast(i64, im.stride) + @intCast(i64, x) * 4;
    return @intCast(usize, off);
}

fn fill(im: image.Image, r: u8, g: u8, b: u8, a: u8) void {
    var y: i32 = 0;
    while (y < im.h) : (y += 1) {
        var x: i32 = 0;
        while (x < im.w) : (x += 1) {
            const off = pixOff(im, x, y);
            im.pixels[off] = r;
            im.pixels[off + 1] = g;
            im.pixels[off + 2] = b;
            im.pixels[off + 3] = a;
        }
    }
}

fn ckPixel(im: image.Image, x: i32, y: i32, r: u8, g: u8, b: u8, a: u8, what: []const u8) void {
    const off = pixOff(im, x, y);
    ck(im.pixels[off] == r, what);
    ck(im.pixels[off + 1] == g, what);
    ck(im.pixels[off + 2] == b, what);
    ck(im.pixels[off + 3] == a, what);
}

fn countColor(im: image.Image, r: u8, g: u8, b: u8, a: u8) i32 {
    var n: i32 = 0;
    var y: i32 = 0;
    while (y < im.h) : (y += 1) {
        var x: i32 = 0;
        while (x < im.w) : (x += 1) {
            const off = pixOff(im, x, y);
            if (im.pixels[off] == r and im.pixels[off + 1] == g
                and im.pixels[off + 2] == b and im.pixels[off + 3] == a) {
                n += 1;
            }
        }
    }
    return n;
}

fn writePixHex(im: image.Image, x: i32, y: i32) void {
    const off = pixOff(im, x, y);
    writeHex2(im.pixels[off]);
    writeHex2(im.pixels[off + 1]);
    writeHex2(im.pixels[off + 2]);
    writeHex2(im.pixels[off + 3]);
}

pub fn main() void {
    ck(font.GLYPH_COUNT == 95, "GLYPH_COUNT");
    var h: u32 = 2166136261;
    var gi: usize = 0;
    while (gi < font.GLYPH_COUNT) : (gi += 1) {
        var gy: usize = 0;
        while (gy < 16) : (gy += 1) {
            h = (h ^ @intCast(u32, font.GLYPHS[gi][gy])) *% 16777619;
        }
    }
    ck(h == 0xc64527e1, "GLYPHS fnv1a");
    std.io.write("count 95\nfnv ");
    writeHex32(h);
    std.io.write("\n");

    var b1: [512]u8 = undefined;
    var b2: [512]u8 = undefined;
    var im1 = image.Image{ .w = 8, .h = 16, .stride = 32, .pixels = b1[0..], .fmt = image.RGBA8 };
    var im2 = image.Image{ .w = 8, .h = 16, .stride = 32, .pixels = b2[0..], .fmt = image.RGBA8 };
    fill(im1, 10, 20, 30, 200);
    fill(im2, 10, 20, 30, 200);
    var one: []const u8 = "I";
    font.drawText8x16(b1[0..], 8, 16, 32, 0, 0, one, 1, 0x00332211, 255);
    image.drawText8x16(b2[0..], 8, 16, 32, 0, 0, one, 1, 0x00332211, 255);
    const ink = countColor(im1, 0x11, 0x22, 0x33, 255);
    ck(ink == 24, "draw ink count");
    ckPixel(im1, 2, 2, 0x11, 0x22, 0x33, 255, "draw pixel (2,2)");
    ckPixel(im1, 2, 3, 10, 20, 30, 200, "draw background (2,3)");
    std.io.write("draw ");
    std.io.printInt(ink);
    std.io.write(" ");
    writePixHex(im1, 2, 2);
    std.io.write(" ");
    writePixHex(im1, 2, 3);
    std.io.write("\n");

    ck(image.GLYPH_COUNT == font.GLYPH_COUNT, "std_image GLYPH_COUNT re-export");
    gi = 0;
    while (gi < font.GLYPH_COUNT) : (gi += 1) {
        var gy2: usize = 0;
        while (gy2 < 16) : (gy2 += 1) {
            ck(image.GLYPHS[gi][gy2] == font.GLYPHS[gi][gy2], "std_image GLYPHS re-export");
        }
    }
    var bi: usize = 0;
    while (bi < 512) : (bi += 1) {
        ck(b1[bi] == b2[bi], "std_image drawText8x16 re-export");
    }
    std.io.write("image parity ok\n");
    std.io.write("font8x16 ok\n");
}
