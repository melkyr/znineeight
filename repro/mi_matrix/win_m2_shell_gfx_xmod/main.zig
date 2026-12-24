// win_m2_shell_gfx_xmod — combined std_shell + std_gfx Windows TU fixture
// (P5-M2 Task 11c; design §10.1). This is Windows-only cross evidence: it
// imports both modules so std_gfx_pal's non-lean <windows.h> (which pulls
// shellapi.h) and std_shell's <shellapi.h> meet in one translation unit. It
// uses only public calls that are safe at runtime without a real GUI: shell
// exe/writable directory probing and the pure gfx wheel-lines helper.
//
// Not in scripts/stdlib/expected_dirs.txt; this is a Windows cross fixture.
const arena_mod = @import("std_arena.zig");
const io = @import("std_io.zig");
const shell = @import("std_shell.zig");
const gfx = @import("std_gfx.zig");
const cell = @import("std_cell.zig");
const present = @import("std_present.zig");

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
    io.write("gfx shared presenter=memory presents=1 cells=3 runs=1\n");
    gfx.gfxClose(g);
}

pub fn main() void {
    var buf: [16384]u8 = undefined;
    var arena = arena_mod.init(buf[0..]);

    const exe = shell.exeDir(&arena) catch @panic("exeDir");
    const writable = shell.writableDir(&arena) catch @panic("writableDir");
    if (exe.len == 0) @panic("empty exeDir");
    if (writable.len == 0) @panic("empty writableDir");

    const lines = gfx.gfxWheelLines(120);
    if (lines != 3) @panic("gfxWheelLines");
    sharedCellCheck();

    io.write("exe=");
    io.write(exe);
    io.write("\n");
    io.write("writable=");
    io.write(writable);
    io.write("\n");
    io.write("gfx wheel lines=3\n");
}
