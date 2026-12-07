// std_gdi_capture.zig — Z98 std lib Windows GDI full-screen capture (P5-M2
// spec §8.7).
//
// Contract: screen() reads the primary screen metrics, rejects anything larger
// than 1600x1200, creates one top-down 24-bit BI_RGB DIB, BitBlt SRCCOPYs the
// screen into it, GdiFlush()es, then releases the temporary DCs. Capture.dib
// owns the GDI surface; release() calls DeleteObject. drawCursor() creates a
// temporary DC, selects the DIB, and draws the current cursor with DrawIconEx.
// GetCursorInfo is a Windows 2000-only API, so it is resolved at runtime from
// user32.dll via LoadLibraryA/GetProcAddress and is never a static import; when
// unavailable (Win98) drawCursor returns CursorFailed before touching pixels.
//
// The arena is reserved for M2 and unused: the DIB is GDI-owned and the caller
// writes rows in reverse order through std_bmp (bottom-up BMP). The C
// prototypes for the Win32/GDI symbols come from <windows.h>; Z98 emits no
// extern prototypes for a module that carries @cInclude.

const std = @import("std");

@cInclude("<windows.h>");

const win32_gdi = @import("std_win32_gdi.zig");

pub const CapError = error{ ScreenFailed, TooLarge, DibFailed, BltFailed, CursorFailed };

pub const Capture = struct {
    dib: *void,
    pixels: [*]u8,
    width: i32,
    height: i32,
    stride: i32,
};

pub const ScreenMetrics = struct { width: i32, height: i32 };

// SM_CXSCREEN / SM_CYSCREEN, BI_RGB, DIB_RGB_COLORS, SRCCOPY.
const SM_CXSCREEN: i32 = 0;
const SM_CYSCREEN: i32 = 1;
const BI_RGB: u32 = 0;
const DIB_RGB_COLORS: u32 = 0;
const SRCCOPY: u32 = 0x00CC0020;

// CURSORINFO (i386 mingw, 20 bytes): cbSize, flags, hCursor, POINT.
const CursorInfo = struct {
    cbSize: u32,
    flags: u32,
    hCursor: *void,
    ptX: i32,
    ptY: i32,
};

// BITMAPINFOHEADER (i386 mingw, 40 bytes). A 24bpp BI_RGB DIB needs only this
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

const GetCursorInfoFn = extern "stdcall" fn(info: *CursorInfo) i32;

// The seven GDI DC/object/blit calls shared with std_gfx_pal come from the
// std_win32_gdi owner; the capture-only Win32 declarations stay local (§9).
pub const GetDC = win32_gdi.GetDC;
pub const ReleaseDC = win32_gdi.ReleaseDC;
pub const CreateCompatibleDC = win32_gdi.CreateCompatibleDC;
pub const SelectObject = win32_gdi.SelectObject;
pub const BitBlt = win32_gdi.BitBlt;
pub const DeleteDC = win32_gdi.DeleteDC;
pub const DeleteObject = win32_gdi.DeleteObject;

pub extern "stdcall" fn GetSystemMetrics(index: i32) i32;
pub extern "stdcall" fn CreateDIBSection(dc: *void, bmi: *void, usage: u32, bits: **void, section: *void, offset: u32) *void;
pub extern "stdcall" fn GdiFlush() i32;
pub extern "stdcall" fn DrawIconEx(dc: *void, x: i32, y: i32, icon: *void, cx: i32, cy: i32, step: u32, brush: *void, flags: u32) i32;
pub extern "stdcall" fn LoadLibraryA(name: [*]const u8) *void;
pub extern "stdcall" fn GetProcAddress(mod: *void, name: [*]const u8) *void;
pub extern "stdcall" fn FreeLibrary(mod: *void) i32;

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn isNull(p: *void) bool {
    return @ptrToInt(p) == 0;
}

fn copyCstr(s: []const u8, out: []u8) void {
    var n: usize = s.len;
    if (n >= out.len) n = out.len - 1;
    var i: usize = 0;
    while (i < n) : (i += 1) out[i] = s[i];
    out[n] = 0;
}

pub fn screen(arena: *std.arena.Arena) CapError!Capture {
    _ = arena;
    if (!@isWindows()) return error.ScreenFailed;

    const width = GetSystemMetrics(SM_CXSCREEN);
    const height = GetSystemMetrics(SM_CYSCREEN);
    if (width <= 0 or height <= 0) return error.ScreenFailed;
    if (width > 1600 or height > 1200) return error.TooLarge;

    const stride: i32 = ((width * 24 + 31) / 32) * 4;

    const screen_dc = GetDC(nullVoid());
    if (isNull(screen_dc)) return error.ScreenFailed;
    const mem_dc = CreateCompatibleDC(screen_dc);
    if (isNull(mem_dc)) {
        _ = ReleaseDC(nullVoid(), screen_dc);
        return error.ScreenFailed;
    }

    var bmi = BitmapInfoHeader{
        .biSize = @intCast(u32, @sizeOf(BitmapInfoHeader)),
        .biWidth = width,
        .biHeight = -height,
        .biPlanes = 1,
        .biBitCount = 24,
        .biCompression = BI_RGB,
        .biSizeImage = 0,
        .biXPelsPerMeter = 0,
        .biYPelsPerMeter = 0,
        .biClrUsed = 0,
        .biClrImportant = 0,
    };

    var bits: *void = nullVoid();
    const dib = CreateDIBSection(mem_dc, @ptrCast(*void, &bmi), DIB_RGB_COLORS, &bits, nullVoid(), 0);
    if (isNull(dib) or isNull(bits)) {
        if (!isNull(dib)) _ = DeleteObject(dib);
        _ = DeleteDC(mem_dc);
        _ = ReleaseDC(nullVoid(), screen_dc);
        return error.DibFailed;
    }

    const old = SelectObject(mem_dc, dib);
    const blt = BitBlt(mem_dc, 0, 0, width, height, screen_dc, 0, 0, SRCCOPY);
    _ = GdiFlush();
    _ = SelectObject(mem_dc, old);
    _ = DeleteDC(mem_dc);
    _ = ReleaseDC(nullVoid(), screen_dc);

    if (blt == 0) {
        _ = DeleteObject(dib);
        return error.BltFailed;
    }

    return Capture{
        .dib = dib,
        .pixels = @ptrCast([*]u8, bits),
        .width = width,
        .height = height,
        .stride = stride,
    };
}

// Primary screen dimensions only. The wallpaper composer sizes its BMP from
// these and never needs a capture DC (spec §7.10): two local GetSystemMetrics
// queries, no GetDeviceCaps and no GetDC/ReleaseDC.
pub fn screenMetrics() CapError!ScreenMetrics {
    if (!@isWindows()) return error.ScreenFailed;
    const width = GetSystemMetrics(SM_CXSCREEN);
    const height = GetSystemMetrics(SM_CYSCREEN);
    if (width <= 0 or height <= 0) return error.ScreenFailed;
    return ScreenMetrics{ .width = width, .height = height };
}

pub fn release(c: *Capture) void {
    if (!isNull(c.dib)) _ = DeleteObject(c.dib);
    c.dib = nullVoid();
    c.pixels = @ptrCast([*]u8, @intToPtr(*void, 0));
    c.width = 0;
    c.height = 0;
    c.stride = 0;
}

pub fn drawCursor(c: *Capture) CapError!void {
    if (!@isWindows()) return error.CursorFailed;

    var dll_name: [16]u8 = undefined;
    copyCstr("user32.dll", dll_name[0..]);
    const lib = LoadLibraryA(@ptrCast([*]const u8, &dll_name[0]));
    if (isNull(lib)) return error.CursorFailed;

    var fn_name: [16]u8 = undefined;
    copyCstr("GetCursorInfo", fn_name[0..]);
    const proc = GetProcAddress(lib, @ptrCast([*]const u8, &fn_name[0]));
    if (isNull(proc)) {
        _ = FreeLibrary(lib);
        return error.CursorFailed;
    }
    const get_cursor_info: GetCursorInfoFn = @ptrCast(GetCursorInfoFn, proc);

    var info = CursorInfo{
        .cbSize = @intCast(u32, @sizeOf(CursorInfo)),
        .flags = 0,
        .hCursor = nullVoid(),
        .ptX = 0,
        .ptY = 0,
    };
    const got = get_cursor_info(&info);
    if (got == 0 or (info.flags & 1) == 0 or isNull(info.hCursor)) {
        _ = FreeLibrary(lib);
        return error.CursorFailed;
    }

    const mem_dc = CreateCompatibleDC(nullVoid());
    if (isNull(mem_dc)) {
        _ = FreeLibrary(lib);
        return error.CursorFailed;
    }
    const old = SelectObject(mem_dc, c.dib);
    const drew = DrawIconEx(mem_dc, info.ptX, info.ptY, info.hCursor, 0, 0, 0, nullVoid(), 0x0003);
    _ = SelectObject(mem_dc, old);
    _ = DeleteDC(mem_dc);
    _ = FreeLibrary(lib);

    if (drew == 0) return error.CursorFailed;
}
