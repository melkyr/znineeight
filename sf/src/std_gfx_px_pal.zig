// std_gfx_px_pal.zig — Z98 std_gfx pixel-tier PAL leaf: 16bpp 565 surface
// creation/lock/restore, DD present rect, and the banded GDI fallback.
//
// Shared state/COM/vtables and Win32 declarations live in
// std_gfx_core_pal.zig; this leaf only carries the px helpers. The public
// names are re-exported by the std_gfx_pal.zig facade.

const core = @import("std_gfx_core_pal.zig");
const pxcore = @import("std_gfx_px_core.zig");

@cInclude("<windows.h>");
@cInclude("<ddraw.h>");
@cInclude("<std_os_prelude.h>");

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

const State = core.State;
const Rect = core.Rect;
const Point = core.Point;
const DdSurfaceDesc2 = core.DdSurfaceDesc2;
const DdPixelFormat = core.DdPixelFormat;
const BitmapInfoHeader = core.BitmapInfoHeader;
const zeroDesc = core.zeroDesc;
const dd7Vtbl = core.dd7Vtbl;
const surfaceVtbl = core.surfaceVtbl;
const releaseSurface = core.releaseSurface;
const logHr = core.logHr;
const screenDepth = core.screenDepth;
const GetDC = core.GetDC;
const ReleaseDC = core.ReleaseDC;
const GetClientRect = core.GetClientRect;
const ClientToScreen = core.ClientToScreen;
const SetWindowLongA = core.SetWindowLongA;
const AdjustWindowRect = core.AdjustWindowRect;
const SetWindowPos = core.SetWindowPos;
const IsWindowVisible = core.IsWindowVisible;
const SetDIBitsToDevice = core.SetDIBitsToDevice;
const StretchDIBits = core.StretchDIBits;

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn isNull(p: *void) bool {
    return @ptrToInt(p) == 0;
}



// --- pixel-tier (px) surface helpers --------------------------------------
// These are additive and px-only: the cell open/present path never calls them.
// The px surface is a system-memory 16bpp 565 offscreen so Lock returns normal
// process memory and the software pixel core can write it directly.

// u32 elements pin the BGRX DIB to 4-byte alignment for the u32 stores and
// SetDIBitsToDevice (Z98 has no variable align(4) syntax). Size is unchanged:
// PX_DIB_BYTES_MAX / 4 words == PX_DIB_BYTES_MAX bytes.
var g_px_dib: [PX_DIB_BYTES_MAX / 4]u32 = undefined;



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

// Additive RGB32 system-memory offscreen: 32bpp, BGRX masks matching the
// existing ddraw 0x00RRGGBB lane (memory bytes B,G,R,0).
pub fn pxCreateRgb32(dd7: *void, w: u32, h: u32) *void {
    if (isNull(dd7)) return nullVoid();
    if (w == 0 or h == 0 or w > PX_MAX_W or h > PX_MAX_H) return nullVoid();
    var ddsd = zeroDesc();
    ddsd.dwFlags = DDSD_CAPS | DDSD_WIDTH | DDSD_HEIGHT | DDSD_PIXELFORMAT;
    ddsd.ddsCaps.dwCaps = DDSCAPS_OFFSCREENPLAIN | DDSCAPS_SYSTEMMEMORY;
    ddsd.dwWidth = w;
    ddsd.dwHeight = h;
    ddsd.pfSize = 32;
    ddsd.pfFlags = DDPF_RGB;
    ddsd.pfBitCount = 32;
    ddsd.pfRMask = 0x00FF0000;
    ddsd.pfGMask = 0x0000FF00;
    ddsd.pfBMask = 0x000000FF;
    ddsd.pfAMask = 0;
    var raw: *void = nullVoid();
    const hr = dd7Vtbl(dd7).CreateSurface(dd7, @ptrCast(*void, &ddsd), &raw, nullVoid());
    logHr("CreateSurface(pxRgb32)", hr);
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

pub fn pxPrimaryIsRgb32(primary: *void) bool {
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
    if (pf.dwRGBBitCount != 32) return false;
    return pf.dwRBitMask == 0x00FF0000 and pf.dwGBitMask == 0x0000FF00
        and pf.dwBBitMask == 0x000000FF;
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

// Read one little-endian BGRX word from the locked source bytes.
fn loadBgrx(base: [*]u8, off: usize) u32 {
    return @intCast(u32, base[off])
        | (@intCast(u32, base[off + 1]) << 8)
        | (@intCast(u32, base[off + 2]) << 16)
        | (@intCast(u32, base[off + 3]) << 24);
}

// 1:1 GDI present for the additive RGB32 offscreen: the locked lane bytes are
// already B,G,R,0 (the BGRX DIB order), so rows are copied straight into the
// band DIB with no per-pixel expansion.
pub fn pxGdiPresentRgb32(hwnd: *void, src: *void, x: i32, y: i32, w: i32, h: i32) bool {
    if (isNull(hwnd) or isNull(src)) return false;
    if (w <= 0 or h <= 0) return true;
    var ddsd = zeroDesc();
    if (surfaceVtbl(src).GetSurfaceDesc(src, @ptrCast(*void, &ddsd)) != S_OK) return false;
    if (ddsd.dwWidth == 0 or ddsd.dwHeight == 0) return false;
    const sw: i32 = @intCast(i32, ddsd.dwWidth);
    const sh: i32 = @intCast(i32, ddsd.dwHeight);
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
            while (col < uw) : (col += 1) {
                g_px_dib[drow + col] = loadBgrx(base, sbase + (sx0 + col) * 4);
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

// CPU/GDI nearest-neighbour scaled present for RGB32: source (sw,sh) is
// expanded scale 1..4 into the fixed band DIB using pxCoreScaleMap and clipped
// to the window client, then drawn to the window DC.
pub fn pxGdiPresentRgb32Scaled(hwnd: *void, src: *void, scale: u32) bool {
    if (isNull(hwnd) or isNull(src)) return false;
    if (scale < 1 or scale > 4) return false;
    var ddsd = zeroDesc();
    if (surfaceVtbl(src).GetSurfaceDesc(src, @ptrCast(*void, &ddsd)) != S_OK) return false;
    if (ddsd.dwWidth == 0 or ddsd.dwHeight == 0) return false;
    var crc: Rect = undefined;
    if (GetClientRect(hwnd, @ptrCast(*void, &crc)) == 0) return false;
    const client_w: i32 = crc.right - crc.left;
    const client_h: i32 = crc.bottom - crc.top;
    if (client_w <= 0 or client_h <= 0) return true;
    const sc8: u8 = @intCast(u8, scale);
    const scaled = pxcore.pxCoreScaledSize(ddsd.dwWidth, ddsd.dwHeight, sc8);
    const vis = pxcore.pxCoreScaleClip(scaled.w, scaled.h,
        @intCast(u32, client_w), @intCast(u32, client_h));
    if (vis.w == 0 or vis.h == 0) return true;
    const dw: i32 = @intCast(i32, vis.w);
    const dh: i32 = @intCast(i32, vis.h);
    const uw: usize = @intCast(usize, vis.w);
    const stride: usize = uw * 4;
    const band_cap: i32 = @intCast(i32, PX_BAND_ROWS);
    const sw: i32 = @intCast(i32, ddsd.dwWidth);
    const sh: i32 = @intCast(i32, ddsd.dwHeight);
    var pixels: *void = nullVoid();
    var pitch: i32 = 0;
    if (!pxLock(src, &pixels, &pitch)) return false;
    const base: [*]u8 = @ptrCast([*]u8, pixels);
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
            const dy: i32 = row0 + @intCast(i32, r);
            var sy: i32 = pxcore.pxCoreScaleMap(dy, sc8);
            if (sy >= sh) sy = sh - 1;
            const drow = (buh - 1 - r) * uw;
            const sbase = @intCast(usize, sy) * @intCast(usize, pitch);
            var col: usize = 0;
            while (col < uw) : (col += 1) {
                var sx: i32 = pxcore.pxCoreScaleMap(@intCast(i32, col), sc8);
                if (sx >= sw) sx = sw - 1;
                g_px_dib[drow + col] =
                    loadBgrx(base, sbase + @intCast(usize, sx) * 4);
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
        var rc = SetDIBitsToDevice(dc, 0, row0,
            @intCast(u32, dw), scan_lines, 0, 0, 0, scan_lines,
            @ptrCast(*void, &g_px_dib[0]), @ptrCast(*void, &bmi), DIB_RGB_COLORS);
        if (rc != @intCast(i32, scan_lines)) {
            rc = StretchDIBits(dc, 0, row0, dw, band_h, 0, 0, dw, band_h,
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

