// std_gfx.zig — target-neutral mirror for native common tests.
//
// The real std_gfx module pulls the Win32/PAL layer, so a native Linux build
// cannot include it. This stub is added to the compiler include path only for
// native tests and exposes the event/theme/type surface plus the additive
// shared-cell presenter API signatures. Variant order must stay identical to
// real std_gfx.
const std_cell = @import("std_cell.zig");
const std_present = @import("std_present.zig");

pub const Color = u8;

pub const Theme = enum(u8) { white, solarized, dark };

pub const EventKind = enum {
    key_down,
    key_up,
    mouse_move,
    mouse_down,
    mouse_up,
    wheel,
    resize,
    close,
    focus_lost,
    focus_gained,
};

pub const Event = struct {
    kind: EventKind,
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

pub const GfxError = error{ OpenFailed, OutOfMemory, SurfaceFailed, ClipboardFailed };

pub const Gfx = struct { opaque: *void };

pub const GfxWork = struct {
    presents: u32,
    clean_skips: u32,
    forced_presents: u32,
    fill_calls: u32,
    text_runs: u32,
    text_uploads: u32,
    text_glyph_blits: u32,
    text_bg_fills: u32,
};

fn stubScroll(ctx: *void, surface: *std_cell.Surface,
    x: i32, y: i32, w: i32, h: i32, dy: i32) bool {
    _ = ctx;
    _ = surface;
    _ = x;
    _ = y;
    _ = w;
    _ = h;
    _ = dy;
    return false;
}

fn stubPresent(ctx: *void, surface: *std_cell.Surface) bool {
    _ = ctx;
    _ = surface;
    return false;
}

pub fn gfxPresenterInfo(g: *Gfx) std_present.PresenterInfo {
    _ = g;
    return std_present.PresenterInfo{
        .kind = .memory,
        .caps = std_present.PresenterCaps{
            .hardware_scroll = false,
            .hardware_scale = false,
            .glyph_cache = false,
        },
        .name = "memory",
    };
}

pub fn gfxPresenterStats(g: *Gfx, out: *std_present.PresenterStats) void {
    _ = g;
    std_present.PresenterStatsReset(out);
}

pub fn gfxPresentCells(g: *Gfx, surface: *std_cell.Surface) bool {
    _ = g;
    _ = surface;
    return false;
}

pub fn gfxScrollCells(g: *Gfx, surface: *std_cell.Surface,
    x: i32, y: i32, w: i32, h: i32, dy: i32) bool {
    return stubScroll(@ptrCast(*void, g), surface, x, y, w, h, dy);
}

pub fn gfxInvalidateAll(g: *Gfx) void {
    _ = g;
}

pub fn gfxCellSink(g: *Gfx, out: *std_present.CellSink) void {
    out.* = std_present.CellSink{
        .ctx = @ptrCast(*void, g),
        .scroll_fn = stubScroll,
        .present_fn = stubPresent,
    };
}
