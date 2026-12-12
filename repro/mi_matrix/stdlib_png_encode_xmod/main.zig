// stdlib_png_encode_xmod — STDLIB std_pngenc (M3 spec §7.4) encoder GREEN fixture.
//
// Contract: `encode(img, out)` writes a deterministic RGBA8 PNG (color type 6)
// using stored DEFLATE blocks (no compressor): signature, IHDR, one IDAT
// carrying a zlib wrapper (header 0x78 0x01, stored blocks, Adler-32) and
// IEND. Chunk order is fixed; CRCs come from std_crypto.crc32. The caller owns
// the output buffer; the encoder never allocates.
//
// This fixture encodes 1x1 and 4x4 RGBA8 images, checks deterministic sizes and
// head/tail framing, round-trips the encoded bytes through std_png and compares
// the decoded pixels exactly, re-encodes to prove byte determinism, and checks
// the output-size boundary: an exact-size buffer succeeds while one byte short
// returns `OutputFull`.
//
// GREEN (contract): deterministic byte-exact stdout with RUNRC=0, ending in
// `png encode ok`.
const std = @import("std");
const png = @import("std_png.zig");
const pngenc = @import("std_pngenc.zig");
const image = @import("std_image.zig");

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

fn encodeOrDie(label: []const u8, img: image.Image, out: []u8) usize {
    const n = pngenc.encode(img, out) catch @panic(label);
    return n;
}

fn reportFraming(label: []const u8, img: image.Image, enc: []const u8) void {
    std.io.write("enc ");
    std.io.write(label);
    std.io.write(" size ");
    writeUnsigned(@intCast(u64, enc.len));
    std.io.write("\n");

    std.io.write("sig ");
    writeHexBytes(enc[0..8]);
    std.io.write("\n");

    std.io.write("ihdr ");
    std.io.printInt(img.w);
    std.io.write("x");
    std.io.printInt(img.h);
    std.io.write(" depth ");
    writeUnsigned(@intCast(u64, enc[24]));
    std.io.write(" color ");
    writeUnsigned(@intCast(u64, enc[25]));
    std.io.write("\n");

    std.io.write("iend ");
    writeHexBytes(enc[enc.len - 12 ..]);
    std.io.write("\n");
}

var g_scratch: [1048576]u8 = undefined;

fn checkRoundTrip(label: []const u8, img: image.Image, enc: []const u8,
    ar: *std.arena.Arena) void {
    var scratch = std.arena.init(g_scratch[0..]);
    const dec = png.decode(enc, ar, &scratch, image.max_pixels) catch @panic(label);
    ck(dec.w == img.w, label);
    ck(dec.h == img.h, label);
    ck(dec.stride == img.stride, label);
    ck(dec.pixels.len == img.pixels.len, label);
    var i: usize = 0;
    while (i < img.pixels.len) : (i += 1) {
        ck(dec.pixels[i] == img.pixels[i], label);
    }
    std.io.write("rt ");
    std.io.write(label);
    std.io.write(" ");
    std.io.printInt(dec.w);
    std.io.write("x");
    std.io.printInt(dec.h);
    std.io.write(" ");
    writeHexBytes(dec.pixels);
    std.io.write("\n");
}

fn expectOutputFull(label: []const u8, img: image.Image, out: []u8) void {
    _ = pngenc.encode(img, out) catch |e| {
        ck(e == error.OutputFull, label);
        std.io.write("bound short ");
        std.io.write(label);
        std.io.write(" OutputFull\n");
        return;
    };
    @panic(label);
}

pub fn main() void {
    var dec_backing: [4096]u8 = undefined;
    var ar = std.arena.init(dec_backing[0..]);

    // --- 1x1 RGBA8 ---
    var px1 = [_]u8{ 0x11, 0x22, 0x33, 0x44 };
    const img1 = image.Image{
        .w = 1,
        .h = 1,
        .stride = 4,
        .pixels = px1[0..],
        .fmt = image.RGBA8,
    };
    var big1: [512]u8 = undefined;
    var again1: [512]u8 = undefined;
    const n1 = encodeOrDie("enc1", img1, big1[0..]);
    reportFraming("1x1", img1, big1[0..n1]);
    checkRoundTrip("1x1", img1, big1[0..n1], &ar);
    std.arena.reset(&ar);

    const n1b = encodeOrDie("reenc1", img1, again1[0..]);
    ck(n1b == n1, "det size 1x1");
    var di: usize = 0;
    while (di < n1) : (di += 1) ck(big1[di] == again1[di], "det bytes 1x1");
    std.io.write("det 1x1 same\n");

    // Exact-size buffer succeeds; one byte short is OutputFull.
    const exact1 = encodeOrDie("exact1", img1, big1[0..n1]);
    ck(exact1 == n1, "exact1");
    std.io.write("bound exact 1x1 ");
    writeUnsigned(@intCast(u64, exact1));
    std.io.write("\n");
    var short1: [512]u8 = undefined;
    expectOutputFull("1x1", img1, short1[0 .. n1 - 1]);

    // --- 4x4 RGBA8 (deterministic pattern) ---
    var px4: [64]u8 = undefined;
    var pi: usize = 0;
    while (pi < 64) : (pi += 1) {
        px4[pi] = @intCast(u8, (pi * 7 + 3) & 255);
    }
    const img4 = image.Image{
        .w = 4,
        .h = 4,
        .stride = 16,
        .pixels = px4[0..],
        .fmt = image.RGBA8,
    };
    var big4: [512]u8 = undefined;
    var again4: [512]u8 = undefined;
    const n4 = encodeOrDie("enc4", img4, big4[0..]);
    reportFraming("4x4", img4, big4[0..n4]);
    checkRoundTrip("4x4", img4, big4[0..n4], &ar);
    std.arena.reset(&ar);

    const n4b = encodeOrDie("reenc4", img4, again4[0..]);
    ck(n4b == n4, "det size 4x4");
    di = 0;
    while (di < n4) : (di += 1) ck(big4[di] == again4[di], "det bytes 4x4");
    std.io.write("det 4x4 same\n");

    const exact4 = encodeOrDie("exact4", img4, big4[0..n4]);
    ck(exact4 == n4, "exact4");
    std.io.write("bound exact 4x4 ");
    writeUnsigned(@intCast(u64, exact4));
    std.io.write("\n");
    var short4: [512]u8 = undefined;
    expectOutputFull("4x4", img4, short4[0 .. n4 - 1]);

    std.io.write("png encode ok\n");
}
