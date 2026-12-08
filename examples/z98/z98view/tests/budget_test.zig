// budget_test.zig — native stage-budget check for examples/z98/z98view.
//
// Builds a 1600x1200 RGBA image, fits it into a separate output arena with an
// 8,000,000 B scratch arena, and asserts:
//   * the fitted output geometry/content;
//   * scratch.used <= 8,000,000 B (one full-size intermediate);
//   * total live image-pipeline bytes <= 24,000,000 B.
// Then exercises the scaled path: the 1000x750 output of a 4000x3000 JPEG at
// 1/4 is compose-upscaled to 1600x1200 and checked against the same scratch
// and live budgets, plus the decode-phase ceiling (10 MB source + scaled image
// + 6 MB JPEG scratch).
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

// 4000x3000 JPEG at 1/4 -> 1000x750 scaled decode, compose-upscaled to
// 1600x1200.
const SCALED_W: i32 = 1000;
const SCALED_H: i32 = 750;
const SCALED_STRIDE: usize = 4000;
const SCALED_BYTES: usize = 3000000;
const DW2: i32 = 1600;
const DH2: i32 = 1200;
const OUT2_BYTES: usize = 7680000;
const SOURCE_CAP: usize = 10000000;
const SCRATCH_JPEG_BYTES: usize = 6000000;

const SCRATCH_BYTES: usize = 8000000;
const LIVE_BUDGET: usize = 24000000;

// Source is a solid RGBA colour so a correct resample reproduces it exactly.
const PIX_R: u8 = 0x40;
const PIX_G: u8 = 0x80;
const PIX_B: u8 = 0xC0;
const PIX_A: u8 = 0xFF;

var g_src: [SRC_BYTES]u8 = undefined;
var g_out: [OUT_BYTES]u8 = undefined;
var g_out_scaled: [OUT2_BYTES]u8 = undefined;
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

    // Scaled 1/4 decode (1000x750) compose-upscaled to 1600x1200. The decode
    // phase holds source <=10 MB + scaled image + 6 MB JPEG scratch; the
    // compose phase holds scaled image + output + 8 MB fit scratch.
    const scaled = image.Image{
        .w = SCALED_W,
        .h = SCALED_H,
        .stride = SCALED_STRIDE,
        .pixels = g_src[0..SCALED_BYTES],
        .fmt = image.RGBA8,
    };
    var out2_arena = arena_mod.init(g_out_scaled[0..OUT2_BYTES]);
    var scratch2 = arena_mod.init(g_scratch[0..SCRATCH_BYTES]);
    const out2 = image.fitCrop(scaled, DW2, DH2, image.FIT,
        &out2_arena, &scratch2) catch |e| failFit(e == error.OutOfMemory);

    ck("scaled_out_w", out2.w == DW2);
    ck("scaled_out_h", out2.h == DH2);
    ck("scaled_out_stride", out2.stride == @intCast(usize, DW2) * 4);
    ck("scaled_out_bytes", out2.pixels.len == OUT2_BYTES);
    ck("scaled_out_center", pixelEq(out2, DW2 / 2, DH2 / 2,
        PIX_R, PIX_G, PIX_B, PIX_A));
    ck("scaled_scratch_used", scratch2.used <= SCRATCH_BYTES);

    const decode_live: usize = SOURCE_CAP + SCALED_BYTES + SCRATCH_JPEG_BYTES;
    const compose_live: usize = SCALED_BYTES + out2.pixels.len + SCRATCH_BYTES;
    ck("scaled_decode_budget", decode_live <= LIVE_BUDGET);
    ck("scaled_compose_budget", compose_live <= LIVE_BUDGET);

    std.io.write("budget_test: scaled_scratch=");
    std.io.printInt(@intCast(i32, scratch2.used));
    std.io.write(" decode_live=");
    std.io.printInt(@intCast(i32, decode_live));
    std.io.write(" compose_live=");
    std.io.printInt(@intCast(i32, compose_live));
    std.io.write("\n");

    if (g_fail != 0) {
        std.io.write("budget_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("budget_test ok\n");
}
