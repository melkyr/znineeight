// stdlib_gif_decode_xmod — STDLIB std_gif (M3 spec §7.6) decoder GREEN fixture.
//
// Contract: `decode(src, arena, max_pixels)` accepts GIF87a/GIF89a, decodes the
// first image descriptor into canonical top-down tightly packed RGBA8
// (stride = w*4), and ignores later frames. Coverage here:
//   * LZW KwKwK (input "1111" makes the decoder see code == next_code)
//   * dictionary clear at 4096 and a stream that freezes without clearing
//   * the 3..4..5-bit code-width boundaries
//   * LZW codes spanning one-byte data sub-blocks
//   * four-pass interlace row mapping
//   * global and local colour tables (LCT overrides GCT)
//   * GCE transparent index
//   * 4,000,000 accept / 4,000,001 TooLarge
// plus BadHeader/BadTable/BadLzw probes. Every GIF is generated in-fixture by a
// small LZW encoder; decoded images are compared against their source indices
// (so a mismatch panics) and small images are dumped fully as `name WxH
// rrggbbaa...`.
//
// GREEN (contract): deterministic byte-exact stdout with RUNRC=0, ending in
// `gif decode ok`.
const std = @import("std");
const gif = @import("std_gif.zig");
const image = @import("std_image.zig");

const MAX_CODES: usize = 4096;
const HASH_SIZE: usize = 8192;

var g_lzw: [70000]u8 = undefined;
var g_gif: [70000]u8 = undefined;
var g_idx: [20000]u8 = undefined;
var g_big_idx: [4000000]u8 = undefined;
var g_big_out: [16000000]u8 = undefined;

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

fn errorName(e: gif.GifError) []const u8 {
    if (e == error.BadHeader) {
        var v: []const u8 = "BadHeader";
        return v;
    }
    if (e == error.BadLzw) {
        var v: []const u8 = "BadLzw";
        return v;
    }
    if (e == error.BadTable) {
        var v: []const u8 = "BadTable";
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

fn expectError(label: []const u8, src: []const u8, ar: *std.arena.Arena,
    want: gif.GifError) void {
    const im = gif.decode(src, ar, image.max_pixels) catch |e| {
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
    cap: i32, want: gif.GifError) void {
    const im = gif.decode(src, ar, cap) catch |e| {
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

fn ckPixelsFromIndices(im: image.Image, idx: []const u8, pal: []const u8,
    pal_entries: usize, has_trans: bool, trans_index: u8) void {
    const npix: usize = @intCast(usize, im.w) * @intCast(usize, im.h);
    ck(idx.len == npix, "index count");
    var k: usize = 0;
    while (k < npix) : (k += 1) {
        const pi: usize = @intCast(usize, idx[k]);
        ck(pi < pal_entries, "palette index");
        const o: usize = k * 4;
        ck(im.pixels[o] == pal[pi * 3], "red");
        ck(im.pixels[o + 1] == pal[pi * 3 + 1], "green");
        ck(im.pixels[o + 2] == pal[pi * 3 + 2], "blue");
        const want_a: u8 = if (has_trans and idx[k] == trans_index) 0 else 255;
        ck(im.pixels[o + 3] == want_a, "alpha");
    }
}

fn ckSubFrame(im: image.Image, left: usize, top: usize, fw: usize, fh: usize,
    idx: []const u8, pal: []const u8, pal_entries: usize,
    bg_r: u8, bg_g: u8, bg_b: u8, bg_a: u8) void {
    ck(idx.len == fw * fh, "subframe index count");
    const iw: usize = @intCast(usize, im.w);
    const ih: usize = @intCast(usize, im.h);
    var y: usize = 0;
    while (y < ih) : (y += 1) {
        var x: usize = 0;
        while (x < iw) : (x += 1) {
            const o: usize = y * im.stride + x * 4;
            if (x >= left and x < left + fw and y >= top and y < top + fh) {
                const fi: usize = (y - top) * fw + (x - left);
                const pi: usize = @intCast(usize, idx[fi]);
                ck(pi < pal_entries, "subframe palette index");
                ck(im.pixels[o] == pal[pi * 3], "subframe red");
                ck(im.pixels[o + 1] == pal[pi * 3 + 1], "subframe green");
                ck(im.pixels[o + 2] == pal[pi * 3 + 2], "subframe blue");
                ck(im.pixels[o + 3] == 255, "subframe alpha");
            } else {
                ck(im.pixels[o] == bg_r, "bg red");
                ck(im.pixels[o + 1] == bg_g, "bg green");
                ck(im.pixels[o + 2] == bg_b, "bg blue");
                ck(im.pixels[o + 3] == bg_a, "bg alpha");
            }
        }
    }
}

// --- in-fixture palette + GIF/LZW writer ------------------------------------

fn fillPal(pal: []u8, n: usize, rbase: u8, gbase: u8, bbase: u8) void {
    var i: usize = 0;
    while (i < n) : (i += 1) {
        pal[i * 3] = @intCast(u8, (i + @intCast(usize, rbase)) & 255);
        pal[i * 3 + 1] = @intCast(u8, (i + @intCast(usize, gbase)) & 255);
        pal[i * 3 + 2] = @intCast(u8, (i + @intCast(usize, bbase)) & 255);
    }
}

fn putU16LE(b: []u8, off: usize, v: u16) void {
    b[off] = @intCast(u8, v & 255);
    b[off + 1] = @intCast(u8, (v >> 8) & 255);
}

fn sizeField(entries: usize) u8 {
    var bits: u8 = 0;
    var n: usize = 2;
    while (n < entries and bits < 7) : (bits += 1) n = n * 2;
    return bits;
}

const EncStats = struct {
    full: bool,
    max_next: usize,
    codes: usize,
};

const BitWriter = struct {
    out: []u8,
    len: usize,
    buf: u32,
    cnt: u8,
    codes: usize,
};

fn bwCode(w: *BitWriter, code: u16, size: u8) void {
    w.buf |= @intCast(u32, code) << @intCast(u32, w.cnt);
    w.cnt += size;
    w.codes += 1;
    while (w.cnt >= 8) {
        w.out[w.len] = @intCast(u8, w.buf & 255);
        w.len += 1;
        w.buf = w.buf >> @intCast(u32, 8);
        w.cnt -= 8;
    }
}

fn bwFlush(w: *BitWriter) void {
    if (w.cnt > 0) {
        w.out[w.len] = @intCast(u8, w.buf & 255);
        w.len += 1;
        w.buf = 0;
        w.cnt = 0;
    }
}

fn dictFind(keys: []const u32, vals: []const u16, key: u32) i32 {
    var h: usize = @intCast(usize, (key * 31) & 8191);
    var probes: usize = 0;
    while (probes < HASH_SIZE) : (probes += 1) {
        const kk: u32 = keys[h];
        if (kk == 0) return -1;
        if (kk == key + 1) return @intCast(i32, vals[h]);
        h = (h + 1) & 8191;
    }
    return -1;
}

fn dictPut(keys: []u32, vals: []u16, key: u32, val: u16) void {
    var h: usize = @intCast(usize, (key * 31) & 8191);
    while (keys[h] != 0) h = (h + 1) & 8191;
    keys[h] = key + 1;
    vals[h] = val;
}

fn dictClear(keys: []u32) void {
    var i: usize = 0;
    while (i < HASH_SIZE) : (i += 1) keys[i] = 0;
}

fn lzwEncode(out: []u8, idx: []const u8, min_code: u8,
    clear_at_full: bool, stats: *EncStats) usize {
    var keys: [HASH_SIZE]u32 = undefined;
    var vals: [HASH_SIZE]u16 = undefined;
    dictClear(keys[0..]);

    var w = BitWriter{ .out = out, .len = 0, .buf = 0, .cnt = 0, .codes = 0 };
    const clear: u16 = @intCast(u16, @intCast(u32, 1) << @intCast(u32, min_code));
    const endc: u16 = clear + 1;
    var next: usize = @intCast(usize, endc) + 1;
    var code_size: u8 = min_code + 1;
    var full = false;
    var max_next: usize = next;

    bwCode(&w, clear, code_size);
    if (idx.len == 0) {
        bwCode(&w, endc, code_size);
        bwFlush(&w);
        stats.full = false;
        stats.max_next = next;
        stats.codes = w.codes;
        return w.len;
    }

    var current: u16 = @intCast(u16, idx[0]);
    var i: usize = 1;
    while (i < idx.len) : (i += 1) {
        const k: u8 = idx[i];
        const key: u32 = (@intCast(u32, current) << 8) | @intCast(u32, k);
        const found = dictFind(keys[0..], vals[0..], key);
        if (found >= 0) {
            current = @intCast(u16, found);
            continue;
        }
        bwCode(&w, current, code_size);
        if (next < MAX_CODES) {
            dictPut(keys[0..], vals[0..], key, @intCast(u16, next));
            next += 1;
            if (next > max_next) max_next = next;
            const lim: usize = @intCast(usize, 1) << @intCast(usize, code_size);
            if (next > lim and code_size < 12) code_size += 1;
            if (next == MAX_CODES) full = true;
        } else if (clear_at_full) {
            bwCode(&w, clear, code_size);
            dictClear(keys[0..]);
            next = @intCast(usize, endc) + 1;
            code_size = min_code + 1;
        }
        current = @intCast(u16, k);
    }
    bwCode(&w, current, code_size);
    bwCode(&w, endc, code_size);
    bwFlush(&w);
    stats.full = full;
    stats.max_next = max_next;
    stats.codes = w.codes;
    return w.len;
}

fn buildGif(out: []u8, sw: u16, sh: u16, gct: []const u8, lct: []const u8,
    min_code: u8, idx: []const u8, interlaced: bool, has_trans: bool,
    trans_index: u8, sub_block: usize, clear_at_full: bool,
    stats: *EncStats) usize {
    return buildGifRect(out, sw, sh, 0, 0, sw, sh, gct, lct, min_code, idx,
        interlaced, has_trans, trans_index, sub_block, clear_at_full, stats);
}

fn buildGifRect(out: []u8, sw: u16, sh: u16, left: u16, top: u16,
    fw: u16, fh: u16, gct: []const u8, lct: []const u8,
    min_code: u8, idx: []const u8, interlaced: bool, has_trans: bool,
    trans_index: u8, sub_block: usize, clear_at_full: bool,
    stats: *EncStats) usize {
    var p: usize = 0;
    out[0] = 'G';
    out[1] = 'I';
    out[2] = 'F';
    out[3] = '8';
    out[4] = '9';
    out[5] = 'a';
    p = 6;
    putU16LE(out, p, sw);
    putU16LE(out, p + 2, sh);
    const gct_entries: usize = gct.len / 3;
    const lct_entries: usize = lct.len / 3;
    var lsd_packed: u8 = 0x70;
    if (gct_entries > 0) lsd_packed |= 0x80 | sizeField(gct_entries);
    out[p + 4] = lsd_packed;
    out[p + 5] = 0;
    out[p + 6] = 0;
    p += 7;
    var i: usize = 0;
    while (i < gct.len) : (i += 1) {
        out[p] = gct[i];
        p += 1;
    }

    if (has_trans) {
        out[p] = 0x21;
        out[p + 1] = 0xF9;
        out[p + 2] = 4;
        out[p + 3] = 1;
        out[p + 4] = 0;
        out[p + 5] = 0;
        out[p + 6] = trans_index;
        out[p + 7] = 0;
        p += 8;
    }

    out[p] = 0x2C;
    putU16LE(out, p + 1, left);
    putU16LE(out, p + 3, top);
    putU16LE(out, p + 5, fw);
    putU16LE(out, p + 7, fh);
    var id_packed: u8 = 0;
    if (lct_entries > 0) id_packed |= 0x80 | sizeField(lct_entries);
    if (interlaced) id_packed |= 0x40;
    out[p + 9] = id_packed;
    p += 10;
    i = 0;
    while (i < lct.len) : (i += 1) {
        out[p] = lct[i];
        p += 1;
    }

    out[p] = min_code;
    p += 1;
    const clen = lzwEncode(g_lzw[0..], idx, min_code, clear_at_full, stats);
    var o: usize = 0;
    const chunk: usize = if (sub_block == 0) 255 else sub_block;
    while (o < clen) {
        var n: usize = clen - o;
        if (n > chunk) n = chunk;
        out[p] = @intCast(u8, n);
        p += 1;
        i = 0;
        while (i < n) : (i += 1) {
            out[p] = g_lzw[o + i];
            p += 1;
        }
        o += n;
    }
    out[p] = 0;
    p += 1;
    out[p] = 0x3B;
    p += 1;
    return p;
}

fn fillRand(buf: []u8, mask: u8, seed: u32) void {
    var x: u32 = seed;
    var i: usize = 0;
    while (i < buf.len) : (i += 1) {
        const y: u64 = (@intCast(u64, x) * 1664525 + 1013904223) & 0xFFFFFFFF;
        x = @intCast(u32, y);
        buf[i] = @intCast(u8, (x >> 16) & @intCast(u32, mask));
    }
}

fn dumpStats(label: []const u8, stats: EncStats) void {
    std.io.write(label);
    std.io.write(" stats full ");
    writeUnsigned(if (stats.full) 1 else 0);
    std.io.write(" max_next ");
    writeUnsigned(@intCast(u64, stats.max_next));
    std.io.write(" codes ");
    writeUnsigned(@intCast(u64, stats.codes));
    std.io.write("\n");
}

pub fn main() void {
    var backing: [1048576]u8 = undefined;
    var ar = std.arena.init(backing[0..]);
    var stats: EncStats = undefined;

    var pal4: [12]u8 = undefined;
    fillPal(pal4[0..], 4, 10, 20, 30);
    var pal256: [768]u8 = undefined;
    fillPal(pal256[0..], 256, 0, 0, 0);
    const no: []const u8 = pal4[0..0];

    // --- LZW KwKwK: "1111" emits a code equal to next_code ---
    const kw_idx = [_]u8{ 1, 1, 1, 1 };
    var n = buildGif(g_gif[0..], 2, 2, pal4[0..], no, 2, kw_idx[0..],
        false, false, 0, 0, false, &stats);
    const im_kw = gif.decode(g_gif[0..n], &ar, image.max_pixels) catch @panic("kwkwk");
    ck(im_kw.w == 2 and im_kw.h == 2 and im_kw.stride == 8, "kw dims");
    ckPixelsFromIndices(im_kw, kw_idx[0..], pal4[0..], 4, false, 0);
    dump("kwkwk", im_kw);
    std.arena.reset(&ar);

    // --- code-width boundary: 60 four-symbol pixels cross 3->4->5 bits ---
    fillRand(g_idx[0..60], 3, 7);
    n = buildGif(g_gif[0..], 60, 1, pal4[0..], no, 2, g_idx[0..60],
        false, false, 0, 0, false, &stats);
    const im_w = gif.decode(g_gif[0..n], &ar, image.max_pixels) catch @panic("width");
    ckPixelsFromIndices(im_w, g_idx[0..60], pal4[0..], 4, false, 0);
    dump("width boundary", im_w);
    dumpStats("width boundary", stats);
    std.arena.reset(&ar);

    // --- codes read across one-byte sub-blocks ---
    fillRand(g_idx[0..20], 3, 11);
    n = buildGif(g_gif[0..], 20, 1, pal4[0..], no, 2, g_idx[0..20],
        false, false, 0, 1, false, &stats);
    const im_s = gif.decode(g_gif[0..n], &ar, image.max_pixels) catch @panic("subblock");
    ckPixelsFromIndices(im_s, g_idx[0..20], pal4[0..], 4, false, 0);
    dump("subblock span", im_s);
    std.arena.reset(&ar);

    // --- dictionary clear at 4096 ---
    fillRand(g_idx[0..20000], 3, 0x12345678);
    n = buildGif(g_gif[0..], 200, 100, pal4[0..], no, 2, g_idx[0..20000],
        false, false, 0, 0, true, &stats);
    const im_c = gif.decode(g_gif[0..n], &ar, image.max_pixels) catch @panic("clear");
    ckPixelsFromIndices(im_c, g_idx[0..20000], pal4[0..], 4, false, 0);
    dumpCap("clear 4096", im_c);
    dumpStats("clear 4096", stats);
    std.arena.reset(&ar);

    // --- dictionary freeze (no clear) at 4096 ---
    n = buildGif(g_gif[0..], 200, 100, pal4[0..], no, 2, g_idx[0..20000],
        false, false, 0, 0, false, &stats);
    const im_f = gif.decode(g_gif[0..n], &ar, image.max_pixels) catch @panic("noclear");
    ckPixelsFromIndices(im_f, g_idx[0..20000], pal4[0..], 4, false, 0);
    dumpCap("noclear 4096", im_f);
    dumpStats("noclear 4096", stats);
    std.arena.reset(&ar);

    // --- GCT only: pixel 1 then pixel 0 use the global table ---
    const gct_idx = [_]u8{ 1, 0 };
    n = buildGif(g_gif[0..], 2, 1, pal4[0..], no, 2, gct_idx[0..],
        false, false, 0, 0, false, &stats);
    const im_g = gif.decode(g_gif[0..n], &ar, image.max_pixels) catch @panic("gct");
    ckPixelsFromIndices(im_g, gct_idx[0..], pal4[0..], 4, false, 0);
    dump("gct", im_g);
    std.arena.reset(&ar);

    // --- LCT overrides GCT ---
    var pal_l: [12]u8 = undefined;
    fillPal(pal_l[0..], 4, 200, 120, 40);
    const l_idx = [_]u8{ 0, 1 };
    n = buildGif(g_gif[0..], 2, 1, pal4[0..], pal_l[0..], 2, l_idx[0..],
        false, false, 0, 0, false, &stats);
    const im_l = gif.decode(g_gif[0..n], &ar, image.max_pixels) catch @panic("lct");
    ckPixelsFromIndices(im_l, l_idx[0..], pal_l[0..], 4, false, 0);
    dump("lct", im_l);
    std.arena.reset(&ar);

    // --- GCE transparency: index 1 -> alpha 0, RGB still from the palette ---
    const t_idx = [_]u8{ 0, 1, 2 };
    n = buildGif(g_gif[0..], 3, 1, pal4[0..], no, 2, t_idx[0..],
        false, true, 1, 0, false, &stats);
    const im_t = gif.decode(g_gif[0..n], &ar, image.max_pixels) catch @panic("trans");
    ckPixelsFromIndices(im_t, t_idx[0..], pal4[0..], 4, true, 1);
    dump("transparency", im_t);
    std.arena.reset(&ar);

    // --- sub-frame with GCT: uncovered -> GCT background colour, alpha 255 ---
    const sub_idx = [_]u8{ 1, 2, 3, 1 };
    n = buildGifRect(g_gif[0..], 4, 4, 1, 1, 2, 2, pal4[0..], no, 2,
        sub_idx[0..], false, false, 0, 0, false, &stats);
    const im_sub = gif.decode(g_gif[0..n], &ar, image.max_pixels) catch @panic("subframe gct");
    ck(im_sub.w == 4 and im_sub.h == 4 and im_sub.stride == 16, "subframe gct dims");
    ckSubFrame(im_sub, 1, 1, 2, 2, sub_idx[0..], pal4[0..], 4,
        pal4[0], pal4[1], pal4[2], 255);
    dump("subframe gct", im_sub);
    std.arena.reset(&ar);

    // --- sub-frame without GCT: uncovered -> transparent black ---
    n = buildGifRect(g_gif[0..], 4, 4, 1, 1, 2, 2, no, pal4[0..], 2,
        sub_idx[0..], false, false, 0, 0, false, &stats);
    const im_sub2 = gif.decode(g_gif[0..n], &ar, image.max_pixels) catch @panic("subframe nogct");
    ck(im_sub2.w == 4 and im_sub2.h == 4 and im_sub2.stride == 16, "subframe nogct dims");
    ckSubFrame(im_sub2, 1, 1, 2, 2, sub_idx[0..], pal4[0..], 4, 0, 0, 0, 0);
    dump("subframe nogct", im_sub2);
    std.arena.reset(&ar);

    // --- row cap: source index row width 16384 accepted, 16385 TooLarge ---
    var z2: usize = 0;
    while (z2 < 16384) : (z2 += 1) g_idx[z2] = 0;
    n = buildGifRect(g_gif[0..], 16384, 1, 0, 0, 16384, 1, pal4[0..], no, 2,
        g_idx[0..16384], false, false, 0, 0, false, &stats);
    const im_row = gif.decode(g_gif[0..n], &ar, image.max_pixels) catch @panic("row cap accept");
    ck(im_row.w == 16384 and im_row.h == 1 and im_row.stride == 65536, "row cap dims");
    ckPixelsFromIndices(im_row, g_idx[0..16384], pal4[0..], 4, false, 0);
    dumpCap("row cap 16384", im_row);
    std.arena.reset(&ar);

    g_idx[16384] = 0;
    n = buildGifRect(g_gif[0..], 16385, 1, 0, 0, 16385, 1, pal4[0..], no, 2,
        g_idx[0..16385], false, false, 0, 0, false, &stats);
    expectError("row cap 16385", g_gif[0..n], &ar, error.TooLarge);

    // --- interlace: stream rows in pass order, decode back to top-down ---
    // Final pixel (x,y) = y*5 + x over a 5x6 grayscale palette.
    var il_idx: [30]u8 = undefined;
    var si: usize = 0;
    const starts = [_]usize{ 0, 4, 2, 1 };
    const steps = [_]usize{ 8, 8, 4, 2 };
    var pass: usize = 0;
    while (pass < 4) : (pass += 1) {
        var y: usize = starts[pass];
        while (y < 6) : (y += steps[pass]) {
            var x: usize = 0;
            while (x < 5) : (x += 1) {
                il_idx[si] = @intCast(u8, y * 5 + x);
                si += 1;
            }
        }
    }
    ck(si == 30, "interlace count");
    n = buildGif(g_gif[0..], 5, 6, pal256[0..], no, 8, il_idx[0..30],
        true, false, 0, 0, false, &stats);
    const im_i = gif.decode(g_gif[0..n], &ar, image.max_pixels) catch @panic("interlace");
    ck(im_i.w == 5 and im_i.h == 6 and im_i.stride == 20, "interlace dims");
    var yy: i32 = 0;
    while (yy < 6) : (yy += 1) {
        var xx: i32 = 0;
        while (xx < 5) : (xx += 1) {
            const val: usize = @intCast(usize, yy * 5 + xx);
            const o: usize = @intCast(usize, yy) * im_i.stride + @intCast(usize, xx) * 4;
            ck(im_i.pixels[o] == pal256[val * 3], "interlace red");
            ck(im_i.pixels[o + 1] == pal256[val * 3 + 1], "interlace green");
            ck(im_i.pixels[o + 2] == pal256[val * 3 + 2], "interlace blue");
            ck(im_i.pixels[o + 3] == 255, "interlace alpha");
        }
    }
    dump("interlace", im_i);
    std.arena.reset(&ar);

    // --- passed cap 3: a valid 4x1 (4 pixels) is TooLarge below 4M ---
    const low_idx = [_]u8{ 0, 1, 2, 3 };
    n = buildGif(g_gif[0..], 4, 1, pal4[0..], no, 2, low_idx[0..],
        false, false, 0, 0, false, &stats);
    expectErrorCap("low cap 3", g_gif[0..n], &ar, 3, error.TooLarge);

    // --- 4,000,000 pixels accepted ---
    var z: usize = 0;
    while (z < g_big_idx.len) : (z += 1) g_big_idx[z] = 0;
    n = buildGif(g_gif[0..], 4000, 1000, pal256[0..], no, 8, g_big_idx[0..],
        false, false, 0, 0, false, &stats);
    var big_ar = std.arena.init(g_big_out[0..]);
    const im_big = gif.decode(g_gif[0..n], &big_ar, image.max_pixels) catch @panic("cap accept");
    ck(im_big.w == 4000 and im_big.h == 1000 and im_big.stride == 16000, "cap dims");
    dumpCap("cap 4000000", im_big);

    // --- 4,000,001 pixels -> TooLarge before reading pixel data ---
    var hdr: [13]u8 = undefined;
    hdr[0] = 'G';
    hdr[1] = 'I';
    hdr[2] = 'F';
    hdr[3] = '8';
    hdr[4] = '9';
    hdr[5] = 'a';
    putU16LE(hdr[0..], 6, 4001);
    putU16LE(hdr[0..], 8, 1000);
    hdr[10] = 0;
    hdr[11] = 0;
    hdr[12] = 0;
    expectError("cap 4000001", hdr[0..13], &big_ar, error.TooLarge);

    // --- error probes ---
    const tiny = [_]u8{0};
    n = buildGif(g_gif[0..], 1, 1, no, no, 2, tiny[0..],
        false, false, 0, 0, false, &stats);
    expectError("bad table", g_gif[0..n], &ar, error.BadTable);

    n = buildGif(g_gif[0..], 1, 1, pal4[0..], no, 1, tiny[0..],
        false, false, 0, 0, false, &stats);
    expectError("bad lzw", g_gif[0..n], &ar, error.BadLzw);

    n = buildGif(g_gif[0..], 1, 1, pal4[0..], no, 2, tiny[0..],
        false, false, 0, 0, false, &stats);
    g_gif[0] = 'X';
    expectError("bad header", g_gif[0..n], &ar, error.BadHeader);

    std.io.write("gif decode ok\n");
}
