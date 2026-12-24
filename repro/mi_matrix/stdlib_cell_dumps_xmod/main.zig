// stdlib_cell_dumps_xmod — std_cell exact cell/token dump format golden.
//
// Covers surfaceDumpCells trailing-space row trim, surfaceDumpTokens trailing
// "00" pair trim, front-buffer source, and bounded-output truncation behavior
// matching std_ui formatting.
//
// GREEN: deterministic stdout of the labeled CELLS/TOKENS dumps (RUNRC=0).
const std = @import("std");
const std_cell = @import("std_cell.zig");

var g_front: [64]std_cell.Cell = undefined;
var g_back: [64]std_cell.Cell = undefined;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

pub fn main() void {
    var s: std_cell.Surface = undefined;
    ck(std_cell.surfaceInit(&s, g_front[0..], g_back[0..], 6, 3), "init");
    std_cell.surfaceClear(&s, 0);
    std_cell.surfaceDrawText(&s, 0, 0, "Ab", 7, 2);
    std_cell.surfaceFillRect(&s, 3, 1, 2, 2, 4, 5);
    std_cell.surfaceDrawText(&s, 3, 1, "xy", 4, 5);
    std_cell.surfaceDrawText(&s, 5, 2, "Z", 1, 0);
    std_cell.surfaceCommit(&s);

    var cell_buf: [128]u8 = undefined;
    const cell_n = std_cell.surfaceDumpCells(&s, cell_buf[0..]);
    var tok_buf: [256]u8 = undefined;
    const tok_n = std_cell.surfaceDumpTokens(&s, tok_buf[0..]);

    std.io.write("CELLS\n");
    std.io.write(cell_buf[0..cell_n]);
    std.io.write("TOKENS\n");
    std.io.write(tok_buf[0..tok_n]);

    var trunc_c2: [2]u8 = undefined;
    const tc2 = std_cell.surfaceDumpCells(&s, trunc_c2[0..]);
    ck(tc2 == 2 and trunc_c2[0] == 'A' and trunc_c2[1] == 'b', "cell dump truncation");
    var trunc_c3: [3]u8 = undefined;
    const tc3 = std_cell.surfaceDumpCells(&s, trunc_c3[0..]);
    ck(tc3 == 3 and trunc_c3[2] == 10, "cell dump newline truncation");
    var trunc_t4: [4]u8 = undefined;
    const tt4 = std_cell.surfaceDumpTokens(&s, trunc_t4[0..]);
    ck(tt4 == 4 and trunc_t4[0] == '7' and trunc_t4[3] == '2', "token dump truncation");

    std_cell.surfaceDrawText(&s, 0, 0, "Q", 9, 9);
    var front_buf: [128]u8 = undefined;
    const fn2 = std_cell.surfaceDumpCells(&s, front_buf[0..]);
    ck(fn2 == cell_n and front_buf[0] == 'A' and front_buf[1] == 'b', "dumps read front");
}
