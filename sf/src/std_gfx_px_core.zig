// std_gfx_px_core.zig — Z98 pure pixel core for the UNDERSANDED M9 tier.
//
// No Windows headers, no gfx/pal imports, no heap, no file I/O: software
// clipping, 565 writes, indexed->LUT blits, the §27 bar math, the pitch-tight
// framebuffer dump, and the headless memory-target API. The Windows wrapper
// std_gfx_px.zig re-exports these symbols and adds the DirectDraw present path.
//
// Surface/Sprite/PxError are spec §23.1 verbatim. The memory canvas is one
// module-level fixed 640x480 565 buffer (614,400 bytes) in BSS; opening a
// memory Gfx points a plain Surface at it and never allocates.

pub const PxError = error{ OpenFailed, SurfaceFailed, LockFailed, OutOfMemory };

pub const Surface = struct {
    pixels: [*]u8,
    pitch: i32,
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

// Windowed px ceiling. Memory mode keeps MAX_PX_W/H (the fixed canvas), while
// gfxPxOpen may create any 1..MAX_VIEW_W x MAX_VIEW_H client.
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
    surface_lost: bool,
    needs_full_repaint: bool,
    unlocked_logged: bool,
    present_failed_logged: bool,
};

pub const Gfx = struct { opaque: *GfxState };

var g_canvas: [MAX_PX_BYTES]u8 = undefined;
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

pub fn gfxPxOpenMemory(w: u32, h: u32) PxError!*Gfx {
    if (w == 0 or h == 0 or w > MAX_PX_W or h > MAX_PX_H) {
        return error.OpenFailed;
    }
    const s = &g_state;
    s.pixels = @ptrCast([*]u8, &g_canvas[0]);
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
    s.surface_lost = false;
    s.needs_full_repaint = false;
    s.unlocked_logged = false;
    s.present_failed_logged = false;
    g_gfx.opaque = s;
    return &g_gfx;
}

// Memory-mode-only: the fixed canvas backs gfxPxOpenMemory. A windowed px
// surface lives in the DDraw/GDI offscreen, so slicing the fixed canvas would
// run past it; return an empty slice instead of the memory canvas.
pub fn gfxPxDump(g: *Gfx) []const u8 {
    const s = g.opaque;
    if (!s.opened or !s.mem_only) return g_canvas[0..0];
    const n: usize = @intCast(usize, s.w) * @intCast(usize, s.h) * 2;
    return g_canvas[0..n];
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
