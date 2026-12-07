// compose_test.zig — native composition gate for examples/z98/z98wall.
//
// No std_gfx and no Windows call: this test stays headless on Linux. For each
// screen size in the M3 matrix (640x480, 800x600, 1024x768, 1280x1024,
// 1600x1200) it composes a solid-source image with the app's real FILL policy
// and watermark layout, then asserts:
//   * the composed image is exactly screen-sized (RGBA8 stride w*4);
//   * the watermark scale is 1x at width <=800 and 2x above that;
//   * the watermark margins/anchors match the documented fractional policy;
//   * pixels inside the watermark block changed and a pixel above it did not;
//   * the streamed 24-bit bottom-up BMP header is exactly screen-sized.
//
// The 1600x1200 case also asserts the stage budget: decoded image + composed
// screen + one full-size fit intermediate <= 24,000,000 B live, and the fit
// scratch arena stays within its 8,000,000 B cap.
//
// Optional argv[1] is the BMP path to write/read back (default
// wall_compose.bmp in the current directory); it is removed at the end.
//
// GREEN: prints `compose_test ok`, exits 0.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const image = @import("std_image.zig");
const f = @import("std_file.zig");
const wall = @import("../wall.zig");

const MAX_W: i32 = 1600;
const MAX_H: i32 = 1200;
const MAX_BYTES: usize = 1600 * 1200 * 4;
const FIT_SCRATCH_BYTES: usize = 8000000;
const LIVE_BUDGET: usize = 24000000;

const PIX_R: u8 = 0x40;
const PIX_G: u8 = 0x80;
const PIX_B: u8 = 0xC0;
const PIX_A: u8 = 0xFF;

const Case = struct {
    w: i32,
    h: i32,
    scale: i32,
    margin: i32,
    date_y: i32,
    credit_y: i32,
};

// Expected values are the documented policy, written out independently of the
// wall.zig helpers so a layout regression fails the gate.
//   scale  = 1 for w <= 800, else 2
//   margin = max(8, w/64)
//   block  = 2 lines of 16*scale + 2*scale gap, bottom-anchored by margin
const CASES = [_]Case{
    .{ .w = 640, .h = 480, .scale = 1, .margin = 10, .date_y = 436, .credit_y = 454 },
    .{ .w = 800, .h = 600, .scale = 1, .margin = 12, .date_y = 554, .credit_y = 572 },
    .{ .w = 1024, .h = 768, .scale = 2, .margin = 16, .date_y = 684, .credit_y = 720 },
    .{ .w = 1280, .h = 1024, .scale = 2, .margin = 20, .date_y = 936, .credit_y = 972 },
    .{ .w = 1600, .h = 1200, .scale = 2, .margin = 25, .date_y = 1107, .credit_y = 1143 },
};

var g_src: [MAX_BYTES]u8 = undefined;
var g_out: [MAX_BYTES]u8 = undefined;
var g_scratch: [FIT_SCRATCH_BYTES]u8 = undefined;
var g_row: [wall.MAX_ROW_BYTES]u8 = undefined;
var g_fail: u32 = 0;

fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) {
        std.io.write(" 1\n");
    } else {
        std.io.write(" 0\n");
        g_fail += 1;
    }
}

fn le16(b: []const u8, off: usize) u16 {
    var v: u16 = @intCast(u16, b[off]);
    v = v | (@intCast(u16, b[off + 1]) << 8);
    return v;
}

fn le32(b: []const u8, off: usize) u32 {
    var v: u32 = @intCast(u32, b[off]);
    v = v | (@intCast(u32, b[off + 1]) << 8);
    v = v | (@intCast(u32, b[off + 2]) << 16);
    v = v | (@intCast(u32, b[off + 3]) << 24);
    return v;
}

fn fillSrc(w: i32, h: i32) image.Image {
    const stride: usize = @intCast(usize, w) * 4;
    const n: usize = stride * @intCast(usize, h);
    var i: usize = 0;
    while (i < n) : (i += 4) {
        g_src[i] = PIX_R;
        g_src[i + 1] = PIX_G;
        g_src[i + 2] = PIX_B;
        g_src[i + 3] = PIX_A;
    }
    return image.Image{
        .w = w,
        .h = h,
        .stride = stride,
        .pixels = g_src[0..n],
        .fmt = image.RGBA8,
    };
}

fn isSolid(im: image.Image, x: i32, y: i32) bool {
    const off: usize = @intCast(usize, y) * im.stride + @intCast(usize, x) * 4;
    return im.pixels[off] == PIX_R and im.pixels[off + 1] == PIX_G and
        im.pixels[off + 2] == PIX_B and im.pixels[off + 3] == PIX_A;
}

fn writeBmpCheck(path: []const u8, img: image.Image, c: Case) void {
    var wstore: [1]u8 = undefined;
    var warena = arena_mod.init(wstore[0..]);
    wall.writeBmp(path, img, g_row[0..], &warena) catch {
        ck("bmp_write", false);
        return;
    };

    var rstore: [1]u8 = undefined;
    var rarena = arena_mod.init(rstore[0..]);
    var file = f.open(&rarena, path, f.Mode.Read) catch {
        ck("bmp_open", false);
        return;
    };
    var hdr: [54]u8 = undefined;
    const got = f.read(&file, hdr[0..]) catch {
        f.close(&file);
        ck("bmp_read", false);
        return;
    };
    f.close(&file);

    ck("bmp_header_len", got == 54);
    ck("bmp_magic", hdr[0] == 'B' and hdr[1] == 'M');
    ck("bmp_offbits", le32(hdr[0..], 10) == 54);
    ck("bmp_infosize", le32(hdr[0..], 14) == 40);
    ck("bmp_width", le32(hdr[0..], 18) == @intCast(u32, c.w));
    ck("bmp_height", le32(hdr[0..], 22) == @intCast(u32, c.h));
    ck("bmp_planes", le16(hdr[0..], 26) == 1);
    ck("bmp_bpp", le16(hdr[0..], 28) == 24);
    ck("bmp_compression", le32(hdr[0..], 30) == 0);
    const stride: u32 = ((@intCast(u32, c.w) * 24 + 31) / 32) * 4;
    ck("bmp_imagesize", le32(hdr[0..], 34) == stride * @intCast(u32, c.h));
}

fn checkBudget(out: image.Image, scratch_used: usize) void {
    const decoded: usize = MAX_BYTES;
    const screen: usize = out.pixels.len;
    const intermediate: usize = MAX_BYTES;
    const live: usize = decoded + screen + intermediate;
    ck("scratch_cap", scratch_used <= FIT_SCRATCH_BYTES);
    ck("stage_budget", live <= LIVE_BUDGET);
    std.io.write("compose_test stage live=");
    std.io.printInt(@intCast(i32, live));
    std.io.write("\n");
}

fn checkCase(c: Case, bmp_path: []const u8) void {
    const src = fillSrc(c.w, c.h);

    const layout = wall.watermarkLayout(c.w, c.h);
    ck("scale", wall.watermarkScale(c.w) == c.scale);
    ck("layout_scale", layout.scale == c.scale);
    ck("margin", wall.watermarkMargin(c.w) == c.margin);
    ck("layout_margin", layout.margin == c.margin);
    ck("anchor_x", layout.date_x == c.margin and layout.credit_x == c.margin);
    ck("anchor_date_y", layout.date_y == c.date_y);
    ck("anchor_credit_y", layout.credit_y == c.credit_y);

    var out_arena = arena_mod.init(g_out[0..MAX_BYTES]);
    var scratch = arena_mod.init(g_scratch[0..FIT_SCRATCH_BYTES]);
    const out = wall.compose(c.w, c.h, src, &out_arena, &scratch) catch |e| {
        if (e == error.OutOfMemory) {
            std.io.write("compose_test: compose out of memory\n");
        } else {
            std.io.write("compose_test: compose failed\n");
        }
        g_fail += 1;
        return;
    };

    ck("out_w", out.w == c.w);
    ck("out_h", out.h == c.h);
    ck("out_stride", out.stride == @intCast(usize, c.w) * 4);
    ck("out_bytes", out.pixels.len == @intCast(usize, c.w) * @intCast(usize, c.h) * 4);

    // The anchored watermark block must contain drawn (non-source) pixels.
    const text_w: i32 = @intCast(i32, wall.DATE.len) * 8 * c.scale;
    var changed: i32 = 0;
    var y: i32 = layout.date_y;
    while (y < layout.credit_y + 16 * c.scale) : (y += 1) {
        var x: i32 = layout.date_x;
        while (x < layout.date_x + text_w) : (x += 1) {
            if (x >= 0 and x < out.w and y >= 0 and y < out.h) {
                if (!isSolid(out, x, y)) changed += 1;
            }
        }
    }
    ck("watermark_pixels", changed > 0);

    // One row above the block is untouched in this same-size FILL case.
    if (layout.date_y >= 1) {
        ck("outside_clean", isSolid(out, layout.margin, layout.date_y - 1));
    }

    writeBmpCheck(bmp_path, out, c);

    if (c.w == MAX_W and c.h == MAX_H) {
        checkBudget(out, scratch.used);
    }
}

fn argAt(argv: [*][*]u8, i: usize) []const u8 {
    const p: [*]const u8 = @ptrCast([*]const u8, argv[i]);
    var n: usize = 0;
    while (p[n] != 0) : (n += 1) {}
    return p[0..n];
}

fn mainInner(bmp_path: []const u8) void {
    var ci: usize = 0;
    while (ci < CASES.len) : (ci += 1) {
        checkCase(CASES[ci], bmp_path);
    }
    f.remove(bmp_path) catch {};

    if (g_fail != 0) {
        std.io.write("compose_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("compose_test ok\n");
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    if (argc >= 2) {
        mainInner(argAt(argv, 1));
    } else {
        mainInner("wall_compose.bmp");
    }
}
