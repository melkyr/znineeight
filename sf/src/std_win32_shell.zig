// std_win32_shell.zig — shared target-neutral declaration owner for the Win32
// shell/tray/clipboard family (P5-M2 Task 11c; design §5.1). Declaration-only:
// consumers import this module and call the shared externs. No wrapper bodies,
// no re-export, no seed-visible module.
//
// The injection owns the declaration order. On _WIN32 it includes the
// authoritative <shellapi.h> before any declaration and omits the hand
// prototype; otherwise (POSIX) it keeps the fallback type-compatible prototype
// so the i386 stdcall convention survives without the Windows header. The
// leading target-neutral prelude provides the Win32 base prototypes on Windows
// and expands to nothing extra on POSIX.

@cInclude("<std_os_prelude.h>\n#ifdef _WIN32\n#include <shellapi.h>\n#else\nstruct _NOTIFYICONDATAA;\nint Z98_STDCALL Shell_NotifyIconA(unsigned long, struct _NOTIFYICONDATAA*);\n#endif");

// win32 (shell32): tray icon add/modify/delete. On Windows the C prototype is
// <shellapi.h> (included by the injection above); the fallback hand prototype
// is non-Windows only.
pub extern "stdcall" fn Shell_NotifyIconA(dwMessage: u32, lpData: *void) i32;

// win32 (shell32): HINSTANCE-shaped pointer; <= 32 is the failure sentinel.
// The real shellapi.h prototype lives in std_shell_pal.zig.
pub extern "stdcall" fn ShellExecuteA(hwnd: *void, lpOperation: [*]const u8, lpFile: [*]const u8, lpParameters: [*]const u8, lpDirectory: [*]const u8, nShowCmd: i32) *void;

// win32 (advapi32): HKCU Run value create/write/open/delete. Each Reg* call
// returns the Win32 error code directly (0 is success).
pub extern "stdcall" fn RegCreateKeyExA(hKey: *void, lpSubKey: [*]const u8, Reserved: u32, lpClass: *void, dwOptions: u32, samDesired: u32, lpSecurityAttributes: *void, phkResult: *void, lpdwDisposition: *u32) i32;
pub extern "stdcall" fn RegSetValueExA(hKey: *void, lpValueName: [*]const u8, Reserved: u32, dwType: u32, lpData: [*]const u8, cbData: u32) i32;
pub extern "stdcall" fn RegOpenKeyExA(hKey: *void, lpSubKey: [*]const u8, ulOptions: u32, samDesired: u32, phkResult: *void) i32;
pub extern "stdcall" fn RegDeleteValueA(hKey: *void, lpValueName: [*]const u8) i32;
pub extern "stdcall" fn RegCloseKey(hKey: *void) i32;

// win32 (user32): tray/menu/timer surfaces shared by the resident PAL.
pub extern "stdcall" fn LoadIconA(hInstance: *void, lpIconName: *void) *void;
pub extern "stdcall" fn FindWindowA(lpClassName: [*]const u8, lpWindowName: [*]const u8) *void;
pub extern "stdcall" fn GetCursorPos(lpPoint: *void) i32;
pub extern "stdcall" fn CreatePopupMenu() *void;
pub extern "stdcall" fn AppendMenuA(hMenu: *void, uFlags: u32, uIDNewItem: u32, lpNewItem: [*]const u8) i32;
pub extern "stdcall" fn TrackPopupMenu(hMenu: *void, uFlags: u32, x: i32, y: i32, nReserved: i32, hWnd: *void, prcRect: *void) i32;
pub extern "stdcall" fn DestroyMenu(hMenu: *void) i32;
pub extern "stdcall" fn SetTimer(hWnd: *void, nIDEvent: u32, uElapse: u32, lpTimerFunc: *void) u32;

// win32 (user32): CF_TEXT clipboard ownership. SetClipboardData takes ownership
// of hMem on success; GlobalFree releases it on failure.
pub extern "stdcall" fn OpenClipboard(hwnd: *void) i32;
pub extern "stdcall" fn EmptyClipboard() i32;
pub extern "stdcall" fn SetClipboardData(fmt: u32, data: *void) *void;
pub extern "stdcall" fn GetClipboardData(fmt: u32) *void;
pub extern "stdcall" fn CloseClipboard() i32;
pub extern "stdcall" fn GlobalAlloc(flags: u32, bytes: u32) *void;
pub extern "stdcall" fn GlobalLock(mem: *void) *void;
pub extern "stdcall" fn GlobalUnlock(mem: *void) i32;
pub extern "stdcall" fn GlobalFree(mem: *void) *void;
pub extern "stdcall" fn GlobalSize(mem: *void) u32;
