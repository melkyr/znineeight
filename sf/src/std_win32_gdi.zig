// std_win32_gdi.zig — shared Windows-only declaration owner for the GDI
// DC/object/blit family duplicated between std_gdi_capture and std_gfx_pal
// (P5-M2 Task 11e; design §5.3). Declaration-only: consumers import this module
// and re-export/call the shared externs. No wrapper bodies, no @cInclude, no
// extra symbols. It remains the shared DC/blit owner and now also owns the
// USER32 ScrollDC DC-scroll export used by std_gfx.
//
// Every consumer includes <windows.h>, so these declarations emit no C text and
// no injected prototype is needed. GDI symbols used by only one consumer stay
// local to that PAL (§9).

// win32 (gdi32): window/whole-screen device context; null hwnd means the
// screen. ReleaseDC returns the DC.
pub extern "stdcall" fn GetDC(hwnd: *void) *void;
pub extern "stdcall" fn ReleaseDC(hwnd: *void, hdc: *void) i32;

// win32 (gdi32): memory DC creation and object selection. SelectObject returns
// the previous object so the caller can restore it before DeleteDC.
pub extern "stdcall" fn CreateCompatibleDC(hdc: *void) *void;
pub extern "stdcall" fn SelectObject(hdc: *void, obj: *void) *void;

// win32 (gdi32): SRCCOPY-style block transfer. rop is the raster op code.
pub extern "stdcall" fn BitBlt(dest: *void, x: i32, y: i32, w: i32, h: i32, src: *void, sx: i32, sy: i32, rop: u32) i32;

// win32 (gdi32): release a memory DC and a GDI object (DIB, bitmap, font, ...).
pub extern "stdcall" fn DeleteDC(dc: *void) i32;
pub extern "stdcall" fn DeleteObject(obj: *void) i32;

// win32 (user32, not gdi32): scroll a DC rectangle by (dx,dy) pixels. The
// scroll and clip rectangles are RECT*; the update region/rect may be null.
pub extern "stdcall" fn ScrollDC(hdc: *void, dx: i32, dy: i32, scroll: *void, clip: *void, hrgn: *void, update: *void) i32;
