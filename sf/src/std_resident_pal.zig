// std_resident_pal.zig — Z98 std_resident std-side PAL: hidden overlapped
// window, Win98 NOTIFYICONDATAA tray icon, popup menu, timers, single-instance
// mutex, and the real extern "stdcall" WndProc (spec §8.5). The compiler PAL
// (pal.zig / zig_pal.c) is not touched. The target-neutral std_os_prelude.h
// supplies the resident-local Win32 prototypes; Shell_NotifyIconA and the
// tray/menu/timer declarations come from the shared std_win32_shell owner.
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

const win32_shell = @import("std_win32_shell.zig");
const qr_mod = @import("std_qr.zig");
const font_mod = @import("std_font8x16.zig");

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

// The single resident QR window. std_gfx_px owns the window, the offscreen
// surface, and the GDI/DDraw resources; this PAL remembers the opaque handle
// so std_resident can drive show/poll/close from the resident loop.
var g_qr_gfx: *void = undefined;
var g_qr_open: bool = false;

// win32 (kernel32)
pub extern "stdcall" fn CreateMutexA(lpMutexAttributes: *void, bInitialOwner: i32, lpName: [*]const u8) *void;
pub extern "stdcall" fn GetLastError() u32;
pub extern "stdcall" fn CloseHandle(hObject: *void) i32;
pub extern "stdcall" fn GetModuleHandleA(lpModuleName: *void) *void;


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

// win32 (user32): single-instance surfacing stays local; tray/menu/timer come
// from the shared std_win32_shell owner.
pub extern "stdcall" fn SetForegroundWindow(hwnd: *void) i32;
pub extern "stdcall" fn PostMessageA(hwnd: *void, msg: u32, wparam: u32, lparam: i32) i32;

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
            const existing = win32_shell.FindWindowA(@ptrCast([*]const u8, &st.class_name[0]), nullBytes());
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

        st.icon = win32_shell.LoadIconA(nullVoid(), @intToPtr(*void, IDI_APPLICATION));
        st.menu = win32_shell.CreatePopupMenu();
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

        if (win32_shell.Shell_NotifyIconA(NIM_ADD, @ptrCast(*void, &st.nid)) == 0) {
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
            _ = win32_shell.DestroyMenu(st.menu);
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
        return win32_shell.Shell_NotifyIconA(NIM_MODIFY, @ptrCast(*void, &st.nid)) != 0;
    } else {
        return false;
    }
}

pub fn menuAdd(id: u32, text: []const u8) bool {
    if (@isWindows()) {
        if (isNull(st.menu)) {
            st.menu = win32_shell.CreatePopupMenu();
            if (isNull(st.menu)) return false;
        }
        var b: [128]u8 = undefined;
        if (!copyCstr(text, b[0..])) return false;
        return win32_shell.AppendMenuA(st.menu, MF_STRING, id, @ptrCast([*]const u8, &b[0])) != 0;
    } else {
        return false;
    }
}

pub fn timerSet(id: u32, ms: u32) bool {
    if (@isWindows()) {
        if (isNull(st.hwnd)) return false;
        return win32_shell.SetTimer(st.hwnd, id, ms, nullVoid()) != 0;
    } else {
        return false;
    }
}

// --- QR window (P5-M4A Task 4) ---------------------------------------------
// std_gfx_px owns the non-blocking shared pixel window and its GDI/DDraw
// resources. showQrWindow opens and draws once through the shared pixel
// presenter (lock/fill/glyph-run/present), the resident loop drains events
// through qrPoll (no nested GetMessage pump), and qrClose releases the window.
// On Linux every entry returns without a window or Win32 symbol.

const QR_MAX_DIM: u32 = 512;
const QR_CAPTION_H: u32 = 16;
const QR_WHITE: u16 = 0xFFFF;
const QR_BLACK: u16 = 0x0000;
const VK_ESCAPE: u16 = 0x1B;

pub const QrPresenterSnapshot = struct {
    kind: u8,
    fallback: bool,
    presents: u32,
    pixel_rects: u32,
    forced_presents: u32,
    damage_count: u8,
};

fn qrDraw(handle: *void, code: *const qr_mod.QrCode, caption: []const u8,
    scale: u32, dim: u32) bool {
    if (@isWindows()) {
        const px = @import("std_gfx_px.zig");
        const g: *px.Gfx = @ptrCast(*px.Gfx, handle);
        const sf = px.gfxPxLock(g) catch return false;
        if (sf.pitch <= 0) {
            px.gfxPxUnlock(g);
            return false;
        }
        const dimi: i32 = @intCast(i32, dim);
        const hi: i32 = @intCast(i32, dim + QR_CAPTION_H);
        const si: i32 = @intCast(i32, scale);
        px.gfxPxFill(g, 0, 0, dimi, hi, QR_WHITE);

        const n: usize = @intCast(usize, code.size);
        const s: usize = @intCast(usize, scale);
        var my: usize = 0;
        while (my < n) : (my += 1) {
            var mx: usize = 0;
            while (mx < n) : (mx += 1) {
                if (qr_mod.moduleAt(code, mx + 4, my + 4) != 0) {
                    const x: i32 = @intCast(i32, (mx + 4) * s);
                    const y: i32 = @intCast(i32, (my + 4) * s);
                    px.gfxPxFill(g, x, y, si, si, QR_BLACK);
                }
            }
        }

        var font: px.GlyphFont = px.GlyphFont{
            .bits = @ptrCast([*]const u8, &font_mod.GLYPHS[0]),
            .glyph_bytes = 16,
            .first_char = 32,
            .count = 95,
            .w = 8,
            .h = 16,
        };
        px.gfxPxGlyphRun(g, 0, dimi, caption, &font, QR_BLACK, QR_WHITE);
        px.gfxPxUnlock(g);
        px.gfxPxPresent(g, 0, 0, dimi, hi);
        return true;
    } else {
        return false;
    }
}

// Encode the URL, open a window sized to the QR + quiet zone + one caption
// text row, draw once, and return without pumping. The largest integer scale
// whose QR+quiet zone fits the 512-pixel cap is chosen.
pub fn qrShow(url: []const u8, caption: []const u8) bool {
    if (@isWindows()) {
        const px = @import("std_gfx_px.zig");
        if (g_qr_open) qrClose();
        var code: qr_mod.QrCode = undefined;
        qr_mod.encodeBytes(url, &code) catch return false;
        const cells: u32 = @intCast(u32, qr_mod.cellDim(&code));
        var scale: u32 = 1;
        while (scale + 1 <= QR_MAX_DIM / cells) : (scale += 1) {}
        const dim: u32 = cells * scale;
        const g = px.gfxPxOpen(caption, dim, dim + QR_CAPTION_H) catch return false;
        const handle: *void = @ptrCast(*void, g);
        if (!qrDraw(handle, &code, caption, scale, dim)) {
            px.gfxPxClose(g);
            return false;
        }
        g_qr_gfx = handle;
        g_qr_open = true;
        return true;
    } else {
        return false;
    }
}

// Drain every queued window event through the shared std_gfx_px poll (never a
// blocking GetMessage loop). A close, Esc, or left click closes the window.
// Returns true when at least one event was processed.
pub fn qrPoll() bool {
    if (@isWindows() and g_qr_open) {
        const px = @import("std_gfx_px.zig");
        const gfx = @import("std_gfx.zig");
        const g: *px.Gfx = @ptrCast(*px.Gfx, g_qr_gfx);
        var any = false;
        var ev: gfx.Event = undefined;
        while (px.gfxPxPollEvent(g, &ev)) {
            any = true;
            if (ev.kind == gfx.EventKind.close) {
                qrClose();
                return true;
            }
            if (ev.kind == gfx.EventKind.key_down) {
                if (ev.code == VK_ESCAPE or ev.ch == 27) {
                    qrClose();
                    return true;
                }
            }
            if (ev.kind == gfx.EventKind.mouse_down) {
                qrClose();
                return true;
            }
        }
        return any;
    } else {
        return false;
    }
}

pub fn qrClose() void {
    if (@isWindows() and g_qr_open) {
        const px = @import("std_gfx_px.zig");
        const g: *px.Gfx = @ptrCast(*px.Gfx, g_qr_gfx);
        px.gfxPxClose(g);
        g_qr_open = false;
    }
}

// Test hook for the QR popup backend fixture: report the shared pixel
// presenter kind/stats for the open QR window without opening a new surface.
pub fn qrPresenterSnapshot(out: *QrPresenterSnapshot) bool {
    out.kind = 0;
    out.fallback = false;
    out.presents = 0;
    out.pixel_rects = 0;
    out.forced_presents = 0;
    out.damage_count = 0;
    if (@isWindows() and g_qr_open) {
        const px = @import("std_gfx_px.zig");
        const g: *px.Gfx = @ptrCast(*px.Gfx, g_qr_gfx);
        var pstats: px.PresenterStats = undefined;
        px.gfxPxPresenterStats(g, &pstats);
        const info = px.gfxPxPresenterInfo(g);
        out.kind = @enumToInt(info.kind);
        out.fallback = g.opaque.fallback;
        out.presents = pstats.presents;
        out.pixel_rects = pstats.pixel_rects;
        out.forced_presents = pstats.forced_presents;
        out.damage_count = g.opaque.damage_count;
        return true;
    }
    return false;
}

fn showMenu() void {
    if (@isWindows()) {
        if (isNull(st.menu) or isNull(st.hwnd)) return;
        var pt: Point = undefined;
        _ = win32_shell.GetCursorPos(@ptrCast(*void, &pt));
        _ = SetForegroundWindow(st.hwnd);
        _ = win32_shell.TrackPopupMenu(st.menu, TPM_RIGHTBUTTON, pt.x, pt.y, 0, st.hwnd, nullVoid());
        _ = PostMessageA(st.hwnd, WM_NULL, 0, 0);
    } else {
        return;
    }
}

fn removeTray() void {
    if (@isWindows()) {
        if (st.tray) {
            _ = win32_shell.Shell_NotifyIconA(NIM_DELETE, @ptrCast(*void, &st.nid));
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
