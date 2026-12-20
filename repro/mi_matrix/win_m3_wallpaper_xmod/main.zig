// win_m3_wallpaper_xmod — Windows-only cross/Wine evidence for spec §7.11.
//
// Writes a tiny 2x2 24-bit BMP, calls std_shell.setWallpaper with its absolute
// path, then reopens HKCU\Control Panel\Desktop and asserts TileWallpaper and
// WallpaperStyle are the REG_SZ string "0". RegOpenKeyExA/RegQueryValueExA are
// declared locally here; this is test-only code, not a shared Win32 binding
// owner and not a Task 19 import-whitelist addition. This program is
// cross-built, not part of the native fixture gate and not an
// expected_dirs.txt entry.
const io = @import("std_io.zig");
const f = @import("std_file.zig");
const os = @import("std_os.zig");
const shell = @import("std_shell.zig");
const arena_mod = @import("std_arena.zig");

@cInclude("<std_os_prelude.h>");

// Fixture-local, test-only registry declarations for verification. The
// production setWallpaper path uses std_win32_shell's Reg* declarations;
// RegQueryValueExA has no shared owner and stays here.
pub extern "stdcall" fn RegOpenKeyExA(hKey: *void, lpSubKey: [*]const u8, ulOptions: u32, samDesired: u32, phkResult: *void) i32;
pub extern "stdcall" fn RegQueryValueExA(hKey: *void, lpValueName: [*]const u8, lpReserved: *u32, lpType: *u32, lpData: [*]u8, lpcbData: *u32) i32;

const HKEY_CURRENT_USER_ADDR: usize = 0x80000001;
const KEY_QUERY_VALUE: u32 = 0x0001;
const REG_SZ: u32 = 1;
const DESKTOP_KEY: []const u8 = "Control Panel\\Desktop";
const BMP_NAME: []const u8 = "p5m3_wall.bmp";

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn nullU32() *u32 {
    return @intToPtr(*u32, 0);
}

fn isNullPtr(p: *void) bool {
    return @ptrToInt(p) == 0;
}

fn hkeyCurrentUser() *void {
    return @ptrCast(*void, @intToPtr(*void, HKEY_CURRENT_USER_ADDR));
}

fn cstr(s: []const u8, out: []u8) bool {
    if (s.len >= out.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) out[i] = s[i];
    out[s.len] = 0;
    return true;
}

fn joinPath(dir: []const u8, name: []const u8, out: []u8) usize {
    var sep: usize = 1;
    if (dir.len > 0 and dir[dir.len - 1] == '\\') sep = 0;
    const need = dir.len + sep + name.len;
    if (need >= out.len) return 0;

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

fn putU16(out: []u8, off: usize, v: u16) void {
    out[off] = @intCast(u8, v & 255);
    out[off + 1] = @intCast(u8, (v >> 8) & 255);
}

fn putU32(out: []u8, off: usize, v: u32) void {
    out[off] = @intCast(u8, v & 255);
    out[off + 1] = @intCast(u8, (v >> 8) & 255);
    out[off + 2] = @intCast(u8, (v >> 16) & 255);
    out[off + 3] = @intCast(u8, (v >> 24) & 255);
}

// 2x2 24bpp bottom-up BMP, 4-byte row padding: 54-byte header + 16 pixel bytes.
fn writeTinyBmp(path: []const u8) void {
    var b: [70]u8 = undefined;
    var i: usize = 0;
    while (i < b.len) : (i += 1) b[i] = 0;

    b[0] = 'B';
    b[1] = 'M';
    putU32(b[0..], 2, 70);
    putU32(b[0..], 10, 54);
    putU32(b[0..], 14, 40);
    putU32(b[0..], 18, 2);
    putU32(b[0..], 22, 2);
    putU16(b[0..], 26, 1);
    putU16(b[0..], 28, 24);
    putU32(b[0..], 34, 16);

    f.writeAll(path, b[0..]) catch @panic("write bmp");
}

fn openDesktop() *void {
    var sub: [64]u8 = undefined;
    if (!cstr(DESKTOP_KEY, sub[0..])) return nullVoid();
    var hkey: *void = nullVoid();
    const rc = RegOpenKeyExA(hkeyCurrentUser(), @ptrCast([*]const u8, &sub[0]), 0, KEY_QUERY_VALUE, @ptrCast(*void, &hkey));
    if (rc != 0) return nullVoid();
    return hkey;
}

fn expectSzZero(hkey: *void, name: []const u8, label: []const u8) void {
    var nb: [64]u8 = undefined;
    if (!cstr(name, nb[0..])) @panic(label);

    var data: [8]u8 = undefined;
    var typ: u32 = 0;
    var len: u32 = @intCast(u32, data.len);
    const rc = RegQueryValueExA(hkey, @ptrCast([*]const u8, &nb[0]), nullU32(), &typ, @ptrCast([*]u8, &data[0]), &len);
    if (rc != 0) @panic(label);
    if (typ != REG_SZ) @panic(label);
    if (len < 2) @panic(label);
    if (data[0] != '0') @panic(label);
    if (data[1] != 0) @panic(label);
}

pub fn main() void {
    var storage: [16384]u8 = undefined;
    var arena = arena_mod.init(storage[0..]);

    const cwd = os.cwd(&arena) catch @panic("cwd");
    var path_buf: [260]u8 = undefined;
    const n = joinPath(cwd, BMP_NAME, path_buf[0..]);
    if (n == 0) @panic("join");
    const path = path_buf[0..n];
    writeTinyBmp(path);

    shell.setWallpaper(path) catch @panic("setWallpaper");

    const hkey = openDesktop();
    if (isNullPtr(hkey)) @panic("open desktop");
    expectSzZero(hkey, "TileWallpaper", "TileWallpaper=0");
    expectSzZero(hkey, "WallpaperStyle", "WallpaperStyle=0");

    io.write("wallpaper ok\n");
}
