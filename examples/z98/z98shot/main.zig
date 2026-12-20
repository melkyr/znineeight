// main.zig — z98shot: foreground screenshot export for P5-M2 (spec §9.1).
//
// Usage:
//   z98shot.exe [--out DIR] [--delay MS] [--cursor] [--pnm FILE]
//
// Defaults come from `resident.ini` in the writable directory, section
// `[shot]`: outdir, delay (milliseconds), cursor. A missing/unreadable config
// uses C:\OUTBOX, 0 ms, cursor off. Command-line options override the config.
// Delay is bounded 0..30000 ms. The output is always a 24-bit bottom-up BMP
// named SHOT.BMP (or the first free SHOT~N.BMP) in the output directory.
// `--pnm FILE` selects the neutral PNM PixelSource for headless tests; normal
// capture uses the GDI screen PixelSource.
//
// The shared capture/write core is public in `shot.zig` so the resident hub can
// use the same shot writer without a second implementation.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const os = @import("std_os.zig");
const file_mod = @import("std_file.zig");
const shell = @import("std_shell.zig");
const time = @import("std_time.zig");
const parse = @import("std_parse.zig");
const common_ini = @import("../common/ini.zig");
const common_boot = @import("../common/app_boot.zig");
const common_cli = @import("../common/cli.zig");
const shot = @import("shot.zig");

const INI_NAME: []const u8 = "resident.ini";
const CRASH_DMP: []const u8 = "crash.dmp";
const CRASH_LOG: []const u8 = "crash.log";

const EXIT_OK: i32 = 0;
const EXIT_FAIL: i32 = 1;
const EXIT_ARGS: i32 = 2;

const PATH_BUF: usize = 512;
const ARENA_BUF: usize = 65536;
const CRASH_BUF: usize = 4096;
const MAX_FRAMES: usize = 32;

var g_arena_buf: [ARENA_BUF]u8 = undefined;
var g_crash_buf: [CRASH_BUF]u8 = undefined;
var g_crash_dmp: [PATH_BUF]u8 = undefined;
var g_crash_log: [PATH_BUF]u8 = undefined;
var g_crash_dmp_len: usize = undefined;
var g_crash_log_len: usize = undefined;

fn writeStr(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn usage() void {
    writeStr("usage: z98shot [--out DIR] [--delay MS] [--cursor] [--pnm FILE]\n");
}

fn defaultConfig() shot.ShotConfig {
    return shot.ShotConfig{
        .outdir = shot.DEFAULT_OUTDIR,
        .delay_ms = 0,
        .cursor = false,
        .pnm = null,
    };
}

fn copyLit(s: []const u8, out: []u8) usize {
    var n: usize = s.len;
    if (n > out.len) n = out.len;
    var i: usize = 0;
    while (i < n) : (i += 1) out[i] = s[i];
    return n;
}

fn setCrashPaths(base: []const u8) void {
    if (common_boot.joinPath(base, CRASH_DMP, g_crash_dmp[0..])) |p| {
        g_crash_dmp_len = p.len;
    } else {
        g_crash_dmp_len = copyLit(CRASH_DMP, g_crash_dmp[0..]);
    }
    if (common_boot.joinPath(base, CRASH_LOG, g_crash_log[0..])) |p| {
        g_crash_log_len = p.len;
    } else {
        g_crash_log_len = copyLit(CRASH_LOG, g_crash_log[0..]);
    }
}

fn crashHandler(ctx: *std.debug.TrapContext) void {
    std.debug.writeCoreDump(ctx, g_crash_dmp[0..g_crash_dmp_len]) catch {};
    var ar = std.arena.init(g_crash_buf[0..]);
    var b = std.buf.init(&ar);
    std.debug.backtraceLimited(ctx, &b, MAX_FRAMES) catch {};
    file_mod.writeAll(g_crash_log[0..g_crash_log_len], std.buf.slice(&b)) catch {};
}

fn parseShotKey(line: []const u8, cfg: *shot.ShotConfig) void {
    const kv = common_ini.splitKeyValue(line) orelse return;
    const key = kv.key;
    const value = kv.value;
    if (common_cli.eq(key, "outdir")) {
        if (value.len != 0) cfg.outdir = value;
        return;
    }
    if (common_cli.eq(key, "delay")) {
        if (parse.parseUint(value)) |v| {
            if (v <= shot.MAX_DELAY_MS) cfg.delay_ms = v;
        }
        return;
    }
    if (common_cli.eq(key, "cursor")) {
        if (std.str.eqIgnoreCase(value, "true") or common_cli.eq(value, "1")) {
            cfg.cursor = true;
        } else {
            cfg.cursor = false;
        }
        return;
    }
}

fn parseConfig(body: []const u8, cfg: *shot.ShotConfig) void {
    var in_shot = false;
    var pos: usize = 0;
    while (common_ini.nextLine(body, &pos)) |line| {
        if (line[0] == '[') {
            if (common_ini.sectionName(line)) |name| {
                in_shot = common_cli.eq(name, "shot");
            } else {
                in_shot = false;
            }
        } else if (in_shot) {
            parseShotKey(line, cfg);
        }
    }
}

fn loadConfig(arena: *arena_mod.Arena, path: []const u8, cfg: *shot.ShotConfig) void {
    const body = file_mod.readAll(arena, path) catch return;
    parseConfig(body, cfg);
}

fn delayValue(value: []const u8) ?u32 {
    const v = parse.parseUint(value) orelse return null;
    if (v > shot.MAX_DELAY_MS) return null;
    return v;
}

fn parseArgs(cfg: *shot.ShotConfig) void {
    var i: usize = 1;
    while (i < os.argc()) {
        const arg = os.argv(i);
        if (common_cli.eq(arg, "--cursor")) {
            cfg.cursor = true;
            i += 1;
        } else if (common_cli.eq(arg, "--out")) {
            if (i + 1 >= os.argc()) {
                usage();
                os.exit(EXIT_ARGS);
            }
            cfg.outdir = os.argv(i + 1);
            i += 2;
        } else if (common_cli.eq(arg, "--pnm")) {
            if (i + 1 >= os.argc()) {
                usage();
                os.exit(EXIT_ARGS);
            }
            cfg.pnm = os.argv(i + 1);
            i += 2;
        } else if (common_cli.eq(arg, "--delay")) {
            if (i + 1 >= os.argc()) {
                usage();
                os.exit(EXIT_ARGS);
            }
            const ms_opt = delayValue(os.argv(i + 1));
            if (ms_opt) |ms| {
                cfg.delay_ms = ms;
            } else {
                usage();
                os.exit(EXIT_ARGS);
            }
            i += 2;
        } else {
            usage();
            os.exit(EXIT_ARGS);
        }
    }
}



fn writableBase(arena: *arena_mod.Arena) ?[]const u8 {
    const base = shell.writableDir(arena) catch return null;
    return base;
}

fn tryWriteShot(arena: *arena_mod.Arena, outdir: []const u8, use_cursor: bool, out_path: []u8) ?usize {
    return shot.writeShot(arena, outdir, use_cursor, out_path) catch return null;
}

fn tryWriteShotPnm(arena: *arena_mod.Arena, pnm_path: []const u8, outdir: []const u8, out_path: []u8) ?usize {
    return shot.writeShotPnm(arena, pnm_path, outdir, out_path) catch return null;
}

fn runShot(arena: *arena_mod.Arena, base: []const u8) void {
    setCrashPaths(base);
    std.debug.setTrapHandler(crashHandler);

    var cfg = defaultConfig();
    var ini_buf: [PATH_BUF]u8 = undefined;
    if (common_boot.joinPath(base, INI_NAME, ini_buf[0..])) |ini_path| {
        loadConfig(arena, ini_path, &cfg);
    }

    parseArgs(&cfg);

    if (cfg.delay_ms > 0) time.sleepMs(cfg.delay_ms);

    var path_buf: [PATH_BUF]u8 = undefined;
    var result: ?usize = null;
    if (cfg.pnm) |pnm_path| {
        result = tryWriteShotPnm(arena, pnm_path, cfg.outdir, path_buf[0..]);
    } else {
        result = tryWriteShot(arena, cfg.outdir, cfg.cursor, path_buf[0..]);
    }
    if (result) |path_len| {
        writeStr("z98shot: screenshot taken and saved to ");
        writeStr(path_buf[0..path_len]);
        writeStr("\n");
        os.exit(EXIT_OK);
    } else {
        writeStr("z98shot: capture failed\n");
        os.exit(EXIT_FAIL);
    }
}


pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);

    var arena = std.arena.init(g_arena_buf[0..]);
    const base_opt = writableBase(&arena);
    if (base_opt) |base| {
        runShot(&arena, base);
    } else {
        writeStr("z98shot: writable directory failed\n");
        os.exit(EXIT_FAIL);
    }
}
