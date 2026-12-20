// image_select.zig — shared pure JPEG/PNG selection arithmetic (P5-P1 29A).
//
// Only the arithmetic that z98view and z98wall apply identically lives here:
// ceil-scaled dimensions, the fitCrop compose-scratch byte count for the FIT and
// FILL modes, and the scaled max-pixel test. The ordered scale search, caps,
// scratch budgets, logs, and failure text stay app-local. These functions
// allocate nothing and read no state.
//
// composeScratchBytes mirrors fitCrop's first (horizontal) pass: boxH and
// bilinearH both allocate nw * src_h * 4 in the fit scratch arena. FIT clamps
// each axis to at least 1; FILL clamps to at least dw/dh. A copy (nw/nh equal
// to the source) allocates nothing and returns 0.
//
// Z98 subset only; direct imports.

const std_image = @import("std_image.zig");

pub fn scaledDims(src_w: i32, src_h: i32, denom: i32) std_image.Dim {
    return .{
        .w = (src_w + denom - 1) / denom,
        .h = (src_h + denom - 1) / denom,
    };
}

pub fn composeScratchBytes(src_w: i32, src_h: i32, dw: i32, dh: i32,
    fit_mode: bool) i64 {
    const lhs: i64 = @intCast(i64, src_w) * @intCast(i64, dh);
    const rhs: i64 = @intCast(i64, src_h) * @intCast(i64, dw);
    var nw: i32 = 0;
    var nh: i32 = 0;
    if (fit_mode) {
        if (lhs > rhs) {
            nw = dw;
            nh = @intCast(i32, (@intCast(i64, src_h) * @intCast(i64, dw)) / @intCast(i64, src_w));
        } else {
            nh = dh;
            nw = @intCast(i32, (@intCast(i64, src_w) * @intCast(i64, dh)) / @intCast(i64, src_h));
        }
        if (nw < 1) nw = 1;
        if (nh < 1) nh = 1;
    } else {
        if (lhs > rhs) {
            nh = dh;
            nw = @intCast(i32, (@intCast(i64, src_w) * @intCast(i64, dh)) / @intCast(i64, src_h));
        } else {
            nw = dw;
            nh = @intCast(i32, (@intCast(i64, src_h) * @intCast(i64, dw)) / @intCast(i64, src_w));
        }
        if (nw < dw) nw = dw;
        if (nh < dh) nh = dh;
    }
    if (nw == src_w and nh == src_h) return 0;
    return @intCast(i64, nw) * @intCast(i64, src_h) * 4;
}

pub fn jpegMaxPixelsOk(src_w: i32, src_h: i32, denom: i32, max_px: i32) bool {
    const d = scaledDims(src_w, src_h, denom);
    const out_px: i64 = @intCast(i64, d.w) * @intCast(i64, d.h);
    return out_px <= @intCast(i64, max_px);
}
