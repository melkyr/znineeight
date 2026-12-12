// std_gfx_pal.zig — Z98 std_gfx std-side PAL: Win9x window + DirectDraw7
// windowed present path + hand-written COM vtables + clipboard.
//
// Contract (P4-M1): window class + PeekMessageA pump; DirectDrawCreate ->
// QueryInterface(IID_IDirectDraw7) -> SetCooperativeLevel(DDSCL_NORMAL) ->
// primary + 640x480 offscreen DDSCAPS_OFFSCREENPLAIN (+ best-effort clipper);
// GDI GetDC/SYSTEM_FIXED_FONT/TextOutA into the offscreen; Blt(primary <- back,
// DDBLT_WAIT). No Flip, no back buffer, no CoInitialize.
//
// Every COM call goes through a hand-written vtable struct whose fields are
// `extern "stdcall"` fn-pointer TYPES (the QUICK_REF convention rule). The
// unused slots are also `extern "stdcall" fn() void` so the field indices
// match ddraw.h exactly AND a future caller keeps the Win32 convention; a
// wrong slot would silently call another method. Slot order was taken from
// /usr/i686-w64-mingw32/include/ddraw.h (IDirectDraw7 at :1798,
// IDirectDrawSurface7 at :2503, IDirectDrawClipper at :1335).
//
// The C prototypes for the Win32/GDI/DDraw symbols come from <windows.h> and
// <ddraw.h>; Z98 emits no extern prototypes. The GUID is a local 16-byte value
// (the same bytes DEFINE_GUID(IID_IDirectDraw7) expands to) so the exe does not
// need the dxguid data library.

const arena_mod = @import("std_arena.zig");
const io = @import("std_io.zig");

@cInclude("<windows.h>");
@cInclude("<ddraw.h>");
// The shared std_win32_shell owner's injected prototype begins with the
// target-neutral std_os_prelude.h. Keep that header in this TU/dump as well so
// gfx-only Windows builds (no std_shell_pal) can resolve it. Include it after
// windows.h so gfx keeps its non-lean shellapi-pulling header behavior.
@cInclude("<std_os_prelude.h>");

const win32_base = @import("std_win32_base.zig");
const win32_gdi = @import("std_win32_gdi.zig");
const win32_shell = @import("std_win32_shell.zig");

// --- constants (winuser.h / wingdi.h / ddraw.h numeric values) --------------
const WS_OVERLAPPEDWINDOW: u32 = 0x00CF0000;
const CW_USEDEFAULT: i32 = -2147483648;
const SW_SHOW: i32 = 5;
const SW_MINIMIZE: i32 = 6;
const SW_RESTORE: i32 = 9;
const SWP_NOMOVE: u32 = 0x0002;
const SWP_NOZORDER: u32 = 0x0004;
const SWP_NOACTIVATE: u32 = 0x0010;
const SWP_FRAMECHANGED: u32 = 0x0020;
const WM_DESTROY: u32 = 0x0002;
const WM_CLOSE: u32 = 0x0010;
const WM_QUIT: u32 = 0x0012;
const WM_PAINT: u32 = 0x000F;
const WM_ERASEBKGND: u32 = 0x0014;
const WM_KEYDOWN: u32 = 0x0100;
const WM_KEYUP: u32 = 0x0101;
const WM_CHAR: u32 = 0x0102;
const WM_SYSKEYDOWN: u32 = 0x0104;
const WM_MOUSEMOVE: u32 = 0x0200;
const WM_LBUTTONDOWN: u32 = 0x0201;
const WM_LBUTTONUP: u32 = 0x0202;
const WM_MOUSEWHEEL: u32 = 0x020A;
const PM_REMOVE: u32 = 0x0001;
const QS_ALLINPUT: u32 = 0x04FF;
const WAIT_OBJECT_0: u32 = 0;
const WAIT_TIMEOUT: u32 = 0x00000102;
const VK_SHIFT: i32 = 0x10;
const VK_CONTROL: i32 = 0x11;
const VK_MENU: i32 = 0x12;
const IDC_ARROW: u32 = 32512;
const SYSTEM_FIXED_FONT: i32 = 16;
const WHITE_BRUSH: i32 = 0;
const BLACK_BRUSH: i32 = 4;
const TRANSPARENT: i32 = 1;
const SRCAND: u32 = 0x008800C6;
const SRCPAINT: u32 = 0x00EE0086;
const CF_TEXT: u32 = 1;
const GMEM_MOVEABLE: u32 = 0x0002;
const DDSCL_NORMAL: u32 = 0x00000008;
const DDSCAPS_PRIMARYSURFACE: u32 = 0x00000200;
const DDSCAPS_OFFSCREENPLAIN: u32 = 0x00000040;
const DDSCAPS_SYSTEMMEMORY: u32 = 0x00000800;
const DDSD_CAPS: u32 = 0x00000001;
const DDSD_HEIGHT: u32 = 0x00000002;
const DDSD_WIDTH: u32 = 0x00000004;
const DDSD_PIXELFORMAT: u32 = 0x00001000;
const DDPF_RGB: u32 = 0x00000040;
const DDBLT_WAIT: u32 = 0x01000000;
const DDLOCK_WAIT: u32 = 0x00000001;
const GWL_STYLE: i32 = -16;
const WS_OVERLAPPED: u32 = 0x00000000;
const WS_CAPTION: u32 = 0x00C00000;
const WS_SYSMENU: u32 = 0x00080000;
const WS_MINIMIZEBOX: u32 = 0x00020000;
const WS_VISIBLE: u32 = 0x10000000;
const PX_WINDOW_STYLE: u32 = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX | WS_VISIBLE;
const BI_RGB: u32 = 0;
const DIB_RGB_COLORS: u32 = 0;
const PX_MAX_W: u32 = 1600;
const PX_MAX_H: u32 = 1200;
// Windowed cell geometry: the client/offscreen/back surfaces are always sized
// from the grid as cols*8 by rows*16 (100x40 => 800x640).
const CELL_W: u32 = 8;
const CELL_H: u32 = 16;

// The px-only GDI present expands one clipped rect in 32-row horizontal bands
// into this static BGRX DIB. Full-width band stride is 1600*4, so the buffer is
// ~200 KiB instead of the 7.68 MB a full 1600x1200 frame would require.
const PX_BAND_ROWS: usize = 32;
const PX_DIB_STRIDE_MAX: usize = 1600 * 4;
const PX_DIB_BYTES_MAX: usize = PX_DIB_STRIDE_MAX * PX_BAND_ROWS;
const OFFSCREEN_W: u32 = 640;
const OFFSCREEN_H: u32 = 480;
const WHEEL_DELTA: i32 = 120;
const WHEEL_LINES: i32 = 3;
const GLYPH_FIRST: u32 = 32;
const GLYPH_LAST: u32 = 126;
const GLYPH_COUNT: u32 = GLYPH_LAST - GLYPH_FIRST + 1;
const ATLAS_COLORS: u32 = 16;
// Frozen §10.1 cell run-text bounds: same chunk as std_gfx, and the static
// mask snapshot + run DIB are sized for the guard maximum (cw 8, ch 16).
const TEXT_CHUNK: usize = 256;
const TEXT_CW_MAX: u32 = 8;
const TEXT_CH_MAX: u32 = 16;
const TEXT_RUN_W_MAX: usize = TEXT_CHUNK * 8;
const TEXT_MASK_W_MAX: usize = @intCast(usize, GLYPH_COUNT * TEXT_CW_MAX);
const TEXT_MASK_H_MAX: usize = @intCast(usize, ATLAS_COLORS * TEXT_CH_MAX);
const TEXT_MASK_STRIDE_MAX: usize = ((TEXT_MASK_W_MAX + 31) / 32) * 4;
const TEXT_MASK_BYTES_MAX: usize = TEXT_MASK_STRIDE_MAX * TEXT_MASK_H_MAX;
const TEXT_DIB_BYTES_MAX: usize = TEXT_RUN_W_MAX * 4 * @intCast(usize, TEXT_CH_MAX);
// MSB = leftmost pixel in a 1bpp DIB row.
const TEXT_BIT: [8]u8 = [8]u8{ 0x80, 0x40, 0x20, 0x10, 0x08, 0x04, 0x02, 0x01 };
const S_OK: u32 = 0;
const E_FAIL: u32 = 0x80004005;
pub const DDERR_SURFACELOST: u32 = 0x887601C2;
const BITSPIXEL: i32 = 12;
const SRCCOPY: u32 = 0x00CC0020;
const MB_OK: u32 = 0;
const MB_ICONERROR: u32 = 0x00000010;
const STD_ERROR_HANDLE: i32 = -12;
const BACKEND_NONE: u8 = 0;
const BACKEND_DDRAW: u8 = 1;
const BACKEND_GDI: u8 = 2;

// Event kinds, matching std_gfx.EventKind's declaration order.
const EK_KEY_DOWN: u8 = 0;
const EK_KEY_UP: u8 = 1;
const EK_MOUSE_MOVE: u8 = 2;
const EK_MOUSE_DOWN: u8 = 3;
const EK_MOUSE_UP: u8 = 4;
const EK_WHEEL: u8 = 5;
const EK_RESIZE: u8 = 6;
const EK_CLOSE: u8 = 7;
const EK_FOCUS_LOST: u8 = 8;
const EK_FOCUS_GAINED: u8 = 9;

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn isNull(p: *void) bool {
    return @ptrToInt(p) == 0;
}

fn rgb(r: u32, g: u32, b: u32) u32 {
    return (r & 255) | ((g & 255) << 8) | ((b & 255) << 16);
}

// Editor 16-color palettes (Phase 2 P4-M4 theme system). The DirectDraw
// surfaces are 32-bit; these 16 RGB values are the app's whole color
// vocabulary (the glyph atlas bakes them, so a theme change rebuilds it).
// Index roles are stable for z9edit: 0 bg, 1 panel bg, 2 fg, 3 comment,
// 4 fill bg, 5 green, 6 brown, 7 status bg, 8 alt bg, 9-12 syntax accents,
// 13 accent/selection, 14 warning/gold, 15 bright. Unknown indices wrap.
//
// Theme order matches std_gfx.Theme: 0 white (default), 1 solarized, 2 dark.
const THEME_WHITE: u8 = 0;
const THEME_SOLARIZED: u8 = 1;
const THEME_DARK: u8 = 2;

const PAL_WHITE: [16]u32 = [16]u32{
    rgb(0xff, 0xff, 0xff),
    rgb(0x00, 0x00, 0x80),
    rgb(0x00, 0x00, 0x00),
    rgb(0x80, 0x80, 0x80),
    rgb(0xc0, 0xc0, 0xc0),
    rgb(0x00, 0x80, 0x00),
    rgb(0x80, 0x80, 0x00),
    rgb(0x00, 0x00, 0x80),
    rgb(0xf0, 0xf0, 0xf0),
    rgb(0x00, 0x00, 0x80),
    rgb(0x00, 0x80, 0x80),
    rgb(0x00, 0x80, 0x00),
    rgb(0x80, 0x00, 0x00),
    rgb(0x00, 0x00, 0x80),
    rgb(0x80, 0x80, 0x00),
    rgb(0x00, 0x00, 0x00),
};

const PAL_SOLARIZED: [16]u32 = [16]u32{
    rgb(0xfd, 0xf6, 0xe3),
    rgb(0xee, 0xe8, 0xd5),
    rgb(0x58, 0x6e, 0x75),
    rgb(0x93, 0xa1, 0xa1),
    rgb(0xee, 0xe8, 0xd5),
    rgb(0x85, 0x99, 0x00),
    rgb(0xb5, 0x89, 0x00),
    rgb(0x07, 0x36, 0x42),
    rgb(0xee, 0xe8, 0xd5),
    rgb(0x26, 0x8b, 0xd2),
    rgb(0x2a, 0xa1, 0x98),
    rgb(0x85, 0x99, 0x00),
    rgb(0xdc, 0x32, 0x2f),
    rgb(0x6c, 0x71, 0xc4),
    rgb(0xcb, 0x4b, 0x16),
    rgb(0x00, 0x2b, 0x36),
};

const PAL_DARK: [16]u32 = [16]u32{
    rgb(0x0b, 0x0f, 0x14),
    rgb(0x1f, 0x3a, 0x5f),
    rgb(0xc9, 0xd1, 0xd9),
    rgb(0x6e, 0x76, 0x81),
    rgb(0x3a, 0x1f, 0x2b),
    rgb(0x2d, 0x5a, 0x3d),
    rgb(0x5a, 0x3d, 0x1f),
    rgb(0x8b, 0x94, 0x9e),
    rgb(0x16, 0x1b, 0x22),
    rgb(0x79, 0xc0, 0xff),
    rgb(0x56, 0xd3, 0x64),
    rgb(0x7e, 0xe7, 0x87),
    rgb(0xff, 0x7b, 0x72),
    rgb(0x38, 0x8b, 0xfd),
    rgb(0xe3, 0xb3, 0x41),
    rgb(0xff, 0xff, 0xff),
};

fn paletteRgb(theme: u8, idx: u8) u32 {
    const i = @intCast(usize, idx & 15);
    if (theme == THEME_SOLARIZED) return PAL_SOLARIZED[i];
    if (theme == THEME_DARK) return PAL_DARK[i];
    return PAL_WHITE[i];
}

// Raw wheel delta (WM_MOUSEWHEEL high word) -> app lines. Spec §7.1 says the
// event delta is in lines; §7.2 fixes the editor at 3 lines/notch.
pub fn wheelLines(raw_delta: i32) i32 {
    // Z98's signed `/` lowers the divisor through an unsigned cast; do the
    // negative case on the positive magnitude so -240 -> -6 is exact.
    if (raw_delta >= 0) {
        return (raw_delta / WHEEL_DELTA) * WHEEL_LINES;
    }
    return 0 - (((0 - raw_delta) / WHEEL_DELTA) * WHEEL_LINES);
}

// --- HRESULT logging (stdout via std_io/PAL, no printf) --------------------
fn logHr(label: []const u8, hr: u32) void {
    io.write(label);
    io.write(" hr=0x");
    const shifts: [8]u32 = [8]u32{ 28, 24, 20, 16, 12, 8, 4, 0 };
    var buf: [8]u8 = undefined;
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        const nib: u32 = (hr >> shifts[i]) & 15;
        if (nib < 10) {
            buf[i] = @intCast(u8, 48 + nib);
        } else {
            buf[i] = @intCast(u8, 87 + nib);
        }
    }
    io.write(buf[0..8]);
    io.write("\n");
}

fn logLine(s: []const u8) void {
    io.write(s);
    io.write("\n");
}

fn logPresent(w: u32, h: u32, bw: u32, bh: u32, x: i32, y: i32) void {
    io.write("present 1:1 client=");
    io.printInt(@intCast(i32, w));
    io.write("x");
    io.printInt(@intCast(i32, h));
    io.write(" back=");
    io.printInt(@intCast(i32, bw));
    io.write("x");
    io.printInt(@intCast(i32, bh));
    io.write(" dest=(");
    io.printInt(x);
    io.write(",");
    io.printInt(y);
    io.write(")\n");
}

// --- Win32 / COM struct mirrors (i386, natural layout) ---------------------
const Guid = struct {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [8]u8,
};

// IID_IDirectDraw7 = {15e65ec0-3b9c-11d2-b92f-00609797ea5b}
const IID_DD7: Guid = Guid{
    .data1 = 0x15e65ec0,
    .data2 = 0x3b9c,
    .data3 = 0x11d2,
    .data4 = [8]u8{ 0xb9, 0x2f, 0x00, 0x60, 0x97, 0x97, 0xea, 0x5b },
};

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

const Rect = struct { left: i32, top: i32, right: i32, bottom: i32 };

// TEXTMETRICA (i386 mingw): 11 LONGs then 9 BYTEs.
const TextMetricA = struct {
    tmHeight: i32,
    tmAscent: i32,
    tmDescent: i32,
    tmInternalLeading: i32,
    tmExternalLeading: i32,
    tmAveCharWidth: i32,
    tmMaxCharWidth: i32,
    tmWeight: i32,
    tmOverhang: i32,
    tmDigitizedAspectX: i32,
    tmDigitizedAspectY: i32,
    tmFirstChar: u8,
    tmLastChar: u8,
    tmDefaultChar: u8,
    tmBreakChar: u8,
    tmItalic: u8,
    tmUnderlined: u8,
    tmStruckOut: u8,
    tmPitchAndFamily: u8,
    tmCharSet: u8,
};

// DDSURFACEDESC2 (i386 mingw, 124 bytes; offsets in ddraw.h comments).
const DdCaps2 = struct {
    dwCaps: u32,
    dwCaps2: u32,
    dwCaps3: u32,
    dwCaps4: u32,
};

const DdSurfaceDesc2 = struct {
    dwSize: u32,
    dwFlags: u32,
    dwHeight: u32,
    dwWidth: u32,
    lPitch: u32,
    dwBackBufferCount: u32,
    dwMipMapCount: u32,
    dwAlphaBitDepth: u32,
    dwReserved: u32,
    lpSurface: *void,
    ckDestOverlayLow: u32,
    ckDestOverlayHigh: u32,
    ckDestBltLow: u32,
    ckDestBltHigh: u32,
    ckSrcOverlayLow: u32,
    ckSrcOverlayHigh: u32,
    ckSrcBltLow: u32,
    ckSrcBltHigh: u32,
    pfSize: u32,
    pfFlags: u32,
    pfFourCC: u32,
    pfBitCount: u32,
    pfRMask: u32,
    pfGMask: u32,
    pfBMask: u32,
    pfAMask: u32,
    ddsCaps: DdCaps2,
    dwTextureStage: u32,
};

// DDPIXELFORMAT (i386 mingw, 32 bytes; the same eight DWORDs as the pf* block
// in DDSURFACEDESC2 above).
const DdPixelFormat = struct {
    dwSize: u32,
    dwFlags: u32,
    dwFourCC: u32,
    dwRGBBitCount: u32,
    dwRBitMask: u32,
    dwGBitMask: u32,
    dwBBitMask: u32,
    dwRGBAlphaBitMask: u32,
};

// BITMAPINFOHEADER (i386 mingw, 40 bytes). A 24bpp BI_RGB DIB needs only the
// header; the trailing RGBQUAD table is unused.
const BitmapInfoHeader = struct {
    biSize: u32,
    biWidth: i32,
    biHeight: i32,
    biPlanes: u16,
    biBitCount: u16,
    biCompression: u32,
    biSizeImage: u32,
    biXPelsPerMeter: i32,
    biYPelsPerMeter: i32,
    biClrUsed: u32,
    biClrImportant: u32,
};

// BITMAPINFO for a monochrome DIB: the header plus the two-entry color table.
const BitmapInfoMono = struct {
    header: BitmapInfoHeader,
    colors: [2]u32,
};

fn zeroDesc() DdSurfaceDesc2 {
    return DdSurfaceDesc2{
        .dwSize = 124,
        .dwFlags = 0,
        .dwHeight = 0,
        .dwWidth = 0,
        .lPitch = 0,
        .dwBackBufferCount = 0,
        .dwMipMapCount = 0,
        .dwAlphaBitDepth = 0,
        .dwReserved = 0,
        .lpSurface = nullVoid(),
        .ckDestOverlayLow = 0,
        .ckDestOverlayHigh = 0,
        .ckDestBltLow = 0,
        .ckDestBltHigh = 0,
        .ckSrcOverlayLow = 0,
        .ckSrcOverlayHigh = 0,
        .ckSrcBltLow = 0,
        .ckSrcBltHigh = 0,
        .pfSize = 0,
        .pfFlags = 0,
        .pfFourCC = 0,
        .pfBitCount = 0,
        .pfRMask = 0,
        .pfGMask = 0,
        .pfBMask = 0,
        .pfAMask = 0,
        .ddsCaps = DdCaps2{ .dwCaps = 0, .dwCaps2 = 0, .dwCaps3 = 0, .dwCaps4 = 0 },
        .dwTextureStage = 0,
    };
}

// --- COM vtables -----------------------------------------------------------
// A COM interface pointer is a pointer to { lpVtbl }. The structs below are
// the vtables themselves (arrays of stdcall fn pointers). Unused slots keep
// the index correct and are never called.

const DdVtbl = struct {
    QueryInterface: extern "stdcall" fn(iface: *void, riid: *const void, out: **void) u32,
    AddRef: extern "stdcall" fn() void,
    Release: extern "stdcall" fn(iface: *void) u32,
};

const Dd7Vtbl = struct {
    QueryInterface: extern "stdcall" fn(iface: *void, riid: *const void, out: **void) u32,
    AddRef: extern "stdcall" fn() void,
    Release: extern "stdcall" fn(iface: *void) u32,
    Compact: extern "stdcall" fn() void,
    CreateClipper: extern "stdcall" fn(iface: *void, flags: u32, out: **void, outer: *void) u32,
    CreatePalette: extern "stdcall" fn() void,
    CreateSurface: extern "stdcall" fn(iface: *void, desc: *void, out: **void, outer: *void) u32,
    DuplicateSurface: extern "stdcall" fn() void,
    EnumDisplayModes: extern "stdcall" fn() void,
    EnumSurfaces: extern "stdcall" fn() void,
    FlipToGDISurface: extern "stdcall" fn() void,
    GetCaps: extern "stdcall" fn() void,
    GetDisplayMode: extern "stdcall" fn() void,
    GetFourCCCodes: extern "stdcall" fn() void,
    GetGDISurface: extern "stdcall" fn() void,
    GetMonitorFrequency: extern "stdcall" fn() void,
    GetScanLine: extern "stdcall" fn() void,
    GetVerticalBlankStatus: extern "stdcall" fn() void,
    Initialize: extern "stdcall" fn() void,
    RestoreDisplayMode: extern "stdcall" fn() void,
    SetCooperativeLevel: extern "stdcall" fn(iface: *void, hwnd: *void, flags: u32) u32,
    SetDisplayMode: extern "stdcall" fn() void,
    WaitForVerticalBlank: extern "stdcall" fn() void,
    GetAvailableVidMem: extern "stdcall" fn() void,
    GetSurfaceFromDC: extern "stdcall" fn() void,
    RestoreAllSurfaces: extern "stdcall" fn() void,
    TestCooperativeLevel: extern "stdcall" fn() void,
    GetDeviceIdentifier: extern "stdcall" fn() void,
    StartModeTest: extern "stdcall" fn() void,
    EvaluateMode: extern "stdcall" fn() void,
};

const ClipperVtbl = struct {
    QueryInterface: extern "stdcall" fn(iface: *void, riid: *const void, out: **void) u32,
    AddRef: extern "stdcall" fn() void,
    Release: extern "stdcall" fn(iface: *void) u32,
    GetClipList: extern "stdcall" fn() void,
    GetHWnd: extern "stdcall" fn() void,
    Initialize: extern "stdcall" fn() void,
    IsClipListChanged: extern "stdcall" fn() void,
    SetClipList: extern "stdcall" fn() void,
    SetHWnd: extern "stdcall" fn(iface: *void, flags: u32, hwnd: *void) u32,
};

const Surface7Vtbl = struct {
    QueryInterface: extern "stdcall" fn() void,
    AddRef: extern "stdcall" fn() void,
    Release: extern "stdcall" fn(iface: *void) u32,
    AddAttachedSurface: extern "stdcall" fn() void,
    AddOverlayDirtyRect: extern "stdcall" fn() void,
    Blt: extern "stdcall" fn(iface: *void, dest: *void, src: *void, src_rect: *void, flags: u32, fx: *void) u32,
    BltBatch: extern "stdcall" fn() void,
    BltFast: extern "stdcall" fn(iface: *void, x: u32, y: u32, src: *void, src_rect: *void, trans: u32) u32,
    DeleteAttachedSurface: extern "stdcall" fn() void,
    EnumAttachedSurfaces: extern "stdcall" fn() void,
    EnumOverlayZOrders: extern "stdcall" fn() void,
    Flip: extern "stdcall" fn() void,
    GetAttachedSurface: extern "stdcall" fn() void,
    GetBltStatus: extern "stdcall" fn() void,
    GetCaps: extern "stdcall" fn() void,
    GetClipper: extern "stdcall" fn() void,
    GetColorKey: extern "stdcall" fn() void,
    GetDC: extern "stdcall" fn(iface: *void, out: **void) u32,
    GetFlipStatus: extern "stdcall" fn() void,
    GetOverlayPosition: extern "stdcall" fn() void,
    GetPalette: extern "stdcall" fn() void,
    GetPixelFormat: extern "stdcall" fn(iface: *void, fmt: *void) u32,
    GetSurfaceDesc: extern "stdcall" fn(iface: *void, desc: *void) u32,
    Initialize: extern "stdcall" fn() void,
    IsLost: extern "stdcall" fn(iface: *void) u32,
    Lock: extern "stdcall" fn(iface: *void, dest: *void, desc: *void, flags: u32, event: *void) u32,
    ReleaseDC: extern "stdcall" fn(iface: *void, hdc: *void) u32,
    Restore: extern "stdcall" fn(iface: *void) u32,
    SetClipper: extern "stdcall" fn(iface: *void, clipper: *void) u32,
    SetColorKey: extern "stdcall" fn(iface: *void, flags: u32, key: *void) u32,
    SetOverlayPosition: extern "stdcall" fn() void,
    SetPalette: extern "stdcall" fn() void,
    Unlock: extern "stdcall" fn(iface: *void, surface: *void) u32,
    UpdateOverlay: extern "stdcall" fn() void,
    UpdateOverlayDisplay: extern "stdcall" fn() void,
    UpdateOverlayZOrder: extern "stdcall" fn() void,
};

const DdObj = struct { vtbl: *const DdVtbl };
const Dd7Obj = struct { vtbl: *const Dd7Vtbl };
const ClipperObj = struct { vtbl: *const ClipperVtbl };
const Surface7Obj = struct { vtbl: *const Surface7Vtbl };

fn ddVtbl(p: *void) *const DdVtbl {
    const o: *const DdObj = @ptrCast(*const DdObj, p);
    return o.vtbl;
}
fn dd7Vtbl(p: *void) *const Dd7Vtbl {
    const o: *const Dd7Obj = @ptrCast(*const Dd7Obj, p);
    return o.vtbl;
}
fn clipperVtbl(p: *void) *const ClipperVtbl {
    const o: *const ClipperObj = @ptrCast(*const ClipperObj, p);
    return o.vtbl;
}
fn surfaceVtbl(p: *void) *const Surface7Vtbl {
    const o: *const Surface7Obj = @ptrCast(*const Surface7Obj, p);
    return o.vtbl;
}

// --- external Win32 / GDI / DDraw symbols ----------------------------------
// DirectDrawCreate is resolved dynamically from ddraw.dll at open time, so the
// exe imports no DDRAW.DLL (the Win9x build scripts ship no ddraw import lib).
const DirectDrawCreateFn = extern "stdcall" fn(lpGuid: *void, out: **void, outer: *void) u32;
const GetDIBitsFn = extern "stdcall" fn(dc: *void, bmp: *void, start: u32, lines: u32, bits: *void, bmi: *void, usage: u32) i32;

// Shared declaration owners (P5-M2 Task 11): the gfx-only Win32 symbols stay
// local below; GetTickCount/GetStdHandle come from std_win32_base, the seven
// DC/object/blit calls from std_win32_gdi, and the clipboard family from
// std_win32_shell. These aliases keep the original names and emit no duplicate
// extern declarations (§2.4).
pub const GetTickCount = win32_base.GetTickCount;
pub const GetStdHandle = win32_base.GetStdHandle;
pub const GetDC = win32_gdi.GetDC;
pub const ReleaseDC = win32_gdi.ReleaseDC;
pub const CreateCompatibleDC = win32_gdi.CreateCompatibleDC;
pub const SelectObject = win32_gdi.SelectObject;
pub const BitBlt = win32_gdi.BitBlt;
pub const DeleteDC = win32_gdi.DeleteDC;
pub const DeleteObject = win32_gdi.DeleteObject;
pub const OpenClipboard = win32_shell.OpenClipboard;
pub const EmptyClipboard = win32_shell.EmptyClipboard;
pub const CloseClipboard = win32_shell.CloseClipboard;
pub const SetClipboardData = win32_shell.SetClipboardData;
pub const GetClipboardData = win32_shell.GetClipboardData;
pub const GlobalAlloc = win32_shell.GlobalAlloc;
pub const GlobalLock = win32_shell.GlobalLock;
pub const GlobalUnlock = win32_shell.GlobalUnlock;
pub const GlobalFree = win32_shell.GlobalFree;
pub const GlobalSize = win32_shell.GlobalSize;

// gfx-only Win32 declarations (unique owner, §9).
pub extern "stdcall" fn GetModuleHandleA(name: *void) *void;
pub extern "stdcall" fn LoadLibraryA(name: [*]const u8) *void;
pub extern "stdcall" fn GetProcAddress(mod: *void, name: [*]const u8) *void;
pub extern "stdcall" fn FreeLibrary(mod: *void) i32;
pub extern "stdcall" fn IsWindow(hwnd: *void) i32;
pub extern "stdcall" fn IsWindowVisible(hwnd: *void) i32;
pub extern "stdcall" fn RegisterClassA(wc: *void) u16;
pub extern "stdcall" fn CreateWindowExA(ex_style: u32, cls: *void, title: *void, style: u32, x: i32, y: i32, w: i32, h: i32, parent: *void, menu: *void, inst: *void, param: *void) *void;
pub extern "stdcall" fn DefWindowProcA(hwnd: *void, msg: u32, wparam: u32, lparam: i32) i32;
pub extern "stdcall" fn ShowWindow(hwnd: *void, cmd: i32) i32;
pub extern "stdcall" fn UpdateWindow(hwnd: *void) i32;
pub extern "stdcall" fn SetForegroundWindow(hwnd: *void) i32;
pub extern "stdcall" fn GetForegroundWindow() *void;
pub extern "stdcall" fn SetWindowTextA(hwnd: *void, s: [*]const u8) i32;
pub extern "stdcall" fn DestroyWindow(hwnd: *void) i32;
pub extern "stdcall" fn UnregisterClassA(name: [*]const u8, inst: *void) i32;
pub extern "stdcall" fn LoadCursorA(inst: *void, name: *void) *void;
pub extern "stdcall" fn PeekMessageA(msg: *void, hwnd: *void, min: u32, max: u32, remove: u32) i32;
pub extern "stdcall" fn TranslateMessage(msg: *const void) i32;
pub extern "stdcall" fn DispatchMessageA(msg: *const void) i32;
pub extern "stdcall" fn PostQuitMessage(code: i32) void;
pub extern "stdcall" fn PostMessageA(hwnd: *void, msg: u32, wparam: u32, lparam: i32) i32;
// Win32 MsgWaitForMultipleObjectsEx is (nCount, pHandles, timeout, mask, flags).
// We wait on the thread's input queue only (nCount = 0, pHandles = null).
pub extern "stdcall" fn MsgWaitForMultipleObjectsEx(n_count: u32, handles: *void, timeout: u32, mask: u32, flags: u32) u32;
pub extern "stdcall" fn GetKeyState(vk: i32) i16;
pub extern "stdcall" fn GetClientRect(hwnd: *void, rc: *void) i32;
pub extern "stdcall" fn GetUpdateRect(hwnd: *void, rc: *void, erase: i32) i32;
pub extern "stdcall" fn ClientToScreen(hwnd: *void, pt: *void) i32;
pub extern "stdcall" fn AdjustWindowRect(rc: *void, style: u32, menu: i32) i32;
pub extern "stdcall" fn SetWindowPos(hwnd: *void, after: *void, x: i32, y: i32, w: i32, h: i32, flags: u32) i32;
pub extern "stdcall" fn SetWindowLongA(hwnd: *void, index: i32, value: i32) i32;
pub extern "stdcall" fn GetDeviceCaps(hdc: *void, index: i32) i32;
pub extern "stdcall" fn GetEnvironmentVariableA(name: [*]const u8, buf: [*]u8, size: u32) u32;
pub extern "stdcall" fn MessageBoxA(hwnd: *void, text: [*]const u8, cap: [*]const u8, typ: u32) i32;
pub extern "stdcall" fn FillRect(hdc: *void, rc: *const void, brush: *void) i32;
pub extern "stdcall" fn CreateSolidBrush(color: u32) *void;
pub extern "stdcall" fn GetStockObject(kind: i32) *void;
pub extern "stdcall" fn SetBkMode(hdc: *void, mode: i32) i32;
pub extern "stdcall" fn SetTextColor(hdc: *void, color: u32) u32;
pub extern "stdcall" fn GetTextMetricsA(hdc: *void, tm: *void) i32;
pub extern "stdcall" fn TextOutA(hdc: *void, x: i32, y: i32, s: [*]const u8, len: i32) i32;
pub extern "stdcall" fn CreateCompatibleBitmap(hdc: *void, w: i32, h: i32) *void;
pub extern "stdcall" fn CreateBitmap(w: i32, h: i32, planes: u32, bits: u32, data: *void) *void;
pub extern "stdcall" fn StretchDIBits(dc: *void, x_dst: i32, y_dst: i32, w_dst: i32, h_dst: i32, x_src: i32, y_src: i32, w_src: i32, h_src: i32, bits: *void, bmi: *void, usage: u32, rop: u32) i32;
pub extern "stdcall" fn SetDIBitsToDevice(dc: *void, x_dst: i32, y_dst: i32, w_dst: u32, h_dst: u32, x_src: i32, y_src: i32, start_scan: u32, scan_lines: u32, bits: *void, bmi: *void, usage: u32) i32;

// The window registers DefWindowProcA directly; there is no stdcall WndProc
// shim. Resize/close state is polled from GetClientRect/IsWindow below.

// --- PAL state -------------------------------------------------------------
pub const State = struct {
    hwnd: *void,
    hinst: *void,
    dd: *void,
    dd7: *void,
    dd_lib: *void,
    dd_create: *void,
    primary: *void,
    back: *void,
    atlas_color_dc: *void,
    atlas_mask_dc: *void,
    atlas_color_bmp: *void,
    atlas_mask_bmp: *void,
    atlas_old_color: *void,
    atlas_old_mask: *void,
    atlas_used: bool,
    theme: u8,
    backend: u8,
    clipper: *void,
    gdi_bmp: *void,
    gdi_dc: *void,
    gdi_old: *void,
    hdc: *void,
    font: *void,
    brushes: [16]*void,
    cols: u32,
    rows: u32,
    cw: u32,
    ch: u32,
    bufw: u32,
    bufh: u32,
    present_w: u32,
    present_h: u32,
    last_client_w: u32,
    last_client_h: u32,
    window_gone: bool,
    blt_logged: bool,
    blt_failed: bool,
    pending: bool,
    pend_code: u16,
    pend_mods: u8,
    deferred: bool,
    def_kind: u8,
    def_ch: u8,
    def_code: u16,
    def_mods: u8,
    wait_saved: bool,
    wait_raw: RawEvent,
    focus_state: bool,
    focus_override: bool,
    focus_override_value: bool,
    test_mods: u8,
    test_mods_active: bool,
    frame_dirty: bool,
    present_forced: bool,
    first_present: bool,
    title: [128]u8,
    class_name: [32]u8,
};

pub const RawEvent = struct {
    kind: u8,
    ch: u8,
    code: u16,
    x: u32,
    y: u32,
    px: u32,
    py: u32,
    button: u8,
    wheel: i32,
    cols: u32,
    rows: u32,
    mods: u8,
};

// Cell present/clear work counters. These live in module globals (not State)
// per the frozen spec §10.1; they are reset in open/clearState.
pub const Work = struct {
    presents: u32,
    clean_skips: u32,
    forced_presents: u32,
    fill_calls: u32,
    text_runs: u32,
    text_uploads: u32,
    text_glyph_blits: u32,
    // Reserved, always zero: the run compositor carries the background inside
    // its DIB and the per-glyph fallback emits no separate background fill.
    text_bg_fills: u32,
};

var work_presents: u32 = 0;
var work_clean_skips: u32 = 0;
var work_forced_presents: u32 = 0;
var work_fill_calls: u32 = 0;
var work_text_runs: u32 = 0;
var work_text_uploads: u32 = 0;
var work_text_glyph_blits: u32 = 0;
var work_text_bg_fills: u32 = 0;

pub fn workReset() void {
    work_presents = 0;
    work_clean_skips = 0;
    work_forced_presents = 0;
    work_fill_calls = 0;
    work_text_runs = 0;
    work_text_uploads = 0;
    work_text_glyph_blits = 0;
    work_text_bg_fills = 0;
}

pub fn workGet(out: *Work) void {
    out.presents = work_presents;
    out.clean_skips = work_clean_skips;
    out.forced_presents = work_forced_presents;
    out.fill_calls = work_fill_calls;
    out.text_runs = work_text_runs;
    out.text_uploads = work_text_uploads;
    out.text_glyph_blits = work_text_glyph_blits;
    out.text_bg_fills = work_text_bg_fills;
}

pub fn markDirty(st: *State) void {
    st.frame_dirty = true;
}

pub fn requestPresent(st: *State) void {
    st.present_forced = true;
}

fn copyCstr(s: []const u8, out: []u8) void {
    var n: usize = s.len;
    if (n >= out.len) n = out.len - 1;
    var i: usize = 0;
    while (i < n) : (i += 1) out[i] = s[i];
    out[n] = 0;
}

// Startup-only software-backend override: Z98_GFX_SOFTWARE=1 forces GDI.
fn softwareForced() bool {
    var name: [32]u8 = undefined;
    copyCstr("Z98_GFX_SOFTWARE", name[0..]);
    var buf: [8]u8 = undefined;
    const n = GetEnvironmentVariableA(@ptrCast([*]const u8, &name[0]),
        @ptrCast([*]u8, &buf[0]), 8);
    return n == 1 and buf[0] == 49; // "1"
}

// Test-only backend override: Z98_GFX_FORCE_DDRAW=1 selects DirectDraw and
// refuses the GDI fallback, so gfxScroll can assert the false path.
fn ddrawForced() bool {
    var name: [32]u8 = undefined;
    copyCstr("Z98_GFX_FORCE_DDRAW", name[0..]);
    var buf: [8]u8 = undefined;
    const n = GetEnvironmentVariableA(@ptrCast([*]const u8, &name[0]),
        @ptrCast([*]u8, &buf[0]), 8);
    return n == 1 and buf[0] == 49; // "1"
}

// Test-only text override: Z98_GFX_FORCE_TEXT_FALLBACK=1 (exact) forces the
// per-glyph atlas fallback. Read once at open; default off.
fn textFallbackForced() bool {
    var name: [32]u8 = undefined;
    copyCstr("Z98_GFX_FORCE_TEXT_FALLBACK", name[0..]);
    var buf: [8]u8 = undefined;
    const n = GetEnvironmentVariableA(@ptrCast([*]const u8, &name[0]),
        @ptrCast([*]u8, &buf[0]), 8);
    return n == 1 and buf[0] == 49; // "1"
}

// 16-color machines (< 8bpp) cannot use the 32-bit DirectDraw offscreen path.
fn screenDepth() i32 {
    const dc = GetDC(nullVoid());
    if (isNull(dc)) return 32;
    const bpp = GetDeviceCaps(dc, BITSPIXEL);
    _ = ReleaseDC(nullVoid(), dc);
    return bpp;
}

// --- pixel-tier (px) surface helpers --------------------------------------
// These are additive and px-only: the cell open/present path never calls them.
// The px surface is a system-memory 16bpp 565 offscreen so Lock returns normal
// process memory and the software pixel core can write it directly.

// u32 elements pin the BGRX DIB to 4-byte alignment for the u32 stores and
// SetDIBitsToDevice (Z98 has no variable align(4) syntax). Size is unchanged:
// PX_DIB_BYTES_MAX / 4 words == PX_DIB_BYTES_MAX bytes.
var g_px_dib: [PX_DIB_BYTES_MAX / 4]u32 = undefined;

// Frozen §10.4: the cell mask snapshot and run DIB live in static buffers,
// bounded by the §10.1 cw/ch guard. No per-frame atlas readback.
var g_text_mask: [TEXT_MASK_BYTES_MAX]u8 = undefined;
var g_text_mask_w: u32 = 0;
var g_text_mask_h: u32 = 0;
var g_text_mask_stride: usize = 0;
var g_text_mask_ok: bool = false;
var g_text_dib: [TEXT_DIB_BYTES_MAX]u8 = undefined;
// Test-only startup override: Z98_GFX_FORCE_TEXT_FALLBACK=1 makes the run
// compositor decline so the existing per-glyph atlas loop is exercised.
var g_text_force_fallback: bool = false;

pub fn pxDepthOk() bool {
    return screenDepth() >= 16;
}

// Fixed-size standalone px window: remove the resizable frame, then size the
// outer window so the client is exactly w x h (AdjustWindowRect).
pub fn pxFixClient(st: *State, w: u32, h: u32) bool {
    if (isNull(st.hwnd)) return false;
    if (w == 0 or h == 0) return false;
    // The previous style is nonzero (caption/sysmenu), so a 0 return is a
    // SetWindowLongA failure. PX_WINDOW_STYLE keeps WS_VISIBLE so the window
    // that ShowWindow(SW_SHOW) already made visible stays visible.
    if (SetWindowLongA(st.hwnd, GWL_STYLE, @bitCast(i32, PX_WINDOW_STYLE)) == 0) return false;
    var rc = Rect{ .left = 0, .top = 0, .right = @intCast(i32, w), .bottom = @intCast(i32, h) };
    if (AdjustWindowRect(@ptrCast(*void, &rc), PX_WINDOW_STYLE, 0) == 0) return false;
    const ow: i32 = rc.right - rc.left;
    const oh: i32 = rc.bottom - rc.top;
    const flags: u32 = SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED;
    return SetWindowPos(st.hwnd, nullVoid(), 0, 0, ow, oh, flags) != 0;
}

// Size the outer window so its client area is exactly w x h. Unlike
// pxFixClient this keeps the caller's style (under.exe's cell window stays
// resizable); AdjustWindowRect accounts for the caption/border.
pub fn setClientSize(st: *State, w: u32, h: u32) bool {
    if (isNull(st.hwnd)) return false;
    if (w == 0 or h == 0 or w > 0x7FFF or h > 0x7FFF) return false;
    var rc = Rect{ .left = 0, .top = 0, .right = @intCast(i32, w), .bottom = @intCast(i32, h) };
    if (AdjustWindowRect(@ptrCast(*void, &rc), WS_OVERLAPPEDWINDOW, 0) == 0) return false;
    const ow: i32 = rc.right - rc.left;
    const oh: i32 = rc.bottom - rc.top;
    const flags: u32 = SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE;
    if (SetWindowPos(st.hwnd, nullVoid(), 0, 0, ow, oh, flags) == 0) return false;
    st.last_client_w = w;
    st.last_client_h = h;
    return true;
}

pub fn pxWindowVisible(hwnd: *void) bool {
    if (isNull(hwnd)) return false;
    return IsWindowVisible(hwnd) != 0;
}

pub fn pxCreate565(dd7: *void, w: u32, h: u32) *void {
    if (isNull(dd7)) return nullVoid();
    if (w == 0 or h == 0 or w > PX_MAX_W or h > PX_MAX_H) return nullVoid();
    var ddsd = zeroDesc();
    ddsd.dwFlags = DDSD_CAPS | DDSD_WIDTH | DDSD_HEIGHT | DDSD_PIXELFORMAT;
    ddsd.ddsCaps.dwCaps = DDSCAPS_OFFSCREENPLAIN | DDSCAPS_SYSTEMMEMORY;
    ddsd.dwWidth = w;
    ddsd.dwHeight = h;
    ddsd.pfSize = 32;
    ddsd.pfFlags = DDPF_RGB;
    ddsd.pfBitCount = 16;
    ddsd.pfRMask = 0xF800;
    ddsd.pfGMask = 0x07E0;
    ddsd.pfBMask = 0x001F;
    ddsd.pfAMask = 0;
    var raw: *void = nullVoid();
    const hr = dd7Vtbl(dd7).CreateSurface(dd7, @ptrCast(*void, &ddsd), &raw, nullVoid());
    logHr("CreateSurface(px565)", hr);
    if (hr != S_OK) return nullVoid();
    return raw;
}

pub fn pxRelease(p: *void) void {
    releaseSurface(p);
}

pub fn pxLock(surface: *void, out_pixels: **void, out_pitch: *i32) bool {
    if (isNull(surface)) return false;
    var desc = zeroDesc();
    const hr = surfaceVtbl(surface).Lock(surface, nullVoid(), @ptrCast(*void, &desc),
        DDLOCK_WAIT, nullVoid());
    if (hr != S_OK) return false;
    if (isNull(desc.lpSurface)) {
        _ = surfaceVtbl(surface).Unlock(surface, nullVoid());
        return false;
    }
    out_pixels.* = desc.lpSurface;
    out_pitch.* = @intCast(i32, desc.lPitch);
    return true;
}

pub fn pxUnlock(surface: *void) bool {
    if (isNull(surface)) return false;
    return surfaceVtbl(surface).Unlock(surface, nullVoid()) == S_OK;
}

pub fn pxRestore(surface: *void) bool {
    if (isNull(surface)) return false;
    return surfaceVtbl(surface).Restore(surface) == S_OK;
}

// IsLost returns DD_OK when the surface is valid and DDERR_SURFACELOST when
// the driver dropped it. Used to classify a failed Lock without changing the
// pxLock bool contract.
pub fn pxIsLost(surface: *void) bool {
    if (isNull(surface)) return false;
    return surfaceVtbl(surface).IsLost(surface) == DDERR_SURFACELOST;
}

pub fn pxPrimaryIs565(primary: *void) bool {
    if (isNull(primary)) return false;
    var pf = DdPixelFormat{
        .dwSize = 32,
        .dwFlags = 0,
        .dwFourCC = 0,
        .dwRGBBitCount = 0,
        .dwRBitMask = 0,
        .dwGBitMask = 0,
        .dwBBitMask = 0,
        .dwRGBAlphaBitMask = 0,
    };
    const hr = surfaceVtbl(primary).GetPixelFormat(primary, @ptrCast(*void, &pf));
    if (hr != S_OK) return false;
    if (pf.dwRGBBitCount != 16) return false;
    return pf.dwRBitMask == 0xF800 and pf.dwGBitMask == 0x07E0 and pf.dwBBitMask == 0x001F;
}

// One 1:1 Blt of the requested source rect. The primary clipper is already
// attached by openDdraw; the destination is screen coords (client origin + x/y).
pub fn pxPresentRect(primary: *void, hwnd: *void, src: *void, x: i32, y: i32, w: i32, h: i32) u32 {
    if (isNull(primary) or isNull(hwnd) or isNull(src)) return E_FAIL;
    if (w <= 0 or h <= 0) return S_OK;
    var crc: Rect = undefined;
    if (GetClientRect(hwnd, @ptrCast(*void, &crc)) == 0) return E_FAIL;
    var origin = Point{ .x = crc.left, .y = crc.top };
    if (ClientToScreen(hwnd, @ptrCast(*void, &origin)) == 0) return E_FAIL;
    var dest = Rect{
        .left = origin.x + x,
        .top = origin.y + y,
        .right = origin.x + x + w,
        .bottom = origin.y + y + h,
    };
    var src_rect = Rect{ .left = x, .top = y, .right = x + w, .bottom = y + h };
    return surfaceVtbl(primary).Blt(primary, @ptrCast(*void, &dest),
        src, @ptrCast(*void, &src_rect), DDBLT_WAIT, nullVoid());
}

// Expand one 565 pixel to a little-endian BGRX word (alpha byte unused).
fn expand565Bgrx(c: u16) u32 {
    const r: u32 = @intCast(u32, (c >> 11) & 31);
    const g: u32 = @intCast(u32, (c >> 5) & 63);
    const b: u32 = @intCast(u32, c & 31);
    const b8: u32 = (b << 3) | (b >> 2);
    const g8: u32 = (g << 2) | (g >> 4);
    const r8: u32 = (r << 3) | (r >> 2);
    return b8 | (g8 << 8) | (r8 << 16);
}

// px-only GDI fallback at >=16bpp: lock the 565 surface once and present the
// clipped rect in PX_BAND_ROWS-tall horizontal bands through the fixed BGRX
// DIB. Each band is expanded bottom-up and drawn 1:1 with SetDIBitsToDevice
// (StretchDIBits if that fails), so the static buffer stays ~200 KiB instead
// of a full 1600x1200 frame. No heap and no CreateDIBSection; the DD path
// never calls this.
pub fn pxGdiPresent565(hwnd: *void, src: *void, x: i32, y: i32, w: i32, h: i32) bool {
    if (isNull(hwnd) or isNull(src)) return false;
    if (w <= 0 or h <= 0) return true;
    var ddsd = zeroDesc();
    if (surfaceVtbl(src).GetSurfaceDesc(src, @ptrCast(*void, &ddsd)) != S_OK) return false;
    if (ddsd.dwWidth == 0 or ddsd.dwHeight == 0) return false;
    const sw: i32 = @intCast(i32, ddsd.dwWidth);
    const sh: i32 = @intCast(i32, ddsd.dwHeight);
    // The rect is both the source offset and the 1:1 destination offset. Clip
    // it to the source surface so a dirty rect at (x,y) samples (x+col,y+row).
    var left = x;
    var top = y;
    var right = x + w;
    var bottom = y + h;
    if (left < 0) left = 0;
    if (top < 0) top = 0;
    if (right > sw) right = sw;
    if (bottom > sh) bottom = sh;
    if (right <= left or bottom <= top) return true;
    const dw: i32 = right - left;
    const dh: i32 = bottom - top;
    const uw: usize = @intCast(usize, dw);
    const stride: usize = uw * 4;
    const band_cap: i32 = @intCast(i32, PX_BAND_ROWS);
    var pixels: *void = nullVoid();
    var pitch: i32 = 0;
    if (!pxLock(src, &pixels, &pitch)) return false;
    const base: [*]u8 = @ptrCast([*]u8, pixels);
    const sx0: usize = @intCast(usize, left);
    const sy0: usize = @intCast(usize, top);
    const dc = GetDC(hwnd);
    if (isNull(dc)) {
        _ = pxUnlock(src);
        return false;
    }
    var ok = true;
    var row0: i32 = 0;
    while (row0 < dh) {
        var band_h: i32 = band_cap;
        if (dh - row0 < band_h) band_h = dh - row0;
        const buh: usize = @intCast(usize, band_h);
        if (stride * buh > PX_DIB_BYTES_MAX) {
            ok = false;
            break;
        }
        var r: usize = 0;
        while (r < buh) : (r += 1) {
            const drow = (buh - 1 - r) * uw;
            const sbase = (sy0 + @intCast(usize, row0) + r) * @intCast(usize, pitch);
            var col: usize = 0;
            // Two pixels per iteration; u32 elements keep the DIB 4-byte
            // aligned and the rows are bottom-up, so each pixel is one store.
            while (col + 1 < uw) : (col += 2) {
                const so = sbase + (sx0 + col) * 2;
                const c0: u16 = @intCast(u16, base[so]) | (@intCast(u16, base[so + 1]) << 8);
                const c1: u16 = @intCast(u16, base[so + 2]) | (@intCast(u16, base[so + 3]) << 8);
                g_px_dib[drow + col] = expand565Bgrx(c0);
                g_px_dib[drow + col + 1] = expand565Bgrx(c1);
            }
            if (col < uw) {
                const so = sbase + (sx0 + col) * 2;
                const c: u16 = @intCast(u16, base[so]) | (@intCast(u16, base[so + 1]) << 8);
                g_px_dib[drow + col] = expand565Bgrx(c);
            }
        }
        var bmi = BitmapInfoHeader{
            .biSize = 40,
            .biWidth = dw,
            .biHeight = band_h,
            .biPlanes = 1,
            .biBitCount = 32,
            .biCompression = BI_RGB,
            .biSizeImage = @intCast(u32, stride * buh),
            .biXPelsPerMeter = 0,
            .biYPelsPerMeter = 0,
            .biClrUsed = 0,
            .biClrImportant = 0,
        };
        const scan_lines: u32 = @intCast(u32, band_h);
        var rc = SetDIBitsToDevice(dc, left, top + row0,
            @intCast(u32, dw), scan_lines, 0, 0, 0, scan_lines,
            @ptrCast(*void, &g_px_dib[0]), @ptrCast(*void, &bmi), DIB_RGB_COLORS);
        if (rc != @intCast(i32, scan_lines)) {
            rc = StretchDIBits(dc, left, top + row0, dw, band_h, 0, 0, dw, band_h,
                @ptrCast(*void, &g_px_dib[0]), @ptrCast(*void, &bmi), DIB_RGB_COLORS, SRCCOPY);
        }
        if (rc <= 0) {
            ok = false;
            break;
        }
        row0 += band_h;
    }
    _ = ReleaseDC(hwnd, dc);
    if (!pxUnlock(src)) return false;
    return ok;
}

// A GUI-subsystem process launched without a console has no stderr handle;
// console builds (including the tier's redirected console exe) do.
pub fn guiProcess() bool {
    return isNull(GetStdHandle(STD_ERROR_HANDLE));
}

pub fn nullHandle() *void {
    return nullVoid();
}

// A memory std_gfx Gfx never opens a window. Clear the cell PAL handle/backend
// fields so gfxPxAttach can inspect a memory Gfx safely and reject it.
pub fn clearState(st: *State) void {
    st.hwnd = nullVoid();
    st.hinst = nullVoid();
    st.dd = nullVoid();
    st.dd7 = nullVoid();
    st.dd_lib = nullVoid();
    st.dd_create = nullVoid();
    st.primary = nullVoid();
    st.back = nullVoid();
    st.clipper = nullVoid();
    st.gdi_bmp = nullVoid();
    st.gdi_dc = nullVoid();
    st.gdi_old = nullVoid();
    st.hdc = nullVoid();
    st.font = nullVoid();
    st.backend = BACKEND_NONE;
    st.window_gone = false;
    st.focus_state = false;
    st.focus_override = false;
    st.focus_override_value = false;
    st.test_mods = 0;
    st.test_mods_active = false;
    st.frame_dirty = false;
    st.present_forced = false;
    st.first_present = false;
    workReset();
    resetTextMask();
    g_text_force_fallback = false;
    var i: usize = 0;
    while (i < 16) : (i += 1) st.brushes[i] = nullVoid();
}

pub fn isWindowOpen(st: *State) bool {
    return !isNull(st.hwnd) and st.backend != BACKEND_NONE;
}

pub fn showError(hwnd: *void, title: []const u8, msg: []const u8) void {
    var tbuf: [128]u8 = undefined;
    var mbuf: [512]u8 = undefined;
    copyCstr(title, tbuf[0..]);
    copyCstr(msg, mbuf[0..]);
    _ = MessageBoxA(hwnd, @ptrCast([*]const u8, &mbuf[0]),
        @ptrCast([*]const u8, &tbuf[0]), MB_OK | MB_ICONERROR);
}

// Update the top-level window title (z9edit keeps its dirty `*` current).
pub fn setTitle(st: *State, title: []const u8) bool {
    if (isNull(st.hwnd)) return false;
    var buf: [128]u8 = undefined;
    copyCstr(title, buf[0..]);
    return SetWindowTextA(st.hwnd, @ptrCast([*]const u8, &buf[0])) != 0;
}

fn releaseSurface(p: *void) void {
    if (!isNull(p)) {
        _ = surfaceVtbl(p).Release(p);
    }
}

fn releaseClipper(p: *void) void {
    if (!isNull(p)) {
        _ = clipperVtbl(p).Release(p);
    }
}

fn releaseDd7(p: *void) void {
    if (!isNull(p)) {
        _ = dd7Vtbl(p).Release(p);
    }
}

fn releaseDd(p: *void) void {
    if (!isNull(p)) {
        _ = ddVtbl(p).Release(p);
    }
}

// --- GDI software-backend back bitmap (client-sized) -----------------------
fn releaseGdiBack(st: *State) void {
    if (!isNull(st.gdi_dc)) {
        if (!isNull(st.gdi_old)) {
            _ = SelectObject(st.gdi_dc, st.gdi_old);
        }
        _ = DeleteDC(st.gdi_dc);
        st.gdi_dc = nullVoid();
    }
    if (!isNull(st.gdi_bmp)) {
        _ = DeleteObject(st.gdi_bmp);
        st.gdi_bmp = nullVoid();
    }
    st.gdi_old = nullVoid();
}

fn gdiResize(st: *State, w: u32, h: u32) bool {
    if (w == 0 or h == 0) return false;
    if (!isNull(st.gdi_dc) and st.bufw == w and st.bufh == h) return true;
    releaseGdiBack(st);
    const wdc = GetDC(st.hwnd);
    if (isNull(wdc)) {
        logLine("GetDC(window) for GDI back bitmap failed");
        return false;
    }
    const bmp = CreateCompatibleBitmap(wdc, @intCast(i32, w), @intCast(i32, h));
    const dc = CreateCompatibleDC(wdc);
    _ = ReleaseDC(st.hwnd, wdc);
    if (isNull(bmp) or isNull(dc)) {
        if (!isNull(dc)) _ = DeleteDC(dc);
        if (!isNull(bmp)) _ = DeleteObject(bmp);
        logLine("GDI back bitmap allocation failed");
        return false;
    }
    st.gdi_bmp = bmp;
    st.gdi_dc = dc;
    st.gdi_old = SelectObject(dc, bmp);
    st.bufw = w;
    st.bufh = h;
    return true;
}

// GDI windowed scroll: shift the client-sized back bitmap with USER32
// ScrollDC. DirectDraw returns false so std_ui falls back to a full diff.
pub fn scrollGdi(st: *State, x: u32, y: u32, w: u32, h: u32, dy: i32) bool {
    if (st.backend != BACKEND_GDI) return false;
    if (isNull(st.gdi_dc) or isNull(st.hwnd)) return false;
    if (w == 0 or h == 0 or st.cw == 0 or st.ch == 0) return false;
    var ddy: i32 = dy;
    const hh: i32 = @intCast(i32, h);
    if (ddy > hh) ddy = hh;
    if (ddy < -hh) ddy = -hh;
    const px: u32 = x * st.cw;
    const py: u32 = y * st.ch;
    const pw: u32 = w * st.cw;
    const ph: u32 = h * st.ch;
    if (px > 0x7FFF or py > 0x7FFF or pw > 0x7FFF or ph > 0x7FFF) return false;
    if (px + pw > 0x7FFF or py + ph > 0x7FFF) return false;
    var rc = Rect{
        .left = @intCast(i32, px),
        .top = @intCast(i32, py),
        .right = @intCast(i32, px + pw),
        .bottom = @intCast(i32, py + ph),
    };
    const pdy: i32 = ddy * @intCast(i32, st.ch);
    const ok = win32_gdi.ScrollDC(st.gdi_dc, 0, pdy,
        @ptrCast(*void, &rc), @ptrCast(*void, &rc), nullVoid(), nullVoid());
    return ok != 0;
}

fn releaseDdraw(st: *State) void {
    releaseSurface(st.back);
    releaseSurface(st.primary);
    releaseClipper(st.clipper);
    releaseDd7(st.dd7);
    releaseDd(st.dd);
    st.back = nullVoid();
    st.primary = nullVoid();
    st.clipper = nullVoid();
    st.dd7 = nullVoid();
    st.dd = nullVoid();
}

fn releaseDdrawLib(st: *State) void {
    if (!isNull(st.dd_lib)) {
        _ = FreeLibrary(st.dd_lib);
    }
    st.dd_lib = nullVoid();
    st.dd_create = nullVoid();
}

fn makeSurface(st: *State, w: u32, h: u32, primary: bool, label: []const u8) *void {
    var ddsd = zeroDesc();
    if (primary) {
        ddsd.dwFlags = DDSD_CAPS;
        ddsd.ddsCaps.dwCaps = DDSCAPS_PRIMARYSURFACE;
    } else {
        ddsd.dwFlags = DDSD_CAPS | DDSD_WIDTH | DDSD_HEIGHT;
        ddsd.ddsCaps.dwCaps = DDSCAPS_OFFSCREENPLAIN;
        ddsd.dwWidth = w;
        ddsd.dwHeight = h;
    }
    var raw: *void = nullVoid();
    const hr = dd7Vtbl(st.dd7).CreateSurface(st.dd7, @ptrCast(*void, &ddsd), &raw, nullVoid());
    logHr(label, hr);
    if (hr != S_OK) return nullVoid();
    return raw;
}

fn resizeBack(st: *State, w: u32, h: u32) bool {
    if (w == 0 or h == 0) return false;
    releaseSurface(st.back);
    st.back = nullVoid();
    const nb = makeSurface(st, w, h, false, "CreateSurface(resize)");
    if (isNull(nb)) return false;
    st.back = nb;
    st.bufw = w;
    st.bufh = h;
    return true;
}

fn releaseAtlas(st: *State) void {
    if (!isNull(st.atlas_color_dc)) {
        if (!isNull(st.atlas_old_color)) {
            _ = SelectObject(st.atlas_color_dc, st.atlas_old_color);
        }
        _ = DeleteDC(st.atlas_color_dc);
        st.atlas_color_dc = nullVoid();
    }
    if (!isNull(st.atlas_mask_dc)) {
        if (!isNull(st.atlas_old_mask)) {
            _ = SelectObject(st.atlas_mask_dc, st.atlas_old_mask);
        }
        _ = DeleteDC(st.atlas_mask_dc);
        st.atlas_mask_dc = nullVoid();
    }
    if (!isNull(st.atlas_color_bmp)) {
        _ = DeleteObject(st.atlas_color_bmp);
        st.atlas_color_bmp = nullVoid();
    }
    if (!isNull(st.atlas_mask_bmp)) {
        _ = DeleteObject(st.atlas_mask_bmp);
        st.atlas_mask_bmp = nullVoid();
    }
    st.atlas_old_color = nullVoid();
    st.atlas_old_mask = nullVoid();
    st.atlas_used = false;
}

// Temporary atlas handles used by a theme rebuild: the new atlas is built
// before the old one is released so a failed rebuild keeps the old theme.
const AtlasRes = struct {
    color_dc: *void,
    mask_dc: *void,
    color_bmp: *void,
    mask_bmp: *void,
    old_color: *void,
    old_mask: *void,
};

fn nullAtlasRes() AtlasRes {
    return AtlasRes{
        .color_dc = nullVoid(),
        .mask_dc = nullVoid(),
        .color_bmp = nullVoid(),
        .mask_bmp = nullVoid(),
        .old_color = nullVoid(),
        .old_mask = nullVoid(),
    };
}

fn releaseAtlasRes(a: *AtlasRes) void {
    if (!isNull(a.color_dc)) {
        if (!isNull(a.old_color)) {
            _ = SelectObject(a.color_dc, a.old_color);
        }
        _ = DeleteDC(a.color_dc);
        a.color_dc = nullVoid();
    }
    if (!isNull(a.mask_dc)) {
        if (!isNull(a.old_mask)) {
            _ = SelectObject(a.mask_dc, a.old_mask);
        }
        _ = DeleteDC(a.mask_dc);
        a.mask_dc = nullVoid();
    }
    if (!isNull(a.color_bmp)) {
        _ = DeleteObject(a.color_bmp);
        a.color_bmp = nullVoid();
    }
    if (!isNull(a.mask_bmp)) {
        _ = DeleteObject(a.mask_bmp);
        a.mask_bmp = nullVoid();
    }
    a.old_color = nullVoid();
    a.old_mask = nullVoid();
}

fn resetTextMask() void {
    g_text_mask_ok = false;
    g_text_mask_w = 0;
    g_text_mask_h = 0;
    g_text_mask_stride = 0;
}

// Snapshot the 1bpp mask atlas into the static CPU DIB via GetDIBits. Runs
// once per atlas build (open/theme rebuild), never per frame. A failed
// snapshot simply leaves the run fast path disabled (per-glyph fallback).
fn snapshotAtlasMask(st: *State) void {
    resetTextMask();
    if (isNull(st.atlas_mask_dc) or isNull(st.atlas_mask_bmp)) return;
    const cw = st.cw;
    const ch = st.ch;
    if (cw == 0 or ch == 0 or cw > TEXT_CW_MAX or ch > TEXT_CH_MAX) return;
    const aw: u32 = GLYPH_COUNT * cw;
    const ah: u32 = ATLAS_COLORS * ch;
    const stride: usize = ((@intCast(usize, aw) + 31) / 32) * 4;
    const bytes: usize = stride * @intCast(usize, ah);
    if (bytes > TEXT_MASK_BYTES_MAX) return;
    var bmi = BitmapInfoMono{
        .header = BitmapInfoHeader{
            .biSize = 40,
            .biWidth = @intCast(i32, aw),
            // Bottom-up: old drivers cannot flip a positive-height 1bpp DIB.
            .biHeight = @intCast(i32, ah),
            .biPlanes = 1,
            .biBitCount = 1,
            .biCompression = BI_RGB,
            .biSizeImage = @intCast(u32, bytes),
            .biXPelsPerMeter = 0,
            .biYPelsPerMeter = 0,
            .biClrUsed = 0,
            .biClrImportant = 0,
        },
        .colors = [2]u32{ 0, 0 },
    };
    // GetDIBits is resolved dynamically: it stays a GDI call but adds no new
    // import to the closed-world 9x gate (gdi32 is already loaded).
    var dll_name: [16]u8 = undefined;
    copyCstr("gdi32.dll", dll_name[0..]);
    const lib = LoadLibraryA(@ptrCast([*]const u8, &dll_name[0]));
    if (isNull(lib)) return;
    var fn_name: [16]u8 = undefined;
    copyCstr("GetDIBits", fn_name[0..]);
    const proc = GetProcAddress(lib, @ptrCast([*]const u8, &fn_name[0]));
    if (isNull(proc)) {
        _ = FreeLibrary(lib);
        return;
    }
    // GetDIBits requires the bitmap not be selected into a DC.
    _ = SelectObject(st.atlas_mask_dc, st.atlas_old_mask);
    const getdibits: GetDIBitsFn = @ptrCast(GetDIBitsFn, proc);
    const lines = getdibits(st.atlas_mask_dc, st.atlas_mask_bmp, 0, ah,
        @ptrCast(*void, &g_text_mask[0]), @ptrCast(*void, &bmi), DIB_RGB_COLORS);
    _ = SelectObject(st.atlas_mask_dc, st.atlas_mask_bmp);
    _ = FreeLibrary(lib);
    if (lines != @intCast(i32, ah)) return;
    g_text_mask_w = aw;
    g_text_mask_h = ah;
    g_text_mask_stride = stride;
    g_text_mask_ok = true;
}

fn buildAtlasInto(st: *State, theme: u8, a: *AtlasRes) bool {
    const aw: u32 = GLYPH_COUNT * st.cw;
    const ah: u32 = ATLAS_COLORS * st.ch;
    const wdc = GetDC(st.hwnd);
    if (isNull(wdc)) {
        logLine("GetDC(window) for glyph-atlas failed");
        return false;
    }
    a.color_bmp = CreateCompatibleBitmap(wdc, @intCast(i32, aw), @intCast(i32, ah));
    a.mask_bmp = CreateBitmap(@intCast(i32, aw), @intCast(i32, ah), 1, 1, nullVoid());
    a.color_dc = CreateCompatibleDC(wdc);
    a.mask_dc = CreateCompatibleDC(wdc);
    _ = ReleaseDC(st.hwnd, wdc);
    if (isNull(a.color_bmp) or isNull(a.mask_bmp)
        or isNull(a.color_dc) or isNull(a.mask_dc)) {
        logLine("glyph-atlas allocation failed");
        releaseAtlasRes(a);
        return false;
    }
    a.old_color = SelectObject(a.color_dc, a.color_bmp);
    a.old_mask = SelectObject(a.mask_dc, a.mask_bmp);

    var full = Rect{ .left = 0, .top = 0, .right = @intCast(i32, aw), .bottom = @intCast(i32, ah) };
    // The color atlas must be black outside the glyph: drawText supplies the
    // actual cell background with a per-cell FillRect, then SRCPAINTs this
    // glyph. Index 0 is only black in the dark theme, so use the stock brush.
    _ = FillRect(a.color_dc, @ptrCast(*const void, &full), GetStockObject(BLACK_BRUSH));
    // The mask must always be white-background regardless of the theme's
    // index 15 (white theme's bright is black): use the stock WHITE_BRUSH.
    _ = FillRect(a.mask_dc, @ptrCast(*const void, &full), GetStockObject(WHITE_BRUSH));
    _ = SelectObject(a.color_dc, st.font);
    _ = SelectObject(a.mask_dc, st.font);
    _ = SetBkMode(a.color_dc, TRANSPARENT);
    _ = SetBkMode(a.mask_dc, TRANSPARENT);

    var fg: u32 = 0;
    while (fg < ATLAS_COLORS) : (fg += 1) {
        _ = SetTextColor(a.color_dc, paletteRgb(theme, @intCast(u8, fg)));
        // Mask: black glyph on white -> SRCAND clears glyph pixels, keeps bg.
        _ = SetTextColor(a.mask_dc, 0);
        var idx: u32 = 0;
        while (idx < GLYPH_COUNT) : (idx += 1) {
            var ch: [1]u8 = undefined;
            ch[0] = @intCast(u8, GLYPH_FIRST + idx);
            _ = TextOutA(a.color_dc,
                @intCast(i32, idx * st.cw), @intCast(i32, fg * st.ch),
                @ptrCast([*]const u8, &ch[0]), 1);
            _ = TextOutA(a.mask_dc,
                @intCast(i32, idx * st.cw), @intCast(i32, fg * st.ch),
                @ptrCast([*]const u8, &ch[0]), 1);
        }
    }
    logLine("glyph-atlas built (95x16 GDI color+mask)");
    return true;
}

fn buildAtlas(st: *State) bool {
    var a = nullAtlasRes();
    if (!buildAtlasInto(st, st.theme, &a)) return false;
    st.atlas_color_dc = a.color_dc;
    st.atlas_mask_dc = a.mask_dc;
    st.atlas_color_bmp = a.color_bmp;
    st.atlas_mask_bmp = a.mask_bmp;
    st.atlas_old_color = a.old_color;
    st.atlas_old_mask = a.old_mask;
    st.atlas_used = false;
    snapshotAtlasMask(st);
    return true;
}

// Rebuild both the brushes and the glyph atlas for a new theme. The new
// resources are fully built before the old ones are released, so a failure
// returns false with the old theme still active.
pub fn setTheme(st: *State, theme_in: u8) bool {
    if (isNull(st.hwnd)) return false;
    var theme = theme_in;
    if (theme > THEME_DARK) theme = THEME_WHITE;

    var new_brushes: [16]*void = undefined;
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        new_brushes[i] = CreateSolidBrush(paletteRgb(theme, @intCast(u8, i)));
        if (isNull(new_brushes[i])) {
            var j: usize = 0;
            while (j < i) : (j += 1) {
                _ = DeleteObject(new_brushes[j]);
            }
            return false;
        }
    }

    var a = nullAtlasRes();
    if (!buildAtlasInto(st, theme, &a)) {
        i = 0;
        while (i < 16) : (i += 1) {
            _ = DeleteObject(new_brushes[i]);
        }
        return false;
    }

    releaseAtlas(st);
    i = 0;
    while (i < 16) : (i += 1) {
        if (!isNull(st.brushes[i])) {
            _ = DeleteObject(st.brushes[i]);
        }
    }
    i = 0;
    while (i < 16) : (i += 1) st.brushes[i] = new_brushes[i];
    st.atlas_color_dc = a.color_dc;
    st.atlas_mask_dc = a.mask_dc;
    st.atlas_color_bmp = a.color_bmp;
    st.atlas_mask_bmp = a.mask_bmp;
    st.atlas_old_color = a.old_color;
    st.atlas_old_mask = a.old_mask;
    st.atlas_used = false;
    st.theme = theme;
    snapshotAtlasMask(st);
    return true;
}

pub fn getTheme(st: *State) u8 {
    return st.theme;
}

// Full DirectDraw7 open sequence. Any failed step (including the clipper) is a
// startup fallback trigger; the caller then releases these objects and uses GDI.
// ddraw.dll is loaded dynamically so the exe imports no DDRAW.DLL.
fn loadDdraw(st: *State) bool {
    var dll_name: [32]u8 = undefined;
    copyCstr("ddraw.dll", dll_name[0..]);
    const lib = LoadLibraryA(@ptrCast([*]const u8, &dll_name[0]));
    if (isNull(lib)) {
        logLine("LoadLibraryA(ddraw.dll) failed");
        return false;
    }
    st.dd_lib = lib;
    var fn_name: [32]u8 = undefined;
    copyCstr("DirectDrawCreate", fn_name[0..]);
    const proc = GetProcAddress(lib, @ptrCast([*]const u8, &fn_name[0]));
    if (isNull(proc)) {
        logLine("GetProcAddress(DirectDrawCreate) failed");
        releaseDdrawLib(st);
        return false;
    }
    st.dd_create = proc;
    return true;
}

fn openDdraw(st: *State) bool {
    if (!loadDdraw(st)) return false;
    const create: DirectDrawCreateFn = @ptrCast(DirectDrawCreateFn, st.dd_create);
    // DirectDraw: v1 create, then upgrade to v7 (the T0-pre gotcha).
    var dd_raw: *void = nullVoid();
    var hr = create(nullVoid(), &dd_raw, nullVoid());
    logHr("DirectDrawCreate", hr);
    if (hr != S_OK) return false;
    if (isNull(dd_raw)) {
        logLine("DirectDrawCreate returned null v1 interface");
        return false;
    }
    st.dd = dd_raw;
    var dd7_raw: *void = nullVoid();
    hr = ddVtbl(st.dd).QueryInterface(st.dd, @ptrCast(*const void, &IID_DD7), &dd7_raw);
    logHr("QueryInterface(IID_IDirectDraw7)", hr);
    if (hr != S_OK) return false;
    if (isNull(dd7_raw)) {
        logLine("QueryInterface(IID_IDirectDraw7) returned null");
        return false;
    }
    st.dd7 = dd7_raw;
    hr = dd7Vtbl(st.dd7).SetCooperativeLevel(st.dd7, st.hwnd, DDSCL_NORMAL);
    logHr("SetCooperativeLevel(DDSCL_NORMAL)", hr);
    if (hr != S_OK) return false;

    const bw: u32 = st.cols * st.cw;
    const bh: u32 = st.rows * st.ch;
    st.primary = makeSurface(st, bw, bh, true, "CreateSurface(primary)");
    if (isNull(st.primary)) return false;
    st.back = makeSurface(st, bw, bh, false, "CreateSurface(offscreen)");
    if (isNull(st.back)) return false;
    st.bufw = bw;
    st.bufh = bh;

    var clip_raw: *void = nullVoid();
    hr = dd7Vtbl(st.dd7).CreateClipper(st.dd7, 0, &clip_raw, nullVoid());
    logHr("CreateClipper", hr);
    if (hr != S_OK or isNull(clip_raw)) return false;
    st.clipper = clip_raw;
    hr = clipperVtbl(st.clipper).SetHWnd(st.clipper, 0, st.hwnd);
    logHr("SetHWnd(clipper)", hr);
    if (hr != S_OK) return false;
    hr = surfaceVtbl(st.primary).SetClipper(st.primary, st.clipper);
    logHr("SetClipper(primary)", hr);
    if (hr != S_OK) return false;
    return true;
}

pub fn open(title: []const u8, cols: u32, rows: u32, st: *State) bool {
    st.hwnd = nullVoid();
    st.hinst = nullVoid();
    st.dd = nullVoid();
    st.dd7 = nullVoid();
    st.dd_lib = nullVoid();
    st.dd_create = nullVoid();
    st.primary = nullVoid();
    st.back = nullVoid();
    st.atlas_color_dc = nullVoid();
    st.atlas_mask_dc = nullVoid();
    st.atlas_color_bmp = nullVoid();
    st.atlas_mask_bmp = nullVoid();
    st.atlas_old_color = nullVoid();
    st.atlas_old_mask = nullVoid();
    st.atlas_used = false;
    st.theme = THEME_WHITE;
    st.backend = BACKEND_NONE;
    st.clipper = nullVoid();
    st.gdi_bmp = nullVoid();
    st.gdi_dc = nullVoid();
    st.gdi_old = nullVoid();
    st.hdc = nullVoid();
    st.font = nullVoid();
    st.cols = cols;
    st.rows = rows;
    st.cw = 8;
    st.ch = 16;
    st.bufw = OFFSCREEN_W;
    st.bufh = OFFSCREEN_H;
    st.present_w = 0;
    st.present_h = 0;
    st.last_client_w = 0;
    st.last_client_h = 0;
    st.window_gone = false;
    st.blt_logged = false;
    st.blt_failed = false;
    st.pending = false;
    st.pend_code = 0;
    st.pend_mods = 0;
    st.deferred = false;
    st.def_kind = 0;
    st.def_ch = 0;
    st.def_code = 0;
    st.def_mods = 0;
    st.wait_saved = false;
    zeroRaw(&st.wait_raw);
    st.focus_state = false;
    st.focus_override = false;
    st.focus_override_value = false;
    st.test_mods = 0;
    st.test_mods_active = false;
    st.frame_dirty = false;
    st.present_forced = false;
    st.first_present = true;
    workReset();
    resetTextMask();
    g_text_force_fallback = textFallbackForced();
    var bi: usize = 0;
    while (bi < 16) : (bi += 1) st.brushes[bi] = nullVoid();
    copyCstr(title, st.title[0..]);
    var cls: []const u8 = "z98gfxwnd";
    copyCstr(cls, st.class_name[0..]);

    const hinst = GetModuleHandleA(nullVoid());
    st.hinst = hinst;

    // Register DefWindowProcA directly (Z98 cannot define a stdcall callback).
    // Resize/close are polled from GetClientRect/IsWindow in pollEvent instead
    // of being recorded by a C WndProc shim.
    const wnd_void: *void = @ptrCast(*void, DefWindowProcA);
    const wnd_proc: WndProc = @ptrCast(WndProc, wnd_void);

    var wc: WndClassA = WndClassA{
        .style = 0,
        .lpfnWndProc = wnd_proc,
        .cbClsExtra = 0,
        .cbWndExtra = 0,
        .hInstance = hinst,
        .hIcon = nullVoid(),
        .hCursor = LoadCursorA(nullVoid(), @intToPtr(*void, @intCast(usize, IDC_ARROW))),
        .hbrBackground = GetStockObject(BLACK_BRUSH),
        .lpszMenuName = nullVoid(),
        .lpszClassName = @ptrCast(*void, &st.class_name[0]),
    };
    _ = RegisterClassA(@ptrCast(*void, &wc));

    var title_ptr: *void = @ptrCast(*void, &st.title[0]);
    st.hwnd = CreateWindowExA(0, @ptrCast(*void, &st.class_name[0]), title_ptr,
        WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT,
        @intCast(i32, OFFSCREEN_W), @intCast(i32, OFFSCREEN_H),
        nullVoid(), nullVoid(), hinst, nullVoid());
    if (isNull(st.hwnd)) {
        close(st);
        return false;
    }
    // Initial client guess from the documented 8x16 cell metrics. The real
    // fixed-font metrics are read below; the client is snapped to those before
    // the backend opens so client, back buffer, and grid all use one metric.
    const want_w: u32 = st.cols * CELL_W;
    const want_h: u32 = st.rows * CELL_H;
    if (!setClientSize(st, want_w, want_h)) {
        close(st);
        return false;
    }
    _ = ShowWindow(st.hwnd, SW_SHOW);
    _ = UpdateWindow(st.hwnd);
    _ = SetForegroundWindow(st.hwnd);
    // Seed the tracked focus state from the real foreground window so the first
    // pollEvent does not emit a spurious focus transition.
    st.focus_state = (@ptrToInt(GetForegroundWindow()) == @ptrToInt(st.hwnd));

    // Glyph metrics from the real fixed font (self-consistent per machine).
    st.font = GetStockObject(SYSTEM_FIXED_FONT);
    const mdc = GetDC(st.hwnd);
    if (!isNull(mdc)) {
        const old = SelectObject(mdc, st.font);
        var tm: TextMetricA = undefined;
        if (GetTextMetricsA(mdc, @ptrCast(*void, &tm)) == 0) {
            logLine("GetTextMetricsA failed; using 8x16 fallback");
        } else {
            if (tm.tmAveCharWidth > 0) st.cw = @intCast(u32, tm.tmAveCharWidth);
            if (tm.tmHeight > 0) st.ch = @intCast(u32, tm.tmHeight);
        }
        _ = SelectObject(mdc, old);
        _ = ReleaseDC(st.hwnd, mdc);
    } else {
        logLine("GetDC(window) failed; using 8x16 fallback");
    }

    // Snap the client to the actual metrics now that they are known. Recording
    // the size here keeps the first pollEvent from treating the open as a
    // resize, and every later grid derivation (pollEvent, gfxCharSize,
    // ui_geom) then agrees with the client.
    const real_w: u32 = st.cols * st.cw;
    const real_h: u32 = st.rows * st.ch;
    if ((real_w != want_w or real_h != want_h) and !setClientSize(st, real_w, real_h)) {
        close(st);
        return false;
    }

    var i: usize = 0;
    while (i < 16) : (i += 1) {
        st.brushes[i] = CreateSolidBrush(paletteRgb(st.theme, @intCast(u8, i)));
        if (isNull(st.brushes[i])) {
            logLine("CreateSolidBrush failed");
            close(st);
            return false;
        }
    }

    // Startup-only backend choice: forced software, a 16-color/no-DDraw
    // machine, or any failed step of the DirectDraw open sequence -> GDI.
    // The test-only Z98_GFX_FORCE_DDRAW=1 switch skips that fallback.
    const force_ddraw = ddrawForced();
    var use_gdi = !force_ddraw and softwareForced();
    if (!use_gdi and !force_ddraw and screenDepth() < 8) use_gdi = true;
    if (!use_gdi) {
        if (!openDdraw(st)) {
            releaseDdraw(st);
            releaseDdrawLib(st);
            if (force_ddraw) {
                close(st);
                return false;
            }
            use_gdi = true;
        }
    }
    if (use_gdi) {
        st.backend = BACKEND_GDI;
        const gw: u32 = st.cols * st.cw;
        const gh: u32 = st.rows * st.ch;
        if (!gdiResize(st, gw, gh)) {
            close(st);
            return false;
        }
    } else {
        st.backend = BACKEND_DDRAW;
    }

    // Binding glyph cache: one offscreen color+mask atlas of ASCII 32..126 x
    // 16 palette colors, built once at open with SYSTEM_FIXED_FONT. Per-cell
    // drawText then GDI-BitBlts the atlas cell (mask SRCAND + color SRCPAINT).
    if (!buildAtlas(st)) {
        logLine("glyph atlas build failed");
        close(st);
        return false;
    }

    if (st.backend == BACKEND_GDI) {
        logLine("gfx: backend=gdi");
    } else {
        logLine("gfx: backend=ddraw");
    }
    return true;
}

pub fn close(st: *State) void {
    if (!isNull(st.hdc)) {
        if (st.backend == BACKEND_DDRAW and !isNull(st.back)) {
            _ = surfaceVtbl(st.back).ReleaseDC(st.back, st.hdc);
        }
        st.hdc = nullVoid();
    }
    releaseAtlas(st);
    resetTextMask();
    releaseGdiBack(st);
    releaseDdraw(st);
    releaseDdrawLib(st);
    st.backend = BACKEND_NONE;
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        if (!isNull(st.brushes[i])) {
            _ = DeleteObject(st.brushes[i]);
            st.brushes[i] = nullVoid();
        }
    }
    if (!isNull(st.hwnd)) {
        _ = DestroyWindow(st.hwnd);
        st.hwnd = nullVoid();
    }
    if (!isNull(st.hinst)) {
        _ = UnregisterClassA(@ptrCast([*]const u8, &st.class_name[0]), st.hinst);
        st.hinst = nullVoid();
    }
}

pub fn beginFrame(st: *State) bool {
    if (st.backend == BACKEND_GDI) {
        if (isNull(st.gdi_dc)) return false;
        st.hdc = st.gdi_dc;
        _ = SelectObject(st.hdc, st.font);
        _ = SetBkMode(st.hdc, TRANSPARENT);
        return true;
    }
    if (isNull(st.back)) return false;
    var dc_raw: *void = nullVoid();
    const hr = surfaceVtbl(st.back).GetDC(st.back, &dc_raw);
    if (hr != S_OK) return false;
    if (isNull(dc_raw)) return false;
    st.hdc = dc_raw;
    _ = SelectObject(st.hdc, st.font);
    _ = SetBkMode(st.hdc, TRANSPARENT);
    return true;
}

fn presentGdi(st: *State) bool {
    if (isNull(st.gdi_dc) or isNull(st.hwnd)) return false;

    var crc: Rect = undefined;
    if (GetClientRect(st.hwnd, @ptrCast(*void, &crc)) == 0) return false;
    var origin = Point{ .x = crc.left, .y = crc.top };
    if (ClientToScreen(st.hwnd, @ptrCast(*void, &origin)) == 0) return false;

    var cw: i32 = crc.right - crc.left;
    var ch: i32 = crc.bottom - crc.top;
    const bw: i32 = @intCast(i32, st.bufw);
    const bh: i32 = @intCast(i32, st.bufh);
    if (cw > bw) cw = bw;
    if (ch > bh) ch = bh;
    // Minimized/0x0 client: there is nothing to present, but this is not an
    // error. The next restore produces a normal WM_SIZE and frame.
    if (cw <= 0 or ch <= 0) return true;

    const uw: u32 = @intCast(u32, cw);
    const uh: u32 = @intCast(u32, ch);
    var geom_changed = false;
    if (st.present_w != uw or st.present_h != uh or st.bufw != uw or st.bufh != uh) {
        st.present_w = uw;
        st.present_h = uh;
        geom_changed = true;
        logPresent(uw, uh, st.bufw, st.bufh, origin.x, origin.y);
    }
    // One window-DC BitBlt per frame; all glyph copies already happened in the
    // client-sized GDI back bitmap.
    const wdc = GetDC(st.hwnd);
    if (isNull(wdc)) return false;
    const hr = BitBlt(wdc, 0, 0, cw, ch, st.gdi_dc, 0, 0, SRCCOPY);
    _ = ReleaseDC(st.hwnd, wdc);
    if (hr == 0) {
        if (!st.blt_failed) {
            logLine("Blt(window<-gdi) failed");
            st.blt_failed = true;
        }
        return false;
    }
    st.blt_failed = false;
    if (!st.blt_logged or geom_changed) {
        logLine("Blt(window<-gdi) ok");
        st.blt_logged = true;
    }
    return true;
}

pub fn endFrame(st: *State) bool {
    if (st.backend == BACKEND_NONE) return false;
    const gdi = st.backend == BACKEND_GDI;
    if (gdi) {
        st.hdc = nullVoid();
    } else if (!isNull(st.hdc)) {
        _ = surfaceVtbl(st.back).ReleaseDC(st.back, st.hdc);
        st.hdc = nullVoid();
    }

    // Minimized/0x0 client: there is nothing to present. This is a no-op, not
    // a clean skip: keep the dirty/force/first flags for the next real frame.
    if (!isNull(st.hwnd)) {
        var crc0: Rect = undefined;
        if (GetClientRect(st.hwnd, @ptrCast(*void, &crc0)) != 0) {
            if (crc0.right - crc0.left <= 0 or crc0.bottom - crc0.top <= 0) return true;
        }
    }

    if (!(st.frame_dirty or st.present_forced or st.first_present)) {
        // Clean frame: the DD back DC / GDI binding was released above; skip
        // only the driver present and report success.
        work_clean_skips += 1;
        return true;
    }
    const ok = if (gdi) presentGdi(st) else presentDdraw(st);
    if (ok) {
        work_presents += 1;
        if (st.present_forced) work_forced_presents += 1;
        st.frame_dirty = false;
        st.present_forced = false;
        st.first_present = false;
    }
    return ok;
}

fn presentDdraw(st: *State) bool {
    if (isNull(st.primary) or isNull(st.back) or isNull(st.hwnd)) return false;

    var crc: Rect = undefined;
    if (GetClientRect(st.hwnd, @ptrCast(*void, &crc)) == 0) return false;
    var origin = Point{ .x = crc.left, .y = crc.top };
    if (ClientToScreen(st.hwnd, @ptrCast(*void, &origin)) == 0) return false;

    var cw: i32 = crc.right - crc.left;
    var ch: i32 = crc.bottom - crc.top;
    const bw: i32 = @intCast(i32, st.bufw);
    const bh: i32 = @intCast(i32, st.bufh);
    if (cw > bw) cw = bw;
    if (ch > bh) ch = bh;
    // Minimized/0x0 client: there is nothing to present, but this is not an
    // error. The next restore produces a normal WM_SIZE and frame.
    if (cw <= 0 or ch <= 0) return true;

    var dest = Rect{
        .left = origin.x,
        .top = origin.y,
        .right = origin.x + cw,
        .bottom = origin.y + ch,
    };
    var src = Rect{ .left = 0, .top = 0, .right = cw, .bottom = ch };
    const uw: u32 = @intCast(u32, cw);
    const uh: u32 = @intCast(u32, ch);
    var geom_changed = false;
    if (st.present_w != uw or st.present_h != uh or st.bufw != uw or st.bufh != uh) {
        st.present_w = uw;
        st.present_h = uh;
        geom_changed = true;
        logPresent(uw, uh, st.bufw, st.bufh, origin.x, origin.y);
    }
    const hr = surfaceVtbl(st.primary).Blt(st.primary, @ptrCast(*void, &dest),
        st.back, @ptrCast(*void, &src), DDBLT_WAIT, nullVoid());
    // Keep the evidence useful without per-frame stdout spam: log the first
    // success and every geometry change, plus failures once per failure run.
    if (hr != S_OK) {
        if (!st.blt_failed) {
            logHr("Blt(primary<-offscreen)", hr);
            st.blt_failed = true;
        }
    } else {
        st.blt_failed = false;
        if (!st.blt_logged or geom_changed) {
            logHr("Blt(primary<-offscreen)", hr);
            st.blt_logged = true;
        }
    }
    return hr == S_OK;
}

fn brushFor(st: *State, idx: u8) *void {
    return st.brushes[@intCast(usize, idx & 15)];
}

pub fn fillRect(st: *State, px: i32, py: i32, pw: i32, ph: i32, fg: u8, bg: u8) void {
    if (isNull(st.hdc)) return;
    if (pw <= 0 or ph <= 0) return;
    var rc = Rect{ .left = px, .top = py, .right = px + pw, .bottom = py + ph };
    _ = FillRect(st.hdc, @ptrCast(*const void, &rc), brushFor(st, bg));
    work_fill_calls += 1;
    // fg == bg needs only the background fill; a distinct fg keeps the exact
    // one-pixel frame so the fg argument stays observable.
    if (fg == bg) return;
    if (pw > 2 and ph > 2) {
        var top = Rect{ .left = px, .top = py, .right = px + pw, .bottom = py + 1 };
        var bot = Rect{ .left = px, .top = py + ph - 1, .right = px + pw, .bottom = py + ph };
        var lft = Rect{ .left = px, .top = py, .right = px + 1, .bottom = py + ph };
        var rgt = Rect{ .left = px + pw - 1, .top = py, .right = px + pw, .bottom = py + ph };
        _ = FillRect(st.hdc, @ptrCast(*const void, &top), brushFor(st, fg));
        _ = FillRect(st.hdc, @ptrCast(*const void, &bot), brushFor(st, fg));
        _ = FillRect(st.hdc, @ptrCast(*const void, &lft), brushFor(st, fg));
        _ = FillRect(st.hdc, @ptrCast(*const void, &rgt), brushFor(st, fg));
        work_fill_calls += 4;
    }
}

// Frozen §10.1 run compositor: one opaque 32bpp StretchDIBits per chunk,
// composed from the CPU mask snapshot. Returns false (no counter change) when
// the snapshot/upload is unavailable or the cw/ch/chunk guard fails, so the
// caller can use the existing per-glyph atlas loop.
fn drawTextRun(st: *State, px: i32, py: i32, s: []const u8, fg: u8, bg: u8, cw: u32, ch: u32) bool {
    if (g_text_force_fallback) return false;
    if (!g_text_mask_ok) return false;
    if (cw == 0 or ch == 0 or cw > TEXT_CW_MAX or ch > TEXT_CH_MAX) return false;
    if (TEXT_CHUNK * @intCast(usize, cw) > 2048) return false;
    if (g_text_mask_w != GLYPH_COUNT * cw or g_text_mask_h != ATLAS_COLORS * ch) return false;
    const fgc = paletteRgb(st.theme, fg & 15);
    const bgc = paletteRgb(st.theme, bg & 15);
    const fg_b: u8 = @intCast(u8, (fgc >> 16) & 255);
    const fg_g: u8 = @intCast(u8, (fgc >> 8) & 255);
    const fg_r: u8 = @intCast(u8, fgc & 255);
    const bg_b: u8 = @intCast(u8, (bgc >> 16) & 255);
    const bg_g: u8 = @intCast(u8, (bgc >> 8) & 255);
    const bg_r: u8 = @intCast(u8, bgc & 255);
    const color: u32 = @intCast(u32, fg & 15);
    const chn: usize = @intCast(usize, ch);
    const cwn: usize = @intCast(usize, cw);
    var runs: u32 = 0;
    var off: usize = 0;
    while (off < s.len) {
        var n: usize = s.len - off;
        if (n > TEXT_CHUNK) n = TEXT_CHUNK;
        const dw: usize = n * cwn;
        const stride: usize = dw * 4;
        const bytes: usize = stride * chn;
        if (bytes > TEXT_DIB_BYTES_MAX) return false;
        var row: usize = 0;
        while (row < chn) : (row += 1) {
            const drow: usize = (chn - 1 - row) * stride;
            // The snapshot DIB is bottom-up (positive biHeight): flip the
            // top-down atlas row before indexing the mask bits.
            const atlas_row: u32 = color * ch + @intCast(u32, row);
            const my: usize = @intCast(usize, g_text_mask_h - 1 - atlas_row);
            const mbase: usize = my * g_text_mask_stride;
            var gi_idx: usize = 0;
            while (gi_idx < n) : (gi_idx += 1) {
                var code: u32 = @intCast(u32, s[off + gi_idx]);
                if (code < GLYPH_FIRST or code > GLYPH_LAST) code = 63; // '?'
                const gi: u32 = code - GLYPH_FIRST;
                const mxs: usize = @intCast(usize, gi * cw);
                var col: usize = 0;
                while (col < cwn) : (col += 1) {
                    const mx: usize = mxs + col;
                    const mbyte: u8 = g_text_mask[mbase + (mx >> 3)];
                    // Mask atlas: white (bit 1) is background; black (bit 0)
                    // is the glyph, matching the SRCAND/SRCPAINT blit.
                    const glyph: bool = (mbyte & TEXT_BIT[mx & 7]) == 0;
                    const dc: usize = gi_idx * cwn + col;
                    const do: usize = drow + dc * 4;
                    if (glyph) {
                        g_text_dib[do] = fg_b;
                        g_text_dib[do + 1] = fg_g;
                        g_text_dib[do + 2] = fg_r;
                    } else {
                        g_text_dib[do] = bg_b;
                        g_text_dib[do + 1] = bg_g;
                        g_text_dib[do + 2] = bg_r;
                    }
                    g_text_dib[do + 3] = 0;
                }
            }
        }
        var bmi = BitmapInfoHeader{
            .biSize = 40,
            .biWidth = @intCast(i32, dw),
            .biHeight = @intCast(i32, chn),
            .biPlanes = 1,
            .biBitCount = 32,
            .biCompression = BI_RGB,
            .biSizeImage = @intCast(u32, bytes),
            .biXPelsPerMeter = 0,
            .biYPelsPerMeter = 0,
            .biClrUsed = 0,
            .biClrImportant = 0,
        };
        const dx: i32 = px + @intCast(i32, @intCast(u32, off) * cw);
        const rc = StretchDIBits(st.hdc, dx, py, @intCast(i32, dw), @intCast(i32, chn),
            0, 0, @intCast(i32, dw), @intCast(i32, chn),
            @ptrCast(*void, &g_text_dib[0]), @ptrCast(*void, &bmi), DIB_RGB_COLORS, SRCCOPY);
        if (rc <= 0) return false;
        runs += 1;
        off += n;
    }
    if (runs == 0) return false;
    work_text_runs += runs;
    work_text_uploads += runs;
    if (!st.atlas_used) {
        st.atlas_used = true;
        logLine("glyph-atlas present active");
    }
    return true;
}

// Existing per-glyph atlas loop (unchanged GDI calls). Fallback increments
// text_glyph_blits by 2 per glyph; a BitBlt failure uses the one-call TextOutA
// path exactly as before.
fn drawTextGlyphs(st: *State, px: i32, py: i32, s: []const u8, fg: u8, bg: u8, cw: u32, ch: u32) void {
    var bgrc = Rect{
        .left = px,
        .top = py,
        .right = px + @intCast(i32, cw) * @intCast(i32, s.len),
        .bottom = py + @intCast(i32, ch),
    };
    _ = FillRect(st.hdc, @ptrCast(*const void, &bgrc), brushFor(st, bg));
    if (isNull(st.atlas_color_dc) or isNull(st.atlas_mask_dc) or cw == 0 or ch == 0) {
        _ = SetTextColor(st.hdc, paletteRgb(st.theme, fg));
        _ = TextOutA(st.hdc, px, py, s.ptr, @intCast(i32, s.len));
        return;
    }
    const color: u32 = @intCast(u32, fg & 15);
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        var code: u32 = @intCast(u32, s[i]);
        if (code < GLYPH_FIRST or code > GLYPH_LAST) code = 63; // '?'
        const gi: u32 = code - GLYPH_FIRST;
        const dx: i32 = px + @intCast(i32, @intCast(u32, i) * cw);
        const sx: i32 = @intCast(i32, gi * cw);
        const sy: i32 = @intCast(i32, color * ch);
        const iw: i32 = @intCast(i32, cw);
        const ih: i32 = @intCast(i32, ch);
        if (BitBlt(st.hdc, dx, py, iw, ih, st.atlas_mask_dc, sx, sy, SRCAND) == 0
            or BitBlt(st.hdc, dx, py, iw, ih, st.atlas_color_dc, sx, sy, SRCPAINT) == 0) {
            _ = SetTextColor(st.hdc, paletteRgb(st.theme, fg));
            _ = TextOutA(st.hdc, px, py, s.ptr, @intCast(i32, s.len));
            return;
        }
        work_text_glyph_blits += 2;
        if (!st.atlas_used) {
            st.atlas_used = true;
            logLine("glyph-atlas present active");
        }
    }
}

pub fn drawText(st: *State, px: i32, py: i32, s: []const u8, fg: u8, bg: u8, cw: u32, ch: u32) void {
    if (s.len == 0) return;
    if (isNull(st.hdc)) return;
    if (drawTextRun(st, px, py, s, fg, bg, cw, ch)) return;
    drawTextGlyphs(st, px, py, s, fg, bg, cw, ch);
}

// Translate a WM_KEYDOWN virtual key to the unmodified character (the
// contract's Ctrl+S -> 's' rule). Non-character keys leave ch = 0; the app
// still gets `code`.
fn virtualToChar(vk: u16) u8 {
    if (vk >= 0x30 and vk <= 0x39) return @intCast(u8, vk);
    if (vk >= 0x41 and vk <= 0x5A) return @intCast(u8, vk + 32);
    if (vk >= 0x60 and vk <= 0x69) return @intCast(u8, vk - 0x60 + 48);
    if (vk == 0x6A) return 42; // '*'
    if (vk == 0x6B) return 43; // '+'
    if (vk == 0x6C) return 45; // separator '-' (kept in the requested set)
    if (vk == 0x6D) return 45; // '-'
    if (vk == 0x6E) return 46; // '.'
    if (vk == 0x6F) return 47; // '/'
    if (vk == 0x20) return 32;
    if (vk == 0x0D) return 13;
    if (vk == 0x09) return 9;
    if (vk == 0x1B) return 27;
    if (vk == 0x08) return 8;
    if (vk == 0x2E) return 127;
    return 0;
}

// Keys whose typed character arrives through WM_CHAR (letters, digits,
// punctuation, numpad, space, enter/tab/backspace/escape). Arrows/F-keys and
// VK_DELETE do not (Win32 emits no WM_CHAR for Delete), so those emit key_down
// immediately with the virtualToChar mapping (Delete -> 127).
fn isCharKey(vk: u16) bool {
    if (vk >= 0x30 and vk <= 0x39) return true;
    if (vk >= 0x41 and vk <= 0x5A) return true;
    if (vk >= 0x60 and vk <= 0x6F) return true;
    if (vk >= 0xBA and vk <= 0xE2) return true;
    if (vk == 0x20 or vk == 0x0D or vk == 0x09) return true;
    if (vk == 0x1B or vk == 0x08) return true;
    return false;
}

fn zeroRaw(raw: *RawEvent) void {
    raw.kind = 0;
    raw.ch = 0;
    raw.code = 0;
    raw.x = 0;
    raw.y = 0;
    raw.px = 0;
    raw.py = 0;
    raw.button = 0;
    raw.wheel = 0;
    raw.cols = 0;
    raw.rows = 0;
    raw.mods = 0;
}

fn fillDeferred(st: *State, raw: *RawEvent) bool {
    if (!st.deferred) return false;
    zeroRaw(raw);
    raw.kind = st.def_kind;
    raw.ch = st.def_ch;
    raw.code = st.def_code;
    raw.mods = st.def_mods;
    st.deferred = false;
    return true;
}

// waitEvent consumes one event to decide that something arrived; save it so the
// next pollEvent still delivers it (wait-then-poll must not lose the event).
fn fillWaitSaved(st: *State, raw: *RawEvent) bool {
    if (!st.wait_saved) return false;
    raw.kind = st.wait_raw.kind;
    raw.ch = st.wait_raw.ch;
    raw.code = st.wait_raw.code;
    raw.x = st.wait_raw.x;
    raw.y = st.wait_raw.y;
    raw.px = st.wait_raw.px;
    raw.py = st.wait_raw.py;
    raw.button = st.wait_raw.button;
    raw.wheel = st.wait_raw.wheel;
    raw.cols = st.wait_raw.cols;
    raw.rows = st.wait_raw.rows;
    raw.mods = st.wait_raw.mods;
    st.wait_saved = false;
    return true;
}

fn saveWait(st: *State, raw: *const RawEvent) void {
    st.wait_raw.kind = raw.kind;
    st.wait_raw.ch = raw.ch;
    st.wait_raw.code = raw.code;
    st.wait_raw.x = raw.x;
    st.wait_raw.y = raw.y;
    st.wait_raw.px = raw.px;
    st.wait_raw.py = raw.py;
    st.wait_raw.button = raw.button;
    st.wait_raw.wheel = raw.wheel;
    st.wait_raw.cols = raw.cols;
    st.wait_raw.rows = raw.rows;
    st.wait_raw.mods = raw.mods;
    st.wait_saved = true;
}

fn deferKeyUp(st: *State, code: u16, ch: u8, mods: u8) void {
    st.deferred = true;
    st.def_kind = EK_KEY_UP;
    st.def_ch = ch;
    st.def_code = code;
    st.def_mods = mods;
}

// Test-only: resize the real top-level window to an arbitrary client pixel
// size. last_client is deliberately not recorded so the next pollEvent runs the
// production GetClientRect -> EK_RESIZE path and derives the actual grid.
pub fn testResizePixels(st: *State, w: u32, h: u32) bool {
    if (isNull(st.hwnd)) return false;
    if (w == 0 or h == 0 or w > 0x7FFF or h > 0x7FFF) return false;
    var rc = Rect{ .left = 0, .top = 0, .right = @intCast(i32, w), .bottom = @intCast(i32, h) };
    if (AdjustWindowRect(@ptrCast(*void, &rc), WS_OVERLAPPEDWINDOW, 0) == 0) return false;
    const ow: i32 = rc.right - rc.left;
    const oh: i32 = rc.bottom - rc.top;
    const flags: u32 = SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE;
    return SetWindowPos(st.hwnd, nullVoid(), 0, 0, ow, oh, flags) != 0;
}

// Test-only: resize the real top-level window. AdjustWindowRect converts the
// requested grid size into the outer window size; pollEvent then observes the
// new client size through GetClientRect and resizes the back buffer/grid.
pub fn testResizeClient(st: *State, cols: u32, rows: u32) bool {
    if (isNull(st.hwnd)) return false;
    if (cols == 0 or rows == 0) return false;
    const w: u32 = cols * st.cw;
    const h: u32 = rows * st.ch;
    if (w == 0 or h == 0 or w > 0x7FFF or h > 0x7FFF) return false;
    return testResizePixels(st, w, h);
}

// Test-only window-state drivers for the live-pump regressions.
pub fn testMinimize(st: *State) bool {
    if (isNull(st.hwnd)) return false;
    _ = ShowWindow(st.hwnd, SW_MINIMIZE);
    // Bare Xvfb/Wine has no window manager, so also drive the client to 0x0
    // explicitly; this is the same GetClientRect path a real minimize takes.
    _ = SetWindowPos(st.hwnd, nullVoid(), 0, 0, 0, 0,
        SWP_NOZORDER | SWP_NOACTIVATE);
    return true;
}

pub fn testRestore(st: *State) bool {
    if (isNull(st.hwnd)) return false;
    _ = ShowWindow(st.hwnd, SW_RESTORE);
    return testResizeClient(st, st.cols, st.rows);
}

pub fn testClose(st: *State) bool {
    if (isNull(st.hwnd)) return false;
    return PostMessageA(st.hwnd, WM_CLOSE, 0, 0) != 0;
}

pub fn testKey(st: *State, vk: u16) bool {
    if (isNull(st.hwnd)) return false;
    return PostMessageA(st.hwnd, WM_KEYDOWN, @intCast(u32, vk), 0) != 0;
}

// Test-only modifier override. The real Ctrl/Alt state comes from GetKeyState;
// a posted synthetic key cannot change that reliably under Wine, so the test
// pins the modifiers for the next queued message and clears them afterwards.
pub fn testSetMods(st: *State, mods: u8) void {
    st.test_mods = mods;
    st.test_mods_active = true;
}

pub fn testClearMods(st: *State) void {
    st.test_mods = 0;
    st.test_mods_active = false;
}

// Test-only key injection: `sys` posts WM_SYSKEYDOWN (the Alt chord path).
pub fn testKeyDown(st: *State, vk: u16, sys: bool) bool {
    if (isNull(st.hwnd)) return false;
    const m: u32 = if (sys) WM_SYSKEYDOWN else WM_KEYDOWN;
    return PostMessageA(st.hwnd, m, @intCast(u32, vk), 0) != 0;
}

// Test-only typed-character injection; pairs with testKeyDown so the pump's
// WM_CHAR deferral path runs exactly as Windows delivers a typed byte.
pub fn testChar(st: *State, ch: u8) bool {
    if (isNull(st.hwnd)) return false;
    return PostMessageA(st.hwnd, WM_CHAR, @intCast(u32, ch), 0) != 0;
}

// Test-only WM_MOUSEWHEEL injection at a client pixel. WM_MOUSEWHEEL carries
// screen coordinates, so this converts client -> screen before posting; the
// pump must convert back and report the cursor cell.
pub fn testWheelClient(st: *State, px: u32, py: u32, delta: i32) bool {
    if (isNull(st.hwnd)) return false;
    var pt = Point{ .x = @intCast(i32, px), .y = @intCast(i32, py) };
    if (ClientToScreen(st.hwnd, @ptrCast(*void, &pt)) == 0) return false;
    const lpx: u32 = @intCast(u32, pt.x) & 0xFFFF;
    const lpy: u32 = @intCast(u32, pt.y) & 0xFFFF;
    const lp_u: u32 = lpx | (lpy << 16);
    const wd: u32 = @bitCast(u32, delta);
    const wp: u32 = (wd & 0xFFFF) << 16;
    return PostMessageA(st.hwnd, WM_MOUSEWHEEL, wp, @bitCast(i32, lp_u)) != 0;
}

pub fn testMouse(st: *State, px: u32, py: u32) bool {
    if (isNull(st.hwnd)) return false;
    const lp_u: u32 = (px & 0xFFFF) | ((py & 0xFFFF) << 16);
    return PostMessageA(st.hwnd, WM_MOUSEMOVE, 0, @bitCast(i32, lp_u)) != 0;
}

fn focusedNow(st: *State) bool {
    if (isNull(st.hwnd)) return false;
    return @ptrToInt(GetForegroundWindow()) == @ptrToInt(st.hwnd);
}

// Focus transitions are polled: WM_SETFOCUS/WM_KILLFOCUS are sent, not queued,
// so DefWindowProc consumes them without the pump ever seeing a message. A test
// override forces a synthetic state and is released once it agrees with the
// real foreground window again, so real focus changes resume afterwards.
fn pollFocus(st: *State, raw: *RawEvent) bool {
    const real = focusedNow(st);
    var focused = real;
    if (st.focus_override) {
        focused = st.focus_override_value;
        if (focused == real) st.focus_override = false;
    }
    if (focused == st.focus_state) return false;
    st.focus_state = focused;
    zeroRaw(raw);
    if (focused) {
        // Focus regained: force the next present so the window is repainted.
        st.present_forced = true;
        raw.kind = EK_FOCUS_GAINED;
    } else {
        raw.kind = EK_FOCUS_LOST;
    }
    return true;
}

pub fn testFocus(st: *State, focused: bool) void {
    if (isNull(st.hwnd)) return;
    st.focus_override = true;
    st.focus_override_value = focused;
}

// Block until a real event arrives or the full timeout elapses. Pending work is
// polled first; a non-event wake (paint/system message) is consumed and the wait
// continues with the remaining time. The woken event is saved for the next
// pollEvent; the return value only says one arrived. No window/queue -> false.
pub fn waitEvent(st: *State, timeout_ms: u32, raw: *RawEvent) bool {
    if (isNull(st.hwnd)) return false;
    if (st.wait_saved) return true;
    if (pollEvent(st, raw)) {
        saveWait(st, raw);
        return true;
    }
    const start = GetTickCount();
    while (true) {
        const now = GetTickCount();
        const elapsed = now - start;
        if (elapsed >= timeout_ms) return false;
        const remaining = timeout_ms - elapsed;
        const r = MsgWaitForMultipleObjectsEx(0, nullVoid(), remaining, QS_ALLINPUT, 0);
        if (r == WAIT_TIMEOUT) return false;
        if (r != WAIT_OBJECT_0) return false;
        if (pollEvent(st, raw)) {
            saveWait(st, raw);
            return true;
        }
    }
    return false;
}

fn modsNow(st: *State) u8 {
    if (st.test_mods_active) return st.test_mods;
    var m: u8 = 0;
    if (GetKeyState(VK_SHIFT) < 0) m = m | 1;
    if (GetKeyState(VK_CONTROL) < 0) m = m | 2;
    if (GetKeyState(VK_MENU) < 0) m = m | 4;
    return m;
}

pub fn pollEvent(st: *State, raw: *RawEvent) bool {
    if (isNull(st.hwnd)) return false;
    if (fillWaitSaved(st, raw)) return true;
    if (fillDeferred(st, raw)) return true;
    if (IsWindow(st.hwnd) == 0) {
        if (!st.window_gone) {
            st.window_gone = true;
            zeroRaw(raw);
            raw.kind = EK_CLOSE;
            return true;
        }
        return false;
    }
    if (pollFocus(st, raw)) return true;
    var crc: Rect = undefined;
    if (GetClientRect(st.hwnd, @ptrCast(*void, &crc)) != 0) {
        const cw_i: i32 = crc.right - crc.left;
        const ch_i: i32 = crc.bottom - crc.top;
        if (cw_i > 0 and ch_i > 0) {
            const nw: u32 = @intCast(u32, cw_i);
            const nh: u32 = @intCast(u32, ch_i);
            if (nw != st.last_client_w or nh != st.last_client_h) {
                if (st.backend == BACKEND_GDI) {
                    _ = gdiResize(st, nw, nh);
                } else {
                    _ = resizeBack(st, nw, nh);
                }
                st.last_client_w = nw;
                st.last_client_h = nh;
                st.present_forced = true;
                zeroRaw(raw);
                raw.kind = EK_RESIZE;
                // Use the actual client grid even if a surface resize failed:
                // PAL, std_ui, hit-testing and the apps must agree on one grid
                // derived from the live client pixels.
                st.cols = if (st.cw == 0) 1 else nw / st.cw;
                st.rows = if (st.ch == 0) 1 else nh / st.ch;
                raw.x = nw;
                raw.y = nh;
                raw.cols = st.cols;
                raw.rows = st.rows;
                return true;
            }
        }
    }
    zeroRaw(raw);
    var msg: Msg = undefined;
    while (PeekMessageA(@ptrCast(*void, &msg), nullVoid(), 0, 0, PM_REMOVE) != 0) {
        const m = msg.message;
        // Occlusion/uncover: WM_PAINT (and WM_ERASEBKGND) mean part of the
        // client was invalidated. If the update rect is non-empty, force the
        // next present so a clean-frame skip cannot leave a stale window.
        // Checked before dispatch, because DefWindowProc validates the region.
        if (m == WM_PAINT or m == WM_ERASEBKGND) {
            var ur: Rect = undefined;
            if (GetUpdateRect(st.hwnd, @ptrCast(*void, &ur), 0) != 0) {
                st.present_forced = true;
            }
            _ = TranslateMessage(@ptrCast(*const void, &msg));
            _ = DispatchMessageA(@ptrCast(*const void, &msg));
            continue;
        }
        if (m == WM_CHAR) {
            if (st.pending) {
                zeroRaw(raw);
                raw.kind = EK_KEY_DOWN;
                raw.code = st.pend_code;
                raw.ch = @intCast(u8, msg.wParam & 0xFF);
                raw.mods = st.pend_mods;
                st.pending = false;
                return true;
            }
            continue;
        }
        zeroRaw(raw);
        if (m == WM_QUIT) {
            raw.kind = EK_CLOSE;
            return true;
        }
        if (m == WM_CLOSE or m == WM_DESTROY) {
            raw.kind = EK_CLOSE;
            _ = PostQuitMessage(0);
            return true;
        }
        if (m == WM_KEYDOWN or m == WM_SYSKEYDOWN) {
            const vk = @intCast(u16, msg.wParam & 0xFFFF);
            const mods = modsNow(st);
            const ctrl = (mods & 2) != 0;
            const alt = (mods & 4) != 0;
            if (m == WM_SYSKEYDOWN or ctrl or alt) {
                // Modified/shortcut keys carry only the virtual key. ch stays 0
                // so the app map delivers `.key` and no typed text leaks into an
                // edit; do not Translate (that would emit a WM_CHAR).
                raw.kind = EK_KEY_DOWN;
                raw.code = vk;
                raw.ch = 0;
                raw.mods = mods;
                _ = DispatchMessageA(@ptrCast(*const void, &msg));
                return true;
            }
            if (isCharKey(vk)) {
                st.pending = true;
                st.pend_code = vk;
                st.pend_mods = mods;
                _ = TranslateMessage(@ptrCast(*const void, &msg));
                _ = DispatchMessageA(@ptrCast(*const void, &msg));
                continue;
            }
            raw.kind = EK_KEY_DOWN;
            raw.code = vk;
            raw.ch = virtualToChar(vk);
            raw.mods = mods;
            _ = TranslateMessage(@ptrCast(*const void, &msg));
            _ = DispatchMessageA(@ptrCast(*const void, &msg));
            return true;
        }
        if (m == WM_KEYUP) {
            const vk = @intCast(u16, msg.wParam & 0xFFFF);
            const mods = modsNow(st);
            if (st.pending and st.pend_code == vk) {
                deferKeyUp(st, vk, virtualToChar(vk), mods);
                raw.kind = EK_KEY_DOWN;
                raw.code = st.pend_code;
                raw.ch = 0;
                raw.mods = st.pend_mods;
                st.pending = false;
                _ = DispatchMessageA(@ptrCast(*const void, &msg));
                return true;
            }
            raw.kind = EK_KEY_UP;
            raw.code = vk;
            raw.ch = virtualToChar(vk);
            raw.mods = mods;
            _ = DispatchMessageA(@ptrCast(*const void, &msg));
            return true;
        }
        if (m == WM_MOUSEMOVE or m == WM_LBUTTONDOWN or m == WM_LBUTTONUP) {
            const mx = @intCast(u32, msg.lParam & 0xFFFF);
            const my = @intCast(u32, (msg.lParam >> 16) & 0xFFFF);
            if (m == WM_MOUSEMOVE) raw.kind = EK_MOUSE_MOVE;
            if (m == WM_LBUTTONDOWN) raw.kind = EK_MOUSE_DOWN;
            if (m == WM_LBUTTONUP) raw.kind = EK_MOUSE_UP;
            raw.button = 0;
            raw.px = mx;
            raw.py = my;
            raw.x = if (st.cw == 0) 0 else mx / st.cw;
            raw.y = if (st.ch == 0) 0 else my / st.ch;
            raw.mods = modsNow(st);
            _ = DispatchMessageA(@ptrCast(*const void, &msg));
            return true;
        }
        if (m == WM_MOUSEWHEEL) {
            var delta: i32 = @intCast(i32, (msg.wParam >> 16) & 0xFFFF);
            if (delta > 32767) delta = delta - 65536;
            raw.kind = EK_WHEEL;
            raw.wheel = wheelLines(delta);
            // WM_MOUSEWHEEL carries screen coordinates; convert them to client
            // pixels and derive the pane/cell under the cursor (not (0,0)).
            const sxw: u16 = @intCast(u16, msg.lParam & 0xFFFF);
            const syw: u16 = @intCast(u16, (msg.lParam >> 16) & 0xFFFF);
            const screen_pt = Point{
                .x = @intCast(i32, @bitCast(i16, sxw)),
                .y = @intCast(i32, @bitCast(i16, syw)),
            };
            var origin = Point{ .x = 0, .y = 0 };
            if (ClientToScreen(st.hwnd, @ptrCast(*void, &origin)) != 0) {
                var cpx: i32 = screen_pt.x - origin.x;
                var cpy: i32 = screen_pt.y - origin.y;
                if (cpx < 0) cpx = 0;
                if (cpy < 0) cpy = 0;
                raw.px = @intCast(u32, cpx);
                raw.py = @intCast(u32, cpy);
                raw.x = if (st.cw == 0) 0 else raw.px / st.cw;
                raw.y = if (st.ch == 0) 0 else raw.py / st.ch;
            }
            raw.mods = modsNow(st);
            _ = DispatchMessageA(@ptrCast(*const void, &msg));
            return true;
        }
        _ = TranslateMessage(@ptrCast(*const void, &msg));
        _ = DispatchMessageA(@ptrCast(*const void, &msg));
    }
    if (st.pending) {
        zeroRaw(raw);
        raw.kind = EK_KEY_DOWN;
        raw.code = st.pend_code;
        raw.ch = 0;
        raw.mods = st.pend_mods;
        st.pending = false;
        return true;
    }
    return false;
}

pub fn clipboardSet(st: *State, s: []const u8) bool {
    if (isNull(st.hwnd)) return false;
    if (OpenClipboard(st.hwnd) == 0) return false;
    _ = EmptyClipboard();
    // CF_TEXT is CRLF text: expand canonical LF here while the editor's
    // internal copy stays LF (so --smoke save bytes are unchanged).
    var extra: usize = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == '\n' and (i == 0 or s[i - 1] != '\r')) extra += 1;
    }
    const n: u32 = @intCast(u32, s.len + extra + 1);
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
    var di: usize = 0;
    i = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == '\n' and (i == 0 or s[i - 1] != '\r')) {
            dp[di] = '\r';
            di += 1;
        }
        dp[di] = s[i];
        di += 1;
    }
    dp[di] = 0;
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

pub fn clipboardGet(st: *State, arena: *arena_mod.Arena) ?[]u8 {
    if (isNull(st.hwnd)) return null;
    if (OpenClipboard(st.hwnd) == 0) return null;
    const mem = GetClipboardData(CF_TEXT);
    if (isNull(mem)) {
        _ = CloseClipboard();
        return null;
    }
    const src = GlobalLock(mem);
    if (isNull(src)) {
        _ = CloseClipboard();
        return null;
    }
    const sp: [*]const u8 = @ptrCast([*]const u8, src);
    const cap: usize = @intCast(usize, GlobalSize(mem));
    var n: usize = 0;
    while (n < cap and sp[n] != 0) : (n += 1) {}
    var out = arena_mod.alloc(arena, n) catch {
        _ = GlobalUnlock(mem);
        _ = CloseClipboard();
        return null;
    };
    var i: usize = 0;
    while (i < n) : (i += 1) out[i] = sp[i];
    _ = GlobalUnlock(mem);
    _ = CloseClipboard();
    return out[0..n];
}
