// std_audio_core.zig — Z98 pure core for UNDERSANDED M12 audio.
//
// No Windows headers, no PAL imports, no heap, no file I/O: the RIFF/WAVE
// parser, the cue replay/volume command sequences, the DirectSound static caps,
// and the 0..100 -> hundredths-of-dB volume mapping. The Windows wrapper
// std_audio.zig owns static storage and the DirectSound static-buffer calls;
// this module stays native-testable (the binding M12 test model runs without
// Wine, so native drivers must not pull in <windows.h>).
//
// WAV contract (§31): RIFF/WAVE, PCM (format 1), 16-bit, mono, 22050 Hz only.
// The committed five WAVs are accepted; stereo, 44.1 kHz, non-PCM, truncated
// data, malformed chunk sizes, and data > 4,000,000 bytes are rejected.

pub const WAV_MAX_DATA: usize = 4000000;
pub const WAV_RATE: u32 = 22050;
pub const WAV_CHANNELS: u16 = 1;
pub const WAV_BITS: u16 = 16;
pub const WAV_BLOCK_ALIGN: u16 = 2;

// DirectSound static-buffer constants (§31). CTRLVOLUME is mandatory and
// LOCHARDWARE is never set; DSSCL_NORMAL is the cooperative level.
pub const DSBCAPS_LOCHARDWARE: u32 = 0x00000004;
pub const DSBCAPS_STATIC: u32 = 0x00000002;
pub const DSBCAPS_GLOBALFOCUS: u32 = 0x00008000;
pub const DSBCAPS_CTRLVOLUME: u32 = 0x00000080;
pub const STATIC_CAPS: u32 = DSBCAPS_GLOBALFOCUS | DSBCAPS_STATIC | DSBCAPS_CTRLVOLUME;
pub const DSSCL_NORMAL: u32 = 1;
pub const DSBPLAY_LOOPING: u32 = 0x00000001;

pub const WavError = error{
    TooLarge,
    NotRiff,
    NotWave,
    MalformedChunk,
    MissingFmt,
    MissingData,
    BadFormat,
    NotPcm,
    WrongChannels,
    WrongRate,
    WrongBits,
    WrongBlockAlign,
    EmptyData,
    Truncated,
};

pub const WavInfo = struct {
    data_offset: usize,
    data_len: usize,
};

fn bytesEq(b: []const u8, off: usize, tag: []const u8) bool {
    if (off + tag.len > b.len) return false;
    var i: usize = 0;
    while (i < tag.len) : (i += 1) {
        if (b[off + i] != tag[i]) return false;
    }
    return true;
}

fn u16le(b: []const u8, off: usize) u16 {
    return @intCast(u16, b[off]) | (@intCast(u16, b[off + 1]) << 8);
}

fn u32le(b: []const u8, off: usize) u32 {
    var v: u32 = @intCast(u32, b[off]);
    v = v | (@intCast(u32, b[off + 1]) << 8);
    v = v | (@intCast(u32, b[off + 2]) << 16);
    v = v | (@intCast(u32, b[off + 3]) << 24);
    return v;
}

// Parse a whole WAV file held in caller storage. Returns the PCM data span;
// every other chunk is skipped after its declared size is bounds-checked.
pub fn parseWav(b: []const u8) WavError!WavInfo {
    if (b.len < 12) return error.Truncated;
    if (!bytesEq(b, 0, "RIFF")) return error.NotRiff;
    if (!bytesEq(b, 8, "WAVE")) return error.NotWave;

    const riff_size = u32le(b, 4);
    const riff_end: usize = @intCast(usize, riff_size) + 8;
    if (riff_end > b.len) return error.Truncated;
    if (riff_size < 4) return error.MalformedChunk;

    var pos: usize = 12;
    var have_fmt: bool = false;
    var have_data: bool = false;
    var data_offset: usize = 0;
    var data_len: usize = 0;

    while (pos + 8 <= riff_end) {
        const id_off = pos;
        const chunk_size = u32le(b, pos + 4);
        const csz: usize = @intCast(usize, chunk_size);
        pos += 8;

        if (bytesEq(b, id_off, "fmt ")) {
            if (csz < 16) return error.BadFormat;
            if (csz > riff_end - pos) return error.MalformedChunk;
            const format_tag = u16le(b, pos);
            const channels = u16le(b, pos + 2);
            const rate = u32le(b, pos + 4);
            const block_align = u16le(b, pos + 12);
            const bits = u16le(b, pos + 14);
            if (format_tag != 1) return error.NotPcm;
            if (channels != WAV_CHANNELS) return error.WrongChannels;
            if (rate != WAV_RATE) return error.WrongRate;
            if (bits != WAV_BITS) return error.WrongBits;
            if (block_align != WAV_BLOCK_ALIGN) return error.WrongBlockAlign;
            have_fmt = true;
        } else if (bytesEq(b, id_off, "data")) {
            if (csz > WAV_MAX_DATA) return error.TooLarge;
            if (csz > riff_end - pos) return error.MalformedChunk;
            if (csz == 0) return error.EmptyData;
            if ((csz & 1) != 0) return error.MalformedChunk;
            data_offset = pos;
            data_len = csz;
            have_data = true;
        }

        if (csz > riff_end - pos) return error.MalformedChunk;
        pos += csz;
        if ((chunk_size & 1) != 0) {
            if (pos >= riff_end) return error.MalformedChunk;
            pos += 1;
        }
    }

    if (!have_fmt) return error.MissingFmt;
    if (!have_data) return error.MissingData;
    if (data_len > WAV_MAX_DATA) return error.TooLarge;
    return WavInfo{ .data_offset = data_offset, .data_len = data_len };
}

// 0..100 clamped; mapped to DirectSound hundredths-of-dB attenuation.
pub fn clampVolume(v: i32) i32 {
    if (v < 0) return 0;
    if (v > 100) return 100;
    return v;
}

pub fn dsVolume(v: i32) i32 {
    return -10000 + clampVolume(v) * 100;
}

pub fn playFlags(loop: bool) u32 {
    if (loop) return DSBPLAY_LOOPING;
    return 0;
}

// Test seam: the wrapper supplies PAL-backed callbacks; a native mock supplies
// recording callbacks. First fire plays; a replay is Stop -> SetCurrentPosition
// -> Play, in that exact order.
pub const BufferControl = struct {
    ctx: *void,
    stop: fn (*void) void,
    setCurrentPosition: fn (*void, u32) void,
    play: fn (*void, u32) void,
};

pub const VolumeControl = struct {
    ctx: *void,
    setVolume: fn (*void, i32) void,
};

pub fn playCue(c: *const BufferControl, loop: bool) void {
    c.play(c.ctx, playFlags(loop));
}

pub fn replayCue(c: *const BufferControl, loop: bool) void {
    c.stop(c.ctx);
    c.setCurrentPosition(c.ctx, 0);
    c.play(c.ctx, playFlags(loop));
}

pub fn fireCue(c: *const BufferControl, loop: bool, replayed: bool) void {
    if (replayed) {
        replayCue(c, loop);
    } else {
        playCue(c, loop);
    }
}

pub fn applyVolume(c: *const VolumeControl, v: i32) void {
    c.setVolume(c.ctx, dsVolume(v));
}
