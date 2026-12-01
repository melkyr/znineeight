// dsound_probe.zig — UNDERSANDED M12 DirectSound SLOW evidence (spec §31).
//
// EVIDENCE ONLY, never part of the native gate. Opens DirectSound, loads the
// five committed WAVs, exercises Play/Stop/replay/SetVolume on static buffers,
// and prints deterministic markers. Missing device/driver prints a loud skip
// and exits 0 (audio is never fatal).
//
// Run via tests/run_dsound_probe.sh (loud skip when Wine is unavailable).

// MinGW's dsound.h needs mmsystem.h's WAVEFORMATEX before it is parsed. The
// GUI app gets that ordering incidentally via std_gfx; the probe is headless
// so it must bring the Windows base + multimedia headers in first.
@cInclude("<windows.h>");
@cInclude("<mmsystem.h>");

const io = @import("std_io");
const os = @import("std_os");
const audio = @import("std_audio");

fn mark(s: []const u8) void {
    io.write("DSPROBE ");
    io.write(s);
    io.write("\n");
}

fn nullWindow() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn fail(what: []const u8) *audio.Buffer {
    io.write("DSPROBE fail ");
    io.write(what);
    io.write("\n");
    os.exit(1);
    return undefined;
}

fn loadOrDie(path: []const u8, what: []const u8) *audio.Buffer {
    if (audio.audioLoadWav(path)) |b| return b;
    return fail(what);
}

pub fn main() void {
    _ = audio.audioOpen(nullWindow()) orelse {
        mark("skip no-device");
        return;
    };
    mark("open=1");

    const ambient = loadOrDie("assets/audio/ambient.wav", "load-ambient");
    mark("load=ambient");
    const hit = loadOrDie("assets/audio/hit.wav", "load-hit");
    mark("load=hit");
    const subdue = loadOrDie("assets/audio/subdue.wav", "load-subdue");
    mark("load=subdue");
    const kill = loadOrDie("assets/audio/kill.wav", "load-kill");
    mark("load=kill");
    const bosskill = loadOrDie("assets/audio/bosskill.wav", "load-bosskill");
    mark("load=bosskill");

    audio.audioSetVolume(100);
    mark("volume=100");
    _ = audio.audioPlay(hit, false);
    mark("play=hit");
    io.sleepMs(40);
    audio.audioStop(hit);
    mark("stop=hit");

    // Replay protocol: a stopped/finished buffer must rewind before Play.
    _ = audio.audioPlay(hit, false);
    mark("replay=hit");
    io.sleepMs(40);
    audio.audioStop(hit);
    mark("stop=hit2");

    _ = audio.audioPlay(subdue, false);
    mark("play=subdue");
    io.sleepMs(20);
    _ = audio.audioPlay(kill, false);
    mark("play=kill");
    io.sleepMs(20);
    _ = audio.audioPlay(bosskill, false);
    mark("play=bosskill");
    io.sleepMs(20);

    _ = audio.audioPlay(ambient, true);
    mark("play=ambient");
    io.sleepMs(60);
    audio.audioStop(ambient);
    mark("stop=ambient");

    audio.audioSetVolume(0);
    mark("volume=0");
    audio.audioSetVolume(100);
    mark("volume=100");

    audio.audioStop(subdue);
    audio.audioStop(kill);
    audio.audioStop(bosskill);
    mark("stop=all");
    audio.audioClose();
    mark("close=1");
    mark("ok");
}
