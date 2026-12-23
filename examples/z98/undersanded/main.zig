// main.zig — UNDERSANDED GUI entry (WINDOWS_GUI, spec §26).
//
// Thin entry: open the one std_gfx window titled UNDERSANDED, run the shared
// playable loop, then close cleanly.

const gfx = @import("std_gfx.zig");
const geometry = @import("geometry.zig");
const app = @import("app.zig");
const cli = @import("../common/cli.zig");

fn hasBenchArg(argc: i32, argv: [*][*]u8) bool {
    var i: usize = 1;
    while (i < @intCast(usize, argc)) : (i += 1) {
        if (cli.eq(cli.argAt(argv, i), "--present-bench")) return true;
    }
    return false;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    app.installCrashDiag();
    app.underDiagMarker("main_entry_before_gfxOpen");
    const g = gfx.gfxOpen("UNDERSANDED", 80, 30) catch {
        var msg: []const u8 = "UNDERSANDED: gfxOpen failed\n";
        @stderrWrite(msg.ptr, msg.len);
        gfx.gfxShowError("UNDERSANDED", "gfxOpen failed");
        @exit(@intCast(u8, 1));
        return;
    };
    app.underDiagMarker("main_after_gfxOpen");

    // The logical grid is fixed at 80x30; size the client from the real fixed-
    // font metrics so the grid agrees with the client on every machine (not a
    // hard-coded 640x480). Any client larger than the logical grid is letterbox
    // margin, painted by the full-surface gfxClear.
    var cw: u32 = 0;
    var ch: u32 = 0;
    gfx.gfxCharSize(g, &cw, &ch);
    _ = gfx.gfxSetClientSize(g,
        geometry.LOGICAL_COLS * geometry.cellMetric(cw),
        geometry.LOGICAL_ROWS * geometry.cellMetric(ch));
    app.underDiagMarker("main_after_client_size");

    if (hasBenchArg(argc, argv)) {
        app.runPresentBench(g, argc, argv);
    } else {
        app.run(g, argc, argv, false);
    }
    gfx.gfxClose(g);
}
