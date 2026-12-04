// main.zig — z98time: console clock rescue for P5-M1 (spec §9.1).
//
// Modes:
//   z98time --ensure
//   z98time --status
//   z98time --query
//   z98time --set-manual YYYY-MM-DDTHH:MM:SSZ
//
// Exit codes: 0 ready, 1 invalid/network failure, 2 bad args, 3 state failure,
// 4 set-time failure, 5 approximate (explicit override only).
//
// Config `z98time.ini` lives in the writable directory (exe dir when writable,
// else TEMP, else C:\WINDOWS\TEMP); section `[time]` keys floor, slack,
// timeout_ms, servers, state, allow_approximate. The default state file is
// `z98time.st` in that same writable directory. No fallback subdirectory is
// created.
//
// The app never reads local time: every value is UTC. --status and --query are
// read-only; --ensure only sets the clock after a validated SNTP sample; and
// --set-manual validates the calendar value before the setter runs.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const os = @import("std_os.zig");
const file_mod = @import("std_file.zig");
const parse = @import("std_parse.zig");
const sync = @import("std_time_sync.zig");
const sntp = @import("std_sntp.zig");
const time = @import("std_time.zig");

const DEFAULT_FLOOR: i64 = 1767225600;
const DEFAULT_SLACK: i64 = 86400;
const DEFAULT_TIMEOUT_MS: u32 = 1500;
const INI_NAME: []const u8 = "z98time.ini";
const STATE_NAME: []const u8 = "z98time.st";
const PROBE_NAME: []const u8 = "z98probe.tmp";
const WIN_TEMP: []const u8 = "C:\\WINDOWS\\TEMP";

const EXIT_READY: i32 = 0;
const EXIT_INVALID: i32 = 1;
const EXIT_ARGS: i32 = 2;
const EXIT_STATE: i32 = 3;
const EXIT_SET: i32 = 4;
const EXIT_APPROX: i32 = 5;

const PATH_BUF: usize = 512;
const ARENA_BUF: usize = 65536;
const CRASH_BUF: usize = 4096;
const MAX_SERVERS: usize = 4;
const MAX_FRAMES: usize = 32;

const Config = sync.TimeSyncConfig;

var g_arena_buf: [ARENA_BUF]u8 = undefined;
var g_crash_buf: [CRASH_BUF]u8 = undefined;
var g_servers: [MAX_SERVERS][]const u8 = undefined;
var g_server_count: usize = 0;

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn writeStr(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn usage() void {
    writeStr("usage: z98time [--ensure|--status|--query|--set-manual YYYY-MM-DDTHH:MM:SSZ]\n");
    writeStr("exit: 0 ready, 1 invalid/network, 2 bad args, 3 state, 4 set-time, 5 approximate\n");
}

fn dotDir(out: []u8) []const u8 {
    if (out.len == 0) return out[0..0];
    out[0] = '.';
    return out[0..1];
}

// Exe directory with no trailing separator. std_os.modulePath is null on
// POSIX, so the native fallback is the current directory (the focused tier
// runs the app from the directory it treats as the exe directory).
fn resolveExeDir(out: []u8) []const u8 {
    const mp = os.modulePath(out) orelse return dotDir(out);
    var i: usize = mp.len;
    while (i > 0) {
        i -= 1;
        if (mp[i] == '\\' or mp[i] == '/') {
            if (i == 0) {
                out[0] = mp[0];
                return out[0..1];
            }
            return mp[0..i];
        }
    }
    return dotDir(out);
}

fn join(dir: []const u8, name: []const u8, out: []u8) ?[]const u8 {
    var sep: u8 = '/';
    if (@isWindows()) sep = '\\';
    var add_sep = false;
    if (dir.len > 0) {
        const last = dir[dir.len - 1];
        if (last != '\\' and last != '/') add_sep = true;
    }
    var need: usize = dir.len + name.len;
    if (add_sep) need += 1;
    if (need > out.len) return null;
    var at: usize = 0;
    var i: usize = 0;
    while (i < dir.len) : (i += 1) {
        out[at] = dir[i];
        at += 1;
    }
    if (add_sep) {
        out[at] = sep;
        at += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        out[at] = name[i];
        at += 1;
    }
    return out[0..need];
}

fn isAbsPath(p: []const u8) bool {
    if (p.len == 0) return false;
    if (p[0] == '/' or p[0] == '\\') return true;
    if (p.len >= 2 and p[1] == ':') return true;
    return false;
}

// Create+delete writable probe. A failed write still attempts to remove any
// residue so the probe leaves nothing behind on a reachable path.
fn probeWritable(dir: []const u8) bool {
    var pbuf: [PATH_BUF]u8 = undefined;
    const path = join(dir, PROBE_NAME, pbuf[0..]) orelse return false;
    var one: [1]u8 = undefined;
    one[0] = 1;
    var created = true;
    file_mod.writeAll(path, one[0..]) catch {
        created = false;
    };
    if (created) {
        file_mod.remove(path) catch return false;
        return true;
    }
    if (file_mod.exists(path)) {
        file_mod.remove(path) catch return false;
    }
    return false;
}

// Writable base directory: exe dir if probe succeeds, else TEMP, else the
// fixed Win9x fallback. No subdirectory is created.
fn resolveWritableBase(exe_buf: []u8) []const u8 {
    const exe_dir = resolveExeDir(exe_buf);
    if (probeWritable(exe_dir)) return exe_dir;

    const temp = os.env("TEMP");
    if (temp) |t| {
        if (t.len > 0) return t;
    }
    return WIN_TEMP;
}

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
            g_servers[g_server_count] = piece;
            g_server_count += 1;
        }
        if (end == value.len) break;
        start = end + 1;
    }
}

fn parseKeyValue(line: []const u8, cfg: *Config) void {
    const eq_at = std.str.findChar(line, '=') orelse return;
    const key = std.str.trim(line[0..eq_at]);
    const value = std.str.trim(line[eq_at + 1 ..]);
    if (eq(key, "floor")) {
        if (parse.parseInt64(value)) |v| cfg.floor_unix = v;
        return;
    }
    if (eq(key, "slack")) {
        if (parse.parseInt64(value)) |v| cfg.regress_slack_sec = v;
        return;
    }
    if (eq(key, "timeout_ms")) {
        if (parse.parseUint(value)) |v| cfg.timeout_ms = v;
        return;
    }
    if (eq(key, "servers")) {
        setServers(value);
        return;
    }
    if (eq(key, "state")) {
        cfg.state_path = value;
        return;
    }
    if (eq(key, "allow_approximate")) {
        if (std.str.eqIgnoreCase(value, "true") or eq(value, "1")) {
            cfg.allow_approximate = true;
        } else {
            cfg.allow_approximate = false;
        }
        return;
    }
}

fn parseConfig(body: []const u8, cfg: *Config) void {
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
                    var name: []const u8 = line[1..c];
                    name = std.str.trim(name);
                    in_time = eq(name, "time");
                } else {
                    in_time = false;
                }
            } else if (in_time) {
                parseKeyValue(line, cfg);
            }
        }
        if (end == body.len) break;
        start = end + 1;
    }
}

fn loadConfig(arena: *std.arena.Arena, path: []const u8, cfg: *Config) void {
    const body = file_mod.readAll(arena, path) catch return;
    parseConfig(body, cfg);
}

fn defaultConfig() Config {
    return Config{
        .floor_unix = DEFAULT_FLOOR,
        .regress_slack_sec = DEFAULT_SLACK,
        .timeout_ms = DEFAULT_TIMEOUT_MS,
        .servers = g_servers[0..g_server_count],
        .state_path = "",
        .allow_approximate = false,
    };
}

fn statusName(s: sync.TimeStatus) []const u8 {
    if (s == .ready) {
        var v: []const u8 = "ready";
        return v;
    }
    if (s == .approximate) {
        var v: []const u8 = "approximate";
        return v;
    }
    var v: []const u8 = "invalid";
    return v;
}

fn sourceName(s: sync.TimeSource) []const u8 {
    if (s == .rtc) {
        var v: []const u8 = "rtc";
        return v;
    }
    if (s == .sntp) {
        var v: []const u8 = "sntp";
        return v;
    }
    if (s == .manual) {
        var v: []const u8 = "manual";
        return v;
    }
    var v: []const u8 = "last_good";
    return v;
}

fn statusExit(s: sync.TimeStatus) i32 {
    if (s == .ready) return EXIT_READY;
    if (s == .approximate) return EXIT_APPROX;
    return EXIT_INVALID;
}

fn syncErrExit(e: sync.TimeSyncError) i32 {
    if (e == error.SetTimeFailed) return EXIT_SET;
    if (e == error.StateReadFailed) return EXIT_STATE;
    if (e == error.StateWriteFailed) return EXIT_STATE;
    if (e == error.OutOfMemory) return EXIT_STATE;
    return EXIT_INVALID;
}

fn d2(s: []const u8, at: usize) ?i32 {
    if (at + 2 > s.len) return null;
    const a = s[at];
    const b = s[at + 1];
    if (a < '0' or a > '9' or b < '0' or b > '9') return null;
    return @intCast(i32, (@intCast(i32, a - '0') * 10) + @intCast(i32, b - '0'));
}

fn parseManual(s: []const u8) ?i64 {
    if (s.len != 20) return null;
    if (s[4] != '-' or s[7] != '-' or s[10] != 'T') return null;
    if (s[13] != ':' or s[16] != ':' or s[19] != 'Z') return null;

    var year: i32 = 0;
    var yi: usize = 0;
    while (yi < 4) : (yi += 1) {
        const c = s[yi];
        if (c < '0' or c > '9') return null;
        year = year * 10 + @intCast(i32, c - '0');
    }
    const month = d2(s, 5) orelse return null;
    const day = d2(s, 8) orelse return null;
    const hour = d2(s, 11) orelse return null;
    const minute = d2(s, 14) orelse return null;
    const second = d2(s, 17) orelse return null;

    const st = time.SystemTime{
        .year = year,
        .month = month,
        .day = day,
        .hour = hour,
        .minute = minute,
        .second = second,
        .millis = 0,
    };
    const unix = time.systemTimeToUnix(st) catch return null;
    return unix;
}

fn crashHandler(ctx: *std.debug.TrapContext) void {
    _ = std.debug.writeCoreDump(ctx, "crash.dmp") catch {};
    var ar = std.arena.init(g_crash_buf[0..]);
    var b = std.buf.init(&ar);
    std.debug.backtraceLimited(ctx, &b, MAX_FRAMES) catch {};
    file_mod.writeAll("crash.log", std.buf.slice(&b)) catch {};
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    std.debug.setTrapHandler(crashHandler);
    setDefaultServers();

    if (os.argc() < 2) {
        usage();
        os.exit(EXIT_ARGS);
    }
    const mode = os.argv(1);
    var manual_arg: []const u8 = "";
    if (eq(mode, "--set-manual")) {
        if (os.argc() != 3) {
            usage();
            os.exit(EXIT_ARGS);
        }
        manual_arg = os.argv(2);
    } else if (eq(mode, "--ensure") or eq(mode, "--status") or eq(mode, "--query")) {
        if (os.argc() != 2) {
            usage();
            os.exit(EXIT_ARGS);
        }
    } else {
        usage();
        os.exit(EXIT_ARGS);
    }

    var exe_buf: [PATH_BUF]u8 = undefined;
    var ini_buf: [PATH_BUF]u8 = undefined;
    var state_buf: [PATH_BUF]u8 = undefined;

    const base = resolveWritableBase(exe_buf[0..]);
    var ini_path: []const u8 = "";
    if (join(base, INI_NAME, ini_buf[0..])) |v| {
        ini_path = v;
    } else {
        writeStr("z98time: config path too long\n");
        os.exit(EXIT_STATE);
    }

    var arena = std.arena.init(g_arena_buf[0..]);
    var cfg = defaultConfig();
    loadConfig(&arena, ini_path, &cfg);
    cfg.servers = g_servers[0..g_server_count];

    if (cfg.state_path.len > 0) {
        if (!isAbsPath(cfg.state_path)) {
            if (join(base, cfg.state_path, state_buf[0..])) |sp| {
                cfg.state_path = sp;
            } else {
                writeStr("z98time: state path too long\n");
                os.exit(EXIT_STATE);
            }
        }
    } else {
        if (join(base, STATE_NAME, state_buf[0..])) |sp| {
            cfg.state_path = sp;
        } else {
            writeStr("z98time: state path too long\n");
            os.exit(EXIT_STATE);
        }
    }

    if (eq(mode, "--status")) {
        var st = sync.TimeState{ .last_good_unix = 0, .source = .rtc, .uncertainty_ms = 0 };
        var has_state = true;
        var oom = false;
        sync.timeStateRead(&arena, cfg, &st) catch |e| {
            if (e == error.OutOfMemory) oom = true;
            has_state = false;
        };
        if (oom) {
            writeStr("z98time: out of memory\n");
            os.exit(EXIT_STATE);
        }
        const status = sync.timeStatus(&arena, cfg) catch |e| {
            writeStr("z98time: state failure\n");
            os.exit(syncErrExit(e));
        };
        writeStr("rtc=");
        std.fmt.printI64(time.wallClockUnix());
        writeStr("\nlast_good=");
        if (has_state) {
            std.fmt.printI64(st.last_good_unix);
        } else {
            writeStr("none");
        }
        writeStr("\nsource=");
        if (has_state) {
            writeStr(sourceName(st.source));
        } else {
            writeStr("none");
        }
        if (has_state) {
            writeStr("\nuncertainty_ms=");
            std.fmt.printU32(st.uncertainty_ms);
        }
        writeStr("\nstatus=");
        writeStr(statusName(status));
        writeStr("\n");
        os.exit(statusExit(status));
    }

    if (eq(mode, "--ensure")) {
        const status = sync.timeEnsure(&arena, cfg) catch |e| {
            writeStr("z98time: ensure failure\n");
            os.exit(syncErrExit(e));
        };
        writeStr("ensure=");
        writeStr(statusName(status));
        writeStr("\n");
        os.exit(statusExit(status));
    }

    if (eq(mode, "--query")) {
        var sample: sntp.SntpSample = undefined;
        sntp.queryBest(cfg.servers, cfg.timeout_ms, &sample) catch {
            writeStr("z98time: query failed\n");
            os.exit(EXIT_INVALID);
        };
        const server = sample.server[0..@intCast(usize, sample.server_len)];
        writeStr("server=");
        writeStr(server);
        writeStr("\nunix=");
        std.fmt.printI64(sample.unix);
        writeStr("\noffset_ms=");
        std.fmt.printI64(sample.offset_ms);
        writeStr("\nrtt_ms=");
        std.fmt.printU32(sample.rtt_ms);
        writeStr("\nstratum=");
        std.fmt.printU32(@intCast(u32, sample.stratum));
        writeStr("\n");
        os.exit(EXIT_READY);
    }

    var unix: i64 = 0;
    if (parseManual(manual_arg)) |v| {
        unix = v;
    } else {
        writeStr("z98time: bad --set-manual UTC value\n");
        os.exit(EXIT_ARGS);
    }
    sync.timeSetManual(unix, cfg) catch |e| {
        writeStr("z98time: set-manual failure\n");
        os.exit(syncErrExit(e));
    };
    writeStr("set-manual: ok\n");
    os.exit(EXIT_READY);
}
