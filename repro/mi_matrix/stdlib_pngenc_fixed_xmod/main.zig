// stdlib_pngenc_fixed_xmod — STDLIB std_pngenc fixed-Huffman GREEN fixture.
//
// Contract: `encodeCompressed(img, out, workspace)` writes a deterministic
// RGBA8 PNG (color type 6, bit depth 8) whose IDAT is one fixed-Huffman DEFLATE
// block with greedy LZ77 (32 KiB window, 3..258 match lengths) inside a zlib
// wrapper (header 0x78 0x01, Adler-32). Chunks are IHDR/IDAT/IEND with CRC-32
// from std_crypto.crc32. The caller supplies `out` and a workspace of at least
// 65,536 bytes; the encoder allocates nothing.
//
// The synthetic "screenshot" is 640x480 RGBA8 built from 160x60 solid-colour
// blocks, so every row has long runs and rows repeat: stored DEFLATE would be
// ~1.23 MB, the fixed-Huffman output must be far under 1 MB (the Bluesky blob
// cap this task exists for).
//
// Checks: framing, IHDR/IDAT/IEND CRC-32, zlib header, Adler-32 and raw byte
// equality via std_deflate.inflateZlib, byte-exact round-trip through
// std_png.decode, byte determinism, exact workspace=65536 success,
// workspace=65535 -> WorkspaceTooSmall, and the output-size boundary
// (exact-size buffer succeeds, one byte short -> OutputFull).
//
// GREEN (contract): deterministic byte-exact stdout with RUNRC=0, ending in
// `png fixed encode ok`.
const std = @import("std");
const crypto = @import("std_crypto.zig");
const deflate = @import("std_deflate.zig");
const png = @import("std_png.zig");
const pngenc = @import("std_pngenc.zig");
const image = @import("std_image.zig");

const W: i32 = 640;
const H: i32 = 480;
const ROWBYTES: usize = @intCast(usize, W) * 4;
const STRIDE: usize = ROWBYTES;
const RAW_LEN: usize = @intCast(usize, H) * (ROWBYTES + 1);
const BLOB_CAP: usize = 1000000;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn writeHex2(v: u8) void {
    const digits: []const u8 = "0123456789abcdef";
    var b: [2]u8 = undefined;
    b[0] = digits[@intCast(usize, v >> 4)];
    b[1] = digits[@intCast(usize, v & 15)];
    std.io.write(b[0..]);
}

fn writeHexBytes(bytes: []const u8) void {
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) writeHex2(bytes[i]);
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

var g_src: [1228800]u8 = undefined;
var g_out: [1200000]u8 = undefined;
var g_out2: [1200000]u8 = undefined;
var g_raw: [1300000]u8 = undefined;
var g_pixels: [1300000]u8 = undefined;
var g_scratch: [65536]u8 = undefined;
var g_workspace: [65536]u8 = undefined;

const pal = [6][4]u8{
    .{ 0x20, 0x30, 0x40, 0xff },
    .{ 0x80, 0x30, 0x20, 0xff },
    .{ 0x20, 0x90, 0x40, 0xff },
    .{ 0x20, 0x30, 0xc0, 0xff },
    .{ 0xc0, 0xc0, 0x20, 0xff },
    .{ 0x70, 0x70, 0x70, 0xff },
};

fn buildSource() void {
    var y: i32 = 0;
    while (y < H) : (y += 1) {
        var x: i32 = 0;
        while (x < W) : (x += 1) {
            const bx: usize = @intCast(usize, x / 160);
            const by: usize = @intCast(usize, y / 60);
            const k: usize = (bx + by) % 6;
            const off: usize = @intCast(usize, y) * STRIDE +
                @intCast(usize, x) * 4;
            g_src[off] = pal[k][0];
            g_src[off + 1] = pal[k][1];
            g_src[off + 2] = pal[k][2];
            g_src[off + 3] = pal[k][3];
        }
    }
}

fn srcRawByte(p: usize) u8 {
    const rowp: usize = p % (ROWBYTES + 1);
    if (rowp == 0) return 0;
    const row: usize = p / (ROWBYTES + 1);
    return g_src[row * STRIDE + (rowp - 1)];
}

fn expectWorkspaceTooSmall(img: image.Image) void {
    _ = pngenc.encodeCompressed(img, g_out[0..], g_workspace[0..65535]) catch |e| {
        ck(e == error.WorkspaceTooSmall, "ws short error");
        std.io.write("ws short WorkspaceTooSmall\n");
        return;
    };
    @panic("ws short success");
}

fn expectOutputFull(img: image.Image, out: []u8) void {
    _ = pngenc.encodeCompressed(img, out, g_workspace[0..]) catch |e| {
        ck(e == error.OutputFull, "bound short error");
        std.io.write("bound short OutputFull\n");
        return;
    };
    @panic("bound short success");
}

pub fn main() void {
    buildSource();
    const img = image.Image{
        .w = W,
        .h = H,
        .stride = STRIDE,
        .pixels = g_src[0..],
        .fmt = image.RGBA8,
    };

    std.io.write("fixed ");
    std.io.printInt(W);
    std.io.write("x");
    std.io.printInt(H);
    std.io.write(" raw ");
    writeUnsigned(@intCast(u64, RAW_LEN));
    const stored: usize = RAW_LEN + ((RAW_LEN + 65534) / 65535) * 5 + 63;
    std.io.write(" stored ");
    writeUnsigned(@intCast(u64, stored));
    std.io.write("\n");

    const n = pngenc.encodeCompressed(img, g_out[0..], g_workspace[0..]) catch @panic("encode");
    const n2 = pngenc.encodeCompressed(img, g_out2[0..], g_workspace[0..]) catch @panic("encode2");
    ck(n == n2, "det size");
    var i: usize = 0;
    while (i < n) : (i += 1) ck(g_out[i] == g_out2[i], "det bytes");
    std.io.write("comp ");
    writeUnsigned(@intCast(u64, n));
    std.io.write("\n");
    std.io.write("under1m ");
    ck(n < BLOB_CAP, "blob cap");
    std.io.write("yes\n");
    std.io.write("det same\n");

    // --- framing + chunk CRCs ---
    std.io.write("sig ");
    writeHexBytes(g_out[0..8]);
    std.io.write("\n");
    ck(g_out[8] == 0 and g_out[9] == 0 and g_out[10] == 0 and g_out[11] == 13, "ihdr len");
    ck(g_out[12] == 'I' and g_out[13] == 'H' and g_out[14] == 'D' and g_out[15] == 'R', "ihdr type");
    ck(crypto.crc32(g_out[12..29]) ==
        ((@intCast(u32, g_out[29]) << 24) | (@intCast(u32, g_out[30]) << 16) |
        (@intCast(u32, g_out[31]) << 8) | @intCast(u32, g_out[32])), "ihdr crc");
    ck(g_out[24] == 8 and g_out[25] == 6, "ihdr depth/color");
    std.io.write("ihdr ");
    std.io.printInt(W);
    std.io.write("x");
    std.io.printInt(H);
    std.io.write(" depth 8 color 6 crc ok\n");

    const idat_len: usize = (@intCast(usize, g_out[33]) << 24) |
        (@intCast(usize, g_out[34]) << 16) |
        (@intCast(usize, g_out[35]) << 8) | @intCast(usize, g_out[36]);
    ck(g_out[37] == 'I' and g_out[38] == 'D' and g_out[39] == 'A' and g_out[40] == 'T', "idat type");
    ck(crypto.crc32(g_out[37 .. 41 + idat_len]) ==
        ((@intCast(u32, g_out[41 + idat_len]) << 24) |
        (@intCast(u32, g_out[41 + idat_len + 1]) << 16) |
        (@intCast(u32, g_out[41 + idat_len + 2]) << 8) |
        @intCast(u32, g_out[41 + idat_len + 3])), "idat crc");
    std.io.write("idat ");
    writeUnsigned(@intCast(u64, idat_len));
    std.io.write(" crc ok\n");
    ck(n == 57 + idat_len, "total size");

    ck(g_out[41] == 0x78 and g_out[42] == 0x01, "zlib header");
    var used: usize = 0;
    const raw_n = deflate.inflateZlib(g_out[41 .. 41 + idat_len], g_raw[0..], &used) catch @panic("inflate");
    ck(@intCast(usize, raw_n) == RAW_LEN, "raw len");
    ck(used == idat_len, "zlib used");
    var p: usize = 0;
    while (p < RAW_LEN) : (p += 1) ck(g_raw[p] == srcRawByte(p), "raw bytes");
    std.io.write("zlib header 7801 adler ok\n");
    std.io.write("zlib raw ok\n");

    // --- IEND ---
    const iend: usize = 45 + idat_len;
    ck(g_out[iend] == 0 and g_out[iend + 1] == 0 and g_out[iend + 2] == 0 and g_out[iend + 3] == 0, "iend len");
    ck(g_out[iend + 4] == 'I' and g_out[iend + 5] == 'E' and g_out[iend + 6] == 'N' and g_out[iend + 7] == 'D', "iend type");
    ck(crypto.crc32(g_out[iend + 4 .. iend + 8]) ==
        ((@intCast(u32, g_out[iend + 8]) << 24) |
        (@intCast(u32, g_out[iend + 9]) << 16) |
        (@intCast(u32, g_out[iend + 10]) << 8) |
        @intCast(u32, g_out[iend + 11])), "iend crc");
    std.io.write("iend crc ok\n");

    // --- round-trip through the decoder ---
    var ar = std.arena.init(g_pixels[0..]);
    var scratch = std.arena.init(g_scratch[0..]);
    const dec = png.decode(g_out[0..n], &ar, &scratch, image.max_pixels) catch @panic("decode");
    ck(dec.w == W and dec.h == H and dec.stride == STRIDE, "dec dims");
    ck(dec.pixels.len == @intCast(usize, W) * @intCast(usize, H) * 4, "dec len");
    i = 0;
    while (i < dec.pixels.len) : (i += 1) ck(dec.pixels[i] == g_src[i], "rt bytes");
    std.io.write("rt ");
    std.io.printInt(dec.w);
    std.io.write("x");
    std.io.printInt(dec.h);
    std.io.write(" ok\n");

    // --- workspace boundary ---
    const ne = pngenc.encodeCompressed(img, g_out[0..n], g_workspace[0..65536]) catch @panic("ws exact");
    ck(ne == n, "ws exact n");
    std.io.write("ws exact ");
    writeUnsigned(@intCast(u64, ne));
    std.io.write("\n");
    expectWorkspaceTooSmall(img);

    // --- output-size boundary ---
    const nb = pngenc.encodeCompressed(img, g_out2[0..n], g_workspace[0..]) catch @panic("bound exact");
    ck(nb == n, "bound exact n");
    std.io.write("bound exact ");
    writeUnsigned(@intCast(u64, nb));
    std.io.write("\n");
    expectOutputFull(img, g_out2[0 .. n - 1]);

    std.io.write("png fixed encode ok\n");
}
