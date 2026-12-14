// profile.zig — z98irc profile parser (Task 17).
//
// Fixed, caller-buffered `profile.ini` reader. There is no heap and no hidden
// allocation. Keys are `key=value` text lines; `#` starts a comment. Unknown
// keys are ignored. `scenario` is a test-only selector for the recorded
// transcript sections.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const parse = @import("std_parse.zig");

pub const SERVER_MAX: usize = 256;
pub const NICK_MAX: usize = 64;
pub const USER_MAX: usize = 64;
pub const REAL_MAX: usize = 128;
pub const CHAN_MAX: usize = 64;
pub const PATH_MAX: usize = 128;
pub const SCEN_MAX: usize = 64;

pub const Profile = struct {
    server: [SERVER_MAX]u8,
    server_len: usize,
    port: u16,
    nick: [NICK_MAX]u8,
    nick_len: usize,
    user: [USER_MAX]u8,
    user_len: usize,
    realname: [REAL_MAX]u8,
    realname_len: usize,
    channel: [CHAN_MAX]u8,
    channel_len: usize,
    cred_file: [PATH_MAX]u8,
    cred_file_len: usize,
    time_state: [PATH_MAX]u8,
    time_state_len: usize,
    scenario: [SCEN_MAX]u8,
    scenario_len: usize,
};

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn setSlot(dst: []u8, len: *usize, src: []const u8) void {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    len.* = n;
}

fn trim(s: []const u8) []const u8 {
    var lo: usize = 0;
    var hi: usize = s.len;
    while (lo < hi and (s[lo] == ' ' or s[lo] == '\t' or s[lo] == '\r' or s[lo] == '\n')) : (lo += 1) {}
    while (hi > lo and (s[hi - 1] == ' ' or s[hi - 1] == '\t' or s[hi - 1] == '\r' or s[hi - 1] == '\n')) : (hi -= 1) {}
    return s[lo..hi];
}

pub fn server(p: *const Profile) []const u8 {
    return p.server[0..p.server_len];
}

pub fn nick(p: *const Profile) []const u8 {
    return p.nick[0..p.nick_len];
}

pub fn user(p: *const Profile) []const u8 {
    return p.user[0..p.user_len];
}

pub fn realname(p: *const Profile) []const u8 {
    return p.realname[0..p.realname_len];
}

pub fn channel(p: *const Profile) []const u8 {
    return p.channel[0..p.channel_len];
}

pub fn setChannel(p: *Profile, name: []const u8) void {
    setSlot(p.channel[0..], &p.channel_len, name);
}

pub fn validChannel(s: []const u8) bool {
    if (s.len < 2 or s.len > CHAN_MAX) return false;
    if (s[0] != '#' and s[0] != '&') return false;
    var i: usize = 1;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c <= 0x20 or c >= 0x7f) return false;
        if (c == ',' or c == ':') return false;
    }
    return true;
}

pub fn credFile(p: *const Profile) []const u8 {
    return p.cred_file[0..p.cred_file_len];
}

pub fn timeState(p: *const Profile) []const u8 {
    return p.time_state[0..p.time_state_len];
}

pub fn scenario(p: *const Profile) []const u8 {
    return p.scenario[0..p.scenario_len];
}

pub fn init(p: *Profile) void {
    p.port = 6697;
    setSlot(p.server[0..], &p.server_len, "irc.libera.chat");
    setSlot(p.nick[0..], &p.nick_len, "z98user");
    setSlot(p.user[0..], &p.user_len, "z98");
    setSlot(p.realname[0..], &p.realname_len, "Z98 IRC Client");
    p.channel_len = 0;
    setSlot(p.cred_file[0..], &p.cred_file_len, "z98irc.cred");
    setSlot(p.time_state[0..], &p.time_state_len, "time_state.ini");
    setSlot(p.scenario[0..], &p.scenario_len, "full");
}

fn apply(p: *Profile, key: []const u8, val: []const u8) void {
    if (eq(key, "server")) {
        setSlot(p.server[0..], &p.server_len, val);
    } else if (eq(key, "port")) {
        if (parse.parseUint(val)) |v| {
            if (v > 0 and v <= 65535) p.port = @intCast(u16, v);
        }
    } else if (eq(key, "nick")) {
        setSlot(p.nick[0..], &p.nick_len, val);
    } else if (eq(key, "user")) {
        setSlot(p.user[0..], &p.user_len, val);
    } else if (eq(key, "realname")) {
        setSlot(p.realname[0..], &p.realname_len, val);
    } else if (eq(key, "channel")) {
        setSlot(p.channel[0..], &p.channel_len, val);
    } else if (eq(key, "cred_file")) {
        setSlot(p.cred_file[0..], &p.cred_file_len, val);
    } else if (eq(key, "time_state")) {
        setSlot(p.time_state[0..], &p.time_state_len, val);
    } else if (eq(key, "scenario")) {
        setSlot(p.scenario[0..], &p.scenario_len, val);
    }
}

fn parseLine(p: *Profile, line: []const u8) void {
    const t = trim(line);
    if (t.len == 0 or t[0] == '#') return;
    var eqpos: usize = t.len;
    var i: usize = 0;
    while (i < t.len) : (i += 1) {
        if (t[i] == '=') {
            eqpos = i;
            break;
        }
    }
    if (eqpos >= t.len) return;
    const key = trim(t[0..eqpos]);
    const val = trim(t[eqpos + 1 ..]);
    if (key.len == 0) return;
    apply(p, key, val);
}

pub fn load(p: *Profile, path: []const u8) bool {
    const fd = std.io.fileOpen(path, false) orelse return false;
    var buf: [8192]u8 = undefined;
    var n: usize = 0;
    while (n < buf.len) {
        const r = std.io.fileRead(fd, buf[n..]);
        if (r == 0) break;
        n += r;
    }
    std.io.fileClose(fd);
    var pos: usize = 0;
    while (pos < n) {
        const start = pos;
        while (pos < n and buf[pos] != '\n') : (pos += 1) {}
        var line = buf[start..pos];
        if (pos < n) pos += 1;
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        parseLine(p, line);
    }
    return true;
}
