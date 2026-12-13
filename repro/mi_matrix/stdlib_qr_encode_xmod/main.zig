// stdlib_qr_encode_xmod — STDLIB std_qr (M1 spec §8.6) GREEN fixture.
//
// Contract: Model 2 byte mode, versions 1-6, ECC L; GF(256) 0x11D; masks and
// penalty rules 1-4; format BCH(15,5) with XOR 0x5412; 134-byte accept and
// 135-byte TooLong.  Golden matrices are independent qrencode 4.1.1 output
// (byte-mode, level L), verified with zbarimg 0.23.92; see
// sf/docs/tech_docs/14_p5_tool_suite.md for the exact oracle commands.  The
// v1-v3 goldens are unchanged; v4-v6 are pinned in stdlib_qr_large_xmod.
//
// GREEN (contract): deterministic byte-exact stdout (RUNRC=0):
// golden hello version 1 size 21 mask 0 fmt 77c4
// golden url version 1 size 21 mask 0 fmt 77c4
// golden probe version 2 size 25 mask 2 fmt 7daa
// golden fox version 3 size 29 mask 5 fmt 6318
// golden len53 version 3 size 29 mask 0 fmt 77c4
// accept134 ok
// reject135 TooLong
// render hello cells 29 mono 58
// penalty rule1 3
// penalty rule2 3
// penalty rule3 40
// penalty rule4 10
// qr ok
const std = @import("std");
const qr = @import("std_qr.zig");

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

const url_rows = [_][]const u8{
    "111111100100101111111",
    "100000100111001000001",
    "101110101101001011101",
    "101110100100101011101",
    "101110100010001011101",
    "100000100001001000001",
    "111111101010101111111",
    "000000001100000000000",
    "111011111111111000100",
    "001101010001100110001",
    "100101101001111110111",
    "110111010111000010010",
    "101011100101010101000",
    "000000001111111110011",
    "111111101001101010111",
    "100000101011000010001",
    "101110101010100101010",
    "101110100010110111010",
    "101110101001111010101",
    "100000101100000111010",
    "111111101101000001011",
};

const probe_rows = [_][]const u8{
    "1111111000101010001111111",
    "1000001010100111001000001",
    "1011101000001010101011101",
    "1011101011101101101011101",
    "1011101001000110001011101",
    "1000001011011001101000001",
    "1111111010101010101111111",
    "0000000001110001100000000",
    "1111101111010101110101010",
    "0001100100101110000101010",
    "0100101010100001011010111",
    "1011100100001011111000011",
    "1100101001101101101011101",
    "1010010011000010000101100",
    "1010001111011001101110111",
    "1001100001110000001111011",
    "1000111110010001111111110",
    "0000000010001100100011000",
    "1111111010000110101011011",
    "1000001001101101100010011",
    "1011101010101011111110111",
    "1011101010100001101011011",
    "1011101011011001010101001",
    "1000001011110010101010001",
    "1111111010010001011000111",
};

const fox_rows = [_][]const u8{
    "11111110011100000010001111111",
    "10000010000111001000101000001",
    "10111010011100010000101011101",
    "10111010101101001100001011101",
    "10111010101011101001101011101",
    "10000010011000000010001000001",
    "11111110101010101010101111111",
    "00000000010010101011000000000",
    "11000111011011000101000011000",
    "11111000001000110001000110100",
    "10000110110110010110001000010",
    "01100001101100000000011011010",
    "00010110111000011011101000001",
    "01001001111010010011011110001",
    "11110010010000111010000001000",
    "00101100101010111010110011101",
    "11100111011011111101100001111",
    "10111001000001010111101111001",
    "11110111101010010001000110101",
    "10100100101100100001101011000",
    "10001111100101111101111110100",
    "00000000101010111000100010010",
    "11111110110001110101101011000",
    "10000010110010100011100011011",
    "10111010011110011001111111010",
    "10111010010000110010100000001",
    "10111010011111010001011011110",
    "10000010110100011000001101101",
    "11111110101110011101010000100",
};

const len53_rows = [_][]const u8{
    "11111110010001000100001111111",
    "10000010010101010101001000001",
    "10111010101010101010101011101",
    "10111010011011101110101011101",
    "10111010010001000100001011101",
    "10000010010101010101001000001",
    "11111110101010101010101111111",
    "00000000110101010101000000000",
    "11101111100100010001011000100",
    "01010100101110111011100001100",
    "00011010101010101010100010111",
    "00000000110101010101010110010",
    "11000010001100010001011111100",
    "00100000110110111011100001100",
    "00101111111010101010100010111",
    "10010100101101010101010110010",
    "01111110110100010001011111100",
    "01101000100110111011100001100",
    "10011110111010101010100010111",
    "01110001100101010101010110010",
    "10010110111100010001111111100",
    "00000000100110111010100011100",
    "11111110100010101010101010111",
    "10000010110101010100100010000",
    "10111010110100010000111111111",
    "10111010010110111011000001101",
    "10111010110010101010011110101",
    "10000010110101010100011100010",
    "11111110101100010001101001111",
};

const rule1_rows = [_][]const u8{
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101111101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
};

const rule2_rows = [_][]const u8{
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101110101010101",
    "010101011101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
};

const rule3_rows = [_][]const u8{
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101011000010111010000",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
};

const rule4_rows = [_][]const u8{
    "111011101110111011101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "111011101110111011101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "111011101110111011101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "111011101110111011101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "111011101010101010101",
    "010101010101010101010",
    "101010101010101010101",
    "010101010101010101010",
    "101010101010101010101",
};

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn writeUnsigned(v: u64) void {
    if (v == 0) {
        std.io.writeByte('0');
        return;
    }
    var buf: [20]u8 = undefined;
    var n: usize = 0;
    var x = v;
    while (x > 0) {
        buf[n] = '0' + @intCast(u8, x % 10);
        n += 1;
        x = x / 10;
    }
    while (n > 0) {
        n -= 1;
        std.io.writeByte(buf[n]);
    }
}

fn writeHex16(v: u16) void {
    const digits: []const u8 = "0123456789abcdef";
    var shift: u32 = 16;
    while (shift > 0) {
        shift -= 4;
        const nib: u32 = (@intCast(u32, v) >> shift) & 0xf;
        std.io.writeByte(digits[@intCast(usize, nib)]);
    }
}

fn loadRows(rows: []const []const u8, out: *[qr.MAX_MODULES][qr.MAX_MODULES]u8) void {
    var y: usize = 0;
    while (y < qr.MAX_MODULES) : (y += 1) {
        var x: usize = 0;
        while (x < qr.MAX_MODULES) : (x += 1) out[y][x] = 0;
    }
    y = 0;
    while (y < rows.len) : (y += 1) {
        var x: usize = 0;
        while (x < rows[y].len) : (x += 1) {
            if (rows[y][x] == '1') {
                out[y][x] = 1;
            }
        }
    }
}

fn readFormat(q: *const qr.QrCode) u16 {
    const n: usize = @intCast(usize, q.size);
    var mods: [qr.MAX_MODULES][qr.MAX_MODULES]u8 = q.modules;
    var bits: u32 = 0;
    var i: usize = 0;
    while (i < 15) : (i += 1) {
        var row: usize = 0;
        var col: usize = 0;
        if (i < 6) {
            row = i;
            col = 8;
        } else if (i < 8) {
            row = i + 1;
            col = 8;
        } else {
            row = n - 15 + i;
            col = 8;
        }
        if (mods[row][col] != 0) {
            const one: u32 = 1;
            bits = bits | (one << @intCast(u32, i));
        }
    }
    return @intCast(u16, bits);
}

fn checkGolden(label: []const u8, data: []const u8, rows: []const []const u8,
    want_version: u8, want_size: u8, want_mask: u8, want_fmt: u16) void {
    var q: qr.QrCode = undefined;
    qr.encodeBytes(data, &q) catch @panic("encodeBytes");
    ck(q.version == want_version, "version");
    ck(q.size == want_size, "size");
    ck(q.mask == want_mask, "mask");

    const n: usize = @intCast(usize, q.size);
    var mods: [qr.MAX_MODULES][qr.MAX_MODULES]u8 = q.modules;
    var y: usize = 0;
    while (y < n) : (y += 1) {
        var x: usize = 0;
        while (x < n) : (x += 1) {
            const want: u8 = if (rows[y][x] == '1') 1 else 0;
            ck(mods[y][x] == want, "matrix");
        }
    }

    var min_idx: usize = 0;
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        ck(q.mask_scores[i] != 0, "mask score populated");
        if (q.mask_scores[i] < q.mask_scores[min_idx]) min_idx = i;
    }
    const chosen: usize = @intCast(usize, q.mask);
    ck(chosen == min_idx, "mask minimum");
    ck(q.mask_scores[chosen] == q.mask_scores[min_idx], "mask score");

    const fmt = readFormat(&q);
    ck(fmt == want_fmt, "format bits");

    std.io.write("golden ");
    std.io.write(label);
    std.io.write(" version ");
    writeUnsigned(@intCast(u64, q.version));
    std.io.write(" size ");
    writeUnsigned(@intCast(u64, q.size));
    std.io.write(" mask ");
    writeUnsigned(@intCast(u64, q.mask));
    std.io.write(" fmt ");
    writeHex16(fmt);
    std.io.writeByte('\n');
}

fn checkPenalty(label: []const u8, rows: []const []const u8, want: u32) void {
    var m: [qr.MAX_MODULES][qr.MAX_MODULES]u8 = undefined;
    loadRows(rows, &m);
    const got = qr.penaltyScore(&m, 21);
    ck(got == want, "penalty score");
    std.io.write("penalty ");
    std.io.write(label);
    std.io.writeByte(' ');
    writeUnsigned(@intCast(u64, got));
    std.io.writeByte('\n');
}

pub fn main() void {
    checkGolden("hello", "HELLO", hello_rows[0..], 1, 21, 0, 0x77c4);
    checkGolden("url", "http://example/", url_rows[0..], 1, 21, 0, 0x77c4);
    checkGolden("probe", "mask probe 1234567890", probe_rows[0..], 2, 25, 2, 0x7daa);
    checkGolden("fox", "the quick brown fox jumps over 13 lazy dogs", fox_rows[0..],
        3, 29, 5, 0x6318);
    checkGolden("len53",
        "XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX",
        len53_rows[0..], 3, 29, 0, 0x77c4);

    var q: qr.QrCode = undefined;
    qr.encodeBytes("HELLO", &q) catch @panic("encodeBytes");

    var cells: [qr.QR_MAX_CELLS]u8 = undefined;
    qr.renderCells(&q, cells[0..], qr.MAX_MODULES);
    ck(cells[0] == 0, "cell quiet top-left");
    ck(cells[4 * qr.MAX_MODULES + 4] == 1, "cell first module");
    ck(cells[28 * qr.MAX_MODULES + 28] == 0, "cell quiet bottom-right");

    var mono: [3364]u8 = undefined;
    qr.renderMono(&q, 2, mono[0..], 58);
    ck(mono[0] == 0, "mono quiet top-left");
    ck(mono[8 * 58 + 8] == 255, "mono first module");
    ck(mono[57 * 58 + 57] == 0, "mono quiet bottom-right");
    std.io.write("render hello cells 29 mono 58\n");

    var max_ok: [134]u8 = undefined;
    var i: usize = 0;
    while (i < 134) : (i += 1) max_ok[i] = 'X';
    qr.encodeBytes(max_ok[0..], &q) catch @panic("134 accept");
    ck(q.version == 6 and q.size == 41, "134 -> version 6");
    std.io.write("accept134 ok\n");

    var too_big: [135]u8 = undefined;
    i = 0;
    while (i < 135) : (i += 1) too_big[i] = 'X';
    var saw_too_long = false;
    qr.encodeBytes(too_big[0..], &q) catch |err| {
        saw_too_long = err == error.TooLong;
    };
    ck(saw_too_long, "135-byte TooLong");
    std.io.write("reject135 TooLong\n");

    checkPenalty("rule1", rule1_rows[0..], 3);
    checkPenalty("rule2", rule2_rows[0..], 3);
    checkPenalty("rule3", rule3_rows[0..], 40);
    checkPenalty("rule4", rule4_rows[0..], 10);

    // scale == 0 must return cleanly before the py/scale divide: no output
    // writes and no trap. Sentinel-fill the buffer so any write is caught.
    var zero_mono: [3364]u8 = undefined;
    i = 0;
    while (i < zero_mono.len) : (i += 1) zero_mono[i] = 0xAA;
    qr.renderMono(&q, 0, zero_mono[0..], 58);
    i = 0;
    while (i < zero_mono.len) : (i += 1) {
        ck(zero_mono[i] == 0xAA, "zero-scale wrote output");
    }
    std.io.write("render zero ok\n");

    std.io.write("qr ok\n");
}
