// main.zig -- z98res: resident tray hub for P5-M2 (spec §9.3, plan Task 13).
//
// The hub owns one std_resident hidden window/menu/tray and three tasks:
//   slot 0 clock -- 30 s retry, then 24 h `timeEnsure`
//   slot 1 drop  -- 1 s housekeeping plus WM_SOCKET async events
//   slot 2 shot  -- on-demand capture into the configured outbox
//
// It consumes the shared drop engine in `../z98drop/drop.zig` and the shared
// shot writer in `../z98shot/main.zig`. The drop engine owns resident.ini's
// [drop] section, drop.state, and drop.log; this file owns [resident] and
// [shot], z98time.ini, resident.log, crash.dmp/crash.log, the tray menu, the
// URL/QR action, and the Run-key lifecycle.
//
// Z98 subset only; direct imports (no std barrel except std).

@cInclude("<std_os_prelude.h>");

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const os = @import("std_os.zig");
const file_mod = @import("std_file.zig");
const shell = @import("std_shell.zig");
const net = @import("std_net.zig");
const qr = @import("std_qr.zig");
const bmp = @import("std_bmp.zig");
const parse = @import("std_parse.zig");
const time = @import("std_time.zig");
const sync = @import("std_time_sync.zig");
const resident = @import("std_resident.zig");
const cred = @import("../common/cred.zig");
const drop = @import("../z98drop/drop.zig");
const shot = @import("../z98shot/main.zig");
const cache = @import("../z98wall/cache.zig");

const TITLE: []const u8 = "z98res";
const RUN_VALUE: []const u8 = "z98res";
const INI_NAME: []const u8 = "resident.ini";
const TIME_INI_NAME: []const u8 = "z98time.ini";
const LOG_NAME: []const u8 = "resident.log";
const CRASH_DMP: []const u8 = "crash.dmp";
const CRASH_LOG: []const u8 = "crash.log";
const QR_NAME: []const u8 = "qr.bmp";
const DEFAULT_STATE_DIR: []const u8 = "C:\\Z98";
const DEFAULT_TIME_STATE: []const u8 = "z98time.st";

const DEFAULT_FLOOR: i64 = 1767225600;
const DEFAULT_SLACK: i64 = 86400;
const DEFAULT_TIMEOUT_MS: u32 = 1500;

const CLOCK_RETRY_MS: u32 = 30000;
const CLOCK_READY_MS: u32 = 86400000;
const DROP_HOUSEKEEP_MS: u32 = 1000;
const SELF_TEST_TICKS: usize = 100;
const QR_MAX_URL: usize = qr.MAX_URL;
const QR_SCALE: usize = 4;

const ID_SHOW: u32 = 101;
const ID_INBOX: u32 = 102;
const ID_OUTBOX: u32 = 103;
const ID_CAPTURE: u32 = 104;
const ID_SYNC: u32 = 105;
const ID_AUTOSTART: u32 = 106;
const ID_EXIT: u32 = 107;
const ID_WALL: u32 = 108;
const ID_DROP_QR: u32 = 109;
const ID_LAN: u32 = 110;
const ID_CLIP: u32 = 111;
const ID_ARCH: u32 = 112;
const ID_SKY: u32 = 113;
const ID_UP: u32 = 114;
const ID_COLLECTION: u32 = 115;
const ID_LAN_BASE: u32 = 120;

const WALL_TIMER_ID: u32 = 3;
const WALL_TIMER_MS: u32 = 6 * 60 * 60 * 1000;
const WALL_TIMEOUT_MS: u32 = 120000;

const INGEST_TIMER_ID: u32 = 4;
const INGEST_TIMER_MS: u32 = 5000;
const INGEST_WORKER_TIMEOUT_MS: u32 = 120000;
const INGEST_MAX_NAME: usize = 96;
const INGEST_CMD_BYTES: usize = 1024;

const QS_ALLINPUT: u32 = 0x04FF;
const PM_REMOVE: u32 = 0x0001;
const MSG_BYTES: usize = 64;
const LAN_IP_BUF: usize = 16;

const MB_OK: u32 = 0;
const MB_ICONERROR: u32 = 0x00000010;

const PATH_BUF: usize = 512;
const ARENA_BUF: usize = 65536;
const CRASH_BUF: usize = 4096;
const MAX_FRAMES: usize = 32;
const MAX_SERVERS: usize = 4;
const SERVER_BUF: usize = 128;
const CELL_BUF: usize = 2401;
const ROW_BUF: usize = 128;

const EXIT_OK: i32 = 0;
const EXIT_FAIL: i32 = 1;
const EXIT_ARGS: i32 = 2;

pub extern "stdcall" fn MessageBoxA(hwnd: *void, text: [*]const u8, caption: [*]const u8, typ: u32) i32;
pub extern "stdcall" fn MsgWaitForMultipleObjectsEx(n_count: u32, handles: *void, timeout: u32, mask: u32, flags: u32) u32;
pub extern "stdcall" fn PeekMessageA(msg: *void, hwnd: *void, min: u32, max: u32, remove: u32) i32;
pub extern "stdcall" fn TranslateMessage(msg: *const void) i32;
pub extern "stdcall" fn DispatchMessageA(msg: *const void) i32;

var g_arena_buf: [ARENA_BUF]u8 = undefined;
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
var g_open_status: u8 = 0;

var g_resident_ptr: *resident.Resident = undefined;
var g_resident_ready: bool = false;
var g_wall_item: resident.MenuItem = undefined;
var g_wall_item_ready: bool = false;
var g_wall_running: bool = false;
var g_clip_item: resident.MenuItem = undefined;
var g_clip_item_ready: bool = false;
var g_arch_item: resident.MenuItem = undefined;
var g_arch_item_ready: bool = false;
var g_sky_item: resident.MenuItem = undefined;
var g_sky_item_ready: bool = false;
var g_up_item: resident.MenuItem = undefined;
var g_up_item_ready: bool = false;
var g_lan_ip_buf: [LAN_IP_BUF]u8 = undefined;
var g_lan_ip_len: usize = 0;
var g_lan_write_buf: [4096]u8 = undefined;

var g_ingest_cfg: cache.Config = undefined;
var g_ingest_coll_buf: [PATH_BUF]u8 = undefined;
var g_ingest_coll_len: usize = 0;
var g_ingest_inbox_buf: [PATH_BUF]u8 = undefined;
var g_ingest_inbox_len: usize = 0;
var g_ingest_reject_buf: [PATH_BUF]u8 = undefined;
var g_ingest_reject_len: usize = 0;
var g_ingest_work_buf: [PATH_BUF]u8 = undefined;
var g_ingest_work_len: usize = 0;
var g_ingest_arena_buf: [ARENA_BUF]u8 = undefined;
var g_ingest_ready: bool = false;
var g_ingest_polling: bool = false;
var g_ingest_running: bool = false;
var g_ingest_hproc: *void = undefined;
var g_ingest_start_ms: u32 = 0;
var g_ingest_claim_buf: [PATH_BUF]u8 = undefined;
var g_ingest_claim_len: usize = 0;
var g_ingest_spawn_failures: u32 = 0;

const TASKS = [5]resident.Task{
    resident.Task{
        .name = "clock",
        .init = clockInit,
        .tick = clockTick,
        .command = clockCommand,
        .message = clockMessage,
        .shutdown = clockShutdown,
    },
    resident.Task{
        .name = "drop",
        .init = dropInit,
        .tick = dropTick,
        .command = dropCommand,
        .message = dropMessage,
        .shutdown = dropShutdown,
    },
    resident.Task{
        .name = "shot",
        .init = shotInit,
        .tick = shotTick,
        .command = shotCommand,
        .message = shotMessage,
        .shutdown = shotShutdown,
    },
    resident.Task{
        .name = "wall",
        .init = wallInit,
        .tick = wallTick,
        .command = wallCommand,
        .message = wallMessage,
        .shutdown = wallShutdown,
    },
    resident.Task{
        .name = "ingest",
        .init = ingestInit,
        .tick = ingestTick,
        .command = ingestCommand,
        .message = ingestMessage,
        .shutdown = ingestShutdown,
    },
};

// --- small helpers ----------------------------------------------------------

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn copyTo(dst: []u8, src: []const u8) usize {
    var n: usize = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

fn joinPath(dir: []const u8, name: []const u8, out: []u8) ?[]const u8 {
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

fn appendStr(dst: []u8, at: *usize, s: []const u8) bool {
    if (at.* + s.len > dst.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) dst[at.* + i] = s[i];
    at.* += s.len;
    return true;
}

fn appendByte(dst: []u8, at: *usize, c: u8) bool {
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

fn storePath(value: []const u8, buf: []u8, len: *usize) void {
    if (value.len == 0) return;
    if (isAbsPath(value)) {
        len.* = copyTo(buf, value);
        return;
    }
    var tmp: [PATH_BUF]u8 = undefined;
    if (joinPath(g_base_buf[0..g_base_len], value, tmp[0..])) |p| {
        len.* = copyTo(buf, p);
    }
}

fn baseSlice() []const u8 {
    return g_base_buf[0..g_base_len];
}

fn stateDirSlice() []const u8 {
    return g_state_dir_buf[0..g_state_dir_len];
}

fn shotOutSlice() []const u8 {
    return g_shot_out_buf[0..g_shot_out_len];
}

// --- logging and crash handling --------------------------------------------

fn setLogPath() void {
    var tmp: [PATH_BUF]u8 = undefined;
    if (joinPath(baseSlice(), LOG_NAME, tmp[0..])) |p| {
        g_log_len = copyTo(g_log_path[0..], p);
    }
}

fn setCrashPaths() void {
    var tmp: [PATH_BUF]u8 = undefined;
    if (joinPath(baseSlice(), CRASH_DMP, tmp[0..])) |p| {
        g_crash_dmp_len = copyTo(g_crash_dmp[0..], p);
    }
    if (joinPath(baseSlice(), CRASH_LOG, tmp[0..])) |p| {
        g_crash_log_len = copyTo(g_crash_log[0..], p);
    }
}

fn logLine(msg: []const u8) void {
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

fn crashHandler(ctx: *std.debug.TrapContext) void {
    if (!cred.hasSecrets()) {
        std.debug.writeCoreDump(ctx, g_crash_dmp[0..g_crash_dmp_len]) catch {};
    }
    var ar = arena_mod.init(g_crash_buf[0..]);
    var b = std.buf.init(&ar);
    std.debug.backtraceLimited(ctx, &b, MAX_FRAMES) catch {};
    var text = std.buf.slice(&b);
    cred.redactCrashState(text);
    file_mod.writeAll(g_crash_log[0..g_crash_log_len], text) catch {};
}

fn showError(text: []const u8) void {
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

// --- URL / QR ---------------------------------------------------------------

fn isDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

// Dotted IPv4 only, bounded to the 15-byte QR budget; no names, ports, or
// whitespace. A configured value that fails this check falls back to localIp.
fn validDottedIp(s: []const u8) bool {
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

fn lanIpSlice() []const u8 {
    return g_lan_ip_buf[0..g_lan_ip_len];
}

fn buildUploadUrl(out: []u8) ?[]const u8 {
    var host_buf: [16]u8 = undefined;
    var host = drop.hostSlice(&g_drop);
    if (!validDottedIp(host)) {
        var lan_buf: [16]u8 = undefined;
        if (net.lanAddress(lan_buf[0..], lanIpSlice())) |selected| {
            host = selected;
        } else {
            const ip = net.localIp() catch return null;
            host = net.formatIp(host_buf[0..], ip);
        }
    }
    var p: usize = 0;
    if (!appendStr(out, &p, "http://")) return null;
    if (!appendStr(out, &p, host)) return null;
    if (!appendByte(out, &p, ':')) return null;
    var nb: [16]u8 = undefined;
    if (!appendStr(out, &p, parse.utoa64(nb[0..], @intCast(u64, drop.portOf(&g_drop))))) return null;
    if (!appendStr(out, &p, "/?t=")) return null;
    if (!appendStr(out, &p, drop.tokenSlice(&g_drop))) return null;
    return out[0..p];
}

fn qrPath(out: []u8) ?[]const u8 {
    return joinPath(baseSlice(), QR_NAME, out);
}

// 1-bit BMP: QR cells are expanded at QR_SCALE with the standard 4-module quiet
// zone. `renderCells` returns 1 for a dark module, so the packed bit is inverted
// to match std_bmp's palette (index 0 black, index 1 white).
fn writeQrBmp(arena: *arena_mod.Arena, url: []const u8, path: []const u8) bool {
    var q: qr.QrCode = undefined;
    qr.encodeBytes(url, &q) catch return false;

    arena_mod.reset(arena);
    var f = file_mod.open(arena, path, file_mod.Mode.Write) catch return false;
    var w: bmp.BmpWriter = undefined;
    w.file = &f;

    const n: usize = @intCast(usize, q.size);
    const cells: usize = n + 8;
    const dim: usize = cells * QR_SCALE;
    const stride_i: i32 = @intCast(i32, ((dim * 1 + 31) / 32) * 4);
    const stride: usize = @intCast(usize, stride_i);

    var ok = true;
    bmp.write1BitHeader(&w, @intCast(i32, dim), @intCast(i32, dim)) catch {
        ok = false;
    };

    var cellbuf: [CELL_BUF]u8 = undefined;
    qr.renderCells(&q, cellbuf[0..], cells);

    var row: [ROW_BUF]u8 = undefined;
    var y: i32 = @intCast(i32, dim) - 1;
    while (ok and y >= 0) : (y -= 1) {
        var z: usize = 0;
        while (z < stride) : (z += 1) row[z] = 0;
        const cy: usize = @intCast(usize, y) / QR_SCALE;
        var px: usize = 0;
        while (px < dim) : (px += 1) {
            const cx = px / QR_SCALE;
            if (cellbuf[cy * cells + cx] == 0) {
                const mask: u32 = @intCast(u32, 1) << @intCast(u32, 7 - (px & 7));
                row[px >> 3] = row[px >> 3] | @intCast(u8, mask);
            }
        }
        bmp.writeRow(&w, row[0..stride]) catch {
            ok = false;
        };
    }
    if (ok) {
        bmp.finish(&w) catch {
            ok = false;
        };
    }
    file_mod.close(&f);
    if (!ok) {
        file_mod.remove(path) catch {};
        return false;
    }
    return true;
}

fn showUrlQr() void {
    var url_buf: [160]u8 = undefined;
    const url = buildUploadUrl(url_buf[0..]) orelse {
        showError("Upload URL unavailable (local IP lookup failed)");
        logLine("url unavailable");
        return;
    };
    if (!drop.qrUrlFits(url)) {
        showError("Upload URL is longer than 134 bytes; QR skipped");
        logLine("url too long for qr");
        return;
    }
    var path_buf: [PATH_BUF]u8 = undefined;
    const path = qrPath(path_buf[0..]) orelse {
        showError("QR path is too long");
        return;
    };
    if (!writeQrBmp(&g_work_arena, url, path)) {
        showError("QR BMP write failed");
        logLine("qr write failed");
        return;
    }
    _ = shell.clipboardSetText(url) catch {};
    shell.shellOpen(path) catch showError("Could not open qr.bmp");
    logLine("show url/qr");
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
            const n = copyTo(g_servers_buf[slot][0..], piece);
            g_servers[slot] = g_servers_buf[slot][0..n];
        }
        if (end == value.len) break;
        start = end + 1;
    }
}

fn parseTimeKey(line: []const u8) void {
    const eq_at = std.str.findChar(line, '=') orelse return;
    const key = std.str.trim(line[0..eq_at]);
    const value = std.str.trim(line[eq_at + 1 ..]);
    if (eq(key, "floor")) {
        if (parse.parseInt64(value)) |v| g_time_floor = v;
        return;
    }
    if (eq(key, "slack")) {
        if (parse.parseInt64(value)) |v| g_time_slack = v;
        return;
    }
    if (eq(key, "timeout_ms")) {
        if (parse.parseUint(value)) |v| g_time_timeout = v;
        return;
    }
    if (eq(key, "servers")) {
        setServers(value);
        return;
    }
    if (eq(key, "state")) {
        storePath(value, g_time_state_buf[0..], &g_time_state_len);
        return;
    }
    if (eq(key, "allow_approximate")) {
        if (std.str.eqIgnoreCase(value, "true") or eq(value, "1")) {
            g_time_allow = true;
        } else {
            g_time_allow = false;
        }
        return;
    }
}

fn parseTimeBody(body: []const u8) void {
    var in_time = false;
    var start: usize = 0;
    while (start <= body.len) {
        var end: usize = start;
        while (end < body.len and body[end] != '\n') : (end += 1) {}
        const line = std.str.trim(body[start..end]);
        if (line.len > 0 and line[0] != '#' and line[0] != ';') {
            if (line[0] == '[') {
                const close = std.str.findChar(line, ']');
                if (close) |c| {
                    const name = std.str.trim(line[1..c]);
                    in_time = eq(name, "time");
                } else {
                    in_time = false;
                }
            } else if (in_time) {
                parseTimeKey(line);
            }
        }
        if (end == body.len) break;
        start = end + 1;
    }
}

fn loadTimeConfig() void {
    var tmp: [PATH_BUF]u8 = undefined;
    if (joinPath(baseSlice(), DEFAULT_TIME_STATE, tmp[0..])) |p| {
        g_time_state_len = copyTo(g_time_state_buf[0..], p);
    }

    setDefaultServers();
    g_time_floor = DEFAULT_FLOOR;
    g_time_slack = DEFAULT_SLACK;
    g_time_timeout = DEFAULT_TIMEOUT_MS;
    g_time_allow = false;

    arena_mod.reset(&g_work_arena);
    if (joinPath(baseSlice(), TIME_INI_NAME, tmp[0..])) |ini| {
        const body = file_mod.readAll(&g_work_arena, ini) catch "";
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

fn syncNow() bool {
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
    const eq_at = std.str.findChar(line, '=') orelse return;
    const key = std.str.trim(line[0..eq_at]);
    const value = std.str.trim(line[eq_at + 1 ..]);
    if (eq(key, "autostart")) {
        if (std.str.eqIgnoreCase(value, "true") or eq(value, "1")) {
            g_autostart = true;
        } else {
            g_autostart = false;
        }
        return;
    }
    if (eq(key, "state_dir")) {
        storePath(value, g_state_dir_buf[0..], &g_state_dir_len);
        return;
    }
    if (eq(key, "lan_ip")) {
        if (validDottedIp(value)) {
            g_lan_ip_len = copyTo(g_lan_ip_buf[0..], value);
        }
        return;
    }
}

fn parseShotKey(line: []const u8) void {
    const eq_at = std.str.findChar(line, '=') orelse return;
    const key = std.str.trim(line[0..eq_at]);
    const value = std.str.trim(line[eq_at + 1 ..]);
    if (eq(key, "outdir")) {
        storePath(value, g_shot_out_buf[0..], &g_shot_out_len);
        return;
    }
    if (eq(key, "delay")) {
        if (parse.parseUint(value)) |v| {
            if (v <= shot.MAX_DELAY_MS) g_shot_delay = v;
        }
        return;
    }
    if (eq(key, "cursor")) {
        if (std.str.eqIgnoreCase(value, "true") or eq(value, "1")) {
            g_shot_cursor = true;
        } else {
            g_shot_cursor = false;
        }
        return;
    }
}

fn parseResidentBody(body: []const u8) void {
    var section: u8 = 0;
    var start: usize = 0;
    while (start <= body.len) {
        var end: usize = start;
        while (end < body.len and body[end] != '\n') : (end += 1) {}
        const line = std.str.trim(body[start..end]);
        if (line.len > 0 and line[0] != '#' and line[0] != ';') {
            if (line[0] == '[') {
                const close = std.str.findChar(line, ']');
                if (close) |c| {
                    const name = std.str.trim(line[1..c]);
                    section = 0;
                    if (eq(name, "resident")) section = 1;
                    if (eq(name, "shot")) section = 3;
                } else {
                    section = 0;
                }
            } else if (section == 1) {
                parseResidentKey(line);
            } else if (section == 3) {
                parseShotKey(line);
            }
        }
        if (end == body.len) break;
        start = end + 1;
    }
}

fn loadResidentConfig() void {
    g_autostart = false;
    g_state_dir_len = copyTo(g_state_dir_buf[0..], DEFAULT_STATE_DIR);
    g_shot_out_len = copyTo(g_shot_out_buf[0..], shot.DEFAULT_OUTDIR);
    g_shot_delay = 0;
    g_shot_cursor = false;
    g_lan_ip_len = 0;

    arena_mod.reset(&g_work_arena);
    var tmp: [PATH_BUF]u8 = undefined;
    if (joinPath(baseSlice(), INI_NAME, tmp[0..])) |ini| {
        const body = file_mod.readAll(&g_work_arena, ini) catch "";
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

fn installRunKey() bool {
    var q: [PATH_BUF]u8 = undefined;
    const cmd = quotedExePath(q[0..]) orelse return false;
    shell.runKeySet(RUN_VALUE, cmd) catch return false;
    return true;
}

fn removeRunKey() bool {
    shell.runKeyRemove(RUN_VALUE) catch return false;
    return true;
}

fn toggleAutostart() void {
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

// --- wall launcher, menu loader, LAN picker, in-process QR -----------------

const LaunchInfo = struct {
    hProcess: *void,
    hThread: *void,
    dwProcessId: u32,
    dwThreadId: u32,
};

fn launchSpawn(app: *const void, cmd: [*]u8, cwd: *const void, startup: *void, info: *void, flags: u32) i32 {
    const rc = os.spawnProcessA(app, cmd, cwd, startup, info, flags);
    if (rc == 0) return 0;
    const pi: *LaunchInfo = @ptrCast(*LaunchInfo, info);
    _ = os.closeHandle(pi.hThread);
    return rc;
}

fn launchExitCode(info: *void) u32 {
    var code: u32 = 0;
    _ = os.getExitCodeProcess(info, &code);
    return code;
}

fn launchTerminate(info: *void) void {
    _ = os.terminateProcess(info, 1);
}

fn launchClose(info: *void) void {
    _ = os.closeHandle(info);
}

var g_launch_io: resident.LaunchIo = resident.LaunchIo{
    .spawn = launchSpawn,
    .wait = launchWait,
    .exit_code = launchExitCode,
    .terminate = launchTerminate,
    .close = launchClose,
};

fn drainMessages() void {
    var msg: [MSG_BYTES]u8 = undefined;
    while (PeekMessageA(@ptrCast(*void, &msg[0]), nullVoid(), 0, 0, PM_REMOVE) != 0) {
        _ = TranslateMessage(@ptrCast(*const void, &msg[0]));
        _ = DispatchMessageA(@ptrCast(*const void, &msg[0]));
    }
}

// Bounded spawn_wait pump. The resident owns this loop: poll the QR window
// before dispatch so Esc/click is seen, then drain resident messages. Never a
// second GetMessage/run pump and never gfxPxWaitEvent.
fn launchWait(info: *void, timeout_ms: u32) i32 {
    if (timeout_ms == 0) return os.waitForSingleObject(info, 0);
    var handles: [1]*void = undefined;
    handles[0] = info;
    const start = time.ticksMs();
    while (true) {
        const elapsed = time.ticksMs() - start;
        if (elapsed >= timeout_ms) return os.waitForSingleObject(info, 0);
        const r = MsgWaitForMultipleObjectsEx(1, @ptrCast(*void, &handles[0]), timeout_ms - elapsed, QS_ALLINPUT, 0);
        if (r == 0) return 0;
        if (r == 1) {
            if (g_resident_ready) _ = resident.pollQrWindow(g_resident_ptr);
            drainMessages();
            continue;
        }
        return os.waitForSingleObject(info, 0);
    }
}

fn runMessageLoop(r: *resident.Resident) void {
    while (r.running) {
        _ = resident.pollQrWindow(r);
        var msg: [MSG_BYTES]u8 = undefined;
        var got = false;
        while (PeekMessageA(@ptrCast(*void, &msg[0]), nullVoid(), 0, 0, PM_REMOVE) != 0) {
            got = true;
            _ = TranslateMessage(@ptrCast(*const void, &msg[0]));
            _ = DispatchMessageA(@ptrCast(*const void, &msg[0]));
        }
        if (!r.running) break;
        if (!got) _ = MsgWaitForMultipleObjectsEx(0, nullVoid(), 100, QS_ALLINPUT, 0);
    }
}

fn logU32(prefix: []const u8, value: u32) void {
    var b: [64]u8 = undefined;
    var at: usize = 0;
    _ = appendStr(b[0..], &at, prefix);
    var nb: [16]u8 = undefined;
    const digits = parse.utoa64(nb[0..], @intCast(u64, value));
    _ = appendStr(b[0..], &at, digits);
    logLine(b[0..at]);
}

fn zeroItem(m: *resident.MenuItem) void {
    var i: usize = 0;
    while (i < m.label.len) : (i += 1) m.label[i] = 0;
    i = 0;
    while (i < m.exe.len) : (i += 1) m.exe[i] = 0;
    i = 0;
    while (i < m.args.len) : (i += 1) m.args[i] = 0;
    m.command_id = 0;
    m.mode = resident.LaunchMode.in_process;
    m.timeout_ms = 0;
    m.singleton = false;
}

fn defaultWallItem() resident.MenuItem {
    var m: resident.MenuItem = undefined;
    zeroItem(&m);
    _ = copyTo(m.label[0..], "Refresh wallpaper now");
    _ = copyTo(m.exe[0..], "z98wall.exe");
    _ = copyTo(m.args[0..], "--once");
    m.command_id = ID_WALL;
    m.mode = resident.LaunchMode.spawn_wait;
    m.timeout_ms = WALL_TIMEOUT_MS;
    m.singleton = true;
    return m;
}

fn defaultClipItem() resident.MenuItem {
    var m: resident.MenuItem = undefined;
    zeroItem(&m);
    _ = copyTo(m.label[0..], "Share clipboard");
    _ = copyTo(m.exe[0..], "z98clip.exe");
    _ = copyTo(m.args[0..], "");
    m.command_id = ID_CLIP;
    m.mode = resident.LaunchMode.spawn_detached;
    m.timeout_ms = 0;
    m.singleton = true;
    return m;
}

fn cstrSlice(buf: []const u8) []const u8 {
    var i: usize = 0;
    while (i < buf.len and buf[i] != 0) : (i += 1) {}
    return buf[0..i];
}

fn findMenuItem(r: *resident.Resident, id: u32) ?resident.MenuItem {
    var i: usize = 0;
    while (i < r.menu_count) : (i += 1) {
        if (r.menu[i].command_id == id) return r.menu[i];
    }
    return null;
}

fn loadMenus(r: *resident.Resident) void {
    var tmp: [PATH_BUF]u8 = undefined;
    if (joinPath(baseSlice(), INI_NAME, tmp[0..])) |ini| {
        resident.residentMenuLoad(r, ini) catch {
            logLine("menu parse failed");
            r.menu_count = 0;
        };
    }
    logU32("menu count ", @intCast(u32, r.menu_count));

    var i: usize = 0;
    while (i < r.menu_count) : (i += 1) {
        _ = resident.menuAdd(r, r.menu[i].command_id, cstrSlice(r.menu[i].label[0..]));
    }

    g_wall_item_ready = false;
    g_arch_item_ready = false;
    g_sky_item_ready = false;
    g_up_item_ready = false;
    if (findMenuItem(r, ID_WALL)) |item| {
        g_wall_item = item;
        g_wall_item_ready = true;
    } else {
        g_wall_item = defaultWallItem();
        g_wall_item_ready = true;
    }
    if (findMenuItem(r, ID_ARCH)) |item| {
        g_arch_item = item;
        g_arch_item_ready = true;
    }
    if (findMenuItem(r, ID_SKY)) |item| {
        g_sky_item = item;
        g_sky_item_ready = true;
    }
    if (findMenuItem(r, ID_UP)) |item| {
        g_up_item = item;
        g_up_item_ready = true;
    }
}

fn persistLanIp(ip: []const u8) bool {
    var tmp: [PATH_BUF]u8 = undefined;
    const path = joinPath(baseSlice(), INI_NAME, tmp[0..]) orelse return false;
    arena_mod.reset(&g_work_arena);
    const body = file_mod.readAll(&g_work_arena, path) catch "";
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
                in_res = eq(std.str.trim(t[1..c]), "resident");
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
                    if (eq(std.str.trim(t[0..ea]), "lan_ip")) {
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

fn setLanIp(ip: []const u8) void {
    if (ip.len == 0 or ip.len > LAN_IP_BUF) return;
    g_lan_ip_len = copyTo(g_lan_ip_buf[0..], ip);
    if (persistLanIp(ip)) {
        logLine("lan set");
    } else {
        logLine("lan persist failed");
    }
}

fn initLanPicker(r: *resident.Resident) void {
    var cands: [8]net.IpAddr = undefined;
    const n = net.lanCandidates(&cands);
    if (n > 1) {
        var i: usize = 0;
        while (i < n) : (i += 1) {
            var ipb: [LAN_IP_BUF]u8 = undefined;
            const ip = net.formatIp(ipb[0..], cands[i]);
            var label: [48]u8 = undefined;
            var at: usize = 0;
            _ = appendStr(label[0..], &at, "LAN: ");
            _ = appendStr(label[0..], &at, ip);
            _ = resident.menuAdd(r, ID_LAN_BASE + @intCast(u32, i), label[0..at]);
        }
        logU32("lan candidates ", @intCast(u32, n));
    } else if (n == 1 and g_lan_ip_len == 0) {
        var ipb: [LAN_IP_BUF]u8 = undefined;
        const ip = net.formatIp(ipb[0..], cands[0]);
        g_lan_ip_len = copyTo(g_lan_ip_buf[0..], ip);
    }
}

fn lanPick(id: u32) bool {
    if (id < ID_LAN_BASE) return false;
    const idx: usize = @intCast(usize, id - ID_LAN_BASE);
    var cands: [8]net.IpAddr = undefined;
    const n = net.lanCandidates(&cands);
    if (idx >= n) return false;
    var ipb: [LAN_IP_BUF]u8 = undefined;
    const ip = net.formatIp(ipb[0..], cands[idx]);
    setLanIp(ip);
    return true;
}

fn lanPickerAction() void {
    var cands: [8]net.IpAddr = undefined;
    const n = net.lanCandidates(&cands);
    if (n == 1) {
        var ipb: [LAN_IP_BUF]u8 = undefined;
        const ip = net.formatIp(ipb[0..], cands[0]);
        setLanIp(ip);
        return;
    }
    logU32("lan picker ", @intCast(u32, n));
}

fn dropQrShow(r: *resident.Resident) void {
    if (!g_drop_active) {
        logLine("qr no listener");
        return;
    }
    var url_buf: [160]u8 = undefined;
    const url = buildUploadUrl(url_buf[0..]) orelse {
        logLine("qr url unavailable");
        return;
    };
    if (!drop.qrUrlFits(url)) {
        logLine("qr url too long");
        return;
    }
    resident.showQrWindow(r, url, "z98res QR") catch {
        logLine("qr window failed");
        return;
    };
    logLine("qr window");
}

fn wallLaunch() void {
    if (!g_wall_item_ready or !g_resident_ready) return;
    if (g_wall_running) {
        logLine("wall busy");
        return;
    }
    g_wall_running = true;
    const code = resident.residentLaunch(g_resident_ptr, &g_wall_item, &g_launch_io) catch |e| {
        if (e == error.TimedOut) {
            logLine("wall timed out");
        } else if (e == error.AlreadyRunning) {
            logLine("wall already running");
        } else if (e == error.SpawnFailed) {
            logLine("wall spawn failed");
        } else {
            logLine("wall path failed");
        }
        @intCast(u32, 0xFFFFFFFF)
    };
    if (code != @intCast(u32, 0xFFFFFFFF)) logU32("wall exit ", code);
    g_wall_running = false;
}

fn clipLaunch() void {
    if (!g_clip_item_ready or !g_resident_ready) return;
    const pid = resident.residentLaunch(g_resident_ptr, &g_clip_item, &g_launch_io) catch |e| {
        if (e == error.AlreadyRunning) {
            logLine("clip already running");
        } else if (e == error.SpawnFailed) {
            logLine("clip spawn failed");
        } else {
            logLine("clip path failed");
        }
        @intCast(u32, 0xFFFFFFFF)
    };
    if (pid != @intCast(u32, 0xFFFFFFFF)) logU32("clip pid ", pid);
}

fn archLaunch() void {
    if (!g_arch_item_ready or !g_resident_ready) {
        logLine("arch not configured");
        return;
    }
    const pid = resident.residentLaunch(g_resident_ptr, &g_arch_item, &g_launch_io) catch |e| {
        if (e == error.AlreadyRunning) {
            logLine("arch already running");
        } else if (e == error.SpawnFailed) {
            logLine("arch spawn failed");
        } else {
            logLine("arch path failed");
        }
        return;
    };
    logU32("arch pid ", pid);
}

fn skyLaunch() void {
    if (!g_sky_item_ready or !g_resident_ready) {
        logLine("sky not configured");
        return;
    }
    const pid = resident.residentLaunch(g_resident_ptr, &g_sky_item, &g_launch_io) catch |e| {
        if (e == error.AlreadyRunning) {
            logLine("sky already running");
        } else if (e == error.SpawnFailed) {
            logLine("sky spawn failed");
        } else {
            logLine("sky path failed");
        }
        return;
    };
    logU32("sky pid ", pid);
}

fn upLaunch() void {
    if (!g_up_item_ready or !g_resident_ready) {
        logLine("up not configured");
        return;
    }
    const pid = resident.residentLaunch(g_resident_ptr, &g_up_item, &g_launch_io) catch |e| {
        if (e == error.AlreadyRunning) {
            logLine("up already running");
        } else if (e == error.SpawnFailed) {
            logLine("up spawn failed");
        } else {
            logLine("up path failed");
        }
        return;
    };
    logU32("up pid ", pid);
}

fn openCollection() void {
    if (g_ingest_coll_len == 0) {
        logLine("collection unavailable");
        return;
    }
    shell.shellOpen(g_ingest_coll_buf[0..g_ingest_coll_len]) catch {
        showError("Could not open the collection");
        logLine("collection open failed");
        return;
    };
    logLine("collection open");
}

// --- tasks ------------------------------------------------------------------

fn clockInit(ctx: *resident.Ctx) resident.ResError!void {
    _ = ctx;
}

fn clockTick(ctx: *resident.Ctx) void {
    if (g_self_test) return;
    const ok = syncNow();
    const ms: u32 = if (ok) CLOCK_READY_MS else CLOCK_RETRY_MS;
    _ = resident.timerSet(ctx.r, 0, ms);
}

fn clockCommand(ctx: *resident.Ctx, id: u32) void {
    if (id == ID_SHOW) {
        if (g_self_test) return;
        showUrlQr();
    } else if (id == ID_INBOX) {
        if (g_self_test) return;
        shell.shellOpen(drop.inboxSlice(&g_drop)) catch showError("Could not open the inbox");
    } else if (id == ID_OUTBOX) {
        if (g_self_test) return;
        shell.shellOpen(drop.outboxSlice(&g_drop)) catch showError("Could not open the outbox");
    } else if (id == ID_SYNC) {
        if (g_self_test) return;
        const ok = syncNow();
        _ = resident.timerSet(ctx.r, 0, if (ok) CLOCK_READY_MS else CLOCK_RETRY_MS);
    } else if (id == ID_AUTOSTART) {
        if (g_self_test) return;
        toggleAutostart();
    } else if (id == ID_EXIT) {
        if (g_self_test) return;
        logLine("exit");
        resident.close(ctx.r);
    }
}

fn clockMessage(ctx: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = ctx;
    _ = msg;
    _ = wparam;
    _ = lparam;
}

fn clockShutdown(ctx: *resident.Ctx) void {
    _ = ctx;
}

fn dropInit(ctx: *resident.Ctx) resident.ResError!void {
    if (g_self_test) return;
    drop.init(&g_drop, baseSlice(), ctx.hwnd) catch return error.WindowFailed;
    g_drop_active = true;
}

fn dropTick(ctx: *resident.Ctx) void {
    _ = ctx;
    if (g_self_test) return;
    drop.tick(&g_drop);
}

fn dropCommand(ctx: *resident.Ctx, id: u32) void {
    _ = ctx;
    _ = id;
}

fn dropMessage(ctx: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = ctx;
    if (g_self_test) return;
    if (msg == resident.WM_SOCKET) drop.asyncEvent(&g_drop, wparam, lparam);
}

fn shutdownDrop() void {
    if (g_drop_active) {
        drop.shutdown(&g_drop);
        g_drop_active = false;
    }
}

fn dropShutdown(ctx: *resident.Ctx) void {
    _ = ctx;
    shutdownDrop();
}

fn shotInit(ctx: *resident.Ctx) resident.ResError!void {
    _ = ctx;
}

fn shotTick(ctx: *resident.Ctx) void {
    _ = ctx;
}

fn shotCommand(ctx: *resident.Ctx, id: u32) void {
    _ = ctx;
    if (g_self_test) return;
    if (id == ID_CAPTURE) captureNow();
}

fn shotMessage(ctx: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = ctx;
    _ = msg;
    _ = wparam;
    _ = lparam;
}

fn shotShutdown(ctx: *resident.Ctx) void {
    _ = ctx;
}

fn wallInit(ctx: *resident.Ctx) resident.ResError!void {
    _ = ctx;
}

fn wallTick(ctx: *resident.Ctx) void {
    if (g_self_test) return;
    wallLaunch();
    _ = resident.timerSet(ctx.r, WALL_TIMER_ID, WALL_TIMER_MS);
    logU32("wall timer ", WALL_TIMER_MS);
}

fn wallCommand(ctx: *resident.Ctx, id: u32) void {
    if (g_self_test) return;
    if (id == ID_WALL) {
        wallLaunch();
        _ = resident.timerSet(ctx.r, WALL_TIMER_ID, WALL_TIMER_MS);
        logU32("wall timer ", WALL_TIMER_MS);
        return;
    }
    if (id == ID_DROP_QR) {
        dropQrShow(ctx.r);
        return;
    }
    if (id == ID_LAN) {
        lanPickerAction();
        return;
    }
    if (id == ID_CLIP) {
        clipLaunch();
        return;
    }
    if (id == ID_ARCH) {
        archLaunch();
        return;
    }
    if (id == ID_SKY) {
        skyLaunch();
        return;
    }
    if (id == ID_UP) {
        upLaunch();
        return;
    }
    if (id == ID_COLLECTION) {
        openCollection();
        return;
    }
    if (id >= ID_LAN_BASE and id < ID_LAN_BASE + 8) {
        if (!lanPick(id)) logLine("lan pick failed");
    }
}

fn wallMessage(ctx: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = ctx;
    _ = msg;
    _ = wparam;
    _ = lparam;
}

fn wallShutdown(ctx: *resident.Ctx) void {
    _ = ctx;
}

// --- ingest poll (P5-M4C Task 14) ------------------------------------------

fn loadIngestConfig() void {
    cache.defaultConfig(&g_ingest_cfg);
    var tmp: [PATH_BUF]u8 = undefined;
    if (joinPath(baseSlice(), "wall.ini", tmp[0..])) |ini| {
        cache.loadConfig(ini, &g_ingest_cfg);
    }
    g_ingest_coll_len = 0;
    storePath(cache.collectionSlice(&g_ingest_cfg), g_ingest_coll_buf[0..],
        &g_ingest_coll_len);
    g_ingest_inbox_len = 0;
    g_ingest_reject_len = 0;
    g_ingest_work_len = 0;
    if (g_ingest_coll_len == 0) return;
    if (joinPath(g_ingest_coll_buf[0..g_ingest_coll_len], "INBOX", tmp[0..])) |p| {
        g_ingest_inbox_len = copyTo(g_ingest_inbox_buf[0..], p);
    }
    if (g_ingest_inbox_len == 0) return;
    if (joinPath(g_ingest_inbox_buf[0..g_ingest_inbox_len], "REJECT", tmp[0..])) |r| {
        g_ingest_reject_len = copyTo(g_ingest_reject_buf[0..], r);
    }
    if (joinPath(g_ingest_inbox_buf[0..g_ingest_inbox_len], "WORK", tmp[0..])) |w| {
        g_ingest_work_len = copyTo(g_ingest_work_buf[0..], w);
    }
}

fn ensureIngestDirs() bool {
    if (g_ingest_coll_len == 0 or g_ingest_inbox_len == 0
        or g_ingest_reject_len == 0 or g_ingest_work_len == 0) {
        return false;
    }
    shell.ensureDir(g_ingest_coll_buf[0..g_ingest_coll_len]) catch return false;
    shell.ensureDir(g_ingest_inbox_buf[0..g_ingest_inbox_len]) catch return false;
    shell.ensureDir(g_ingest_reject_buf[0..g_ingest_reject_len]) catch return false;
    shell.ensureDir(g_ingest_work_buf[0..g_ingest_work_len]) catch return false;
    return true;
}

fn isIngestTemp(name: []const u8) bool {
    if (name.len < 8) return false;
    if (name[0] != 'P' or name[1] != 'A' or name[2] != 'R' or name[3] != 'T') return false;
    if (name[name.len - 4] != '.' or name[name.len - 3] != 'T'
        or name[name.len - 2] != 'M' or name[name.len - 1] != 'P') return false;
    return true;
}

fn validIngestName(name: []const u8) bool {
    if (name.len == 0 or name.len > INGEST_MAX_NAME) return false;
    if (cache.isDotName(name)) return false;
    var i: usize = 0;
    while (i < name.len) : (i += 1) {
        const c = name[i];
        if (c < 32) return false;
        if (c == '\\' or c == '/' or c == ':' or c == '*' or c == '?') return false;
        if (c == '"' or c == '<' or c == '>' or c == '|') return false;
    }
    return true;
}

fn ingestBaseName(path: []const u8) []const u8 {
    var at: usize = path.len;
    var i: usize = path.len;
    while (i > 0) : (i -= 1) {
        const c = path[i - 1];
        if (c == '\\' or c == '/') {
            at = i;
            break;
        }
        at = i - 1;
    }
    return path[at..];
}

fn ingestExePath(out: []u8) ?[]const u8 {
    var tmp: [PATH_BUF]u8 = undefined;
    const mp = os.modulePath(tmp[0..]) orelse return null;
    var last: usize = 0;
    var found = false;
    var i: usize = 0;
    while (i < mp.len) : (i += 1) {
        if (mp[i] == '\\' or mp[i] == '/') {
            last = i;
            found = true;
        }
    }
    if (!found) return null;
    var at: usize = 0;
    if (!appendStr(out, &at, mp[0 .. last + 1])) return null;
    if (!appendStr(out, &at, "z98wall.exe")) return null;
    return out[0..at];
}

fn buildIngestCommand(abs_file: []const u8, out: []u8) ?usize {
    var exe_buf: [PATH_BUF]u8 = undefined;
    const exe = ingestExePath(exe_buf[0..]) orelse return null;
    var at: usize = 0;
    if (!appendByte(out, &at, '"')) return null;
    if (!appendStr(out, &at, exe)) return null;
    if (!appendByte(out, &at, '"')) return null;
    if (!appendByte(out, &at, ' ')) return null;
    if (!appendStr(out, &at, "--ingest ")) return null;
    if (!appendByte(out, &at, '"')) return null;
    if (!appendStr(out, &at, abs_file)) return null;
    if (!appendByte(out, &at, '"')) return null;
    if (at >= out.len) return null;
    out[at] = 0;
    return at;
}

// Spawn one non-blocking detached worker. The cwd is the writable base (not the
// worker cwd) so wall.ini/credit/ntfy resolve the same way as the poller; the
// absolute file path carries the collection so the worker never derives it
// from cwd.
fn spawnIngestWorker(abs_file: []const u8) bool {
    var cmd: [INGEST_CMD_BYTES]u8 = undefined;
    if (buildIngestCommand(abs_file, cmd[0..]) == null) return false;
    var exe_buf: [PATH_BUF]u8 = undefined;
    const exe = ingestExePath(exe_buf[0..]) orelse return false;
    var exe_nul: [PATH_BUF]u8 = undefined;
    const exe_len = copyTo(exe_nul[0..], exe);
    if (exe_len + 1 > exe_nul.len) return false;
    exe_nul[exe_len] = 0;
    var cwd: [PATH_BUF]u8 = undefined;
    const n = copyTo(cwd[0..], baseSlice());
    if (n + 1 > cwd.len) return false;
    cwd[n] = 0;
    var startup: [68]u8 = undefined;
    var i: usize = 0;
    while (i < startup.len) : (i += 1) startup[i] = 0;
    startup[0] = 68;
    var info: LaunchInfo = undefined;
    const rc = launchSpawn(
        @ptrCast(*const void, &exe_nul[0]),
        @ptrCast([*]u8, &cmd[0]),
        @ptrCast(*const void, &cwd[0]),
        @ptrCast(*void, &startup[0]),
        @ptrCast(*void, &info),
        os.CREATE_NO_WINDOW);
    if (rc == 0) return false;
    g_ingest_hproc = info.hProcess;
    g_ingest_running = true;
    g_ingest_start_ms = time.ticksMs();
    logU32("ingest pid ", info.dwProcessId);
    return true;
}

fn rejectClaimed(reason: []const u8) void {
    if (g_ingest_claim_len == 0) return;
    const claim = g_ingest_claim_buf[0..g_ingest_claim_len];
    if (!file_mod.exists(claim)) return;
    const name = ingestBaseName(claim);
    var tbuf: [PATH_BUF]u8 = undefined;
    const target = joinPath(g_ingest_reject_buf[0..g_ingest_reject_len],
        if (name.len == 0) "INGEST.BAD" else name, tbuf[0..]) orelse {
        logLine("ingest claim reject failed");
        return;
    };
    file_mod.remove(target) catch {};
    file_mod.rename(claim, target) catch {
        logLine("ingest claim reject failed");
        return;
    };
    logLine(reason);
}

fn ingestReap() void {
    if (!g_ingest_running) return;
    const w = os.waitForSingleObject(g_ingest_hproc, 0);
    if (w != os.WAIT_OBJECT_0) {
        const now = time.ticksMs();
        if (now - g_ingest_start_ms >= INGEST_WORKER_TIMEOUT_MS) {
            _ = os.terminateProcess(g_ingest_hproc, 1);
            _ = os.waitForSingleObject(g_ingest_hproc, 5000);
            var timed_code: u32 = 0;
            _ = os.getExitCodeProcess(g_ingest_hproc, &timed_code);
            _ = os.closeHandle(g_ingest_hproc);
            g_ingest_running = false;
            logLine("ingest timed out");
            rejectClaimed("ingest reject worker");
            g_ingest_claim_len = 0;
        }
        return;
    }
    var code: u32 = 0;
    _ = os.getExitCodeProcess(g_ingest_hproc, &code);
    _ = os.closeHandle(g_ingest_hproc);
    g_ingest_running = false;
    logU32("ingest exit ", code);
    if (g_ingest_claim_len != 0) {
        rejectClaimed(if (code != 0) "ingest reject worker" else "ingest reject stale");
        g_ingest_claim_len = 0;
    }
}

fn rejectInboxName(name: []const u8) void {
    var sbuf: [PATH_BUF]u8 = undefined;
    var tbuf: [PATH_BUF]u8 = undefined;
    const src = joinPath(g_ingest_inbox_buf[0..g_ingest_inbox_len], name, sbuf[0..]) orelse {
        logLine("ingest reject name");
        return;
    };
    const target = joinPath(g_ingest_reject_buf[0..g_ingest_reject_len],
        "INGEST.BAD", tbuf[0..]) orelse {
        logLine("ingest reject name");
        return;
    };
    file_mod.remove(target) catch {};
    file_mod.rename(src, target) catch {
        logLine("ingest reject name");
        return;
    };
    logLine("ingest reject name");
}

fn claimAndSpawn(name: []const u8) void {
    var sbuf: [PATH_BUF]u8 = undefined;
    var cbuf: [PATH_BUF]u8 = undefined;
    const src = joinPath(g_ingest_inbox_buf[0..g_ingest_inbox_len], name, sbuf[0..]) orelse {
        rejectInboxName(name);
        return;
    };
    const claim = joinPath(g_ingest_work_buf[0..g_ingest_work_len], name, cbuf[0..]) orelse {
        rejectInboxName(name);
        return;
    };
    file_mod.remove(claim) catch {};
    file_mod.rename(src, claim) catch {
        logLine("ingest claim failed");
        return;
    };
    g_ingest_claim_len = copyTo(g_ingest_claim_buf[0..], claim);
    g_ingest_spawn_failures = 0;
    if (!spawnIngestWorker(claim)) {
        g_ingest_spawn_failures = 1;
        logLine("ingest spawn retry");
    }
}

fn ingestPoll() void {
    if (!g_ingest_ready or !g_resident_ready) return;
    if (g_ingest_polling) {
        logLine("ingest reentry");
        return;
    }
    g_ingest_polling = true;
    ingestReap();
    if (g_ingest_running) {
        logLine("ingest busy");
        g_ingest_polling = false;
        return;
    }
    // A prior tick may have claimed a file but failed to create the process
    // (transient CreateProcess failure under load). Retry the same claim before
    // scanning; give up after three attempts so a persistently unspawnable
    // path cannot loop forever.
    if (g_ingest_claim_len != 0) {
        const claim = g_ingest_claim_buf[0..g_ingest_claim_len];
        if (file_mod.exists(claim)) {
            if (!spawnIngestWorker(claim)) {
                g_ingest_spawn_failures += 1;
                if (g_ingest_spawn_failures >= 3) {
                    rejectClaimed("ingest spawn failed");
                    g_ingest_claim_len = 0;
                    g_ingest_spawn_failures = 0;
                } else {
                    logLine("ingest spawn retry");
                }
            } else {
                g_ingest_spawn_failures = 0;
            }
            g_ingest_polling = false;
            return;
        }
        g_ingest_claim_len = 0;
        g_ingest_spawn_failures = 0;
    }
    if (!ensureIngestDirs()) {
        logLine("ingest dirs failed");
        g_ingest_polling = false;
        return;
    }
    var ar = arena_mod.init(g_ingest_arena_buf[0..]);
    var d = file_mod.openDir(&ar, g_ingest_inbox_buf[0..g_ingest_inbox_len]) catch {
        arena_mod.reset(&ar);
        g_ingest_polling = false;
        return;
    };
    var chosen: [INGEST_MAX_NAME]u8 = undefined;
    var chosen_len: usize = 0;
    while (true) {
        const ent_opt = file_mod.readDir(&ar, &d) catch null;
        if (ent_opt) |ent| {
            if (ent.is_dir or cache.isDotName(ent.name) or isIngestTemp(ent.name)) {
                continue;
            }
            if (!validIngestName(ent.name)) {
                rejectInboxName(ent.name);
                continue;
            }
            if (chosen_len == 0) {
                chosen_len = copyTo(chosen[0..], ent.name);
            }
        } else {
            break;
        }
    }
    file_mod.closeDir(&d);
    arena_mod.reset(&ar);
    if (chosen_len != 0) claimAndSpawn(chosen[0..chosen_len]);
    g_ingest_polling = false;
}

fn ingestInit(ctx: *resident.Ctx) resident.ResError!void {
    _ = ctx;
    if (g_self_test) return;
    g_ingest_polling = false;
    g_ingest_running = false;
    g_ingest_claim_len = 0;
    g_ingest_spawn_failures = 0;
    loadIngestConfig();
    if (!ensureIngestDirs()) {
        logLine("ingest dirs failed");
        return;
    }
    g_ingest_ready = true;
    logLine("ingest ready");
}

fn ingestTick(ctx: *resident.Ctx) void {
    if (g_self_test) return;
    ingestPoll();
    _ = resident.timerSet(ctx.r, INGEST_TIMER_ID, INGEST_TIMER_MS);
    logU32("ingest timer ", INGEST_TIMER_MS);
}

fn ingestCommand(ctx: *resident.Ctx, id: u32) void {
    _ = ctx;
    _ = id;
}

fn ingestMessage(ctx: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = ctx;
    _ = msg;
    _ = wparam;
    _ = lparam;
}

fn ingestShutdown(ctx: *resident.Ctx) void {
    _ = ctx;
    if (g_ingest_running) {
        _ = os.terminateProcess(g_ingest_hproc, 1);
        _ = os.waitForSingleObject(g_ingest_hproc, 5000);
        _ = os.closeHandle(g_ingest_hproc);
        g_ingest_running = false;
    }
    if (g_ingest_claim_len != 0) {
        rejectClaimed("ingest reject worker");
        g_ingest_claim_len = 0;
    }
}

fn captureNow() void {
    if (g_shot_delay > 0) time.sleepMs(g_shot_delay);
    var path_buf: [PATH_BUF]u8 = undefined;
    arena_mod.reset(&g_work_arena);
    _ = shot.writeShot(&g_work_arena, shotOutSlice(), g_shot_cursor, path_buf[0..]) catch {
        showError("Capture failed");
        logLine("capture failed");
        return;
    };
    logLine("capture ok");
}

// --- lifecycle --------------------------------------------------------------

fn runSelfTest() i32 {
    g_self_test = true;

    var ctxs: [5]resident.Ctx = undefined;
    const r = resident.openTest(TASKS[0..], ctxs[0..]);
    var i: usize = 0;
    while (i < SELF_TEST_TICKS) : (i += 1) {
        resident.dispatchMessage(r, resident.WM_TIMER, 0, 0);
        resident.dispatchMessage(r, resident.WM_TIMER, 1, 0);
        resident.dispatchMessage(r, resident.WM_TIMER, 2, 0);
        resident.dispatchMessage(r, resident.WM_TIMER, INGEST_TIMER_ID, 0);
    }
    resident.dispatchMessage(r, resident.WM_COMMAND, 0xFFFF, 0);

    var a134: [QR_MAX_URL]u8 = undefined;
    i = 0;
    while (i < a134.len) : (i += 1) a134[i] = 'A';
    if (!drop.qrUrlFits(a134[0..])) return EXIT_FAIL;

    var a135: [QR_MAX_URL + 1]u8 = undefined;
    i = 0;
    while (i < a135.len) : (i += 1) a135[i] = 'A';
    if (drop.qrUrlFits(a135[0..])) return EXIT_FAIL;

    var path_buf: [PATH_BUF]u8 = undefined;
    const path = qrPath(path_buf[0..]) orelse return EXIT_FAIL;
    if (!writeQrBmp(&g_work_arena, a134[0..], path)) return EXIT_FAIL;
    return EXIT_OK;
}

fn usage() void {
    std.io.write("usage: z98res [--install|--uninstall|--self-test]\n");
}

fn resolveBase(ar: *arena_mod.Arena) ?[]const u8 {
    return shell.writableDir(ar) catch return null;
}

fn openResident() ?*resident.Resident {
    g_open_status = 0;
    return resident.open(TITLE, TASKS[0..]) catch |e| {
        if (e == error.AlreadyRunning) {
            g_open_status = 1;
        } else {
            g_open_status = 2;
        }
        return null;
    };
}

fn runOpened(r: *resident.Resident) void {
    g_hwnd = r.hwnd;
    g_resident_ptr = r;
    g_resident_ready = true;

    _ = resident.menuAdd(r, ID_SHOW, "Show upload URL / QR");
    _ = resident.menuAdd(r, ID_INBOX, "Open inbox");
    _ = resident.menuAdd(r, ID_OUTBOX, "Open outbox");
    _ = resident.menuAdd(r, ID_CAPTURE, "Capture screenshot");
    _ = resident.menuAdd(r, ID_SYNC, "Sync time now");
    _ = resident.menuAdd(r, ID_AUTOSTART, "Start with Windows");
    _ = resident.menuAdd(r, ID_CLIP, "Share clipboard");
    _ = resident.menuAdd(r, ID_EXIT, "Exit");

    g_clip_item = defaultClipItem();
    g_clip_item_ready = true;

    loadMenus(r);
    initLanPicker(r);

    _ = resident.timerSet(r, 0, CLOCK_RETRY_MS);
    _ = resident.timerSet(r, 1, DROP_HOUSEKEEP_MS);
    _ = resident.timerSet(r, INGEST_TIMER_ID, INGEST_TIMER_MS);
    _ = resident.trayTip(r, "z98res: LAN transfer ready");

    if (g_autostart) _ = installRunKey();

    logLine("start");
    resident.dispatchMessage(r, resident.WM_TIMER, WALL_TIMER_ID, 0);
    runMessageLoop(r);
    g_resident_ready = false;
    shutdownDrop();
    logLine("stop");
    resident.close(r);
    os.exit(EXIT_OK);
}

fn run() void {
    shell.ensureDir(stateDirSlice()) catch {
        logLine("state dir failed");
        os.exit(EXIT_FAIL);
    };

    const r_opt = openResident();
    if (r_opt) |r| {
        runOpened(r);
    } else {
        if (g_open_status == 1) os.exit(EXIT_OK);
        logLine("resident open failed");
        os.exit(EXIT_FAIL);
    }
}

fn startApp(base: []const u8) void {
    g_base_len = copyTo(g_base_buf[0..], base);
    g_work_arena = arena_mod.init(g_work_arena_buf[0..]);
    setLogPath();
    setCrashPaths();
    std.debug.setTrapHandler(crashHandler);
    cred.installCrashRedaction();

    if (os.argc() >= 2) {
        const arg = os.argv(1);
        if (eq(arg, "--install")) {
            if (installRunKey()) os.exit(EXIT_OK);
            os.exit(EXIT_FAIL);
        }
        if (eq(arg, "--uninstall")) {
            if (removeRunKey()) os.exit(EXIT_OK);
            os.exit(EXIT_FAIL);
        }
        if (eq(arg, "--self-test")) {
            os.exit(runSelfTest());
        }
        usage();
        os.exit(EXIT_ARGS);
    }

    loadResidentConfig();
    loadTimeConfig();
    run();
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);

    var ar = arena_mod.init(g_arena_buf[0..]);
    const base_opt = resolveBase(&ar);
    if (base_opt) |base| {
        startApp(base);
    } else {
        os.exit(EXIT_FAIL);
    }
}
