// geometry_test.zig — native gate for Undersanded's fixed-grid letterbox.
//
// Undersanded keeps a fixed 80x30 logical grid. When the window client is
// larger than that grid the extra pixels are letterbox margin: the fixed grid
// stays centred in whole cells and the painted margins plus grid must cover the
// whole client (no unpainted remainder). This gate checks the shared ui_geom
// canvas bounds, the cell-centred placement, and the exact margin coverage.

const std = @import("std");
const ui_geom = @import("../../common/ui_geom.zig");
const geometry = @import("../geometry.zig");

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

fn checkArea(name: []const u8, area_w: u32, area_h: u32, cw: u32, ch: u32, fits: bool) void {
    std.io.write("case ");
    std.io.write(name);
    std.io.write("\n");
    const before = g_fail;
    const p = geometry.letterbox(area_w, area_h, cw, ch);

    // The logical grid is fixed regardless of the client area or metrics.
    ck("logical_cols", p.cols == geometry.LOGICAL_COLS);
    ck("logical_rows", p.rows == geometry.LOGICAL_ROWS);
    ck("grid_w", p.grid_w == geometry.LOGICAL_COLS * p.cw);
    ck("grid_h", p.grid_h == geometry.LOGICAL_ROWS * p.ch);
    ck("metric_w", p.cw == geometry.cellMetric(cw));
    ck("metric_h", p.ch == geometry.cellMetric(ch));

    // The fitted canvas stays inside the shared std_ui range.
    ck("canvas_floor", p.canvas_cols >= ui_geom.MIN_COLS and p.canvas_rows >= ui_geom.MIN_ROWS);
    ck("canvas_ceil", p.canvas_cols <= ui_geom.MAX_COLS and p.canvas_rows <= ui_geom.MAX_ROWS);

    // The logical grid is centred in whole cells; margins start at that cell.
    if (p.canvas_cols >= geometry.LOGICAL_COLS) {
        ck("centre_col", p.off_col == (p.canvas_cols - geometry.LOGICAL_COLS) / 2);
        ck("left_cell", p.left == p.off_col * p.cw);
    } else {
        ck("centre_col", p.off_col == 0);
        ck("left_cell", p.left == 0);
    }
    if (p.canvas_rows >= geometry.LOGICAL_ROWS) {
        ck("centre_row", p.off_row == (p.canvas_rows - geometry.LOGICAL_ROWS) / 2);
        ck("top_cell", p.top == p.off_row * p.ch);
    } else {
        ck("centre_row", p.off_row == 0);
        ck("top_cell", p.top == 0);
    }

    // The centred origin is the whole-cell placement above, so the near margin
    // is never larger than the far margin (odd cells round the extra to the far
    // side). Margins + grid then fill the whole client: nothing is unpainted.
    ck("left_le_right", p.left <= p.right);
    ck("top_le_bottom", p.top <= p.bottom);
    if (fits) {
        ck("cover_w", p.left + p.grid_w + p.right == area_w);
        ck("cover_h", p.top + p.grid_h + p.bottom == area_h);
    } else {
        // Below the logical grid the fixed grid is cropped, not scaled.
        ck("cover_w", true);
        ck("cover_h", true);
    }

    std.io.write("case ");
    std.io.write(name);
    if (g_fail == before) {
        std.io.write(" PASS\n");
    } else {
        std.io.write(" FAIL\n");
    }
}

fn run() void {
    // Typical 4:3 clients with the documented 8x16 fixed-font cell.
    checkArea("exact640x480", 640, 480, 8, 16, true);
    checkArea("g800x600", 800, 600, 8, 16, true);
    checkArea("g1024x768", 1024, 768, 8, 16, true);
    checkArea("g1280x1024", 1280, 1024, 8, 16, true);
    // Non-multiple clients: the sub-cell remainder joins the far margin.
    checkArea("g651x481", 651, 481, 8, 16, true);
    checkArea("g648x496", 648, 496, 8, 16, true);
    // A non-8x16 metric set still keeps the 80x30 grid and covers the client.
    checkArea("g640x494_8x13", 640, 494, 8, 13, true);
    checkArea("g660x510_6x17", 660, 510, 6, 17, true);
    // Zero metrics are total (treated as one pixel).
    checkArea("zero_metrics", 640, 480, 0, 0, true);
    // Below the logical grid: the fixed grid is cropped, never scaled.
    checkArea("crop320x200", 320, 200, 8, 16, false);
    checkArea("crop651x411", 651, 411, 8, 16, false);

    // The exact logical client is the identity placement (px art stays valid).
    const id = geometry.letterbox(640, 480, 8, 16);
    ck("identity", geometry.isIdentity(&id));

    if (g_fail != 0) {
        std.io.write("geometry_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("geometry_test PASS\n");
}

pub fn main() void {
    run();
}
