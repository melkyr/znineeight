// stdlib_cell_scroll_xmod — std_cell vertical scroll ghost/damage contract.
//
// Covers whole-surface and clipped-subrect scrolls, front/back ghost shift,
// exposed band blank fill (ch=' ', fg=0, bg=bg, attr=0), forced exposed-band
// rect, diff after caller repaint, invalid geometry no-op, and dy exceeding
// rect height.
//
// GREEN: deterministic stdout `cell scroll ok\n` (RUNRC=0).
const std = @import("std");
const std_cell = @import("std_cell.zig");

var g_front: [64]std_cell.Cell = undefined;
var g_back: [64]std_cell.Cell = undefined;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn checkCell(c: std_cell.Cell, ch: u8, fg: u8, bg: u8, what: []const u8) void {
    ck(c.ch == ch and c.fg == fg and c.bg == bg and c.attr == 0, what);
}

pub fn main() void {
    var s: std_cell.Surface = undefined;
    ck(std_cell.surfaceInit(&s, g_front[0..], g_back[0..], 5, 4), "init");
    std_cell.surfaceDrawText(&s, 0, 0, "00000", 1, 1);
    std_cell.surfaceDrawText(&s, 0, 1, "11111", 2, 1);
    std_cell.surfaceDrawText(&s, 0, 2, "22222", 3, 1);
    std_cell.surfaceDrawText(&s, 0, 3, "33333", 4, 1);
    std_cell.surfaceCommit(&s);

    ck(std_cell.surfaceScroll(&s, 0, 0, 5, 4, 1, 6), "scroll down ok");
    ck(s.force_count == 1 and !s.force_all, "scroll down forced band");
    var x: i32 = 0;
    while (x < 5) : (x += 1) {
        const xi: usize = @intCast(usize, x);
        checkCell(s.front[xi], ' ', 0, 6, "down exposed front blank");
        checkCell(s.back[xi], ' ', 0, 6, "down exposed back blank");
    }
    var y: i32 = 1;
    while (y < 4) : (y += 1) {
        const yi: usize = @intCast(usize, y);
        var k: i32 = 0;
        while (k < 5) : (k += 1) {
            const ch: u8 = @intCast(u8, '0' + @intCast(u8, y - 1));
            const fg: u8 = @intCast(u8, y);
            checkCell(s.front[yi * 5 + @intCast(usize, k)], ch, fg, 1, "down shifted front");
            checkCell(s.back[yi * 5 + @intCast(usize, k)], ch, fg, 1, "down shifted back");
        }
    }

    std_cell.surfaceDrawText(&s, 0, 0, "NNNNN", 7, 1);
    var runs: [8]std_cell.Run = undefined;
    var rects: [8]std_cell.Rect = undefined;
    var out: std_cell.Damage = undefined;
    ck(std_cell.surfaceDiff(&s, runs[0..], rects[0..], &out), "post-scroll diff ok");
    ck(out.rect_count == 1 and out.run_count == 1 and out.changed_cells == 5, "post-scroll diff counts");
    ck(rects[0].x == 0 and rects[0].y == 0 and rects[0].w == 5 and rects[0].h == 1, "post-scroll band rect");
    ck(runs[0].x == 0 and runs[0].y == 0 and runs[0].len == 5, "post-scroll run geom");
    ck(runs[0].fg == 7 and runs[0].bg == 1 and runs[0].cells[0].ch == 'N' and runs[0].cells[4].ch == 'N', "post-scroll run content");
    std_cell.surfaceCommit(&s);

    ck(std_cell.surfaceScroll(&s, 1, 0, 3, 4, -2, 8), "scroll up subrect ok");
    checkCell(s.front[0], 'N', 7, 1, "subrect row0 left untouched");
    checkCell(s.front[1], '1', 2, 1, "subrect row0 src row2");
    checkCell(s.front[3], '1', 2, 1, "subrect row0 right inside");
    checkCell(s.front[4], 'N', 7, 1, "subrect row0 right untouched");
    checkCell(s.front[5], '0', 1, 1, "subrect row1 left untouched");
    checkCell(s.front[6], '2', 3, 1, "subrect row1 src row3");
    checkCell(s.front[8], '2', 3, 1, "subrect row1 right inside");
    checkCell(s.front[9], '0', 1, 1, "subrect row1 right untouched");
    checkCell(s.front[10], '1', 2, 1, "subrect row2 left untouched");
    checkCell(s.front[11], ' ', 0, 8, "subrect row2 exposed front");
    checkCell(s.front[13], ' ', 0, 8, "subrect row2 exposed right");
    checkCell(s.front[14], '1', 2, 1, "subrect row2 right untouched");
    checkCell(s.front[15], '2', 3, 1, "subrect row3 left untouched");
    checkCell(s.front[18], ' ', 0, 8, "subrect row3 exposed back");
    checkCell(s.front[19], '2', 3, 1, "subrect row3 right untouched");
    checkCell(s.back[11], ' ', 0, 8, "subrect back ghost exposed");
    checkCell(s.back[17], ' ', 0, 8, "subrect back ghost exposed2");

    ck(std_cell.surfaceDiff(&s, runs[0..], rects[0..], &out), "subrect diff ok");
    ck(out.rect_count == 1 and out.run_count == 2 and out.changed_cells == 6, "subrect diff counts");
    ck(rects[0].x == 1 and rects[0].y == 2 and rects[0].w == 3 and rects[0].h == 2, "subrect exposed rect");
    ck(runs[0].x == 1 and runs[0].y == 2 and runs[0].len == 3 and runs[0].fg == 0 and runs[0].bg == 8, "subrect run0");
    ck(runs[1].x == 1 and runs[1].y == 3 and runs[1].len == 3 and runs[1].cells[0].ch == ' ', "subrect run1");
    std_cell.surfaceCommit(&s);
    ck(s.force_count == 0 and !s.force_all, "subrect commit clears");

    const saved: u8 = s.front[0].ch;
    ck(!std_cell.surfaceScroll(&s, 0, 0, 0, 4, 1, 9), "zero width false");
    ck(!std_cell.surfaceScroll(&s, 0, 0, 5, 0, 1, 9), "zero height false");
    ck(!std_cell.surfaceScroll(&s, 5, 0, 1, 4, 1, 9), "outside cols false");
    ck(!std_cell.surfaceScroll(&s, 0, 4, 5, 1, 1, 9), "outside rows false");
    ck(s.force_count == 0 and !s.force_all and s.front[0].ch == saved, "invalid geometry no mutation");

    ck(std_cell.surfaceScroll(&s, 0, 0, 5, 4, 7, 10), "dy over height ok");
    ck(s.force_count == 1 and !s.force_all, "dy over height forced");
    var i: usize = 0;
    while (i < 20) : (i += 1) {
        checkCell(s.front[i], ' ', 0, 10, "full exposed front blank");
        checkCell(s.back[i], ' ', 0, 10, "full exposed back blank");
    }
    ck(s.force_rects[0].x == 0 and s.force_rects[0].y == 0 and s.force_rects[0].w == 5 and s.force_rects[0].h == 4, "full exposed rect");

    std.io.write("cell scroll ok\n");
}
