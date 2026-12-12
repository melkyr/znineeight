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

var g_storage: [65536]u8 = undefined;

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

    const g = gfx.gfxOpenMemory(4, 1) catch @panic("gfxOpenMemory");
    gfx.gfxClear(g, 8);
    const grid = gfx.gfxDumpGrid(g);
    if (grid.len == 0) @panic("empty grid");
    gfx.gfxClose(g);

    io.write("gfx wheel lines=");
    io.printInt(lines);
    io.write("\ngdi_gfx ok\n");
}
