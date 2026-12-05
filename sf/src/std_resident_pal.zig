// std_resident_pal.zig — Z98 std_resident std-side PAL: hidden overlapped
// window, Win98 NOTIFYICONDATAA tray icon, popup menu, timers, single-instance
// mutex, and the real extern "stdcall" WndProc (spec §8.5). The compiler PAL
// (pal.zig / zig_pal.c) is not touched. The target-neutral std_os_prelude.h
// supplies the Win32 prototypes; Shell_NotifyIconA is loaded from shell32.dll
// by name so this PAL never needs <shellapi.h>.
//
// Every body that touches Win32 is @isWindows()-guarded. On Linux the false
// branch returns without referencing any Win32 symbol, so the pure native
// dispatch fixture links with no RegisterClassA / Shell_NotifyIconA /
// LoadIconA undefined symbols. The window is a hidden (never shown) overlapped
// window; HWND_MESSAGE is not used. The tray uses the Win98 V1
// NOTIFYICONDATAA layout (cbSize = 88 through szTip[64]) and the standard
// right-click SetForegroundWindow / TrackPopupMenu / PostMessage(WM_NULL)
// workaround.

@cInclude("<std_os_prelude.h>");

// window messages and constants (winuser.h / shellapi.h numeric values).
const WM_NULL: u32 = 0x0000;
const WM_DESTROY: u32 = 0x0002;
const WM_QUERYENDSESSION: u32 = 0x0011;
const WM_ENDSESSION: u32 = 0x0016;
const WM_CONTEXTMENU: u32 = 0x007B;
const WM_RBUTTONUP: u32 = 0x0205;
const WM_USER: u32 = 0x0400;
const WM_SHOW: u32 = 0x8001;
const WM_TRAY: u32 = WM_USER + 2;
const WS_OVERLAPPED: u32 = 0x00000000;
const IDI_APPLICATION: usize = 32512;
const NIM_ADD: u32 = 0;
const NIM_MODIFY: u32 = 1;
const NIM_DELETE: u32 = 2;
const NIF_MESSAGE: u32 = 0x00000001;
const NIF_ICON: u32 = 0x00000002;
const NIF_TIP: u32 = 0x00000004;
const MF_STRING: u32 = 0x00000000;
const TPM_RIGHTBUTTON: u32 = 0x0002;
const ERROR_ALREADY_EXISTS: u32 = 183;

pub const OPEN_OK: u8 = 0;
pub const OPEN_BUSY: u8 = 1;
pub const OPEN_CLASS_FAILED: u8 = 2;
pub const OPEN_WINDOW_FAILED: u8 = 3;
pub const OPEN_TRAY_FAILED: u8 = 4;

const WndProc = extern "stdcall" fn(hwnd: *void, msg: u32, wparam: u32, lparam: i32) i32;

const WndClassA = struct {
    style: u32,
    lpfnWndProc: WndProc,
    cbClsExtra: i32,
    cbWndExtra: i32,
    hInstance: *void,
    hIcon: *void,
    hCursor: *void,
    hbrBackground: *void,
    lpszMenuName: *void,
    lpszClassName: *void,
};

const Point = struct { x: i32, y: i32 };

const Msg = struct {
    hwnd: *void,
    message: u32,
    wParam: u32,
    lParam: u32,
    time: u32,
    pt: Point,
};

// Win98 NOTIFYICONDATAA V1: 88 bytes through szTip[64]. cbSize must be 88.
const NotifyIconDataA = struct {
    cbSize: u32,
    hWnd: *void,
    uID: u32,
    uFlags: u32,
    uCallbackMessage: u32,
    hIcon: *void,
    szTip: [64]u8,
};

pub const State = struct {
    hwnd: *void,
    hinst: *void,
    mutex: *void,
    menu: *void,
    icon: *void,
    class_name: [160]u8,
    title: [128]u8,
    nid: NotifyIconDataA,
    tray: bool,
    opened: bool,
};

var st: State = undefined;
var dispatch_fn: fn (*void, u32, u32, i32) void = undefined;
var dispatch_owner: *void = undefined;

// win32 (kernel32)
pub extern "stdcall" fn CreateMutexA(lpMutexAttributes: *void, bInitialOwner: i32, lpName: [*]const u8) *void;
pub extern "stdcall" fn GetLastError() u32;
pub extern "stdcall" fn CloseHandle(hObject: *void) i32;
pub extern "stdcall" fn GetModuleHandleA(lpModuleName: *void) *void;
pub extern "stdcall" fn LoadLibraryA(lpFileName: [*]const u8) *void;
pub extern "stdcall" fn GetProcAddress(hModule: *void, lpProcName: [*]const u8) *void;

// win32 (user32): window class + hidden overlapped window + message pump.
pub extern "stdcall" fn RegisterClassA(lpWndClass: *void) u16;
pub extern "stdcall" fn CreateWindowExA(ex_style: u32, lpClassName: [*]const u8, lpWindowName: [*]const u8, dwStyle: u32, x: i32, y: i32, w: i32, h: i32, hWndParent: *void, hMenu: *void, hInstance: *void, lpParam: *void) *void;
pub extern "stdcall" fn DefWindowProcA(hwnd: *void, msg: u32, wparam: u32, lparam: i32) i32;
pub extern "stdcall" fn DestroyWindow(hwnd: *void) i32;
pub extern "stdcall" fn PostQuitMessage(nExitCode: i32) void;
pub extern "stdcall" fn GetMessageA(lpMsg: *void, hwnd: *void, wMsgFilterMin: u32, wMsgFilterMax: u32) i32;
pub extern "stdcall" fn TranslateMessage(lpMsg: *const void) i32;
pub extern "stdcall" fn DispatchMessageA(lpMsg: *const void) i32;
pub extern "stdcall" fn UnregisterClassA(lpClassName: [*]const u8, hInstance: *void) i32;

// win32 (user32): tray + menu + timer + single-instance surfacing.
pub extern "stdcall" fn LoadIconA(hInstance: *void, lpIconName: *void) *void;
pub extern "stdcall" fn SetForegroundWindow(hwnd: *void) i32;
pub extern "stdcall" fn PostMessageA(hwnd: *void, msg: u32, wparam: u32, lparam: i32) i32;
pub extern "stdcall" fn FindWindowA(lpClassName: [*]const u8, lpWindowName: [*]const u8) *void;
pub extern "stdcall" fn GetCursorPos(lpPoint: *void) i32;
pub extern "stdcall" fn CreatePopupMenu() *void;
pub extern "stdcall" fn AppendMenuA(hMenu: *void, uFlags: u32, uIDNewItem: u32, lpNewItem: [*]const u8) i32;
pub extern "stdcall" fn TrackPopupMenu(hMenu: *void, uFlags: u32, x: i32, y: i32, nReserved: i32, hWnd: *void, prcRect: *void) i32;
pub extern "stdcall" fn DestroyMenu(hMenu: *void) i32;
pub extern "stdcall" fn SetTimer(hWnd: *void, nIDEvent: u32, uElapse: u32, lpTimerFunc: *void) u32;

// shell32 tray callback. Shell_NotifyIconA is resolved by name at open time:
// the compiler's stdcall extern map does not cover shellapi.h, and including
// that header in this target-neutral PAL would break the native fixture.
const ShellNotifyIconFn = extern "stdcall" fn(dwMessage: u32, lpData: *void) i32;
var shell32_dll: *void = undefined;
var shell_notify_fn: ShellNotifyIconFn = undefined;
var shell_notify_ready: bool = false;

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn nullBytes() [*]const u8 {
    return @intToPtr([*]const u8, @intCast(usize, 0));
}

fn isNull(p: *void) bool {
    return @ptrToInt(p) == 0;
}

fn copyCstr(s: []const u8, out: []u8) bool {
    if (s.len >= out.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) out[i] = s[i];
    out[s.len] = 0;
    return true;
}

// Deterministic prefix + title identity string. Reject overflow and embedded
// NULs instead of truncating, so distinct titles cannot collapse to one name.
fn copyJoinCstr(a: []const u8, b: []const u8, out: []u8) bool {
    if (a.len + b.len >= out.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) out[i] = a[i];
    var j: usize = 0;
    while (j < b.len) : (j += 1) {
        if (b[j] == 0) return false;
        out[i] = b[j];
        i += 1;
    }
    out[i] = 0;
    return true;
}

fn shellNotifyInit() bool {
    if (@isWindows()) {
        if (shell_notify_ready) return true;
        var dll_name: [16]u8 = undefined;
        var fn_name: [24]u8 = undefined;
        if (!copyCstr("shell32.dll", dll_name[0..])) return false;
        if (!copyCstr("Shell_NotifyIconA", fn_name[0..])) return false;
        const dll = LoadLibraryA(@ptrCast([*]const u8, &dll_name[0]));
        if (isNull(dll)) return false;
        const proc = GetProcAddress(dll, @ptrCast([*]const u8, &fn_name[0]));
        if (isNull(proc)) return false;
        shell32_dll = dll;
        shell_notify_fn = @ptrCast(ShellNotifyIconFn, proc);
        shell_notify_ready = true;
        return true;
    } else {
        return false;
    }
}

fn shellNotify(dwMessage: u32, lpData: *void) i32 {
    if (@isWindows()) {
        if (!shell_notify_ready) return 0;
        return shell_notify_fn(dwMessage, lpData);
    } else {
        return 0;
    }
}

pub fn setDispatch(owner: *void, f: fn (*void, u32, u32, i32) void) void {
    dispatch_owner = owner;
    dispatch_fn = f;
}

pub fn windowHandle() *void {
    return st.hwnd;
}

pub fn open(title: []const u8) u8 {
    if (@isWindows()) {
        st.hwnd = nullVoid();
        st.hinst = nullVoid();
        st.mutex = nullVoid();
        st.menu = nullVoid();
        st.icon = nullVoid();
        st.tray = false;
        st.opened = false;

        // Identity rule: window class and mutex name are prefix + title, so
        // the same title maps to one instance (AlreadyRunning) and different
        // titles get independent class/mutex/window identities.
        if (!copyJoinCstr("Z98ResidentWnd_", title, st.class_name[0..])) return OPEN_CLASS_FAILED;
        if (!copyCstr(title, st.title[0..])) return OPEN_WINDOW_FAILED;

        var mb: [160]u8 = undefined;
        if (!copyJoinCstr("Z98ResidentMutex_", title, mb[0..])) return OPEN_CLASS_FAILED;
        const mutex = CreateMutexA(nullVoid(), 0, @ptrCast([*]const u8, &mb[0]));
        if (isNull(mutex)) return OPEN_WINDOW_FAILED;
        if (GetLastError() == ERROR_ALREADY_EXISTS) {
            _ = CloseHandle(mutex);
            const existing = FindWindowA(@ptrCast([*]const u8, &st.class_name[0]), nullBytes());
            if (!isNull(existing)) {
                _ = SetForegroundWindow(existing);
                _ = PostMessageA(existing, WM_SHOW, 0, 0);
            }
            return OPEN_BUSY;
        }
        st.mutex = mutex;
        st.hinst = GetModuleHandleA(nullVoid());

        const wnd_proc: WndProc = residentWndProc;
        var wc: WndClassA = WndClassA{
            .style = 0,
            .lpfnWndProc = wnd_proc,
            .cbClsExtra = 0,
            .cbWndExtra = 0,
            .hInstance = st.hinst,
            .hIcon = nullVoid(),
            .hCursor = nullVoid(),
            .hbrBackground = nullVoid(),
            .lpszMenuName = nullVoid(),
            .lpszClassName = @ptrCast(*void, &st.class_name[0]),
        };
        if (RegisterClassA(@ptrCast(*void, &wc)) == 0) {
            _ = CloseHandle(st.mutex);
            st.mutex = nullVoid();
            return OPEN_CLASS_FAILED;
        }

        const wnd = CreateWindowExA(0, @ptrCast([*]const u8, &st.class_name[0]),
            @ptrCast([*]const u8, &st.title[0]), WS_OVERLAPPED,
            0, 0, 0, 0, nullVoid(), nullVoid(), st.hinst, nullVoid());
        if (isNull(wnd)) {
            close();
            return OPEN_WINDOW_FAILED;
        }
        st.hwnd = wnd;

        st.icon = LoadIconA(nullVoid(), @intToPtr(*void, IDI_APPLICATION));
        st.menu = CreatePopupMenu();
        if (isNull(st.menu)) {
            close();
            return OPEN_TRAY_FAILED;
        }

        st.nid.cbSize = @intCast(u32, @sizeOf(NotifyIconDataA));
        st.nid.hWnd = st.hwnd;
        st.nid.uID = 1;
        st.nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
        st.nid.uCallbackMessage = WM_TRAY;
        st.nid.hIcon = st.icon;
        var ti: usize = 0;
        while (ti < st.nid.szTip.len) : (ti += 1) st.nid.szTip[ti] = 0;

        if (!shellNotifyInit()) {
            close();
            return OPEN_TRAY_FAILED;
        }
        if (shellNotify(NIM_ADD, @ptrCast(*void, &st.nid)) == 0) {
            close();
            return OPEN_TRAY_FAILED;
        }
        st.tray = true;
        st.opened = true;
        return OPEN_OK;
    } else {
        return OPEN_WINDOW_FAILED;
    }
}

pub fn run() void {
    if (@isWindows()) {
        var msg: Msg = undefined;
        while (true) {
            const rc = GetMessageA(@ptrCast(*void, &msg), nullVoid(), 0, 0);
            if (rc <= 0) return;
            _ = TranslateMessage(@ptrCast(*const void, &msg));
            _ = DispatchMessageA(@ptrCast(*const void, &msg));
        }
    } else {
        return;
    }
}

pub fn close() void {
    if (@isWindows()) {
        if (st.tray) removeTray();
        if (!isNull(st.hwnd)) {
            _ = DestroyWindow(st.hwnd);
            st.hwnd = nullVoid();
        }
        if (!isNull(st.menu)) {
            _ = DestroyMenu(st.menu);
            st.menu = nullVoid();
        }
        if (!isNull(st.mutex)) {
            _ = CloseHandle(st.mutex);
            st.mutex = nullVoid();
        }
        if (!isNull(st.hinst)) {
            _ = UnregisterClassA(@ptrCast([*]const u8, &st.class_name[0]), st.hinst);
        }
        st.tray = false;
        st.opened = false;
    } else {
        return;
    }
}

pub fn trayTip(text: []const u8) bool {
    if (@isWindows()) {
        if (!st.tray) return false;
        if (!copyCstr(text, st.nid.szTip[0..])) return false;
        st.nid.uFlags = NIF_TIP;
        return shellNotify(NIM_MODIFY, @ptrCast(*void, &st.nid)) != 0;
    } else {
        return false;
    }
}

pub fn menuAdd(id: u32, text: []const u8) bool {
    if (@isWindows()) {
        if (isNull(st.menu)) {
            st.menu = CreatePopupMenu();
            if (isNull(st.menu)) return false;
        }
        var b: [128]u8 = undefined;
        if (!copyCstr(text, b[0..])) return false;
        return AppendMenuA(st.menu, MF_STRING, id, @ptrCast([*]const u8, &b[0])) != 0;
    } else {
        return false;
    }
}

pub fn timerSet(id: u32, ms: u32) bool {
    if (@isWindows()) {
        if (isNull(st.hwnd)) return false;
        return SetTimer(st.hwnd, id, ms, nullVoid()) != 0;
    } else {
        return false;
    }
}

fn showMenu() void {
    if (@isWindows()) {
        if (isNull(st.menu) or isNull(st.hwnd)) return;
        var pt: Point = undefined;
        _ = GetCursorPos(@ptrCast(*void, &pt));
        _ = SetForegroundWindow(st.hwnd);
        _ = TrackPopupMenu(st.menu, TPM_RIGHTBUTTON, pt.x, pt.y, 0, st.hwnd, nullVoid());
        _ = PostMessageA(st.hwnd, WM_NULL, 0, 0);
    } else {
        return;
    }
}

fn removeTray() void {
    if (@isWindows()) {
        if (st.tray) {
            _ = shellNotify(NIM_DELETE, @ptrCast(*void, &st.nid));
            st.tray = false;
        }
    } else {
        return;
    }
}

extern "stdcall" fn residentWndProc(hwnd: *void, msg: u32, wparam: u32, lparam: i32) i32 {
    if (@isWindows()) {
        if (msg == WM_TRAY) {
            const ev: u32 = @intCast(u32, lparam & 0xFFFF);
            if (ev == WM_RBUTTONUP or ev == WM_CONTEXTMENU) showMenu();
            return 0;
        }
        if (msg == WM_SHOW) {
            _ = SetForegroundWindow(st.hwnd);
            return 0;
        }
        if (msg == WM_QUERYENDSESSION) {
            dispatch_fn(dispatch_owner, msg, wparam, lparam);
            return 1;
        }
        if (msg == WM_ENDSESSION) {
            dispatch_fn(dispatch_owner, msg, wparam, lparam);
            if (wparam != 0) {
                removeTray();
                _ = PostQuitMessage(0);
            }
            return 0;
        }
        if (msg == WM_DESTROY) {
            dispatch_fn(dispatch_owner, msg, wparam, lparam);
            _ = PostQuitMessage(0);
            return 0;
        }
        dispatch_fn(dispatch_owner, msg, wparam, lparam);
        return DefWindowProcA(hwnd, msg, wparam, lparam);
    } else {
        return 0;
    }
}
