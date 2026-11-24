// audio.zig — UNDERSANDED M12 Windows audio owner (spec §31).
//
// Ambient plus four transient cues over std_audio's static DirectSound buffers.
// All decisions live in audio_flow.zig; the cue bits are raised by the pure
// fight/expedition path and consumed once per GUI frame. Missing device or file
// degrades silently: no cue or ambient call is ever fatal.

const std_audio = @import("std_audio");
const flow = @import("audio_flow.zig");
const def = @import("def.zig");
const paths = @import("paths.zig");

const PATH_BUF: usize = 512;

var g_started: bool = false;
var g_flow: flow.Flow = flow.Flow{ .ambient_started = false, .hit_next = 0 };
var g_ambient: ?*std_audio.Buffer = null;
var g_hit0: ?*std_audio.Buffer = null;
var g_hit1: ?*std_audio.Buffer = null;
var g_subdue: ?*std_audio.Buffer = null;
var g_kill: ?*std_audio.Buffer = null;
var g_bosskill: ?*std_audio.Buffer = null;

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

pub fn start(exe_dir: []const u8) void {
    if (g_started) return;
    if (std_audio.audioOpen() == null) return;
    g_started = true;

    std_audio.audioSetVolume(100);
    g_ambient = loadCue(exe_dir, "ambient.wav");
    g_hit0 = loadCue(exe_dir, "hit.wav");
    g_hit1 = loadCue(exe_dir, "hit.wav");
    g_subdue = loadCue(exe_dir, "subdue.wav");
    g_kill = loadCue(exe_dir, "kill.wav");
    g_bosskill = loadCue(exe_dir, "bosskill.wav");

    if (flow.takeAmbient(&g_flow)) {
        if (g_ambient) |b| std_audio.audioPlay(b, true);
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
    g_flow = flow.init();
}

pub fn setVolume(v: i32) void {
    std_audio.audioSetVolume(v);
}

pub fn update(g: *def.GameState) void {
    const plan = flow.take(&g_flow, &g.cue_mask);
    if (plan.hit) {
        if (plan.hit_slot == 0) {
            if (g_hit0) |b| std_audio.audioPlay(b, false);
        } else {
            if (g_hit1) |b| std_audio.audioPlay(b, false);
        }
    }
    if (plan.subdue) {
        if (g_subdue) |b| std_audio.audioPlay(b, false);
    }
    if (plan.kill) {
        if (g_kill) |b| std_audio.audioPlay(b, false);
    }
    if (plan.bosskill) {
        if (g_bosskill) |b| std_audio.audioPlay(b, false);
    }
}
