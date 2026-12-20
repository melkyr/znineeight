// app_boot.zig — shared boot/path/crash helpers for the Z98 applications.
//
// Only behavior-identical helpers live here: clamped byte copy, platform
// path join and directory split, executable-directory discovery, crash-path
// naming, and the redacted crash handler. Windows-only backslash joins, the
// writable-dir/base policy, and each app's crash-path policy stay local.
//
// joinPath adds the platform separator only when `dir` is non-empty and does
// not already end in '/' or '\\'. setCrashPaths assigns a length only when the
// join succeeds, so a failed join leaves the prior length. moduleBase returns
// "." only when std_os.modulePath is null, never for an empty dirOf.
//
// Z98 subset only; direct std imports.

const std_debug = @import("std_debug.zig");
const std_buf = @import("std_buf.zig");
const std_arena = @import("std_arena.zig");
const std_file = @import("std_file.zig");
const std_os = @import("std_os.zig");
const cred = @import("cred.zig");

pub const CRASH_BUF: usize = 4096;
pub const MAX_FRAMES: usize = 32;

pub fn copyTo(dst: []u8, src: []const u8) usize {
    var n: usize = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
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
        out[at] = '/';
        if (@isWindows()) out[at] = '\\';
        at += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        out[at] = name[i];
        at += 1;
    }
    return out[0..need];
}

pub fn dirOf(path: []const u8) []const u8 {
    var end: usize = path.len;
    while (end > 0) {
        end -= 1;
        if (path[end] == '/' or path[end] == '\\') return path[0..end];
    }
    return path[0..0];
}

pub fn moduleBase(out: []u8, scratch: []u8) []const u8 {
    const mp = std_os.modulePath(scratch) orelse {
        out[0] = '.';
        return out[0..1];
    };
    const n = copyTo(out, dirOf(mp));
    return out[0..n];
}

pub fn setCrashPaths(base: []const u8, dmp_buf: []u8, dmp_len: *usize, log_buf: []u8, log_len: *usize) void {
    if (joinPath(base, "crash.dmp", dmp_buf)) |p| dmp_len.* = p.len;
    if (joinPath(base, "crash.log", log_buf)) |p| log_len.* = p.len;
}

pub fn crashHandler(ctx: *std_debug.TrapContext, crash_buf: []u8, dmp_path: []const u8, log_path: []const u8) void {
    if (!cred.hasSecrets()) {
        std_debug.writeCoreDump(ctx, dmp_path) catch {};
    }
    var ar = std_arena.init(crash_buf);
    var b = std_buf.init(&ar);
    std_debug.backtraceLimited(ctx, &b, MAX_FRAMES) catch {};
    var text = std_buf.slice(&b);
    cred.redactCrashState(text);
    std_file.writeAll(log_path, text) catch {};
}
