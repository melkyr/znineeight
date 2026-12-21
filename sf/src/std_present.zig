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
// direct-mapped slots; `GLYPH_CACHE_BYTES` is slots * entry bytes (2 MiB).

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
pub const GLYPH_ENTRY_BYTES: usize = 256;
pub const GLYPH_CACHE_BYTES: usize = 2097152;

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
