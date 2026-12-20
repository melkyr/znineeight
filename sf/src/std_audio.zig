// std_audio.zig — Z98 std lib L2: DirectSound static-buffer audio.
//
// Public API (M12 Task 1): audioOpen, audioLoadWav, audioPlay, audioStop,
// audioSetVolume, audioClose. This is the DirectSound wrapper only; the pure
// WAV parser and replay/volume command sequences live in std_audio_core.zig so
// native tests never import <windows.h>.
//
// Static buffers, no streaming: audioLoadWav parses a committed-style RIFF/WAVE
// (PCM16 mono 22050 Hz) into module-owned storage, creates a DirectSound buffer
// with DSBCAPS_GLOBALFOCUS|DSBCAPS_STATIC|DSBCAPS_CTRLVOLUME, Lock/copy/Unlock,
// and leaves it stopped. The first audioPlay calls Play(0, 0, flags); later
// plays replay with Stop -> SetCurrentPosition(0) -> Play. No callback, no
// thread, no heap. Audio is never fatal: every failure returns null/void.

const core = @import("std_audio_core.zig");
const pal = @import("std_dsound_pal.zig");
const file_mod = @import("std_file.zig");
const arena_mod = @import("std_arena.zig");

pub const AudioError = error{
    OpenFailed,
    BufferFailed,
    LoadFailed,
    InvalidWav,
    TooLarge,
    OutOfMemory,
    NotOpen,
};

const MAX_BUFFERS: usize = 8;
const POOL_BYTES: usize = 6 * 1024 * 1024;

const AudioState = struct {
    st: pal.StaticState,
};

const BufferState = struct {
    st: pal.StaticBuffer,
    pcm: [*]const u8,
    len: usize,
    played: bool,
};

pub const Audio = struct { opaque: *AudioState };
pub const Buffer = struct { opaque: *BufferState };

var g_audio_state: AudioState = undefined;
var g_audio: Audio = undefined;
var g_audio_opened: bool = false;

var g_buffers: [MAX_BUFFERS]BufferState = undefined;
var g_buffer_objs: [MAX_BUFFERS]Buffer = undefined;
var g_buffer_used: [MAX_BUFFERS]bool = [MAX_BUFFERS]bool{ false, false, false, false, false, false, false, false };

var g_pcm_pool: [POOL_BYTES]u8 = undefined;
var g_pcm_used: usize = 0;
var g_volume: i32 = 100;
var g_last_play_ok: bool = false;

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn ctlStop(ctx: *void) void {
    const sb: *pal.StaticBuffer = @ptrCast(*pal.StaticBuffer, ctx);
    _ = pal.staticStop(sb);
}

fn ctlSetCurrentPosition(ctx: *void, pos: u32) void {
    const sb: *pal.StaticBuffer = @ptrCast(*pal.StaticBuffer, ctx);
    _ = pal.staticSetCurrentPosition(sb, pos);
}

fn ctlPlay(ctx: *void, flags: u32) void {
    const sb: *pal.StaticBuffer = @ptrCast(*pal.StaticBuffer, ctx);
    var loop: bool = false;
    if (flags != 0) loop = true;
    g_last_play_ok = pal.staticPlay(sb, loop) == 0;
}

fn ctlSetVolume(ctx: *void, volume: i32) void {
    const sb: *pal.StaticBuffer = @ptrCast(*pal.StaticBuffer, ctx);
    _ = pal.staticSetVolume(sb, volume);
}

// M16/P45: the game window handle is the real SetCooperativeLevel recipient.
// A null handle remains legal for headless probes (the historical behaviour).
pub fn audioOpen(window: *void) ?*Audio {
    if (g_audio_opened) return null;
    const rc = pal.staticOpen(window, &g_audio_state.st);
    if (rc != 0) return null;
    g_audio_opened = true;
    g_audio.opaque = &g_audio_state;
    return &g_audio;
}

pub fn audioLoadWav(path: []const u8) ?*Buffer {
    if (!g_audio_opened) return null;

    var idx: usize = 0;
    while (idx < MAX_BUFFERS) : (idx += 1) {
        if (!g_buffer_used[idx]) break;
    }
    if (idx == MAX_BUFFERS) return null;

    const start = g_pcm_used;
    var arena = arena_mod.init(g_pcm_pool[start..]);
    const bytes = file_mod.readAll(&arena, path) catch return null;
    const info = core.parseWav(bytes) catch return null;

    const bs = &g_buffers[idx];
    bs.st.dsbuf = nullVoid();
    bs.st.bytes = 0;
    bs.pcm = @ptrCast([*]const u8, &g_pcm_pool[start + info.data_offset]);
    bs.len = info.data_len;
    bs.played = false;

    const data_bytes: u32 = @intCast(u32, info.data_len);
    const rc = pal.staticCreate(&g_audio_state.st, &bs.st, bs.pcm, data_bytes, core.WAV_RATE, core.WAV_CHANNELS);
    if (rc != 0) return null;

    _ = pal.staticSetVolume(&bs.st, core.dsVolume(g_volume));
    g_pcm_used = start + bytes.len;
    g_buffer_used[idx] = true;
    g_buffer_objs[idx].opaque = bs;
    return &g_buffer_objs[idx];
}

pub fn audioPlay(buf: *Buffer, loop: bool) bool {
    if (!g_audio_opened) return false;
    const bs = buf.opaque;
    var ctl = core.BufferControl{
        .ctx = @ptrCast(*void, &bs.st),
        .stop = ctlStop,
        .setCurrentPosition = ctlSetCurrentPosition,
        .play = ctlPlay,
    };
    g_last_play_ok = false;
    core.fireCue(&ctl, loop, bs.played);
    bs.played = true;
    return g_last_play_ok;
}

pub fn audioStop(buf: *Buffer) void {
    if (!g_audio_opened) return;
    _ = pal.staticStop(&buf.opaque.st);
}

pub fn audioSetVolume(v: i32) void {
    g_volume = core.clampVolume(v);
    if (!g_audio_opened) return;
    var i: usize = 0;
    while (i < MAX_BUFFERS) : (i += 1) {
        if (g_buffer_used[i]) {
            var vc = core.VolumeControl{
                .ctx = @ptrCast(*void, &g_buffers[i].st),
                .setVolume = ctlSetVolume,
            };
            core.applyVolume(&vc, g_volume);
        }
    }
}

pub fn audioClose() void {
    if (!g_audio_opened) return;
    var i: usize = 0;
    while (i < MAX_BUFFERS) : (i += 1) {
        if (g_buffer_used[i]) {
            pal.staticRelease(&g_buffers[i].st);
            g_buffer_used[i] = false;
        }
    }
    pal.staticClose(&g_audio_state.st);
    g_audio_opened = false;
    g_pcm_used = 0;
}
