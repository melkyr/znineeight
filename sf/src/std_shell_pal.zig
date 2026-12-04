// std_shell_pal.zig — Z98 std_shell std-side PAL: Win32 registry, clipboard,
// shell-open, directory, and module-path bindings (the std_file_pal.zig /
// std_os_pal.zig pattern, R8). The compiler PAL (pal.zig / zig_pal.c) is not
// touched. Prototypes come from the authorized std_os_prelude.h (`_WIN32` ->
// windows.h), which std_shell's import closure also carries.

@cInclude("<std_os_prelude.h>");
@cInclude("<shellapi.h>");

// win32 (kernel32): full path of the running executable. hModule=0 names the
// current process. Returns the copied length excluding the NUL, or the required
// size when the buffer is too small.
pub extern "stdcall" fn GetModuleFileNameA(hModule: u32, lpFilename: [*]u8, nSize: u32) u32;

// win32 (kernel32): one-level directory create. Returns 0 when it already
// exists or fails; the caller distinguishes existence via std_file.exists.
pub extern "stdcall" fn CreateDirectoryA(lpPathName: [*]const u8, lpSecurityAttributes: *void) i32;

// win32 (advapi32): HKCU Run value create/write/open/delete. Each Reg* call
// returns the Win32 error code directly (0 is success).
pub extern "stdcall" fn RegCreateKeyExA(hKey: *void, lpSubKey: [*]const u8, Reserved: u32, lpClass: *void, dwOptions: u32, samDesired: u32, lpSecurityAttributes: *void, phkResult: *void, lpdwDisposition: *u32) i32;
pub extern "stdcall" fn RegSetValueExA(hKey: *void, lpValueName: [*]const u8, Reserved: u32, dwType: u32, lpData: [*]const u8, cbData: u32) i32;
pub extern "stdcall" fn RegOpenKeyExA(hKey: *void, lpSubKey: [*]const u8, ulOptions: u32, samDesired: u32, phkResult: *void) i32;
pub extern "stdcall" fn RegDeleteValueA(hKey: *void, lpValueName: [*]const u8) i32;
pub extern "stdcall" fn RegCloseKey(hKey: *void) i32;

// win32 (user32): CF_TEXT clipboard ownership. SetClipboardData takes ownership
// of hMem on success; GlobalFree releases it on failure.
pub extern "stdcall" fn OpenClipboard(hWndNewOwner: *void) i32;
pub extern "stdcall" fn EmptyClipboard() i32;
pub extern "stdcall" fn SetClipboardData(uFormat: u32, hMem: *void) *void;
pub extern "stdcall" fn GlobalAlloc(uFlags: u32, dwBytes: u32) *void;
pub extern "stdcall" fn GlobalLock(hMem: *void) *void;
pub extern "stdcall" fn GlobalUnlock(hMem: *void) i32;
pub extern "stdcall" fn GlobalFree(hMem: *void) *void;
pub extern "stdcall" fn CloseClipboard() i32;

// win32 (shell32): ShellExecuteA returns an HINSTANCE-shaped value; <= 32 is a
// failure sentinel per the Win32 contract.
pub extern "stdcall" fn ShellExecuteA(hwnd: *void, lpOperation: [*]const u8, lpFile: [*]const u8, lpParameters: [*]const u8, lpDirectory: [*]const u8, nShowCmd: i32) usize;

const PATH_BUF: usize = 4096;
const RUN_KEY: []const u8 = "Software\\Microsoft\\Windows\\CurrentVersion\\Run";
const HKEY_CURRENT_USER_ADDR: usize = 0x80000001;
const KEY_SET_VALUE: u32 = 0x0002;
const REG_SZ: u32 = 1;
const ERROR_FILE_NOT_FOUND: i32 = 2;
const GMEM_MOVEABLE: u32 = 0x0002;
const CF_TEXT: u32 = 1;
const SW_SHOWNORMAL: i32 = 1;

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
    const rc = RegCreateKeyExA(hkeyCurrentUser(), @ptrCast([*]const u8, &sub[0]), 0, nullVoid(), 0, KEY_SET_VALUE, nullVoid(), @ptrCast(*void, &hkey), &disp);
    if (rc != 0) return false;
    const rc2 = RegSetValueExA(hkey, @ptrCast([*]const u8, &nb[0]), 0, REG_SZ, @ptrCast([*]const u8, &cb[0]), @intCast(u32, cmd.len + 1));
    _ = RegCloseKey(hkey);
    return rc2 == 0;
}

pub fn runKeyRemove(name: []const u8) bool {
    var sub: [PATH_BUF]u8 = undefined;
    var nb: [PATH_BUF]u8 = undefined;
    if (!cstr(RUN_KEY, sub[0..])) return false;
    if (!cstr(name, nb[0..])) return false;

    var hkey: *void = nullVoid();
    const rc = RegOpenKeyExA(hkeyCurrentUser(), @ptrCast([*]const u8, &sub[0]), 0, KEY_SET_VALUE, @ptrCast(*void, &hkey));
    if (rc != 0) {
        if (rc == ERROR_FILE_NOT_FOUND) return true;
        return false;
    }
    const rc2 = RegDeleteValueA(hkey, @ptrCast([*]const u8, &nb[0]));
    _ = RegCloseKey(hkey);
    if (rc2 == 0) return true;
    if (rc2 == ERROR_FILE_NOT_FOUND) return true;
    return false;
}

pub fn clipboardSetText(s: []const u8) bool {
    if (OpenClipboard(nullVoid()) == 0) return false;
    _ = EmptyClipboard();

    const n: u32 = @intCast(u32, s.len + 1);
    const mem = GlobalAlloc(GMEM_MOVEABLE, n);
    if (isNull(mem)) {
        _ = CloseClipboard();
        return false;
    }
    const dst = GlobalLock(mem);
    if (isNull(dst)) {
        _ = GlobalFree(mem);
        _ = CloseClipboard();
        return false;
    }
    const dp: [*]u8 = @ptrCast([*]u8, dst);
    var i: usize = 0;
    while (i < s.len) : (i += 1) dp[i] = s[i];
    dp[s.len] = 0;
    _ = GlobalUnlock(mem);

    const owned = SetClipboardData(CF_TEXT, mem);
    if (isNull(owned)) {
        _ = GlobalFree(mem);
        _ = CloseClipboard();
        return false;
    }
    _ = CloseClipboard();
    return true;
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
    const rc = ShellExecuteA(nullVoid(), @ptrCast([*]const u8, &op[0]), @ptrCast([*]const u8, &pb[0]), nullBytes(), nullBytes(), SW_SHOWNORMAL);
    return rc > 32;
}
