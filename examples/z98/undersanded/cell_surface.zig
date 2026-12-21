// cell_surface.zig — pure cell-screen painting onto the shared std_cell
// surface (palette blank fg=0/bg=0, text fg=15/bg=0 matching the legacy
// gfxClear(0) + gfxDrawText(...,15,0) cell output). Target-neutral.

const std_cell = @import("std_cell.zig");
const render = @import("render_term.zig");

pub fn paintScreen(surface: *std_cell.Surface, sc: *const render.Screen,
    off_col: u32, off_row: u32) void {
    std_cell.surfaceClear(surface, 0);
    var row: [render.COLS]u8 = undefined;
    var y: usize = 0;
    while (y < render.ROWS) : (y += 1) {
        var x: usize = 0;
        while (x < render.COLS) : (x += 1) {
            row[x] = sc.cells[y * render.COLS + x];
        }
        const yy: i32 = @intCast(i32, off_row + @intCast(u32, y));
        std_cell.surfaceDrawText(surface, @intCast(i32, off_col), yy,
            row[0..], 15, 0);
    }
}

pub fn paintLine(surface: *std_cell.Surface, line: []const u8) void {
    std_cell.surfaceClear(surface, 0);
    std_cell.surfaceDrawText(surface, 0, 0, line, 15, 0);
}
