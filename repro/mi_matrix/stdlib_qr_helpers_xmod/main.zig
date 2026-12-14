// stdlib_qr_helpers_xmod — STDLIB std_qr cellDim/moduleAt GREEN fixture.
//
// Covers the quiet-zone-aware helpers without changing renderCells/renderMono:
//   - cellDim is size + 8 (v1 21 -> 29; v6 41 -> 49);
//   - moduleAt matches q.modules for every in-range cell and is zero in the
//     4-cell quiet zone and outside [0, cellDim);
//   - renderCells matches moduleAt for every cell.
//
// GREEN (contract): deterministic byte-exact stdout (RUNRC=0), ending
// `qr helpers ok`.
const std = @import("std");
const qr = @import("std_qr.zig");

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn checkQr(q: *const qr.QrCode, want_dim: usize, label: []const u8) void {
    const dim = qr.cellDim(q);
    ck(dim == want_dim, "cellDim");
    const n: usize = @intCast(usize, q.size);
    ck(dim == n + 8, "cellDim relation");
    const mods: [*]const u8 = @ptrCast([*]const u8, &q.modules);

    var cy: usize = 0;
    while (cy < dim) : (cy += 1) {
        var cx: usize = 0;
        while (cx < dim) : (cx += 1) {
            const got = qr.moduleAt(q, cx, cy);
            var want: u8 = 0;
            if (cx >= 4 and cx < 4 + n and cy >= 4 and cy < 4 + n) {
                want = mods[(cy - 4) * qr.MAX_MODULES + (cx - 4)];
            }
            ck(got == want, "moduleAt cell");
            if (cx < 4 or cy < 4 or cx >= 4 + n or cy >= 4 + n) {
                ck(got == 0, "moduleAt quiet zone");
            }
        }
    }
    ck(qr.moduleAt(q, dim, 0) == 0, "moduleAt cx out of range");
    ck(qr.moduleAt(q, 0, dim) == 0, "moduleAt cy out of range");
    ck(qr.moduleAt(q, dim + 7, dim + 9) == 0, "moduleAt far out of range");

    var cells: [2401]u8 = undefined;
    qr.renderCells(q, cells[0..], dim);
    cy = 0;
    while (cy < dim) : (cy += 1) {
        var cx2: usize = 0;
        while (cx2 < dim) : (cx2 += 1) {
            ck(cells[cy * dim + cx2] == qr.moduleAt(q, cx2, cy), "renderCells/moduleAt parity");
        }
    }

    std.io.write("cellDim ");
    std.io.write(label);
    std.io.write(" ");
    std.io.printInt(@intCast(i32, n));
    std.io.write(" ");
    std.io.printInt(@intCast(i32, dim));
    std.io.write("\n");
    std.io.write("moduleAt ");
    std.io.write(label);
    std.io.write(" ok\n");
    std.io.write("renderCells ");
    std.io.write(label);
    std.io.write(" ok\n");
}

pub fn main() void {
    var q: qr.QrCode = undefined;
    qr.encodeBytes("HELLO", &q) catch @panic("encode v1");
    ck(q.version == 1 and q.size == 21, "v1");
    checkQr(&q, 29, "v1");

    var data: [134]u8 = undefined;
    var i: usize = 0;
    while (i < data.len) : (i += 1) data[i] = 'X';
    qr.encodeBytes(data[0..], &q) catch @panic("encode v6");
    ck(q.version == 6 and q.size == 41, "v6");
    checkQr(&q, 49, "v6");

    std.io.write("qr helpers ok\n");
}
