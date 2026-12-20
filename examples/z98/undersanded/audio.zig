// audio.zig — UNDERSANDED M12 Windows audio owner (spec §31).
//
// Ambient plus four transient cues over std_audio's static DirectSound buffers.
// All decisions live in audio_flow.zig; the cue bits are raised by the pure
// fight/expedition path and consumed once per GUI frame. Missing device or file
// degrades silently: no cue or ambient call is ever fatal.

const std_audio = @import("std_audio");
const flow = @import("audio_flow.zig");
const def = @import("def.zig");
const options = @import("options.zig");
const paths = @import("paths.zig");
const persist = @import("persist.zig");

const PATH_BUF: usize = 512;

var g_started: bool = false;
var g_ambient_running: bool = false;
var g_volume_applied: i32 = -1;
var g_flow: flow.Flow = flow.Flow{ .ambient_started = false, .hit_next = 0 };
var g_ambient: ?*std_audio.Buffer = null;
var g_hit0: ?*std_audio.Buffer = null;
var g_hit1: ?*std_audio.Buffer = null;
var g_subdue: ?*std_audio.Buffer = null;
var g_kill: ?*std_audio.Buffer = null;
var g_bosskill: ?*std_audio.Buffer = null;

// M16/P45 one-shot failure logging. The writable dir is captured at start so
// update() can log a play failure without another parameter.
var g_dir_buf: [PATH_BUF]u8 = undefined;
var g_dir_len: usize = 0;
var g_logged_open: bool = false;
var g_logged_load: bool = false;
var g_logged_play: bool = false;
var g_logged_ambient: bool = false;

fn setDir(dir: []const u8) void {
    var n = dir.len;
    if (n > g_dir_buf.len) n = g_dir_buf.len;
    var i: usize = 0;
    while (i < n) : (i += 1) g_dir_buf[i] = dir[i];
    g_dir_len = n;
}

fn logOnce(flag: *bool, msg: []const u8) void {
    if (!flow.firstFailure(flag)) return;
    if (g_dir_len == 0) return;
    persist.logError(g_dir_buf[0..g_dir_len], msg);
}

// Play through std_audio and log the first play failure only.
fn playBuffer(buf: ?*std_audio.Buffer, loop: bool) bool {
    if (buf) |b| {
        if (std_audio.audioPlay(b, loop)) return true;
        logOnce(&g_logged_play, "audio: play failed");
        return false;
    }
    return false;
}

fn loadCue(exe_dir: []const u8, name: []const u8) ?*std_audio.Buffer {
    var assets_buf: [PATH_BUF]u8 = undefined;
    const assets_dir = paths.join(exe_dir, "assets", assets_buf[0..]) orelse return null;
    var audio_buf: [PATH_BUF]u8 = undefined;
    const audio_dir = paths.join(assets_dir, "audio", audio_buf[0..]) orelse return null;
    var file_buf: [PATH_BUF]u8 = undefined;
    const file_path = paths.join(audio_dir, name, file_buf[0..]) orelse return null;
    return std_audio.audioLoadWav(file_path);
}

fn stopBuffer(buf: ?*std_audio.Buffer) void {
    if (buf) |b| std_audio.audioStop(b);
}

pub fn start(exe_dir: []const u8, writable_dir: []const u8, window: *void) void {
    setDir(writable_dir);
    if (g_started) return;
    if (std_audio.audioOpen(window) == null) {
        logOnce(&g_logged_open, "audio: device open failed");
        return;
    }
    g_started = true;

    std_audio.audioSetVolume(options.current.volume);
    g_volume_applied = options.current.volume;
    g_ambient = loadCue(exe_dir, "ambient.wav");
    g_hit0 = loadCue(exe_dir, "hit.wav");
    g_hit1 = loadCue(exe_dir, "hit.wav");
    g_subdue = loadCue(exe_dir, "subdue.wav");
    g_kill = loadCue(exe_dir, "kill.wav");
    g_bosskill = loadCue(exe_dir, "bosskill.wav");
    if (g_ambient == null or g_hit0 == null or g_hit1 == null
        or g_subdue == null or g_kill == null or g_bosskill == null) {
        logOnce(&g_logged_load, "audio: WAV load failed");
    }

    if (flow.takeAmbient(&g_flow)) {
        if (playBuffer(g_ambient, true)) {
            g_ambient_running = true;
            logOnce(&g_logged_ambient, "audio: ambient started");
        }
    }
}

// Focus pause: stop the ambient loop without touching the transient cue buffers.
pub fn ambientStop() void {
    if (g_ambient) |b| std_audio.audioStop(b);
    g_ambient_running = false;
}

// Resume: restart the ambient loop at most once, and only while audio is open.
// The cue replay protocol inside std_audio rewinds a previously played buffer.
pub fn ambientStart() void {
    if (!g_started) return;
    if (g_ambient_running) return;
    if (playBuffer(g_ambient, true)) {
        g_ambient_running = true;
        logOnce(&g_logged_ambient, "audio: ambient started");
    }
}

pub fn stop() void {
    if (g_started) {
        stopBuffer(g_ambient);
        stopBuffer(g_hit0);
        stopBuffer(g_hit1);
        stopBuffer(g_subdue);
        stopBuffer(g_kill);
        stopBuffer(g_bosskill);
        std_audio.audioClose();
    }
    g_ambient = null;
    g_hit0 = null;
    g_hit1 = null;
    g_subdue = null;
    g_kill = null;
    g_bosskill = null;
    g_started = false;
    g_ambient_running = false;
    g_volume_applied = -1;
    g_flow = flow.init();
}

pub fn setVolume(v: i32) void {
    std_audio.audioSetVolume(v);
}

pub fn update(g: *def.GameState) void {
    if (g_volume_applied != options.current.volume) {
        std_audio.audioSetVolume(options.current.volume);
        g_volume_applied = options.current.volume;
    }
    const plan = flow.take(&g_flow, &g.cue_mask);
    if (plan.hit) {
        if (plan.hit_slot == 0) {
            _ = playBuffer(g_hit0, false);
        } else {
            _ = playBuffer(g_hit1, false);
        }
    }
    if (plan.subdue) {
        _ = playBuffer(g_subdue, false);
    }
    if (plan.kill) {
        _ = playBuffer(g_kill, false);
    }
    if (plan.bosskill) {
        _ = playBuffer(g_bosskill, false);
    }
}
