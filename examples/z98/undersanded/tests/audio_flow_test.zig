// audio_flow_test.zig — native Linux tests for M12 Task 2 (pure cue flow).
//
// Build/run (repo root):
//   "$ZIG" -fsafe -W -osl --output-dir "$OUT" \
//       examples/z98/undersanded/tests/audio_flow_test.zig
//   sh "$OUT/build_target.sh" linux "$OUT/audio_flow_test"
//   "$OUT/audio_flow_test"
//
// Covers cue bit mapping, clear-once consumption, HIT slot rotation, ambient
// single-start, and a source scan proving the pure path raises bits only.

const io = @import("std_io");
const os = @import("std_os");
const arena_mod = @import("std_arena");
const file_mod = @import("std_file");
const def = @import("../def.zig");
const flow = @import("../audio_flow.zig");
const audio_core = @import("std_audio_core.zig");
const crypto = @import("std_crypto.zig");

const SOURCE_BUF: usize = 200 * 1024;
var g_file_buf: [SOURCE_BUF]u8 = undefined;
var g_big_buf: [5 * 1024 * 1024]u8 = undefined;

const AMBIENT = "examples/z98/undersanded/assets/audio/ambient.wav";
const NOTES = "examples/z98/undersanded/NOTES.md";

const SourceCase = struct {
    path: []const u8,
};

const SOURCES = [_]SourceCase{
    .{ .path = "examples/z98/undersanded/fight.zig" },
    .{ .path = "examples/z98/undersanded/expedition.zig" },
    .{ .path = "examples/z98/undersanded/nav.zig" },
};

const FORBIDDEN = [_][]const u8{
    "std_audio",
    "audio.zig",
    "audio.start",
    "audio.update",
};

var fails: usize = 0;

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

fn tBitMapping() bool {
    var f = flow.init();
    var m: i32 = def.CUE_HIT | def.CUE_SUBDUE | def.CUE_KILL | def.CUE_BOSSKILL;
    const all = flow.take(&f, &m);
    if (m != 0) return false;
    if (!all.hit or all.hit_slot != 0) return false;
    if (!all.subdue or !all.kill or !all.bosskill) return false;

    var fs = flow.init();
    var ms: i32 = def.CUE_SUBDUE;
    const sub = flow.take(&fs, &ms);
    if (sub.hit or !sub.subdue or sub.kill or sub.bosskill) return false;

    var fk = flow.init();
    var mk: i32 = def.CUE_KILL;
    const kill = flow.take(&fk, &mk);
    if (kill.hit or kill.subdue or !kill.kill or kill.bosskill) return false;

    var fb = flow.init();
    var mb: i32 = def.CUE_BOSSKILL;
    const boss = flow.take(&fb, &mb);
    if (boss.hit or boss.subdue or boss.kill or !boss.bosskill) return false;

    var fn0 = flow.init();
    var mn: i32 = 0;
    const none = flow.take(&fn0, &mn);
    if (none.hit or none.subdue or none.kill or none.bosskill) return false;
    return true;
}

fn tClearOnce() bool {
    var f = flow.init();
    var m: i32 = def.CUE_HIT | def.CUE_SUBDUE | def.CUE_KILL | def.CUE_BOSSKILL;
    const first = flow.take(&f, &m);
    if (!first.hit or !first.subdue or !first.kill or !first.bosskill) return false;
    if (m != 0) return false;

    const second = flow.take(&f, &m);
    if (second.hit or second.subdue or second.kill or second.bosskill) return false;
    if (m != 0) return false;
    return true;
}

fn tHitRotation() bool {
    var f = flow.init();
    var m0: i32 = def.CUE_HIT;
    const p0 = flow.take(&f, &m0);
    if (!p0.hit or p0.hit_slot != 0) return false;

    var m1: i32 = def.CUE_HIT;
    const p1 = flow.take(&f, &m1);
    if (!p1.hit or p1.hit_slot != 1) return false;

    var m2: i32 = def.CUE_HIT;
    const p2 = flow.take(&f, &m2);
    if (!p2.hit or p2.hit_slot != 0) return false;
    return true;
}

fn tNonHitDoesNotRotate() bool {
    var f = flow.init();
    var mk: i32 = def.CUE_KILL;
    _ = flow.take(&f, &mk);

    var mh: i32 = def.CUE_HIT;
    const p = flow.take(&f, &mh);
    if (!p.hit or p.hit_slot != 0) return false;
    return true;
}

fn tAmbientSingleStart() bool {
    var f = flow.init();
    if (!flow.takeAmbient(&f)) return false;
    if (flow.takeAmbient(&f)) return false;
    if (flow.takeAmbient(&f)) return false;
    return true;
}

// M16/P45: one-shot failure gate (device open, WAV load, play each log once).
fn tOneShotFailureSeam() bool {
    var logged = false;
    if (!flow.firstFailure(&logged)) return false;
    if (!logged) return false;
    if (flow.firstFailure(&logged)) return false;
    if (flow.firstFailure(&logged)) return false;
    return logged;
}

fn srcHas(path: []const u8, needle: []const u8) bool {
    const s = readFile(path) orelse return false;
    return contains(s, needle);
}

// M16/P45: audioOpen takes the real window handle and audio.zig logs the three
// failure categories through persist with the one-shot gate.
fn tAudioOpenWindowSource() bool {
    const STD_AUDIO = "sf/src/std_audio.zig";
    if (!srcHas(STD_AUDIO, "pub fn audioOpen(window: *void) ?*Audio")) return false;
    if (!srcHas(STD_AUDIO, "pal.staticOpen(window, &g_audio_state.st)")) return false;

    const AUDIO = "examples/z98/undersanded/audio.zig";
    if (!srcHas(AUDIO, "std_audio.audioOpen(window)")) return false;
    if (!srcHas(AUDIO, "persist.logError")) return false;
    if (!srcHas(AUDIO, "flow.firstFailure")) return false;
    if (!srcHas(AUDIO, "g_logged_open")) return false;
    if (!srcHas(AUDIO, "g_logged_load")) return false;
    if (!srcHas(AUDIO, "g_logged_play")) return false;
    if (!srcHas(AUDIO, "play failed")) return false;
    if (!srcHas(AUDIO, "audio: ambient started")) return false;
    if (!srcHas(AUDIO, "g_logged_ambient")) return false;

    const APP = "examples/z98/undersanded/app.zig";
    if (!srcHas(APP, "gfx.gfxNativeState(g).hwnd")) return false;
    return srcHas(APP, "audio.start(exe_dir, writable_dir,");
}

fn hexByteW(out: []u8, at: usize, v: u8) void {
    const digits: []const u8 = "0123456789abcdef";
    if (at + 2 > out.len) return;
    out[at] = digits[v >> 4];
    out[at + 1] = digits[v & 0x0F];
}

// M16/P46 ambient: replaced only ambient.wav with a generated, clearly audible
// CC0/public-domain tune ("Greensleeves"); pinned SHA256 + provenance in NOTES.
fn tAmbientProvenance() bool {
    var arena = arena_mod.init(g_big_buf[0..]);
    const bytes = file_mod.readAll(&arena, AMBIENT) catch return false;
    const info = audio_core.parseWav(bytes) catch return false;

    const count: i64 = @intCast(i64, info.data_len / 2);
    if (count < @intCast(i64, audio_core.WAV_RATE) * 10) return false;

    var sumabs: i64 = 0;
    var peak: i64 = 0;
    var off = info.data_offset;
    const end = info.data_offset + info.data_len;
    while (off + 1 < end) : (off += 2) {
        const lo: i32 = @intCast(i32, bytes[off]);
        const hi: i32 = @intCast(i32, bytes[off + 1]);
        var v: i32 = lo | (hi << 8);
        if (v >= 32768) v -= 65536;
        var a: i64 = @intCast(i64, v);
        if (a < 0) a = 0 - a;
        if (a > peak) peak = a;
        sumabs += a;
    }
    if (peak < 20000) return false;
    if (sumabs / count < 5000) return false;

    var st = crypto.sha256Init();
    crypto.sha256Update(&st, bytes);
    var digest: [32]u8 = undefined;
    crypto.sha256Final(&st, &digest);
    var hex: [64]u8 = undefined;
    var i: usize = 0;
    while (i < 32) : (i += 1) hexByteW(hex[0..], i * 2, digest[i]);
    if (!eq(hex[0..], "f0bbbcae12410b09767b3cc1b157a30b35178d39a47d6489c7b897026cedf11b")) return false;

    arena = arena_mod.init(g_big_buf[0..]);
    const notes = file_mod.readAll(&arena, NOTES) catch return false;
    if (!contains(notes, "URL: generated from public-domain Greensleeves")) return false;
    if (!contains(notes, "License: CC0-1.0")) return false;
    if (!contains(notes, "SHA256: f0bbbcae12410b09767b3cc1b157a30b35178d39a47d6489c7b897026cedf11b")) return false;
    return true;
}

fn tPurePathRaisesBitsOnly() bool {
    var si: usize = 0;
    while (si < SOURCES.len) : (si += 1) {
        const src = readFile(SOURCES[si].path) orelse return false;
        var fi: usize = 0;
        while (fi < FORBIDDEN.len) : (fi += 1) {
            if (contains(src, FORBIDDEN[fi])) return false;
        }
    }
    return true;
}

pub fn main() void {
    report("cue_bit_mapping", tBitMapping());
    report("cue_take_clears_once", tClearOnce());
    report("hit_slot_rotation_0_1", tHitRotation());
    report("hit_slot_not_rotated_by_non_hit", tNonHitDoesNotRotate());
    report("ambient_single_start", tAmbientSingleStart());
    report("one_shot_failure_seam", tOneShotFailureSeam());
    report("audio_open_window_and_failure_log_source", tAudioOpenWindowSource());
    report("ambient_cc0_sha_and_provenance", tAmbientProvenance());
    report("pure_path_no_audio_calls", tPurePathRaisesBitsOnly());

    if (fails != 0) os.exit(1);
    io.write("audio_flow_test PASS\n");
}
