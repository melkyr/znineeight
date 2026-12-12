const std = @import("std");
const crypto = @import("std_crypto.zig");
const png = @import("std_png.zig");
const image = @import("std_image.zig");

const MAX_PIXELS: i32 = 4000000;

var g_small_raw: [200000]u8 = undefined;
var g_small_comp: [200000]u8 = undefined;
var g_small_png: [200000]u8 = undefined;

var g_big_raw: [1600000]u8 = undefined;
var g_big_comp: [1600000]u8 = undefined;
var g_big_png: [1600000]u8 = undefined;

var g_arena_full: [2000000]u8 = undefined;
var g_arena_down: [2000000]u8 = undefined;
var g_arena_scaled: [2000000]u8 = undefined;
var g_arena_big: [22000000]u8 = undefined;
var g_arena_2m: [8000000]u8 = undefined;
var g_scratch: [1048576]u8 = undefined;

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

fn checksum(im: image.Image) u64 {
    var s: u64 = 0;
    var i: usize = 0;
    while (i < im.pixels.len) : (i += 1) {
        const w: u64 = @intCast(u64, (i & 255) + 1);
        s = s + @intCast(u64, im.pixels[i]) * w;
    }
    return s;
}

fn report(label: []const u8, im: image.Image) void {
    std.io.write(label);
    std.io.write(" ");
    std.io.printInt(im.w);
    std.io.write("x");
    std.io.printInt(im.h);
    std.io.write(" sum ");
    writeUnsigned(checksum(im));
    std.io.write("\n");
}

fn errName(e: png.PngError) []const u8 {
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

fn paethF(a: i32, b: i32, c: i32) i32 {
    const p: i32 = a + b - c;
    var pa: i32 = p - a;
    if (pa < 0) pa = -pa;
    var pb: i32 = p - b;
    if (pb < 0) pb = -pb;
    var pc: i32 = p - c;
    if (pc < 0) pc = -pc;
    if (pa <= pb and pa <= pc) return a;
    if (pb <= pc) return b;
    return c;
}

fn appendFiltered(out: []u8, pos: usize, f: u8, raw: []const u8,
    prev: []const u8, has_prev: bool, bpp: usize) usize {
    out[pos] = f;
    var p = pos + 1;
    var i: usize = 0;
    while (i < raw.len) : (i += 1) {
        var a: i32 = 0;
        var b: i32 = 0;
        var c: i32 = 0;
        if (i >= bpp) a = @intCast(i32, raw[i - bpp]);
        if (has_prev) b = @intCast(i32, prev[i]);
        if (has_prev and i >= bpp) c = @intCast(i32, prev[i - bpp]);
        const x: i32 = @intCast(i32, raw[i]);
        var v: i32 = x;
        if (f == 1) {
            v = x - a;
        } else if (f == 2) {
            v = x - b;
        } else if (f == 3) {
            v = x - (a + b) / 2;
        } else if (f == 4) {
            v = x - paethF(a, b, c);
        }
        out[p] = @intCast(u8, v & 255);
        p += 1;
    }
    return p;
}

fn buildRgbaPng(out: []u8, comp: []u8, raw: []u8, w: i32, h: i32) usize {
    const W: usize = @intCast(usize, w);
    const H: usize = @intCast(usize, h);
    var prev: [1024]u8 = undefined;
    var pix: [1024]u8 = undefined;
    var pos: usize = 0;
    var y: usize = 0;
    while (y < H) : (y += 1) {
        var x: usize = 0;
        while (x < W) : (x += 1) {
            const o = x * 4;
            pix[o] = @intCast(u8, (x * 37 + y * 11) % 256);
            pix[o + 1] = @intCast(u8, (x * 19 + y * 53 + 7) % 256);
            pix[o + 2] = @intCast(u8, (x * 71 + y * 7 + 13) % 256);
            pix[o + 3] = @intCast(u8, (x * 23 + y * 29 + 128) % 256);
        }
        const f: u8 = @intCast(u8, y % 5);
        pos = appendFiltered(raw, pos, f, pix[0 .. W * 4], prev[0..], y > 0, 4);
        var i: usize = 0;
        while (i < W * 4) : (i += 1) prev[i] = pix[i];
    }
    return buildPng(out, @intCast(u32, w), @intCast(u32, h), 8, 6,
        raw[0..pos], raw[0..0], raw[0..0], 0, comp, 0);
}

fn buildPalPng(out: []u8, comp: []u8, raw: []u8, w: i32, h: i32, bd: u8,
    plte: []const u8) usize {
    const W: usize = @intCast(usize, w);
    const H: usize = @intCast(usize, h);
    const bits: usize = @intCast(usize, bd);
    const rowbytes: usize = (W * bits + 7) / 8;
    var vals: [256]u8 = undefined;
    var packbuf: [256]u8 = undefined;
    const one: u32 = 1;
    const sh: u32 = @intCast(u32, bd);
    const mask: u32 = (one << sh) - 1;
    var pos: usize = 0;
    var y: usize = 0;
    while (y < H) : (y += 1) {
        var x: usize = 0;
        while (x < W) : (x += 1) {
            var v: u32 = @intCast(u32, (x * 3 + y * 5) % 256);
            v = v & mask;
            vals[x] = @intCast(u8, v);
        }
        var i: usize = 0;
        while (i < rowbytes) : (i += 1) packbuf[i] = 0;
        x = 0;
        while (x < W) : (x += 1) {
            const bit = x * bits;
            const shf: u32 = @intCast(u32, 8 - @intCast(i32, bits) - @intCast(i32, bit & 7));
            packbuf[bit / 8] = packbuf[bit / 8] | @intCast(u8, @intCast(u32, vals[x]) << shf);
        }
        raw[pos] = 0;
        pos += 1;
        i = 0;
        while (i < rowbytes) : (i += 1) {
            raw[pos] = packbuf[i];
            pos += 1;
        }
    }
    return buildPng(out, @intCast(u32, w), @intCast(u32, h), bd, 3,
        raw[0..pos], plte, raw[0..0], 0, comp, 0);
}

fn fillPlte(plte: []u8, entries: usize) void {
    var i: usize = 0;
    while (i < entries) : (i += 1) {
        plte[i * 3] = @intCast(u8, (i * 37 + 11) % 256);
        plte[i * 3 + 1] = @intCast(u8, (i * 53 + 29) % 256);
        plte[i * 3 + 2] = @intCast(u8, (i * 17 + 71) % 256);
    }
}

fn buildRgba16Png(out: []u8, comp: []u8, raw: []u8, w: i32, h: i32) usize {
    const W: usize = @intCast(usize, w);
    const H: usize = @intCast(usize, h);
    const bpp: usize = 8;
    var prev: [1024]u8 = undefined;
    var pix: [1024]u8 = undefined;
    var pos: usize = 0;
    var y: usize = 0;
    while (y < H) : (y += 1) {
        var x: usize = 0;
        while (x < W) : (x += 1) {
            const o = x * 8;
            pix[o] = @intCast(u8, (x * 17 + y * 7 + 5) % 256);
            pix[o + 1] = @intCast(u8, (x * 3 + y * 11) % 256);
            pix[o + 2] = @intCast(u8, (x * 29 + y * 13 + 9) % 256);
            pix[o + 3] = @intCast(u8, (x * 5 + y * 19) % 256);
            pix[o + 4] = @intCast(u8, (x * 41 + y * 23 + 3) % 256);
            pix[o + 5] = @intCast(u8, (x * 7 + y * 31) % 256);
            pix[o + 6] = @intCast(u8, (x * 11 + y * 43 + 17) % 256);
            pix[o + 7] = @intCast(u8, (x * 13 + y * 47) % 256);
        }
        const f: u8 = @intCast(u8, y % 5);
        pos = appendFiltered(raw, pos, f, pix[0 .. W * 8], prev[0..], y > 0, bpp);
        var i: usize = 0;
        while (i < W * 8) : (i += 1) prev[i] = pix[i];
    }
    return buildPng(out, @intCast(u32, w), @intCast(u32, h), 16, 6,
        raw[0..pos], raw[0..0], raw[0..0], 0, comp, 0);
}

fn buildGray1Png(out: []u8, comp: []u8, raw: []u8, w: i32, h: i32) usize {
    const W: usize = @intCast(usize, w);
    const H: usize = @intCast(usize, h);
    const rowbytes: usize = (W + 7) / 8;
    var pos: usize = 0;
    var y: usize = 0;
    while (y < H) : (y += 1) {
        raw[pos] = 0;
        pos += 1;
        var i: usize = 0;
        while (i < rowbytes) : (i += 1) {
            raw[pos] = @intCast(u8, (y * 17 + i * 29 + 3) % 256);
            pos += 1;
        }
    }
    return buildPng(out, @intCast(u32, w), @intCast(u32, h), 1, 0,
        raw[0..pos], raw[0..0], raw[0..0], 0, comp, 0);
}

fn expectScaledMatch(label: []const u8, src: []const u8, dw: i32, dh: i32,
    max_px: i32) void {
    var fs = std.arena.init(g_scratch[0..]);
    var fa = std.arena.init(g_arena_full[0..]);
    const full = png.decode(src, &fa, &fs, MAX_PIXELS) catch @panic(label);
    var da = std.arena.init(g_arena_down[0..]);
    const want = image.boxDownscale(full, dw, dh, &da) catch @panic(label);
    var ss = std.arena.init(g_scratch[0..]);
    var sa = std.arena.init(g_arena_scaled[0..]);
    const got = png.decodeScaled(src, &sa, &ss, max_px, dw, dh) catch @panic(label);
    ck(got.w == dw and got.h == dh, label);
    ck(got.stride == @intCast(usize, @intCast(i64, dw) * 4), label);
    ck(want.w == dw and want.h == dh, label);
    ck(got.pixels.len == want.pixels.len, label);
    var i: usize = 0;
    while (i < want.pixels.len) : (i += 1) {
        ck(got.pixels[i] == want.pixels[i], label);
    }
    report(label, got);
}

fn expectScaledDims(label: []const u8, src: []const u8, dw: i32, dh: i32,
    max_px: i32, ar: *std.arena.Arena) image.Image {
    var scratch = std.arena.init(g_scratch[0..]);
    const got = png.decodeScaled(src, ar, &scratch, max_px, dw, dh) catch @panic(label);
    ck(got.w == dw and got.h == dh, label);
    ck(got.stride == @intCast(usize, @intCast(i64, dw) * 4), label);
    report(label, got);
    return got;
}

fn expectScaledError(label: []const u8, src: []const u8, dw: i32, dh: i32,
    max_px: i32, want: png.PngError) void {
    var scratch = std.arena.init(g_scratch[0..]);
    var sa = std.arena.init(g_arena_scaled[0..]);
    const got = png.decodeScaled(src, &sa, &scratch, max_px, dw, dh) catch |e| {
        ck(e == want, label);
        std.io.write(label);
        std.io.write(" ");
        std.io.write(errName(e));
        std.io.write("\n");
        return;
    };
    _ = got;
    ck(false, label);
}

fn expectDims(label: []const u8, src: []const u8, w: i32, h: i32) void {
    const d = png.pngDimensions(src) catch @panic(label);
    ck(d.w == w and d.h == h, label);
    std.io.write(label);
    std.io.write(" ");
    std.io.printInt(d.w);
    std.io.write("x");
    std.io.printInt(d.h);
    std.io.write("\n");
}

pub fn main() void {
    var no_pal: []u8 = g_small_png[0..0];

    {
        const n = buildRgbaPng(g_small_png[0..], g_small_comp[0..],
            g_small_raw[0..], 5, 5);
        expectScaledMatch("filters", g_small_png[0..n], 3, 2, 2000000);
    }

    {
        const n = buildRgbaPng(g_small_png[0..], g_small_comp[0..],
            g_small_raw[0..], 7, 5);
        expectScaledMatch("fractional", g_small_png[0..n], 3, 2, 2000000);
    }

    {
        var plte: [768]u8 = undefined;
        var bd: u8 = 1;
        while (bd <= 8) : (bd = @intCast(u8, @intCast(u32, bd) * 2)) {
            const entries: usize = @intCast(usize, @intCast(u32, 1) << @intCast(u32, bd));
            fillPlte(plte[0..], entries);
            const n = buildPalPng(g_small_png[0..], g_small_comp[0..],
                g_small_raw[0..], 8, 4, bd, plte[0 .. entries * 3]);
            if (bd == 1) {
                expectScaledMatch("pal1", g_small_png[0..n], 4, 2, 2000000);
            } else if (bd == 2) {
                expectScaledMatch("pal2", g_small_png[0..n], 4, 2, 2000000);
            } else if (bd == 4) {
                expectScaledMatch("pal4", g_small_png[0..n], 4, 2, 2000000);
            } else {
                expectScaledMatch("pal8", g_small_png[0..n], 4, 2, 2000000);
            }
        }
    }

    {
        const n = buildRgba16Png(g_small_png[0..], g_small_comp[0..],
            g_small_raw[0..], 4, 4);
        expectScaledMatch("rgba16", g_small_png[0..n], 3, 2, 2000000);
    }

    {
        const W: usize = 4097;
        const rowbytes: usize = W * 4;
        g_small_raw[0] = 0;
        var i: usize = 0;
        while (i < rowbytes) : (i += 1) g_small_raw[1 + i] = 0;
        const n = buildPng(g_small_png[0..], 4097, 1, 8, 6,
            g_small_raw[0 .. 1 + rowbytes], no_pal, no_pal, 0, g_small_comp[0..], 0);
        expectScaledError("row cap", g_small_png[0..n], 100, 1, 2000000,
            error.TooLarge);
    }

    {
        const n = buildRgbaPng(g_small_png[0..], g_small_comp[0..],
            g_small_raw[0..], 5, 5);
        expectScaledError("upscale x", g_small_png[0..n], 6, 5, 2000000,
            error.Unsupported);
        expectScaledError("upscale y", g_small_png[0..n], 5, 6, 2000000,
            error.Unsupported);
    }

    {
        const n = buildGray1Png(g_big_png[0..], g_big_comp[0..],
            g_big_raw[0..], 4000, 3000);
        expectDims("big dims", g_big_png[0..n], 4000, 3000);
        expectDims("big dims ihdr", g_big_png[0..33], 4000, 3000);
        var big_ar = std.arena.init(g_arena_big[0..]);
        _ = expectScaledDims("big 1000x750", g_big_png[0..n], 1000, 750,
            2000000, &big_ar);
        expectScaledError("big full cap", g_big_png[0..n], 4000, 3000,
            2000000, error.TooLarge);
    }

    {
        const n = buildGray1Png(g_big_png[0..], g_big_comp[0..],
            g_big_raw[0..], 4000, 1000);
        var mix_ar = std.arena.init(g_arena_big[0..]);
        const row = expectScaledDims("mixed row", g_big_png[0..n], 1600, 1000,
            2000000, &mix_ar);
        const up = image.bilinearUpscale(row, 1600, 1200, &mix_ar) catch @panic("mixed up");
        ck(up.w == 1600 and up.h == 1200, "mixed up");
        report("mixed up", up);
    }

    {
        const n = buildGray1Png(g_big_png[0..], g_big_comp[0..],
            g_big_raw[0..], 2000, 2000);
        var cap2 = std.arena.init(g_arena_2m[0..]);
        _ = expectScaledDims("cap2m ok", g_big_png[0..n], 2000, 1000,
            2000000, &cap2);
        ck(cap2.used == 8000000, "2m image arena");
        std.io.write("2m image arena 8000000\n");
        expectScaledError("cap2m over", g_big_png[0..n], 2000, 1000,
            1999999, error.TooLarge);
        var cap4 = std.arena.init(g_arena_big[0..]);
        _ = expectScaledDims("cap4m ok", g_big_png[0..n], 2000, 2000,
            4000000, &cap4);
        expectScaledError("cap4m over", g_big_png[0..n], 2000, 2000,
            3999999, error.TooLarge);
    }

    std.io.write("png downscale ok\n");
}
