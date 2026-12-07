// stdlib_jpeg_decode_xmod — STDLIB std_jpeg (M3 spec §7.5) decoder GREEN fixture.
//
// Contract: `decode(src, arena, scratch, max_pixels)` decodes baseline
// sequential SOF0/SOF1 JPEG (grayscale, 4:4:4, 4:2:2, 4:2:0) to canonical
// top-down tightly packed RGBA8 (stride = w*4), honours DRI restart markers,
// Adobe APP14 transform 0 (RGB) / 1 (YCbCr), and EXIF APP1 orientation 1-8
// applied while writing the final image. Component planes/MCU buffers live in
// `scratch`; only the final RGBA8 is allocated from `arena`. The
// 4,000,000-pixel cap is exact.
//
// Every JPEG is generated in-fixture by a tiny baseline encoder: a single DQT
// (all 8), a custom DC Huffman table (12 categories, 4-bit codes) and a
// one-symbol AC table (EOB), then DC-only 8x8 blocks. With quant 8 the decoder
// reconstructs the requested sample exactly as (dc*8)>>3 + 128 = dc + 128, so
// every expected pixel is exact rather than a tolerance. Blocks are emitted in
// decoder MCU order, including restart markers and per-component sampling.
//
// GREEN (contract): deterministic byte-exact stdout with RUNRC=0, ending in
// `jpeg decode ok`.
const std = @import("std");
const jpeg = @import("std_jpeg.zig");
const image = @import("std_image.zig");

const MAX_PIXELS: i32 = 4000000;

var g_buf: [8192]u8 = undefined;
var g_small: [1048576]u8 = undefined;
var g_cap_src: [80000]u8 = undefined;
var g_cap_arena: [24000000]u8 = undefined;
var g_scratch: [8388608]u8 = undefined;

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
    std.io.printInt(im.w);
    std.io.write(" h ");
    std.io.printInt(im.h);
    std.io.write(" stride ");
    std.io.printInt(@intCast(i32, im.stride));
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

fn errorName(e: jpeg.JpegError) []const u8 {
    if (e == error.BadHeader) {
        var v: []const u8 = "BadHeader";
        return v;
    }
    if (e == error.BadHuffman) {
        var v: []const u8 = "BadHuffman";
        return v;
    }
    if (e == error.BadCoefficient) {
        var v: []const u8 = "BadCoefficient";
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

fn expectError(label: []const u8, src: []const u8, ar: *std.arena.Arena,
    scratch: *std.arena.Arena, want: jpeg.JpegError) void {
    const im = jpeg.decode(src, ar, scratch, MAX_PIXELS) catch |e| {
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

fn ckFlat(label: []const u8, im: image.Image, w: i32, h: i32, g: u8) void {
    ck(im.w == w and im.h == h, label);
    ck(im.stride == @intCast(usize, w) * 4, label);
    var y: i32 = 0;
    while (y < h) : (y += 1) {
        var x: i32 = 0;
        while (x < w) : (x += 1) {
            const o: usize = @intCast(usize,
                @intCast(i64, y) * @intCast(i64, im.stride) + @intCast(i64, x) * 4);
            ck(im.pixels[o] == g, label);
            ck(im.pixels[o + 1] == g, label);
            ck(im.pixels[o + 2] == g, label);
            ck(im.pixels[o + 3] == 255, label);
        }
    }
}

fn ckHalves(label: []const u8, im: image.Image, left: u8, right: u8) void {
    ck(im.w == 16 and (im.h == 8 or im.h == 16), label);
    var y: i32 = 0;
    while (y < im.h) : (y += 1) {
        var x: i32 = 0;
        while (x < 16) : (x += 1) {
            const g: u8 = if (x < 8) left else right;
            const o: usize = @intCast(usize,
                @intCast(i64, y) * @intCast(i64, im.stride) + @intCast(i64, x) * 4);
            ck(im.pixels[o] == g and im.pixels[o + 1] == g
                and im.pixels[o + 2] == g and im.pixels[o + 3] == 255, label);
        }
    }
}

fn ckQuad(label: []const u8, im: image.Image, a: u8, b: u8, c: u8, d: u8) void {
    ck(im.w == 16 and im.h == 16, label);
    var y: i32 = 0;
    while (y < 16) : (y += 1) {
        var x: i32 = 0;
        while (x < 16) : (x += 1) {
            var g: u8 = a;
            if (y >= 8) {
                if (x >= 8) g = d else g = c;
            } else {
                if (x >= 8) g = b;
            }
            const o: usize = @intCast(usize,
                @intCast(i64, y) * @intCast(i64, im.stride) + @intCast(i64, x) * 4);
            ck(im.pixels[o] == g and im.pixels[o + 1] == g
                and im.pixels[o + 2] == g and im.pixels[o + 3] == 255, label);
        }
    }
}

fn ckQuadRgb(label: []const u8, im: image.Image, idx: usize, r: u8, g: u8,
    b: u8) void {
    const qx: i32 = @intCast(i32, idx % 2) * 8;
    const qy: i32 = @intCast(i32, idx / 2) * 8;
    var y: i32 = qy;
    while (y < qy + 8) : (y += 1) {
        var x: i32 = qx;
        while (x < qx + 8) : (x += 1) {
            const o: usize = @intCast(usize,
                @intCast(i64, y) * @intCast(i64, im.stride) + @intCast(i64, x) * 4);
            ck(im.pixels[o] == r and im.pixels[o + 1] == g
                and im.pixels[o + 2] == b and im.pixels[o + 3] == 255, label);
        }
    }
}

// --- in-fixture baseline JPEG writer ----------------------------------------

const Enc = struct {
    out: []u8,
    pos: usize,
    bitbuf: u32,
    bitcnt: u8,
    pred: [3]i32,
    ncomp: u8,
};

fn putU8(e: *Enc, v: u8) void {
    e.out[e.pos] = v;
    e.pos += 1;
}

fn putU16BE(e: *Enc, v: u16) void {
    e.out[e.pos] = @intCast(u8, (v >> 8) & 255);
    e.out[e.pos + 1] = @intCast(u8, v & 255);
    e.pos += 2;
}

fn putU32BE(e: *Enc, v: u32) void {
    e.out[e.pos] = @intCast(u8, (v >> 24) & 255);
    e.out[e.pos + 1] = @intCast(u8, (v >> 16) & 255);
    e.out[e.pos + 2] = @intCast(u8, (v >> 8) & 255);
    e.out[e.pos + 3] = @intCast(u8, v & 255);
    e.pos += 4;
}

fn putU16LE(e: *Enc, v: u16) void {
    e.out[e.pos] = @intCast(u8, v & 255);
    e.out[e.pos + 1] = @intCast(u8, (v >> 8) & 255);
    e.pos += 2;
}

fn putU32LE(e: *Enc, v: u32) void {
    e.out[e.pos] = @intCast(u8, v & 255);
    e.out[e.pos + 1] = @intCast(u8, (v >> 8) & 255);
    e.out[e.pos + 2] = @intCast(u8, (v >> 16) & 255);
    e.out[e.pos + 3] = @intCast(u8, (v >> 24) & 255);
    e.pos += 4;
}

fn beginMarker(e: *Enc, m: u8) usize {
    putU8(e, 0xFF);
    putU8(e, m);
    const lp = e.pos;
    putU16BE(e, 0);
    return lp;
}

fn endMarker(e: *Enc, lp: usize) void {
    const n = e.pos - lp;
    e.out[lp] = @intCast(u8, (n >> 8) & 255);
    e.out[lp + 1] = @intCast(u8, n & 255);
}

fn encApp0(e: *Enc) void {
    const lp = beginMarker(e, 0xE0);
    putU8(e, 'J');
    putU8(e, 'F');
    putU8(e, 'I');
    putU8(e, 'F');
    putU8(e, 0);
    putU8(e, 1);
    putU8(e, 1);
    putU8(e, 0);
    putU16BE(e, 1);
    putU16BE(e, 1);
    putU8(e, 0);
    putU8(e, 0);
    endMarker(e, lp);
}

fn encExif(e: *Enc, orientation: u8) void {
    const lp = beginMarker(e, 0xE1);
    putU8(e, 'E');
    putU8(e, 'x');
    putU8(e, 'i');
    putU8(e, 'f');
    putU8(e, 0);
    putU8(e, 0);
    putU8(e, 'I');
    putU8(e, 'I');
    putU16LE(e, 42);
    putU32LE(e, 8);
    putU16LE(e, 1);
    putU16LE(e, 0x0112);
    putU16LE(e, 3);
    putU32LE(e, 1);
    putU16LE(e, orientation);
    putU16LE(e, 0);
    putU32LE(e, 0);
    endMarker(e, lp);
}

fn encAdobe(e: *Enc, transform: u8) void {
    const lp = beginMarker(e, 0xEE);
    putU8(e, 'A');
    putU8(e, 'd');
    putU8(e, 'o');
    putU8(e, 'b');
    putU8(e, 'e');
    putU16BE(e, 100);
    putU16BE(e, 0);
    putU16BE(e, 0);
    putU8(e, transform);
    endMarker(e, lp);
}

fn encDqt(e: *Enc) void {
    const lp = beginMarker(e, 0xDB);
    putU8(e, 0x00);
    var i: usize = 0;
    while (i < 64) : (i += 1) putU8(e, 8);
    endMarker(e, lp);
}

fn encDhtDc(e: *Enc) void {
    const lp = beginMarker(e, 0xC4);
    putU8(e, 0x00);
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        if (i == 3) putU8(e, 12) else putU8(e, 0);
    }
    i = 0;
    while (i < 12) : (i += 1) putU8(e, @intCast(u8, i));
    endMarker(e, lp);
}

fn encDhtAc(e: *Enc) void {
    const lp = beginMarker(e, 0xC4);
    putU8(e, 0x10);
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        if (i == 1) putU8(e, 2) else putU8(e, 0);
    }
    putU8(e, 0x00);
    putU8(e, 0x01);
    endMarker(e, lp);
}

fn encSof(e: *Enc, w: i32, h: i32, ncomp: u8, hs: []const u8,
    vs: []const u8) void {
    const lp = beginMarker(e, 0xC0);
    putU8(e, 8);
    putU16BE(e, @intCast(u16, h));
    putU16BE(e, @intCast(u16, w));
    putU8(e, ncomp);
    var i: usize = 0;
    while (i < @intCast(usize, ncomp)) : (i += 1) {
        putU8(e, @intCast(u8, i + 1));
        const hv: u8 = (hs[i] << 4) | vs[i];
        putU8(e, hv);
        putU8(e, 0);
    }
    endMarker(e, lp);
}

fn encDri(e: *Enc, interval: u16) void {
    const lp = beginMarker(e, 0xDD);
    putU16BE(e, interval);
    endMarker(e, lp);
}

fn encSos(e: *Enc) void {
    const lp = beginMarker(e, 0xDA);
    putU8(e, e.ncomp);
    var i: usize = 0;
    while (i < @intCast(usize, e.ncomp)) : (i += 1) {
        putU8(e, @intCast(u8, i + 1));
        putU8(e, 0x00);
    }
    putU8(e, 0x00);
    putU8(e, 0x3F);
    putU8(e, 0x00);
    endMarker(e, lp);
}

fn encHeaders(e: *Enc, w: i32, h: i32, ncomp: u8, hs: []const u8,
    vs: []const u8, adobe: i32, orient: i32, restart: i32) void {
    e.ncomp = ncomp;
    e.pred[0] = 0;
    e.pred[1] = 0;
    e.pred[2] = 0;
    putU8(e, 0xFF);
    putU8(e, 0xD8);
    encApp0(e);
    if (orient >= 2 and orient <= 8) encExif(e, @intCast(u8, orient));
    if (adobe >= 0) encAdobe(e, @intCast(u8, adobe));
    encDqt(e);
    encDhtDc(e);
    encDhtAc(e);
    encSof(e, w, h, ncomp, hs, vs);
    if (restart > 0) encDri(e, @intCast(u16, restart));
    encSos(e);
}

fn flushByte(e: *Enc) void {
    const b: u8 = @intCast(u8, e.bitbuf & 255);
    e.out[e.pos] = b;
    e.pos += 1;
    if (b == 0xFF) {
        e.out[e.pos] = 0;
        e.pos += 1;
    }
    e.bitbuf = 0;
    e.bitcnt = 0;
}

fn writeBits(e: *Enc, code: u32, n: u8) void {
    var i: i32 = @intCast(i32, n) - 1;
    while (i >= 0) : (i -= 1) {
        const bit: u32 = (code >> @intCast(u32, i)) & 1;
        e.bitbuf = (e.bitbuf << 1) | bit;
        e.bitcnt += 1;
        if (e.bitcnt == 8) flushByte(e);
    }
}

fn dcCategory(v: i32) u8 {
    var x: i32 = v;
    if (x < 0) x = -x;
    var c: u8 = 0;
    while (x > 0) {
        c += 1;
        x = x >> 1;
    }
    return c;
}

fn ampBits(diff: i32, cat: u8) u32 {
    if (diff >= 0) return @intCast(u32, diff);
    var one: u32 = 1;
    const span: i32 = @intCast(i32, one << @intCast(u32, cat));
    return @intCast(u32, diff + span - 1);
}

fn encBlock(e: *Enc, ci: usize, dc: i32) void {
    const diff = dc - e.pred[ci];
    e.pred[ci] = dc;
    const cat = dcCategory(diff);
    writeBits(e, @intCast(u32, cat), 4);
    if (cat > 0) writeBits(e, ampBits(diff, cat), cat);
    writeBits(e, 0, 2);
}

fn encBlockAc(e: *Enc, ci: usize, dc: i32, ac: i32) void {
    const diff = dc - e.pred[ci];
    e.pred[ci] = dc;
    const cat = dcCategory(diff);
    writeBits(e, @intCast(u32, cat), 4);
    if (cat > 0) writeBits(e, ampBits(diff, cat), cat);
    const acat = dcCategory(ac);
    writeBits(e, 1, 2);
    writeBits(e, ampBits(ac, acat), acat);
    writeBits(e, 0, 2);
}

fn encFlush(e: *Enc) void {
    while (e.bitcnt != 0) writeBits(e, 1, 1);
}

fn encRestart(e: *Enc, seq: u8) void {
    encFlush(e);
    putU8(e, 0xFF);
    putU8(e, @intCast(u8, 0xD0 + (seq & 7)));
    e.pred[0] = 0;
    e.pred[1] = 0;
    e.pred[2] = 0;
}

fn encEnd(e: *Enc) void {
    encFlush(e);
    putU8(e, 0xFF);
    putU8(e, 0xD9);
}

fn initEnc(out: []u8) Enc {
    return Enc{
        .out = out,
        .pos = 0,
        .bitbuf = 0,
        .bitcnt = 0,
        .pred = [3]i32{ 0, 0, 0 },
        .ncomp = 1,
    };
}

fn buildGray(out: []u8, w: i32, h: i32, vals: []const i32, orient: i32) usize {
    var e = initEnc(out);
    const hs = [1]u8{1};
    const vs = [1]u8{1};
    encHeaders(&e, w, h, 1, hs[0..], vs[0..], -1, orient, 0);
    var i: usize = 0;
    while (i < vals.len) : (i += 1) encBlock(&e, 0, vals[i] - 128);
    encEnd(&e);
    return e.pos;
}

fn buildGrayRestart(out: []u8, w: i32, h: i32, vals: []const i32,
    interval: i32) usize {
    var e = initEnc(out);
    const hs = [1]u8{1};
    const vs = [1]u8{1};
    encHeaders(&e, w, h, 1, hs[0..], vs[0..], -1, 1, interval);
    var rse: u8 = 0;
    var i: usize = 0;
    while (i < vals.len) : (i += 1) {
        if (i > 0 and (i % @intCast(usize, interval)) == 0) {
            encRestart(&e, rse);
            rse += 1;
        }
        encBlock(&e, 0, vals[i] - 128);
    }
    encEnd(&e);
    return e.pos;
}

// --- tests -------------------------------------------------------------------

pub fn main() void {
    var ar = std.arena.init(g_small[0..]);
    var scratch = std.arena.init(g_scratch[0..]);

    // grayscale 8x8
    const gray8_vals = [_]i32{100};
    var n = buildGray(g_buf[0..], 8, 8, gray8_vals[0..], 1);
    const im_gray = jpeg.decode(g_buf[0..n], &ar, &scratch, MAX_PIXELS) catch @panic("gray8");
    ckFlat("gray8", im_gray, 8, 8, 100);
    dump("gray8", im_gray);
    std.arena.reset(&ar);
    std.arena.reset(&scratch);

    // grayscale 16x8 with a nonzero DC difference
    const gray_diff_vals = [_]i32{ 40, 200 };
    n = buildGray(g_buf[0..], 16, 8, gray_diff_vals[0..], 1);
    const im_diff = jpeg.decode(g_buf[0..n], &ar, &scratch, MAX_PIXELS) catch @panic("gray diff");
    ckHalves("gray diff", im_diff, 40, 200);
    dump("gray diff", im_diff);
    std.arena.reset(&ar);
    std.arena.reset(&scratch);

    // 8x8 grayscale with one AC coefficient at zigzag k=1 (DC=0, AC=8):
    // exercises AC Huffman decode, AC dequant folding and the full IDCT.
    {
        var e = initEnc(g_buf[0..]);
        const hs = [1]u8{1};
        const vs = [1]u8{1};
        encHeaders(&e, 8, 8, 1, hs[0..], vs[0..], -1, 1, 0);
        encBlockAc(&e, 0, 0, 8);
        encEnd(&e);
        const im_ac = jpeg.decode(g_buf[0..e.pos], &ar, &scratch, MAX_PIXELS) catch @panic("ac coeff");
        ck(im_ac.w == 8 and im_ac.h == 8, "ac coeff dims");
        ck(!(im_ac.pixels[0] == 128 and im_ac.pixels[4] == 128
            and im_ac.pixels[8] == 128 and im_ac.pixels[12] == 128), "ac coeff varies");
        dump("ac coeff", im_ac);
        std.arena.reset(&ar);
        std.arena.reset(&scratch);
    }

    // 4:4:4 RGB via Adobe APP14 transform 0
    {
        var e = initEnc(g_buf[0..]);
        const hs = [3]u8{ 1, 1, 1 };
        const vs = [3]u8{ 1, 1, 1 };
        encHeaders(&e, 16, 16, 3, hs[0..], vs[0..], 0, 1, 0);
        const rv = [4]i32{ 10, 40, 70, 100 };
        const gv = [4]i32{ 20, 50, 80, 110 };
        const bv = [4]i32{ 30, 60, 90, 120 };
        var q: usize = 0;
        while (q < 4) : (q += 1) {
            encBlock(&e, 0, rv[q] - 128);
            encBlock(&e, 1, gv[q] - 128);
            encBlock(&e, 2, bv[q] - 128);
        }
        encEnd(&e);
        const im_rgb = jpeg.decode(g_buf[0..e.pos], &ar, &scratch, MAX_PIXELS) catch @panic("444 rgb");
        ck(im_rgb.w == 16 and im_rgb.h == 16, "444 rgb dims");
        const ar_base: usize = @ptrToInt(ar.data);
        const rgb_ptr: usize = @ptrToInt(im_rgb.pixels.ptr);
        ck(rgb_ptr >= ar_base and rgb_ptr < ar_base + ar.capacity, "444 output in arena");
        ck(scratch.used > 0, "444 planes in scratch");
        ck(ar.used == @intCast(usize, 16 * 16 * 4), "444 only final in arena");
        q = 0;
        while (q < 4) : (q += 1) {
            ckQuadRgb("444 rgb", im_rgb, q, @intCast(u8, rv[q]),
                @intCast(u8, gv[q]), @intCast(u8, bv[q]));
        }
        dump("444 rgb", im_rgb);
        std.arena.reset(&ar);
        std.arena.reset(&scratch);
        ck(scratch.used == 0, "444 scratch reset");
    }

    // 4:2:2 YCbCr, neutral chroma, luma halves
    {
        var e = initEnc(g_buf[0..]);
        const hs = [3]u8{ 2, 1, 1 };
        const vs = [3]u8{ 1, 1, 1 };
        encHeaders(&e, 16, 16, 3, hs[0..], vs[0..], 1, 1, 0);
        var my: i32 = 0;
        while (my < 2) : (my += 1) {
            encBlock(&e, 0, 30 - 128);
            encBlock(&e, 0, 220 - 128);
            encBlock(&e, 1, 0);
            encBlock(&e, 2, 0);
        }
        encEnd(&e);
        const im_422 = jpeg.decode(g_buf[0..e.pos], &ar, &scratch, MAX_PIXELS) catch @panic("422");
        ckHalves("422", im_422, 30, 220);
        dump("422", im_422);
        std.arena.reset(&ar);
        std.arena.reset(&scratch);
    }

    // 4:2:0 YCbCr, neutral chroma, luma quadrants
    {
        var e = initEnc(g_buf[0..]);
        const hs = [3]u8{ 2, 1, 1 };
        const vs = [3]u8{ 2, 1, 1 };
        encHeaders(&e, 16, 16, 3, hs[0..], vs[0..], 1, 1, 0);
        encBlock(&e, 0, 20 - 128);
        encBlock(&e, 0, 60 - 128);
        encBlock(&e, 0, 100 - 128);
        encBlock(&e, 0, 140 - 128);
        encBlock(&e, 1, 0);
        encBlock(&e, 2, 0);
        encEnd(&e);
        const im_420 = jpeg.decode(g_buf[0..e.pos], &ar, &scratch, MAX_PIXELS) catch @panic("420");
        ckQuad("420", im_420, 20, 60, 100, 140);
        const ar_base: usize = @ptrToInt(ar.data);
        const rgb_ptr: usize = @ptrToInt(im_420.pixels.ptr);
        ck(rgb_ptr >= ar_base and rgb_ptr < ar_base + ar.capacity, "420 output in arena");
        ck(scratch.used > 0, "420 planes in scratch");
        ck(ar.used == @intCast(usize, 16 * 16 * 4), "420 only final in arena");
        dump("420", im_420);
        std.arena.reset(&ar);
        std.arena.reset(&scratch);
        ck(scratch.used == 0, "420 scratch reset");
    }

    // restart markers (DRI=1) on a 16x8 grayscale image
    const restart_vals = [_]i32{ 50, 150 };
    n = buildGrayRestart(g_buf[0..], 16, 8, restart_vals[0..], 1);
    const im_rst = jpeg.decode(g_buf[0..n], &ar, &scratch, MAX_PIXELS) catch @panic("restart");
    ckHalves("restart", im_rst, 50, 150);
    dump("restart", im_rst);
    std.arena.reset(&ar);
    std.arena.reset(&scratch);

    // 4,000,000 pixels accepted (2000x2000 grayscale, all DC 128)
    {
        var ce = initEnc(g_cap_src[0..]);
        const hs = [1]u8{1};
        const vs = [1]u8{1};
        encHeaders(&ce, 2000, 2000, 1, hs[0..], vs[0..], -1, 1, 0);
        var my: i32 = 0;
        while (my < 250) : (my += 1) {
            var mx: i32 = 0;
            while (mx < 250) : (mx += 1) encBlock(&ce, 0, 0);
        }
        encEnd(&ce);
        var big_ar = std.arena.init(g_cap_arena[0..]);
        const im_big = jpeg.decode(g_cap_src[0..ce.pos], &big_ar, &scratch, MAX_PIXELS) catch @panic("cap accept");
        ck(im_big.w == 2000 and im_big.h == 2000 and im_big.stride == 8000, "cap dims");
        ck(big_ar.used == @intCast(usize, 2000 * 2000 * 4), "cap final in arena");
        ck(scratch.used == @intCast(usize, 2000 * 2000), "cap plane in scratch");
        dumpCap("cap 4000000", im_big);
        std.arena.reset(&scratch);
    }

    // 4,002,000 pixels -> TooLarge from the SOF header
    {
        var e = initEnc(g_buf[0..]);
        const hs = [1]u8{1};
        const vs = [1]u8{1};
        encHeaders(&e, 2001, 2000, 1, hs[0..], vs[0..], -1, 1, 0);
        encEnd(&e);
        expectError("cap 4002000", g_buf[0..e.pos], &ar, &scratch, error.TooLarge);
        std.arena.reset(&scratch);
    }

    // EXIF orientation 1-8 on a 16x16 four-quadrant grayscale image
    {
        const quad_vals = [_]i32{ 20, 60, 100, 140 };
        var o: i32 = 1;
        while (o <= 8) : (o += 1) {
            var label: []const u8 = "orient 1";
            if (o == 2) label = "orient 2";
            if (o == 3) label = "orient 3";
            if (o == 4) label = "orient 4";
            if (o == 5) label = "orient 5";
            if (o == 6) label = "orient 6";
            if (o == 7) label = "orient 7";
            if (o == 8) label = "orient 8";
            n = buildGray(g_buf[0..], 16, 16, quad_vals[0..], o);
            const im = jpeg.decode(g_buf[0..n], &ar, &scratch, MAX_PIXELS) catch @panic(label);
            if (o == 1) ckQuad(label, im, 20, 60, 100, 140);
            if (o == 2) ckQuad(label, im, 60, 20, 140, 100);
            if (o == 3) ckQuad(label, im, 140, 100, 60, 20);
            if (o == 4) ckQuad(label, im, 100, 140, 20, 60);
            if (o == 5) ckQuad(label, im, 20, 100, 60, 140);
            if (o == 6) ckQuad(label, im, 100, 20, 140, 60);
            if (o == 7) ckQuad(label, im, 140, 60, 100, 20);
            if (o == 8) ckQuad(label, im, 60, 140, 20, 100);
            if (o == 3 or o == 5 or o == 7) {
                ck(scratch.used > 0, "orient planes in scratch");
                ck(ar.used == @intCast(usize, 16 * 16 * 4), "orient no second image");
            }
            dump(label, im);
            std.arena.reset(&ar);
            std.arena.reset(&scratch);
        }
    }

    // EXIF orientation 6 on a non-square 16x8 image swaps the output dimensions
    {
        const wide_vals = [_]i32{ 30, 210 };
        n = buildGray(g_buf[0..], 16, 8, wide_vals[0..], 6);
        const im = jpeg.decode(g_buf[0..n], &ar, &scratch, MAX_PIXELS) catch @panic("orient6 wide");
        ck(im.w == 8 and im.h == 16, "orient6 wide dims");
        var y: i32 = 0;
        while (y < 16) : (y += 1) {
            const g: u8 = if (y < 8) 30 else 210;
            var x: i32 = 0;
            while (x < 8) : (x += 1) {
                const off: usize = @intCast(usize,
                    @intCast(i64, y) * @intCast(i64, im.stride) + @intCast(i64, x) * 4);
                ck(im.pixels[off] == g and im.pixels[off + 1] == g
                    and im.pixels[off + 2] == g and im.pixels[off + 3] == 255,
                    "orient6 wide");
            }
        }
        dump("orient6 wide", im);
        std.arena.reset(&ar);
        std.arena.reset(&scratch);
    }

    std.io.write("jpeg decode ok\n");
}
