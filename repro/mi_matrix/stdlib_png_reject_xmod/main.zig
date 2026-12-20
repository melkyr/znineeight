// stdlib_png_reject_xmod — STDLIB std_png (M3 spec §7.3) reject GREEN fixture.
//
// Pins the decoder's clean failure taxonomy:
//   - bad signature                        -> BadSignature
//   - corrupted IHDR CRC                   -> BadCrc
//   - palette index past PLTE (bounds)     -> BadChunk
//   - missing PLTE for color type 3        -> BadChunk
//   - Adam7 interlace (method 1)           -> Unsupported
//   - truncated chunk (cut inside IEND)    -> BadChunk
//
// GREEN (contract): deterministic byte-exact stdout with RUNRC=0, ending in
// `png reject ok`.
const std = @import("std");
const crypto = @import("std_crypto.zig");
const png = @import("std_png.zig");
const image = @import("std_image.zig");

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn errorName(e: png.PngError) []const u8 {
    if (e == error.BadSignature) {
        var v: []const u8 = "BadSignature";
        return v;
    }
    if (e == error.BadChunk) {
        var v: []const u8 = "BadChunk";
        return v;
    }
    if (e == error.BadCrc) {
        var v: []const u8 = "BadCrc";
        return v;
    }
    if (e == error.Unsupported) {
        var v: []const u8 = "Unsupported";
        return v;
    }
    if (e == error.TooLarge) {
        var v: []const u8 = "TooLarge";
        return v;
    }
    var v: []const u8 = "OutOfMemory";
    return v;
}

var g_scratch: [1048576]u8 = undefined;

fn expectError(label: []const u8, src: []const u8, ar: *std.arena.Arena,
    want: png.PngError) void {
    var scratch = std.arena.init(g_scratch[0..]);
    const im = png.decode(src, ar, &scratch, image.max_pixels) catch |e| {
        ck(e == want, label);
        std.io.write(label);
        std.io.write(" ");
        std.io.write(errorName(e));
        std.io.write("\n");
        return;
    };
    _ = im;
    ck(false, label);
}

fn copyBytes(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[i] = src[i];
}

// --- in-fixture PNG writer (stored DEFLATE, real chunk CRCs) -----------------

fn putU16BE(b: []u8, off: usize, v: u16) void {
    b[off] = @intCast(u8, (v >> 8) & 255);
    b[off + 1] = @intCast(u8, v & 255);
}

fn putU32BE(b: []u8, off: usize, v: u32) void {
    b[off] = @intCast(u8, (v >> 24) & 255);
    b[off + 1] = @intCast(u8, (v >> 16) & 255);
    b[off + 2] = @intCast(u8, (v >> 8) & 255);
    b[off + 3] = @intCast(u8, v & 255);
}

fn adler32Local(data: []const u8) u32 {
    var s1: u32 = 1;
    var s2: u32 = 0;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        s1 = (s1 + @intCast(u32, data[i])) % 65521;
        s2 = (s2 + s1) % 65521;
    }
    return (s2 << 16) | s1;
}

fn deflateStored(src: []const u8, dst: []u8, start: usize) usize {
    var p = start;
    dst[p] = 0x78;
    p += 1;
    dst[p] = 0x01;
    p += 1;
    var i: usize = 0;
    while (true) {
        var n: usize = src.len - i;
        if (n > 65535) n = 65535;
        const final = (i + n == src.len);
        dst[p] = if (final) 1 else 0;
        p += 1;
        dst[p] = @intCast(u8, n & 255);
        p += 1;
        dst[p] = @intCast(u8, (n >> 8) & 255);
        p += 1;
        const nl: usize = 65535 - n;
        dst[p] = @intCast(u8, nl & 255);
        p += 1;
        dst[p] = @intCast(u8, (nl >> 8) & 255);
        p += 1;
        var j: usize = 0;
        while (j < n) : (j += 1) {
            dst[p] = src[i + j];
            p += 1;
        }
        i += n;
        if (final) break;
    }
    const a = adler32Local(src);
    dst[p] = @intCast(u8, (a >> 24) & 255);
    p += 1;
    dst[p] = @intCast(u8, (a >> 16) & 255);
    p += 1;
    dst[p] = @intCast(u8, (a >> 8) & 255);
    p += 1;
    dst[p] = @intCast(u8, a & 255);
    p += 1;
    return p - start;
}

fn writeChunk(out: []u8, off: usize, ty: []const u8, data: []const u8) usize {
    putU32BE(out, off, @intCast(u32, data.len));
    var p = off + 4;
    var i: usize = 0;
    while (i < 4) : (i += 1) {
        out[p] = ty[i];
        p += 1;
    }
    i = 0;
    while (i < data.len) : (i += 1) {
        out[p] = data[i];
        p += 1;
    }
    var st = crypto.crc32Init();
    st = crypto.crc32Update(st, ty[0..4]);
    st = crypto.crc32Update(st, data);
    const c = crypto.crc32Final(st);
    putU32BE(out, p, c);
    return p + 4;
}

fn buildPng(out: []u8, w: u32, h: u32, bd: u8, ct: u8, raw: []const u8,
    pal: []const u8, trns: []const u8, interlace: u8,
    comp: []u8) usize {
    out[0] = 137;
    out[1] = 80;
    out[2] = 78;
    out[3] = 71;
    out[4] = 13;
    out[5] = 10;
    out[6] = 26;
    out[7] = 10;

    var ihdr: [13]u8 = undefined;
    putU32BE(ihdr[0..], 0, w);
    putU32BE(ihdr[0..], 4, h);
    ihdr[8] = bd;
    ihdr[9] = ct;
    ihdr[10] = 0;
    ihdr[11] = 0;
    ihdr[12] = interlace;

    var p: usize = 8;
    p = writeChunk(out, p, "IHDR", ihdr[0..]);
    if (pal.len > 0) p = writeChunk(out, p, "PLTE", pal);
    if (trns.len > 0) p = writeChunk(out, p, "tRNS", trns);
    const clen = deflateStored(raw, comp, 0);
    p = writeChunk(out, p, "IDAT", comp[0..clen]);
    p = writeChunk(out, p, "IEND", out[0..0]);
    return p;
}

pub fn main() void {
    var backing: [4096]u8 = undefined;
    var ar = std.arena.init(backing[0..]);
    var pngbuf: [512]u8 = undefined;
    var mut: [512]u8 = undefined;
    var comp: [512]u8 = undefined;
    const no_pal: []const u8 = comp[0..0];
    const no_trns: []const u8 = comp[0..0];

    const raw_rgb = [_]u8{ 0, 1, 2, 3 };

    // --- bad signature ---
    var n = buildPng(pngbuf[0..], 1, 1, 8, 2, raw_rgb[0..], no_pal, no_trns, 0, comp[0..]);
    copyBytes(mut[0..n], pngbuf[0..n]);
    mut[0] = 0;
    expectError("bad signature", mut[0..n], &ar, error.BadSignature);
    std.arena.reset(&ar);

    // --- corrupted IHDR CRC (flip first CRC byte at offset 29) ---
    n = buildPng(pngbuf[0..], 1, 1, 8, 2, raw_rgb[0..], no_pal, no_trns, 0, comp[0..]);
    copyBytes(mut[0..n], pngbuf[0..n]);
    mut[29] = mut[29] ^ 0xFF;
    expectError("bad crc", mut[0..n], &ar, error.BadCrc);
    std.arena.reset(&ar);

    // --- palette index out of bounds (index 3, two entries) ---
    const pal_short = [_]u8{ 1, 2, 3, 4, 5, 6 };
    const raw_oob = [_]u8{ 0, 0xC0 };
    n = buildPng(pngbuf[0..], 1, 1, 2, 3, raw_oob[0..], pal_short[0..], no_trns, 0, comp[0..]);
    expectError("palette oob", pngbuf[0..n], &ar, error.BadChunk);
    std.arena.reset(&ar);

    // --- color type 3 without PLTE ---
    n = buildPng(pngbuf[0..], 1, 1, 1, 3, raw_oob[0..1], no_pal, no_trns, 0, comp[0..]);
    expectError("palette missing", pngbuf[0..n], &ar, error.BadChunk);
    std.arena.reset(&ar);

    // --- Adam7 interlace method 1 -> Unsupported ---
    n = buildPng(pngbuf[0..], 1, 1, 8, 2, raw_rgb[0..], no_pal, no_trns, 1, comp[0..]);
    expectError("adam7", pngbuf[0..n], &ar, error.Unsupported);
    std.arena.reset(&ar);

    // --- truncated: cut five bytes out of the IEND chunk ---
    n = buildPng(pngbuf[0..], 1, 1, 8, 2, raw_rgb[0..], no_pal, no_trns, 0, comp[0..]);
    expectError("truncated", pngbuf[0 .. n - 5], &ar, error.BadChunk);

    std.io.write("png reject ok\n");
}
