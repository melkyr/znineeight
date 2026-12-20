// config.zig -- z98res shared helpers, state, logging, config parsing, LAN IP,
// Run-key lifecycle, and time-sync setup.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const os = @import("std_os.zig");
const file_mod = @import("std_file.zig");
const shell = @import("std_shell.zig");
const common_ini = @import("../common/ini.zig");
const common_boot = @import("../common/app_boot.zig");
const common_cli = @import("../common/cli.zig");
const parse = @import("std_parse.zig");
const sync = @import("std_time_sync.zig");
const std_qr = @import("std_qr.zig");
const drop = @import("../z98drop/drop.zig");
const shot = @import("../z98shot/shot.zig");

pub const TITLE: []const u8 = "z98res";
pub const RUN_VALUE: []const u8 = "z98res";
pub const INI_NAME: []const u8 = "resident.ini";
pub const TIME_INI_NAME: []const u8 = "z98time.ini";
pub const LOG_NAME: []const u8 = "resident.log";
pub const CRASH_DMP: []const u8 = "crash.dmp";
pub const CRASH_LOG: []const u8 = "crash.log";
pub const QR_NAME: []const u8 = "qr.bmp";
pub const DEFAULT_STATE_DIR: []const u8 = "C:\\Z98";
pub const DEFAULT_TIME_STATE: []const u8 = "z98time.st";

pub const DEFAULT_FLOOR: i64 = 1767225600;
pub const DEFAULT_SLACK: i64 = 86400;
pub const DEFAULT_TIMEOUT_MS: u32 = 1500;

pub const CLOCK_RETRY_MS: u32 = 30000;
pub const CLOCK_READY_MS: u32 = 86400000;
pub const DROP_HOUSEKEEP_MS: u32 = 1000;
pub const SELF_TEST_TICKS: usize = 100;

pub const ID_SHOW: u32 = 101;
pub const ID_INBOX: u32 = 102;
pub const ID_OUTBOX: u32 = 103;
pub const ID_CAPTURE: u32 = 104;
pub const ID_SYNC: u32 = 105;
pub const ID_AUTOSTART: u32 = 106;
pub const ID_EXIT: u32 = 107;
pub const ID_WALL: u32 = 108;
pub const ID_DROP_QR: u32 = 109;
pub const ID_LAN: u32 = 110;
pub const ID_CLIP: u32 = 111;
pub const ID_ARCH: u32 = 112;
pub const ID_SKY: u32 = 113;
pub const ID_UP: u32 = 114;
pub const ID_COLLECTION: u32 = 115;
pub const ID_LAN_BASE: u32 = 120;

pub const LAN_IP_BUF: usize = 16;

const MB_OK: u32 = 0;
const MB_ICONERROR: u32 = 0x00000010;

pub const PATH_BUF: usize = 512;
pub const ARENA_BUF: usize = 65536;
const CRASH_BUF: usize = 4096;
const MAX_SERVERS: usize = 4;
const SERVER_BUF: usize = 128;

pub const QR_MAX_URL: usize = std_qr.MAX_URL;

pub extern "stdcall" fn MessageBoxA(hwnd: *void, text: [*]const u8, caption: [*]const u8, typ: u32) i32;

var g_work_arena_buf: [ARENA_BUF]u8 = undefined;
var g_work_arena: arena_mod.Arena = undefined;
var g_log_arena_buf: [CRASH_BUF]u8 = undefined;
var g_crash_buf: [CRASH_BUF]u8 = undefined;

var g_base_buf: [PATH_BUF]u8 = undefined;
var g_base_len: usize = 0;
var g_state_dir_buf: [PATH_BUF]u8 = undefined;
var g_state_dir_len: usize = 0;
var g_shot_out_buf: [PATH_BUF]u8 = undefined;
var g_shot_out_len: usize = 0;
var g_shot_delay: u32 = 0;
var g_shot_cursor: bool = false;
var g_autostart: bool = false;

var g_log_path: [PATH_BUF]u8 = undefined;
var g_log_len: usize = 0;
var g_crash_dmp: [PATH_BUF]u8 = undefined;
var g_crash_dmp_len: usize = 0;
var g_crash_log: [PATH_BUF]u8 = undefined;
var g_crash_log_len: usize = 0;

var g_servers_buf: [MAX_SERVERS][SERVER_BUF]u8 = undefined;
var g_servers: [MAX_SERVERS][]const u8 = undefined;
var g_server_count: usize = 0;
var g_time_state_buf: [PATH_BUF]u8 = undefined;
var g_time_state_len: usize = 0;
var g_time_floor: i64 = DEFAULT_FLOOR;
var g_time_slack: i64 = DEFAULT_SLACK;
var g_time_timeout: u32 = DEFAULT_TIMEOUT_MS;
var g_time_allow: bool = false;
var g_time_cfg: sync.TimeSyncConfig = undefined;

var g_drop: drop.Drop = undefined;
var g_drop_active: bool = false;
var g_hwnd: *void = undefined;
var g_self_test: bool = false;

var g_lan_ip_buf: [LAN_IP_BUF]u8 = undefined;
var g_lan_ip_len: usize = 0;
var g_lan_write_buf: [4096]u8 = undefined;

// --- small helpers ----------------------------------------------------------

pub fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

pub fn joinPath(dir: []const u8, name: []const u8, out: []u8) ?[]const u8 {
    var sep = false;
    if (dir.len > 0) {
        const last = dir[dir.len - 1];
        if (last != '\\' and last != '/') sep = true;
    }
    var need = dir.len + name.len;
    if (sep) need += 1;
    if (need > out.len) return null;
    var at: usize = 0;
    var i: usize = 0;
    while (i < dir.len) : (i += 1) {
        out[at] = dir[i];
        at += 1;
    }
    if (sep) {
        out[at] = '\\';
        at += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        out[at] = name[i];
        at += 1;
    }
    return out[0..need];
}

pub fn appendStr(dst: []u8, at: *usize, s: []const u8) bool {
    if (at.* + s.len > dst.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) dst[at.* + i] = s[i];
    at.* += s.len;
    return true;
}

pub fn appendByte(dst: []u8, at: *usize, c: u8) bool {
    if (at.* >= dst.len) return false;
    dst[at.*] = c;
    at.* += 1;
    return true;
}

fn isAbsPath(p: []const u8) bool {
    if (p.len == 0) return false;
    if (p[0] == '/' or p[0] == '\\') return true;
    if (p.len >= 2 and p[1] == ':') return true;
    return false;
}

pub fn storePath(value: []const u8, buf: []u8, len: *usize) void {
    if (value.len == 0) return;
    if (isAbsPath(value)) {
        len.* = common_boot.copyTo(buf, value);
        return;
    }
    var tmp: [PATH_BUF]u8 = undefined;
    if (joinPath(g_base_buf[0..g_base_len], value, tmp[0..])) |p| {
        len.* = common_boot.copyTo(buf, p);
    }
}

pub fn baseSlice() []const u8 {
    return g_base_buf[0..g_base_len];
}

pub fn stateDirSlice() []const u8 {
    return g_state_dir_buf[0..g_state_dir_len];
}

pub fn shotOutSlice() []const u8 {
    return g_shot_out_buf[0..g_shot_out_len];
}

pub fn shotDelay() u32 {
    return g_shot_delay;
}

pub fn shotCursor() bool {
    return g_shot_cursor;
}

pub fn autostart() bool {
    return g_autostart;
}

pub fn isSelfTest() bool {
    return g_self_test;
}

pub fn setSelfTest() void {
    g_self_test = true;
}

pub fn setHwnd(h: *void) void {
    g_hwnd = h;
}

pub fn workArena() *arena_mod.Arena {
    return &g_work_arena;
}

pub fn setBase(base: []const u8) void {
    g_base_len = common_boot.copyTo(g_base_buf[0..], base);
}

pub fn initWorkArena() void {
    g_work_arena = arena_mod.init(g_work_arena_buf[0..]);
}

pub fn dropPtr() *drop.Drop {
    return &g_drop;
}

pub fn dropActive() bool {
    return g_drop_active;
}

pub fn setDropActive(v: bool) void {
    g_drop_active = v;
}

// --- logging and crash handling --------------------------------------------

pub fn setLogPath() void {
    var tmp: [PATH_BUF]u8 = undefined;
    if (joinPath(baseSlice(), LOG_NAME, tmp[0..])) |p| {
        g_log_len = common_boot.copyTo(g_log_path[0..], p);
    }
}

pub fn logLine(msg: []const u8) void {
    if (g_log_len == 0) return;
    var ar = arena_mod.init(g_log_arena_buf[0..]);
    var f = file_mod.open(&ar, g_log_path[0..g_log_len], file_mod.Mode.Append) catch return;
    _ = file_mod.write(&f, msg) catch {
        file_mod.close(&f);
        return;
    };
    _ = file_mod.write(&f, "\n") catch {};
    file_mod.flush(&f) catch {};
    file_mod.close(&f);
}

pub fn logU32(prefix: []const u8, value: u32) void {
    var b: [64]u8 = undefined;
    var at: usize = 0;
    _ = appendStr(b[0..], &at, prefix);
    var nb: [16]u8 = undefined;
    const digits = parse.utoa64(nb[0..], @intCast(u64, value));
    _ = appendStr(b[0..], &at, digits);
    logLine(b[0..at]);
}

pub fn crashHandler(ctx: *std.debug.TrapContext) void {
    common_boot.crashHandler(ctx, g_crash_buf[0..], g_crash_dmp[0..g_crash_dmp_len], g_crash_log[0..g_crash_log_len]);
}

pub fn setCrashPaths(base: []const u8) void {
    common_boot.setCrashPaths(base, g_crash_dmp[0..], &g_crash_dmp_len, g_crash_log[0..], &g_crash_log_len);
}

pub fn showError(text: []const u8) void {
    var tb: [256]u8 = undefined;
    var cb: [8]u8 = undefined;
    if (text.len >= tb.len) return;
    var i: usize = 0;
    while (i < text.len) : (i += 1) tb[i] = text[i];
    tb[text.len] = 0;
    var cap: []const u8 = "z98res";
    i = 0;
    while (i < cap.len) : (i += 1) cb[i] = cap[i];
    cb[cap.len] = 0;
    _ = MessageBoxA(g_hwnd, @ptrCast([*]const u8, &tb[0]), @ptrCast([*]const u8, &cb[0]), MB_OK | MB_ICONERROR);
}

// --- LAN IP ---------------------------------------------------------------

pub fn isDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

// Dotted IPv4 only, bounded to the 15-byte QR budget; no names, ports, or
// whitespace. A configured value that fails this check falls back to localIp.
pub fn validDottedIp(s: []const u8) bool {
    if (s.len == 0 or s.len > 15) return false;
    var dots: u32 = 0;
    var value: u32 = 0;
    var digits: usize = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c == '.') {
            if (digits == 0 or value > 255) return false;
            dots += 1;
            value = 0;
            digits = 0;
        } else if (isDigit(c)) {
            value = value * 10 + @intCast(u32, c - '0');
            digits += 1;
            if (digits > 3) return false;
        } else {
            return false;
        }
    }
    if (digits == 0 or value > 255) return false;
    return dots == 3;
}

pub fn lanIpSlice() []const u8 {
    return g_lan_ip_buf[0..g_lan_ip_len];
}

pub fn persistLanIp(ip: []const u8) bool {
    var tmp: [PATH_BUF]u8 = undefined;
    const path = joinPath(baseSlice(), INI_NAME, tmp[0..]) orelse return false;
    arena_mod.reset(&g_work_arena);
    const body = file_mod.readAll(&g_work_arena, path) catch g_work_arena_buf[0..0];
    var out = g_lan_write_buf[0..];
    var at: usize = 0;
    var wrote = false;
    var in_res = false;
    var saw_res = false;
    var pos: usize = 0;
    while (pos < body.len) {
        var end = pos;
        while (end < body.len and body[end] != '\n') : (end += 1) {}
        var line = body[pos..end];
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        const t = std.str.trim(line);
        if (t.len > 0 and t[0] == '[') {
            // Insert at the end of the current [resident] section only when no
            // lan_ip line was replaced, before writing the next section header.
            if (in_res and !wrote) {
                if (!appendStr(out, &at, "lan_ip=")) return false;
                if (!appendStr(out, &at, ip)) return false;
                if (!appendByte(out, &at, '\n')) return false;
                wrote = true;
            }
            const close = std.str.findChar(t, ']');
            if (close) |c| {
                in_res = common_cli.eq(std.str.trim(t[1..c]), "resident");
            } else {
                in_res = false;
            }
            if (in_res) saw_res = true;
            if (!appendStr(out, &at, line)) return false;
            if (!appendByte(out, &at, '\n')) return false;
        } else {
            var keep = true;
            if (in_res) {
                if (std.str.findChar(t, '=')) |ea| {
                    if (common_cli.eq(std.str.trim(t[0..ea]), "lan_ip")) {
                        if (!appendStr(out, &at, "lan_ip=")) return false;
                        if (!appendStr(out, &at, ip)) return false;
                        if (!appendByte(out, &at, '\n')) return false;
                        wrote = true;
                        keep = false;
                    }
                }
            }
            if (keep) {
                if (!appendStr(out, &at, line)) return false;
                if (!appendByte(out, &at, '\n')) return false;
            }
        }
        pos = end + 1;
    }
    // [resident] is the final section (or the file has no trailing section):
    // append lan_ip at its end only if no line was replaced.
    if (in_res and !wrote) {
        if (!appendStr(out, &at, "lan_ip=")) return false;
        if (!appendStr(out, &at, ip)) return false;
        if (!appendByte(out, &at, '\n')) return false;
        wrote = true;
    }
    if (!wrote and !saw_res) {
        if (at > 0 and out[at - 1] != '\n') {
            if (!appendByte(out, &at, '\n')) return false;
        }
        if (!appendStr(out, &at, "[resident]")) return false;
        if (!appendByte(out, &at, '\n')) return false;
        if (!appendStr(out, &at, "lan_ip=")) return false;
        if (!appendStr(out, &at, ip)) return false;
        if (!appendByte(out, &at, '\n')) return false;
    }
    file_mod.writeAll(path, out[0..at]) catch return false;
    arena_mod.reset(&g_work_arena);
    return true;
}

pub fn setLanIpRaw(ip: []const u8) void {
    g_lan_ip_len = common_boot.copyTo(g_lan_ip_buf[0..], ip);
}

pub fn setLanIp(ip: []const u8) void {
    if (ip.len == 0 or ip.len > LAN_IP_BUF) return;
    g_lan_ip_len = common_boot.copyTo(g_lan_ip_buf[0..], ip);
    if (persistLanIp(ip)) {
        logLine("lan set");
    } else {
        logLine("lan persist failed");
    }
}

// --- time -------------------------------------------------------------------

fn setDefaultServers() void {
    var a: []const u8 = "pool.ntp.org";
    var b: []const u8 = "time.windows.com";
    g_servers[0] = a;
    g_servers[1] = b;
    g_server_count = 2;
}

fn setServers(value: []const u8) void {
    g_server_count = 0;
    var start: usize = 0;
    while (start <= value.len and g_server_count < MAX_SERVERS) {
        var end: usize = start;
        while (end < value.len and value[end] != ',') : (end += 1) {}
        const piece = std.str.trim(value[start..end]);
        if (piece.len > 0) {
            const slot = g_server_count;
            g_server_count += 1;
            const n = common_boot.copyTo(g_servers_buf[slot][0..], piece);
            g_servers[slot] = g_servers_buf[slot][0..n];
        }
        if (end == value.len) break;
        start = end + 1;
    }
}

fn parseTimeKey(line: []const u8) void {
    const kv = common_ini.splitKeyValue(line) orelse return;
    const key = kv.key;
    const value = kv.value;
    if (common_cli.eq(key, "floor")) {
        if (parse.parseInt64(value)) |v| g_time_floor = v;
        return;
    }
    if (common_cli.eq(key, "slack")) {
        if (parse.parseInt64(value)) |v| g_time_slack = v;
        return;
    }
    if (common_cli.eq(key, "timeout_ms")) {
        if (parse.parseUint(value)) |v| g_time_timeout = v;
        return;
    }
    if (common_cli.eq(key, "servers")) {
        setServers(value);
        return;
    }
    if (common_cli.eq(key, "state")) {
        storePath(value, g_time_state_buf[0..], &g_time_state_len);
        return;
    }
    if (common_cli.eq(key, "allow_approximate")) {
        if (std.str.eqIgnoreCase(value, "true") or common_cli.eq(value, "1")) {
            g_time_allow = true;
        } else {
            g_time_allow = false;
        }
        return;
    }
}

fn parseTimeBody(body: []const u8) void {
    var in_time = false;
    var pos: usize = 0;
    while (common_ini.nextLine(body, &pos)) |line| {
        if (line[0] == '[') {
            if (common_ini.sectionName(line)) |name| {
                in_time = common_cli.eq(name, "time");
            } else {
                in_time = false;
            }
        } else if (in_time) {
            parseTimeKey(line);
        }
    }
}

pub fn loadTimeConfig() void {
    var tmp: [PATH_BUF]u8 = undefined;
    if (joinPath(baseSlice(), DEFAULT_TIME_STATE, tmp[0..])) |p| {
        g_time_state_len = common_boot.copyTo(g_time_state_buf[0..], p);
    }

    setDefaultServers();
    g_time_floor = DEFAULT_FLOOR;
    g_time_slack = DEFAULT_SLACK;
    g_time_timeout = DEFAULT_TIMEOUT_MS;
    g_time_allow = false;

    arena_mod.reset(&g_work_arena);
    if (joinPath(baseSlice(), TIME_INI_NAME, tmp[0..])) |ini| {
        const body = file_mod.readAll(&g_work_arena, ini) catch g_work_arena_buf[0..0];
        if (body.len > 0) parseTimeBody(body);
    }
    arena_mod.reset(&g_work_arena);

    g_time_cfg = sync.TimeSyncConfig{
        .floor_unix = g_time_floor,
        .regress_slack_sec = g_time_slack,
        .state_path = g_time_state_buf[0..g_time_state_len],
        .servers = g_servers[0..g_server_count],
        .timeout_ms = g_time_timeout,
        .allow_approximate = g_time_allow,
    };
}

pub fn syncNow() bool {
    var ar = arena_mod.init(g_work_arena_buf[0..]);
    const st = sync.timeEnsure(&ar, g_time_cfg) catch {
        logLine("time ensure error");
        return false;
    };
    if (st == .invalid) {
        logLine("time invalid");
        return false;
    }
    logLine("time ok");
    return true;
}

// --- resident.ini -----------------------------------------------------------

fn parseResidentKey(line: []const u8) void {
    const kv = common_ini.splitKeyValue(line) orelse return;
    const key = kv.key;
    const value = kv.value;
    if (common_cli.eq(key, "autostart")) {
        if (std.str.eqIgnoreCase(value, "true") or common_cli.eq(value, "1")) {
            g_autostart = true;
        } else {
            g_autostart = false;
        }
        return;
    }
    if (common_cli.eq(key, "state_dir")) {
        storePath(value, g_state_dir_buf[0..], &g_state_dir_len);
        return;
    }
    if (common_cli.eq(key, "lan_ip")) {
        if (validDottedIp(value)) {
            g_lan_ip_len = common_boot.copyTo(g_lan_ip_buf[0..], value);
        }
        return;
    }
}

fn parseShotKey(line: []const u8) void {
    const kv = common_ini.splitKeyValue(line) orelse return;
    const key = kv.key;
    const value = kv.value;
    if (common_cli.eq(key, "outdir")) {
        storePath(value, g_shot_out_buf[0..], &g_shot_out_len);
        return;
    }
    if (common_cli.eq(key, "delay")) {
        if (parse.parseUint(value)) |v| {
            if (v <= shot.MAX_DELAY_MS) g_shot_delay = v;
        }
        return;
    }
    if (common_cli.eq(key, "cursor")) {
        if (std.str.eqIgnoreCase(value, "true") or common_cli.eq(value, "1")) {
            g_shot_cursor = true;
        } else {
            g_shot_cursor = false;
        }
        return;
    }
}

fn parseResidentBody(body: []const u8) void {
    var section: u8 = 0;
    var pos: usize = 0;
    while (common_ini.nextLine(body, &pos)) |line| {
        if (line[0] == '[') {
            if (common_ini.sectionName(line)) |name| {
                section = 0;
                if (common_cli.eq(name, "resident")) section = 1;
                if (common_cli.eq(name, "shot")) section = 3;
            } else {
                section = 0;
            }
        } else if (section == 1) {
            parseResidentKey(line);
        } else if (section == 3) {
            parseShotKey(line);
        }
    }
}

pub fn loadResidentConfig() void {
    g_autostart = false;
    g_state_dir_len = common_boot.copyTo(g_state_dir_buf[0..], DEFAULT_STATE_DIR);
    g_shot_out_len = common_boot.copyTo(g_shot_out_buf[0..], shot.DEFAULT_OUTDIR);
    g_shot_delay = 0;
    g_shot_cursor = false;
    g_lan_ip_len = 0;

    arena_mod.reset(&g_work_arena);
    var tmp: [PATH_BUF]u8 = undefined;
    if (joinPath(baseSlice(), INI_NAME, tmp[0..])) |ini| {
        const body = file_mod.readAll(&g_work_arena, ini) catch g_work_arena_buf[0..0];
        if (body.len > 0) parseResidentBody(body);
    }
    arena_mod.reset(&g_work_arena);
}

// --- Run key ----------------------------------------------------------------

fn quotedExePath(out: []u8) ?[]const u8 {
    var pb: [PATH_BUF]u8 = undefined;
    const mp = os.modulePath(pb[0..]) orelse return null;
    if (mp.len + 2 > out.len) return null;
    out[0] = '"';
    var i: usize = 0;
    while (i < mp.len) : (i += 1) out[1 + i] = mp[i];
    out[mp.len + 1] = '"';
    return out[0 .. mp.len + 2];
}

pub fn installRunKey() bool {
    var q: [PATH_BUF]u8 = undefined;
    const cmd = quotedExePath(q[0..]) orelse return false;
    shell.runKeySet(RUN_VALUE, cmd) catch return false;
    return true;
}

pub fn removeRunKey() bool {
    shell.runKeyRemove(RUN_VALUE) catch return false;
    return true;
}

pub fn toggleAutostart() void {
    if (g_autostart) {
        if (removeRunKey()) {
            g_autostart = false;
            logLine("autostart off");
        } else {
            showError("Could not remove the Run key");
        }
    } else {
        if (installRunKey()) {
            g_autostart = true;
            logLine("autostart on");
        } else {
            showError("Could not write the Run key");
        }
    }
}
