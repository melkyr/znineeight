// std_present.zig — Z98 std lib L5: pure shared presenter contract.
//
// This module is a value-only contract: no platform headers, no allocation, no
// globals, no backend calls. Callers own presenter state, glyph-cache storage,
// and `CellSink` callback targets. `CellSink` references `std_cell.Surface`, so
// presenters consume retained surfaces without importing a window backend.
//
// `PresenterKind` is `memory`, `glyph`, `gdi`, `d3d7` in that enum order. The
// availability mask passed to `choosePresenter` uses independent bits:
// 1=memory, 2=gdi, 4=glyph, 8=d3d7. Fallback chains are
// d3d7 -> glyph -> gdi -> memory, glyph -> gdi -> memory, and gdi -> memory;
// memory is the unconditional final fallback and never upgrades to a higher
// presenter.
//
// Glyph-cache keys are `(ch, fg, bg)` with ASCII `ch` in 32..126 and palette
// indices `fg`/`bg` in 0..15. Out-of-domain characters normalize to `'?'` and
// palette bytes are masked to their low nibble before hashing. `glyphSlot`
// folds the palette-key domain into `GLYPH_CACHE_SLOTS` deterministic
// direct-mapped slots; `GLYPH_CACHE_BYTES` is slots * entry bytes (4 MiB).

const std_cell = @import("std_cell.zig");

pub const PresenterKind = enum(u8) { memory, glyph, gdi, d3d7 };

pub const PresenterCaps = struct {
    hardware_scroll: bool,
    hardware_scale: bool,
    glyph_cache: bool,
};

pub const PresenterInfo = struct {
    kind: PresenterKind,
    caps: PresenterCaps,
    name: []const u8,
};

pub const PresenterStats = struct {
    presents: u32,
    clean_skips: u32,
    forced_presents: u32,
    changed_cells: u32,
    cell_runs: u32,
    glyph_blits: u32,
    glyph_cache_hits: u32,
    glyph_cache_misses: u32,
    fill_calls: u32,
    scroll_calls: u32,
    scroll_ok: u32,
    pixel_rects: u32,
    present_ticks: u64,
};

pub const GLYPH_CACHE_SLOTS: usize = 8192;
pub const GLYPH_ENTRY_BYTES: usize = 512;
pub const GLYPH_CACHE_BYTES: usize = 4194304;

pub const CellSink = struct {
    ctx: *void,
    scroll_fn: fn (*void, *std_cell.Surface, i32, i32, i32, i32, i32) bool,
    present_fn: fn (*void, *std_cell.Surface) bool,
};

// Stable lowercase presenter names matching the enum members and CLI/env
// selector spellings.
pub fn presenterName(kind: PresenterKind) []const u8 {
    if (kind == .memory) {
        var name: []const u8 = "memory";
        return name;
    }
    if (kind == .glyph) {
        var name: []const u8 = "glyph";
        return name;
    }
    if (kind == .gdi) {
        var name: []const u8 = "gdi";
        return name;
    }
    var name: []const u8 = "d3d7";
    return name;
}

// Select the preferred presenter when its availability bit is set, otherwise
// fall back along d3d7 -> glyph -> gdi -> memory without ever upgrading past
// the preferred kind. Memory is returned even if bit 1 is clear.
pub fn choosePresenter(preferred: PresenterKind, available_mask: u8) PresenterKind {
    if (preferred == .memory) return .memory;
    if (preferred == .gdi) {
        if ((available_mask & 2) != 0) return .gdi;
        return .memory;
    }
    if (preferred == .glyph) {
        if ((available_mask & 4) != 0) return .glyph;
        if ((available_mask & 2) != 0) return .gdi;
        return .memory;
    }
    if ((available_mask & 8) != 0) return .d3d7;
    if ((available_mask & 4) != 0) return .glyph;
    if ((available_mask & 2) != 0) return .gdi;
    return .memory;
}

fn glyphCharIndex(ch: u8) usize {
    if (ch >= 32 and ch <= 126) return @intCast(usize, ch - 32);
    return @intCast(usize, 31);
}

// Deterministic direct-mapped slot for a palette-key cell. The compact key is
// ((ch - 32) * 256 + (fg & 15) * 16 + (bg & 15)); a 32-bit multiplicative mix
// then takes the top 13 bits (0..8191).
pub fn glyphSlot(ch: u8, fg: u8, bg: u8) usize {
    const ci: usize = glyphCharIndex(ch);
    const f: usize = @intCast(usize, fg & 15);
    const b: usize = @intCast(usize, bg & 15);
    const key: usize = ci * 256 + f * 16 + b;
    const mix: u32 = 2654435761;
    const h: u32 = @intCast(u32, key) *% mix;
    return @intCast(usize, h >> 19);
}

pub fn PresenterStatsReset(stats: *PresenterStats) void {
    stats.presents = 0;
    stats.clean_skips = 0;
    stats.forced_presents = 0;
    stats.changed_cells = 0;
    stats.cell_runs = 0;
    stats.glyph_blits = 0;
    stats.glyph_cache_hits = 0;
    stats.glyph_cache_misses = 0;
    stats.fill_calls = 0;
    stats.scroll_calls = 0;
    stats.scroll_ok = 0;
    stats.pixel_rects = 0;
    stats.present_ticks = 0;
}

// --- D3D7 device/atlas/quad pure helpers -----------------------------------
// The D3D7 atlas is a 1024x32 surface: 128x2 slots of 8x16 pixels, row-major,
// with ASCII 32..126 occupying the first 95 slots. Runtime format selection
// prefers A8R8G8B8 (128 KiB) with verified A4R4G4B4/A1R5G5B5 fallbacks (64 KiB).
// Mask rows are top-down, MSB-first per byte; bit 1 is an opaque glyph pixel
// written as opaque white, bit 0 as transparent white in the selected format.
// Vertices are pre-transformed XYZRHW|DIFFUSE|TEX1 (28 bytes) and use the
// D3D7 half-pixel convention (-0.5) relative to D3D8+ coordinates.

pub const D3D7_ATLAS_W: u32 = 1024;
pub const D3D7_ATLAS_H: u32 = 32;
pub const D3D7_ATLAS_BYTES: usize = 65536;
pub const D3D7_ATLAS_MAX_BYTES: usize = 131072;
pub const D3D7_PIXELFORMAT_ALPHAPIXELS: u32 = 0x41;
pub const D3d7AtlasFormat = enum(u8) {
    a8r8g8b8,
    a4r4g4b4,
    a1r5g5b5,
};

pub const D3d7AtlasFormatDesc = struct {
    flags: u32,
    bit_count: u32,
    r_mask: u32,
    g_mask: u32,
    b_mask: u32,
    a_mask: u32,
};

pub fn d3d7AtlasFormatName(format: D3d7AtlasFormat) []const u8 {
    if (format == .a8r8g8b8) {
        var s: []const u8 = "a8r8g8b8";
        return s;
    }
    if (format == .a4r4g4b4) {
        var s: []const u8 = "a4r4g4b4";
        return s;
    }
    var s: []const u8 = "a1r5g5b5";
    return s;
}

pub fn d3d7AtlasFormatBpp(format: D3d7AtlasFormat) u32 {
    if (format == .a8r8g8b8) return 4;
    return 2;
}

pub fn d3d7AtlasFormatBytes(format: D3d7AtlasFormat) usize {
    if (format == .a8r8g8b8) return D3D7_ATLAS_MAX_BYTES;
    return D3D7_ATLAS_BYTES;
}

pub fn d3d7AtlasFormatDesc(format: D3d7AtlasFormat) D3d7AtlasFormatDesc {
    if (format == .a8r8g8b8) {
        return D3d7AtlasFormatDesc{
            .flags = D3D7_PIXELFORMAT_ALPHAPIXELS,
            .bit_count = 32,
            .r_mask = 0x00FF0000,
            .g_mask = 0x0000FF00,
            .b_mask = 0x000000FF,
            .a_mask = 0xFF000000,
        };
    }
    if (format == .a4r4g4b4) {
        return D3d7AtlasFormatDesc{
            .flags = D3D7_PIXELFORMAT_ALPHAPIXELS,
            .bit_count = 16,
            .r_mask = 0x0F00,
            .g_mask = 0x00F0,
            .b_mask = 0x000F,
            .a_mask = 0xF000,
        };
    }
    return D3d7AtlasFormatDesc{
        .flags = D3D7_PIXELFORMAT_ALPHAPIXELS,
        .bit_count = 16,
        .r_mask = 0x7C00,
        .g_mask = 0x03E0,
        .b_mask = 0x001F,
        .a_mask = 0x8000,
    };
}

pub fn d3d7AtlasFormatMatches(format: D3d7AtlasFormat, flags: u32,
    bit_count: u32, r_mask: u32, g_mask: u32, b_mask: u32,
    a_mask: u32) bool {
    const d = d3d7AtlasFormatDesc(format);
    return flags == d.flags and bit_count == d.bit_count and
        r_mask == d.r_mask and g_mask == d.g_mask and b_mask == d.b_mask and
        a_mask == d.a_mask;
}

pub const D3D7_GLYPH_W: u32 = 8;
pub const D3D7_GLYPH_H: u32 = 16;
pub const D3D7_ATLAS_COLS: u32 = 128;
pub const D3D7_ATLAS_SLOTS: usize = 256;
pub const D3D7_ASCII_COUNT: u32 = 95;
pub const D3D7_VERTEX_BYTES: usize = 28;
pub const D3D7_FVF: u32 = 0x144;
pub const D3D7_HALF_PIXEL: f32 = -0.5;
pub const D3D7_BATCH_MAX_QUADS: usize = 1024;
pub const D3D7_BATCH_MAX_VERTS: usize = D3D7_BATCH_MAX_QUADS * 6;
pub const D3D7_BATCH_MAX_BYTES: usize =
    D3D7_BATCH_MAX_VERTS * D3D7_VERTEX_BYTES;

pub const D3D7_TEXTURECAPS_POW2: u32 = 0x00000002;
pub const D3D7_TEXTURECAPS_NONPOW2CONDITIONAL: u32 = 0x00000100;
pub const D3D7_RENDER_DEPTH_16: u32 = 0x00000400;
pub const D3D7_RENDER_DEPTH_32: u32 = 0x00000100;

pub const D3d7DdrawPath = enum(u8) { create_ex, create_legacy };

pub const D3d7AtlasRect = struct {
    x: u32,
    y: u32,
    w: u32,
    h: u32,
};

pub const D3d7Vertex = struct {
    x: f32,
    y: f32,
    z: f32,
    rhw: f32,
    diffuse: u32,
    u: f32,
    v: f32,
};

pub const D3d7Quad = struct {
    v: [4]D3d7Vertex,
};

pub const D3d7Status = enum(u8) { unavailable, ready, lost };

pub const D3d7Owned = struct {
    has_atlas: bool,
    has_target: bool,
    has_device: bool,
    has_d3d: bool,
    has_primary: bool,
    has_clipper: bool,
    owns_primary: bool,
    has_ddraw7: bool,
    owns_ddraw7: bool,
    has_ddraw_v1: bool,
    has_lib: bool,
};

pub const D3d7CleanupPlan = struct {
    release_atlas: bool,
    release_target: bool,
    release_device: bool,
    release_d3d: bool,
    release_primary: bool,
    release_clipper: bool,
    release_ddraw7: bool,
    release_ddraw_v1: bool,
    free_library: bool,
};

pub const D3d7OpenStage = enum(u8) {
    host,
    ddraw_load,
    ddraw_create,
    d3d7_query,
    device_create,
    primary,
    target,
    atlas,
    allocation,
    done,
};

pub const D3d7Failure = enum(u8) {
    none,
    unavailable,
    device_failed,
    surface_failed,
    out_of_memory,
};

fn d3d7GlyphCharIndex(ch: u8) u16 {
    if (ch >= 32 and ch <= 126) return @intCast(u16, ch - 32);
    return 31;
}

pub fn d3d7AtlasGlyphSlot(ch: u8) u16 {
    return d3d7GlyphCharIndex(ch);
}

pub fn d3d7AtlasGlyphRect(ch: u8) D3d7AtlasRect {
    const slot: u32 = @intCast(u32, d3d7GlyphCharIndex(ch));
    return D3d7AtlasRect{
        .x = (slot % D3D7_ATLAS_COLS) * D3D7_GLYPH_W,
        .y = (slot / D3D7_ATLAS_COLS) * D3D7_GLYPH_H,
        .w = D3D7_GLYPH_W,
        .h = D3D7_GLYPH_H,
    };
}

// Active subrect of a glyph slot for the actual cell metrics. The atlas slot
// remains 8x16; supported metrics fit inside it (1..8 x 1..16) and sample only
// the actual cw x ch pixels from the slot origin.
pub fn d3d7AtlasGlyphActiveRect(ch: u8, cell_w: u32, cell_h: u32) D3d7AtlasRect {
    if (!d3d7CellMetricsOk(cell_w, cell_h)) {
        return D3d7AtlasRect{ .x = 0, .y = 0, .w = 0, .h = 0 };
    }
    const slot = d3d7AtlasGlyphRect(ch);
    return D3d7AtlasRect{
        .x = slot.x,
        .y = slot.y,
        .w = cell_w,
        .h = cell_h,
    };
}

// A degenerate glyph mask (all transparent or all opaque) cannot prove atlas
// alignment/content; require both bit values inside `rect`.
pub fn d3d7MaskRectHasContrast(mask: []const u8, mask_stride: u32,
    rect: D3d7AtlasRect) bool {
    if (rect.w == 0 or rect.h == 0 or mask_stride == 0) return false;
    const x_end: u64 = @intCast(u64, rect.x) + @intCast(u64, rect.w);
    const y_end: u64 = @intCast(u64, rect.y) + @intCast(u64, rect.h);
    if (@intCast(u64, mask_stride) < (x_end + 7) / 8) return false;
    const need: u64 = @intCast(u64, mask_stride) * y_end;
    if (@intCast(u64, mask.len) < need) return false;
    var seen_set = false;
    var seen_clear = false;
    var y: u32 = 0;
    while (y < rect.h) : (y += 1) {
        const row: usize = @intCast(usize,
            (@intCast(u64, rect.y) + @intCast(u64, y)) * @intCast(u64, mask_stride));
        var x: u32 = 0;
        while (x < rect.w) : (x += 1) {
            const mx: u32 = rect.x + x;
            const mbyte: u8 = mask[row + @intCast(usize, mx >> 3)];
            const on: bool = (@intCast(u32, mbyte) & (0x80 >> (mx & 7))) != 0;
            if (on) {
                seen_set = true;
            } else {
                seen_clear = true;
            }
            if (seen_set and seen_clear) return true;
        }
    }
    return false;
}

pub fn d3d7AtlasFixup(dst: []u8, dst_stride: u32, mask: []const u8,
    mask_stride: u32, w: u32, h: u32, format: D3d7AtlasFormat) bool {
    if (w == 0 or h == 0) return false;
    const bpp: u32 = d3d7AtlasFormatBpp(format);
    const mask_row_bytes: u32 = (w + 7) / 8;
    if (mask_stride < mask_row_bytes) return false;
    const dst_row_min: u64 = @intCast(u64, w) * @intCast(u64, bpp);
    if (dst_row_min > @intCast(u64, dst_stride)) return false;
    const dst_need: u64 = @intCast(u64, dst_stride) * @intCast(u64, h);
    const mask_need: u64 = @intCast(u64, mask_stride) * @intCast(u64, h);
    if (@intCast(u64, dst.len) < dst_need) return false;
    if (@intCast(u64, mask.len) < mask_need) return false;
    var on_pix: u32 = 0xFFFF;
    var off_pix: u32 = 0x7FFF;
    if (format == .a8r8g8b8) {
        on_pix = 0xFFFFFFFF;
        off_pix = 0x00FFFFFF;
    } else if (format == .a4r4g4b4) {
        on_pix = 0xFFFF;
        off_pix = 0x0FFF;
    }
    const pix_bytes: usize = @intCast(usize, bpp);
    var y: u32 = 0;
    while (y < h) : (y += 1) {
        const drow: usize = @intCast(usize, @intCast(u64, y) * @intCast(u64, dst_stride));
        const mrow: usize = @intCast(usize, @intCast(u64, y) * @intCast(u64, mask_stride));
        var x: u32 = 0;
        while (x < w) : (x += 1) {
            const mbyte: u8 = mask[mrow + @intCast(usize, x >> 3)];
            const on: bool = (@intCast(u32, mbyte) & (0x80 >> (x & 7))) != 0;
            const pix: u32 = if (on) on_pix else off_pix;
            const off: usize = drow + @intCast(usize, x) * pix_bytes;
            var b: usize = 0;
            while (b < pix_bytes) : (b += 1) {
                dst[off + b] = @intCast(u8, (pix >> @intCast(u5, b * 8)) & 255);
            }
        }
    }
    return true;
}

pub fn d3d7AtlasAlphaFixup(dst: []u8, dst_stride: u32, mask: []const u8,
    mask_stride: u32, w: u32, h: u32) bool {
    return d3d7AtlasFixup(dst, dst_stride, mask, mask_stride, w, h,
        .a4r4g4b4);
}

pub fn d3d7Diffuse(colorref: u32, alpha: u8) u32 {
    const r: u32 = colorref & 255;
    const g: u32 = (colorref >> 8) & 255;
    const b: u32 = (colorref >> 16) & 255;
    return (@intCast(u32, alpha) << 24) | (r << 16) | (g << 8) | b;
}

pub fn d3d7Rgb565(colorref: u32) u16 {
    const r: u32 = (colorref & 255) >> 3;
    const g: u32 = ((colorref >> 8) & 255) >> 2;
    const b: u32 = ((colorref >> 16) & 255) >> 3;
    return @intCast(u16, (r << 11) | (g << 5) | b);
}

fn d3d7AtlasU(px: u32) f32 {
    return @floatCast(f32, @intToFloat(f64, px) / 1024.0);
}

fn d3d7AtlasV(py: u32) f32 {
    return @floatCast(f32, @intToFloat(f64, py) / 32.0);
}

pub fn d3d7QuadSetup(out: *D3d7Quad, px: i32, py: i32, pw: i32, ph: i32,
    u0: f32, v0: f32, u1: f32, v1: f32, diffuse: u32) bool {
    if (pw <= 0 or ph <= 0) return false;
    const left: f32 = @floatCast(f32, @intToFloat(f64, px)) + D3D7_HALF_PIXEL;
    const top: f32 = @floatCast(f32, @intToFloat(f64, py)) + D3D7_HALF_PIXEL;
    const right: f32 = @floatCast(f32, @intToFloat(f64, px + pw)) + D3D7_HALF_PIXEL;
    const bottom: f32 = @floatCast(f32, @intToFloat(f64, py + ph)) + D3D7_HALF_PIXEL;
    out.v[0] = D3d7Vertex{
        .x = left,
        .y = top,
        .z = 0.0,
        .rhw = 1.0,
        .diffuse = diffuse,
        .u = u0,
        .v = v0,
    };
    out.v[1] = D3d7Vertex{
        .x = right,
        .y = top,
        .z = 0.0,
        .rhw = 1.0,
        .diffuse = diffuse,
        .u = u1,
        .v = v0,
    };
    out.v[2] = D3d7Vertex{
        .x = right,
        .y = bottom,
        .z = 0.0,
        .rhw = 1.0,
        .diffuse = diffuse,
        .u = u1,
        .v = v1,
    };
    out.v[3] = D3d7Vertex{
        .x = left,
        .y = bottom,
        .z = 0.0,
        .rhw = 1.0,
        .diffuse = diffuse,
        .u = u0,
        .v = v1,
    };
    return true;
}

pub fn d3d7FillQuad(out: *D3d7Quad, px: i32, py: i32, pw: i32, ph: i32,
    diffuse: u32) bool {
    return d3d7QuadSetup(out, px, py, pw, ph, 0.0, 0.0, 0.0, 0.0, diffuse);
}

pub fn d3d7GlyphQuadMetrics(out: *D3d7Quad, ch: u8, px: i32, py: i32,
    pw: i32, ph: i32, cell_w: u32, cell_h: u32, diffuse: u32) bool {
    if (!d3d7CellMetricsOk(cell_w, cell_h)) return false;
    const rect = d3d7AtlasGlyphActiveRect(ch, cell_w, cell_h);
    const u0 = d3d7AtlasU(rect.x);
    const v0 = d3d7AtlasV(rect.y);
    const u1 = d3d7AtlasU(rect.x + rect.w);
    const v1 = d3d7AtlasV(rect.y + rect.h);
    return d3d7QuadSetup(out, px, py, pw, ph, u0, v0, u1, v1, diffuse);
}

pub fn d3d7GlyphQuad(out: *D3d7Quad, ch: u8, px: i32, py: i32, pw: i32,
    ph: i32, diffuse: u32) bool {
    return d3d7GlyphQuadMetrics(out, ch, px, py, pw, ph,
        D3D7_GLYPH_W, D3D7_GLYPH_H, diffuse);
}

pub fn d3d7QuadTriangles(q: *const D3d7Quad, out: *[6]D3d7Vertex) void {
    out[0] = q.v[0];
    out[1] = q.v[1];
    out[2] = q.v[2];
    out[3] = q.v[0];
    out[4] = q.v[2];
    out[5] = q.v[3];
}

// The D3D7 cell atlas keeps 8x16 slots; actual GDI cell metrics must fit inside
// a slot (1..8 x 1..16) so the active UV subrect/quad size stay exact. Metrics
// outside that range fall back to the glyph/CPU presenter.
pub fn d3d7CellMetricsOk(cw: u32, ch: u32) bool {
    return cw >= 1 and cw <= D3D7_GLYPH_W and
        ch >= 1 and ch <= D3D7_GLYPH_H;
}

// Number of bounded DrawPrimitive flushes needed for a quad count drawn at
// D3D7_BATCH_MAX_QUADS or a caller-supplied positive cap. Zero quads or a zero
// cap perform no flush.
pub fn d3d7BatchFlushCount(total_quads: usize, max_quads: usize) usize {
    if (total_quads == 0 or max_quads == 0) return 0;
    return (total_quads + max_quads - 1) / max_quads;
}

pub const D3d7RunQuadCounts = struct {
    runs: u32,
    cells: u32,
    fills: u32,
    glyphs: u32,
};

// Validate run geometry against the cell grid and count the quads the cell
// batcher emits. Horizontally adjacent same-row runs with the same bg merge
// into one background fill quad; non-space cells emit one glyph quad each.
pub fn d3d7CountRunQuads(runs: []const std_cell.Run, cols: u16, rows: u16,
    out: *D3d7RunQuadCounts) bool {
    out.runs = 0;
    out.cells = 0;
    out.fills = 0;
    out.glyphs = 0;
    if (cols == 0 or rows == 0) return false;
    const cols_u: u32 = @intCast(u32, cols);
    const rows_u: u32 = @intCast(u32, rows);
    var have_span = false;
    var span_x: u32 = 0;
    var span_y: u32 = 0;
    var span_len: u32 = 0;
    var span_bg: u8 = 0;
    var i: usize = 0;
    while (i < runs.len) : (i += 1) {
        const r = &runs[i];
        if (r.len == 0) return false;
        const rlen: usize = @intCast(usize, r.len);
        if (r.cells.len < rlen) return false;
        const x: u32 = @intCast(u32, r.x);
        const y: u32 = @intCast(u32, r.y);
        const l: u32 = @intCast(u32, r.len);
        if (y >= rows_u) return false;
        if (x + l > cols_u) return false;
        var j: usize = 0;
        while (j < rlen) : (j += 1) {
            if (r.cells[j].ch != ' ') out.glyphs += 1;
        }
        out.runs += 1;
        out.cells += l;
        if (!have_span) {
            have_span = true;
            span_x = x;
            span_y = y;
            span_len = l;
            span_bg = r.bg;
            out.fills += 1;
        } else if (span_y == y and span_x + span_len == x and
            span_bg == r.bg) {
            span_len += l;
        } else {
            span_x = x;
            span_y = y;
            span_len = l;
            span_bg = r.bg;
            out.fills += 1;
        }
    }
    return true;
}

pub const D3D7_SCROLL_COPY_MAX_BYTES: u64 = 2 * 1024 * 1024;

pub const D3d7ScrollPlan = struct {
    needs_shift: bool,
    src_x: u32,
    src_y: u32,
    src_w: u32,
    src_h: u32,
    dst_x: i32,
    dst_y: i32,
    dst_w: i32,
    dst_h: i32,
};

// Bound the optional second offscreen scroll-copy surface to the presenter
// memory budget; larger clients transparently fall back to full redraw.
pub fn d3d7ScrollCopyBudgetOk(w: u32, h: u32, bpp: u32) bool {
    if (w == 0 or h == 0 or bpp == 0) return false;
    const limit: u64 = D3D7_SCROLL_COPY_MAX_BYTES;
    const wu: u64 = @intCast(u64, w);
    const hu: u64 = @intCast(u64, h);
    const bu: u64 = @intCast(u64, bpp);
    if (wu > limit / hu) return false;
    const wh: u64 = wu * hu;
    if (bu > limit / wh) return false;
    return wh * bu <= limit;
}

// Validate a cell-unit scroll rect against the actual cw x ch client grid and
// compute the pixel copy/draw rectangles for the retained D3D7 target. A zero
// or over-height shift reports needs_shift=false (the exposed band is the whole
// rect, so the caller's forced repaint already covers it).
pub fn d3d7CellScrollPlan(x: i32, y: i32, w: i32, h: i32, dy: i32,
    cell_w: u32, cell_h: u32, client_w: u32, client_h: u32,
    out: *D3d7ScrollPlan) bool {
    out.needs_shift = false;
    out.src_x = 0;
    out.src_y = 0;
    out.src_w = 0;
    out.src_h = 0;
    out.dst_x = 0;
    out.dst_y = 0;
    out.dst_w = 0;
    out.dst_h = 0;
    if (!d3d7CellMetricsOk(cell_w, cell_h)) return false;
    if (client_w == 0 or client_h == 0) return false;
    if (x < 0 or y < 0 or w <= 0 or h <= 0) return false;
    const gw: i64 = @intCast(i64, cell_w);
    const gh: i64 = @intCast(i64, cell_h);
    const px: i64 = @intCast(i64, x) * gw;
    const py: i64 = @intCast(i64, y) * gh;
    const pw: i64 = @intCast(i64, w) * gw;
    const ph: i64 = @intCast(i64, h) * gh;
    const cw: i64 = @intCast(i64, client_w);
    const ch: i64 = @intCast(i64, client_h);
    if (px < 0 or py < 0 or pw <= 0 or ph <= 0) return false;
    if (px + pw > cw or py + ph > ch) return false;
    if (dy == 0 or dy >= h or dy <= -h) return true;
    const dpy: i64 = @intCast(i64, dy) * gh;
    const shift: i64 = if (dpy < 0) -dpy else dpy;
    const run_h: i64 = ph - shift;
    if (run_h <= 0) return true;
    out.needs_shift = true;
    out.src_w = @intCast(u32, pw);
    out.src_h = @intCast(u32, run_h);
    out.src_x = @intCast(u32, px);
    if (dy > 0) {
        out.src_y = @intCast(u32, py);
        out.dst_x = @intCast(i32, px);
        out.dst_y = @intCast(i32, py + shift);
    } else {
        out.src_y = @intCast(u32, py + shift);
        out.dst_x = @intCast(i32, px);
        out.dst_y = @intCast(i32, py);
    }
    out.dst_w = @intCast(i32, pw);
    out.dst_h = @intCast(i32, run_h);
    return true;
}

// D3D7 texture capability helpers. POW2 means dimensions must be powers of
// two unless NONPOW2CONDITIONAL allows limited NPOT use (mip 0 + clamp, which
// this presenter satisfies). Texture allocation rounds up to POT when needed
// and rejects anything beyond the device's max texture dimensions.
pub fn d3d7TextureRequiresPow2(dwTextureCaps: u32) bool {
    return (dwTextureCaps & D3D7_TEXTURECAPS_POW2) != 0 and
        (dwTextureCaps & D3D7_TEXTURECAPS_NONPOW2CONDITIONAL) == 0;
}

pub fn d3d7NextPow2(v: u32) u32 {
    if (v == 0) return 0;
    if (v == 1) return 1;
    var n: u32 = 1;
    while (n < v) {
        if (n > 0x40000000) return 0;
        n <<= 1;
    }
    return n;
}

pub fn d3d7TextureAllocDims(w: u32, h: u32, max_w: u32, max_h: u32,
    requires_pow2: bool, out_w: *u32, out_h: *u32) bool {
    out_w.* = 0;
    out_h.* = 0;
    if (w == 0 or h == 0 or max_w == 0 or max_h == 0) return false;
    if (requires_pow2) {
        const pw = d3d7NextPow2(w);
        const ph = d3d7NextPow2(h);
        if (pw == 0 or ph == 0) return false;
        if (pw > max_w or ph > max_h) return false;
        out_w.* = pw;
        out_h.* = ph;
        return true;
    }
    if (w > max_w or h > max_h) return false;
    out_w.* = w;
    out_h.* = h;
    return true;
}

pub fn d3d7AtlasCapsOk(max_w: u32, max_h: u32) bool {
    return max_w >= D3D7_ATLAS_W and max_h >= D3D7_ATLAS_H;
}

pub fn d3d7RenderDepthOk(render_bit_depth: u32, bits: u32) bool {
    if (bits == 16) return (render_bit_depth & D3D7_RENDER_DEPTH_16) != 0;
    if (bits == 32) return (render_bit_depth & D3D7_RENDER_DEPTH_32) != 0;
    return false;
}

pub fn d3d7DdrawPath(ex_export: bool, ex_ok: bool,
    ex_d3d7_ready: bool) D3d7DdrawPath {
    if (ex_export and ex_ok and ex_d3d7_ready) return .create_ex;
    return .create_legacy;
}

pub fn d3d7StatusName(status: D3d7Status) []const u8 {
    if (status == .unavailable) {
        var s: []const u8 = "unavailable";
        return s;
    }
    if (status == .ready) {
        var s: []const u8 = "ready";
        return s;
    }
    var s: []const u8 = "lost";
    return s;
}

pub fn d3d7Status(opened: bool, lost: bool) D3d7Status {
    if (!opened) return .unavailable;
    if (lost) return .lost;
    return .ready;
}

pub fn d3d7AvailableMask(d3d7_ok: bool, glyph_ok: bool, gdi_ok: bool) u8 {
    var mask: u8 = 1;
    if (gdi_ok) mask |= 2;
    if (glyph_ok) mask |= 4;
    if (d3d7_ok) mask |= 8;
    return mask;
}

pub fn d3d7SelectPresenter(preferred: PresenterKind, d3d7_ok: bool,
    glyph_ok: bool, gdi_ok: bool) PresenterKind {
    return choosePresenter(preferred, d3d7AvailableMask(d3d7_ok, glyph_ok, gdi_ok));
}

pub fn d3d7FallbackRequired(preferred: PresenterKind, selected: PresenterKind) bool {
    return @enumToInt(preferred) != @enumToInt(selected);
}

pub fn d3d7CleanupPlan(r: D3d7Owned) D3d7CleanupPlan {
    var own_p: bool = false;
    if (r.has_primary and r.owns_primary) own_p = true;
    var own_d7: bool = false;
    if (r.has_ddraw7 and r.owns_ddraw7) own_d7 = true;
    return D3d7CleanupPlan{
        .release_atlas = r.has_atlas,
        .release_target = r.has_target,
        .release_device = r.has_device,
        .release_d3d = r.has_d3d,
        .release_primary = own_p,
        .release_clipper = own_p and r.has_clipper,
        .release_ddraw7 = own_d7,
        .release_ddraw_v1 = r.has_ddraw_v1,
        .free_library = r.has_lib,
    };
}

pub fn d3d7StageFailure(stage: D3d7OpenStage) D3d7Failure {
    if (stage == .host or stage == .ddraw_load) return .unavailable;
    if (stage == .ddraw_create or stage == .d3d7_query or
        stage == .device_create) return .device_failed;
    if (stage == .primary or stage == .target or stage == .atlas) return .surface_failed;
    if (stage == .allocation) return .out_of_memory;
    return .none;
}

pub fn d3d7FailureName(failure: D3d7Failure) []const u8 {
    if (failure == .none) {
        var s: []const u8 = "none";
        return s;
    }
    if (failure == .unavailable) {
        var s: []const u8 = "unavailable";
        return s;
    }
    if (failure == .device_failed) {
        var s: []const u8 = "device_failed";
        return s;
    }
    if (failure == .surface_failed) {
        var s: []const u8 = "surface_failed";
        return s;
    }
    var s: []const u8 = "out_of_memory";
    return s;
}
