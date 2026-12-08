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
const net = @import("std_net.zig");
const arena_mod = @import("std_arena.zig");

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
    if (@isWindows()) {
        const pal = @import("std_shell_pal.zig");
        if (pal.createDirectory(path)) return;
    } else {
        return error.WriteFailed;
    }
    if (file.exists(path)) return;
    return error.WriteFailed;
}

pub fn runKeySet(name: []const u8, cmd: []const u8) ShellError!void {
    if (@isWindows()) {
        const pal = @import("std_shell_pal.zig");
        if (!pal.runKeySet(name, cmd)) return error.RegistryFailed;
        return;
    } else {
        return error.RegistryFailed;
    }
}

pub fn runKeyRemove(name: []const u8) ShellError!void {
    if (@isWindows()) {
        const pal = @import("std_shell_pal.zig");
        if (!pal.runKeyRemove(name)) return error.RegistryFailed;
        return;
    } else {
        return error.RegistryFailed;
    }
}

pub fn clipboardSetText(s: []const u8) ShellError!void {
    if (@isWindows()) {
        const pal = @import("std_shell_pal.zig");
        if (!pal.clipboardSetText(s)) return error.ClipboardFailed;
        return;
    } else {
        return error.ClipboardFailed;
    }
}

pub fn shellOpen(path: []const u8) ShellError!void {
    if (@isWindows()) {
        const pal = @import("std_shell_pal.zig");
        if (!pal.shellOpen(path)) return error.OpenFailed;
        return;
    } else {
        return error.OpenFailed;
    }
}

// Apply a screen-sized BMP as the desktop wallpaper, centered and untiled, and
// persist the style so later wallpaper changes stay centered (spec §7.11).
pub fn setWallpaper(path: []const u8) ShellError!void {
    if (@isWindows()) {
        const pal = @import("std_shell_pal.zig");
        if (!pal.setWallpaper(path)) return error.RegistryFailed;
        return;
    } else {
        return error.RegistryFailed;
    }
}

// --- LAN address selection (P5-M4A Task 5) ----------------------------------
//
// Enumerate local IPv4 adapters through std_net.localAddresses (Winsock 1.1
// gethostname/gethostbyname on win32; no WSAIoctl/WS2_32/IPHLPAPI) and select a
// private RFC1918 address: 10/8, 172.16/12, 192.168/16. Loopback (127/8),
// link-local (169.254/16), and 0.0.0.0 are never returned. When several
// candidates exist, callers read lanCandidates to show a picker; an explicit
// override (INI lan_ip=) wins whenever it is a usable private address, otherwise
// selection falls back to the first enumerated candidate.

fn addrIsLoopback(a: net.IpAddr) bool {
    return a.a == @intCast(u8, 127);
}

fn addrIsLinkLocal(a: net.IpAddr) bool {
    return a.a == @intCast(u8, 169) and a.b == @intCast(u8, 254);
}

fn addrIsZero(a: net.IpAddr) bool {
    return a.a == @intCast(u8, 0) and a.b == @intCast(u8, 0) and a.c == @intCast(u8, 0) and a.d == @intCast(u8, 0);
}

fn addrIsPrivate(a: net.IpAddr) bool {
    if (a.a == @intCast(u8, 10)) return true;
    if (a.a == @intCast(u8, 172) and a.b >= @intCast(u8, 16) and a.b <= @intCast(u8, 31)) return true;
    if (a.a == @intCast(u8, 192) and a.b == @intCast(u8, 168)) return true;
    return false;
}

fn addrIsUsable(a: net.IpAddr) bool {
    if (addrIsLoopback(a) or addrIsLinkLocal(a) or addrIsZero(a)) return false;
    return addrIsPrivate(a);
}

fn sameAddr(a: net.IpAddr, b: net.IpAddr) bool {
    return a.a == b.a and a.b == b.b and a.c == b.c and a.d == b.d;
}

fn parseOctet(s: []const u8, pos: *usize, ok: *bool) u8 {
    var v: u32 = @intCast(u32, 0);
    var n: usize = 0;
    while (pos.* < s.len and s[pos.*] >= '0' and s[pos.*] <= '9') {
        v = v * @intCast(u32, 10) + @intCast(u32, s[pos.*] - '0');
        pos.* += 1;
        n += 1;
        if (n > 3) {
            ok.* = false;
            return 0;
        }
    }
    if (n == 0 or v > @intCast(u32, 255)) {
        ok.* = false;
        return 0;
    }
    return @intCast(u8, v);
}

fn parseIpv4(s: []const u8) ?net.IpAddr {
    var pos: usize = 0;
    var ok = true;
    const a = parseOctet(s, &pos, &ok);
    if (!ok or pos >= s.len or s[pos] != '.') return null;
    pos += 1;
    const b = parseOctet(s, &pos, &ok);
    if (!ok or pos >= s.len or s[pos] != '.') return null;
    pos += 1;
    const c = parseOctet(s, &pos, &ok);
    if (!ok or pos >= s.len or s[pos] != '.') return null;
    pos += 1;
    const d = parseOctet(s, &pos, &ok);
    if (!ok or pos != s.len) return null;
    return net.IpAddr{ .a = a, .b = b, .c = c, .d = d };
}

// Filter localAddresses down to the picker's RFC1918 candidates, dropping
// duplicates. Returns the count written (at most 8).
pub fn lanCandidates(out: *[8]net.IpAddr) usize {
    var all: [8]net.IpAddr = undefined;
    const n = net.localAddresses(&all);
    var count: usize = 0;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        if (!addrIsUsable(all[i])) continue;
        var dup = false;
        var j: usize = 0;
        while (j < count) : (j += 1) {
            if (sameAddr(out[j], all[i])) dup = true;
        }
        if (!dup and count < out.len) {
            out[count] = all[i];
            count += 1;
        }
    }
    return count;
}

// Select a LAN address: a usable explicit override wins, otherwise the first
// usable private address in the supplied list. Returns null only when neither
// exists; the text is written into `out`.
pub fn selectLanAddress(addrs: []const net.IpAddr, override_ip: []const u8, out: []u8) ?[]const u8 {
    if (out.len == 0) return null;
    if (override_ip.len != 0) {
        if (parseIpv4(override_ip)) |ip| {
            if (addrIsUsable(ip)) return net.formatIp(out, ip);
        }
    }
    var i: usize = 0;
    while (i < addrs.len) : (i += 1) {
        if (addrIsUsable(addrs[i])) return net.formatIp(out, addrs[i]);
    }
    return null;
}

// Enumerate and select in one call: the app-facing entry point.
pub fn lanAddress(out: []u8, override_ip: []const u8) ?[]const u8 {
    var cands: [8]net.IpAddr = undefined;
    const n = lanCandidates(&cands);
    return selectLanAddress(cands[0..n], override_ip, out);
}
