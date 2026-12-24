// win_m4d_gfx_scroll_xmod — gfx cell scroll evidence (P5-M4D Task 5).
//
// Windows cross fixture. It exercises, in one process:
//   1. memory-mode gfxScroll shifts cells by +1 and -1 (gfxDumpGrid);
//   2. a GDI windowed open at 100x40 is 800x640 and its resize path keeps the
//      client/back buffer coherent (no pollEvent clipping);
//   3. the GDI windowed gfxScroll succeeds and gfxDumpGrid matches the shifted
//      cells;
//   4. the test-only Z98_GFX_FORCE_DDRAW=1 path selects DirectDraw and
//      gfxScroll returns false without touching the cell grid.
//
// The fixture sets the existing Z98_GFX_SOFTWARE=1 test switch to select GDI
// and the new Z98_GFX_FORCE_DDRAW=1 test switch to select DirectDraw, using a
// fixture-local SetEnvironmentVariableA declaration (not a new stdlib owner).
//
// Not pinned in scripts/stdlib/expected_dirs.txt; this is a Windows-only cross
// fixture, like the other win_* repros.
const gfx = @import("std_gfx.zig");
const cell = @import("std_cell.zig");
const present = @import("std_present.zig");
const io = @import("std_io.zig");

pub extern "stdcall" fn SetEnvironmentVariableA(name: [*]const u8, value: [*]const u8) i32;

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn setEnv(name: []const u8, value: []const u8) void {
    var nb: [48]u8 = undefined;
    var vb: [16]u8 = undefined;
    if (name.len >= nb.len or value.len >= vb.len) @panic("env name/value");
    var i: usize = 0;
    while (i < name.len) : (i += 1) nb[i] = name[i];
    nb[name.len] = 0;
    i = 0;
    while (i < value.len) : (i += 1) vb[i] = value[i];
    vb[value.len] = 0;
    if (SetEnvironmentVariableA(@ptrCast([*]const u8, &nb[0]),
        @ptrCast([*]const u8, &vb[0])) == 0) {
        @panic("SetEnvironmentVariableA");
    }
}

fn expectGrid(g: *gfx.Gfx, want: []const u8, what: []const u8) void {
    const got = gfx.gfxDumpGrid(g);
    if (!eq(got, want)) {
        io.write("FAIL ");
        io.write(what);
        io.write("\ngot:\n");
        io.write(got);
        io.write("want:\n");
        io.write(want);
        @panic(what);
    }
}

fn fill4(g: *gfx.Gfx) void {
    gfx.gfxClear(g, 0);
    gfx.gfxDrawText(g, 0, 0, "AAAA", 2, 0);
    gfx.gfxDrawText(g, 0, 1, "BBBB", 2, 0);
    gfx.gfxDrawText(g, 0, 2, "CCCC", 2, 0);
    gfx.gfxDrawText(g, 0, 3, "DDDD", 2, 0);
}

fn fillRows(g: *gfx.Gfx) void {
    gfx.gfxClear(g, 0);
    gfx.gfxDrawText(g, 0, 0, "row0", 2, 0);
    gfx.gfxDrawText(g, 0, 1, "row1", 2, 0);
    gfx.gfxDrawText(g, 0, 2, "row2", 2, 0);
    gfx.gfxDrawText(g, 0, 3, "row3", 2, 0);
}

fn pumpResize(g: *gfx.Gfx, cols: u32, rows: u32) void {
    var i: u32 = 0;
    while (i < 64) : (i += 1) {
        var ev: gfx.Event = undefined;
        if (!gfx.gfxPollEvent(g, &ev)) break;
        if (ev.kind == .resize) {
            if (ev.cols != cols or ev.rows != rows) @panic("resize dims");
            return;
        }
    }
    @panic("resize event missing");
}

fn memScroll() void {
    const gi = gfx.gfxOpenMemory(4, 4) catch @panic("mem open");

    fill4(gi);
    if (!gfx.gfxScroll(gi, 0, 0, 4, 4, 1)) @panic("mem scroll +1");
    expectGrid(gi, "\nAAAA\nBBBB\nCCCC\n", "mem +1");

    fill4(gi);
    if (!gfx.gfxScroll(gi, 0, 0, 4, 4, -1)) @panic("mem scroll -1");
    expectGrid(gi, "BBBB\nCCCC\nDDDD\n\n", "mem -1");

    gfx.gfxClose(gi);
    io.write("mem scroll ok\n");
}

fn gdiSizing() void {
    const g = gfx.gfxOpen("gfx scroll gdi size", 100, 40) catch @panic("gdi size open");
    const st = gfx.gfxNativeState(g);
    if (st.backend != 2) @panic("gdi size backend");
    var bw: u32 = 0;
    var bh: u32 = 0;
    gfx.gfxBufferSize(g, &bw, &bh);
    if (bw != 800 or bh != 640) @panic("gdi size buffer");
    if (st.last_client_w != 800 or st.last_client_h != 640) @panic("gdi size client");
    if (st.bufw != 800 or st.bufh != 640) @panic("gdi size back");

    if (!gfx.gfxTestResize(g, 80, 25)) @panic("gdi resize 80x25");
    pumpResize(g, 80, 25);
    gfx.gfxBufferSize(g, &bw, &bh);
    if (bw != 640 or bh != 400) @panic("gdi resize 80x25 buffer");
    if (st.last_client_w != 640 or st.last_client_h != 400) @panic("gdi resize 80x25 client");

    if (!gfx.gfxTestResize(g, 100, 40)) @panic("gdi resize 100x40");
    pumpResize(g, 100, 40);
    gfx.gfxBufferSize(g, &bw, &bh);
    if (bw != 800 or bh != 640) @panic("gdi resize 100x40 buffer");
    if (st.last_client_w != 800 or st.last_client_h != 640) @panic("gdi resize 100x40 client");
    if (st.bufw != 800 or st.bufh != 640) @panic("gdi resize 100x40 back");

    gfx.gfxClose(g);
    io.write("gdi size ok\n");
}

fn gdiScroll() void {
    const g = gfx.gfxOpen("gfx scroll gdi", 8, 4) catch @panic("gdi scroll open");
    if (gfx.gfxNativeState(g).backend != 2) @panic("gdi scroll backend");

    fillRows(g);
    if (!gfx.gfxScroll(g, 0, 0, 8, 4, 1)) @panic("gdi scroll");
    expectGrid(g, "\nrow0\nrow1\nrow2\n", "gdi grid");

    gfx.gfxClose(g);
    io.write("gdi scroll ok\n");
}

fn sharedCellCheck() void {
    var front: [8]cell.Cell = undefined;
    var back: [8]cell.Cell = undefined;
    var surf: cell.Surface = undefined;
    if (!cell.surfaceInit(&surf, front[0..], back[0..], 8, 1)) {
        @panic("surfaceInit");
    }
    cell.surfaceClear(&surf, 0);
    cell.surfaceDrawText(&surf, 0, 0, "MEM", 14, 0);
    const g = gfx.gfxOpenMemory(8, 1) catch @panic("shared mem open");
    const info = gfx.gfxPresenterInfo(g);
    if (@enumToInt(info.kind) != 0 or !eq(info.name, "memory")) {
        @panic("shared presenter info");
    }
    if (!gfx.gfxPresentCells(g, &surf)) @panic("shared present");
    var st: present.PresenterStats = undefined;
    gfx.gfxPresenterStats(g, &st);
    if (st.presents != 1 or st.changed_cells != 3 or st.cell_runs != 1) {
        @panic("shared presenter stats");
    }
    io.write("gfx presenter=memory presents=1 cells=3 runs=1\n");
    gfx.gfxClose(g);
}

fn ddrawScroll() void {
    const g = gfx.gfxOpen("gfx scroll ddraw", 8, 4) catch @panic("ddraw open");
    if (gfx.gfxNativeState(g).backend != 1) @panic("ddraw backend");

    fillRows(g);
    if (gfx.gfxScroll(g, 0, 0, 8, 4, 1)) @panic("ddraw scroll returned true");
    expectGrid(g, "row0\nrow1\nrow2\nrow3\n", "ddraw grid unchanged");

    gfx.gfxClose(g);
    io.write("ddraw scroll false ok\n");
}

pub fn main() void {
    memScroll();

    setEnv("Z98_GFX_SOFTWARE", "1");
    setEnv("Z98_GFX_FORCE_DDRAW", "0");
    gdiSizing();
    gdiScroll();

    setEnv("Z98_GFX_SOFTWARE", "0");
    setEnv("Z98_GFX_FORCE_DDRAW", "1");
    ddrawScroll();

    sharedCellCheck();
    io.write("gfx scroll ok\n");
}
