// std_shell_pal.zig — Z98 std_shell std-side PAL: Win32 registry, clipboard,
// shell-open, directory, and module-path bindings (the std_file_pal.zig /
// std_os_pal.zig pattern, R8). The compiler PAL (pal.zig / zig_pal.c) is not
// touched. Prototypes come from the authorized std_os_prelude.h (`_WIN32` ->
// windows.h), which std_shell's import closure also carries.

@cInclude("<std_os_prelude.h>");
@cInclude("<shellapi.h>");

const win32_shell = @import("std_win32_shell.zig");
const arena_mod = @import("std_arena.zig");

// win32 (kernel32): full path of the running executable. hModule=0 names the
// current process. Returns the copied length excluding the NUL, or the required
// size when the buffer is too small.
pub extern "stdcall" fn GetModuleFileNameA(hModule: u32, lpFilename: [*]u8, nSize: u32) u32;

// win32 (kernel32): one-level directory create. Returns 0 when it already
// exists or fails; the caller distinguishes existence via std_file.exists.
pub extern "stdcall" fn CreateDirectoryA(lpPathName: [*]const u8, lpSecurityAttributes: *void) i32;

// win32 (user32): desktop wallpaper apply. Unique local declaration for §7.11;
// no new shared binding owner. The C prototype comes from <windows.h> via
// std_os_prelude.h.
pub extern "stdcall" fn SystemParametersInfoA(uiAction: u32, uiParam: u32, pvParam: *void, fWinIni: u32) i32;

// Reg*, ShellExecuteA, and the clipboard family come from the shared
// std_win32_shell owner. <shellapi.h> stays here only for the real
// ShellExecuteA prototype.

const PATH_BUF: usize = 4096;
const RUN_KEY: []const u8 = "Software\\Microsoft\\Windows\\CurrentVersion\\Run";
const DESKTOP_KEY: []const u8 = "Control Panel\\Desktop";
const HKEY_CURRENT_USER_ADDR: usize = 0x80000001;
const KEY_SET_VALUE: u32 = 0x0002;
const REG_SZ: u32 = 1;
const ERROR_FILE_NOT_FOUND: i32 = 2;
const GMEM_MOVEABLE: u32 = 0x0002;
const CF_TEXT: u32 = 1;
const MAX_CLIP: usize = 32768;
const CLIP_OPEN_ATTEMPTS: u32 = 8;
const SW_SHOWNORMAL: i32 = 1;
const SPI_SETDESKWALLPAPER: u32 = 0x0014;
const SPIF_UPDATEINIFILE: u32 = 0x0001;
const SPIF_SENDWININICHANGE: u32 = 0x0002;

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn nullBytes() [*]const u8 {
    return @intToPtr([*]const u8, @intCast(usize, 0));
}

fn hkeyCurrentUser() *void {
    return @ptrCast(*void, @intToPtr(*void, HKEY_CURRENT_USER_ADDR));
}

fn isNull(p: *void) bool {
    return @ptrToInt(p) == 0;
}

fn cstr(s: []const u8, out: []u8) bool {
    if (s.len >= out.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) out[i] = s[i];
    out[s.len] = 0;
    return true;
}

pub fn modulePath(out: []u8) ?[]u8 {
    if (out.len == 0) return null;
    const n = GetModuleFileNameA(0, out.ptr, @intCast(u32, out.len));
    if (n == 0) return null;
    if (@intCast(usize, n) >= out.len) return null;
    return out[0..@intCast(usize, n)];
}

pub fn createDirectory(path: []const u8) bool {
    var b: [PATH_BUF]u8 = undefined;
    if (!cstr(path, b[0..])) return false;
    return CreateDirectoryA(@ptrCast([*]const u8, &b[0]), nullVoid()) != 0;
}

pub fn runKeySet(name: []const u8, cmd: []const u8) bool {
    var sub: [PATH_BUF]u8 = undefined;
    var nb: [PATH_BUF]u8 = undefined;
    var cb: [PATH_BUF]u8 = undefined;
    if (!cstr(RUN_KEY, sub[0..])) return false;
    if (!cstr(name, nb[0..])) return false;
    if (!cstr(cmd, cb[0..])) return false;

    var hkey: *void = nullVoid();
    var disp: u32 = 0;
    const rc = win32_shell.RegCreateKeyExA(hkeyCurrentUser(), @ptrCast([*]const u8, &sub[0]), 0, nullVoid(), 0, KEY_SET_VALUE, nullVoid(), @ptrCast(*void, &hkey), &disp);
    if (rc != 0) return false;
    const rc2 = win32_shell.RegSetValueExA(hkey, @ptrCast([*]const u8, &nb[0]), 0, REG_SZ, @ptrCast([*]const u8, &cb[0]), @intCast(u32, cmd.len + 1));
    _ = win32_shell.RegCloseKey(hkey);
    return rc2 == 0;
}

pub fn runKeyRemove(name: []const u8) bool {
    var sub: [PATH_BUF]u8 = undefined;
    var nb: [PATH_BUF]u8 = undefined;
    if (!cstr(RUN_KEY, sub[0..])) return false;
    if (!cstr(name, nb[0..])) return false;

    var hkey: *void = nullVoid();
    const rc = win32_shell.RegOpenKeyExA(hkeyCurrentUser(), @ptrCast([*]const u8, &sub[0]), 0, KEY_SET_VALUE, @ptrCast(*void, &hkey));
    if (rc != 0) {
        if (rc == ERROR_FILE_NOT_FOUND) return true;
        return false;
    }
    const rc2 = win32_shell.RegDeleteValueA(hkey, @ptrCast([*]const u8, &nb[0]));
    _ = win32_shell.RegCloseKey(hkey);
    if (rc2 == 0) return true;
    if (rc2 == ERROR_FILE_NOT_FOUND) return true;
    return false;
}

fn setRegSzZero(hkey: *void, name: []const u8) i32 {
    var nb: [64]u8 = undefined;
    if (!cstr(name, nb[0..])) return 1;
    var zero: [2]u8 = undefined;
    zero[0] = '0';
    zero[1] = 0;
    return win32_shell.RegSetValueExA(hkey, @ptrCast([*]const u8, &nb[0]), 0, REG_SZ, @ptrCast([*]const u8, &zero[0]), 2);
}

// Write the centered/untiled desktop style first, then apply the image, so a
// screen-sized BMP shows at native size (spec §7.11).
pub fn setWallpaper(path: []const u8) bool {
    var pb: [PATH_BUF]u8 = undefined;
    var sub: [PATH_BUF]u8 = undefined;
    if (!cstr(path, pb[0..])) return false;
    if (!cstr(DESKTOP_KEY, sub[0..])) return false;

    var hkey: *void = nullVoid();
    var disp: u32 = 0;
    const rc = win32_shell.RegCreateKeyExA(hkeyCurrentUser(), @ptrCast([*]const u8, &sub[0]), 0, nullVoid(), 0, KEY_SET_VALUE, nullVoid(), @ptrCast(*void, &hkey), &disp);
    if (rc != 0) return false;

    const tile_rc = setRegSzZero(hkey, "TileWallpaper");
    const style_rc = setRegSzZero(hkey, "WallpaperStyle");
    _ = win32_shell.RegCloseKey(hkey);
    if (tile_rc != 0 or style_rc != 0) return false;

    const spi = SystemParametersInfoA(SPI_SETDESKWALLPAPER, 0, @ptrCast(*void, &pb[0]), SPIF_UPDATEINIFILE | SPIF_SENDWININICHANGE);
    return spi != 0;
}

pub fn clipboardSetText(s: []const u8) bool {
    if (win32_shell.OpenClipboard(nullVoid()) == 0) return false;
    _ = win32_shell.EmptyClipboard();

    const n: u32 = @intCast(u32, s.len + 1);
    const mem = win32_shell.GlobalAlloc(GMEM_MOVEABLE, n);
    if (isNull(mem)) {
        _ = win32_shell.CloseClipboard();
        return false;
    }
    const dst = win32_shell.GlobalLock(mem);
    if (isNull(dst)) {
        _ = win32_shell.GlobalFree(mem);
        _ = win32_shell.CloseClipboard();
        return false;
    }
    const dp: [*]u8 = @ptrCast([*]u8, dst);
    var i: usize = 0;
    while (i < s.len) : (i += 1) dp[i] = s[i];
    dp[s.len] = 0;
    _ = win32_shell.GlobalUnlock(mem);

    const owned = win32_shell.SetClipboardData(CF_TEXT, mem);
    if (isNull(owned)) {
        _ = win32_shell.GlobalFree(mem);
        _ = win32_shell.CloseClipboard();
        return false;
    }
    _ = win32_shell.CloseClipboard();
    return true;
}

// Read CF_TEXT from the OS clipboard into the arena. OpenClipboard is retried a
// bounded number of times because another task may briefly own the clipboard;
// a still-busy clipboard returns null instead of hanging. The resident window
// is not required: null ownership is enough for the reader.
pub fn clipboardGetText(arena: *arena_mod.Arena) ?[]u8 {
    var attempt: u32 = 0;
    var opened = false;
    while (attempt < CLIP_OPEN_ATTEMPTS) : (attempt += 1) {
        if (win32_shell.OpenClipboard(nullVoid()) != 0) {
            opened = true;
            break;
        }
    }
    if (!opened) return null;

    const mem = win32_shell.GetClipboardData(CF_TEXT);
    if (isNull(mem)) {
        _ = win32_shell.CloseClipboard();
        return null;
    }

    const cap: usize = @intCast(usize, win32_shell.GlobalSize(mem));
    const locked = win32_shell.GlobalLock(mem);
    if (isNull(locked)) {
        _ = win32_shell.CloseClipboard();
        return null;
    }

    const src: [*]const u8 = @ptrCast([*]const u8, locked);
    var len: usize = 0;
    while (len < cap and len < MAX_CLIP and src[len] != 0) : (len += 1) {}

    const raw: [*]u8 = arena_mod.alloc(arena, len) catch {
        _ = win32_shell.GlobalUnlock(mem);
        _ = win32_shell.CloseClipboard();
        return null;
    };
    var i: usize = 0;
    while (i < len) : (i += 1) raw[i] = src[i];
    _ = win32_shell.GlobalUnlock(mem);
    _ = win32_shell.CloseClipboard();
    return raw[0..len];
}

pub fn shellOpen(path: []const u8) bool {
    var pb: [PATH_BUF]u8 = undefined;
    if (!cstr(path, pb[0..])) return false;
    var op: [5]u8 = undefined;
    op[0] = 'o';
    op[1] = 'p';
    op[2] = 'e';
    op[3] = 'n';
    op[4] = 0;
    const rc = win32_shell.ShellExecuteA(nullVoid(), @ptrCast([*]const u8, &op[0]), @ptrCast([*]const u8, &pb[0]), nullBytes(), nullBytes(), SW_SHOWNORMAL);
    return @ptrToInt(rc) > 32;
}
