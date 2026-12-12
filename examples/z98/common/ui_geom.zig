// ui_geom.zig — app-common client geometry fit for the shared std_ui grid.
//
// A UI app opens a window on a work area, derives its cell grid from the real
// fixed-font metrics (std_gfx.gfxCharSize), and then must use the same grid in
// the window/PAL resize path, std_ui, and hit-testing. uiGeomFit is the single
// place that turns a pixel work area into that grid.
//
// The usable grid is capped at std_ui's storage ceiling (100x40) and floored at
// its absolute minimum (80x25), so the fit helper and std_ui.uiResize accept
// exactly the same range. `rem_w`/`rem_h` are the sub-cell pixel remainder of
// the provided area (always less than one cell); callers that need to centre a
// capped grid can compute the margin from the work area and cols*cw/rows*ch.

const std_ui = @import("std_ui.zig");

pub const MIN_COLS: u32 = std_ui.RESIZE_MIN_COLS;
pub const MIN_ROWS: u32 = std_ui.RESIZE_MIN_ROWS;
pub const MAX_COLS: u32 = std_ui.RESIZE_MAX_COLS;
pub const MAX_ROWS: u32 = std_ui.RESIZE_MAX_ROWS;

pub const Geom = struct {
    cols: u32,
    rows: u32,
    cw: u32,
    ch: u32,
    rem_w: u32,
    rem_h: u32,
};

// Fit a cell grid into a pixel area (a client area or a work area). Zero cell
// metrics are treated as one pixel so the division is total. The floor wins
// when the area is smaller than 80x25 cells: callers below the UI minimum get
// the absolute floor, matching std_ui.uiResize.
pub fn uiGeomFit(area_w: u32, area_h: u32, cw: u32, ch: u32) Geom {
    const ecw: u32 = if (cw == 0) 1 else cw;
    const ech: u32 = if (ch == 0) 1 else ch;

    var cols: u32 = area_w / ecw;
    var rows: u32 = area_h / ech;
    if (cols > MAX_COLS) cols = MAX_COLS;
    if (rows > MAX_ROWS) rows = MAX_ROWS;
    if (cols < MIN_COLS) cols = MIN_COLS;
    if (rows < MIN_ROWS) rows = MIN_ROWS;

    return Geom{
        .cols = cols,
        .rows = rows,
        .cw = ecw,
        .ch = ech,
        .rem_w = area_w % ecw,
        .rem_h = area_h % ech,
    };
}

// Fit a saved grid into a work area: never exceed what the work area can show,
// but honor a smaller persisted grid. The selected grid is re-fitted through
// uiGeomFit so the floor/ceiling and zero-metric handling stay identical.
pub fn uiGeomFitSaved(area_w: u32, area_h: u32, cw: u32, ch: u32, saved_cols: u32, saved_rows: u32) Geom {
    const ecw: u32 = if (cw == 0) 1 else cw;
    const ech: u32 = if (ch == 0) 1 else ch;
    const fit = uiGeomFit(area_w, area_h, ecw, ech);
    var cols = saved_cols;
    var rows = saved_rows;
    if (cols > fit.cols) cols = fit.cols;
    if (rows > fit.rows) rows = fit.rows;
    return uiGeomFit(cols * ecw, rows * ech, ecw, ech);
}
