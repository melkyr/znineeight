// options.zig — UNDERSANDED M12 live options state (spec §26/§28/§31/§32).
//
// The live state is module-owned, never persisted inside GameState: volume,
// the nine rebindable action keys, and the colour-blind flag. save_scan and
// save_io read/write the [options] section through these helpers; options.cfg
// carries only save_slot=0|1 and is written here.

const file_mod = @import("std_file.zig");
const paths = @import("paths.zig");

pub const OPTIONS_FILE: []const u8 = "options.cfg";
pub const KEY_COUNT: usize = 9;
pub const DEFAULT_VOLUME: i32 = 100;
pub const VOLUME_STEP: i32 = 10;

pub const ACTION_STRIKE: usize = 0;
pub const ACTION_RESTRAIN: usize = 1;
pub const ACTION_EQUIPMENT: usize = 2;
pub const ACTION_FLEE: usize = 3;
pub const ACTION_ATTEMPT: usize = 4;
pub const ACTION_DECLINE: usize = 5;
pub const ACTION_CONTINUE: usize = 6;
pub const ACTION_JOURNAL: usize = 7;
pub const ACTION_HELP: usize = 8;

pub const DEFAULT_KEYS = [KEY_COUNT]u8{ 's', 'r', 'e', 'f', 'a', 'd', 'c', 'j', '?' };

pub const Options = struct {
    volume: i32,
    keys: [KEY_COUNT]u8,
    colorblind: i32,
};

pub fn defaults() Options {
    return Options{
        .volume = DEFAULT_VOLUME,
        .keys = DEFAULT_KEYS,
        .colorblind = 0,
    };
}

pub var current: Options = Options{
    .volume = DEFAULT_VOLUME,
    .keys = DEFAULT_KEYS,
    .colorblind = 0,
};

pub fn reset() void {
    current = defaults();
}

pub fn clampVolume(v: i32) i32 {
    if (v < 0) return 0;
    if (v > 100) return 100;
    return v;
}

pub fn setVolume(v: i32) void {
    current.volume = clampVolume(v);
}

pub fn adjustVolume(delta: i32) void {
    current.volume = clampVolume(current.volume + delta);
}

pub fn toggleColorblind() void {
    if (current.colorblind != 0) {
        current.colorblind = 0;
    } else {
        current.colorblind = 1;
    }
}

fn lower(c: u8) u8 {
    if (c >= 'A' and c <= 'Z') return c + 32;
    return c;
}

pub fn isPrintable(ch: u8) bool {
    return ch >= 33 and ch <= 126;
}

pub fn keyMatches(action: usize, ch: u8) bool {
    if (action >= KEY_COUNT) return false;
    return lower(current.keys[action]) == lower(ch);
}

fn keysCollide(a: u8, b: u8) bool {
    return lower(a) == lower(b);
}

pub fn duplicateKey(index: usize, ch: u8) bool {
    var i: usize = 0;
    while (i < KEY_COUNT) : (i += 1) {
        if (i == index) continue;
        if (keysCollide(current.keys[i], ch)) return true;
    }
    return false;
}

pub fn setKey(index: usize, ch: u8) bool {
    if (index >= KEY_COUNT) return false;
    if (!isPrintable(ch)) return false;
    if (duplicateKey(index, ch)) return false;
    current.keys[index] = ch;
    return true;
}

pub fn keysValid(keys: []const u8) bool {
    if (keys.len < KEY_COUNT) return false;
    var i: usize = 0;
    while (i < KEY_COUNT) : (i += 1) {
        if (!isPrintable(keys[i])) return false;
        var j: usize = i + 1;
        while (j < KEY_COUNT) : (j += 1) {
            if (keysCollide(keys[i], keys[j])) return false;
        }
    }
    return true;
}

pub fn keysFromInts(vals: []const i32, out: []u8) bool {
    if (vals.len != KEY_COUNT or out.len < KEY_COUNT) return false;
    var tmp: [KEY_COUNT]u8 = undefined;
    var i: usize = 0;
    while (i < KEY_COUNT) : (i += 1) {
        const v = vals[i];
        if (v < 33 or v > 126) return false;
        tmp[i] = @intCast(u8, v);
    }
    if (!keysValid(tmp[0..])) return false;
    i = 0;
    while (i < KEY_COUNT) : (i += 1) out[i] = tmp[i];
    return true;
}

pub fn writeSaveSlot(dir: []const u8, slot: i32) bool {
    var path_buf: [4096]u8 = undefined;
    const path = paths.join(dir, OPTIONS_FILE, path_buf[0..]) orelse return false;
    var text: []const u8 = "save_slot=0\n";
    if (slot == 1) text = "save_slot=1\n";
    file_mod.writeAll(path, text) catch return false;
    return true;
}
