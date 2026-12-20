// playback.zig — shared playback audio wrappers and backend selection for
// z9play interactive CLI (main.zig) and TUI (ui.zig) (Task 37).
//
// Owns the mix/discard AudioOut wrappers, volume state, start/loop sink
// selection helpers, and Z9PLAY_WAV_OUT/platform backend selection so main.zig
// and ui.zig no longer duplicate them. The wrapper vtable literals are still
// assembled into caller-owned `audio.AudioOut` structs via `initMix`/
// `initDiscard` (compiler defect D8: never return the vtable struct by value).
//
// Pure Z98: free functions only, no generics, strict `@intCast`.

const std = @import("std");
const std_mem = @import("std_mem");
const audio = @import("platform/audio.zig");
const wav = @import("wav.zig");
const oss = @import("platform/audio_oss.zig");
const awin = @import("platform/audio_win9x.zig");
const player = @import("player.zig");

pub const AUDIO_MIX_MAX: usize = 88200; // ring capacity (interleaved i16)

// Backend selection failures: WavOpen is the hermetic Z9PLAY_WAV_OUT sink,
// DeviceOpen is the platform OSS / Win9x waveOut device.
pub const BackendOpenError = error{ WavOpen, DeviceOpen };

var playback_mix_buf: [AUDIO_MIX_MAX]i16;
var playback_mix_vol: u8 = 80;
var playback_real: audio.AudioOut;
var playback_discard_ctx: u8 = 0;

// --- shared mix/discard wrappers ------------------------------------------

pub fn mixOpen(rate: u32, channels: u8) audio.AudioError!*void {
    return playback_real.open_fn(rate, channels);
}

pub fn mixWrite(state: *void, samples: []const i16) audio.AudioError!usize {
    var off: usize = 0;
    while (off < samples.len) {
        var n: usize = samples.len - off;
        if (n > AUDIO_MIX_MAX) n = AUDIO_MIX_MAX;
        if (playback_mix_vol == 100) {
            // Unity volume is an exact scale; copy in bulk instead of per sample.
            var dst: [*]u8 = @ptrCast([*]u8, &playback_mix_buf[0]);
            var src: [*]const u8 = @ptrCast([*]const u8, samples.ptr) + off * @sizeOf(i16);
            std_mem.copyU8(dst, src, n * @sizeOf(i16));
        } else {
            var i: usize = 0;
            while (i < n) : (i += 1) {
                var s: i32 = @intCast(i32, samples[off + i]);
                s = s * @intCast(i32, playback_mix_vol) / 100;
                playback_mix_buf[i] = @intCast(i16, s);
            }
        }
        var w: usize = playback_real.write_fn(state, playback_mix_buf[0..n]) catch return error.WriteFailed;
        if (w != n) return error.WriteFailed;
        off += n;
    }
    return samples.len;
}

pub fn mixClose(state: *void) void {
    playback_real.close_fn(state);
}

pub fn mixDrain(state: *void) audio.AudioError!void {
    playback_real.drain_fn(state) catch return error.DeviceError;
}

pub fn discardOpen(rate: u32, channels: u8) audio.AudioError!*void {
    _ = rate;
    _ = channels;
    return @ptrCast(*void, &playback_discard_ctx);
}

pub fn discardWrite(state: *void, samples: []const i16) audio.AudioError!usize {
    _ = state;
    return samples.len;
}

pub fn discardClose(state: *void) void {
    _ = state;
}

pub fn discardDrain(state: *void) audio.AudioError!void {
    _ = state;
}

// Fill caller-owned AudioOut structs with the shared wrapper vtables.
pub fn initMix(out: *audio.AudioOut) void {
    out.* = audio.AudioOut{
        .open_fn = mixOpen,
        .write_fn = mixWrite,
        .close_fn = mixClose,
        .drain_fn = mixDrain,
        .state = playback_real.state,
    };
}

pub fn initDiscard(out: *audio.AudioOut) void {
    out.* = audio.AudioOut{
        .open_fn = discardOpen,
        .write_fn = discardWrite,
        .close_fn = discardClose,
        .drain_fn = discardDrain,
        .state = @ptrCast(*void, &playback_discard_ctx),
    };
}

pub fn backendState() *void {
    return playback_real.state;
}

pub fn closeBackend() void {
    playback_real.close_fn(playback_real.state);
}

pub fn drainBackend() audio.AudioError!void {
    playback_real.drain_fn(playback_real.state) catch return error.DeviceError;
}

// --- volume / start / loop setup ------------------------------------------

pub fn setVolume(vol: u8) void {
    playback_mix_vol = vol;
}

// Apply the shared mix volume and mirror it into the Player's reported volume.
pub fn configureVolume(pl: *player.Player, vol: u8) void {
    playback_mix_vol = vol;
    pl.volume = vol;
}

// `--start`: decode into the discard sink until the offset, then switch to the
// real mix sink. Without a start offset the mix sink is the first audio out.
pub fn initialAudio(mix_ao: *const audio.AudioOut, discard_ao: *const audio.AudioOut, start_ms: u64) *const audio.AudioOut {
    if (start_ms > 0) return discard_ao;
    return mix_ao;
}

// --- backend selection -----------------------------------------------------

pub fn openBackend(rate: u32, channels: u8) BackendOpenError!void {
    var wav_env: []const u8 = "Z9PLAY_WAV_OUT";
    var use_wav: bool = false;
    var env_path: []const u8 = "";
    if (std.os.env(wav_env)) |e| {
        use_wav = true;
        env_path = e;
    }
    if (use_wav) {
        wav.setOutputPath(env_path);
        var ctx: *void = wav.open(rate, channels) catch return error.WavOpen;
        playback_real = audio.AudioOut{
            .open_fn = wav.open,
            .write_fn = wav.write,
            .close_fn = wav.close,
            .drain_fn = wav.drain,
            .state = ctx,
        };
        return;
    } else if (@isWindows()) {
        var wctx: *void = awin.open(rate, channels) catch return error.DeviceOpen;
        playback_real = audio.AudioOut{
            .open_fn = awin.open,
            .write_fn = awin.write,
            .close_fn = awin.close,
            .drain_fn = awin.drain,
            .state = wctx,
        };
        return;
    } else {
        var octx: *void = oss.open(rate, channels) catch return error.DeviceOpen;
        playback_real = audio.AudioOut{
            .open_fn = oss.open,
            .write_fn = oss.write,
            .close_fn = oss.close,
            .drain_fn = oss.drain,
            .state = octx,
        };
        return;
    }
}
