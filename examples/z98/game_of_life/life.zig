pub const Cell = union(enum) {
    Dead,
    Alive,
};

const Point = struct {
    x: usize,
    y: usize,
};

pub const WIDTH: usize = 40;
pub const HEIGHT: usize = 20;
pub const CELL_COUNT: usize = WIDTH * HEIGHT;

fn setPattern(grid: []Cell, base_x: usize, base_y: usize, cells: []const Point) void {
    var i: usize = 0;
    while (i < cells.len) {
        const offset = cells[i];
        const x = base_x + offset.x;
        const y = base_y + offset.y;
        set(grid, x, y, Cell{ .Alive = {} });
        i += 1;
    }
}

pub fn init(grid: []Cell) void {
    var i: usize = 0;
    while (i < CELL_COUNT) {
        grid[i] = Cell{ .Dead = {} };
        i += 1;
    }

    // Glider
    set(grid, 1, 0, Cell{ .Alive = {} });
    set(grid, 2, 1, Cell{ .Alive = {} });
    set(grid, 0, 2, Cell{ .Alive = {} });
    set(grid, 1, 2, Cell{ .Alive = {} });
    set(grid, 2, 2, Cell{ .Alive = {} });

    // Blinker at (10,5)
    const blinker = [3]Point{
        Point{ .x = @intCast(usize, 0), .y = @intCast(usize, 0) },
        Point{ .x = @intCast(usize, 1), .y = @intCast(usize, 0) },
        Point{ .x = @intCast(usize, 2), .y = @intCast(usize, 0) },
    };
    setPattern(grid, 10, 5, blinker[0..]);

    // Block at (20,5)
    const block = [4]Point{
        Point{ .x = @intCast(usize, 0), .y = @intCast(usize, 0) },
        Point{ .x = @intCast(usize, 1), .y = @intCast(usize, 0) },
        Point{ .x = @intCast(usize, 0), .y = @intCast(usize, 1) },
        Point{ .x = @intCast(usize, 1), .y = @intCast(usize, 1) },
    };
    setPattern(grid, 20, 5, block[0..]);

    // Beehive at (25,10)
    const beehive = [6]Point{
        Point{ .x = @intCast(usize, 1), .y = @intCast(usize, 0) }, Point{ .x = @intCast(usize, 2), .y = @intCast(usize, 0) },
        Point{ .x = @intCast(usize, 0), .y = @intCast(usize, 1) }, Point{ .x = @intCast(usize, 3), .y = @intCast(usize, 1) },
        Point{ .x = @intCast(usize, 1), .y = @intCast(usize, 2) }, Point{ .x = @intCast(usize, 2), .y = @intCast(usize, 2) }
    };
    setPattern(grid, 25, 10, beehive[0..]);

    // LWSS at (5,15) – Lightweight Spaceship (moves right)
    const lwss = [9]Point{
        Point{ .x = @intCast(usize, 1), .y = @intCast(usize, 0) }, Point{ .x = @intCast(usize, 2), .y = @intCast(usize, 0) }, Point{ .x = @intCast(usize, 3), .y = @intCast(usize, 0) }, Point{ .x = @intCast(usize, 4), .y = @intCast(usize, 0) },
        Point{ .x = @intCast(usize, 0), .y = @intCast(usize, 1) }, Point{ .x = @intCast(usize, 4), .y = @intCast(usize, 1) },
        Point{ .x = @intCast(usize, 4), .y = @intCast(usize, 2) },
        Point{ .x = @intCast(usize, 0), .y = @intCast(usize, 3) }, Point{ .x = @intCast(usize, 3), .y = @intCast(usize, 3) }
    };
    setPattern(grid, 5, 15, lwss[0..]);
}

pub fn get(grid: []Cell, x: usize, y: usize) Cell {
    if (x >= WIDTH or y >= HEIGHT) return Cell{ .Dead = {} };
    return grid[y * WIDTH + x];
}

pub fn set(grid: []Cell, x: usize, y: usize, cell: Cell) void {
    if (x >= WIDTH or y >= HEIGHT) return;
    grid[y * WIDTH + x] = cell;
}

pub fn countNeighbors(grid: []Cell, x: usize, y: usize) u8 {
    var count: u8 = 0;
    var dy: i32 = -1;
    while (dy <= 1) : (dy += 1) {
        var dx: i32 = -1;
        while (dx <= 1) : (dx += 1) {
            if (dx == 0 and dy == 0) continue;

            const nx = @intCast(i32, x) + dx;
            const ny = @intCast(i32, y) + dy;

            if (nx >= 0 and nx < @intCast(i32, WIDTH) and ny >= 0 and ny < @intCast(i32, HEIGHT)) {
                const cell = get(grid, @intCast(usize, nx), @intCast(usize, ny));
                switch (cell) {
                    .Alive => count += 1,
                    .Dead => {},
                    else => unreachable,
                }
            }
        }
    }
    return count;
}

pub fn cellChar(cell: Cell) u8 {
    return switch (cell) {
        .Dead => ' ',
        .Alive => '#',
        else => unreachable,
    };
}

pub fn step(grid: []Cell, next: []Cell) void {
    var y: usize = 0;
    while (y < HEIGHT) {
        var x: usize = 0;
        while (x < WIDTH) {
            const neighbors = countNeighbors(grid, x, y);
            const current = get(grid, x, y);
            const next_state = switch (current) {
                .Alive => if (neighbors < 2 or neighbors > 3) Cell{ .Dead = {} } else Cell{ .Alive = {} },
                .Dead => if (neighbors == 3) Cell{ .Alive = {} } else Cell{ .Dead = {} },
                else => unreachable,
            };
            set(next, x, y, next_state);
            x += 1;
        }
        y += 1;
    }

    var i: usize = 0;
    while (i < CELL_COUNT) {
        grid[i] = next[i];
        i += 1;
    }
}
