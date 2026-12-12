// ui_geom_test.zig — native gate for the app-common UI geometry fit helper.
//
// Asserts the shared fit contract against the std_ui storage bounds: the
// sub-cell remainder is always smaller than one cell, the 80x25 floor and
// 100x40 ceiling hold, the grid fits the supplied work area, and the same
// cols/rows are accepted unchanged by std_ui.uiResize and its hit-testing.

const std = @import("std");
const std_ui = @import("std_ui.zig");
const ui_geom = @import("../ui_geom.zig");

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

fn dummyEvent(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    return false;
}

var g_empty_buf: [1]u8 = [_]u8{0};

fn onePanel(ui: *std_ui.Ui) void {
    ui.widget_count = 1;
    ui.widgets[0] = std_ui.Widget{
        .id = 1,
        .parent = 0,
        .kind = .panel,
        .dock = .fill,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 0,
        .text = "",
        .edit_buf = g_empty_buf[0..0],
        .edit_cap = 0,
        .items = undefined,
        .on_event = dummyEvent,
        .app = undefined,
    };
}

fn gridMatches(ui: *std_ui.Ui, cols: u32, rows: u32) bool {
    if (ui.cols != cols or ui.rows != rows) return false;
    var last_ok = false;
    if (std_ui.uiHitTest(ui, @intCast(i32, cols) - 1, @intCast(i32, rows) - 1)) |id| {
        last_ok = id == 1;
    }
    if (std_ui.uiHitTest(ui, @intCast(i32, cols), @intCast(i32, rows))) |id| {
        _ = id;
        return false;
    }
    return last_ok;
}

fn checkFit(name: []const u8, area_w: u32, area_h: u32, cw: u32, ch: u32, fits: bool) void {
    std.io.write("case ");
    std.io.write(name);
    std.io.write("\n");
    const g = ui_geom.uiGeomFit(area_w, area_h, cw, ch);

    ck("rem_w", g.rem_w < g.cw);
    ck("rem_h", g.rem_h < g.ch);
    ck("floor", g.cols >= ui_geom.MIN_COLS and g.rows >= ui_geom.MIN_ROWS);
    ck("ceil", g.cols <= ui_geom.MAX_COLS and g.rows <= ui_geom.MAX_ROWS);
    if (fits) {
        ck("fit", g.cols * g.cw <= area_w and g.rows * g.ch <= area_h);
    } else {
        ck("fit", true);
    }

    // PAL derives cells as client_pixels / cell_metrics. Sizing the client to
    // cols*cw by rows*ch must recover exactly the fit grid.
    const client_w = g.cols * g.cw;
    const client_h = g.rows * g.ch;
    ck("pal_grid", client_w / g.cw == g.cols and client_h / g.ch == g.rows);

    // std_ui.uiResize must accept the fit grid unchanged, and layout/hit-test
    // must use that same cols/rows (bottom-right cell owns, one past does not).
    var ui: std_ui.Ui = undefined;
    onePanel(&ui);
    std_ui.uiResize(&ui, g.cols, g.rows);
    std_ui.uiLayout(&ui);
    ck("ui_grid", gridMatches(&ui, g.cols, g.rows));
}

fn run() void {
    // Typical 4:3 work areas with the documented 8x16 fixed-font cell.
    checkFit("g640x480", 640, 480, 8, 16, true);
    checkFit("g800x600", 800, 600, 8, 16, true);
    checkFit("g800x640", 800, 640, 8, 16, true);
    checkFit("g1024x768", 1024, 768, 8, 16, true);
    checkFit("g1280x1024", 1280, 1024, 8, 16, true);
    // Non-multiple area: the remainder stays below one cell and the grid fits.
    checkFit("g651x411", 651, 411, 8, 16, true);
    // A non-8x16 metric set still fits and stays within the UI bounds.
    checkFit("g1024x768_6x13", 1024, 768, 6, 13, true);
    // Zero metrics are total (treated as one pixel).
    checkFit("g640x480_zero", 640, 480, 0, 0, true);
    // Below the 80x25 floor: the floor wins even though the area is smaller.
    checkFit("g320x200_floor", 320, 200, 8, 16, false);

    // The resize clamp accepts exactly the same range the fit helper emits.
    var ui: std_ui.Ui = undefined;
    onePanel(&ui);
    std_ui.uiResize(&ui, 40, 10);
    ck("ui_clamp_floor", ui.cols == ui_geom.MIN_COLS and ui.rows == ui_geom.MIN_ROWS);
    std_ui.uiResize(&ui, 200, 100);
    ck("ui_clamp_ceil", ui.cols == ui_geom.MAX_COLS and ui.rows == ui_geom.MAX_ROWS);

    if (g_fail != 0) {
        std.io.write("ui_geom_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("ui_geom_test ok\n");
}

pub fn main() void {
    run();
}
