// geometry.zig — UNDERSANDED fixed-logical-grid letterbox placement.
//
// Undersanded renders a fixed 80x30 ASCII grid (and its 640x480 art frame).
// The shared app-common ui_geom helper fits a cell grid to a pixel work area;
// here the grid is fixed, so the leftover pixels are letterbox margin. The
// fixed grid stays centred in whole cells and the painted margins plus grid
// cover the whole client, so a full-surface gfxClear never leaves an unpainted
// remainder. The window client is sized from the fitted grid, not hard-coded
// pixels, so the real fixed-font metrics always agree with the grid.

const ui_geom = @import("../common/ui_geom.zig");

pub const LOGICAL_COLS: u32 = 80;
pub const LOGICAL_ROWS: u32 = 30;

pub const Placement = struct {
    cols: u32, // fixed logical cols (80)
    rows: u32, // fixed logical rows (30)
    cw: u32,
    ch: u32,
    grid_w: u32, // cols*cw
    grid_h: u32, // rows*ch
    left: u32, // painted margin, pixels
    right: u32,
    top: u32,
    bottom: u32,
    x: u32, // top-left origin of the logical grid (== left)
    y: u32, // (== top)
    off_col: u32, // x / cw
    off_row: u32, // y / ch
    canvas_cols: u32, // fitted canvas cols (>= logical when the client fits)
    canvas_rows: u32,
};

// Zero cell metrics are treated as one pixel so the division is total.
pub fn cellMetric(m: u32) u32 {
    if (m == 0) return 1;
    return m;
}

// Fit the fixed logical grid into a client/work area. The fitted canvas comes
// from ui_geom (80x25 floor, 100x40 ceiling); the logical grid is then centred
// in whole cells and any sub-cell remainder joins the far margin so margins +
// grid equal the area exactly.
pub fn letterbox(area_w: u32, area_h: u32, cw: u32, ch: u32) Placement {
    const ecw: u32 = cellMetric(cw);
    const ech: u32 = cellMetric(ch);
    const fit = ui_geom.uiGeomFit(area_w, area_h, ecw, ech);

    // Validate the fixed grid through the same helper so out-of-range metrics
    // still yield exactly 80x30 (the helper's floor/cap cannot change it here).
    const logical = ui_geom.uiGeomFit(LOGICAL_COLS * ecw, LOGICAL_ROWS * ech, ecw, ech);
    const gw: u32 = logical.cols * ecw;
    const gh: u32 = logical.rows * ech;

    // Canvas pixels actually covered by the fitted grid; clamp to the area so a
    // below-floor client cannot underflow the remainder arithmetic.
    var canvas_w: u32 = fit.cols * ecw;
    var canvas_h: u32 = fit.rows * ech;
    if (canvas_w > area_w) canvas_w = area_w;
    if (canvas_h > area_h) canvas_h = area_h;

    var off_col: u32 = 0;
    var off_row: u32 = 0;
    if (fit.cols > logical.cols) off_col = (fit.cols - logical.cols) / 2;
    if (fit.rows > logical.rows) off_row = (fit.rows - logical.rows) / 2;

    const x: u32 = off_col * ecw;
    const y: u32 = off_row * ech;
    var right: u32 = 0;
    var bottom: u32 = 0;
    if (canvas_w > gw + x) right = canvas_w - gw - x;
    if (canvas_h > gh + y) bottom = canvas_h - gh - y;
    right += area_w - canvas_w;
    bottom += area_h - canvas_h;

    return Placement{
        .cols = logical.cols,
        .rows = logical.rows,
        .cw = ecw,
        .ch = ech,
        .grid_w = gw,
        .grid_h = gh,
        .left = x,
        .right = right,
        .top = y,
        .bottom = bottom,
        .x = x,
        .y = y,
        .off_col = off_col,
        .off_row = off_row,
        .canvas_cols = fit.cols,
        .canvas_rows = fit.rows,
    };
}

// The exact logical client: the fixed grid fills it with zero margin, so the
// fixed 640x480 px art frame can be presented unchanged.
pub fn isIdentity(p: *const Placement) bool {
    return p.cols == p.canvas_cols and p.rows == p.canvas_rows
        and p.left == 0 and p.right == 0
        and p.top == 0 and p.bottom == 0;
}
