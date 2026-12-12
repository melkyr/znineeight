// std_shell.zig — Z98 std lib M2 shell helpers: executable directory,
// writable-directory policy, one-level directory creation, HKCU Run value,
// clipboard text, and shell-open. Path composition and policy live here; the
// Win32 calls live in the std-side PAL std_shell_pal.zig (spec §8.4).
//
// writableDir probes the exe dir with a create+delete file. When that fails it
// probes TEMP, and finally returns C:\WINDOWS\TEMP without creating a fallback
// subdirectory. ensureDir is one-level and ignores an already-existing target.

const os = @import("std_os.zig");
const file = @import("std_file.zig");
const arena_mod = @import("std_arena.zig");
const pal = @import("std_shell_pal.zig");

pub const ShellError = error{
    PathFailed,
    WriteFailed,
    RegistryFailed,
    ClipboardFailed,
    OpenFailed,
    OutOfMemory,
};

const PATH_BUF: usize = 4096;
const PROBE_NAME: []const u8 = "Z98WTEST.TMP";
const WINDOWS_TEMP: []const u8 = "C:\\WINDOWS\\TEMP";

fn isSep(c: u8) bool {
    return c == '\\' or c == '/';
}

fn copyToArena(arena: *arena_mod.Arena, s: []const u8) ShellError![]u8 {
    const raw: [*]u8 = arena_mod.alloc(arena, s.len) catch return error.OutOfMemory;
    var i: usize = 0;
    while (i < s.len) : (i += 1) raw[i] = s[i];
    return raw[0..s.len];
}

fn joinFile(dir: []const u8, name: []const u8, out: []u8) usize {
    var sep: usize = 1;
    if (dir.len > 0 and isSep(dir[dir.len - 1])) sep = 0;
    const need = dir.len + sep + name.len;
    if (need > out.len) return 0;

    var o: usize = 0;
    var i: usize = 0;
    while (i < dir.len) : (i += 1) {
        out[o] = dir[i];
        o += 1;
    }
    if (sep == 1) {
        out[o] = '\\';
        o += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        out[o] = name[i];
        o += 1;
    }
    return o;
}

fn probeDir(dir: []const u8) bool {
    var p: [PATH_BUF]u8 = undefined;
    const n = joinFile(dir, PROBE_NAME, p[0..]);
    if (n == 0) return false;
    file.writeAll(p[0..n], "") catch return false;
    file.remove(p[0..n]) catch return false;
    return true;
}

pub fn exeDir(arena: *arena_mod.Arena) ShellError![]u8 {
    const raw: [*]u8 = arena_mod.alloc(arena, PATH_BUF) catch return error.OutOfMemory;
    const buf = raw[0..PATH_BUF];
    const path_opt = os.modulePath(buf);
    if (path_opt) |path| {
        var last: usize = 0;
        var found = false;
        var i: usize = 0;
        while (i < path.len) : (i += 1) {
            if (isSep(path[i])) {
                last = i;
                found = true;
            }
        }
        if (found) {
            if (last == 0) return path[0..1];
            if (last == 2 and path.len > 2 and path[1] == ':') return path[0..3];
            return path[0..last];
        }
    }
    buf[0] = '.';
    return buf[0..1];
}

pub fn writableDir(arena: *arena_mod.Arena) ShellError![]u8 {
    const ed = try exeDir(arena);
    if (probeDir(ed)) return ed;

    const temp_opt = os.env("TEMP");
    if (temp_opt) |temp| {
        if (temp.len != 0) {
            const dir = try copyToArena(arena, temp);
            if (probeDir(dir)) return dir;
        }
    }

    return try copyToArena(arena, WINDOWS_TEMP);
}

pub fn ensureDir(path: []const u8) ShellError!void {
    if (path.len == 0) return error.PathFailed;
    if (path.len >= PATH_BUF) return error.PathFailed;
    if (file.exists(path)) return;
    if (pal.createDirectory(path)) return;
    if (file.exists(path)) return;
    return error.WriteFailed;
}

pub fn runKeySet(name: []const u8, cmd: []const u8) ShellError!void {
    if (!pal.runKeySet(name, cmd)) return error.RegistryFailed;
}

pub fn runKeyRemove(name: []const u8) ShellError!void {
    if (!pal.runKeyRemove(name)) return error.RegistryFailed;
}

pub fn clipboardSetText(s: []const u8) ShellError!void {
    if (!pal.clipboardSetText(s)) return error.ClipboardFailed;
}

pub fn clipboardGetText(arena: *arena_mod.Arena) ?[]u8 {
    return pal.clipboardGetText(arena);
}

pub fn shellOpen(path: []const u8) ShellError!void {
    if (!pal.shellOpen(path)) return error.OpenFailed;
}

// Apply a screen-sized BMP as the desktop wallpaper, centered and untiled, and
// persist the style so later wallpaper changes stay centered (spec §7.11).
pub fn setWallpaper(path: []const u8) ShellError!void {
    if (!pal.setWallpaper(path)) return error.RegistryFailed;
}
