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

pub fn main() void {
    var buf: [16384]u8 = undefined;
    var arena = arena_mod.init(buf[0..]);

    const exe = shell.exeDir(&arena) catch @panic("exeDir");
    const writable = shell.writableDir(&arena) catch @panic("writableDir");
    if (exe.len == 0) @panic("empty exeDir");
    if (writable.len == 0) @panic("empty writableDir");

    const lines = gfx.gfxWheelLines(120);
    if (lines != 3) @panic("gfxWheelLines");

    io.write("exe=");
    io.write(exe);
    io.write("\n");
    io.write("writable=");
    io.write(writable);
    io.write("\n");
    io.write("gfx wheel lines=3\n");
}
