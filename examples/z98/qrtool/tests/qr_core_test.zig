// qr_core_test.zig — native focused core checks for examples/z98/qrtool.
//
// No std_gfx import: this test stays headless on Linux.
//
// No args:
//   - 17/18, 32/33, 53/54, 78/79, 106/107, 134/135 version and TooLong
//     boundaries;
//   - HELLO renderCells against the independent qrencode 4.1.1 matrix golden
//     (same literal as repro/mi_matrix/stdlib_qr_encode_xmod);
//   - renderMono(scale 4) shape and a dark-module pixel.
//
// <path>:
//   - parse the 1-bit BMP produced by qrtool for HELLO: exact 62-byte header,
//     palette, bottom-up row stride, 4x4 px module blocks, quiet zone, and the
//     full 21x21 HELLO matrix.

const std = @import("std");
const f = @import("std_file.zig");
const std_cell = @import("std_cell.zig");
const qr = @import("std_qr.zig");
const arena_mod = @import("std_arena.zig");
const qrtool = @import("../main.zig");

const hello_rows = [_][]const u8{
    "111111100101101111111",
    "100000100111001000001",
    "101110101101101011101",
    "101110100101001011101",
    "101110100010101011101",
    "100000100000101000001",
    "111111101010101111111",
    "000000001101100000000",
    "111011111111011000100",
    "000100001000001000010",
    "101000100010100011111",
    "110010001010001000010",
    "101001100110101010100",
    "000000001101010100110",
    "111111101001011100111",
    "100000101111110110000",
    "101110101001011100111",
    "101110100010001100110",
    "101110101110100010101",
    "100000101100001010010",
    "111111101100101100111",
};

var g_storage: [16384]u8 = undefined;
var g_arena = arena_mod.init(g_storage[0..]);
var g_show_front: [80 * 40]std_cell.Cell = undefined;
var g_show_back: [80 * 40]std_cell.Cell = undefined;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn le16(b: []const u8, off: usize) u16 {
    var v: u16 = @intCast(u16, b[off]);
    v = v | (@intCast(u16, b[off + 1]) << 8);
    return v;
}

fn le32(b: []const u8, off: usize) u32 {
    var v: u32 = @intCast(u32, b[off]);
    v = v | (@intCast(u32, b[off + 1]) << 8);
    v = v | (@intCast(u32, b[off + 2]) << 16);
    v = v | (@intCast(u32, b[off + 3]) << 24);
    return v;
}

fn pixelBit(b: []const u8, off: u32, stride: u32, h: u32, px: u32, py: u32) u8 {
    const row = h - 1 - py;
    const idx: usize = @intCast(usize, off + row * stride + (px >> 3));
    const bv: u32 = @intCast(u32, b[idx]);
    const sh: u32 = @intCast(u32, 7 - (px & 7));
    return @intCast(u8, (bv >> sh) & 1);
}

fn coreChecks() void {
    var data: [135]u8 = undefined;
    var i: usize = 0;
    while (i < 135) : (i += 1) data[i] = 'A';

    var q: qr.QrCode = undefined;
    qr.encodeBytes(data[0..17], &q) catch @panic("encode 17");
    ck(q.version == 1 and q.size == 21, "17 -> version 1");
    qr.encodeBytes(data[0..18], &q) catch @panic("encode 18");
    ck(q.version == 2 and q.size == 25, "18 -> version 2");
    qr.encodeBytes(data[0..32], &q) catch @panic("encode 32");
    ck(q.version == 2 and q.size == 25, "32 -> version 2");
    qr.encodeBytes(data[0..33], &q) catch @panic("encode 33");
    ck(q.version == 3 and q.size == 29, "33 -> version 3");
    qr.encodeBytes(data[0..53], &q) catch @panic("encode 53");
    ck(q.version == 3 and q.size == 29, "53 -> version 3");
    qr.encodeBytes(data[0..54], &q) catch @panic("encode 54");
    ck(q.version == 4 and q.size == 33, "54 -> version 4");
    qr.encodeBytes(data[0..78], &q) catch @panic("encode 78");
    ck(q.version == 4 and q.size == 33, "78 -> version 4");
    qr.encodeBytes(data[0..79], &q) catch @panic("encode 79");
    ck(q.version == 5 and q.size == 37, "79 -> version 5");
    qr.encodeBytes(data[0..106], &q) catch @panic("encode 106");
    ck(q.version == 5 and q.size == 37, "106 -> version 5");
    qr.encodeBytes(data[0..107], &q) catch @panic("encode 107");
    ck(q.version == 6 and q.size == 41, "107 -> version 6");
    qr.encodeBytes(data[0..134], &q) catch @panic("encode 134");
    ck(q.version == 6 and q.size == 41, "134 -> version 6");

    var too = false;
    qr.encodeBytes(data[0..135], &q) catch |e| {
        too = e == error.TooLong;
    };
    ck(too, "135 -> TooLong");

    // Preview bounds: the 80x40 cell grid fits v3 (37 cells) but not v4-v6.
    var surf: std_cell.Surface = undefined;
    ck(std_cell.surfaceInit(&surf, g_show_front[0..], g_show_back[0..], 80, 40),
        "show surface init");
    ck(qrtool.showFits(37), "v3 preview fits 80x40");
    qr.encodeBytes(data[0..54], &q) catch @panic("encode v4 preview");
    ck(!qrtool.showFits(@intCast(usize, q.size) + 8), "v4 preview too large");
    ck(!qrtool.renderShowSurface(&surf, &q), "v4 preview render rejected");
    qr.encodeBytes(data[0..79], &q) catch @panic("encode v5 preview");
    ck(!qrtool.showFits(@intCast(usize, q.size) + 8), "v5 preview too large");
    qr.encodeBytes(data[0..107], &q) catch @panic("encode v6 preview");
    ck(!qrtool.showFits(@intCast(usize, q.size) + 8), "v6 preview too large");
    ck(std.str.eql(qrtool.PREVIEW_TOO_LARGE_MSG, "QR too large for preview; use --bmp\n"), "preview fallback message");

    qr.encodeBytes("HELLO", &q) catch @panic("encode HELLO");
    ck(q.version == 1 and q.size == 21 and q.mask == 0, "HELLO golden version/mask");

    var cells: [qr.QR_MAX_CELLS]u8 = undefined;
    qr.renderCells(&q, cells[0..], qr.MAX_MODULES);
    var y: usize = 0;
    while (y < 29) : (y += 1) {
        var x: usize = 0;
        while (x < 29) : (x += 1) {
            const dark = cells[y * qr.MAX_MODULES + x] != 0;
            var want = false;
            if (y >= 4 and y < 25 and x >= 4 and x < 25) {
                want = hello_rows[y - 4][x - 4] == '1';
            }
            ck(dark == want, "HELLO renderCells matrix/quiet zone");
        }
    }

    var mono: [116 * 116]u8 = undefined;
    qr.renderMono(&q, 4, mono[0..], 116);
    ck(mono[0] == 0, "renderMono quiet zone");
    const first = 16 * 116 + 16;
    const want_first: u8 = if (hello_rows[0][0] == '1') 255 else 0;
    ck(mono[first] == want_first, "renderMono first module");

    ck(qrtool.renderShowSurface(&surf, &q), "show surface render HELLO");
    const xoff: usize = (80 - 29 * 2) / 2;
    const yoff: usize = (40 - 29) / 2;
    var sy: usize = 0;
    while (sy < 40) : (sy += 1) {
        var sx: usize = 0;
        while (sx < 80) : (sx += 1) {
            const sc = surf.back[sy * 80 + sx];
            ck(sc.fg == 0 and sc.bg == 15, "show surface colors");
            var want: u8 = ' ';
            if (sy >= yoff and sy < yoff + 29 and sx >= xoff and sx < xoff + 58) {
                const cx: usize = (sx - xoff) / 2;
                const cy: usize = sy - yoff;
                if (cells[cy * qr.MAX_MODULES + cx] != 0) want = '#';
            }
            ck(sc.ch == want, "show surface cell matrix");
        }
    }

    std.io.write("qr core ok versions 1/2/3/4/5/6 boundaries 17/18 32/33 53/54 78/79 106/107 134/135\n");
    std.io.write("hello matrix 21x21 mask 0 ok cells 29 mono 116\n");
    std.io.write("show surface 80x40 hello preview ok\n");
}

fn checkBmp(path: []const u8) void {
    var bytes = f.readAll(&g_arena, path) catch @panic("read bmp");
    ck(bytes.len >= 62, "bmp length");
    ck(bytes[0] == 'B' and bytes[1] == 'M', "bmp bfType");
    ck(le32(bytes[0..], 2) == @intCast(u32, bytes.len), "bmp bfSize");
    ck(le32(bytes[0..], 10) == 62, "bmp bfOffBits");
    ck(le32(bytes[0..], 14) == 40, "bmp biSize");
    const w = le32(bytes[0..], 18);
    const h = le32(bytes[0..], 22);
    ck(w == h, "bmp square");
    ck(w >= 116 and w <= 196, "bmp width range");
    ck(le16(bytes[0..], 26) == 1, "bmp biPlanes");
    ck(le16(bytes[0..], 28) == 1, "bmp biBitCount");
    ck(le32(bytes[0..], 30) == 0, "bmp biCompression");
    const stride: u32 = ((w + 31) / 32) * 4;
    ck(le32(bytes[0..], 34) == stride * h, "bmp biSizeImage");
    ck(bytes.len == @intCast(usize, 62 + stride * h), "bmp file size");

    const pal = [_]u8{ 0, 0, 0, 0, 255, 255, 255, 0 };
    var pi: usize = 0;
    while (pi < 8) : (pi += 1) ck(bytes[54 + pi] == pal[pi], "bmp palette");

    const cdim: u32 = w / 4;
    ck((cdim == 29 or cdim == 33 or cdim == 37 or cdim == 41 or
        cdim == 45 or cdim == 49) and w % 4 == 0, "bmp cell dimension");
    var cy: u32 = 0;
    while (cy < cdim) : (cy += 1) {
        var cx: u32 = 0;
        while (cx < cdim) : (cx += 1) {
            const px0 = cx * 4;
            const py0 = cy * 4;
            const cor = pixelBit(bytes[0..], 62, stride, h, px0 + 1, py0 + 1);
            var dy: u32 = 0;
            while (dy < 4) : (dy += 1) {
                var dx: u32 = 0;
                while (dx < 4) : (dx += 1) {
                    ck(pixelBit(bytes[0..], 62, stride, h, px0 + dx, py0 + dy) == cor,
                        "bmp 4x4 module uniform");
                }
            }
            const inner = cy >= 4 and cy < cdim - 4 and cx >= 4 and cx < cdim - 4;
            if (!inner) {
                ck(cor == 1, "bmp quiet zone white");
            } else if (cdim == 29) {
                const dark = hello_rows[@intCast(usize, cy - 4)][@intCast(usize, cx - 4)] == '1';
                ck((cor == 0) == dark, "bmp HELLO matrix dark/light");
            }
        }
    }

    std.io.write("bmp ok width=");
    std.fmt.printU32(w);
    std.io.write(" height=");
    std.fmt.printU32(h);
    std.io.write(" bpp=1 stride=");
    std.fmt.printU32(stride);
    if (cdim == 29) {
        std.io.write(" matrix hello ok\n");
    } else {
        std.io.write(" matrix generic ok\n");
    }
}

fn argAt(argv: [*][*]u8, i: usize) []const u8 {
    const p: [*]const u8 = @ptrCast([*]const u8, argv[i]);
    var n: usize = 0;
    while (p[n] != 0) : (n += 1) {}
    return p[0..n];
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    if (argc >= 2) {
        checkBmp(argAt(argv, 1));
        return;
    }
    coreChecks();
}
