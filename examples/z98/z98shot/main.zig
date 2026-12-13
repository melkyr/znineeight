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
// The capture/write entry point is public so the resident hub can use the same
// shot writer without a second implementation.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const os = @import("std_os.zig");
const file_mod = @import("std_file.zig");
const bmp = @import("std_bmp.zig");
const cap = @import("std_gdi_capture.zig");
const pixel_source = @import("../common/pixel_source.zig");
const pixel_win = @import("../common/pixel_source_win.zig");
const path83 = @import("std_path83.zig");
const shell = @import("std_shell.zig");
const time = @import("std_time.zig");
const parse = @import("std_parse.zig");

pub const SHOT_NAME: []const u8 = "SHOT.BMP";
pub const DEFAULT_OUTDIR: []const u8 = "C:\\OUTBOX";
pub const MAX_DELAY_MS: u32 = 30000;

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
const ROW_BUF: usize = 8192 * 3 + 3;

pub const ShotError = error{
    OutDirFailed,
    PathFailed,
    CaptureFailed,
    WriteFailed,
};

pub const ShotConfig = struct {
    outdir: []const u8,
    delay_ms: u32,
    cursor: bool,
    pnm: ?[]const u8,
};

var g_arena_buf: [ARENA_BUF]u8 = undefined;
var g_crash_buf: [CRASH_BUF]u8 = undefined;
var g_crash_dmp: [PATH_BUF]u8 = undefined;
var g_crash_log: [PATH_BUF]u8 = undefined;
var g_crash_dmp_len: usize = undefined;
var g_crash_log_len: usize = undefined;
var g_row_buf: [ROW_BUF]u8 = undefined;

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn writeStr(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn usage() void {
    writeStr("usage: z98shot [--out DIR] [--delay MS] [--cursor] [--pnm FILE]\n");
}

fn defaultConfig() ShotConfig {
    return ShotConfig{
        .outdir = DEFAULT_OUTDIR,
        .delay_ms = 0,
        .cursor = false,
        .pnm = null,
    };
}

fn join(dir: []const u8, name: []const u8, out: []u8) ?[]const u8 {
    var sep: u8 = '\\';
    if (!@isWindows()) sep = '/';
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

fn copyLit(s: []const u8, out: []u8) usize {
    var n: usize = s.len;
    if (n > out.len) n = out.len;
    var i: usize = 0;
    while (i < n) : (i += 1) out[i] = s[i];
    return n;
}

fn setCrashPaths(base: []const u8) void {
    if (join(base, CRASH_DMP, g_crash_dmp[0..])) |p| {
        g_crash_dmp_len = p.len;
    } else {
        g_crash_dmp_len = copyLit(CRASH_DMP, g_crash_dmp[0..]);
    }
    if (join(base, CRASH_LOG, g_crash_log[0..])) |p| {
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

fn parseShotKey(line: []const u8, cfg: *ShotConfig) void {
    const eq_at = std.str.findChar(line, '=') orelse return;
    const key = std.str.trim(line[0..eq_at]);
    const value = std.str.trim(line[eq_at + 1 ..]);
    if (eq(key, "outdir")) {
        if (value.len != 0) cfg.outdir = value;
        return;
    }
    if (eq(key, "delay")) {
        if (parse.parseUint(value)) |v| {
            if (v <= MAX_DELAY_MS) cfg.delay_ms = v;
        }
        return;
    }
    if (eq(key, "cursor")) {
        if (std.str.eqIgnoreCase(value, "true") or eq(value, "1")) {
            cfg.cursor = true;
        } else {
            cfg.cursor = false;
        }
        return;
    }
}

fn parseConfig(body: []const u8, cfg: *ShotConfig) void {
    var in_shot = false;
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
                    in_shot = eq(name, "shot");
                } else {
                    in_shot = false;
                }
            } else if (in_shot) {
                parseShotKey(line, cfg);
            }
        }
        if (end == body.len) break;
        start = end + 1;
    }
}

fn loadConfig(arena: *arena_mod.Arena, path: []const u8, cfg: *ShotConfig) void {
    const body = file_mod.readAll(arena, path) catch return;
    parseConfig(body, cfg);
}

fn delayValue(value: []const u8) ?u32 {
    const v = parse.parseUint(value) orelse return null;
    if (v > MAX_DELAY_MS) return null;
    return v;
}

fn parseArgs(cfg: *ShotConfig) void {
    var i: usize = 1;
    while (i < os.argc()) {
        const arg = os.argv(i);
        if (eq(arg, "--cursor")) {
            cfg.cursor = true;
            i += 1;
        } else if (eq(arg, "--out")) {
            if (i + 1 >= os.argc()) {
                usage();
                os.exit(EXIT_ARGS);
            }
            cfg.outdir = os.argv(i + 1);
            i += 2;
        } else if (eq(arg, "--pnm")) {
            if (i + 1 >= os.argc()) {
                usage();
                os.exit(EXIT_ARGS);
            }
            cfg.pnm = os.argv(i + 1);
            i += 2;
        } else if (eq(arg, "--delay")) {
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

fn writePixelSource(src: pixel_source.PixelSource, arena: *arena_mod.Arena, path: []const u8) ShotError!void {
    var f = file_mod.open(arena, path, file_mod.Mode.Write) catch return error.WriteFailed;
    var w: bmp.BmpWriter = undefined;
    w.file = &f;

    var ok = true;
    var width: i32 = 0;
    var height: i32 = 0;
    if (!src.size(src.ctx, &width, &height)) ok = false;
    if (ok and (width <= 0 or height <= 0)) ok = false;
    if (ok) {
        const row_rgb64: u64 = @intCast(u64, width) * 3;
        const stride64: u64 = ((row_rgb64 + 3) / 4) * 4;
        if (stride64 > @intCast(u64, ROW_BUF)) ok = false;
    }
    if (ok) {
        bmp.write24Header(&w, width, height) catch {
            ok = false;
        };
    }
    if (ok and @intCast(u64, w.row_stride) > @intCast(u64, ROW_BUF)) ok = false;

    if (ok) {
        const rgb_len: usize = @intCast(usize, width) * 3;
        const row_len: usize = @intCast(usize, w.row_stride);
        var y: i32 = height - 1;
        while (ok and y >= 0) : (y -= 1) {
            if (!src.row(src.ctx, y, g_row_buf[0..rgb_len])) {
                ok = false;
                break;
            }
            var i: usize = 0;
            while (i < rgb_len) : (i += 3) {
                const t = g_row_buf[i];
                g_row_buf[i] = g_row_buf[i + 2];
                g_row_buf[i + 2] = t;
            }
            i = rgb_len;
            while (i < row_len) : (i += 1) g_row_buf[i] = 0;
            bmp.writeRow(&w, g_row_buf[0..row_len]) catch {
                ok = false;
            };
        }
    }

    if (ok) {
        bmp.finish(&w) catch {
            ok = false;
        };
    }
    file_mod.close(&f);

    if (!ok) {
        file_mod.remove(path) catch {};
        return error.WriteFailed;
    }
}

fn reserveShotPath(outdir: []const u8, out_path: []u8) ShotError!usize {
    if (outdir.len == 0) return error.PathFailed;
    shell.ensureDir(outdir) catch return error.OutDirFailed;

    var i: usize = 0;
    while (i < out_path.len) : (i += 1) out_path[i] = 0;
    path83.reserveUnique(outdir, SHOT_NAME, out_path) catch return error.PathFailed;

    var path_len: usize = 0;
    while (path_len < out_path.len and out_path[path_len] != 0) : (path_len += 1) {}
    if (path_len == 0) return error.PathFailed;
    return path_len;
}

pub fn writeShot(arena: *arena_mod.Arena, outdir: []const u8, use_cursor: bool, out_path: []u8) ShotError!usize {
    const path_len = try reserveShotPath(outdir, out_path);

    var screen = pixel_win.openScreen(arena) catch return error.CaptureFailed;

    if (use_cursor) {
        cap.drawCursor(&screen.capture) catch |e| {
            if (e != error.CursorFailed) {
                pixel_win.close(&screen);
                return error.CaptureFailed;
            }
        };
    }

    const src = pixel_win.pixelSource(&screen);
    var wrote = true;
    writePixelSource(src, arena, out_path[0..path_len]) catch {
        wrote = false;
    };
    pixel_win.close(&screen);
    if (!wrote) return error.WriteFailed;
    return path_len;
}

pub fn writeShotPnm(arena: *arena_mod.Arena, pnm_path: []const u8, outdir: []const u8, out_path: []u8) ShotError!usize {
    const path_len = try reserveShotPath(outdir, out_path);

    var pnm = pixel_source.openPnm(arena, pnm_path) catch return error.CaptureFailed;
    const src = pixel_source.pixelSource(&pnm);
    var wrote = true;
    writePixelSource(src, arena, out_path[0..path_len]) catch {
        wrote = false;
    };
    pixel_source.close(&pnm);
    if (!wrote) return error.WriteFailed;
    return path_len;
}

fn writableBase(arena: *arena_mod.Arena) ?[]const u8 {
    const base = shell.writableDir(arena) catch return null;
    return base;
}

fn tryWriteShot(arena: *arena_mod.Arena, outdir: []const u8, use_cursor: bool, out_path: []u8) ?usize {
    return writeShot(arena, outdir, use_cursor, out_path) catch return null;
}

fn tryWriteShotPnm(arena: *arena_mod.Arena, pnm_path: []const u8, outdir: []const u8, out_path: []u8) ?usize {
    return writeShotPnm(arena, pnm_path, outdir, out_path) catch return null;
}

fn runShot(arena: *arena_mod.Arena, base: []const u8) void {
    setCrashPaths(base);
    std.debug.setTrapHandler(crashHandler);

    var cfg = defaultConfig();
    var ini_buf: [PATH_BUF]u8 = undefined;
    if (join(base, INI_NAME, ini_buf[0..])) |ini_path| {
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
