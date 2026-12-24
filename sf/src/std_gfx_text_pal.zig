// std_gfx_text_pal.zig — Z98 std_gfx text-tier PAL leaf: palette, glyph atlas,
// theme rebuild, and run/glyph text compositing.
//
// Shared state/COM/vtables and Win32 declarations live in
// std_gfx_core_pal.zig; this leaf only carries the text helpers. The public
// names are re-exported by the std_gfx_pal.zig facade.

const core = @import("std_gfx_core_pal.zig");
const io = @import("std_io.zig");
const std_cell = @import("std_cell.zig");
const std_present = @import("std_present.zig");
const gpa_mod = @import("std_gpa.zig");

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
const TEXT_DIB_WORDS_MAX: usize = TEXT_RUN_W_MAX * @intCast(usize, TEXT_CH_MAX);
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





const State = core.State;
const Rect = core.Rect;
const BitmapInfoHeader = core.BitmapInfoHeader;
const BitmapInfoMono = core.BitmapInfoMono;
const brushFor = core.brushFor;
const GetDIBitsFn = extern "stdcall" fn(dc: *void, bmp: *void, start: u32, lines: u32, bits: *void, bmi: *void, usage: u32) i32;
const GetDC = core.GetDC;
const ReleaseDC = core.ReleaseDC;
const CreateCompatibleBitmap = core.CreateCompatibleBitmap;
const CreateBitmap = core.CreateBitmap;
const CreateCompatibleDC = core.CreateCompatibleDC;
const SelectObject = core.SelectObject;
const FillRect = core.FillRect;
const GetStockObject = core.GetStockObject;
const SetBkMode = core.SetBkMode;
const SetTextColor = core.SetTextColor;
const TextOutA = core.TextOutA;
const DeleteDC = core.DeleteDC;
const DeleteObject = core.DeleteObject;
const CreateSolidBrush = core.CreateSolidBrush;
const LoadLibraryA = core.LoadLibraryA;
const GetProcAddress = core.GetProcAddress;
const FreeLibrary = core.FreeLibrary;
const BitBlt = core.BitBlt;
const StretchDIBits = core.StretchDIBits;
const SetDIBitsToDevice = core.SetDIBitsToDevice;
const GetEnvironmentVariableA = core.GetEnvironmentVariableA;

fn copyCstr(s: []const u8, out: []u8) void {
    var n: usize = s.len;
    if (n >= out.len) n = out.len - 1;
    var i: usize = 0;
    while (i < n) : (i += 1) out[i] = s[i];
    out[n] = 0;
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

// Test-only glyph-cache override: Z98_GFX_NO_GLYPH_CACHE=1 forces the existing
// atlas/run fallback. Read once at open; default off.
fn noGlyphCacheForced() bool {
    var name: [32]u8 = undefined;
    copyCstr("Z98_GFX_NO_GLYPH_CACHE", name[0..]);
    var buf: [8]u8 = undefined;
    const n = GetEnvironmentVariableA(@ptrCast([*]const u8, &name[0]),
        @ptrCast([*]u8, &buf[0]), 8);
    return n == 1 and buf[0] == 49; // "1"
}





// Frozen §10.4: the cell mask snapshot and run DIB live in static buffers,
// bounded by the §10.1 cw/ch guard. No per-frame atlas readback.
var g_text_mask: [TEXT_MASK_BYTES_MAX]u8 = undefined;
var g_text_mask_w: u32 = 0;
var g_text_mask_h: u32 = 0;
var g_text_mask_stride: usize = 0;
var g_text_mask_ok: bool = false;
var g_text_dib: [TEXT_DIB_WORDS_MAX]u32 = undefined;
// Test-only startup override: Z98_GFX_FORCE_TEXT_FALLBACK=1 makes the run
// compositor decline so the existing per-glyph atlas loop is exercised.
var g_text_force_fallback: bool = false;

// --- Precomposed glyph cache (cell-Gfx owned, lazy 4 MiB GPA) --------------
// Entries are palette-key direct-mapped (std_present.glyphSlot), bounded at
// 8x16 pixels and stored as precomposed exact 32bpp BGRX pixels (4 bytes per
// pixel, 128 pixels = 512 bytes per entry). The 4 MiB data buffer and the
// compact-key tag table are both lazily allocated from the same cell-owned
// std_gpa.Gpa on the first windowed shared present and freed on gfxClose.
const GLYPH_SLOTS: usize = std_present.GLYPH_CACHE_SLOTS;
const GLYPH_ENTRY_PIXELS: usize = std_present.GLYPH_ENTRY_BYTES / 4;
const GLYPH_TAG_BYTES: usize = GLYPH_SLOTS * 2;
var g_glyph_gpa: gpa_mod.Gpa = undefined;
var g_glyph_data: [*]u8 = undefined;
var g_glyph_tags: [*]u16 = undefined;
var g_glyph_active: bool = false;
var g_glyph_failed: bool = false;
var g_glyph_no_cache: bool = false;

fn invalidateGlyphTags() void {
    if (!g_glyph_active) return;
    var i: usize = 0;
    while (i < GLYPH_SLOTS) : (i += 1) g_glyph_tags[i] = 65535;
}

fn freeGlyphCache() void {
    if (g_glyph_active) {
        _ = gpa_mod.gpaFree(&g_glyph_gpa, @ptrCast([*]u8, g_glyph_tags));
        _ = gpa_mod.gpaFree(&g_glyph_gpa, g_glyph_data);
        gpa_mod.gpaDeinit(&g_glyph_gpa);
        g_glyph_active = false;
    }
    g_glyph_failed = false;
}

pub fn glyphCacheEligible(st: *State) bool {
    if (g_glyph_no_cache or g_text_force_fallback) return false;
    if (!g_text_mask_ok) return false;
    if (st.cw == 0 or st.ch == 0) return false;
    if (st.cw > TEXT_CW_MAX or st.ch > TEXT_CH_MAX) return false;
    return true;
}

fn ensureGlyphCache(st: *State) bool {
    if (g_glyph_active) return true;
    if (g_glyph_failed) return false;
    if (!glyphCacheEligible(st)) return false;
    g_glyph_gpa = gpa_mod.gpaInit(gpa_mod.gpaConfigTarget32()) catch {
        g_glyph_failed = true;
        st.presenter_caps.glyph_cache = false;
        return false;
    };
    const p = gpa_mod.gpaAlloc(&g_glyph_gpa, std_present.GLYPH_CACHE_BYTES, 8) orelse {
        gpa_mod.gpaDeinit(&g_glyph_gpa);
        g_glyph_failed = true;
        st.presenter_caps.glyph_cache = false;
        return false;
    };
    const tags_raw = gpa_mod.gpaAlloc(&g_glyph_gpa, GLYPH_TAG_BYTES, 8) orelse {
        _ = gpa_mod.gpaFree(&g_glyph_gpa, p);
        gpa_mod.gpaDeinit(&g_glyph_gpa);
        g_glyph_failed = true;
        st.presenter_caps.glyph_cache = false;
        return false;
    };
    g_glyph_data = p;
    g_glyph_tags = @ptrCast([*]u16, tags_raw);
    g_glyph_active = true;
    invalidateGlyphTags();
    return true;
}

fn glyphKey(code: u8, fg: u8, bg: u8) u16 {
    const ci: u32 = @intCast(u32, code - 32);
    const v: u32 = ci * 256 + @intCast(u32, fg & 15) * 16 + @intCast(u32, bg & 15);
    return @intCast(u16, v);
}

fn bgrxFromRgb(c: u32) u32 {
    const r: u32 = c & 255;
    const g: u32 = (c >> 8) & 255;
    const b: u32 = (c >> 16) & 255;
    return b | (g << 8) | (r << 16);
}

fn precomposeGlyph(st: *State, slot: usize, code: u8, fg: u8, bg: u8, cw: u32, ch: u32) bool {
    if (!g_text_mask_ok) return false;
    const cwn: usize = @intCast(usize, cw);
    const chn: usize = @intCast(usize, ch);
    if (cwn * chn > GLYPH_ENTRY_PIXELS) return false;
    const gi: u32 = @intCast(u32, code - 32);
    const color: u32 = @intCast(u32, fg & 15);
    const fg_bgrx: u32 = bgrxFromRgb(paletteRgb(st.theme, fg & 15));
    const bg_bgrx: u32 = bgrxFromRgb(paletteRgb(st.theme, bg & 15));
    const entries: [*]u32 = @ptrCast([*]u32, g_glyph_data);
    const base: usize = slot * GLYPH_ENTRY_PIXELS;
    var row: usize = 0;
    while (row < chn) : (row += 1) {
        const atlas_row: u32 = color * ch + @intCast(u32, row);
        const my: usize = @intCast(usize, g_text_mask_h - 1 - atlas_row);
        const mbase: usize = my * g_text_mask_stride;
        const mxs: usize = @intCast(usize, gi * cw);
        var col: usize = 0;
        while (col < cwn) : (col += 1) {
            const mx: usize = mxs + col;
            const mbyte: u8 = g_text_mask[mbase + (mx >> 3)];
            const glyph: bool = (mbyte & TEXT_BIT[mx & 7]) == 0;
            var word: u32 = bg_bgrx;
            if (glyph) word = fg_bgrx;
            entries[base + row * cwn + col] = word;
        }
    }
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

pub fn buildAtlas(st: *State) bool {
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
    g_glyph_failed = false;
    invalidateGlyphTags();
    if (st.presenter_kind == .glyph) st.presenter_caps.glyph_cache = glyphCacheEligible(st);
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
    g_glyph_failed = false;
    invalidateGlyphTags();
    if (st.presenter_kind == .glyph) st.presenter_caps.glyph_cache = glyphCacheEligible(st);
    return true;
}

pub fn getTheme(st: *State) u8 {
    return st.theme;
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
    const dib_bytes: [*]u8 = @ptrCast([*]u8, &g_text_dib[0]);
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
                        dib_bytes[do] = fg_b;
                        dib_bytes[do + 1] = fg_g;
                        dib_bytes[do + 2] = fg_r;
                    } else {
                        dib_bytes[do] = bg_b;
                        dib_bytes[do + 1] = bg_g;
                        dib_bytes[do + 2] = bg_r;
                    }
                    dib_bytes[do + 3] = 0;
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
    core.statsAddTextRun(st, runs);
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
        core.statsAddGlyphBlit(st);
        if (!st.atlas_used) {
            st.atlas_used = true;
            logLine("glyph-atlas present active");
        }
    }
}

// Cached run draw: precomposed palette-key glyph entries are copied row-by-row
// into the 32bpp run DIB before one StretchDIBits per chunk. Returns false
// (without counters) so drawCellRun can fall back to the atlas/run path.
fn drawCellRunCached(st: *State, x_cell: u32, y_cell: u32, cells: []const std_cell.Cell,
    fg: u8, bg: u8, cw: u32, ch: u32) bool {
    if (isNull(st.hdc)) return false;
    if (!g_text_mask_ok) return false;
    if (cw == 0 or ch == 0 or cw > TEXT_CW_MAX or ch > TEXT_CH_MAX) return false;
    if (g_text_mask_w != GLYPH_COUNT * cw or g_text_mask_h != ATLAS_COLORS * ch) return false;
    if (TEXT_CHUNK * @intCast(usize, cw) > 2048) return false;
    if (!ensureGlyphCache(st)) return false;
    const entries: [*]u32 = @ptrCast([*]u32, g_glyph_data);
    const dib_words: [*]u32 = @ptrCast([*]u32, &g_text_dib[0]);
    const cwn: usize = @intCast(usize, cw);
    const chn: usize = @intCast(usize, ch);
    var runs: u32 = 0;
    var hits: u32 = 0;
    var misses: u32 = 0;
    var blits: u32 = 0;
    var off: usize = 0;
    while (off < cells.len) {
        var n: usize = cells.len - off;
        if (n > TEXT_CHUNK) n = TEXT_CHUNK;
        const dw: usize = n * cwn;
        const stride: usize = dw * 4;
        const bytes: usize = stride * chn;
        if (bytes > TEXT_DIB_BYTES_MAX) return false;
        var gi_idx: usize = 0;
        while (gi_idx < n) : (gi_idx += 1) {
            var code: u32 = @intCast(u32, cells[off + gi_idx].ch);
            if (code < GLYPH_FIRST or code > GLYPH_LAST) code = 63;
            const code8: u8 = @intCast(u8, code);
            const slot = std_present.glyphSlot(code8, fg, bg);
            const key = glyphKey(code8, fg, bg);
            if (g_glyph_tags[slot] != key) {
                if (!precomposeGlyph(st, slot, code8, fg, bg, cw, ch)) return false;
                g_glyph_tags[slot] = key;
                misses += 1;
            } else {
                hits += 1;
            }
            blits += 1;
            var row: usize = 0;
            while (row < chn) : (row += 1) {
                const drow_words: usize = (chn - 1 - row) * dw;
                const base: usize = slot * GLYPH_ENTRY_PIXELS + row * cwn;
                const dst: usize = drow_words + gi_idx * cwn;
                var col: usize = 0;
                while (col < cwn) : (col += 1) {
                    dib_words[dst + col] = entries[base + col];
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
        const dx: i32 = @intCast(i32, x_cell * cw + @intCast(u32, off) * cw);
        const rc = StretchDIBits(st.hdc, dx, @intCast(i32, y_cell * ch),
            @intCast(i32, dw), @intCast(i32, chn),
            0, 0, @intCast(i32, dw), @intCast(i32, chn),
            @ptrCast(*void, &g_text_dib[0]), @ptrCast(*void, &bmi), DIB_RGB_COLORS, SRCCOPY);
        if (rc <= 0) return false;
        runs += 1;
        off += n;
    }
    if (runs == 0) return false;
    st.stats.cell_runs += runs;
    st.stats.glyph_cache_hits += hits;
    st.stats.glyph_cache_misses += misses;
    st.stats.glyph_blits += blits;
    if (!st.atlas_used) {
        st.atlas_used = true;
        logLine("glyph-atlas present active");
    }
    return true;
}

// Shared cell run fallback: repaint the run through the existing atlas/run or
// per-glyph text path, preserving legacy counters and grid semantics.
fn drawCellRunFallback(st: *State, x_cell: u32, y_cell: u32, cells: []const std_cell.Cell,
    fg: u8, bg: u8, cw: u32, ch: u32) bool {
    if (cells.len == 0) return true;
    var off: usize = 0;
    var buf: [TEXT_CHUNK]u8 = undefined;
    while (off < cells.len) {
        var n: usize = cells.len - off;
        if (n > TEXT_CHUNK) n = TEXT_CHUNK;
        var j: usize = 0;
        while (j < n) : (j += 1) buf[j] = cells[off + j].ch;
        const px: i32 = @intCast(i32, x_cell * cw + @intCast(u32, off) * cw);
        drawText(st, px, @intCast(i32, y_cell * ch), buf[0..n], fg, bg, cw, ch);
        off += n;
    }
    return true;
}

pub fn drawCellRun(st: *State, run: *const std_cell.Run) bool {
    if (run.len == 0 or run.cells.len == 0) return true;
    if (isNull(st.hdc)) return false;
    if (st.cw == 0 or st.ch == 0) return false;
    if (st.presenter_kind == .glyph and st.presenter_caps.glyph_cache
        and glyphCacheEligible(st)) {
        if (ensureGlyphCache(st)) {
            if (drawCellRunCached(st, run.x, run.y, run.cells, run.fg, run.bg,
                st.cw, st.ch)) {
                return true;
            }
        }
    }
    return drawCellRunFallback(st, run.x, run.y, run.cells, run.fg, run.bg,
        st.cw, st.ch);
}

pub fn drawText(st: *State, px: i32, py: i32, s: []const u8, fg: u8, bg: u8, cw: u32, ch: u32) void {
    if (s.len == 0) return;
    if (isNull(st.hdc)) return;
    if (drawTextRun(st, px, py, s, fg, bg, cw, ch)) return;
    drawTextGlyphs(st, px, py, s, fg, bg, cw, ch);
}

pub fn resetTextState() void {
    resetTextMask();
    g_text_force_fallback = false;
    g_glyph_no_cache = false;
    freeGlyphCache();
}

pub fn prepareOpen() void {
    resetTextMask();
    g_text_force_fallback = textFallbackForced();
    g_glyph_no_cache = noGlyphCacheForced();
    freeGlyphCache();
    g_glyph_failed = false;
}

pub fn shutdown(st: *State) void {
    releaseAtlas(st);
    resetTextMask();
    freeGlyphCache();
}

