const std = @import("std");
const life = @import("life.zig");

@cInclude("zig_runtime.h");
@cInclude("<stdlib.h>");

extern "c" fn system(s: *const c_char) i32;

pub fn main() !void {
    var grid: [800]life.Cell = undefined;
    var next: [800]life.Cell = undefined;

    const s_grid = grid[0..];
    const s_next = next[0..];

    life.init(s_grid);

    var gen: u32 = 0;
    while (gen < 100) {
        // Clear screen
        _ = system("cls"); // For Windows. On Unix use "clear"

        // Print grid
        var y: usize = 0;
        while (y < life.HEIGHT) {
            var x: usize = 0;
            while (x < life.WIDTH) {
                const cell = life.get(s_grid, x, y);
                const ch = life.cellChar(cell);
                std.io.print("{c}", .{ch});
                x += 1;
            }
            std.io.print("\n", .{});
            y += 1;
        }
        std.io.print("Generation: {}\n", .{gen});

        life.step(s_grid, s_next);

        gen += 1;
        std.io.sleepMs(100);
    }
}
