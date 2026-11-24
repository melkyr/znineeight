// audio_test.zig — native Linux tests for M12 Task 1 (std_audio static
// buffers + WAV load, §31).
//
// Build/run (repo root):
//   "$ZIG" -fsafe -W -osl --output-dir "$OUT" \
//       examples/z98/undersanded/tests/audio_test.zig
//   sh "$OUT/build_target.sh" linux "$OUT/audio_test"
//   "$OUT/audio_test"
//
// No Windows headers are imported: the parser, replay/volume command
// sequences, and static caps all live in the pure std_audio_core module.
// Prints `ok - <case>` / `FAIL - <case>`; non-zero exit on any failure.

const io = @import("std_io");
const os = @import("std_os");
const arena_mod = @import("std_arena");
const file_mod = @import("std_file");
const core = @import("std_audio_core");

const PAL_SRC = "sf/src/std_dsound_pal.zig";

const WavCase = struct {
    name: []const u8,
    path: []const u8,
    data_len: usize,
};

const WAV_CASES = [_]WavCase{
    .{ .name = "wav_accept_ambient", .path = "examples/z98/undersanded/assets/audio/ambient.wav", .data_len = 3969000 },
    .{ .name = "wav_accept_hit", .path = "examples/z98/undersanded/assets/audio/hit.wav", .data_len = 22050 },
    .{ .name = "wav_accept_subdue", .path = "examples/z98/undersanded/assets/audio/subdue.wav", .data_len = 44100 },
    .{ .name = "wav_accept_kill", .path = "examples/z98/undersanded/assets/audio/kill.wav", .data_len = 44100 },
    .{ .name = "wav_accept_bosskill", .path = "examples/z98/undersanded/assets/audio/bosskill.wav", .data_len = 132300 },
};

const MOCK_MAX: usize = 8;
const OP_STOP: u8 = 1;
const OP_SETPOS: u8 = 2;
const OP_PLAY: u8 = 3;

var fails: usize = 0;
var g_file_buf: [4300000]u8 = undefined;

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

fn indexOf(haystack: []const u8, needle: []const u8) i32 {
    if (needle.len == 0) return 0;
    if (needle.len > haystack.len) return -1;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (eq(haystack[i .. i + needle.len], needle)) return @intCast(i32, i);
    }
    return -1;
}

fn putU16(b: []u8, off: usize, v: u16) void {
    b[off] = @intCast(u8, v & 0xFF);
    b[off + 1] = @intCast(u8, (v >> 8) & 0xFF);
}

fn putU32(b: []u8, off: usize, v: u32) void {
    b[off] = @intCast(u8, v & 0xFF);
    b[off + 1] = @intCast(u8, (v >> 8) & 0xFF);
    b[off + 2] = @intCast(u8, (v >> 16) & 0xFF);
    b[off + 3] = @intCast(u8, (v >> 24) & 0xFF);
}

fn putTag(b: []u8, off: usize, tag: []const u8) void {
    var i: usize = 0;
    while (i < 4) : (i += 1) b[off + i] = tag[i];
}

// A standard 44-byte WAV header. `declared` is the data-chunk size field;
// `actual` is how many PCM bytes are copied and how the RIFF size is computed.
fn makeWav(b: []u8, tag: u16, channels: u16, rate: u32, bits: u16, declared: u32, actual: usize) usize {
    putTag(b, 0, "RIFF");
    putU32(b, 4, @intCast(u32, 36 + actual));
    putTag(b, 8, "WAVE");
    putTag(b, 12, "fmt ");
    putU32(b, 16, 16);
    putU16(b, 20, tag);
    putU16(b, 22, channels);
    putU32(b, 24, rate);
    putU32(b, 28, rate * @intCast(u32, channels) * 2);
    putU16(b, 32, channels * 2);
    putU16(b, 34, bits);
    putTag(b, 36, "data");
    putU32(b, 40, declared);
    var i: usize = 0;
    while (i < actual) : (i += 1) b[44 + i] = 0;
    return 44 + actual;
}

fn tAcceptOne(c: WavCase) bool {
    const data = readFile(c.path) orelse return false;
    const info = core.parseWav(data) catch return false;
    if (info.data_len != c.data_len) return false;
    if (info.data_offset != 44) return false;
    if (info.data_len > core.WAV_MAX_DATA) return false;
    return data.len == 44 + c.data_len;
}

fn tRejectNonRiff() bool {
    var b: [256]u8 = undefined;
    const n = makeWav(b[0..], 1, 1, 22050, 16, 4, 4);
    putTag(b[0..], 0, "RIFX");
    core.parseWav(b[0..n]) catch |e| return e == error.NotRiff;
    return false;
}

fn tRejectNonWave() bool {
    var b: [256]u8 = undefined;
    const n = makeWav(b[0..], 1, 1, 22050, 16, 4, 4);
    putTag(b[0..], 8, "AVI ");
    core.parseWav(b[0..n]) catch |e| return e == error.NotWave;
    return false;
}

fn tRejectNonPcm() bool {
    var b: [256]u8 = undefined;
    const n = makeWav(b[0..], 3, 1, 22050, 16, 4, 4);
    core.parseWav(b[0..n]) catch |e| return e == error.NotPcm;
    return false;
}

fn tRejectStereo() bool {
    var b: [256]u8 = undefined;
    const n = makeWav(b[0..], 1, 2, 22050, 16, 4, 4);
    core.parseWav(b[0..n]) catch |e| return e == error.WrongChannels;
    return false;
}

fn tReject44100() bool {
    var b: [256]u8 = undefined;
    const n = makeWav(b[0..], 1, 1, 44100, 16, 4, 4);
    core.parseWav(b[0..n]) catch |e| return e == error.WrongRate;
    return false;
}

fn tRejectBits() bool {
    var b: [256]u8 = undefined;
    const n = makeWav(b[0..], 1, 1, 22050, 8, 4, 4);
    core.parseWav(b[0..n]) catch |e| return e == error.WrongBits;
    return false;
}

fn tRejectTruncated() bool {
    var b: [256]u8 = undefined;
    const n = makeWav(b[0..], 1, 1, 22050, 16, 100, 10);
    core.parseWav(b[0..n]) catch |e| {
        if (e == error.MalformedChunk) return true;
        if (e == error.Truncated) return true;
        return false;
    };
    return false;
}

fn tRejectMalformedChunk() bool {
    var b: [256]u8 = undefined;
    const n = makeWav(b[0..], 1, 1, 22050, 16, 4, 4);
    putU32(b[0..], 16, 100);
    core.parseWav(b[0..n]) catch |e| {
        if (e == error.MalformedChunk) return true;
        if (e == error.Truncated) return true;
        return false;
    };
    return false;
}

fn tRejectOversize() bool {
    var b: [128]u8 = undefined;
    const n = makeWav(b[0..], 1, 1, 22050, 16, 4000002, 0);
    core.parseWav(b[0..n]) catch |e| return e == error.TooLarge;
    return false;
}

fn tRejectMissingFmt() bool {
    var b: [128]u8 = undefined;
    putTag(b[0..], 0, "RIFF");
    putU32(b[0..], 4, 16);
    putTag(b[0..], 8, "WAVE");
    putTag(b[0..], 12, "data");
    putU32(b[0..], 16, 4);
    b[20] = 0;
    b[21] = 0;
    b[22] = 0;
    b[23] = 0;
    core.parseWav(b[0..24]) catch |e| return e == error.MissingFmt;
    return false;
}

fn tRejectMissingData() bool {
    var b: [128]u8 = undefined;
    _ = makeWav(b[0..], 1, 1, 22050, 16, 0, 0);
    putU32(b[0..], 4, 28);
    core.parseWav(b[0..36]) catch |e| return e == error.MissingData;
    return false;
}

fn tRejectEmptyData() bool {
    var b: [256]u8 = undefined;
    const n = makeWav(b[0..], 1, 1, 22050, 16, 0, 0);
    core.parseWav(b[0..n]) catch |e| return e == error.EmptyData;
    return false;
}

const MockBuffer = struct {
    count: usize,
    ops: [MOCK_MAX]u8,
    args: [MOCK_MAX]u32,
};

fn mockStop(ctx: *void) void {
    const m: *MockBuffer = @ptrCast(*MockBuffer, ctx);
    if (m.count < MOCK_MAX) {
        m.ops[m.count] = OP_STOP;
        m.args[m.count] = 0;
    }
    m.count += 1;
}

fn mockSetPos(ctx: *void, pos: u32) void {
    const m: *MockBuffer = @ptrCast(*MockBuffer, ctx);
    if (m.count < MOCK_MAX) {
        m.ops[m.count] = OP_SETPOS;
        m.args[m.count] = pos;
    }
    m.count += 1;
}

fn mockPlay(ctx: *void, flags: u32) void {
    const m: *MockBuffer = @ptrCast(*MockBuffer, ctx);
    if (m.count < MOCK_MAX) {
        m.ops[m.count] = OP_PLAY;
        m.args[m.count] = flags;
    }
    m.count += 1;
}

fn tSecondFire(cue: []const u8) bool {
    _ = cue;
    var m = MockBuffer{
        .count = 0,
        .ops = [MOCK_MAX]u8{ 0, 0, 0, 0, 0, 0, 0, 0 },
        .args = [MOCK_MAX]u32{ 0, 0, 0, 0, 0, 0, 0, 0 },
    };
    var ctl = core.BufferControl{
        .ctx = @ptrCast(*void, &m),
        .stop = mockStop,
        .setCurrentPosition = mockSetPos,
        .play = mockPlay,
    };

    core.fireCue(&ctl, false, false);
    if (m.count != 1 or m.ops[0] != OP_PLAY or m.args[0] != 0) return false;
    if (core.playFlags(false) != 0) return false;
    if (core.playFlags(true) != core.DSBPLAY_LOOPING) return false;

    m.count = 0;
    core.fireCue(&ctl, false, true);
    if (m.count != 3) return false;
    if (m.ops[0] != OP_STOP) return false;
    if (m.ops[1] != OP_SETPOS or m.args[1] != 0) return false;
    if (m.ops[2] != OP_PLAY or m.args[2] != 0) return false;
    return true;
}

const MockVolume = struct {
    count: usize,
    last: i32,
};

fn mockSetVolume(ctx: *void, volume: i32) void {
    const m: *MockVolume = @ptrCast(*MockVolume, ctx);
    m.count += 1;
    m.last = volume;
}

fn tVolumeMapping() bool {
    if (core.dsVolume(0) != -10000) return false;
    if (core.dsVolume(100) != 0) return false;
    if (core.dsVolume(1) != -9900) return false;
    if (core.dsVolume(50) != -5000) return false;
    if (core.dsVolume(37) != -6300) return false;
    if (core.dsVolume(101) != 0) return false;
    if (core.dsVolume(150) != 0) return false;
    if (core.dsVolume(-1) != -10000) return false;
    if (core.dsVolume(-100) != -10000) return false;
    return true;
}

fn tVolumePath() bool {
    var m = MockVolume{ .count = 0, .last = 0 };
    var vc = core.VolumeControl{
        .ctx = @ptrCast(*void, &m),
        .setVolume = mockSetVolume,
    };
    core.applyVolume(&vc, 100);
    if (m.count != 1 or m.last != 0) return false;
    core.applyVolume(&vc, 0);
    if (m.count != 2 or m.last != -10000) return false;
    core.applyVolume(&vc, 37);
    if (m.count != 3 or m.last != -6300) return false;
    core.applyVolume(&vc, 150);
    if (m.count != 4 or m.last != 0) return false;
    return true;
}

fn tCapsPinned() bool {
    if (core.STATIC_CAPS != 0x00008082) return false;
    if (core.STATIC_CAPS != (core.DSBCAPS_GLOBALFOCUS | core.DSBCAPS_STATIC | core.DSBCAPS_CTRLVOLUME)) return false;
    if ((core.STATIC_CAPS & core.DSBCAPS_CTRLVOLUME) == 0) return false;
    if ((core.STATIC_CAPS & core.DSBCAPS_LOCHARDWARE) != 0) return false;
    if (core.DSSCL_NORMAL != 1) return false;
    return true;
}

fn tPalTypesAndCaps() bool {
    const src = readFile(PAL_SRC) orelse return false;
    if (!contains(src, "SetCurrentPosition: extern \"stdcall\" fn(iface: *void, pos: u32) u32")) return false;
    if (!contains(src, "SetVolume: extern \"stdcall\" fn(iface: *void, volume: i32) u32")) return false;
    if (!contains(src, "STATIC_CAPS")) return false;
    if (!contains(src, "DSSCL_NORMAL")) return false;
    if (contains(src, "LOCHARDWARE")) return false;
    const p_set = indexOf(src, "SetCurrentPosition:");
    const p_fmt = indexOf(src, "SetFormat:");
    const p_vol = indexOf(src, "SetVolume:");
    const p_stop = indexOf(src, "Stop:");
    if (p_set < 0 or p_fmt < 0 or p_vol < 0 or p_stop < 0) return false;
    if (!(p_set < p_fmt and p_fmt < p_vol and p_vol < p_stop)) return false;
    return true;
}

pub fn main() void {
    var i: usize = 0;
    while (i < WAV_CASES.len) : (i += 1) {
        const c = WAV_CASES[i];
        report(c.name, tAcceptOne(c));
    }

    report("wav_reject_non_riff", tRejectNonRiff());
    report("wav_reject_non_wave", tRejectNonWave());
    report("wav_reject_non_pcm", tRejectNonPcm());
    report("wav_reject_stereo", tRejectStereo());
    report("wav_reject_44100", tReject44100());
    report("wav_reject_bits", tRejectBits());
    report("wav_reject_truncated", tRejectTruncated());
    report("wav_reject_malformed_chunk", tRejectMalformedChunk());
    report("wav_reject_oversize", tRejectOversize());
    report("wav_reject_missing_fmt", tRejectMissingFmt());
    report("wav_reject_missing_data", tRejectMissingData());
    report("wav_reject_empty_data", tRejectEmptyData());

    report("cue_second_fire_hit", tSecondFire("hit"));
    report("cue_second_fire_subdue", tSecondFire("subdue"));
    report("cue_second_fire_kill", tSecondFire("kill"));
    report("cue_second_fire_bosskill", tSecondFire("bosskill"));

    report("volume_mapping", tVolumeMapping());
    report("volume_ctrlvolume_path", tVolumePath());
    report("static_caps_pinned", tCapsPinned());
    report("pal_typed_slots_and_no_lochw", tPalTypesAndCaps());

    if (fails != 0) os.exit(1);
    io.write("audio_test PASS\n");
}
