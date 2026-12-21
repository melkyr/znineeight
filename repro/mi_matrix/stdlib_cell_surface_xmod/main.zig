// stdlib_cell_surface_xmod — std_cell surface init/clear/fill/text contract.
//
// Covers init bounds/caps/aliasing/failure-preserves-state, shared blank-cell
// values (ch=' ', fg/bg per call, attr=0), rect clipping, UTF-8/ASCII
// sanitization, and text clipping.
//
// GREEN: deterministic stdout `cell surface ok\n` (RUNRC=0).
const std = @import("std");
const std_cell = @import("std_cell.zig");

var g_front: [64]std_cell.Cell = undefined;
var g_back: [64]std_cell.Cell = undefined;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn checkBlank(c: std_cell.Cell, fg: u8, bg: u8, what: []const u8) void {
    ck(c.ch == ' ' and c.fg == fg and c.bg == bg and c.attr == 0, what);
}

pub fn main() void {
    var s: std_cell.Surface = undefined;
    ck(!std_cell.surfaceInit(&s, g_front[0..], g_back[0..], 0, 4), "zero cols reject");
    ck(!std_cell.surfaceInit(&s, g_front[0..], g_back[0..], 4, 0), "zero rows reject");
    ck(!std_cell.surfaceInit(&s, g_front[0..7], g_back[0..8], 4, 2), "short front reject");
    ck(!std_cell.surfaceInit(&s, g_front[0..8], g_back[0..7], 4, 2), "short back reject");
    ck(std_cell.surfaceInit(&s, g_front[0..], g_back[0..], 4, 2), "valid init");
    ck(s.cols == 4 and s.rows == 2, "init dims");
    ck(s.front.len == 8 and s.back.len == 8, "init slice lengths");
    ck(s.generation == 0 and !s.force_all and s.force_count == 0, "init reset state");
    ck(@ptrToInt(s.front.ptr) == @ptrToInt(&g_front[0]), "front alias");
    ck(@ptrToInt(s.back.ptr) == @ptrToInt(&g_back[0]), "back alias");
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        checkBlank(s.front[i], 0, 0, "init front blank");
        checkBlank(s.back[i], 0, 0, "init back blank");
    }

    ck(!std_cell.surfaceInit(&s, g_front[0..5], g_back[0..], 3, 2), "short after valid");
    ck(s.cols == 4 and s.rows == 2 and s.front.len == 8, "failed init unchanged");

    var big: std_cell.Surface = undefined;
    ck(std_cell.surfaceInit(&big, g_front[0..], g_back[0..], 3, 2), "larger slices accepted");
    ck(big.front.len == 6 and big.back.len == 6, "larger slices truncated to need");
    ck(@ptrToInt(big.front.ptr) == @ptrToInt(&g_front[0]), "larger front alias");
    ck(@ptrToInt(big.back.ptr) == @ptrToInt(&g_back[0]), "larger back alias");

    ck(std_cell.surfaceInit(&s, g_front[0..], g_back[0..], 4, 2), "reinit");
    std_cell.surfaceClear(&s, 6);
    i = 0;
    while (i < 8) : (i += 1) {
        checkBlank(s.back[i], 0, 6, "clear back blank");
        checkBlank(s.front[i], 0, 0, "clear leaves front");
    }

    std_cell.surfaceFillRect(&s, -1, 0, 3, 2, 9, 4);
    checkBlank(s.back[0], 9, 4, "fill clip x0");
    checkBlank(s.back[1], 9, 4, "fill clip x1");
    checkBlank(s.back[2], 0, 6, "fill clip right edge untouched");
    checkBlank(s.back[4], 9, 4, "fill row1 x0");
    checkBlank(s.back[5], 9, 4, "fill row1 x1");
    checkBlank(s.back[6], 0, 6, "fill row1 x2 untouched");
    std_cell.surfaceFillRect(&s, 9, 0, 3, 2, 9, 4);
    std_cell.surfaceFillRect(&s, 0, 0, 0, 2, 9, 4);
    std_cell.surfaceFillRect(&s, 0, 0, 3, -2, 9, 4);
    checkBlank(s.back[3], 0, 6, "fill outside/zero ignored");

    std_cell.surfaceClear(&s, 1);
    std_cell.surfaceDrawText(&s, 0, 0, "\x01\xC3\xA9A\xCC\x81B", 5, 2);
    checkBlank(s.back[4], 0, 1, "sanitize trailing untouched");
    ck(s.back[0].ch == '?' and s.back[0].fg == 5 and s.back[0].bg == 2 and s.back[0].attr == 0, "control sanitize");
    ck(s.back[1].ch == '?' and s.back[1].fg == 5 and s.back[1].bg == 2, "non-ascii sanitize");
    ck(s.back[2].ch == 'A' and s.back[2].fg == 5 and s.back[2].bg == 2, "ascii literal");
    ck(s.back[3].ch == 'B' and s.back[3].fg == 5 and s.back[3].bg == 2, "combining dropped no advance");

    std_cell.surfaceDrawText(&s, 3, 1, "XYZ", 8, 7);
    ck(s.back[7].ch == 'X' and s.back[7].fg == 8 and s.back[7].bg == 7, "text right clip");
    checkBlank(s.back[4], 0, 1, "text clipped cells untouched");
    std_cell.surfaceDrawText(&s, -1, 1, "PQ", 8, 7);
    ck(s.back[4].ch == 'Q' and s.back[4].fg == 8 and s.back[4].bg == 7, "text left clip advance");
    ck(s.back[7].ch == 'X', "left clip does not touch later cell");

    std.io.write("cell surface ok\n");
}
