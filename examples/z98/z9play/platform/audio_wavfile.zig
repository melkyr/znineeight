// audio_wavfile.zig — platform facade for the shared WAV sink (Task 37).
//
// The canonical WAV header/output path implementation now lives in
// `../wav.zig` so main.zig, ui.zig and the legacy platform import share one
// sink. This module keeps the existing platform-level public API
// (`setOutputPath`/open/write/close/drain) as thin forwarding wrappers for
// tests/audio_test.zig and tests/player_test.zig.

const wav = @import("../wav.zig");
const audio = @import("audio.zig");

pub const AudioError = audio.AudioError;
pub const AudioOut = audio.AudioOut;

pub fn setOutputPath(path: []const u8) void {
    wav.setOutputPath(path);
}

pub fn open(rate: u32, channels: u8) AudioError!*void {
    return wav.open(rate, channels);
}

pub fn write(state: *void, samples: []const i16) AudioError!usize {
    return wav.write(state, samples);
}

pub fn drain(state: *void) AudioError!void {
    return wav.drain(state);
}

pub fn close(state: *void) void {
    wav.close(state);
}

// This facade preserves the platform module's free-function vtable entries;
// callers still assemble the `audio.AudioOut` literal inline (compiler defect
// D8 — never return the vtable struct by value).
