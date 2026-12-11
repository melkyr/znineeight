// stdlib_qr_large_xmod — STDLIB std_qr versions 4-6 GREEN fixture.
//
// Contract: byte mode, ECC L, Model 2, versions 4-6; sizes 33/37/41;
// capacities 78/106/134 with 135 -> TooLong; v6 is two Reed-Solomon blocks
// (68 data / 18 ECC) with codeword interleaving; alignment patterns at
// (size - 7, size - 7); v1-v3 output is unchanged (pinned separately in
// stdlib_qr_encode_xmod).
//
// The v4/v5/v6 matrices are independent qrencode-compatible oracle output:
// segno 1.6.6 with the byte-mode padding fix (see NOTES.md), forcing the
// fixture's selected mask 2.  The v6 final codeword sequence is the same
// oracle's interleaved message codewords; std_qr exposes it through
// QrWorkspace.data after encodeBytesWithWorkspace.
//
// GREEN (contract): deterministic byte-exact stdout (RUNRC=0), ending
// `qr large ok`.
const std = @import("std");
const qr = @import("std_qr.zig");

const IA55: []const u8 =
    "https://archive.org/details/z98-image-20261207-5f3759df";
const BSKY86: []const u8 =
    "https://bsky.app/profile/z98-user-with-a-fairly-long-handle.example/post/3kabcde7xyz12";
const CLIP112: []const u8 =
    "http://z98clip-long-host-name-that-fits-version-six.example.invalid:8080/clip?t=ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

const ia55_rows = [_][]const u8{
    "111111100010111100010001101111111",
    "100000101010011111101010001000001",
    "101110100000110100100111101011101",
    "101110101110101101101010001011101",
    "101110100100000110010011001011101",
    "100000101101100000100000101000001",
    "111111101010101010101010101111111",
    "000000000111001010111100000000000",
    "111110111101000011101001110101010",
    "101001011010111100010011001100111",
    "001001111010011111000100011001010",
    "101011001000110100010110101000100",
    "100110110110101101101001110111000",
    "100000010100000111110011001000011",
    "001100111101100000000100011110010",
    "010001010011001010000100111000100",
    "101011110111000001101000110010010",
    "100101011100111100010001011001011",
    "010111100010011100000110100001010",
    "101011010100110010010110001110100",
    "100111101100101101001010010110010",
    "100111000000000010110001001001011",
    "101000100011100101001100010101010",
    "101110011001001110101110011111100",
    "101011110001000101110010111110001",
    "000000001110111010010000100010101",
    "111111101010011111101111101011110",
    "100000100010110100001111100011111",
    "101110101100101011100010111111010",
    "101110101110000000011100100110111",
    "101110101001100111001101101000000",
    "100000101111001110011110011011100",
    "111111101011000111100011111100010",
};

const bsky86_rows = [_][]const u8{
    "1111111000101101000110010010101111111",
    "1000001010100111001010100101101000001",
    "1011101000001100001111010001101011101",
    "1011101011101011110100111101001011101",
    "1011101001000000011101010100101011101",
    "1000001011011001110010101011101000001",
    "1111111010101010101010101010101111111",
    "0000000001110011000011100010000000000",
    "1111101111010001110000011111110101010",
    "1110010001101110000110010010110101110",
    "0101011011100111011001100111101001101",
    "0010010101101100000011100011100001010",
    "1110011110101010110100111111111111101",
    "0111110110000000100110011100100100110",
    "0011111111111001100001000001110110111",
    "0001000000110011001001001011110111001",
    "0101111101010000111010110110011011101",
    "1001010010001110111111010010000000110",
    "0111111101100111010011001011011000111",
    "0000100000001101000011100001000000001",
    "0101001011101010111100111110111111111",
    "0010000011100000100110010100000101010",
    "0010011011111001111010101001100001111",
    "1000100110010010100001011001011000001",
    "1101101100010001110000100100111110111",
    "1101000010101110011111010100000101010",
    "1011011101100111111001100011010100111",
    "1010010011001101100001001010001000001",
    "1001001110101011010110111110111111100",
    "0000000011100000101110010000100011100",
    "1111111010111001001011100000101010111",
    "1000001001110011100011001010100010000",
    "1011101010110001010000101101111110111",
    "1011101011101110101111010100111011111",
    "1011101010000111111001101010100100011",
    "1000001010101100001111110011111011001",
    "1111111011001011010100001111011111111",
};

const clip112_rows = [_][]const u8{
    "11111110000000001001101100001011101111111",
    "10000010101000010010100010011100001000001",
    "10111010010110111000110000011011101011101",
    "10111010100110000011000000101001001011101",
    "10111010010110111000111000111010101011101",
    "10000010101110100111000000111100101000001",
    "11111110101010101010101010101010101111111",
    "00000000000100101001111010101000100000000",
    "11111011110101000101000101000110010101010",
    "11100100111101001111010100001011111111001",
    "01011011011101110100000000011100101010010",
    "00011001100111010111110010110001101001010",
    "00100111111100111001100100110001000101110",
    "01001101010011010110001001111110101010101",
    "11100111110001111010111010110000010010000",
    "11110101000010010000011010101000101010010",
    "01100110100011111100001111100100000101100",
    "10101000100100001001111100101111111010001",
    "11111110010000011010100011010010000110010",
    "01000001110010111001111100001010110000010",
    "10011111101110000011000000100001010101111",
    "11001000001001111100111000111110101110001",
    "11111110001110000011001000111010101110000",
    "11010001101100101011110100011011010000010",
    "00101111001111100111001011100100000100111",
    "01111101100101001111110100001111111010101",
    "11010010001011111100111001011010101000110",
    "00101001101001010110010000111000100000011",
    "11001110100100111001000100100001000000111",
    "11110000010011010110011001111110110111111",
    "10111111011001111100111010010100011011100",
    "10100001011010010011111100011001000101010",
    "10001010100011110100001011100100111110110",
    "00000000110100101011111110000100100011101",
    "11111110101000010010111010110111101011110",
    "10000010010010110001011000011010100010010",
    "10111010110010000010100000110000111110100",
    "10111010111000111001011000111010000100001",
    "10111010100111100000000000011110001111100",
    "10000010110100001001110000100000010101010",
    "11111110111111101100101001101101000100100",
};

// Independent v6 interleaved final codewords (data then ECC), 172 bytes.
const v6_codewords = [_]u8{
    71, 67, 6, 163, 135, 131, 71, 3, 71, 131, 3, 2, 162, 246, 242, 54,
    247, 198, 163, 151, 147, 3, 134, 247, 54, 67, 198, 212, 151, 20, 2, 36,
    214, 52, 198, 68, 246, 84, 230, 100, 114, 116, 214, 132, 134, 148, 247, 164,
    55, 180, 66, 196, 214, 212, 230, 228, 22, 245, 214, 5, 82, 21, 215, 37,
    70, 53, 134, 69, 23, 85, 66, 101, 214, 117, 102, 133, 151, 149, 71, 163,
    50, 35, 215, 51, 102, 67, 87, 83, 39, 99, 54, 112, 150, 236, 246, 17,
    226, 236, 215, 17, 54, 236, 151, 17, 130, 236, 230, 17, 87, 236, 134, 17,
    22, 236, 215, 17, 6, 236, 198, 17, 82, 236, 230, 17, 150, 236, 231, 17,
    102, 236, 22, 17, 198, 236, 150, 17, 191, 234, 180, 226, 105, 76, 10, 135,
    254, 250, 82, 97, 37, 41, 102, 225, 229, 59, 237, 45, 212, 230, 231, 142,
    99, 107, 99, 140, 79, 189, 135, 107, 214, 89, 83, 205,
};

var g_ws: qr.QrWorkspace = undefined;

const alignment_rows = [_][]const u8{
    "11111",
    "10001",
    "10101",
    "10001",
    "11111",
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

fn readFormat(q: *const qr.QrCode) u16 {
    const n: usize = @intCast(usize, q.size);
    const mods: [*]const u8 = @ptrCast([*]const u8, &q.modules);
    var bits: u32 = 0;
    var i: usize = 0;
    while (i < 15) : (i += 1) {
        var row: usize = 0;
        if (i < 6) {
            row = i;
        } else if (i < 8) {
            row = i + 1;
        } else {
            row = n - 15 + i;
        }
        if (mods[row * qr.MAX_MODULES + 8] != 0) {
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
    ck(rows.len == n, "golden rows");
    const mods: [*]const u8 = @ptrCast([*]const u8, &q.modules);
    var y: usize = 0;
    while (y < n) : (y += 1) {
        ck(rows[y].len == n, "golden row width");
        var x: usize = 0;
        while (x < n) : (x += 1) {
            const want: u8 = if (rows[y][x] == '1') 1 else 0;
            ck(mods[y * qr.MAX_MODULES + x] == want, "matrix");
        }
    }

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

fn checkCapacity(len: usize, want_version: u8) void {
    var data: [135]u8 = undefined;
    var i: usize = 0;
    while (i < len) : (i += 1) data[i] = 'A';
    var q: qr.QrCode = undefined;
    qr.encodeBytes(data[0..len], &q) catch @panic("encode capacity");
    ck(q.version == want_version, "capacity version");
    std.io.write("capacity ");
    writeUnsigned(len);
    std.io.write(" v");
    writeUnsigned(q.version);
    std.io.writeByte('\n');
}

fn checkAlignment(data: []const u8, center: usize) void {
    var q: qr.QrCode = undefined;
    qr.encodeBytes(data, &q) catch @panic("alignment encode");
    const n: usize = @intCast(usize, q.size);
    ck(center + 7 == n, "alignment center");
    const mods: [*]const u8 = @ptrCast([*]const u8, &q.modules);
    var dy: usize = 0;
    while (dy < 5) : (dy += 1) {
        var dx: usize = 0;
        while (dx < 5) : (dx += 1) {
            const y = center - 2 + dy;
            const x = center - 2 + dx;
            const want: u8 = if (alignment_rows[dy][dx] == '1') 1 else 0;
            ck(mods[y * qr.MAX_MODULES + x] == want, "alignment pattern");
        }
    }
    std.io.write("alignment ");
    std.io.write("v");
    writeUnsigned(q.version);
    std.io.writeByte(' ');
    writeUnsigned(center);
    std.io.writeByte('\n');
}

fn checkV6Interleave() void {
    var q: qr.QrCode = undefined;
    qr.encodeBytesWithWorkspace(CLIP112, &q, &g_ws) catch @panic("v6 encode");
    ck(q.version == 6 and q.size == 41, "v6 interleave version");
    var i: usize = 0;
    while (i < v6_codewords.len) : (i += 1) {
        ck(g_ws.data[i] == v6_codewords[i], "v6 interleaved codeword");
    }
    // The two 68-codeword data blocks are interleaved, not concatenated.
    ck(g_ws.data[0] != g_ws.data[68], "v6 blocks distinct");
    ck(g_ws.data[1] != g_ws.data[69], "v6 block columns distinct");
    std.io.write("v6 interleave ok 172\n");
}

pub fn main() void {
    ck(qr.MAX_URL == 134, "MAX_URL");
    ck(qr.MAX_MODULES == 41, "MAX_MODULES");
    ck(qr.QR_MAX_CELLS == 1681, "QR_MAX_CELLS");
    std.io.write("max 134 41 1681\n");

    checkGolden("ia55", IA55, ia55_rows[0..], 4, 33, 2, 0x7daa);
    checkGolden("bsky86", BSKY86, bsky86_rows[0..], 5, 37, 2, 0x7daa);
    checkGolden("clip112", CLIP112, clip112_rows[0..], 6, 41, 2, 0x7daa);

    checkCapacity(78, 4);
    checkCapacity(79, 5);
    checkCapacity(106, 5);
    checkCapacity(107, 6);
    checkCapacity(134, 6);

    var data135: [135]u8 = undefined;
    var i: usize = 0;
    while (i < 135) : (i += 1) data135[i] = 'A';
    var q: qr.QrCode = undefined;
    var too = false;
    qr.encodeBytes(data135[0..], &q) catch |e| {
        too = e == error.TooLong;
    };
    ck(too, "135 -> TooLong");
    std.io.write("reject 135 TooLong\n");

    checkAlignment(IA55, 26);
    checkAlignment(BSKY86, 30);
    checkAlignment(CLIP112, 34);

    checkV6Interleave();
    std.io.write("qr large ok\n");
}
