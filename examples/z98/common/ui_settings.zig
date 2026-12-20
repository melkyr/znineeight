// ui_settings.zig — CRC-guarded theme/grid persistence for the shared UI apps.
//
// The body is the fixed text form
//   theme=solarized|white\ncols=<u16>\nrows=<u16>\n
// stored through std_state (CRC + `.tp`/`.bk` rollback). Bodies are capped at
// 512 bytes. `load` starts from the defaults (solarized, 100x40) and only
// commits a fully valid body; a missing, corrupt, or out-of-format file leaves
// the caller with those defaults and returns false. `dark` is a live palette
// but is not part of the persistence format.

const gfx = @import("std_gfx.zig");
const arena_mod = @import("std_arena.zig");
const state_mod = @import("std_state.zig");

pub const BODY_CAP: usize = 512;
const STATE_BUF: usize = 4096;

pub const Settings = struct { theme: gfx.Theme, cols: u16, rows: u16 };

pub fn defaultSettings() Settings {
    return Settings{ .theme = .solarized, .cols = 100, .rows = 40 };
}

fn eql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn startsWith(s: []const u8, prefix: []const u8) bool {
    if (prefix.len > s.len) return false;
    var i: usize = 0;
    while (i < prefix.len) : (i += 1) {
        if (s[i] != prefix[i]) return false;
    }
    return true;
}

fn themeName(theme: gfx.Theme) ?[]const u8 {
    if (theme == .solarized) return "solarized";
    if (theme == .white) return "white";
    return null;
}

fn parseU16(s: []const u8) ?u16 {
    if (s.len == 0 or s.len > 5) return null;
    var v: u32 = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c < '0' or c > '9') return null;
        v = v * 10 + @intCast(u32, c - '0');
        if (v > 65535) return null;
    }
    return @intCast(u16, v);
}

fn append(out: []u8, p: *usize, s: []const u8) bool {
    if (p.* + s.len > out.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) out[p.* + i] = s[i];
    p.* += s.len;
    return true;
}

fn appendU16(out: []u8, p: *usize, v: u16) bool {
    var tmp: [5]u8 = undefined;
    var n: usize = 0;
    var x: u16 = v;
    if (x == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (x > 0) {
            tmp[n] = '0' + @intCast(u8, x % 10);
            n += 1;
            x = x / 10;
        }
    }
    if (p.* + n > out.len) return false;
    var i: usize = 0;
    while (i < n) : (i += 1) out[p.* + i] = tmp[n - 1 - i];
    p.* += n;
    return true;
}

fn encode(s: *const Settings, out: []u8) ?usize {
    const name = themeName(s.theme) orelse return null;
    var p: usize = 0;
    if (!append(out, &p, "theme=")) return null;
    if (!append(out, &p, name)) return null;
    if (!append(out, &p, "\ncols=")) return null;
    if (!appendU16(out, &p, s.cols)) return null;
    if (!append(out, &p, "\nrows=")) return null;
    if (!appendU16(out, &p, s.rows)) return null;
    if (!append(out, &p, "\n")) return null;
    return p;
}

fn decode(body: []const u8, out: *Settings) bool {
    if (body.len > BODY_CAP) return false;
    var tmp = defaultSettings();
    var saw_theme = false;
    var saw_cols = false;
    var saw_rows = false;
    var i: usize = 0;
    while (i < body.len) {
        var e = i;
        while (e < body.len and body[e] != '\n') : (e += 1) {}
        const line = body[i..e];
        if (line.len != 0) {
            if (startsWith(line, "theme=")) {
                const v = line[6..];
                if (eql(v, "solarized")) {
                    tmp.theme = .solarized;
                } else if (eql(v, "white")) {
                    tmp.theme = .white;
                } else {
                    return false;
                }
                saw_theme = true;
            } else if (startsWith(line, "cols=")) {
                const v = parseU16(line[5..]) orelse return false;
                tmp.cols = v;
                saw_cols = true;
            } else if (startsWith(line, "rows=")) {
                const v = parseU16(line[5..]) orelse return false;
                tmp.rows = v;
                saw_rows = true;
            } else {
                return false;
            }
        }
        if (e < body.len) i = e + 1 else i = e;
    }
    if (!saw_theme or !saw_cols or !saw_rows) return false;
    out.* = tmp;
    return true;
}

pub fn load(path: []const u8, out: *Settings) bool {
    out.* = defaultSettings();
    var store: [STATE_BUF]u8 = undefined;
    var ar = arena_mod.init(store[0..]);
    const body = state_mod.readTextState(&ar, path) catch return false;
    var tmp = defaultSettings();
    if (!decode(body, &tmp)) return false;
    out.* = tmp;
    return true;
}

pub fn save(path: []const u8, s: *const Settings) bool {
    var body: [BODY_CAP]u8 = undefined;
    const n = encode(s, body[0..]) orelse return false;
    state_mod.writeTextState(path, body[0..n]) catch return false;
    return true;
}
