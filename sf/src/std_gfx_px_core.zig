// std_gfx_px_core.zig — Z98 pure pixel core for the UNDERSANDED M9 tier.
//
// No Windows headers, no gfx/pal imports, no heap, no owned canvas backing, no
// file I/O: software clipping, 565/RGB32 writes, indexed->LUT blits, the §27
// bar math, the pitch-tight framebuffer dump, and the buffer-agnostic
// memory-target API. The Windows wrapper std_gfx_px.zig re-exports these
// symbols, owns the lazy GPA canvas for public memory opens, and adds the
// DirectDraw present path.
//
// Surface/Sprite/PxError are spec §23.1 verbatim. Memory opens accept a
// caller-owned pixel slice sized for w*h*bpp and point the Gfx state at it;
// the core allocates nothing and owns no canvas storage.

const std_present = @import("std_present.zig");

pub const PxError = error{ OpenFailed, SurfaceFailed, LockFailed, OutOfMemory };

pub const PresenterInfo = std_present.PresenterInfo;
pub const PresenterCaps = std_present.PresenterCaps;
pub const PresenterStats = std_present.PresenterStats;
pub const PresenterKind = std_present.PresenterKind;

pub const PixelFormat = enum(u8) { rgb565, rgb32 };

pub const Surface = struct {
    pixels: [*]u8,
    pitch: i32,
    w: u32,
    h: u32,
};

pub const Surface32 = struct {
    pixels: [*]u32,
    pitch: i32,
    w: u32,
    h: u32,
};

pub const PxSize = struct {
    w: u32,
    h: u32,
};

pub const Sprite = struct {
    w: u32,
    h: u32,
    idx: [*]const u8,
    lut: [*]const u16,
    key: u8,
};

pub const Bar = struct {
    fill: i32,
    red: i32,
};

pub const PxRect = struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
};

pub const GlyphFont = struct {
    bits: [*]const u8,
    glyph_bytes: u32,
    first_char: u8,
    count: u32,
    w: i32,
    h: i32,
};

pub const PxWork = struct {
    fill_span_rows: u32,
    // Reserved, always zero: pxCoreFill has no per-pixel fallback body; a
    // 0/1-pixel head or odd tail stored with storePixel still counts as a span
    // row. Expected zeros in spec §10.6 are frozen.
    fill_pixel_rows: u32,
    blit_copy_rows: u32,
    blit_scan_rows: u32,
    glyph_run_calls: u32,
    glyph_run_cells: u32,
    glyph_single_calls: u32,
};

pub const MAX_PX_W: u32 = 640;
pub const MAX_PX_H: u32 = 480;
pub const MAX_PX_BYTES: usize = 640 * 480 * 2;

// Windowed px ceiling. Memory opens validate against MAX_PX_W/H (caller-owned
// buffer), while gfxPxOpen may create any 1..MAX_VIEW_W x MAX_VIEW_H client.
pub const MAX_VIEW_W: u32 = 1600;
pub const MAX_VIEW_H: u32 = 1200;

// The Windows wrapper shares this state type. The COM/window handles are
// opaque `*void` here (and only here) so the pure core stays free of Windows
// headers and of std_gfx/std_gfx_pal imports.
pub const GfxState = struct {
    pixels: [*]u8,
    pitch: i32,
    w: u32,
    h: u32,
    mem_only: bool,
    opened: bool,
    win: *void,
    dd7: *void,
    primary: *void,
    px_surface: *void,
    pst: *void,
    locked: bool,
    owned: bool,
    fallback: bool,
    gdi_fallback: bool,
    d3d7_active: bool,
    surface_lost: bool,
    needs_full_repaint: bool,
    unlocked_logged: bool,
    present_failed_logged: bool,
    format: PixelFormat,
    stats: PresenterStats,
    damage: [32]PxRect,
    damage_count: u8,
    stage_surface: *void,
    stage_w: u32,
    stage_h: u32,
};

pub const Gfx = struct { opaque: *GfxState };

var g_state: GfxState = undefined;
var g_gfx: Gfx = undefined;
var g_blit_row: [MAX_PX_W]u16 = undefined;
var g_px_work: PxWork = PxWork{
    .fill_span_rows = 0,
    .fill_pixel_rows = 0,
    .blit_copy_rows = 0,
    .blit_scan_rows = 0,
    .glyph_run_calls = 0,
    .glyph_run_cells = 0,
    .glyph_single_calls = 0,
};

pub fn pxCoreWorkReset() void {
    g_px_work.fill_span_rows = 0;
    g_px_work.fill_pixel_rows = 0;
    g_px_work.blit_copy_rows = 0;
    g_px_work.blit_scan_rows = 0;
    g_px_work.glyph_run_calls = 0;
    g_px_work.glyph_run_cells = 0;
    g_px_work.glyph_single_calls = 0;
}

pub fn pxCoreWorkGet() PxWork {
    return g_px_work;
}

pub fn pxCoreSurface(s: *GfxState) Surface {
    return Surface{
        .pixels = s.pixels,
        .pitch = s.pitch,
        .w = s.w,
        .h = s.h,
    };
}

pub fn pxCoreSurface32(s: *GfxState) Surface32 {
    return Surface32{
        .pixels = @ptrCast([*]u32, s.pixels),
        .pitch = s.pitch,
        .w = s.w,
        .h = s.h,
    };
}

pub fn pxCoreStatsReset(s: *GfxState) void {
    std_present.PresenterStatsReset(&s.stats);
}

pub fn pxCorePresenterInfo(s: *GfxState) PresenterInfo {
    var kind: PresenterKind = .memory;
    if (!s.mem_only) kind = .gdi;
    var hardware_scale = false;
    if (s.d3d7_active) {
        kind = .d3d7;
        hardware_scale = true;
    }
    return PresenterInfo{
        .kind = kind,
        .caps = PresenterCaps{
            .hardware_scroll = false,
            .hardware_scale = hardware_scale,
            .glyph_cache = false,
        },
        .name = std_present.presenterName(kind),
    };
}

pub fn pxCoreSetD3d7(s: *GfxState, active: bool) void {
    s.d3d7_active = active;
    if (active) s.fallback = false;
}

pub fn pxCoreD3d7Active(s: *GfxState) bool {
    return s.d3d7_active;
}

pub fn pxCorePixelFormatOk(format: u8) bool {
    return format == @enumToInt(PixelFormat.rgb565) or
        format == @enumToInt(PixelFormat.rgb32);
}

pub fn pxCorePixelFormatBpp(format: u8) u32 {
    if (format == @enumToInt(PixelFormat.rgb565)) return 2;
    if (format == @enumToInt(PixelFormat.rgb32)) return 4;
    return 0;
}

pub fn pxCoreD3d7PixelFilterOk(filter: u8) bool {
    return filter == 0;
}

// Validate a D3D7 pixel present request against the texture and shared
// nearest-only filter rule. Destination coordinates may extend past the
// target/client for scaled clipping; the source rect must be inside the
// texture and 1:1/damage presents pass matching dest/source rects.
pub fn pxCoreD3d7PresentRectOk(tex_w: u32, tex_h: u32,
    x: i32, y: i32, w: i32, h: i32,
    sx: i32, sy: i32, sw: i32, sh: i32, filter: u8) bool {
    if (!pxCoreD3d7PixelFilterOk(filter)) return false;
    if (tex_w == 0 or tex_h == 0) return false;
    if (w <= 0 or h <= 0 or sw <= 0 or sh <= 0) return false;
    if (sx < 0 or sy < 0) return false;
    const tw: u64 = @intCast(u64, tex_w);
    const th: u64 = @intCast(u64, tex_h);
    const sxu: u64 = @intCast(u64, sx);
    const syu: u64 = @intCast(u64, sy);
    const swu: u64 = @intCast(u64, sw);
    const shu: u64 = @intCast(u64, sh);
    if (sxu + swu > tw) return false;
    if (syu + shu > th) return false;
    const xu: i64 = @intCast(i64, x);
    const yu: i64 = @intCast(i64, y);
    const wu: i64 = @intCast(i64, w);
    const hu: i64 = @intCast(i64, h);
    if (xu < -32768 or yu < -32768 or xu > 32767 or yu > 32767) return false;
    if (xu + wu > 32767 or yu + hu > 32767) return false;
    return true;
}

// Surface-lost / full-repaint flag state lives in the shared GfxState so the
// Windows wrapper and the headless memory target use one representation. The
// core only flips flags; the wrapper owns the COM Restore/re-lock sequence.
pub fn pxCoreMarkSurfaceLost(s: *GfxState) void {
    s.surface_lost = true;
}

pub fn pxCoreSurfaceLost(s: *GfxState) bool {
    return s.surface_lost;
}

pub fn pxCoreMarkRestored(s: *GfxState) void {
    s.surface_lost = false;
    s.needs_full_repaint = true;
}

pub fn pxCoreNeedsFullRepaint(s: *GfxState) bool {
    return s.needs_full_repaint;
}

pub fn pxCoreClearFullRepaint(s: *GfxState) void {
    s.needs_full_repaint = false;
}

pub fn pxCoreDamageClear(s: *GfxState) void {
    s.damage_count = 0;
}

fn nullPtr() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn storePixel(row: [*]u8, x: i32, px: u16) void {
    const off = @intCast(usize, x * 2);
    row[off] = @intCast(u8, px & 0xFF);
    row[off + 1] = @intCast(u8, (px >> 8) & 0xFF);
}

// Fill one clipped row through aligned u32 pixel pairs. Pixels are little-endian
// 565 (low u16 = left pixel), so each pair is px | (px << 16). A 0/1-pixel head
// and an odd tail are stored with storePixel; only the body uses u32 stores.
fn fillRowPairs(row: [*]u8, x0: i32, x1: i32, px: u16) void {
    var xx = x0;
    const base = @ptrToInt(row);
    while (xx < x1) {
        const addr = base + @intCast(usize, xx) * 2;
        if ((addr & 3) == 0) break;
        storePixel(row, xx, px);
        xx += 1;
    }
    if (xx < x1) {
        const word: u32 = @intCast(u32, px) | (@intCast(u32, px) << 16);
        var p = @ptrCast([*]u32, row + @intCast(usize, xx) * 2);
        const pairs = (x1 - xx) / 2;
        var j: i32 = 0;
        while (j < pairs) : (j += 1) {
            p[@intCast(usize, j)] = word;
        }
        xx += pairs * 2;
        if (xx < x1) storePixel(row, xx, px);
    }
}

// Copy a key-free expanded row (src[0..count] u16 pixels) to dst starting at
// dst_x0 through aligned u32 pairs, with a 0/1-pixel head and an odd tail.
fn copyRowU16(dst: [*]u8, dst_x0: i32, count: i32, src: [*]const u16) void {
    var i: i32 = 0;
    const base = @ptrToInt(dst);
    while (i < count) {
        const addr = base + @intCast(usize, dst_x0 + i) * 2;
        if ((addr & 3) == 0) break;
        storePixel(dst, dst_x0 + i, src[@intCast(usize, i)]);
        i += 1;
    }
    if (i < count) {
        var p = @ptrCast([*]u32, dst + @intCast(usize, dst_x0 + i) * 2);
        const pairs = (count - i) / 2;
        var j: i32 = 0;
        while (j < pairs) : (j += 1) {
            const lo = @intCast(u32, src[@intCast(usize, i + j * 2)]);
            const hi = @intCast(u32, src[@intCast(usize, i + j * 2 + 1)]);
            p[@intCast(usize, j)] = lo | (hi << 16);
        }
        i += pairs * 2;
        if (i < count) storePixel(dst, dst_x0 + i, src[@intCast(usize, i)]);
    }
}

pub fn pxCoreFill(sf: *Surface, x: i32, y: i32, w: i32, h: i32, px: u16) void {
    if (w <= 0 or h <= 0) return;
    var x0 = x;
    var y0 = y;
    var x1 = x + w;
    var y1 = y + h;
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    const sw = @intCast(i32, sf.w);
    const sh = @intCast(i32, sf.h);
    if (x1 > sw) x1 = sw;
    if (y1 > sh) y1 = sh;
    if (x0 >= x1 or y0 >= y1) return;
    var yy = y0;
    while (yy < y1) : (yy += 1) {
        const row = sf.pixels + @intCast(usize, yy) * @intCast(usize, sf.pitch);
        fillRowPairs(row, x0, x1, px);
        g_px_work.fill_span_rows += 1;
    }
}

pub fn pxCoreFill32(sf: *Surface32, x: i32, y: i32, w: i32, h: i32, px: u32) void {
    if (w <= 0 or h <= 0) return;
    var x0 = x;
    var y0 = y;
    var x1 = x + w;
    var y1 = y + h;
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    const sw: i32 = @intCast(i32, sf.w);
    const sh: i32 = @intCast(i32, sf.h);
    if (x1 > sw) x1 = sw;
    if (y1 > sh) y1 = sh;
    if (x0 >= x1 or y0 >= y1) return;
    const lane: u32 = px & 0x00FFFFFF;
    const stride_words: i32 = sf.pitch / 4;
    var yy = y0;
    while (yy < y1) : (yy += 1) {
        const off = @intCast(usize, yy * stride_words);
        var xx = x0;
        while (xx < x1) : (xx += 1) {
            sf.pixels[off + @intCast(usize, xx)] = lane;
        }
    }
}

// Pure pre-D3D7 scaling geometry. Filter 0 is nearest; other values are
// reserved for the Phase D D3D7 bilinear path and rejected here.
pub fn pxCoreScaleValid(scale: u8, filter: u8) bool {
    return scale >= 1 and scale <= 4 and filter == 0;
}

pub fn pxCoreScaledSize(w: u32, h: u32, scale: u8) PxSize {
    if (scale < 1 or scale > 4) return PxSize{ .w = 0, .h = 0 };
    const s: u32 = @intCast(u32, scale);
    return PxSize{ .w = w * s, .h = h * s };
}

pub fn pxCoreScaleMap(dst: i32, scale: u8) i32 {
    if (dst <= 0) return 0;
    if (scale < 1) return dst;
    return dst / @intCast(i32, scale);
}

pub fn pxCoreScaleClip(dst_w: u32, dst_h: u32, client_w: u32, client_h: u32) PxSize {
    var w = dst_w;
    var h = dst_h;
    if (client_w < w) w = client_w;
    if (client_h < h) h = client_h;
    return PxSize{ .w = w, .h = h };
}

// Nearest-neighbour scale the top-left copy_w x copy_h region of dst from src,
// preserving the 0x00RRGGBB lane and honoring both byte pitches.
pub fn pxCoreScaleNearest32(src: *const Surface32, dst: *Surface32,
    scale: u8, copy_w: u32, copy_h: u32) bool {
    if (scale < 1 or scale > 4) return false;
    if (src.w == 0 or src.h == 0 or dst.w == 0 or dst.h == 0) return false;
    var cw = copy_w;
    var ch = copy_h;
    if (cw > dst.w) cw = dst.w;
    if (ch > dst.h) ch = dst.h;
    if (cw == 0 or ch == 0) return true;
    const sstride: i32 = src.pitch / 4;
    const dstride: i32 = dst.pitch / 4;
    if (sstride <= 0 or dstride <= 0) return false;
    var dy: u32 = 0;
    while (dy < ch) : (dy += 1) {
        var sy: i32 = pxCoreScaleMap(@intCast(i32, dy), scale);
        if (sy >= @intCast(i32, src.h)) sy = @intCast(i32, src.h) - 1;
        const soff = @intCast(usize, sy * sstride);
        const doff = @intCast(usize, @intCast(i32, dy) * dstride);
        var dx: u32 = 0;
        while (dx < cw) : (dx += 1) {
            var sx: i32 = pxCoreScaleMap(@intCast(i32, dx), scale);
            if (sx >= @intCast(i32, src.w)) sx = @intCast(i32, src.w) - 1;
            dst.pixels[doff + @intCast(usize, dx)] =
                src.pixels[soff + @intCast(usize, sx)] & 0x00FFFFFF;
        }
    }
    return true;
}

pub fn pxCoreBlitPart(sf: *Surface, dx: i32, dy: i32, s: *const Sprite,
    sx: i32, sy: i32, sw: i32, sh: i32) void {
    if (sw <= 0 or sh <= 0) return;
    var sx0 = sx;
    var sy0 = sy;
    var dx0 = dx;
    var dy0 = dy;
    var w0 = sw;
    var h0 = sh;
    const sprite_w = @intCast(i32, s.w);
    const sprite_h = @intCast(i32, s.h);

    if (sx0 < 0) {
        const cut = 0 - sx0;
        sx0 = 0;
        dx0 += cut;
        w0 -= cut;
    }
    if (sy0 < 0) {
        const cut = 0 - sy0;
        sy0 = 0;
        dy0 += cut;
        h0 -= cut;
    }
    if (w0 <= 0 or h0 <= 0) return;
    if (sx0 + w0 > sprite_w) w0 = sprite_w - sx0;
    if (sy0 + h0 > sprite_h) h0 = sprite_h - sy0;
    if (w0 <= 0 or h0 <= 0) return;

    if (dx0 < 0) {
        const cut = 0 - dx0;
        dx0 = 0;
        sx0 += cut;
        w0 -= cut;
    }
    if (dy0 < 0) {
        const cut = 0 - dy0;
        dy0 = 0;
        sy0 += cut;
        h0 -= cut;
    }
    if (w0 <= 0 or h0 <= 0) return;

    const dest_w = @intCast(i32, sf.w);
    const dest_h = @intCast(i32, sf.h);
    if (dx0 + w0 > dest_w) w0 = dest_w - dx0;
    if (dy0 + h0 > dest_h) h0 = dest_h - dy0;
    if (w0 <= 0 or h0 <= 0) return;

    const max_scratch_w: i32 = @intCast(i32, MAX_PX_W);
    var y: i32 = 0;
    while (y < h0) : (y += 1) {
        const srow = @intCast(usize, sy0 + y) * @intCast(usize, s.w);
        const drow = sf.pixels + @intCast(usize, dy0 + y) * @intCast(usize, sf.pitch);
        var has_key = false;
        var x: i32 = 0;
        while (x < w0) : (x += 1) {
            const k = s.idx[srow + @intCast(usize, sx0 + x)];
            if (k == s.key) {
                has_key = true;
                break;
            }
        }
        if (!has_key and w0 <= max_scratch_w) {
            var i: i32 = 0;
            while (i < w0) : (i += 1) {
                const k = s.idx[srow + @intCast(usize, sx0 + i)];
                g_blit_row[@intCast(usize, i)] = s.lut[@intCast(usize, k)];
            }
            copyRowU16(drow, dx0, w0, @ptrCast([*]const u16, &g_blit_row[0]));
            g_px_work.blit_copy_rows += 1;
        } else {
            var x2: i32 = 0;
            while (x2 < w0) : (x2 += 1) {
                const k = s.idx[srow + @intCast(usize, sx0 + x2)];
                if (k != s.key) {
                    const px = s.lut[@intCast(usize, k)];
                    storePixel(drow, dx0 + x2, px);
                }
            }
            g_px_work.blit_scan_rows += 1;
        }
    }
}

pub fn pxCoreBlit(sf: *Surface, dx: i32, dy: i32, s: *const Sprite) void {
    pxCoreBlitPart(sf, dx, dy, s, 0, 0,
        @intCast(i32, s.w), @intCast(i32, s.h));
}

// 1bpp glyph blit: `bits` is `h` rows of `w` bits (w <= 8), one byte per row,
// MSB = leftmost pixel. Every cell writes fg or bg, so callers get a solid
// glyph cell (the art font's 8x16 atlas uses w=8, h=16). Clipped like fill.
pub fn pxCoreBlit1bpp(sf: *Surface, dx: i32, dy: i32, bits: [*]const u8,
    w: i32, h: i32, fg: u16, bg: u16) void {
    g_px_work.glyph_single_calls += 1;
    if (w <= 0 or h <= 0 or w > 8) return;
    var x0 = dx;
    var y0 = dy;
    var x1 = dx + w;
    var y1 = dy + h;
    var sx: i32 = 0;
    var sy: i32 = 0;
    if (x0 < 0) {
        sx = 0 - x0;
        x0 = 0;
    }
    if (y0 < 0) {
        sy = 0 - y0;
        y0 = 0;
    }
    const sw = @intCast(i32, sf.w);
    const sh = @intCast(i32, sf.h);
    if (x1 > sw) x1 = sw;
    if (y1 > sh) y1 = sh;
    if (x0 >= x1 or y0 >= y1) return;

    var yy = y0;
    while (yy < y1) : (yy += 1) {
        const row = sf.pixels + @intCast(usize, yy) * @intCast(usize, sf.pitch);
        const brow = bits[@intCast(usize, sy + (yy - y0))];
        var xx = x0;
        while (xx < x1) : (xx += 1) {
            const bit_x = sx + (xx - x0);
            const shift: u32 = @intCast(u32, bit_x);
            const mask: u8 = @intCast(u8, @intCast(u32, 128) >> shift);
            if ((brow & mask) != 0) {
                storePixel(row, xx, fg);
            } else {
                storePixel(row, xx, bg);
            }
        }
    }
}

// Transparent 1bpp glyph blit (M16/P46): only set bits write fg; clear bits
// leave the underlying pixel untouched. Same clipping/bit order as the solid
// glyph blit, so the page can ink text over the resident zone background.
pub fn pxCoreBlit1bppT(sf: *Surface, dx: i32, dy: i32, bits: [*]const u8,
    w: i32, h: i32, fg: u16) void {
    g_px_work.glyph_single_calls += 1;
    if (w <= 0 or h <= 0 or w > 8) return;
    var x0 = dx;
    var y0 = dy;
    var x1 = dx + w;
    var y1 = dy + h;
    var sx: i32 = 0;
    var sy: i32 = 0;
    if (x0 < 0) {
        sx = 0 - x0;
        x0 = 0;
    }
    if (y0 < 0) {
        sy = 0 - y0;
        y0 = 0;
    }
    const sw = @intCast(i32, sf.w);
    const sh = @intCast(i32, sf.h);
    if (x1 > sw) x1 = sw;
    if (y1 > sh) y1 = sh;
    if (x0 >= x1 or y0 >= y1) return;

    var yy = y0;
    while (yy < y1) : (yy += 1) {
        const row = sf.pixels + @intCast(usize, yy) * @intCast(usize, sf.pitch);
        const brow = bits[@intCast(usize, sy + (yy - y0))];
        var xx = x0;
        while (xx < x1) : (xx += 1) {
            const bit_x = sx + (xx - x0);
            const shift: u32 = @intCast(u32, bit_x);
            const mask: u8 = @intCast(u8, @intCast(u32, 128) >> shift);
            if ((brow & mask) != 0) storePixel(row, xx, fg);
        }
    }
}

// Glyph-table index for one code: out-of-range codes substitute '?' (63),
// matching the cell path's sanitisation. The table is a flat byte array with
// `glyph_bytes` bytes per cell.
fn glyphOffset(code_in: u8, font: *const GlyphFont) usize {
    var idx: i32 = @intCast(i32, code_in) - @intCast(i32, font.first_char);
    if (idx < 0 or idx >= @intCast(i32, font.count)) {
        idx = 63 - @intCast(i32, font.first_char);
    }
    if (idx < 0 or idx >= @intCast(i32, font.count)) idx = 0;
    return @intCast(usize, idx) * @intCast(usize, font.glyph_bytes);
}

fn glyphBlank(off: usize, font: *const GlyphFont) bool {
    var b: u32 = 0;
    while (b < font.glyph_bytes) : (b += 1) {
        if (font.bits[off + @intCast(usize, b)] != 0) return false;
    }
    return true;
}

// One run entry: clip the run once, skip blank and wholly-outside cells, and
// advance by font.w. Solid pre-fills the visible run rect with bg through the
// span-row path (internal; fill_* counters untouched) then inks set bits;
// transparent inks set bits only. Cell byte output matches the per-glyph blits.
fn glyphRunBody(sf: *Surface, dx: i32, dy: i32, text: []const u8,
    font: *const GlyphFont, fg: u16, bg: u16, solid: bool) void {
    if (text.len == 0) return;
    if (font.w <= 0 or font.h <= 0) return;
    const sw = @intCast(i32, sf.w);
    const sh = @intCast(i32, sf.h);
    var y0 = dy;
    if (y0 < 0) y0 = 0;
    var y1 = dy + font.h;
    if (y1 > sh) y1 = sh;
    if (y0 >= y1) return;

    if (solid) {
        var rx0 = dx;
        if (rx0 < 0) rx0 = 0;
        var rx1 = dx + @intCast(i32, text.len) * font.w;
        if (rx1 > sw) rx1 = sw;
        if (rx0 < rx1) {
            var yy = y0;
            while (yy < y1) : (yy += 1) {
                const row = sf.pixels + @intCast(usize, yy) * @intCast(usize, sf.pitch);
                fillRowPairs(row, rx0, rx1, bg);
            }
        }
    }

    const row_stride: i32 = @intCast(i32, font.glyph_bytes) / font.h;
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        const gx = dx + @intCast(i32, i) * font.w;
        var gx0 = gx;
        if (gx0 < 0) gx0 = 0;
        var gx1 = gx + font.w;
        if (gx1 > sw) gx1 = sw;
        if (gx0 >= gx1) continue;
        const off = glyphOffset(text[i], font);
        if (glyphBlank(off, font)) continue;
        g_px_work.glyph_run_cells += 1;
        var yy = y0;
        while (yy < y1) : (yy += 1) {
            const row = sf.pixels + @intCast(usize, yy) * @intCast(usize, sf.pitch);
            const gbase = off + @intCast(usize, (yy - dy) * row_stride);
            var xx = gx0;
            while (xx < gx1) : (xx += 1) {
                const bit_x = xx - gx;
                const byte_i = @intCast(usize, bit_x / 8);
                const shift = @intCast(u32, bit_x % 8);
                const brow = font.bits[gbase + byte_i];
                const mask: u8 = @intCast(u8, @intCast(u32, 128) >> shift);
                if ((brow & mask) != 0) storePixel(row, xx, fg);
            }
        }
    }
}

pub fn pxCoreGlyphRun(sf: *Surface, dx: i32, dy: i32, text: []const u8,
    font: *const GlyphFont, fg: u16, bg: u16) void {
    g_px_work.glyph_run_calls += 1;
    glyphRunBody(sf, dx, dy, text, font, fg, bg, true);
}

pub fn pxCoreGlyphRunT(sf: *Surface, dx: i32, dy: i32, text: []const u8,
    font: *const GlyphFont, fg: u16) void {
    g_px_work.glyph_run_calls += 1;
    glyphRunBody(sf, dx, dy, text, font, fg, 0, false);
}

fn rectTouch(a: PxRect, b: PxRect) bool {
    return a.x <= b.x + b.w and b.x <= a.x + a.w
        and a.y <= b.y + b.h and b.y <= a.y + a.h;
}

fn rectMerge(a: PxRect, b: PxRect) PxRect {
    var x0 = a.x;
    var y0 = a.y;
    var x1 = a.x + a.w;
    var y1 = a.y + a.h;
    if (b.x < x0) x0 = b.x;
    if (b.y < y0) y0 = b.y;
    if (b.x + b.w > x1) x1 = b.x + b.w;
    if (b.y + b.h > y1) y1 = b.y + b.h;
    return PxRect{ .x = x0, .y = y0, .w = x1 - x0, .h = y1 - y0 };
}

// Record one clipped damage rect into the fixed 32-entry pending list.
// Touching entries are merged immediately; a 33rd disjoint rect overflows to
// the existing full-repaint flag and clears the list. No allocation.
fn damageAdd(s: *GfxState, x: i32, y: i32, w: i32, h: i32) void {
    if (w <= 0 or h <= 0) return;
    var x0 = x;
    var y0 = y;
    var x1 = x + w;
    var y1 = y + h;
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    const sw: i32 = @intCast(i32, s.w);
    const sh: i32 = @intCast(i32, s.h);
    if (x1 > sw) x1 = sw;
    if (y1 > sh) y1 = sh;
    if (x0 >= x1 or y0 >= y1) return;
    var r = PxRect{ .x = x0, .y = y0, .w = x1 - x0, .h = y1 - y0 };
    var merged = false;
    var i: usize = 0;
    var n: usize = @intCast(usize, s.damage_count);
    while (i < n) {
        if (rectTouch(r, s.damage[i])) {
            r = rectMerge(r, s.damage[i]);
            var k = i;
            while (k + 1 < n) : (k += 1) {
                s.damage[k] = s.damage[k + 1];
            }
            n -= 1;
            s.damage_count = @intCast(u8, n);
            merged = true;
            i = 0;
        } else {
            i += 1;
        }
    }
    if (merged) {
        s.damage[n] = r;
        s.damage_count = @intCast(u8, n + 1);
        return;
    }
    if (n >= 32) {
        s.damage_count = 0;
        s.needs_full_repaint = true;
        return;
    }
    s.damage[n] = r;
    s.damage_count = @intCast(u8, n + 1);
}

// Spec §10.2 seed-then-merge: place every valid input up to `out.len`
// (merging deferred while seeding), then merge touching pairs and repeat until
// stable. Overflow inputs merge into an existing group or collapse to one full
// rect. Pure; no counters.
pub fn pxCoreCoalesceRects(rects: []const PxRect, out: []PxRect,
    full_w: i32, full_h: i32) i32 {
    if (out.len == 0) return 0;
    var n: i32 = 0;
    var i: usize = 0;
    while (i < rects.len) : (i += 1) {
        const r = rects[i];
        if (r.w <= 0 or r.h <= 0) continue;
        if (n < @intCast(i32, out.len)) {
            out[@intCast(usize, n)] = r;
            n += 1;
        } else {
            var merged = false;
            var j: i32 = 0;
            while (j < n) : (j += 1) {
                if (rectTouch(r, out[@intCast(usize, j)])) {
                    out[@intCast(usize, j)] =
                        rectMerge(out[@intCast(usize, j)], r);
                    merged = true;
                    break;
                }
            }
            if (!merged) {
                out[0] = PxRect{ .x = 0, .y = 0, .w = full_w, .h = full_h };
                return 1;
            }
        }
    }

    var changed = true;
    while (changed) {
        changed = false;
        var a: i32 = 0;
        while (a < n) : (a += 1) {
            var b = a + 1;
            while (b < n) {
                if (rectTouch(out[@intCast(usize, a)],
                    out[@intCast(usize, b)])) {
                    out[@intCast(usize, a)] = rectMerge(
                        out[@intCast(usize, a)], out[@intCast(usize, b)]);
                    var k = b;
                    while (k + 1 < n) : (k += 1) {
                        out[@intCast(usize, k)] = out[@intCast(usize, k + 1)];
                    }
                    n -= 1;
                    changed = true;
                } else {
                    b += 1;
                }
            }
        }
    }
    return n;
}

pub fn pxCoreDump(sf: *const Surface, out: []u8) void {
    const w: usize = @intCast(usize, sf.w);
    const h: usize = @intCast(usize, sf.h);
    const row_bytes = w * 2;
    if (out.len < row_bytes * h) return;
    var y: usize = 0;
    while (y < h) : (y += 1) {
        const src = sf.pixels + y * @intCast(usize, sf.pitch);
        const dst = y * row_bytes;
        var i: usize = 0;
        while (i < row_bytes) : (i += 1) {
            out[dst + i] = src[i];
        }
    }
}

// Spec §27 literally: fill = value*width/max; red =
// clamp((25 - margin)*width/max, 0, width). max<=0 is the zero guard and the
// value is clamped to 0..max before the division. Do not "fix" the formula.
pub fn pxCoreBar(width: i32, value: i32, max: i32, margin: i32) Bar {
    if (max <= 0) return Bar{ .fill = 0, .red = 0 };
    var v = value;
    if (v < 0) v = 0;
    if (v > max) v = max;
    const fill = v * width / max;
    var red = (25 - margin) * width / max;
    if (red < 0) red = 0;
    if (red > width) red = width;
    return Bar{ .fill = fill, .red = red };
}

pub fn gfxPxOpenMemory(w: u32, h: u32, pixels: []u8) PxError!*Gfx {
    if (w == 0 or h == 0 or w > MAX_PX_W or h > MAX_PX_H) {
        return error.OpenFailed;
    }
    const need: usize = @intCast(usize, w) * @intCast(usize, h) * 2;
    if (pixels.len < need) return error.OutOfMemory;
    const p: [*]u8 = pixels.ptr;
    const s = &g_state;
    s.pixels = p;
    s.pitch = @intCast(i32, w * 2);
    s.w = w;
    s.h = h;
    s.mem_only = true;
    s.opened = true;
    s.win = nullPtr();
    s.dd7 = nullPtr();
    s.primary = nullPtr();
    s.px_surface = nullPtr();
    s.pst = nullPtr();
    s.locked = false;
    s.owned = false;
    s.fallback = false;
    s.gdi_fallback = false;
    s.d3d7_active = false;
    s.surface_lost = false;
    s.needs_full_repaint = false;
    s.unlocked_logged = false;
    s.present_failed_logged = false;
    s.format = .rgb565;
    s.damage_count = 0;
    s.stage_surface = nullPtr();
    s.stage_w = 0;
    s.stage_h = 0;
    pxCoreStatsReset(s);
    g_gfx.opaque = s;
    return &g_gfx;
}

pub fn gfxPxOpenRgb32Memory(w: u32, h: u32, pixels: []u8) PxError!*Gfx {
    if (w == 0 or h == 0 or w > MAX_PX_W or h > MAX_PX_H) {
        return error.OpenFailed;
    }
    const need: usize = @intCast(usize, w) * @intCast(usize, h) * 4;
    if (pixels.len < need) return error.OutOfMemory;
    const p: [*]u8 = pixels.ptr;
    const s = &g_state;
    s.pixels = p;
    s.pitch = @intCast(i32, w * 4);
    s.w = w;
    s.h = h;
    s.mem_only = true;
    s.opened = true;
    s.win = nullPtr();
    s.dd7 = nullPtr();
    s.primary = nullPtr();
    s.px_surface = nullPtr();
    s.pst = nullPtr();
    s.locked = false;
    s.owned = false;
    s.fallback = false;
    s.gdi_fallback = false;
    s.d3d7_active = false;
    s.surface_lost = false;
    s.needs_full_repaint = false;
    s.unlocked_logged = false;
    s.present_failed_logged = false;
    s.format = .rgb32;
    s.damage_count = 0;
    s.stage_surface = nullPtr();
    s.stage_w = 0;
    s.stage_h = 0;
    pxCoreStatsReset(s);
    g_gfx.opaque = s;
    return &g_gfx;
}

// Memory-mode-only: the active state's caller-owned pixel pointer backs the
// memory opens. A windowed px surface lives in the DDraw/GDI offscreen, so
// return an empty slice instead of the memory buffer.
pub fn gfxPxDump(g: *Gfx) []const u8 {
    const s = g.opaque;
    const p: [*]u8 = s.pixels;
    if (!s.opened or !s.mem_only) return p[0..0];
    var bpp: usize = 2;
    if (s.format == .rgb32) bpp = 4;
    const n: usize = @intCast(usize, s.w) * @intCast(usize, s.h) * bpp;
    return p[0..n];
}

pub fn gfxPxFill(g: *Gfx, x: i32, y: i32, w: i32, h: i32, rgb565: u16) void {
    if (!g.opaque.opened) return;
    var sf = pxCoreSurface(g.opaque);
    pxCoreFill(&sf, x, y, w, h, rgb565);
}

pub fn gfxPxBlit(g: *Gfx, dx: i32, dy: i32, s: *const Sprite) void {
    if (!g.opaque.opened) return;
    var sf = pxCoreSurface(g.opaque);
    pxCoreBlit(&sf, dx, dy, s);
}

pub fn gfxPxBlitPart(g: *Gfx, dx: i32, dy: i32, s: *const Sprite,
    sx: i32, sy: i32, sw: i32, sh: i32) void {
    if (!g.opaque.opened) return;
    var sf = pxCoreSurface(g.opaque);
    pxCoreBlitPart(&sf, dx, dy, s, sx, sy, sw, sh);
}

pub fn gfxPxRgb32Lock(g: *Gfx) ?[]u32 {
    const s = g.opaque;
    if (!s.opened or !s.mem_only or s.format != .rgb32) return null;
    s.locked = true;
    const p: [*]u32 = @ptrCast([*]u32, s.pixels);
    const n: usize = @intCast(usize, s.w) * @intCast(usize, s.h);
    return p[0..n];
}

pub fn gfxPxRgb32Unlock(g: *Gfx) void {
    const s = g.opaque;
    if (!s.opened or !s.mem_only or s.format != .rgb32) return;
    s.locked = false;
}

pub fn gfxPxPresenterInfo(g: *Gfx) PresenterInfo {
    return pxCorePresenterInfo(g.opaque);
}

pub fn gfxPxPresenterStats(g: *Gfx, out: *PresenterStats) void {
    out.* = g.opaque.stats;
}

pub fn gfxPxWindowHandle(g: *Gfx) *void {
    return g.opaque.win;
}

pub fn gfxPxDamage(g: *Gfx, x: i32, y: i32, w: i32, h: i32) void {
    if (!g.opaque.opened) return;
    damageAdd(g.opaque, x, y, w, h);
}

// Memory-mode present for the additive RGB32/scaled path. Windowed scaling is
// owned by std_gfx_px (GDI/DD7 software) and returns false here.
pub fn gfxPxPresentScaled(g: *Gfx, scale: u8, filter: u8) bool {
    const s = g.opaque;
    if (!s.opened or !s.mem_only) return false;
    if (s.format != .rgb32) return false;
    if (!pxCoreScaleValid(scale, filter)) return false;
    if (s.locked) return false;
    const forced = s.needs_full_repaint;
    s.damage_count = 0;
    s.stats.presents += 1;
    s.stats.pixel_rects += 1;
    if (forced) s.stats.forced_presents += 1;
    return true;
}
