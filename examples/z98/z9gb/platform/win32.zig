// win32.zig — windowed Win32 platform backend (P3 Task 5).
//
// Wires the P3 std modules into the P1 five-field Platform table: DirectDraw
// presentation, DirectInput polling (keyboard fallback included), and
// DirectSound output at 44,100 Hz stereo. Every Win32/COM handle stays behind
// the opaque `state` pointer; this file exports only `platformWin32`.
//
// Pacing lives in main.zig; this backend owns the `timeBeginPeriod(1)` /
// `timeEndPeriod(1)` pairing around the platform lifetime so the Win9x
// scheduler tick is reduced while the frame loop sleeps.
//
// Pure Z98 free functions only; no heap and no stack-backed platform state
// (one module-scope Win32State).

@cInclude("<windows.h>");
@cInclude("<mmsystem.h>");

const std = @import("std");
const backend = @import("backend.zig");
const ddraw_pal = @import("std_ddraw_pal.zig");
const dinput = @import("std_dinput");
const dsound = @import("std_dsound");
const input_config = @import("../input_config.zig");

const FRAME_W: u32 = 160;
const FRAME_H: u32 = 144;
const AUDIO_RATE: u32 = 44100;
const AUDIO_CHANNELS: u16 = 2;
const TIMER_PERIOD_MS: u32 = 1;

// winmm, statically pinned (Win9x supplies both in winmm.dll). The return code
// is TIMERR_NOERROR (0) on success; failure is ignored and the bounded spin
// tail alone keeps the frame loop honest.
extern "stdcall" fn timeBeginPeriod(uPeriod: u32) u32;
extern "stdcall" fn timeEndPeriod(uPeriod: u32) u32;

const Win32State = struct {
    ddraw: ddraw_pal.State,
    dinput: *dinput.Dinput,
    dsound: ?*dsound.Dsound,
    timer_started: bool,
};

// Open flag lives outside the state (same pattern as std_ddraw/std_dinput/
// std_dsound): it is explicitly false before any callback reads it, so the
// undefined state storage is never consulted before win32Open fills it.
var g_state: Win32State = undefined;
var g_opened: bool = false;
var g_timer_ok: bool = false;
var g_audio_enabled: bool = true;
var g_have_input_config: bool = false;
var g_input_config: input_config.InputConfig = undefined;
var g_input_debug: bool = false;
var g_debug_prev: backend.InputState = backend.InputState{ .buttons = 0, .quit = false };
var g_raw_keys: [256]u8 = undefined;

fn win32Open(state: *void, width: u32, height: u32, scale: u32) bool {
    var s = @ptrCast(*Win32State, state);
    if (g_opened) return false;
    if (width != FRAME_W or height != FRAME_H) return false;
    if (scale < 1 or scale > 4) return false;

    const drc = ddraw_pal.open("z9gb", width, height, scale, &s.ddraw);
    if (drc != 0) {
        std.io.write("z9gb: DirectDraw7 open failed; install the DirectX 6+ runtime (IDirectDraw7)\n");
        return false;
    }
    const window = ddraw_pal.window(&s.ddraw);
    const di = dinput.dinputOpen(window) catch {
        ddraw_pal.close(&s.ddraw);
        return false;
    };
    var ds: ?*dsound.Dsound = null;
    if (g_audio_enabled) {
        ds = dsound.dsoundOpen(window, AUDIO_RATE, AUDIO_CHANNELS) catch {
            dinput.dinputClose(di);
            ddraw_pal.close(&s.ddraw);
            return false;
        };
    }

    s.dinput = di;
    s.dsound = ds;
    g_timer_ok = timeBeginPeriod(TIMER_PERIOD_MS) == 0;
    s.timer_started = g_timer_ok;
    g_opened = true;

    const dkind: u8 = dinput.dinputBackendKind(di);
    std.io.write("z9gb: input=");
    if (dkind == 1) {
        std.io.write("dinput8");
    } else {
        std.io.write("fallback");
    }
    std.io.write(" audio=");
    if (!g_audio_enabled) {
        std.io.write("off");
    } else if (s.dsound) |dsv| {
        const skind: u8 = dsound.dsoundBackendKind(dsv);
        if (skind == 1) {
            std.io.write("dsound");
        } else {
            std.io.write("waveout");
        }
    } else {
        std.io.write("off");
    }
    std.io.write("\n");
    return true;
}

fn win32Present(state: *void, frame: []const u32) void {
    var s = @ptrCast(*Win32State, state);
    if (!g_opened) return;
    const need: usize = @intCast(usize, s.ddraw.src_w) * @intCast(usize, s.ddraw.src_h);
    if (frame.len < need) return;
    _ = ddraw_pal.present(&s.ddraw, frame, s.ddraw.scale);
}

fn buttonsToBits(b: *const dinput.Buttons) u8 {
    var bits: u8 = 0;
    if (b.right) bits |= 0x01;
    if (b.left) bits |= 0x02;
    if (b.up) bits |= 0x04;
    if (b.down) bits |= 0x08;
    if (b.a) bits |= 0x10;
    if (b.b) bits |= 0x20;
    if (b.select) bits |= 0x40;
    if (b.start) bits |= 0x80;
    return bits;
}

fn win32Poll(state: *void, input: *backend.InputState) bool {
    var s = @ptrCast(*Win32State, state);
    input.buttons = 0;
    input.quit = false;
    if (!g_opened) return false;

    var consumed: bool = false;
    var ev: ddraw_pal.Event = undefined;
    while (ddraw_pal.poll(&s.ddraw, &ev)) {
        consumed = true;
        if (ev.close) input.quit = true;
    }

    if (g_have_input_config) {
        var merged_buttons: dinput.Buttons = undefined;
        dinput.dinputPoll(s.dinput, &merged_buttons);
        const legacy_bits = buttonsToBits(&merged_buttons);
        if (dinput.dinputPollRaw(s.dinput, g_raw_keys[0..])) {
            var mapped = backend.InputState{ .buttons = 0, .quit = false };
            input_config.configApplyWithGamepad(g_raw_keys[0..], legacy_bits, &g_input_config, &mapped);
            input.buttons = mapped.buttons;
            if (mapped.quit) input.quit = true;
            if (g_input_debug) {
                var key_only = backend.InputState{ .buttons = 0, .quit = false };
                input_config.configApply(g_raw_keys[0..], &g_input_config, &key_only);
                input_config.configPrintChanges(&g_debug_prev, &key_only, &g_input_config);
                g_debug_prev = key_only;
            }
            return consumed;
        }
        input.buttons = legacy_bits;
        if (merged_buttons.quit) input.quit = true;
        return consumed;
    }

    var b: dinput.Buttons = undefined;
    dinput.dinputPoll(s.dinput, &b);
    var bits: u8 = 0;
    if (b.right) bits |= 0x01;
    if (b.left) bits |= 0x02;
    if (b.up) bits |= 0x04;
    if (b.down) bits |= 0x08;
    if (b.a) bits |= 0x10;
    if (b.b) bits |= 0x20;
    if (b.select) bits |= 0x40;
    if (b.start) bits |= 0x80;
    input.buttons = bits;
    if (b.quit) input.quit = true;
    return consumed;
}

fn win32Audio(state: *void, samples: []const i16) void {
    var s = @ptrCast(*Win32State, state);
    if (!g_opened) return;
    if (s.dsound) |d| _ = dsound.dsoundWrite(d, samples);
}

fn win32Close(state: *void) void {
    var s = @ptrCast(*Win32State, state);
    if (!g_opened) return;
    if (s.dsound) |d| dsound.dsoundClose(d);
    s.dsound = null;
    dinput.dinputClose(s.dinput);
    ddraw_pal.close(&s.ddraw);
    if (s.timer_started) _ = timeEndPeriod(TIMER_PERIOD_MS);
    g_timer_ok = false;
    g_opened = false;
}

var g_platform: backend.Platform = backend.Platform{
    .state = @ptrCast(*void, &g_state),
    .open_fn = win32Open,
    .present_fn = win32Present,
    .poll_fn = win32Poll,
    .audio_fn = win32Audio,
    .close_fn = win32Close,
};

pub fn platformWin32() *backend.Platform {
    return &g_platform;
}

pub fn platformTimerOk() bool {
    return g_timer_ok;
}

pub fn platformSetAudioEnabled(enabled: bool) void {
    g_audio_enabled = enabled;
}

// Legacy presenter mapping for the raw DirectDraw7 pixel path: schema v2 has
// no dedicated ddraw PresenterKind, so per the E2 legacy pixel default this
// path reports presenter=gdi. fallback reflects the actual std_ddraw_pal
// software nearest-neighbour staging path (staging_tried) rather than a
// hardcoded value.
pub fn platformPresenterKind() []const u8 {
    return "gdi";
}

pub fn platformFallbackActive() bool {
    if (!g_opened) return false;
    return g_state.ddraw.staging_tried;
}

pub fn platformInputBackendKind() u8 {
    if (!g_opened) return 0;
    return dinput.dinputBackendKind(g_state.dinput);
}

pub fn platformSetInputConfig(cfg: *const input_config.InputConfig) void {
    g_input_config = cfg.*;
    g_have_input_config = true;
    g_debug_prev = backend.InputState{ .buttons = 0, .quit = false };
}

pub fn platformSetInputDebug(enabled: bool) void {
    g_input_debug = enabled;
}

pub fn platformPollRawKeys(state: *void, out: []u8) bool {
    _ = state;
    if (!g_opened) return false;
    return dinput.dinputPollRaw(g_state.dinput, out);
}
