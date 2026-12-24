pub const Cell = struct { ch: u8, fg: u8, bg: u8, attr: u8 };

pub const Rect = struct { x: u16, y: u16, w: u16, h: u16 };

pub const Run = struct {
    x: u16,
    y: u16,
    len: u16,
    fg: u8,
    bg: u8,
    attr: u8,
    cells: []const Cell,
};

pub const Damage = struct {
    run_count: usize,
    rect_count: usize,
    changed_cells: usize,
    overflow: bool,
};

pub const DiffSink = struct {
    ctx: *void,
    run_fn: fn (*void, *const Run) bool,
    rect_fn: fn (*void, *const Rect) bool,
};

pub const FORCE_MAX_RECTS: usize = 32;

pub const Surface = struct {
    cols: u16,
    rows: u16,
    front: []Cell,
    back: []Cell,
    generation: u32,
    force_all: bool,
    force_count: u8,
    force_rects: [32]Rect,
};

const Clip = struct { x0: i32, y0: i32, x1: i32, y1: i32 };

const Collector = struct {
    runs: []Run,
    rects: []Rect,
    out: *Damage,
    run_written: usize,
    rect_written: usize,
};

fn blankCell(fg: u8, bg: u8) Cell {
    return Cell{ .ch = ' ', .fg = fg, .bg = bg, .attr = 0 };
}

fn cellEq(a: Cell, b: Cell) bool {
    return a.ch == b.ch and a.fg == b.fg and a.bg == b.bg and a.attr == b.attr;
}

fn clipRect(surface: *const Surface, x: i32, y: i32, w: i32, h: i32) Clip {
    const cols: i32 = @intCast(i32, surface.cols);
    const rows: i32 = @intCast(i32, surface.rows);
    var r = Clip{ .x0 = x, .y0 = y, .x1 = x + w, .y1 = y + h };
    if (r.x0 < 0) r.x0 = 0;
    if (r.y0 < 0) r.y0 = 0;
    if (r.x1 < 0) r.x1 = 0;
    if (r.y1 < 0) r.y1 = 0;
    if (r.x0 > cols) r.x0 = cols;
    if (r.y0 > rows) r.y0 = rows;
    if (r.x1 > cols) r.x1 = cols;
    if (r.y1 > rows) r.y1 = rows;
    if (r.x1 < r.x0) r.x1 = r.x0;
    if (r.y1 < r.y0) r.y1 = r.y0;
    return r;
}

pub fn surfaceInit(surface: *Surface, front: []Cell, back: []Cell, cols: u16, rows: u16) bool {
    if (cols == 0 or rows == 0) return false;
    const cu: u32 = @intCast(u32, cols);
    const ru: u32 = @intCast(u32, rows);
    const need32: u32 = cu * ru;
    const need: usize = @intCast(usize, need32);
    if (front.len < need or back.len < need) return false;

    surface.cols = cols;
    surface.rows = rows;
    surface.front = front[0..need];
    surface.back = back[0..need];
    surface.generation = 0;
    surface.force_all = false;
    surface.force_count = 0;
    var i: usize = 0;
    while (i < FORCE_MAX_RECTS) : (i += 1) {
        surface.force_rects[i] = Rect{ .x = 0, .y = 0, .w = 0, .h = 0 };
    }
    const blank = blankCell(0, 0);
    i = 0;
    while (i < need) : (i += 1) {
        surface.front[i] = blank;
        surface.back[i] = blank;
    }
    return true;
}

pub fn surfaceClear(surface: *Surface, bg: u8) void {
    const blank = blankCell(0, bg);
    var i: usize = 0;
    while (i < surface.back.len) : (i += 1) {
        surface.back[i] = blank;
    }
}

pub fn surfaceFillRect(surface: *Surface, x: i32, y: i32, w: i32, h: i32, fg: u8, bg: u8) void {
    const r = clipRect(surface, x, y, w, h);
    const cols: usize = @intCast(usize, surface.cols);
    const blank = blankCell(fg, bg);
    var yy: i32 = r.y0;
    while (yy < r.y1) : (yy += 1) {
        const base: usize = @intCast(usize, yy) * cols;
        var xx: i32 = r.x0;
        while (xx < r.x1) : (xx += 1) {
            const idx: usize = base + @intCast(usize, xx);
            surface.back[idx] = blank;
        }
    }
}

fn isCombining(cp: u32) bool {
    return (cp >= 0x0300 and cp <= 0x036F) or
        (cp >= 0x1AB0 and cp <= 0x1AFF) or
        (cp >= 0x1DC0 and cp <= 0x1DFF) or
        (cp >= 0x20D0 and cp <= 0x20FF) or
        (cp >= 0xFE20 and cp <= 0xFE2F);
}

const CP_INVALID: u32 = 0xFFFFFFFF;

fn decodeUtf8(text: []const u8, pos: *usize) u32 {
    const b = text[pos.*];
    pos.* += 1;
    if (b < 0x80) return b;
    var need: usize = 0;
    var cp: u32 = 0;
    if ((b & 0xE0) == 0xC0) {
        need = 1;
        cp = b & 0x1F;
    } else if ((b & 0xF0) == 0xE0) {
        need = 2;
        cp = b & 0x0F;
    } else if ((b & 0xF8) == 0xF0) {
        need = 3;
        cp = b & 0x07;
    } else {
        return CP_INVALID;
    }
    var k: usize = 0;
    while (k < need) : (k += 1) {
        if (pos.* >= text.len) return CP_INVALID;
        const c = text[pos.*];
        if ((c & 0xC0) != 0x80) return CP_INVALID;
        cp = (cp << 6) | @intCast(u32, c & 0x3F);
        pos.* += 1;
    }
    return cp;
}

fn foldCp(cp: u32) u8 {
    if (cp >= 32 and cp <= 126) return @intCast(u8, cp);
    if (isCombining(cp)) return 0;
    return '?';
}

pub fn surfaceDrawText(surface: *Surface, x: i32, y: i32, text: []const u8, fg: u8, bg: u8) void {
    var pos: usize = 0;
    var cx: i32 = x;
    const cols: i32 = @intCast(i32, surface.cols);
    const rows: i32 = @intCast(i32, surface.rows);
    while (pos < text.len) {
        const cp = decodeUtf8(text, &pos);
        const f = foldCp(cp);
        if (f != 0) {
            if (cx >= 0 and y >= 0 and cx < cols and y < rows) {
                const idx: usize = @intCast(usize, y) * @intCast(usize, surface.cols) +
                    @intCast(usize, cx);
                surface.back[idx] = Cell{ .ch = f, .fg = fg, .bg = bg, .attr = 0 };
            }
            cx += 1;
        }
    }
}

pub fn surfaceInvalidate(surface: *Surface, x: i32, y: i32, w: i32, h: i32) void {
    const r = clipRect(surface, x, y, w, h);
    const rw: i32 = r.x1 - r.x0;
    const rh: i32 = r.y1 - r.y0;
    if (rw <= 0 or rh <= 0) return;
    if (surface.force_all) return;
    const fc: usize = @intCast(usize, surface.force_count);
    if (fc >= FORCE_MAX_RECTS) {
        surface.force_all = true;
        surface.force_count = 0;
        return;
    }
    surface.force_rects[fc] = Rect{
        .x = @intCast(u16, r.x0),
        .y = @intCast(u16, r.y0),
        .w = @intCast(u16, rw),
        .h = @intCast(u16, rh),
    };
    surface.force_count = @intCast(u8, fc + 1);
}

pub fn surfaceInvalidateAll(surface: *Surface) void {
    surface.force_all = true;
    surface.force_count = 0;
    if (surface.generation == 0xFFFFFFFF) {
        surface.generation = 1;
    } else {
        surface.generation += 1;
    }
}

fn shiftRow(cells: []Cell, cols: usize, r: Clip, dest_y: i32, dy: i32, bg: u8) void {
    const src_y: i32 = dest_y - dy;
    const dest_base: usize = @intCast(usize, dest_y) * cols;
    const exposed: bool = src_y < r.y0 or src_y >= r.y1;
    var src_base: usize = 0;
    if (!exposed) src_base = @intCast(usize, src_y) * cols;
    const blank = blankCell(0, bg);
    var x: i32 = r.x0;
    while (x < r.x1) : (x += 1) {
        const xi: usize = @intCast(usize, x);
        if (exposed) {
            cells[dest_base + xi] = blank;
        } else {
            cells[dest_base + xi] = cells[src_base + xi];
        }
    }
}

fn shiftGhost(cells: []Cell, cols: usize, r: Clip, dy: i32, bg: u8) void {
    if (dy > 0) {
        var y: i32 = r.y1 - 1;
        while (y >= r.y0) {
            shiftRow(cells, cols, r, y, dy, bg);
            if (y == r.y0) break;
            y -= 1;
        }
    } else if (dy < 0) {
        var y: i32 = r.y0;
        while (y < r.y1) : (y += 1) {
            shiftRow(cells, cols, r, y, dy, bg);
        }
    }
}

pub fn surfaceScroll(surface: *Surface, x: i32, y: i32, w: i32, h: i32, dy: i32, bg: u8) bool {
    if (w <= 0 or h <= 0) return false;
    const r = clipRect(surface, x, y, w, h);
    if (r.x1 <= r.x0 or r.y1 <= r.y0) return false;
    if (dy == 0) return true;

    const cols: usize = @intCast(usize, surface.cols);
    shiftGhost(surface.front, cols, r, dy, bg);
    shiftGhost(surface.back, cols, r, dy, bg);

    var by0: i32 = r.y0;
    var by1: i32 = r.y1;
    if (dy > 0) {
        const top_end: i32 = r.y0 + dy;
        by1 = if (top_end < r.y1) top_end else r.y1;
    } else {
        const bottom_start: i32 = r.y1 + dy;
        by0 = if (bottom_start > r.y0) bottom_start else r.y0;
    }
    const bw: i32 = r.x1 - r.x0;
    const bh: i32 = by1 - by0;
    if (bw > 0 and bh > 0) {
        surfaceInvalidate(surface, r.x0, by0, bw, bh);
    }
    return true;
}

fn cellForced(surface: *const Surface, x: i32, y: i32) bool {
    if (surface.force_all) return true;
    const count: usize = @intCast(usize, surface.force_count);
    var i: usize = 0;
    while (i < count) : (i += 1) {
        const rr = surface.force_rects[i];
        const rx: i32 = @intCast(i32, rr.x);
        const ry: i32 = @intCast(i32, rr.y);
        const rw: i32 = @intCast(i32, rr.w);
        const rh: i32 = @intCast(i32, rr.h);
        if (x >= rx and x < rx + rw and y >= ry and y < ry + rh) return true;
    }
    return false;
}

fn cellNeeds(surface: *const Surface, idx: usize, x: i32, y: i32) bool {
    if (surface.force_all) return true;
    if (cellForced(surface, x, y)) return true;
    return !cellEq(surface.front[idx], surface.back[idx]);
}

pub fn surfaceDiffEmit(surface: *Surface, sink: *const DiffSink) bool {
    if (surface.force_all) {
        const full = Rect{ .x = 0, .y = 0, .w = surface.cols, .h = surface.rows };
        if (!sink.rect_fn(sink.ctx, &full)) return false;
    } else {
        const rc: usize = @intCast(usize, surface.force_count);
        var ri: usize = 0;
        while (ri < rc) : (ri += 1) {
            const rr = surface.force_rects[ri];
            if (!sink.rect_fn(sink.ctx, &rr)) return false;
        }
    }

    const cols: usize = @intCast(usize, surface.cols);
    const rows_i: i32 = @intCast(i32, surface.rows);
    const cols_i: i32 = @intCast(i32, surface.cols);
    var y: i32 = 0;
    while (y < rows_i) : (y += 1) {
        const base: usize = @intCast(usize, y) * cols;
        var x: i32 = 0;
        while (x < cols_i) {
            const idx: usize = base + @intCast(usize, x);
            if (!cellNeeds(surface, idx, x, y)) {
                x += 1;
                continue;
            }
            const run_start: i32 = x;
            const first = surface.back[idx];
            var run_end: i32 = x + 1;
            while (run_end < cols_i) {
                const eidx: usize = base + @intCast(usize, run_end);
                if (!cellNeeds(surface, eidx, run_end, y)) break;
                const c = surface.back[eidx];
                if (c.fg != first.fg or c.bg != first.bg or c.attr != first.attr) break;
                run_end += 1;
            }
            const start: usize = base + @intCast(usize, run_start);
            const end: usize = base + @intCast(usize, run_end);
            const cells_const: []const Cell = surface.back[start..end];
            const run = Run{
                .x = @intCast(u16, run_start),
                .y = @intCast(u16, y),
                .len = @intCast(u16, run_end - run_start),
                .fg = first.fg,
                .bg = first.bg,
                .attr = first.attr,
                .cells = cells_const,
            };
            if (!sink.run_fn(sink.ctx, &run)) return false;
            x = run_end;
        }
    }
    return true;
}

fn collectRun(ctx_arg: *void, run: *const Run) bool {
    var c: *Collector = @ptrCast(*Collector, ctx_arg);
    c.out.changed_cells += @intCast(usize, run.len);
    if (c.run_written < c.runs.len) {
        c.runs[c.run_written] = Run{
            .x = run.x,
            .y = run.y,
            .len = run.len,
            .fg = run.fg,
            .bg = run.bg,
            .attr = run.attr,
            .cells = run.cells,
        };
        c.run_written += 1;
    } else {
        c.out.overflow = true;
    }
    return true;
}

fn collectRect(ctx_arg: *void, rect: *const Rect) bool {
    var c: *Collector = @ptrCast(*Collector, ctx_arg);
    if (c.rect_written < c.rects.len) {
        c.rects[c.rect_written] = Rect{
            .x = rect.x,
            .y = rect.y,
            .w = rect.w,
            .h = rect.h,
        };
        c.rect_written += 1;
    } else {
        c.out.overflow = true;
    }
    return true;
}

pub fn surfaceDiff(surface: *Surface, runs: []Run, rects: []Rect, out: *Damage) bool {
    out.run_count = 0;
    out.rect_count = 0;
    out.changed_cells = 0;
    out.overflow = false;
    var c = Collector{
        .runs = runs,
        .rects = rects,
        .out = out,
        .run_written = 0,
        .rect_written = 0,
    };
    const sink = DiffSink{
        .ctx = @ptrCast(*void, &c),
        .run_fn = collectRun,
        .rect_fn = collectRect,
    };
    const emitted = surfaceDiffEmit(surface, &sink);
    out.run_count = c.run_written;
    out.rect_count = c.rect_written;
    if (!emitted) return false;
    return !out.overflow;
}

pub fn surfaceCommit(surface: *Surface) void {
    var i: usize = 0;
    while (i < surface.front.len) : (i += 1) {
        surface.front[i] = surface.back[i];
    }
    surface.force_all = false;
    surface.force_count = 0;
    i = 0;
    while (i < FORCE_MAX_RECTS) : (i += 1) {
        surface.force_rects[i] = Rect{ .x = 0, .y = 0, .w = 0, .h = 0 };
    }
}

pub fn surfaceDumpCells(surface: *Surface, out: []u8) usize {
    var p: usize = 0;
    var y: u16 = 0;
    while (y < surface.rows) : (y += 1) {
        if (p >= out.len) break;
        const row_start = p;
        const base: usize = @intCast(usize, y) * @intCast(usize, surface.cols);
        var x: u16 = 0;
        while (x < surface.cols) : (x += 1) {
            if (p >= out.len) break;
            out[p] = surface.front[base + @intCast(usize, x)].ch;
            p += 1;
        }
        while (p > row_start and out[p - 1] == 32) {
            p -= 1;
        }
        if (p < out.len) {
            out[p] = 10;
            p += 1;
        }
    }
    return p;
}

fn hexLower(v: u8) u8 {
    const n = v & 15;
    if (n < 10) return '0' + n;
    return 'a' + (n - 10);
}

pub fn surfaceDumpTokens(surface: *Surface, out: []u8) usize {
    var p: usize = 0;
    var y: u16 = 0;
    while (y < surface.rows) : (y += 1) {
        if (p >= out.len) break;
        const row_start = p;
        const base: usize = @intCast(usize, y) * @intCast(usize, surface.cols);
        var x: u16 = 0;
        while (x < surface.cols) : (x += 1) {
            if (p + 1 >= out.len) break;
            const c = surface.front[base + @intCast(usize, x)];
            out[p] = hexLower(c.fg);
            out[p + 1] = hexLower(c.bg);
            p += 2;
        }
        while (p > row_start and out[p - 2] == '0' and out[p - 1] == '0') {
            p -= 2;
        }
        if (p < out.len) {
            out[p] = 10;
            p += 1;
        }
    }
    return p;
}
