// stdlib_image_font_blend_xmod — STDLIB std_image (M3 §7.8) blend + private
// 8x16 font GREEN fixture.
//
// Covers the operator-approved conventions:
//   * blendOver is straight-alpha source-over with opaque output:
//     out.c = (src.c*sa + dst.c*(255-sa)) / 255, out.a = 255, truncating.
//     Pixel 0 uses sa=128 so the /255 truncation is visible; pixel 1 uses
//     sa=255 (source replaces, alpha forced opaque).
//   * drawText8x16 packs rgb as R in bits 0..7, G in 8..15, B in 16..23 and
//     blends only the R,G,B bytes with `alpha` (dst alpha is preserved). The
//     glyph is the verified VGA8.F16 'I' (24 set pixels at scale 1).
//   * Top-left anchor, advance 8*scale ("II" second glyph starts at x=8).
//   * Bytes outside ASCII 32..126 draw a space (unchanged pixels).
//   * scale 1 and scale 2 (each set pixel becomes a scale x scale block).
//   * Fractional anchor is deliberately not exercised here (app-side policy).
//
// GREEN: deterministic byte-exact stdout (RUNRC=0); ends with `font ok`.
const std = @import("std");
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
    // --- exact Porter-Duff /255 case (2x1 RGBA8) ---
    var dbuf = [_]u8{
        100, 50, 200, 111,
        1,   2,  3,   4,
    };
    var sbuf = [_]u8{
        200, 250, 10, 128,
        7,   8,   9,  255,
    };
    image.blendOver(dbuf[0..], sbuf[0..], 2, 1);
    ck(dbuf[0] == 150 and dbuf[1] == 150 and dbuf[2] == 104 and dbuf[3] == 255, "blend p0");
    ck(dbuf[4] == 7 and dbuf[5] == 8 and dbuf[6] == 9 and dbuf[7] == 255, "blend p1");
    std.io.write("blend 2x1 ");
    var bi: usize = 0;
    while (bi < 8) : (bi += 1) {
        writeHex2(dbuf[bi]);
    }
    std.io.write("\n");

    // --- scale 1: 8x16 canvas, opaque glyph, dst alpha preserved (200) ---
    var t1_buf: [512]u8 = undefined;
    var t1 = image.Image{ .w = 8, .h = 16, .stride = 32, .pixels = t1_buf[0..], .fmt = image.RGBA8 };
    fill(t1, 10, 20, 30, 200);
    var one: []const u8 = "I";
    image.drawText8x16(t1.pixels, t1.w, t1.h, t1.stride, 0, 0, one, 1, 0x00332211, 255);
    const c1 = countColor(t1, 0x11, 0x22, 0x33, 200);
    ck(c1 == 24, "s1 count 24");
    ckPixel(t1, 2, 2, 0x11, 0x22, 0x33, 200, "s1 (2,2)");
    ckPixel(t1, 3, 3, 0x11, 0x22, 0x33, 200, "s1 (3,3)");
    ckPixel(t1, 2, 3, 10, 20, 30, 200, "s1 (2,3) bg");
    std.io.write("text s1 count=");
    std.io.printInt(c1);
    std.io.write(" (2,2)=");
    writePixHex(t1, 2, 2);
    std.io.write(" (3,3)=");
    writePixHex(t1, 3, 3);
    std.io.write(" (2,3)=");
    writePixHex(t1, 2, 3);
    std.io.write("\n");

    // --- scale 2: 16x32 canvas, alpha=128, R,G,B only blend (A stays 200) ---
    var t2_buf: [2048]u8 = undefined;
    var t2 = image.Image{ .w = 16, .h = 32, .stride = 64, .pixels = t2_buf[0..], .fmt = image.RGBA8 };
    fill(t2, 10, 20, 30, 200);
    image.drawText8x16(t2.pixels, t2.w, t2.h, t2.stride, 0, 0, one, 2, 0x0000FF00, 128);
    const c2 = countColor(t2, 4, 137, 14, 200);
    ck(c2 == 96, "s2 count 96");
    ckPixel(t2, 4, 4, 4, 137, 14, 200, "s2 (4,4)");
    ckPixel(t2, 5, 5, 4, 137, 14, 200, "s2 (5,5)");
    ckPixel(t2, 2, 2, 10, 20, 30, 200, "s2 (2,2) bg");
    std.io.write("text s2 count=");
    std.io.printInt(c2);
    std.io.write(" (4,4)=");
    writePixHex(t2, 4, 4);
    std.io.write(" (5,5)=");
    writePixHex(t2, 5, 5);
    std.io.write(" (2,2)=");
    writePixHex(t2, 2, 2);
    std.io.write("\n");

    // --- advance 8*scale: "II" on a 17x16 canvas ---
    var t3_buf: [1088]u8 = undefined;
    var t3 = image.Image{ .w = 17, .h = 16, .stride = 68, .pixels = t3_buf[0..], .fmt = image.RGBA8 };
    fill(t3, 10, 20, 30, 200);
    var two: []const u8 = "II";
    image.drawText8x16(t3.pixels, t3.w, t3.h, t3.stride, 0, 0, two, 1, 0x00332211, 255);
    const c3 = countColor(t3, 0x11, 0x22, 0x33, 200);
    ck(c3 == 48, "adv count 48");
    ckPixel(t3, 10, 2, 0x11, 0x22, 0x33, 200, "adv (10,2)");
    ckPixel(t3, 8, 2, 10, 20, 30, 200, "adv (8,2) bg");
    std.io.write("text adv count=");
    std.io.printInt(c3);
    std.io.write(" (10,2)=");
    writePixHex(t3, 10, 2);
    std.io.write(" (8,2)=");
    writePixHex(t3, 8, 2);
    std.io.write("\n");

    // --- bytes outside ASCII 32..126 draw space: no pixel changes ---
    var t4_buf: [512]u8 = undefined;
    var t4 = image.Image{ .w = 8, .h = 16, .stride = 32, .pixels = t4_buf[0..], .fmt = image.RGBA8 };
    fill(t4, 10, 20, 30, 200);
    var ctl = [_]u8{ 31, 127 };
    image.drawText8x16(t4.pixels, t4.w, t4.h, t4.stride, 0, 0, ctl[0..], 1, 0x00332211, 255);
    ck(countColor(t4, 0x11, 0x22, 0x33, 200) == 0, "nonprint no ink");
    ck(countColor(t4, 10, 20, 30, 200) == 128, "nonprint unchanged");
    std.io.write("text nonprint unchanged\n");

    std.io.write("font ok\n");
}
