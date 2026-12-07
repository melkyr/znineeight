// stdlib_image_resize_xmod — STDLIB std_image (M3 §6/§7.8) resize/fit/rotate/
// sniff GREEN fixture.
//
// Covers the operator-approved conventions:
//   * 4x4 -> 2x2 box: horizontal-then-vertical, per-pass integer truncation.
//     The chosen source makes the two-pass result differ from a direct 2x2
//     block average, so it pins the pass order and truncation.
//   * 2x2 -> 4x4 bilinear: half-pixel-center mapping, clamped edges, 16.16
//     fixed point with >>16 truncation.
//   * FIT letterbox: opaque-black bars, centered, odd remainder split 1 left /
//     2 right for the 2x2 -> 6x3 case.
//   * FILL crop: centered origin floor((sw-cw)/2); 5x4 -> 2x4 crops cols 1..2.
//   * STRETCH: box when both axes downscale, bilinear when either upscales.
//   * rotate90 dir 0 = clockwise, dir 1 = counter-clockwise; flipH/flipV.
//   * 4,000,000 pixels accepted / 4,000,001 -> TooLarge.
//   * sniff: PNG/JPEG/GIF/BMP/TGA/PNM hits; WebP/AVIF/HEIC/JXL -> unsupported;
//     truncated/unknown -> unknown.
//
// GREEN: deterministic byte-exact stdout (RUNRC=0); ends with `resize ok`.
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

fn writeByteHex(v: u8) void {
    writeHex2(v);
}

fn pixOff(im: image.Image, x: i32, y: i32) usize {
    const off: i64 = @intCast(i64, y) * @intCast(i64, im.stride) + @intCast(i64, x) * 4;
    return @intCast(usize, off);
}

fn setPixel(im: image.Image, x: i32, y: i32, r: u8, g: u8, b: u8, a: u8) void {
    const off = pixOff(im, x, y);
    im.pixels[off] = r;
    im.pixels[off + 1] = g;
    im.pixels[off + 2] = b;
    im.pixels[off + 3] = a;
}

fn setAll(im: image.Image, rs: []const u8, g: u8, b: u8, a: u8) void {
    var y: i32 = 0;
    var k: usize = 0;
    while (y < im.h) : (y += 1) {
        var x: i32 = 0;
        while (x < im.w) : (x += 1) {
            setPixel(im, x, y, rs[k], g, b, a);
            k += 1;
        }
    }
    ck(k == rs.len, "setAll count");
}

fn ckPixel(im: image.Image, x: i32, y: i32, r: u8, g: u8, b: u8, a: u8, what: []const u8) void {
    const off = pixOff(im, x, y);
    ck(im.pixels[off] == r, what);
    ck(im.pixels[off + 1] == g, what);
    ck(im.pixels[off + 2] == b, what);
    ck(im.pixels[off + 3] == a, what);
}

fn expectMono(im: image.Image, rs: []const u8, g: u8, b: u8, a: u8, what: []const u8) void {
    var y: i32 = 0;
    var k: usize = 0;
    while (y < im.h) : (y += 1) {
        var x: i32 = 0;
        while (x < im.w) : (x += 1) {
            ckPixel(im, x, y, rs[k], g, b, a, what);
            k += 1;
        }
    }
    ck(k == rs.len, what);
}

fn dump(name: []const u8, im: image.Image) void {
    std.io.write(name);
    std.io.write(" ");
    std.io.printInt(im.w);
    std.io.write("x");
    std.io.printInt(im.h);
    std.io.write(" ");
    var i: usize = 0;
    while (i < im.pixels.len) : (i += 1) {
        writeByteHex(im.pixels[i]);
    }
    std.io.write("\n");
}

fn fmtName(f: image.SniffFormat) []const u8 {
    if (f == image.SniffFormat.png) {
        var v: []const u8 = "png";
        return v;
    }
    if (f == image.SniffFormat.jpeg) {
        var v: []const u8 = "jpeg";
        return v;
    }
    if (f == image.SniffFormat.gif) {
        var v: []const u8 = "gif";
        return v;
    }
    if (f == image.SniffFormat.bmp) {
        var v: []const u8 = "bmp";
        return v;
    }
    if (f == image.SniffFormat.tga) {
        var v: []const u8 = "tga";
        return v;
    }
    if (f == image.SniffFormat.pnm) {
        var v: []const u8 = "pnm";
        return v;
    }
    if (f == image.SniffFormat.unsupported) {
        var v: []const u8 = "unsupported";
        return v;
    }
    var v: []const u8 = "unknown";
    return v;
}

fn sniffLine(name: []const u8, src: []const u8) void {
    std.io.write("sniff ");
    std.io.write(name);
    std.io.write(" ");
    std.io.write(fmtName(image.sniff(src)));
    std.io.write("\n");
}

fn acceptCap(src: image.Image, ar: *std.arena.Arena) void {
    const img = image.bilinearUpscale(src, 2000, 2000, ar) catch @panic("cap accept");
    ck(img.w == 2000 and img.h == 2000, "cap dims");
    std.io.write("cap 4000000 accept\n");
}

fn rejectCap(src: image.Image, ar: *std.arena.Arena) void {
    var got = image.bilinearUpscale(src, 4000001, 1, ar) catch |e| {
        ck(e == error.TooLarge, "cap TooLarge");
        std.io.write("cap 4000001 TooLarge\n");
        return;
    };
    _ = got;
    ck(false, "cap should reject");
}

var g_big: [16100000]u8 = undefined;
var g_fit_src: [7680000]u8 = undefined;
var g_fit_out: [3145728]u8 = undefined;
var g_fit_scratch: [12000000]u8 = undefined;

pub fn main() void {
    var backing: [262144]u8 = undefined;
    var ar = std.arena.init(backing[0..]);
    var fit_backing: [65536]u8 = undefined;
    var fit_scratch = std.arena.init(fit_backing[0..]);

    // --- box 4x4 -> 2x2 (horizontal pass then vertical pass, floor each) ---
    var box_px: [64]u8 = undefined;
    var box_src = image.Image{ .w = 4, .h = 4, .stride = 16, .pixels = box_px[0..], .fmt = image.RGBA8 };
    var box_r = [_]u8{ 1, 2, 2, 2, 0, 1, 2, 2, 5, 6, 10, 10, 7, 8, 10, 10 };
    setAll(box_src, box_r[0..], 100, 200, 255);
    const box_got = image.boxDownscale(box_src, 2, 2, &ar) catch @panic("box");
    var box_want = [_]u8{ 0, 2, 6, 10 };
    expectMono(box_got, box_want[0..], 100, 200, 255, "box pixels");
    dump("box 4x4->2x2", box_got);

    // --- bilinear 2x2 -> 4x4 (half-pixel centers, 16.16 >> 16) ---
    var bil_px: [16]u8 = undefined;
    var bil_src = image.Image{ .w = 2, .h = 2, .stride = 8, .pixels = bil_px[0..], .fmt = image.RGBA8 };
    var bil_r = [_]u8{ 0, 4, 8, 12 };
    setAll(bil_src, bil_r[0..], 100, 200, 255);
    const bil_got = image.bilinearUpscale(bil_src, 4, 4, &ar) catch @panic("bilinear");
    var bil_want = [_]u8{ 0, 1, 3, 4, 2, 3, 5, 6, 6, 7, 9, 10, 8, 9, 11, 12 };
    expectMono(bil_got, bil_want[0..], 100, 200, 255, "bilinear pixels");
    dump("bilinear 2x2->4x4", bil_got);

    // --- FIT 2x2 -> 6x3 letterbox: nw=3 centered at x=1, black bars ---
    var fit_px: [16]u8 = undefined;
    var fit_src = image.Image{ .w = 2, .h = 2, .stride = 8, .pixels = fit_px[0..], .fmt = image.RGBA8 };
    var fit_r = [_]u8{ 10, 10, 10, 10 };
    setAll(fit_src, fit_r[0..], 20, 30, 255);
    const fit_got = image.fitCrop(fit_src, 6, 3, image.FIT, &ar, &fit_scratch) catch @panic("fit");
    var fy: i32 = 0;
    while (fy < 3) : (fy += 1) {
        ckPixel(fit_got, 0, fy, 0, 0, 0, 255, "fit left bar");
        ckPixel(fit_got, 1, fy, 10, 20, 30, 255, "fit body1");
        ckPixel(fit_got, 2, fy, 10, 20, 30, 255, "fit body2");
        ckPixel(fit_got, 3, fy, 10, 20, 30, 255, "fit body3");
        ckPixel(fit_got, 4, fy, 0, 0, 0, 255, "fit right bar1");
        ckPixel(fit_got, 5, fy, 0, 0, 0, 255, "fit right bar2");
    }
    dump("fit 2x2->6x3", fit_got);
    std.arena.reset(&fit_scratch);

    // --- FILL 5x4 -> 2x4: scaled stays 5x4, crop origin floor(3/2)=1 ---
    var fill_px: [80]u8 = undefined;
    var fill_src = image.Image{ .w = 5, .h = 4, .stride = 20, .pixels = fill_px[0..], .fmt = image.RGBA8 };
    var fill_r = [_]u8{
        0,  1,  2,  3,  4,
        5,  6,  7,  8,  9,
        10, 11, 12, 13, 14,
        15, 16, 17, 18, 19,
    };
    setAll(fill_src, fill_r[0..], 100, 200, 255);
    const fill_got = image.fitCrop(fill_src, 2, 4, image.FILL, &ar, &fit_scratch) catch @panic("fill");
    var fill_want = [_]u8{ 1, 2, 6, 7, 11, 12, 16, 17 };
    expectMono(fill_got, fill_want[0..], 100, 200, 255, "fill pixels");
    dump("fill 5x4->2x4", fill_got);
    std.arena.reset(&fit_scratch);

    // --- STRETCH down (box) and up (bilinear) ---
    const sd_got = image.fitCrop(box_src, 2, 2, image.STRETCH, &ar, &fit_scratch) catch @panic("stretch down");
    expectMono(sd_got, box_want[0..], 100, 200, 255, "stretch down pixels");
    dump("stretchdown 4x4->2x2", sd_got);
    std.arena.reset(&fit_scratch);
    const su_got = image.fitCrop(bil_src, 4, 4, image.STRETCH, &ar, &fit_scratch) catch @panic("stretch up");
    expectMono(su_got, bil_want[0..], 100, 200, 255, "stretch up pixels");
    dump("stretchup 2x2->4x4", su_got);
    std.arena.reset(&fit_scratch);

    // --- rotate90 both directions + flipH/flipV on a 3x2 image ---
    var rot_px: [24]u8 = undefined;
    var rot_src = image.Image{ .w = 3, .h = 2, .stride = 12, .pixels = rot_px[0..], .fmt = image.RGBA8 };
    var rot_r = [_]u8{ 1, 2, 3, 4, 5, 6 };
    setAll(rot_src, rot_r[0..], 10, 20, 255);

    const cw = image.rotate90(rot_src, 0, &ar) catch @panic("rot cw");
    var cw_want = [_]u8{ 4, 1, 5, 2, 6, 3 };
    expectMono(cw, cw_want[0..], 10, 20, 255, "rot cw pixels");
    dump("rot90cw", cw);

    const ccw = image.rotate90(rot_src, 1, &ar) catch @panic("rot ccw");
    var ccw_want = [_]u8{ 3, 6, 2, 5, 1, 4 };
    expectMono(ccw, ccw_want[0..], 10, 20, 255, "rot ccw pixels");
    dump("rot90ccw", ccw);

    const fh = image.flipH(rot_src, &ar) catch @panic("flipH");
    var fh_want = [_]u8{ 3, 2, 1, 6, 5, 4 };
    expectMono(fh, fh_want[0..], 10, 20, 255, "flipH pixels");
    dump("fliph", fh);

    const fv = image.flipV(rot_src, &ar) catch @panic("flipV");
    var fv_want = [_]u8{ 4, 5, 6, 1, 2, 3 };
    expectMono(fv, fv_want[0..], 10, 20, 255, "flipV pixels");
    dump("flipv", fv);

    // --- sniff hits ---
    var png_sig = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A };
    var jpeg_sig = [_]u8{ 0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10 };
    var gif87 = [_]u8{ 'G', 'I', 'F', '8', '7', 'a' };
    var gif89 = [_]u8{ 'G', 'I', 'F', '8', '9', 'a' };
    var bmp_sig = [_]u8{ 'B', 'M', 0x46, 0x00, 0x00, 0x00 };
    var tga_hdr = [_]u8{
        0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 1, 0, 24, 0,
    };
    var pnm_sig = [_]u8{ 'P', '6', '\n', '1', ' ', '1', '\n', '2', '5', '5', '\n' };

    sniffLine("png", png_sig[0..]);
    sniffLine("jpeg", jpeg_sig[0..]);
    sniffLine("gif87", gif87[0..]);
    sniffLine("gif89", gif89[0..]);
    sniffLine("bmp", bmp_sig[0..]);
    sniffLine("tga", tga_hdr[0..]);
    sniffLine("pnm", pnm_sig[0..]);

    // --- sniff unsupported (minimal magic detection) ---
    var webp = [_]u8{ 'R', 'I', 'F', 'F', 4, 0, 0, 0, 'W', 'E', 'B', 'P' };
    var avif = [_]u8{ 0, 0, 0, 0x1C, 'f', 't', 'y', 'p', 'a', 'v', 'i', 'f' };
    var heic = [_]u8{ 0, 0, 0, 0x1C, 'f', 't', 'y', 'p', 'h', 'e', 'i', 'c' };
    var jxl_cs = [_]u8{ 0xFF, 0x0A };
    var jxl_c4 = [_]u8{
        0, 0, 0, 0x0C, 'J', 'X', 'L', ' ', 0x0D, 0x0A, 0x87, 0x0A,
    };
    var jxl_c8 = [_]u8{
        0, 0, 0, 0x10, 0, 0, 0, 0, 'J', 'X', 'L', ' ', 0x0D, 0x0A, 0x87, 0x0A,
    };

    sniffLine("webp", webp[0..]);
    sniffLine("avif", avif[0..]);
    sniffLine("heic", heic[0..]);
    sniffLine("jxl-codestream", jxl_cs[0..]);
    sniffLine("jxl-container4", jxl_c4[0..]);
    sniffLine("jxl-container8", jxl_c8[0..]);

    // --- sniff truncated / unknown ---
    var trunc_png = [_]u8{ 0x89, 'P', 'N', 'G' };
    var trunc_tga = [_]u8{ 0, 0, 2, 0, 0, 0, 0, 0, 0, 0 };
    var unknown = [_]u8{ 'n', 'o', 't', ' ', 'a', 'n', ' ', 'i', 'm', 'a', 'g', 'e', ' ', 'a', 't', ' ', 'a', 'l', 'l' };

    sniffLine("truncated-png", trunc_png[0..]);
    sniffLine("truncated-tga", trunc_tga[0..]);
    sniffLine("unknown", unknown[0..]);
    std.io.write("sniff ok\n");

    // --- 4,000,000 accept / 4,000,001 TooLarge ---
    var one_px = [_]u8{ 1, 2, 3, 255 };
    var one = image.Image{ .w = 1, .h = 1, .stride = 4, .pixels = one_px[0..], .fmt = image.RGBA8 };
    var big_ar = std.arena.init(g_big[0..]);
    acceptCap(one, &big_ar);
    std.arena.reset(&big_ar);
    rejectCap(one, &big_ar);

    // --- 1600x1200 FIT budget: final in output arena, <=8 MB fit scratch ---
    {
        const fit_w: i32 = 1600;
        const fit_h: i32 = 1200;
        var fsrc = image.Image{
            .w = fit_w,
            .h = fit_h,
            .stride = @intCast(usize, fit_w * 4),
            .pixels = g_fit_src[0..],
            .fmt = image.RGBA8,
        };
        var sy: i32 = 0;
        while (sy < fit_h) : (sy += 1) {
            var sx: i32 = 0;
            while (sx < fit_w) : (sx += 1) {
                var r: u8 = 10;
                var g: u8 = 20;
                var b: u8 = 30;
                if (sy >= 600) {
                    r = 70;
                    g = 80;
                    b = 90;
                }
                if (sx >= 800) {
                    if (sy >= 600) {
                        r = 100;
                        g = 110;
                        b = 120;
                    } else {
                        r = 40;
                        g = 50;
                        b = 60;
                    }
                }
                setPixel(fsrc, sx, sy, r, g, b, 255);
            }
        }
        var out_ar = std.arena.init(g_fit_out[0..]);
        var scratch_ar = std.arena.init(g_fit_scratch[0..]);
        const fout = image.fitCrop(fsrc, 1024, 768, image.FIT, &out_ar, &scratch_ar) catch @panic("fit budget");
        ck(fout.w == 1024 and fout.h == 768, "fit budget dims");
        ck(scratch_ar.used > 0, "fit budget scratch used");
        ck(scratch_ar.used <= 8000000, "fit budget scratch bound");
        const out_base: usize = @ptrToInt(out_ar.data);
        const out_ptr: usize = @ptrToInt(fout.pixels.ptr);
        ck(out_ptr >= out_base and out_ptr < out_base + out_ar.capacity, "fit budget output arena");
        ck(out_ar.used == @intCast(usize, 1024 * 768 * 4), "fit budget only final");
        var oy: i32 = 0;
        while (oy < 768) : (oy += 1) {
            var ox: i32 = 0;
            while (ox < 1024) : (ox += 1) {
                var r: u8 = 10;
                var g: u8 = 20;
                var b: u8 = 30;
                if (oy >= 384) {
                    r = 70;
                    g = 80;
                    b = 90;
                }
                if (ox >= 512) {
                    if (oy >= 384) {
                        r = 100;
                        g = 110;
                        b = 120;
                    } else {
                        r = 40;
                        g = 50;
                        b = 60;
                    }
                }
                ckPixel(fout, ox, oy, r, g, b, 255, "fit budget pixel");
            }
        }
        std.arena.reset(&scratch_ar);
        ck(scratch_ar.used == 0, "fit budget scratch reset");
        std.io.write("fit 1600x1200 budget ok\n");
    }

    std.io.write("resize ok\n");
}
