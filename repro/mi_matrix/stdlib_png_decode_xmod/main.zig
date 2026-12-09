// stdlib_png_decode_xmod — STDLIB std_png (M3 spec §7.3) decoder GREEN fixture.
//
// Contract: `decode(src, arena, max_pixels)` decodes color types 0/2/3/4/6 at
// bit depths 1/2/4/8 (gray) and 1/2/4/8 (palette) plus 8/16 for the other
// types (16-bit uses the high byte) into canonical top-down tightly packed
// RGBA8 (stride = w*4). All five PNG row filters (None/Sub/Up/Average/Paeth)
// are exercised with bpp=4. tRNS palette alpha and color-key transparency are
// supported. IDAT chunks are concatenated and may split the zlib stream at any
// byte. The 4,000,000-pixel cap is accepted and 4,000,001 is `TooLarge`;
// `rowbytes > 16384` is also `TooLarge` (row streaming cap).
//
// Every PNG below is generated in-fixture (signature, IHDR/PLTE/tRNS/IDAT/IEND,
// CRC-32, and a stored-block zlib stream). Small images are fully dumped as
// `name WxH rrggbbaa...`; the cap boundary is condensed.
//
// GREEN (contract): deterministic byte-exact stdout with RUNRC=0, ending in
// `png decode ok`.
const std = @import("std");
const crypto = @import("std_crypto.zig");
const png = @import("std_png.zig");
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

fn dump(label: []const u8, im: image.Image) void {
    std.io.write(label);
    std.io.write(" ");
    std.io.printInt(im.w);
    std.io.write("x");
    std.io.printInt(im.h);
    std.io.write(" ");
    var i: usize = 0;
    while (i < im.pixels.len) : (i += 1) writeHex2(im.pixels[i]);
    std.io.write("\n");
}

fn dumpCap(label: []const u8, im: image.Image) void {
    std.io.write(label);
    std.io.write(" w ");
    writeUnsigned(@intCast(u64, im.w));
    std.io.write(" h ");
    writeUnsigned(@intCast(u64, im.h));
    std.io.write(" stride ");
    writeUnsigned(@intCast(u64, im.stride));
    std.io.write(" p0 ");
    writeHex2(im.pixels[0]);
    writeHex2(im.pixels[1]);
    writeHex2(im.pixels[2]);
    writeHex2(im.pixels[3]);
    const last: usize = @intCast(usize,
        (@intCast(i64, im.h) - 1) * @intCast(i64, im.stride)
            + (@intCast(i64, im.w) - 1) * 4);
    std.io.write(" pend ");
    writeHex2(im.pixels[last]);
    writeHex2(im.pixels[last + 1]);
    writeHex2(im.pixels[last + 2]);
    writeHex2(im.pixels[last + 3]);
    std.io.write("\n");
}

fn decodeDump(label: []const u8, src: []const u8, ar: *std.arena.Arena) void {
    var scratch = std.arena.init(g_scratch[0..]);
    const im = png.decode(src, ar, &scratch, image.max_pixels) catch @panic(label);
    dump(label, im);
}

fn decodeCap(label: []const u8, src: []const u8, ar: *std.arena.Arena) void {
    var scratch = std.arena.init(g_scratch[0..]);
    const im = png.decode(src, ar, &scratch, image.max_pixels) catch @panic(label);
    dumpCap(label, im);
}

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

fn expectErrorCap(label: []const u8, src: []const u8, ar: *std.arena.Arena,
    cap: i32, want: png.PngError) void {
    var scratch = std.arena.init(g_scratch[0..]);
    const im = png.decode(src, ar, &scratch, cap) catch |e| {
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

// split == 0 writes one IDAT; otherwise the zlib stream is cut every `split`
// bytes into concatenated IDAT chunks (chunk-boundary splits).
fn buildPng(out: []u8, w: u32, h: u32, bd: u8, ct: u8, raw: []const u8,
    pal: []const u8, trns: []const u8, interlace: u8,
    comp: []u8, split: usize) usize {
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
    if (split == 0) {
        p = writeChunk(out, p, "IDAT", comp[0..clen]);
    } else {
        var o: usize = 0;
        while (o < clen) {
            var n: usize = clen - o;
            if (n > split) n = split;
            p = writeChunk(out, p, "IDAT", comp[o .. o + n]);
            o += n;
        }
    }
    p = writeChunk(out, p, "IEND", out[0..0]);
    return p;
}

var g_cap_raw: [500250]u8 = undefined;
var g_cap_comp: [500320]u8 = undefined;
var g_cap_png: [500400]u8 = undefined;
var g_cap_arena: [16000000]u8 = undefined;
var g_scratch: [1048576]u8 = undefined;

pub fn main() void {
    var backing: [131072]u8 = undefined;
    var ar = std.arena.init(backing[0..]);
    var pngbuf: [4096]u8 = undefined;
    var comp: [4096]u8 = undefined;

    const no_pal: []const u8 = comp[0..0];
    const no_trns: []const u8 = comp[0..0];

    // --- 1-bit gray 4x2: samples scale 0/255, alpha 255 ---
    const raw_g1 = [_]u8{ 0, 0xA0, 0, 0x60 };
    var n = buildPng(pngbuf[0..], 4, 2, 1, 0, raw_g1[0..], no_pal, no_trns, 0, comp[0..], 0);
    decodeDump("gray1", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- 2-bit gray 4x1: samples 0,1,2,3 scale by 85 ---
    const raw_g2 = [_]u8{ 0, 0x1B };
    n = buildPng(pngbuf[0..], 4, 1, 2, 0, raw_g2[0..], no_pal, no_trns, 0, comp[0..], 0);
    decodeDump("gray2", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- 4-bit gray 3x1: samples 0,7,15 scale by 17 ---
    const raw_g4 = [_]u8{ 0, 0x07, 0xF0 };
    n = buildPng(pngbuf[0..], 3, 1, 4, 0, raw_g4[0..], no_pal, no_trns, 0, comp[0..], 0);
    decodeDump("gray4", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- 8-bit gray 3x1 ---
    const raw_g8 = [_]u8{ 0, 10, 20, 30 };
    n = buildPng(pngbuf[0..], 3, 1, 8, 0, raw_g8[0..], no_pal, no_trns, 0, comp[0..], 0);
    decodeDump("gray8", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- 2-bit palette 4x1: indices 0,1,2,3 ---
    const pal2 = [_]u8{
        1, 2, 3, 10, 20, 30, 40, 50, 60, 70, 80, 90,
    };
    const raw_pal2 = [_]u8{ 0, 0x1B };
    n = buildPng(pngbuf[0..], 4, 1, 2, 3, raw_pal2[0..], pal2[0..], no_trns, 0, comp[0..], 0);
    decodeDump("pal2", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- 1-bit palette 4x1 with tRNS alpha {0,128} ---
    const pal1 = [_]u8{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66 };
    const trns_pal = [_]u8{ 0, 128 };
    const raw_pal1 = [_]u8{ 0, 0x50 };
    n = buildPng(pngbuf[0..], 4, 1, 1, 3, raw_pal1[0..], pal1[0..], trns_pal[0..], 0, comp[0..], 0);
    decodeDump("pal1 trns", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- 4-bit palette 4x1: indices 0,5,10,15 from a 16-entry PLTE ---
    var pal16: [48]u8 = undefined;
    var pi: usize = 0;
    while (pi < 16) : (pi += 1) {
        pal16[pi * 3] = @intCast(u8, pi * 16);
        pal16[pi * 3 + 1] = @intCast(u8, pi * 8);
        pal16[pi * 3 + 2] = @intCast(u8, pi * 4);
    }
    const raw_pal4 = [_]u8{ 0, 0x05, 0xAF };
    n = buildPng(pngbuf[0..], 4, 1, 4, 3, raw_pal4[0..], pal16[0..], no_trns, 0, comp[0..], 0);
    decodeDump("pal4", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- 8-bit palette 3x1: indices 0,1,5 from a 6-entry PLTE ---
    const pal8 = [_]u8{
        1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18,
    };
    const raw_pal8 = [_]u8{ 0, 0, 1, 5 };
    n = buildPng(pngbuf[0..], 3, 1, 8, 3, raw_pal8[0..], pal8[0..], no_trns, 0, comp[0..], 0);
    decodeDump("pal8", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- RGB 8-bit 2x1 ---
    const raw_rgb = [_]u8{ 0, 1, 2, 3, 4, 5, 6 };
    n = buildPng(pngbuf[0..], 2, 1, 8, 2, raw_rgb[0..], no_pal, no_trns, 0, comp[0..], 0);
    decodeDump("rgb8", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- gray+alpha 8-bit 2x1 ---
    const raw_ga = [_]u8{ 0, 10, 20, 30, 40 };
    n = buildPng(pngbuf[0..], 2, 1, 8, 4, raw_ga[0..], no_pal, no_trns, 0, comp[0..], 0);
    decodeDump("gray+alpha8", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- RGBA 8-bit 2x1 ---
    const raw_rgba = [_]u8{ 0, 1, 2, 3, 4, 5, 6, 7, 8 };
    n = buildPng(pngbuf[0..], 2, 1, 8, 6, raw_rgba[0..], no_pal, no_trns, 0, comp[0..], 0);
    decodeDump("rgba8", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- 16-bit RGB 1x1: high byte only ---
    const raw_rgb16 = [_]u8{ 0, 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC };
    n = buildPng(pngbuf[0..], 1, 1, 16, 2, raw_rgb16[0..], no_pal, no_trns, 0, comp[0..], 0);
    decodeDump("rgb16", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- 16-bit gray 2x1 with tRNS key 0x1234 ---
    const raw_g16 = [_]u8{ 0, 0x12, 0x34, 0xAB, 0xCD };
    const trns_g16 = [_]u8{ 0x12, 0x34 };
    n = buildPng(pngbuf[0..], 2, 1, 16, 0, raw_g16[0..], no_pal, trns_g16[0..], 0, comp[0..], 0);
    decodeDump("gray16 key", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- 16-bit RGBA 1x1: high bytes ---
    const raw_rgba16 = [_]u8{ 0, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88 };
    n = buildPng(pngbuf[0..], 1, 1, 16, 6, raw_rgba16[0..], no_pal, no_trns, 0, comp[0..], 0);
    decodeDump("rgba16", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- 16-bit gray+alpha 1x1: high bytes ---
    const raw_ga16 = [_]u8{ 0, 0x22, 0x44, 0x66, 0x88 };
    n = buildPng(pngbuf[0..], 1, 1, 16, 4, raw_ga16[0..], no_pal, no_trns, 0, comp[0..], 0);
    decodeDump("gray+alpha16", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- RGB 8-bit tRNS color key (1,2,3) over 3x1 ---
    const raw_key8 = [_]u8{ 0, 1, 2, 3, 4, 5, 6, 1, 2, 3 };
    const trns_key8 = [_]u8{ 0, 1, 0, 2, 0, 3 };
    n = buildPng(pngbuf[0..], 3, 1, 8, 2, raw_key8[0..], no_pal, trns_key8[0..], 0, comp[0..], 0);
    decodeDump("rgb key", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- RGB 16-bit tRNS color key over 2x1 ---
    const raw_key16 = [_]u8{
        0, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06,
        0x11, 0x12, 0x13, 0x14, 0x15, 0x16,
    };
    const trns_key16 = [_]u8{ 0x01, 0x02, 0x03, 0x04, 0x05, 0x06 };
    n = buildPng(pngbuf[0..], 2, 1, 16, 2, raw_key16[0..], no_pal, trns_key16[0..], 0, comp[0..], 0);
    decodeDump("rgb16 key", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- all five filters, RGBA8 2x5 (bpp = 4) ---
    const raw_filters = [_]u8{
        0, 0x0A, 0x14, 0x1E, 0x28, 0x32, 0x3C, 0x46, 0x50,
        1, 0x05, 0x06, 0x07, 0x08, 0x04, 0x04, 0x04, 0x04,
        2, 0x5F, 0x68, 0x71, 0x7A, 0x83, 0x8C, 0x95, 0x9E,
        3, 0x00, 0xFC, 0xF8, 0xF4, 0xD7, 0xD3, 0xCE, 0xCA,
        4, 0xCF, 0xCF, 0xCF, 0xCF, 0x04, 0x04, 0x04, 0x04,
    };
    n = buildPng(pngbuf[0..], 2, 5, 8, 6, raw_filters[0..], no_pal, no_trns, 0, comp[0..], 0);
    decodeDump("filters", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- concatenated IDATs: RGB 2x1 stream split every 3 bytes ---
    n = buildPng(pngbuf[0..], 2, 1, 8, 2, raw_rgb[0..], no_pal, no_trns, 0, comp[0..], 3);
    decodeDump("concat idat", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- chunk-boundary split: RGBA 2x1 stream cut every byte ---
    n = buildPng(pngbuf[0..], 2, 1, 8, 6, raw_rgba[0..], no_pal, no_trns, 0, comp[0..], 1);
    decodeDump("chunk split", pngbuf[0..n], &ar);
    std.arena.reset(&ar);

    // --- passed cap 3: 4x1 1-bit gray (4 pixels) is TooLarge below 4M ---
    const raw_low = [_]u8{ 0, 0x00 };
    n = buildPng(pngbuf[0..], 4, 1, 1, 0, raw_low[0..],
        no_pal, no_trns, 0, comp[0..], 0);
    expectErrorCap("low cap 3", pngbuf[0..n], &ar, 3, error.TooLarge);

    // --- cap: 4,000,000 = 16000x250 1-bit gray accepted (rowbytes 2000) ---
    var z: usize = 0;
    while (z < g_cap_raw.len) : (z += 1) g_cap_raw[z] = 0;
    n = buildPng(g_cap_png[0..], 16000, 250, 1, 0, g_cap_raw[0..],
        no_pal, no_trns, 0, g_cap_comp[0..], 0);
    var cap_ar = std.arena.init(g_cap_arena[0..]);
    decodeCap("cap 4000000", g_cap_png[0..n], &cap_ar);

    // --- cap: 1x4,000,001 -> TooLarge (rowbytes 1, pixel cap exceeded) ---
    const raw_tiny = [_]u8{0};
    n = buildPng(pngbuf[0..], 1, 4000001, 1, 0, raw_tiny[0..],
        no_pal, no_trns, 0, comp[0..], 0);
    expectError("cap 4000001", pngbuf[0..n], &cap_ar, error.TooLarge);

    // --- row streaming cap: 4097x1 RGBA8 has rowbytes 16388 > 16384 ---
    n = buildPng(pngbuf[0..], 4097, 1, 8, 6, raw_tiny[0..],
        no_pal, no_trns, 0, comp[0..], 0);
    expectError("too wide", pngbuf[0..n], &cap_ar, error.TooLarge);

    std.io.write("png decode ok\n");
}
