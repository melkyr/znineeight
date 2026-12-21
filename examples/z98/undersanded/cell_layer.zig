// cell_layer.zig — retained shared-cell layer for Undersanded's cell fallback
// and skeleton-screen paint. Buffers are fixed caller-owned storage matching
// std_gfx's 200x100 grid ceiling; presentation goes through gfxPresentCells.

const gfx = @import("std_gfx.zig");
const std_cell = @import("std_cell.zig");
const render = @import("render_term.zig");
const cell_surface = @import("cell_surface.zig");

const MAX_COLS: usize = 200;
const MAX_ROWS: usize = 100;
const MAX_CELLS: usize = MAX_COLS * MAX_ROWS;

var g_front: [MAX_CELLS]std_cell.Cell = undefined;
var g_back: [MAX_CELLS]std_cell.Cell = undefined;
var g_surf: std_cell.Surface = undefined;
var g_ready: bool = false;

fn prepare(g: *gfx.Gfx, changed: *bool) bool {
    changed.* = false;
    var cw: u32 = 0;
    var ch: u32 = 0;
    var bw: u32 = 0;
    var bh: u32 = 0;
    gfx.gfxCharSize(g, &cw, &ch);
    gfx.gfxBufferSize(g, &bw, &bh);
    if (cw == 0 or ch == 0) return false;
    var cols: u32 = bw / cw;
    var rows: u32 = bh / ch;
    if (cols == 0 or rows == 0) return false;
    if (cols > @intCast(u32, MAX_COLS)) cols = @intCast(u32, MAX_COLS);
    if (rows > @intCast(u32, MAX_ROWS)) rows = @intCast(u32, MAX_ROWS);
    const c16: u16 = @intCast(u16, cols);
    const r16: u16 = @intCast(u16, rows);
    if (!g_ready or g_surf.cols != c16 or g_surf.rows != r16) {
        if (!std_cell.surfaceInit(&g_surf, g_front[0..], g_back[0..],
            c16, r16)) return false;
        g_ready = true;
        changed.* = true;
        std_cell.surfaceInvalidateAll(&g_surf);
        gfx.gfxInvalidateAll(g);
    }
    return true;
}

// Full-layer invalidation: clear the whole client back surface (including any
// letterbox/sub-cell remainder) through the existing full-surface clear, clear
// the mirror cells, and force every retained cell through the shared presenter.
fn beginFull(g: *gfx.Gfx) void {
    _ = gfx.gfxBeginFrame(g);
    gfx.gfxClear(g, 0);
    std_cell.surfaceInvalidateAll(&g_surf);
    gfx.gfxInvalidateAll(g);
}

pub fn paint(g: *gfx.Gfx, sc: *const render.Screen, off_col: u32,
    off_row: u32, full: bool) void {
    var changed: bool = false;
    if (!prepare(g, &changed)) return;
    if (full or changed) beginFull(g);
    cell_surface.paintScreen(&g_surf, sc, off_col, off_row);
    _ = gfx.gfxPresentCells(g, &g_surf);
}

pub fn paintLine(g: *gfx.Gfx, line: []const u8) void {
    var changed: bool = false;
    if (!prepare(g, &changed)) return;
    beginFull(g);
    cell_surface.paintLine(&g_surf, line);
    _ = gfx.gfxPresentCells(g, &g_surf);
}
