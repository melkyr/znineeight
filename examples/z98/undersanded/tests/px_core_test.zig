// px_core_test.zig — native gate for the M9 Task 1 pure pixel core.
//
// Compiles sf/src/std_gfx_px_core.zig directly (no std_gfx/std_gfx_pal, no
// Windows headers): exact 565 LUT anchors, key skip, software clipping,
// pitch>w*2 dump, §27 bar math, the memory-target API, and one deterministic
// 320x200 framebuffer checksum.
//
// Build/run (repo root):
//   "$ZIG" -fsafe -W -osl --output-dir "$OUT" \
//       examples/z98/undersanded/tests/px_core_test.zig
//   sh "$OUT/build_target.sh" linux "$OUT/px_core_test"
//   "$OUT/px_core_test"
// Prints `ok - <case>` / `FAIL - <case>`; non-zero exit on any failure.

const io = @import("std_io");
const os = @import("std_os");
const core = @import("../../../../sf/src/std_gfx_px_core.zig");
const fontmod = @import("std_font8x16.zig");

var fails: usize = 0;

fn report(name: []const u8, ok: bool) void {
    if (ok) {
        io.write("ok - ");
    } else {
        io.write("FAIL - ");
        fails += 1;
    }
    io.write(name);
    io.write("\n");
}

fn openFails(w: u32, h: u32) bool {
    var ok = false;
    core.gfxPxOpenMemory(w, h, core_canvas[0..]) catch |err| {
        ok = err == error.OpenFailed;
    };
    return ok;
}

fn dumpPix(d: []const u8, x: usize, y: usize, w: usize) u16 {
    const off = (y * w + x) * 2;
    return @intCast(u16, d[off]) | (@intCast(u16, d[off + 1]) << 8);
}

fn surfPix(sf: *const core.Surface, x: i32, y: i32) u16 {
    const off = @intCast(usize, y) * @intCast(usize, sf.pitch) + @intCast(usize, x * 2);
    return @intCast(u16, sf.pixels[off]) | (@intCast(u16, sf.pixels[off + 1]) << 8);
}

const T_PITCH: i32 = 48;
const T_BYTES: usize = 960;
const T_WORDS: usize = 240;

var g_refcanvas: [614400]u8 = undefined;
var core_canvas: [640 * 480 * 2]u8 = undefined;

fn putPix(sf: *const core.Surface, x: i32, y: i32, px: u16) void {
    const off = @intCast(usize, y) * @intCast(usize, sf.pitch) + @intCast(usize, x * 2);
    sf.pixels[off] = @intCast(u8, px & 0xFF);
    sf.pixels[off + 1] = @intCast(u8, (px >> 8) & 0xFF);
}

fn refFill(sf: *const core.Surface, x: i32, y: i32, w: i32, h: i32, px: u16) void {
    if (w <= 0 or h <= 0) return;
    var x0 = x;
    var y0 = y;
    var x1 = x + w;
    var y1 = y + h;
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    const sw = @intCast(i32, sf.w);
    const sh = @intCast(i32, sf.h);
    if (x1 > sw) x1 = sw;
    if (y1 > sh) y1 = sh;
    if (x0 >= x1 or y0 >= y1) return;
    var yy = y0;
    while (yy < y1) : (yy += 1) {
        var xx = x0;
        while (xx < x1) : (xx += 1) putPix(sf, xx, yy, px);
    }
}

fn refBlitPart(sf: *const core.Surface, dx: i32, dy: i32, s: *const core.Sprite,
    sx: i32, sy: i32, sw: i32, sh: i32) void {
    if (sw <= 0 or sh <= 0) return;
    var sx0 = sx;
    var sy0 = sy;
    var dx0 = dx;
    var dy0 = dy;
    var w0 = sw;
    var h0 = sh;
    const sprite_w = @intCast(i32, s.w);
    const sprite_h = @intCast(i32, s.h);
    if (sx0 < 0) {
        const cut = 0 - sx0;
        sx0 = 0;
        dx0 += cut;
        w0 -= cut;
    }
    if (sy0 < 0) {
        const cut = 0 - sy0;
        sy0 = 0;
        dy0 += cut;
        h0 -= cut;
    }
    if (w0 <= 0 or h0 <= 0) return;
    if (sx0 + w0 > sprite_w) w0 = sprite_w - sx0;
    if (sy0 + h0 > sprite_h) h0 = sprite_h - sy0;
    if (w0 <= 0 or h0 <= 0) return;
    if (dx0 < 0) {
        const cut = 0 - dx0;
        dx0 = 0;
        sx0 += cut;
        w0 -= cut;
    }
    if (dy0 < 0) {
        const cut = 0 - dy0;
        dy0 = 0;
        sy0 += cut;
        h0 -= cut;
    }
    if (w0 <= 0 or h0 <= 0) return;
    const dest_w = @intCast(i32, sf.w);
    const dest_h = @intCast(i32, sf.h);
    if (dx0 + w0 > dest_w) w0 = dest_w - dx0;
    if (dy0 + h0 > dest_h) h0 = dest_h - dy0;
    if (w0 <= 0 or h0 <= 0) return;
    var y: i32 = 0;
    while (y < h0) : (y += 1) {
        const srow = @intCast(usize, sy0 + y) * @intCast(usize, s.w);
        var x: i32 = 0;
        while (x < w0) : (x += 1) {
            const k = s.idx[srow + @intCast(usize, sx0 + x)];
            if (k != s.key) {
                putPix(sf, dx0 + x, dy0 + y, s.lut[@intCast(usize, k)]);
            }
        }
    }
}

fn initPair(gotb: [*]u8, refb: [*]u8, n: usize) void {
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const v = @intCast(u8, (i * 7 + 3) & 0xFF);
        gotb[i] = v;
        refb[i] = v;
    }
}

fn bytesEqual(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn workIs(span: u32, pixel: u32, copy: u32, scan: u32) bool {
    const w = core.pxCoreWorkGet();
    return w.fill_span_rows == span and w.fill_pixel_rows == pixel
        and w.blit_copy_rows == copy and w.blit_scan_rows == scan;
}

const GW: usize = 96;
const GH: usize = 40;
const GW_BYTES: usize = GW * GH * 2;

var g_glyph_got: [GW_BYTES]u8 = undefined;
var g_glyph_ref: [GW_BYTES]u8 = undefined;

fn testFont() core.GlyphFont {
    return core.GlyphFont{
        .bits = @ptrCast([*]const u8, &fontmod.GLYPHS[0]),
        .glyph_bytes = 16,
        .first_char = 32,
        .count = 95,
        .w = 8,
        .h = 16,
    };
}

fn asciiBlank(code: u8) bool {
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        if (fontmod.GLYPHS[@intCast(usize, code - 32)][i] != 0) return false;
    }
    return true;
}

fn glyphCellVisible(code: u8, gx: i32, dy: i32) bool {
    if (asciiBlank(code)) return false;
    if (gx >= @intCast(i32, GW) or gx + 8 <= 0) return false;
    if (dy >= @intCast(i32, GH) or dy + 16 <= 0) return false;
    return true;
}

fn fontGlyphPtr(c: u8) [*]const u8 {
    var idx: usize = 0;
    if (c >= 32 and c <= 126) idx = @intCast(usize, c - 32);
    return @ptrCast([*]const u8, &fontmod.GLYPHS[idx][0]);
}

fn refGlyphRun(solid: bool, sf: *core.Surface, dx: i32, dy: i32,
    text: []const u8, font: *const core.GlyphFont, fg: u16, bg: u16) void {
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        const bits = fontGlyphPtr(text[i]);
        const x = dx + @intCast(i32, i) * font.w;
        if (solid) {
            core.pxCoreBlit1bpp(sf, x, dy, bits, font.w, font.h, fg, bg);
        } else {
            core.pxCoreBlit1bppT(sf, x, dy, bits, font.w, font.h, fg);
        }
    }
}

fn rectEq(a: core.PxRect, b: core.PxRect) bool {
    return a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h;
}

fn tOpenMemory() bool {
    if (!openFails(0, 200)) return false;
    if (!openFails(320, 0)) return false;
    if (!openFails(641, 200)) return false;
    if (!openFails(320, 481)) return false;

    const g = core.gfxPxOpenMemory(320, 200, core_canvas[0..]) catch return false;
    if (core.gfxPxDump(g).len != 320 * 200 * 2) return false;

    const gmax = core.gfxPxOpenMemory(640, 480, core_canvas[0..]) catch return false;
    if (core.gfxPxDump(gmax).len != 640 * 480 * 2) return false;
    return true;
}

fn tRepaintFlagSemantics() bool {
    const g = core.gfxPxOpenMemory(8, 2, core_canvas[0..]) catch return false;
    if (core.pxCoreSurfaceLost(g.opaque)) return false;
    if (core.pxCoreNeedsFullRepaint(g.opaque)) return false;

    core.pxCoreMarkSurfaceLost(g.opaque);
    if (!core.pxCoreSurfaceLost(g.opaque)) return false;
    if (core.pxCoreNeedsFullRepaint(g.opaque)) return false;

    core.pxCoreMarkRestored(g.opaque);
    if (core.pxCoreSurfaceLost(g.opaque)) return false;
    if (!core.pxCoreNeedsFullRepaint(g.opaque)) return false;

    core.pxCoreClearFullRepaint(g.opaque);
    if (core.pxCoreNeedsFullRepaint(g.opaque)) return false;

    core.pxCoreMarkSurfaceLost(g.opaque);
    const g2 = core.gfxPxOpenMemory(8, 2, core_canvas[0..]) catch return false;
    if (g2 != g) return false;
    if (core.pxCoreSurfaceLost(g.opaque)) return false;
    if (core.pxCoreNeedsFullRepaint(g.opaque)) return false;
    return true;
}

fn tLutAnchors() bool {
    const g = core.gfxPxOpenMemory(8, 2, core_canvas[0..]) catch return false;
    const lut: [8]u16 = [8]u16{
        0x0000, 0xF800, 0x07E0, 0x001F, 0xFFFF, 0x8410, 0xF81F, 0x07FF,
    };
    const idx: [8]u8 = [8]u8{ 0, 1, 2, 3, 4, 5, 6, 7 };
    const s = core.Sprite{
        .w = 8,
        .h = 1,
        .idx = @ptrCast([*]const u8, &idx[0]),
        .lut = @ptrCast([*]const u16, &lut[0]),
        .key = 255,
    };
    core.gfxPxFill(g, 0, 0, 8, 2, 0x1234);
    core.gfxPxBlit(g, 0, 1, &s);
    const d = core.gfxPxDump(g);
    var x: usize = 0;
    while (x < 8) : (x += 1) {
        if (dumpPix(d, x, 1, 8) != lut[x]) return false;
        if (dumpPix(d, x, 0, 8) != 0x1234) return false;
    }
    return true;
}

fn tKeySkip() bool {
    const g = core.gfxPxOpenMemory(6, 3, core_canvas[0..]) catch return false;
    const lut: [6]u16 = [6]u16{ 0xF800, 0x07E0, 0x001F, 0xFFFF, 0x8410, 0x1234 };
    const idx: [4]u8 = [4]u8{ 5, 1, 5, 2 };
    const s = core.Sprite{
        .w = 4,
        .h = 1,
        .idx = @ptrCast([*]const u8, &idx[0]),
        .lut = @ptrCast([*]const u16, &lut[0]),
        .key = 5,
    };
    core.gfxPxFill(g, 0, 0, 6, 3, 0xABCD);
    core.gfxPxBlit(g, 1, 1, &s);
    const d = core.gfxPxDump(g);
    if (dumpPix(d, 1, 1, 6) != 0xABCD) return false;
    if (dumpPix(d, 2, 1, 6) != 0x07E0) return false;
    if (dumpPix(d, 3, 1, 6) != 0xABCD) return false;
    if (dumpPix(d, 4, 1, 6) != 0x001F) return false;
    return true;
}

fn tFillClip() bool {
    var buf: [128]u8 = [128]u8{
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    };
    const sf = core.Surface{
        .pixels = @ptrCast([*]u8, &buf[0]),
        .pitch = 16,
        .w = 8,
        .h = 8,
    };
    core.pxCoreFill(&sf, 0, 0, 8, 8, 0x0101);
    core.pxCoreFill(&sf, -2, -3, 5, 5, 0xAAAA);
    if (surfPix(&sf, 0, 0) != 0xAAAA) return false;
    if (surfPix(&sf, 2, 1) != 0xAAAA) return false;
    if (surfPix(&sf, 3, 0) != 0x0101) return false;
    if (surfPix(&sf, 0, 2) != 0x0101) return false;

    core.pxCoreFill(&sf, 6, 6, 10, 10, 0xBBBB);
    if (surfPix(&sf, 6, 6) != 0xBBBB) return false;
    if (surfPix(&sf, 7, 7) != 0xBBBB) return false;
    if (surfPix(&sf, 5, 6) != 0x0101) return false;
    if (surfPix(&sf, 7, 5) != 0x0101) return false;

    core.pxCoreFill(&sf, -100, -100, 50, 50, 0xCCCC);
    core.pxCoreFill(&sf, 8, 0, 1, 1, 0xCCCC);
    if (surfPix(&sf, 0, 0) != 0xAAAA) return false;
    return true;
}

fn tBlitClip() bool {
    var buf: [128]u8 = [128]u8{
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    };
    const sf = core.Surface{
        .pixels = @ptrCast([*]u8, &buf[0]),
        .pitch = 16,
        .w = 8,
        .h = 8,
    };
    const lut: [9]u16 = [9]u16{
        0x0000, 0x1001, 0x1002, 0x1003, 0x1004,
        0x1005, 0x1006, 0x1007, 0x1008,
    };
    const idx: [16]u8 = [16]u8{
        1, 2, 3, 4,
        5, 6, 7, 8,
        1, 2, 3, 4,
        5, 6, 7, 8,
    };
    const s = core.Sprite{
        .w = 4,
        .h = 4,
        .idx = @ptrCast([*]const u8, &idx[0]),
        .lut = @ptrCast([*]const u16, &lut[0]),
        .key = 0,
    };

    core.pxCoreFill(&sf, 0, 0, 8, 8, 0xBEEF);
    core.pxCoreBlit(&sf, -1, -1, &s);
    if (surfPix(&sf, 0, 0) != 0x1006) return false;
    if (surfPix(&sf, 1, 0) != 0x1007) return false;
    if (surfPix(&sf, 2, 2) != 0x1008) return false;
    if (surfPix(&sf, 3, 2) != 0xBEEF) return false;
    if (surfPix(&sf, 0, 3) != 0xBEEF) return false;

    core.pxCoreFill(&sf, 0, 0, 8, 8, 0xBEEF);
    core.pxCoreBlit(&sf, 6, 6, &s);
    if (surfPix(&sf, 6, 6) != 0x1001) return false;
    if (surfPix(&sf, 7, 7) != 0x1006) return false;
    if (surfPix(&sf, 5, 6) != 0xBEEF) return false;
    if (surfPix(&sf, 6, 5) != 0xBEEF) return false;
    return true;
}

fn tBlitPartClip() bool {
    var buf: [128]u8 = [128]u8{
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    };
    const sf = core.Surface{
        .pixels = @ptrCast([*]u8, &buf[0]),
        .pitch = 16,
        .w = 8,
        .h = 8,
    };
    const lut: [5]u16 = [5]u16{ 0x0000, 0x1001, 0x1002, 0x1003, 0x1004 };
    const idx: [25]u8 = [25]u8{
        1, 2, 3, 4, 1,
        2, 3, 4, 1, 2,
        3, 4, 1, 2, 3,
        4, 1, 2, 3, 4,
        1, 2, 3, 4, 1,
    };
    const s = core.Sprite{
        .w = 5,
        .h = 5,
        .idx = @ptrCast([*]const u8, &idx[0]),
        .lut = @ptrCast([*]const u16, &lut[0]),
        .key = 0,
    };

    core.pxCoreFill(&sf, 0, 0, 8, 8, 0x0000);
    core.pxCoreBlitPart(&sf, 2, 1, &s, 1, 2, 3, 2);
    if (surfPix(&sf, 2, 1) != 0x1004) return false;
    if (surfPix(&sf, 3, 1) != 0x1001) return false;
    if (surfPix(&sf, 4, 1) != 0x1002) return false;
    if (surfPix(&sf, 2, 2) != 0x1001) return false;
    if (surfPix(&sf, 3, 2) != 0x1002) return false;
    if (surfPix(&sf, 4, 2) != 0x1003) return false;
    if (surfPix(&sf, 1, 1) != 0x0000) return false;
    if (surfPix(&sf, 5, 2) != 0x0000) return false;
    if (surfPix(&sf, 2, 0) != 0x0000) return false;

    core.pxCoreFill(&sf, 0, 0, 8, 8, 0x0000);
    core.pxCoreBlitPart(&sf, 0, 0, &s, -1, -1, 3, 3);
    if (surfPix(&sf, 1, 1) != 0x1001) return false;
    if (surfPix(&sf, 2, 1) != 0x1002) return false;
    if (surfPix(&sf, 1, 2) != 0x1002) return false;
    if (surfPix(&sf, 2, 2) != 0x1003) return false;
    if (surfPix(&sf, 0, 0) != 0x0000) return false;
    if (surfPix(&sf, 3, 3) != 0x0000) return false;

    core.pxCoreFill(&sf, 0, 0, 8, 8, 0x0000);
    core.pxCoreBlitPart(&sf, 0, 0, &s, 4, 4, 5, 5);
    if (surfPix(&sf, 0, 0) != 0x1001) return false;
    if (surfPix(&sf, 1, 1) != 0x0000) return false;

    core.pxCoreFill(&sf, 0, 0, 8, 8, 0x0000);
    core.pxCoreBlitPart(&sf, 0, 0, &s, 0, 0, 0, 5);
    core.pxCoreBlitPart(&sf, 0, 0, &s, 0, 0, 5, -1);
    if (surfPix(&sf, 0, 0) != 0x0000) return false;
    return true;
}

fn tPitchAndDump() bool {
    var buf: [64]u8 = [64]u8{
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    };
    const sf = core.Surface{
        .pixels = @ptrCast([*]u8, &buf[0]),
        .pitch = 12,
        .w = 4,
        .h = 3,
    };
    core.pxCoreFill(&sf, 0, 0, 4, 1, 0x1111);
    core.pxCoreFill(&sf, 0, 1, 4, 1, 0x2222);
    core.pxCoreFill(&sf, 0, 2, 4, 1, 0x3333);

    if (surfPix(&sf, 0, 1) != 0x2222) return false;
    if (surfPix(&sf, 3, 2) != 0x3333) return false;
    if (buf[8] != 0 or buf[9] != 0 or buf[10] != 0 or buf[11] != 0) return false;
    if (buf[20] != 0 or buf[21] != 0 or buf[22] != 0 or buf[23] != 0) return false;
    if (buf[32] != 0 or buf[33] != 0 or buf[34] != 0 or buf[35] != 0) return false;

    var out: [24]u8 = [24]u8{
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    };
    core.pxCoreDump(&sf, out[0..]);
    if (out[0] != 0x11 or out[1] != 0x11) return false;
    if (out[8] != 0x22 or out[9] != 0x22) return false;
    if (out[16] != 0x33 or out[17] != 0x33) return false;
    if (out[6] != 0x11 or out[7] != 0x11) return false;
    return true;
}

fn tBarMath() bool {
    const zero = core.pxCoreBar(100, 0, 100, 10);
    if (zero.fill != 0 or zero.red != 15) return false;
    const half = core.pxCoreBar(100, 50, 100, 10);
    if (half.fill != 50 or half.red != 15) return false;
    const full = core.pxCoreBar(100, 100, 100, 10);
    if (full.fill != 100 or full.red != 15) return false;
    const m25 = core.pxCoreBar(100, 50, 100, 25);
    if (m25.fill != 50 or m25.red != 0) return false;
    const wide = core.pxCoreBar(200, 100, 100, 10);
    if (wide.fill != 200 or wide.red != 30) return false;
    const clampRed = core.pxCoreBar(100, 50, 100, -100);
    if (clampRed.fill != 50 or clampRed.red != 100) return false;
    const over = core.pxCoreBar(100, 150, 100, 10);
    if (over.fill != 100 or over.red != 15) return false;
    const under = core.pxCoreBar(100, -10, 100, 10);
    if (under.fill != 0 or under.red != 15) return false;
    const noMax = core.pxCoreBar(100, 50, 0, 10);
    if (noMax.fill != 0 or noMax.red != 0) return false;
    const negMax = core.pxCoreBar(100, 50, -5, 10);
    if (negMax.fill != 0 or negMax.red != 0) return false;
    return true;
}

fn checksum(data: []const u8) u32 {
    var h: u32 = 2166136261;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        h = (h ^ @intCast(u32, data[i])) *% 16777619;
    }
    return h;
}

// One deterministic 320x200 framebuffer golden. Expected FNV-1a 32 value is
// pinned after the first correct run; the composition below is frozen.
const GOLDEN_320X200: u32 = 0xFB462D0F;

fn tGolden320x200() bool {
    const g = core.gfxPxOpenMemory(320, 200, core_canvas[0..]) catch return false;
    core.gfxPxFill(g, 0, 0, 320, 200, 0x0020);
    core.gfxPxFill(g, 16, 16, 96, 96, 0x09E0);
    core.gfxPxFill(g, 128, 32, 180, 12, 0x7BEF);
    const b = core.pxCoreBar(180, 62, 100, 10);
    core.gfxPxFill(g, 128 + b.fill, 32, b.red, 12, 0xF800);

    const lut: [4]u16 = [4]u16{ 0x0000, 0xF800, 0x07E0, 0x001F };
    const idx: [16]u8 = [16]u8{
        1, 2, 3, 1,
        2, 3, 1, 2,
        3, 1, 2, 3,
        1, 2, 3, 1,
    };
    const s = core.Sprite{
        .w = 4,
        .h = 4,
        .idx = @ptrCast([*]const u8, &idx[0]),
        .lut = @ptrCast([*]const u16, &lut[0]),
        .key = 0,
    };
    core.gfxPxBlit(g, 200, 100, &s);
    const d = core.gfxPxDump(g);
    if (d.len != 320 * 200 * 2) return false;
    return checksum(d) == GOLDEN_320X200;
}

fn tFillSpanUnaligned() bool {
    var gotw: [T_WORDS]u32 = undefined;
    var refw: [T_WORDS]u32 = undefined;
    const gotb = @ptrCast([*]u8, &gotw);
    const refb = @ptrCast([*]u8, &refw);
    initPair(gotb, refb, T_BYTES);
    var sg = core.Surface{ .pixels = gotb, .pitch = T_PITCH, .w = 20, .h = 20 };
    var sr = core.Surface{ .pixels = refb, .pitch = T_PITCH, .w = 20, .h = 20 };
    core.pxCoreWorkReset();
    core.pxCoreFill(&sg, 1, 0, 5, 3, 0x1234);
    refFill(&sr, 1, 0, 5, 3, 0x1234);
    if (!workIs(3, 0, 0, 0)) return false;
    const w = core.pxCoreWorkGet();
    if (w.glyph_run_calls != 0 or w.glyph_run_cells != 0
        or w.glyph_single_calls != 0) return false;
    return bytesEqual(gotb[0..T_BYTES], refb[0..T_BYTES]);
}

fn tFillSpanClipped() bool {
    var gotw: [T_WORDS]u32 = undefined;
    var refw: [T_WORDS]u32 = undefined;
    const gotb = @ptrCast([*]u8, &gotw);
    const refb = @ptrCast([*]u8, &refw);
    var sg = core.Surface{ .pixels = gotb, .pitch = T_PITCH, .w = 20, .h = 20 };
    var sr = core.Surface{ .pixels = refb, .pitch = T_PITCH, .w = 20, .h = 20 };

    initPair(gotb, refb, T_BYTES);
    core.pxCoreWorkReset();
    core.pxCoreFill(&sg, -3, -2, 10, 6, 0xABCD);
    refFill(&sr, -3, -2, 10, 6, 0xABCD);
    if (!workIs(4, 0, 0, 0)) return false;
    if (!bytesEqual(gotb[0..T_BYTES], refb[0..T_BYTES])) return false;

    initPair(gotb, refb, T_BYTES);
    core.pxCoreWorkReset();
    core.pxCoreFill(&sg, -1000, 0, 10, 6, 0x1111);
    refFill(&sr, -1000, 0, 10, 6, 0x1111);
    if (!workIs(0, 0, 0, 0)) return false;
    return bytesEqual(gotb[0..T_BYTES], refb[0..T_BYTES]);
}

fn tFillPitchPad() bool {
    var gotw: [T_WORDS]u32 = undefined;
    var refw: [T_WORDS]u32 = undefined;
    const gotb = @ptrCast([*]u8, &gotw);
    const refb = @ptrCast([*]u8, &refw);
    initPair(gotb, refb, T_BYTES);
    var sg = core.Surface{ .pixels = gotb, .pitch = T_PITCH, .w = 20, .h = 20 };
    var sr = core.Surface{ .pixels = refb, .pitch = T_PITCH, .w = 20, .h = 20 };
    core.pxCoreWorkReset();
    core.pxCoreFill(&sg, 0, 2, 20, 6, 0x2222);
    refFill(&sr, 0, 2, 20, 6, 0x2222);
    if (!workIs(6, 0, 0, 0)) return false;
    if (surfPix(&sg, 0, 2) != 0x2222) return false;
    if (surfPix(&sg, 19, 7) != 0x2222) return false;
    if (gotb[136] != @intCast(u8, (136 * 7 + 3) & 0xFF)) return false;
    return bytesEqual(gotb[0..T_BYTES], refb[0..T_BYTES]);
}

fn tFill640x480() bool {
    const g = core.gfxPxOpenMemory(640, 480, core_canvas[0..]) catch return false;
    var sf = core.pxCoreSurface(g.opaque);
    core.pxCoreWorkReset();
    core.pxCoreFill(&sf, 0, 0, 640, 480, 0x0F0F);
    if (!workIs(480, 0, 0, 0)) return false;
    var rf = core.Surface{
        .pixels = @ptrCast([*]u8, &g_refcanvas),
        .pitch = 1280,
        .w = 640,
        .h = 480,
    };
    refFill(&rf, 0, 0, 640, 480, 0x0F0F);
    return bytesEqual(core.gfxPxDump(g), g_refcanvas[0..]);
}

fn tBlitOpaque16() bool {
    var gotw: [T_WORDS]u32 = undefined;
    var refw: [T_WORDS]u32 = undefined;
    const gotb = @ptrCast([*]u8, &gotw);
    const refb = @ptrCast([*]u8, &refw);
    var sg = core.Surface{ .pixels = gotb, .pitch = T_PITCH, .w = 20, .h = 20 };
    var sr = core.Surface{ .pixels = refb, .pitch = T_PITCH, .w = 20, .h = 20 };
    const lut: [4]u16 = [4]u16{ 0x0000, 0xF800, 0x07E0, 0x001F };
    var idx: [256]u8 = undefined;
    var i: usize = 0;
    while (i < 256) : (i += 1) idx[i] = @intCast(u8, (i % 3) + 1);
    const s = core.Sprite{
        .w = 16,
        .h = 16,
        .idx = @ptrCast([*]const u8, &idx[0]),
        .lut = @ptrCast([*]const u16, &lut[0]),
        .key = 0,
    };

    initPair(gotb, refb, T_BYTES);
    core.pxCoreFill(&sg, 0, 0, 20, 20, 0x1234);
    refFill(&sr, 0, 0, 20, 20, 0x1234);
    core.pxCoreWorkReset();
    core.pxCoreBlitPart(&sg, 2, 2, &s, 0, 0, 16, 16);
    refBlitPart(&sr, 2, 2, &s, 0, 0, 16, 16);
    if (!workIs(0, 0, 16, 0)) return false;
    if (!bytesEqual(gotb[0..T_BYTES], refb[0..T_BYTES])) return false;

    initPair(gotb, refb, T_BYTES);
    core.pxCoreFill(&sg, 0, 0, 20, 20, 0x5678);
    refFill(&sr, 0, 0, 20, 20, 0x5678);
    core.pxCoreWorkReset();
    core.pxCoreBlitPart(&sg, 2, -2, &s, 0, 0, 16, 16);
    refBlitPart(&sr, 2, -2, &s, 0, 0, 16, 16);
    if (!workIs(0, 0, 14, 0)) return false;
    return bytesEqual(gotb[0..T_BYTES], refb[0..T_BYTES]);
}

fn tBlitKeyed16() bool {
    var gotw: [T_WORDS]u32 = undefined;
    var refw: [T_WORDS]u32 = undefined;
    const gotb = @ptrCast([*]u8, &gotw);
    const refb = @ptrCast([*]u8, &refw);
    var sg = core.Surface{ .pixels = gotb, .pitch = T_PITCH, .w = 20, .h = 20 };
    var sr = core.Surface{ .pixels = refb, .pitch = T_PITCH, .w = 20, .h = 20 };
    const lut: [4]u16 = [4]u16{ 0x0000, 0xF800, 0x07E0, 0x001F };
    var idx: [256]u8 = undefined;
    var i: usize = 0;
    while (i < 256) : (i += 1) idx[i] = @intCast(u8, (i % 3) + 1);
    var r: usize = 0;
    while (r < 16) : (r += 1) idx[r * 16 + (r % 16)] = 0;
    const s = core.Sprite{
        .w = 16,
        .h = 16,
        .idx = @ptrCast([*]const u8, &idx[0]),
        .lut = @ptrCast([*]const u16, &lut[0]),
        .key = 0,
    };

    initPair(gotb, refb, T_BYTES);
    core.pxCoreFill(&sg, 0, 0, 20, 20, 0x1234);
    refFill(&sr, 0, 0, 20, 20, 0x1234);
    core.pxCoreWorkReset();
    core.pxCoreBlitPart(&sg, 2, 2, &s, 0, 0, 16, 16);
    refBlitPart(&sr, 2, 2, &s, 0, 0, 16, 16);
    if (!workIs(0, 0, 0, 16)) return false;
    if (!bytesEqual(gotb[0..T_BYTES], refb[0..T_BYTES])) return false;

    initPair(gotb, refb, T_BYTES);
    core.pxCoreFill(&sg, 0, 0, 20, 20, 0x5678);
    refFill(&sr, 0, 0, 20, 20, 0x5678);
    core.pxCoreWorkReset();
    core.pxCoreBlitPart(&sg, 2, -2, &s, 0, 0, 16, 16);
    refBlitPart(&sr, 2, -2, &s, 0, 0, 16, 16);
    if (!workIs(0, 0, 0, 14)) return false;
    return bytesEqual(gotb[0..T_BYTES], refb[0..T_BYTES]);
}

fn tGlyphRunEquivalence() bool {
    const font = testFont();
    const dxs = [7]i32{ -12, -8, -4, -1, 0, 7, 93 };
    const dys = [5]i32{ -9, -1, 0, 25, 33 };
    var code: u8 = 32;
    while (code <= 126) : (code += 1) {
        var txt: [1]u8 = [1]u8{code};
        var mi: usize = 0;
        while (mi < 2) : (mi += 1) {
            const solid = mi == 0;
            var di: usize = 0;
            while (di < dxs.len) : (di += 1) {
                var yi: usize = 0;
                while (yi < dys.len) : (yi += 1) {
                    const sg = core.Surface{
                        .pixels = @ptrCast([*]u8, &g_glyph_got[0]),
                        .pitch = @intCast(i32, GW * 2),
                        .w = @intCast(u32, GW),
                        .h = @intCast(u32, GH),
                    };
                    const sr = core.Surface{
                        .pixels = @ptrCast([*]u8, &g_glyph_ref[0]),
                        .pitch = @intCast(i32, GW * 2),
                        .w = @intCast(u32, GW),
                        .h = @intCast(u32, GH),
                    };
                    initPair(sg.pixels, sr.pixels, GW_BYTES);
                    core.pxCoreWorkReset();
                    refGlyphRun(solid, &sr, dxs[di], dys[yi], txt[0..],
                        &font, 0x1234, 0xABCD);
                    core.pxCoreWorkReset();
                    if (solid) {
                        core.pxCoreGlyphRun(&sg, dxs[di], dys[yi], txt[0..],
                            &font, 0x1234, 0xABCD);
                    } else {
                        core.pxCoreGlyphRunT(&sg, dxs[di], dys[yi], txt[0..],
                            &font, 0x1234);
                    }
                    if (!bytesEqual(sg.pixels[0..GW_BYTES],
                        sr.pixels[0..GW_BYTES])) return false;
                    const w = core.pxCoreWorkGet();
                    if (w.glyph_run_calls != 1) return false;
                    if (w.glyph_single_calls != 0) return false;
                    const want: u32 =
                        if (glyphCellVisible(code, dxs[di], dys[yi])) 1 else 0;
                    if (w.glyph_run_cells != want) return false;
                }
            }
        }
    }

    // One long clipped run of the whole table (multi-glyph prefill/advance).
    var all: [95]u8 = undefined;
    var i: usize = 0;
    while (i < 95) : (i += 1) all[i] = @intCast(u8, 32 + i);
    var mi: usize = 0;
    while (mi < 2) : (mi += 1) {
        const solid = mi == 0;
        const sg = core.Surface{
            .pixels = @ptrCast([*]u8, &g_glyph_got[0]),
            .pitch = @intCast(i32, GW * 2),
            .w = @intCast(u32, GW),
            .h = @intCast(u32, GH),
        };
        const sr = core.Surface{
            .pixels = @ptrCast([*]u8, &g_glyph_ref[0]),
            .pitch = @intCast(i32, GW * 2),
            .w = @intCast(u32, GW),
            .h = @intCast(u32, GH),
        };
        initPair(sg.pixels, sr.pixels, GW_BYTES);
        core.pxCoreWorkReset();
        refGlyphRun(solid, &sr, -60, 8, all[0..], &font, 0x3456, 0xBCDE);
        core.pxCoreWorkReset();
        if (solid) {
            core.pxCoreGlyphRun(&sg, -60, 8, all[0..], &font, 0x3456, 0xBCDE);
        } else {
            core.pxCoreGlyphRunT(&sg, -60, 8, all[0..], &font, 0x3456);
        }
        if (!bytesEqual(sg.pixels[0..GW_BYTES], sr.pixels[0..GW_BYTES])) {
            return false;
        }
        const w = core.pxCoreWorkGet();
        if (w.glyph_run_calls != 1 or w.glyph_single_calls != 0) return false;
        var want: u32 = 0;
        var c: usize = 0;
        while (c < 95) : (c += 1) {
            const ch = @intCast(u8, 32 + c);
            const gx = -60 + @intCast(i32, c) * 8;
            if (glyphCellVisible(ch, gx, 8)) want += 1;
        }
        if (w.glyph_run_cells != want) return false;
    }
    return true;
}

fn tGlyphRunCounters() bool {
    const font = testFont();
    const sf = core.Surface{
        .pixels = @ptrCast([*]u8, &g_glyph_got[0]),
        .pitch = @intCast(i32, GW * 2),
        .w = @intCast(u32, GW),
        .h = @intCast(u32, GH),
    };
    initPair(sf.pixels, @ptrCast([*]u8, &g_glyph_ref[0]), GW_BYTES);

    core.pxCoreWorkReset();
    core.pxCoreGlyphRun(&sf, 0, 0, "AB C", &font, 0x1234, 0xABCD);
    var w = core.pxCoreWorkGet();
    if (w.glyph_run_calls != 1 or w.glyph_run_cells != 3) return false;
    if (w.glyph_single_calls != 0) return false;

    core.pxCoreWorkReset();
    core.pxCoreGlyphRun(&sf, 0, 0, "    ", &font, 0x1234, 0xABCD);
    w = core.pxCoreWorkGet();
    if (w.glyph_run_calls != 1 or w.glyph_run_cells != 0) return false;
    if (w.glyph_single_calls != 0) return false;

    core.pxCoreWorkReset();
    core.pxCoreGlyphRun(&sf, -1000, 0, "ABC", &font, 0x1234, 0xABCD);
    w = core.pxCoreWorkGet();
    if (w.glyph_run_calls != 1 or w.glyph_run_cells != 0) return false;

    core.pxCoreWorkReset();
    core.pxCoreGlyphRun(&sf, -16, 0, "ABC", &font, 0x1234, 0xABCD);
    w = core.pxCoreWorkGet();
    if (w.glyph_run_calls != 1 or w.glyph_run_cells != 1) return false;
    if (w.glyph_single_calls != 0) return false;

    core.pxCoreWorkReset();
    core.pxCoreGlyphRunT(&sf, 0, 0, "AB C", &font, 0x1234);
    w = core.pxCoreWorkGet();
    if (w.glyph_run_calls != 1 or w.glyph_run_cells != 3) return false;
    if (w.glyph_single_calls != 0) return false;
    return true;
}

fn tCoalesceRects() bool {
    var out: [32]core.PxRect = undefined;

    const rows = [2]core.PxRect{
        .{ .x = 0, .y = 0, .w = 10, .h = 10 },
        .{ .x = 0, .y = 10, .w = 10, .h = 10 },
    };
    var n = core.pxCoreCoalesceRects(rows[0..], out[0..], 100, 50);
    if (n != 1) return false;
    if (!rectEq(out[0], core.PxRect{ .x = 0, .y = 0, .w = 10, .h = 20 })) {
        return false;
    }

    const far = [2]core.PxRect{
        .{ .x = 0, .y = 0, .w = 10, .h = 10 },
        .{ .x = 0, .y = 20, .w = 10, .h = 10 },
    };
    n = core.pxCoreCoalesceRects(far[0..], out[0..], 100, 50);
    if (n != 2) return false;

    const cols = [2]core.PxRect{
        .{ .x = 0, .y = 0, .w = 10, .h = 10 },
        .{ .x = 10, .y = 0, .w = 10, .h = 10 },
    };
    n = core.pxCoreCoalesceRects(cols[0..], out[0..], 100, 50);
    if (n != 1) return false;
    if (!rectEq(out[0], core.PxRect{ .x = 0, .y = 0, .w = 20, .h = 10 })) {
        return false;
    }

    var many: [40]core.PxRect = undefined;
    var i: usize = 0;
    while (i < 40) : (i += 1) {
        many[i] = core.PxRect{
            .x = @intCast(i32, i) * 4,
            .y = 0,
            .w = 1,
            .h = 1,
        };
    }
    n = core.pxCoreCoalesceRects(many[0..], out[0..], 100, 50);
    if (n != 1) return false;
    if (!rectEq(out[0], core.PxRect{ .x = 0, .y = 0, .w = 100, .h = 50 })) {
        return false;
    }

    const bad = [5]core.PxRect{
        .{ .x = 0, .y = 0, .w = 0, .h = 10 },
        .{ .x = 1, .y = 0, .w = -2, .h = 10 },
        .{ .x = 2, .y = 0, .w = 10, .h = 0 },
        .{ .x = 3, .y = 0, .w = 10, .h = -4 },
        .{ .x = 4, .y = 0, .w = 0, .h = 0 },
    };
    n = core.pxCoreCoalesceRects(bad[0..], out[0..], 100, 50);
    if (n != 0) return false;
    return true;
}

fn tDamageCoalesceRestoreFlags() bool {
    const g = core.gfxPxOpenRgb32Memory(16, 16, core_canvas[0..]) catch return false;
    if (g.opaque.damage_count != 0) return false;
    core.gfxPxDamage(g, 0, 0, 4, 4);
    core.gfxPxDamage(g, 4, 0, 4, 4);
    if (g.opaque.damage_count != 1) return false;
    if (g.opaque.damage[0].w != 8 or g.opaque.damage[0].h != 4) return false;
    core.gfxPxDamage(g, 0, 4, 8, 2);
    if (g.opaque.damage_count != 1) return false;
    if (g.opaque.damage[0].w != 8 or g.opaque.damage[0].h != 6) return false;
    core.gfxPxDamage(g, 10, 10, 2, 2);
    if (g.opaque.damage_count != 2) return false;
    if (!core.gfxPxPresentScaled(g, 1, 0)) return false;
    if (g.opaque.damage_count != 0) return false;
    var st: core.PresenterStats = undefined;
    core.gfxPxPresenterStats(g, &st);
    if (st.presents != 1 or st.pixel_rects != 1 or st.forced_presents != 0) return false;
    core.pxCoreMarkSurfaceLost(g.opaque);
    core.pxCoreMarkRestored(g.opaque);
    if (core.pxCoreSurfaceLost(g.opaque)) return false;
    if (!core.pxCoreNeedsFullRepaint(g.opaque)) return false;
    core.gfxPxDamage(g, 0, 0, 16, 16);
    if (!core.gfxPxPresentScaled(g, 1, 0)) return false;
    core.pxCoreClearFullRepaint(g.opaque);
    core.gfxPxPresenterStats(g, &st);
    if (st.presents != 2 or st.forced_presents != 1) return false;
    if (g.opaque.damage_count != 0) return false;
    return !core.pxCoreNeedsFullRepaint(g.opaque);
}

fn tD3d7PixelContract() bool {
    if (!core.pxCorePixelFormatOk(@enumToInt(core.PixelFormat.rgb565))) return false;
    if (!core.pxCorePixelFormatOk(@enumToInt(core.PixelFormat.rgb32))) return false;
    if (core.pxCorePixelFormatOk(2)) return false;
    if (core.pxCorePixelFormatBpp(@enumToInt(core.PixelFormat.rgb565)) != 2) return false;
    if (core.pxCorePixelFormatBpp(@enumToInt(core.PixelFormat.rgb32)) != 4) return false;
    if (!core.pxCoreD3d7PixelFilterOk(0)) return false;
    if (core.pxCoreD3d7PixelFilterOk(1)) return false;
    if (!core.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 8, 4, 0, 0, 8, 4, 0)) return false;
    if (!core.pxCoreD3d7PresentRectOk(8, 4, 2, 1, 3, 2, 2, 1, 3, 2, 0)) return false;
    if (!core.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 32, 16, 0, 0, 8, 4, 0)) return false;
    if (core.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 8, 4, 0, 0, 8, 4, 1)) return false;
    if (core.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 8, 4, 1, 0, 8, 4, 0)) return false;
    if (core.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 8, 4, 0, 1, 8, 4, 0)) return false;
    if (core.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 0, 4, 0, 0, 8, 4, 0)) return false;

    const g = core.gfxPxOpenRgb32Memory(16, 16, core_canvas[0..]) catch return false;
    const info0 = core.gfxPxPresenterInfo(g);
    if (@enumToInt(info0.kind) != 0 or info0.name.len != 6) return false;
    if (core.pxCoreD3d7Active(g.opaque)) return false;
    core.pxCoreSetD3d7(g.opaque, true);
    if (!core.pxCoreD3d7Active(g.opaque)) return false;
    const info1 = core.gfxPxPresenterInfo(g);
    if (@enumToInt(info1.kind) != 3) return false;
    if (info1.name.len != 4 or info1.name[0] != 'd' or info1.name[1] != '3' or
        info1.name[2] != 'd' or info1.name[3] != '7') return false;
    if (!info1.caps.hardware_scale or info1.caps.hardware_scroll or
        info1.caps.glyph_cache) return false;
    core.pxCoreSetD3d7(g.opaque, false);
    const info2 = core.gfxPxPresenterInfo(g);
    return @enumToInt(info2.kind) == 0;
}

pub fn main() void {
    report("d3d7_pixel_contract", tD3d7PixelContract());

    report("memory_open_dimensions", tOpenMemory());
    report("repaint_flag_set_clear", tRepaintFlagSemantics());
    report("lut_565_anchors", tLutAnchors());
    report("key_byte_skip", tKeySkip());
    report("fill_clip_all_edges", tFillClip());
    report("blit_clip_negative_edges", tBlitClip());
    report("blit_part_source_clip", tBlitPartClip());
    report("pitch_pad_and_tight_dump", tPitchAndDump());
    report("bar_math_spec27", tBarMath());
    report("fill_span_unaligned", tFillSpanUnaligned());
    report("fill_span_clipped", tFillSpanClipped());
    report("fill_span_pitch_pad", tFillPitchPad());
    report("fill_span_640x480", tFill640x480());
    report("blit_opaque16_rowcopy", tBlitOpaque16());
    report("blit_keyed16_rowscan", tBlitKeyed16());
    report("golden_320x200_framebuffer", tGolden320x200());
    report("glyph_run_byte_equivalence", tGlyphRunEquivalence());
    report("glyph_run_counters", tGlyphRunCounters());
    report("coalesce_rects_exact", tCoalesceRects());
    report("damage_coalesce_restore_flags", tDamageCoalesceRestoreFlags());

    if (fails != 0) os.exit(1);
    io.write("px_core_test PASS\n");
}
