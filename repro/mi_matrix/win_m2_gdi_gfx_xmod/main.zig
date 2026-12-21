// win_m2_gdi_gfx_xmod — combined std_gdi_capture + std_gfx Windows TU fixture
// (P5-M2 Task 11e; design §10.1). This is Windows-only cross evidence: it
// imports both modules so std_gdi_capture and std_gfx_pal meet in one
// translation unit after the seven duplicated GDI DC/object/blit declarations
// moved to the shared std_win32_gdi owner. It uses only public calls that are
// safe at runtime: a real screen capture (Wine/Xvfb) plus the headless gfx
// memory grid and pure wheel helper.
//
// Not in scripts/stdlib/expected_dirs.txt; this is a Windows cross fixture.
const arena_mod = @import("std_arena.zig");
const io = @import("std_io.zig");
const cap = @import("std_gdi_capture.zig");
const gfx = @import("std_gfx.zig");
const cell = @import("std_cell.zig");
const present = @import("std_present.zig");

var g_storage: [65536]u8 = undefined;

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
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
    if (st.glyph_cache_hits != 0 or st.glyph_cache_misses != 0 or st.glyph_blits != 0) {
        @panic("shared memory glyph stats");
    }
    io.write("gfx shared presenter=memory presents=1 cells=3 runs=1\n");
    gfx.gfxClose(g);
}

fn tryCapture(arena: *arena_mod.Arena) void {
    const c = cap.screen(arena) catch {
        io.write("gdi capture unavailable\n");
        return;
    };
    io.write("gdi capture w=");
    io.printInt(c.width);
    io.write(" h=");
    io.printInt(c.height);
    io.write("\n");
    var mc = c;
    cap.release(&mc);
}

pub fn main() void {
    var arena = arena_mod.init(g_storage[0..]);
    tryCapture(&arena);

    const lines = gfx.gfxWheelLines(120);
    if (lines != 3) @panic("gfxWheelLines");

    sharedCellCheck();

    const g = gfx.gfxOpenMemory(4, 1) catch @panic("gfxOpenMemory");
    gfx.gfxClear(g, 8);
    const grid = gfx.gfxDumpGrid(g);
    if (grid.len == 0) @panic("empty grid");
    gfx.gfxClose(g);

    io.write("gfx wheel lines=");
    io.printInt(lines);
    io.write("\ngdi_gfx ok\n");
}
