// loop_gfx.zig — UNDERSANDED M9 playable window loop (Windows-only, spec §26/§27/§28).
//
// One std_gfx cell window for the whole session. Dock/map/node/journal/help are
// cell-rendered through nav.drawScreen; while a fight (or its subdue modal) is
// live the same window presents the 640x480 px art frame. M16/P46 moves the
// retained frame scheduling (Option A pages, dirty bands, progressive chunks,
// fight dirty rects) into frame_gfx.zig; this module owns input, pause, the
// boot/nav state machines and the perf summary lines.
//
// All game decisions still flow through nav.navStep / nav.bootKey, so keys, the
// help overlay, the dock save/quit prompt and the boot machine are byte-identical
// to the console loops. Rendering never initialises RNG or advances a phase.

const gfx = @import("std_gfx.zig");
const px = @import("std_gfx_px.zig");
const def = @import("def.zig");
const nav = @import("nav.zig");
const input = @import("input.zig");
const render = @import("render_term.zig");
const art = @import("render_art.zig");
const audio = @import("audio.zig");
const pause_flow = @import("pause_flow.zig");
const options = @import("options.zig");
const paths = @import("paths.zig");
const perf = @import("perf.zig");
const frame = @import("frame_gfx.zig");

const IDLE_WAIT_MS: u32 = 250;

// Window input kinds returned by nextWindowInput. Focus transitions are real
// events: they are returned to the caller and never swallowed here (M12).
pub const INPUT_KEY: i32 = 0;
pub const INPUT_CLOSE: i32 = 1;
pub const INPUT_FOCUS_LOST: i32 = 2;
pub const INPUT_FOCUS_GAINED: i32 = 3;

pub const InputEvent = struct {
    kind: i32,
    key: input.Key,
};

var g_perf: perf.Perf = undefined;
var g_perf_buf: [256]u8 = undefined;
var g_perf_idle_buf: [128]u8 = undefined;
var g_perf_split_buf: [192]u8 = undefined;
var g_perf_on: bool = false;
var g_win: ?*gfx.Gfx = null;

pub fn perfReset() void {
    perf.reset(&g_perf);
}

pub fn perfLine() []const u8 {
    return perf.format(&g_perf, g_perf_buf[0..]);
}

// Separate M16/P45 line; the frame-time line above is byte-identical.
pub fn perfIdleLine() []const u8 {
    return perf.formatIdle(&g_perf, g_perf_idle_buf[0..]);
}

// Separate M16/P46 split line; the frame-time line above stays byte-identical.
pub fn perfSplitLine() []const u8 {
    return perf.formatSplit(&g_perf, g_perf_split_buf[0..]);
}

// gfx key event -> the same input.Key the stdin loops see: printable ASCII,
// Esc = 27, Enter = 13. Other keys are ignored (no game action).
pub fn keyFromEvent(ev: *gfx.Event) ?input.Key {
    if (ev.kind != .key_down) return null;
    if (ev.ch == input.KEY_ESC or ev.code == input.VK_ESC) {
        return input.Key{ .ch = input.KEY_ESC, .code = ev.code };
    }
    if (ev.ch == 13 or ev.ch == 10 or ev.code == 13) {
        return input.Key{ .ch = 13, .code = ev.code };
    }
    if (ev.ch >= 32 and ev.ch <= 126) {
        return input.Key{ .ch = ev.ch, .code = ev.code };
    }
    return null;
}

// Replace cell row 29 with one status/confirmation line (80-column clip).
fn setRow29(sc: *render.Screen, text: []const u8) void {
    frame.setStatusRow(sc, text);
}

fn copyInto(dst: []u8, src: []const u8) usize {
    var i: usize = 0;
    while (i < src.len and i < dst.len) : (i += 1) dst[i] = src[i];
    return i;
}

fn copyNotice(dst: []u8, src: []const u8) usize {
    return copyInto(dst, src);
}

fn emptyKey() input.Key {
    return input.Key{ .ch = 0, .code = 0 };
}

fn classifyEvent(g: *gfx.Gfx, ev: *gfx.Event, fight_art: bool) ?InputEvent {
    if (ev.kind == .close) {
        return InputEvent{ .kind = INPUT_CLOSE, .key = emptyKey() };
    }
    if (ev.kind == .focus_lost) {
        return InputEvent{ .kind = INPUT_FOCUS_LOST, .key = emptyKey() };
    }
    if (ev.kind == .focus_gained) {
        return InputEvent{ .kind = INPUT_FOCUS_GAINED, .key = emptyKey() };
    }
    if (ev.kind == .key_down) {
        if (keyFromEvent(ev)) |k| return InputEvent{ .kind = INPUT_KEY, .key = k };
        return null;
    }
    if (ev.kind == .mouse_down and fight_art) {
        const idx = art.hitButton(@intCast(i32, ev.px), @intCast(i32, ev.py));
        if (idx == 0) return InputEvent{ .kind = INPUT_KEY, .key = input.Key{ .ch = 's', .code = 0 } };
        if (idx == 1) return InputEvent{ .kind = INPUT_KEY, .key = input.Key{ .ch = 'r', .code = 0 } };
        if (idx == 2) return InputEvent{ .kind = INPUT_KEY, .key = input.Key{ .ch = 'e', .code = 0 } };
        if (idx == 3) return InputEvent{ .kind = INPUT_KEY, .key = input.Key{ .ch = 'f', .code = 0 } };
    }
    return null;
}

// Wait for one window event. Close, focus transitions and keys are returned;
// focus is never swallowed so the pause owner can stop audio and freeze logic.
// Mouse clicks in the live art fight hit-test the exported button rects and
// synthesize S/R/E/F. A key parked by a cancelled progressive job is returned
// before blocking, so a new key never queues behind a full frame.
pub fn nextWindowInput(g: *gfx.Gfx, fight_art: bool) InputEvent {
    while (true) {
        var ev: gfx.Event = undefined;
        if (!frame.takePending(&ev)) {
            if (!gfx.gfxWaitEvent(g, IDLE_WAIT_MS)) {
                if (g_perf_on) perf.addIdleWake(&g_perf);
                continue;
            }
            if (!gfx.gfxPollEvent(g, &ev)) continue;
        }
        if (classifyEvent(g, &ev, fight_art)) |in| return in;
    }
    return InputEvent{ .kind = INPUT_CLOSE, .key = emptyKey() };
}

// Boot driver over the shared pure machine. Returns true when the dock is
// reached; false on quit/close (app then skips navRunGfx).
pub fn bootGfx(win: *gfx.Gfx, gs: *def.GameState, dir: []const u8,
    perf_on: bool, px0: ?*px.Gfx, px_out: *?*px.Gfx) bool {
    g_win = win;
    g_perf_on = perf_on;
    var p_opt = px0;
    defer px_out.* = p_opt;
    var screen = nav.bootReset(gs, dir);
    var st = nav.initState();
    nav.refreshMenuOptions(&st, dir);
    var pause = pause_flow.init();
    var sc: render.Screen = undefined;
    var msg: [256]u8 = undefined;
    var msg_len: usize = 0;
    var pause_buf: [64]u8 = undefined;
    var need_draw = true;

    while (true) {
        const paused = pause_flow.isPaused(&pause);
        if (need_draw) {
            gs.screen = screen;
            nav.bootDraw(gs, &st, screen, &sc);
            if (paused) {
                setRow29(&sc, pause_flow.pauseText(pause_buf[0..]));
            } else if (msg_len > 0) {
                setRow29(&sc, msg[0..msg_len]);
            }

            p_opt = frame.bootDraw(&g_perf, win, p_opt, &sc, perf_on);
            if (!paused) msg_len = 0;
            need_draw = false;
        }

        const in = nextWindowInput(win, false);
        if (in.kind == INPUT_CLOSE) return false;
        if (in.kind == INPUT_FOCUS_LOST) {
            _ = pause_flow.onFocusLost(&pause);
            audio.ambientStop();
            need_draw = true;
            continue;
        }
        if (in.kind == INPUT_FOCUS_GAINED) {
            const plan = pause_flow.focusGainedPlan(p_opt != null);
            pause_flow.onFocusGained(&pause);
            if (plan.restore_px) {
                if (p_opt) |p| {
                    if (!px.gfxPxRestore(p)) p_opt = null;
                }
            }
            if (plan.restore_cell) _ = gfx.gfxCellRestore(win);
            if (plan.force_repaint) {
                frame.resetFrameState();
                need_draw = true;
            }
            continue;
        }
        if (pause_flow.isPaused(&pause)) {
            if (pause_flow.resumeKey(&pause, @intCast(i32, in.key.ch))) {
                audio.ambientStart();
                need_draw = true;
            }
            continue;
        }

        const out = nav.bootKey(gs, &st, dir, screen, in.key, msg[0..]);
        audio.setVolume(options.current.volume);
        msg_len = out.msg_len;
        screen = out.screen;
        need_draw = true;
        if (out.done) return true;
        if (out.quit) return false;
    }
    return false;
}

// Playable navigation loop with cell screens and the art fight.
pub fn navRunGfx(g: *def.GameState, px0: ?*px.Gfx, perf_on: bool) void {
    const win = g_win orelse return;
    g_perf_on = perf_on;
    if (!nav.screenAllowed(g.screen)) {
        g.screen = def.NAV_DOCK;
    }

    var p_opt = px0;
    var dir_buf: [4096]u8 = undefined;
    const dir = paths.dataDirOrFallback(dir_buf[0..]);
    var st = nav.initState();
    var pause = pause_flow.init();
    var notice_buf: [256]u8 = undefined;
    var line_buf: [256]u8 = undefined;
    var pause_buf: [64]u8 = undefined;
    var notice_len: usize = 0;
    var quit_armed = false;
    var quit_key = input.Key{ .ch = 0, .code = 0 };
    var need_draw = true;

    while (true) {
        const paused = pause_flow.isPaused(&pause);
        if (need_draw) {
            if (!paused) {
                audio.update(g);
                p_opt = frame.sceneDraw(&g_perf, win, g, p_opt, &st,
                    notice_buf[0..notice_len], perf_on);
                notice_len = 0;
            } else {
                p_opt = frame.sceneDraw(&g_perf, win, g, p_opt, &st,
                    pause_flow.pauseText(pause_buf[0..]), perf_on);
            }
            need_draw = false;
            // A progressive job may have parked a key while painting; make sure
            // the (possibly filtered) event still causes a fresh frame.
            if (frame.hasPendingInput()) need_draw = true;
        }

        const fight_art = g.screen == def.SCREEN_FIGHT;
        const in = nextWindowInput(win, fight_art);
        if (in.kind == INPUT_CLOSE) return;
        if (in.kind == INPUT_FOCUS_LOST) {
            _ = pause_flow.onFocusLost(&pause);
            audio.ambientStop();
            need_draw = true;
            continue;
        }
        if (in.kind == INPUT_FOCUS_GAINED) {
            const plan = pause_flow.focusGainedPlan(p_opt != null);
            pause_flow.onFocusGained(&pause);
            if (plan.restore_px) {
                if (p_opt) |p| {
                    if (!px.gfxPxRestore(p)) p_opt = null;
                }
            }
            if (plan.restore_cell) _ = gfx.gfxCellRestore(win);
            if (plan.force_repaint) {
                frame.resetFrameState();
                need_draw = true;
            }
            continue;
        }
        if (pause_flow.isPaused(&pause)) {
            if (pause_flow.resumeKey(&pause, @intCast(i32, in.key.ch))) {
                audio.ambientStart();
                need_draw = true;
            }
            continue;
        }

        var key: input.Key = undefined;
        const filtered = input.filterKey(in.key);
        if (filtered) |k| {
            key = k;
        } else {
            continue;
        }

        need_draw = true;
        if (quit_armed) {
            quit_armed = false;
            const it = nav.navIntercept(g, &st, dir, quit_key, key);
            if (it.msg.len > 0) notice_len = copyNotice(notice_buf[0..], it.msg);
            if (it.quit) return;
            continue;
        }

        if (nav.navQuitKey(g, &st, key)) {
            quit_armed = true;
            quit_key = key;
            const probe = nav.navIntercept(g, &st, dir, key, null);
            notice_len = copyNotice(notice_buf[0..], probe.msg);
            continue;
        }

        const it = nav.navIntercept(g, &st, dir, key, null);
        if (it.handled) {
            if (it.msg.len > 0) notice_len = copyNotice(notice_buf[0..], it.msg);
            if (it.quit) return;
            continue;
        }

        const next = nav.navStep(g, &st, key);
        if (next == def.NAV_QUIT) return;
        const tip = nav.navTipLine(&st);
        if (tip.len > 0) {
            notice_len = copyNotice(notice_buf[0..], tip);
        } else {
            const line = nav.navResultLine(g, &st, line_buf[0..]);
            if (line.len > 0) notice_len = copyNotice(notice_buf[0..], line);
        }
    }
}
