// pause_flow_test.zig — native Linux tests for M12 Task 3 (pause-on-focus).
//
// Build/run (repo root):
//   "$ZIG" -fsafe -W -osl --output-dir "$OUT" \
//       examples/z98/undersanded/tests/pause_flow_test.zig
//   sh "$OUT/build_target.sh" linux "$OUT/pause_flow_test"
//   "$OUT/pause_flow_test"
//
// Covers focus-lost idempotence, no resume on focus regain, C-only resume, and
// a loop-style counter that freezes while paused and advances again only after
// C. A source scan pins the Windows loop wiring and the ambient Stop/Start API
// (the Wine probe supplies live focus evidence; see pause_probe.zig).

const io = @import("std_io");
const os = @import("std_os");
const arena_mod = @import("std_arena");
const file_mod = @import("std_file");
const pf = @import("../pause_flow.zig");
const options = @import("../options.zig");

const SOURCE_BUF: usize = 160 * 1024;
var g_file_buf: [SOURCE_BUF]u8 = undefined;

var fails: usize = 0;

fn report(name: []const u8, ok: bool) void {
    if (ok) {
        io.write("ok - ");
    } else {
        io.write("FAIL - ");
        fails += 1;
    }
    io.write(name);
    io.write("\n");
}

fn readFile(path: []const u8) ?[]const u8 {
    var arena = arena_mod.init(g_file_buf[0..]);
    const data = file_mod.readAll(&arena, path) catch return null;
    return data;
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn contains(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > haystack.len) return false;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (eq(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

fn tInitialUnpaused() bool {
    const p = pf.init();
    return !pf.isPaused(&p);
}

fn tFocusLostFirstPauses() bool {
    var p = pf.init();
    if (!pf.onFocusLost(&p)) return false;
    return pf.isPaused(&p);
}

fn tFocusLostIdempotent() bool {
    var p = pf.init();
    if (!pf.onFocusLost(&p)) return false;
    if (pf.onFocusLost(&p)) return false;
    if (pf.onFocusLost(&p)) return false;
    return pf.isPaused(&p);
}

fn tFocusGainedNoResume() bool {
    var p = pf.init();
    _ = pf.onFocusLost(&p);
    pf.onFocusGained(&p);
    if (!pf.isPaused(&p)) return false;
    pf.onFocusGained(&p);
    return pf.isPaused(&p);
}

// M16/P45: focus regain forces one full repaint, restores px+cell surfaces, and
// never resumes audio.
fn tFocusGainedPlan() bool {
    const with_px = pf.focusGainedPlan(true);
    if (!with_px.force_repaint) return false;
    if (!with_px.restore_px or !with_px.restore_cell) return false;
    if (with_px.resume_audio) return false;

    const no_px = pf.focusGainedPlan(false);
    if (no_px.restore_px) return false;
    if (!no_px.restore_cell or !no_px.force_repaint) return false;
    return !no_px.resume_audio;
}

fn tOnlyCResumes() bool {
    var p = pf.init();
    _ = pf.onFocusLost(&p);
    if (pf.resumeKey(&p, 'x')) return false;
    if (!pf.isPaused(&p)) return false;
    if (pf.resumeKey(&p, 'd')) return false;
    if (!pf.isPaused(&p)) return false;
    if (!pf.resumeKey(&p, 'c')) return false;
    if (pf.isPaused(&p)) return false;
    // A second C (or any key) while running is not a resume event.
    if (pf.resumeKey(&p, 'c')) return false;
    if (pf.resumeKey(&p, 'C')) return false;
    return !pf.isPaused(&p);
}

fn tUppercaseCResumes() bool {
    var p = pf.init();
    _ = pf.onFocusLost(&p);
    if (!pf.resumeKey(&p, 'C')) return false;
    return !pf.isPaused(&p);
}

// Mirrors the window loop's per-frame counter: it only advances while not
// paused, so focus regain and non-C keys cannot move it.
fn tCounterFreezesUntilC() bool {
    var p = pf.init();
    var counter: i32 = 0;
    if (!pf.isPaused(&p)) counter += 1;
    if (counter != 1) return false;

    _ = pf.onFocusLost(&p);
    pf.onFocusGained(&p);
    _ = pf.resumeKey(&p, 'x');
    var i: i32 = 0;
    while (i < 5) : (i += 1) {
        if (!pf.isPaused(&p)) counter += 1;
    }
    if (counter != 1) return false;

    if (!pf.resumeKey(&p, 'c')) return false;
    if (pf.isPaused(&p)) return false;
    if (!pf.isPaused(&p)) counter += 1;
    return counter == 2;
}

fn tLoopWiringSource() bool {
    const loop_src = readFile("examples/z98/undersanded/loop_gfx.zig") orelse return false;
    if (!contains(loop_src, "pub fn nextWindowInput(")) return false;
    if (!contains(loop_src, "INPUT_FOCUS_LOST")) return false;
    if (!contains(loop_src, "INPUT_FOCUS_GAINED")) return false;
    if (!contains(loop_src, "pause_flow.onFocusLost")) return false;
    if (!contains(loop_src, "pause_flow.resumeKey")) return false;
    if (!contains(loop_src, "audio.ambientStop")) return false;
    if (!contains(loop_src, "audio.ambientStart")) return false;
    if (!contains(loop_src, "pause_flow.pauseText")) return false;
    if (!contains(loop_src, "pause_flow.focusGainedPlan")) return false;
    if (!contains(loop_src, "px.gfxPxRestore(p)")) return false;
    if (!contains(loop_src, "gfx.gfxCellRestore(")) return false;
    if (!contains(loop_src, "need_draw")) return false;
    if (!contains(loop_src, "perf.addIdleWake")) return false;
    if (!contains(loop_src, "frame.resetFrameState()")) return false;
    // M16/P46: focus regain also drops retained page/art frame state so the
    // forced repaint (including the pause overlay) is genuinely full.
    const frame_src = readFile("examples/z98/undersanded/frame_gfx.zig") orelse return false;
    if (!contains(frame_src, "g_page_have = false")) return false;
    if (!contains(frame_src, "g_art_inited = false")) return false;
    if (!contains(frame_src, "art.resetFrame()")) return false;

    const gfx_src = readFile("sf/src/std_gfx.zig") orelse return false;
    if (!contains(gfx_src, "pub fn gfxCellRestore(g: *Gfx) bool")) return false;
    if (!contains(gfx_src, "pal.surfaceIsLost(s.st.primary)")) return false;
    if (!contains(gfx_src, "pal.surfaceIsLost(s.st.back)")) return false;

    const audio_src = readFile("examples/z98/undersanded/audio.zig") orelse return false;
    if (!contains(audio_src, "pub fn ambientStop(")) return false;
    if (!contains(audio_src, "pub fn ambientStart(")) return false;
    if (!contains(audio_src, "g_ambient_running")) return false;
    return true;
}

// Rebound Continue changes the overlay prompt and still resumes the pause.
fn tReboundContinueKey() bool {
    const saved = options.current;
    defer options.current = saved;
    if (!options.setKey(options.ACTION_CONTINUE, 'k')) return false;

    var buf: [64]u8 = undefined;
    const text = pf.pauseText(buf[0..]);
    if (!contains(text, "[K]ontinue")) return false;

    var p = pf.init();
    _ = pf.onFocusLost(&p);
    if (!pf.resumeKey(&p, 'k')) return false;
    return !pf.isPaused(&p);
}

pub fn main() void {
    report("initial_unpaused", tInitialUnpaused());
    report("focus_lost_first_pauses", tFocusLostFirstPauses());
    report("focus_lost_idempotent", tFocusLostIdempotent());
    report("focus_gained_no_resume", tFocusGainedNoResume());
    report("focus_gained_plan_restore_repaint", tFocusGainedPlan());
    report("resume_only_c", tOnlyCResumes());
    report("resume_uppercase_c", tUppercaseCResumes());
    report("counter_freezes_until_c", tCounterFreezesUntilC());
    report("rebound_continue_prompt_and_resume", tReboundContinueKey());
    report("loop_audio_wiring_source", tLoopWiringSource());

    if (fails != 0) os.exit(1);
    io.write("pause_flow_test PASS\n");
}
