// pause_probe.zig — UNDERSANDED M12 Task 3 Windows focus evidence (spec §34).
//
// EVIDENCE ONLY, not part of the native gate. Opens a real cell window under
// Xvfb+Wine, forces focus via std_gfx.gfxTestFocus, and proves the events reach
// the real loop_gfx.nextWindowInput wrapper (they are not swallowed). The
// delivered focus_lost/focus_gained events then drive pause_flow: focus loss
// pauses, focus regain does not resume, a non-C key is ignored, and C resumes.
//
// Audio ambientStop/ambientStart are verified source-level by
// pause_flow_test.zig; DirectSound under Wine is not a reliable gate.
//
// Run via tests/run_pause_probe.sh (loud skip when Wine/Xvfb is unavailable).

const gfx = @import("std_gfx");
const io = @import("std_io");
const os = @import("std_os");
const loop_gfx = @import("../loop_gfx.zig");
const pf = @import("../pause_flow.zig");
const render = @import("../render_term.zig");
const render_text = @import("../render_text.zig");
const frame = @import("../frame_gfx.zig");

fn paint(g: *gfx.Gfx, line: []const u8) void {
    var sc: render.Screen = undefined;
    render.clear(&sc);
    _ = render_text.put(&sc, 0, 0, "UNDERSANDED PAUSE PROBE");
    _ = render_text.put(&sc, 0, 29, line);
    frame.blitScreen(g, &sc);
}

fn fail(what: []const u8) void {
    io.write("PAUSEPROBE FAIL ");
    io.write(what);
    io.write("\n");
    os.exit(1);
}

// Consume any focus transition left over from settling the initial focus state.
// A timeout is fine: it means the window was already focused.
fn drainInitial(g: *gfx.Gfx) void {
    var guard: u32 = 0;
    while (guard < 4) : (guard += 1) {
        if (!gfx.gfxWaitEvent(g, 100)) continue;
        var ev: gfx.Event = undefined;
        while (gfx.gfxPollEvent(g, &ev)) {}
    }
}

pub fn main() void {
    const g = gfx.gfxOpen("UNDERSANDED PAUSE PROBE", 80, 30) catch {
        io.write("PAUSEPROBE open-failed\n");
        return;
    };
    paint(g, "PAUSE PROBE ready");

    // Settle to a known focused state; the probe window may or may not be the
    // foreground window under a bare Xvfb, and the override is released when it
    // agrees with the real state.
    gfx.gfxTestFocus(g, true);
    drainInitial(g);

    var p = pf.init();

    gfx.gfxTestFocus(g, false);
    const lost = loop_gfx.nextWindowInput(g, false);
    if (lost.kind != loop_gfx.INPUT_FOCUS_LOST) fail("focus_lost not delivered");
    if (!pf.onFocusLost(&p)) fail("focus_lost did not newly pause");
    if (!pf.isPaused(&p)) fail("not paused after focus_lost");
    if (pf.onFocusLost(&p)) fail("focus_lost was not idempotent");
    paint(g, "Paused - [C]ontinue");
    io.write("PAUSEPROBE focus_lost=1\n");
    io.write("PAUSEPROBE paused=1\n");

    gfx.gfxTestFocus(g, true);
    const gained = loop_gfx.nextWindowInput(g, false);
    if (gained.kind != loop_gfx.INPUT_FOCUS_GAINED) fail("focus_gained not delivered");
    pf.onFocusGained(&p);
    if (!pf.isPaused(&p)) fail("focus_gained auto-resumed");
    io.write("PAUSEPROBE focus_gained=1\n");
    io.write("PAUSEPROBE no_auto_resume=1\n");

    if (pf.resumeKey(&p, 'x')) fail("non-C key resumed");
    if (!pf.isPaused(&p)) fail("non-C key cleared pause");
    if (!pf.resumeKey(&p, 'c')) fail("C did not resume");
    if (pf.isPaused(&p)) fail("still paused after C");
    io.write("PAUSEPROBE c_only_resume=1\n");

    paint(g, "PAUSE PROBE done");
    io.write("PAUSEPROBE ok\n");
    gfx.gfxClose(g);
    os.exit(0);
}
