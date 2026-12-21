// stdlib_cell_diff_xmod — std_cell diff/run/forced-damage contract.
//
// Covers coalesced style-homogeneous runs, aliasing of Run.cells into the
// back-surface row slice, Run pointer/length/style/chars, rect callbacks,
// forced-rect recording/clipping, 32-rect overflow to force_all, collector
// capacity overflow, commit copy/damage clear, and sink failure propagation.
//
// GREEN: deterministic stdout `cell diff ok\n` (RUNRC=0).
const std = @import("std");
const std_cell = @import("std_cell.zig");

var g_front: [64]std_cell.Cell = undefined;
var g_back: [64]std_cell.Cell = undefined;

const CELL_SZ: usize = @sizeOf(std_cell.Cell);

const SinkCtx = struct {
    runs: [16]std_cell.Run,
    run_n: usize,
    rects: [16]std_cell.Rect,
    rect_n: usize,
    back_base: usize,
    cols: usize,
    fail_first_run: bool,
};

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn checkAlias(ctx: *const SinkCtx, run: *const std_cell.Run, what: []const u8) void {
    const idx: usize = @intCast(usize, run.y) * ctx.cols + @intCast(usize, run.x);
    const want_ptr: usize = ctx.back_base + idx * CELL_SZ;
    ck(@ptrToInt(run.cells.ptr) == want_ptr, what);
    ck(run.cells.len == @intCast(usize, run.len), what);
}

fn sinkRun(ctx_arg: *void, run: *const std_cell.Run) bool {
    var c: *SinkCtx = @ptrCast(*SinkCtx, ctx_arg);
    if (c.fail_first_run) return false;
    checkAlias(c, run, "sink run alias");
    if (c.run_n < c.runs.len) {
        c.runs[c.run_n] = run.*;
        c.run_n += 1;
    } else {
        ck(false, "sink run capacity");
    }
    return true;
}

fn sinkRect(ctx_arg: *void, rect: *const std_cell.Rect) bool {
    var c: *SinkCtx = @ptrCast(*SinkCtx, ctx_arg);
    if (c.rect_n < c.rects.len) {
        c.rects[c.rect_n] = rect.*;
        c.rect_n += 1;
    } else {
        ck(false, "sink rect capacity");
    }
    return true;
}

pub fn main() void {
    var s: std_cell.Surface = undefined;
    ck(std_cell.surfaceInit(&s, g_front[0..], g_back[0..], 8, 2), "init");

    var out: std_cell.Damage = undefined;
    var runs: [16]std_cell.Run = undefined;
    var rects: [16]std_cell.Rect = undefined;
    ck(std_cell.surfaceDiff(&s, runs[0..], rects[0..], &out), "empty diff ok");
    ck(out.run_count == 0 and out.rect_count == 0 and out.changed_cells == 0 and !out.overflow, "empty diff counts");

    std_cell.surfaceFillRect(&s, 0, 0, 4, 1, 3, 1);
    std_cell.surfaceDrawText(&s, 4, 0, "AB", 3, 1);
    std_cell.surfaceFillRect(&s, 7, 0, 1, 1, 4, 2);
    std_cell.surfaceDrawText(&s, 1, 1, "Z", 2, 2);

    ck(std_cell.surfaceDiff(&s, runs[0..], rects[0..], &out), "paint diff ok");
    ck(out.run_count == 3 and out.rect_count == 0 and out.changed_cells == 8 and !out.overflow, "paint diff counts");
    ck(runs[0].x == 0 and runs[0].y == 0 and runs[0].len == 6, "run0 geometry");
    ck(runs[0].fg == 3 and runs[0].bg == 1 and runs[0].attr == 0, "run0 style");
    ck(runs[0].cells.len == 6, "run0 len");
    ck(runs[0].cells[0].ch == ' ' and runs[0].cells[3].ch == ' ', "run0 blanks");
    ck(runs[0].cells[4].ch == 'A' and runs[0].cells[5].ch == 'B', "run0 chars");
    ck(@ptrToInt(runs[0].cells.ptr) == @ptrToInt(&g_back[0]), "run0 aliases back row");
    ck(runs[1].x == 7 and runs[1].y == 0 and runs[1].len == 1 and runs[1].fg == 4 and runs[1].bg == 2, "run1 style split");
    ck(runs[1].cells[0].ch == ' ', "run1 blank char");
    ck(runs[2].x == 1 and runs[2].y == 1 and runs[2].len == 1 and runs[2].fg == 2 and runs[2].bg == 2, "run2 geometry");
    ck(runs[2].cells[0].ch == 'Z', "run2 char");
    ck(@ptrToInt(runs[2].cells.ptr) == @ptrToInt(&g_back[8 + 1]), "run2 aliases back row");

    std_cell.surfaceCommit(&s);
    ck(s.front[0].fg == 3 and s.front[4].ch == 'A' and s.front[7].bg == 2 and s.front[9].ch == 'Z', "commit copies back to front");
    ck(std_cell.surfaceDiff(&s, runs[0..], rects[0..], &out), "post-commit diff ok");
    ck(out.run_count == 0 and out.rect_count == 0 and out.changed_cells == 0, "post-commit clean");

    std_cell.surfaceDrawText(&s, 2, 1, "K", 6, 6);
    var ctx = SinkCtx{
        .runs = undefined,
        .run_n = 0,
        .rects = undefined,
        .rect_n = 0,
        .back_base = @ptrToInt(&g_back[0]),
        .cols = 8,
        .fail_first_run = false,
    };
    var sink = std_cell.DiffSink{
        .ctx = @ptrCast(*void, &ctx),
        .run_fn = sinkRun,
        .rect_fn = sinkRect,
    };
    ck(std_cell.surfaceDiffEmit(&s, &sink), "emit ok");
    ck(ctx.run_n == 1 and ctx.rect_n == 0, "emit counts");
    ck(ctx.runs[0].x == 2 and ctx.runs[0].y == 1 and ctx.runs[0].len == 1, "emit run geom");
    ck(ctx.runs[0].cells[0].ch == 'K' and ctx.runs[0].fg == 6 and ctx.runs[0].bg == 6, "emit run char");
    ctx.fail_first_run = true;
    ctx.run_n = 0;
    ck(!std_cell.surfaceDiffEmit(&s, &sink), "emit propagates sink failure");
    ctx.fail_first_run = false;

    std_cell.surfaceCommit(&s);
    std_cell.surfaceInvalidate(&s, 6, 0, 1, 1);
    ck(s.force_count == 1 and !s.force_all, "invalidate records rect");
    ck(std_cell.surfaceDiff(&s, runs[0..], rects[0..], &out), "forced diff ok");
    ck(out.run_count == 1 and out.rect_count == 1 and out.changed_cells == 1, "forced diff counts");
    ck(rects[0].x == 6 and rects[0].y == 0 and rects[0].w == 1 and rects[0].h == 1, "forced rect geom");
    ck(runs[0].x == 6 and runs[0].y == 0 and runs[0].len == 1, "forced run geom");
    ck(runs[0].fg == 0 and runs[0].bg == 0 and runs[0].attr == 0, "forced run style");
    ck(runs[0].cells[0].ch == ' ', "forced run char");
    std_cell.surfaceCommit(&s);
    ck(s.force_count == 0 and !s.force_all, "commit clears forced damage");
    ck(std_cell.surfaceDiff(&s, runs[0..], rects[0..], &out), "post-force-commit diff ok");
    ck(out.run_count == 0 and out.rect_count == 0 and out.changed_cells == 0, "post-force-commit clean");

    std_cell.surfaceInvalidate(&s, -1, 0, 3, 1);
    ck(s.force_count == 1, "clipped invalidate recorded");
    ck(std_cell.surfaceDiff(&s, runs[0..], rects[0..], &out), "clipped forced diff ok");
    ck(rects[0].x == 0 and rects[0].y == 0 and rects[0].w == 2 and rects[0].h == 1, "invalidate clips rect");
    ck(out.run_count == 1 and runs[0].len == 2 and out.changed_cells == 2, "clipped forced run");
    std_cell.surfaceCommit(&s);
    std_cell.surfaceClear(&s, 0);
    std_cell.surfaceCommit(&s);

    var k: i32 = 0;
    while (k < 32) : (k += 1) {
        std_cell.surfaceInvalidate(&s, k % 8, 0, 1, 1);
    }
    ck(s.force_count == 32 and !s.force_all, "32 rects cap");
    std_cell.surfaceInvalidate(&s, 0, 0, 1, 1);
    ck(s.force_all and s.force_count == 0, "33rd rect overflow force_all");

    ck(std_cell.surfaceDiff(&s, runs[0..], rects[0..], &out), "force_all diff ok");
    ck(out.rect_count == 1 and rects[0].x == 0 and rects[0].y == 0 and rects[0].w == 8 and rects[0].h == 2, "force_all full rect");
    ck(out.run_count == 2 and out.changed_cells == 16, "force_all row runs");
    ck(runs[0].x == 0 and runs[0].y == 0 and runs[0].len == 8 and runs[0].fg == 0 and runs[0].bg == 0, "force_all row0");
    ck(runs[1].x == 0 and runs[1].y == 1 and runs[1].len == 8, "force_all row1");
    ck(@ptrToInt(runs[1].cells.ptr) == @ptrToInt(&g_back[8]), "force_all row1 alias");

    var one_run: [1]std_cell.Run = undefined;
    var one_rect: [1]std_cell.Rect = undefined;
    ck(!std_cell.surfaceDiff(&s, one_run[0..], one_rect[0..], &out), "collector overflow returns false");
    ck(out.overflow and out.run_count == 1 and out.rect_count == 1 and out.changed_cells == 16, "collector overflow counts");

    std_cell.surfaceCommit(&s);
    ck(!s.force_all and s.force_count == 0, "commit clears force_all");
    ck(s.generation == 0, "commit keeps generation");
    std_cell.surfaceInvalidateAll(&s);
    ck(s.force_all and s.force_count == 0 and s.generation == 1, "invalidateAll sets force and bumps generation");
    std_cell.surfaceCommit(&s);
    ck(!s.force_all and s.generation == 1, "commit leaves generation");

    std.io.write("cell diff ok\n");
}
