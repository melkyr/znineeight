// budget_test.zig — native stage-budget check for examples/z98/z98view.
//
// Builds a 1600x1200 RGBA image, fits it into a separate output arena with an
// 8,000,000 B scratch arena, and asserts:
//   * the fitted output geometry/content;
//   * scratch.used <= 8,000,000 B (one full-size intermediate);
//   * total live image-pipeline bytes <= 24,000,000 B.
//
// No std_gfx import: this test stays headless on Linux. A 1600x1200 source is
// the largest window the app presents (2,000,000-pixel decode cap); the fit
// destination is the 1024x768 acceptance resolution, so the horizontal box
// pass really consumes scratch.
//
// GREEN: prints `budget_test ok`, exits 0.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const image = @import("std_image.zig");

const SRC_W: i32 = 1600;
const SRC_H: i32 = 1200;
const SRC_STRIDE: usize = 6400;
const SRC_BYTES: usize = 7680000;

const DW: i32 = 1024;
const DH: i32 = 768;
const OUT_BYTES: usize = 3145728;

const SCRATCH_BYTES: usize = 8000000;
const LIVE_BUDGET: usize = 24000000;

// Source is a solid RGBA colour so a correct resample reproduces it exactly.
const PIX_R: u8 = 0x40;
const PIX_G: u8 = 0x80;
const PIX_B: u8 = 0xC0;
const PIX_A: u8 = 0xFF;

var g_src: [SRC_BYTES]u8 = undefined;
var g_out: [OUT_BYTES]u8 = undefined;
var g_scratch: [SCRATCH_BYTES]u8 = undefined;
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

fn pixelEq(im: image.Image, x: i32, y: i32,
    r: u8, g: u8, b: u8, a: u8) bool {
    const off: usize = @intCast(usize, y) * im.stride + @intCast(usize, x) * 4;
    return im.pixels[off] == r and im.pixels[off + 1] == g and
        im.pixels[off + 2] == b and im.pixels[off + 3] == a;
}

fn failFit(oom: bool) image.Image {
    if (oom) {
        std.io.write("budget_test: fit out of memory\n");
    } else {
        std.io.write("budget_test: fit failed\n");
    }
    @panic("budget_test fit failed");
}

pub fn main() void {
    var i: usize = 0;
    while (i < SRC_BYTES) : (i += 4) {
        g_src[i] = PIX_R;
        g_src[i + 1] = PIX_G;
        g_src[i + 2] = PIX_B;
        g_src[i + 3] = PIX_A;
    }

    const src = image.Image{
        .w = SRC_W,
        .h = SRC_H,
        .stride = SRC_STRIDE,
        .pixels = g_src[0..SRC_BYTES],
        .fmt = image.RGBA8,
    };

    var out_arena = arena_mod.init(g_out[0..OUT_BYTES]);
    var scratch = arena_mod.init(g_scratch[0..SCRATCH_BYTES]);

    const out = image.fitCrop(src, DW, DH, image.FIT,
        &out_arena, &scratch) catch |e| failFit(e == error.OutOfMemory);

    ck("out_w", out.w == DW);
    ck("out_h", out.h == DH);
    ck("out_stride", out.stride == @intCast(usize, DW) * 4);
    ck("out_bytes", out.pixels.len == OUT_BYTES);
    ck("out_center", pixelEq(out, DW / 2, DH / 2,
        PIX_R, PIX_G, PIX_B, PIX_A));
    ck("out_corner", pixelEq(out, 0, 0, PIX_R, PIX_G, PIX_B, PIX_A));

    const live: usize = SRC_BYTES + out.pixels.len + SCRATCH_BYTES;
    ck("scratch_used", scratch.used <= SCRATCH_BYTES);
    ck("live_budget", live <= LIVE_BUDGET);

    std.io.write("budget_test: scratch=");
    std.io.printInt(@intCast(i32, scratch.used));
    std.io.write(" live=");
    std.io.printInt(@intCast(i32, live));
    std.io.write("\n");

    if (g_fail != 0) {
        std.io.write("budget_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("budget_test ok\n");
}
