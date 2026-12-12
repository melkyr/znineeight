// stdlib_jpeg_scale_xmod — STDLIB std_jpeg scaled-decode GREEN fixture.
//
// Contract: `jpegDimensions(src)` returns the source SOF dimensions without a
// pixel decode, and `decodeScaled(src, arena, scratch, max_px, scale)` decodes
// baseline JPEG at a reduced 1/2, 1/4, or 1/8 IDCT with scaled chroma
// upsampling. `max_px` caps the scaled output (not the source). `decode` is
// `decodeScaled(..., .full)`.
//
// Every JPEG is generated in-fixture by a small baseline encoder (one all-8
// DQT, a 12-symbol 4-bit DC Huffman table, a two-symbol AC table, DC-only or
// one-AC blocks, optional DRI restart markers). Images are smooth block-DC
// gradients so the reduced output tracks a full decode followed by
// `std_image.boxDownscale` within the pinned tolerance table:
//   scale 1/2 max channel delta 8, 1/4 max 12, 1/8 max 20; mean delta <= 3.
//
// GREEN (contract): deterministic byte-exact stdout with RUNRC=0, ending in
// `jpeg scale ok`.
const std = @import("std");
const jpeg = @import("std_jpeg.zig");
const image = @import("std_image.zig");

const MAX_PIXELS: i32 = 4000000;

var g_src: [200000]u8 = undefined;
var g_big_src: [400000]u8 = undefined;

var g_arena: [1048576]u8 = undefined;
var g_scratch: [1048576]u8 = undefined;
var g_down: [1048576]u8 = undefined;
var g_sarena: [4194304]u8 = undefined;
var g_sscratch: [2097152]u8 = undefined;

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

fn ceilDiv(n: i32, d: i32) i32 {
    return @intCast(i32, (@intCast(i64, n) + @intCast(i64, d) - 1) / @intCast(i64, d));
}

fn hasRestart(src: []const u8) bool {
    var i: usize = 0;
    while (i + 1 < src.len) : (i += 1) {
        if (src[i] == 0xFF and src[i + 1] >= 0xD0 and src[i + 1] <= 0xD7) {
            return true;
        }
    }
    return false;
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

fn absi(v: i64) i64 {
    if (v < 0) return -v;
    return v;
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
    vs: []const u8, adobe: i32, restart: i32) void {
    e.ncomp = ncomp;
    e.pred[0] = 0;
    e.pred[1] = 0;
    e.pred[2] = 0;
    putU8(e, 0xFF);
    putU8(e, 0xD8);
    if (adobe >= 0) {
        const lp = beginMarker(e, 0xEE);
        putU8(e, 'A');
        putU8(e, 'd');
        putU8(e, 'o');
        putU8(e, 'b');
        putU8(e, 'e');
        putU16BE(e, 100);
        putU16BE(e, 0);
        putU16BE(e, 0);
        putU8(e, @intCast(u8, adobe));
        endMarker(e, lp);
    }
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

fn blockVal444(mx: i32, my: i32, c: i32) i32 {
    const v = (mx * 3 + my * 2 + c * 5) % 40;
    return v - 20;
}

fn lumaVal420(bx: i32, by: i32) i32 {
    const v = (bx + by) % 8;
    return v - 4;
}

fn build444(out: []u8, w: i32, h: i32, restart: i32, with_ac: bool) usize {
    var e = initEnc(out);
    const hs = [3]u8{ 1, 1, 1 };
    const vs = [3]u8{ 1, 1, 1 };
    encHeaders(&e, w, h, 3, hs[0..], vs[0..], 0, restart);
    const mc = ceilDiv(w, 8);
    const mr = ceilDiv(h, 8);
    var my: i32 = 0;
    var mcu: i32 = 0;
    while (my < mr) : (my += 1) {
        var mx: i32 = 0;
        while (mx < mc) : (mx += 1) {
            if (restart > 0 and mcu > 0 and mcu % restart == 0) {
                encRestart(&e, @intCast(u8, (mcu / restart - 1) & 7));
            }
            if (with_ac) {
                encBlockAc(&e, 0, blockVal444(mx, my, 0), 1);
                encBlockAc(&e, 1, blockVal444(mx, my, 1), 1);
                encBlockAc(&e, 2, blockVal444(mx, my, 2), 1);
            } else {
                encBlock(&e, 0, blockVal444(mx, my, 0));
                encBlock(&e, 1, blockVal444(mx, my, 1));
                encBlock(&e, 2, blockVal444(mx, my, 2));
            }
            mcu += 1;
        }
    }
    encEnd(&e);
    return e.pos;
}

fn build420(out: []u8, w: i32, h: i32, restart: i32) usize {
    var e = initEnc(out);
    const hs = [3]u8{ 2, 1, 1 };
    const vs = [3]u8{ 2, 1, 1 };
    encHeaders(&e, w, h, 3, hs[0..], vs[0..], 1, restart);
    const mc = ceilDiv(w, 16);
    const mr = ceilDiv(h, 16);
    var my: i32 = 0;
    var mcu: i32 = 0;
    while (my < mr) : (my += 1) {
        var mx: i32 = 0;
        while (mx < mc) : (mx += 1) {
            if (restart > 0 and mcu > 0 and mcu % restart == 0) {
                encRestart(&e, @intCast(u8, (mcu / restart - 1) & 7));
            }
            var vy: i32 = 0;
            while (vy < 2) : (vy += 1) {
                var hx: i32 = 0;
                while (hx < 2) : (hx += 1) {
                    encBlock(&e, 0, lumaVal420(mx * 2 + hx, my * 2 + vy));
                }
            }
            encBlock(&e, 1, 0);
            encBlock(&e, 2, 0);
            mcu += 1;
        }
    }
    encEnd(&e);
    return e.pos;
}

fn buildGray(out: []u8, w: i32, h: i32) usize {
    var e = initEnc(out);
    const hs = [1]u8{1};
    const vs = [1]u8{1};
    encHeaders(&e, w, h, 1, hs[0..], vs[0..], -1, 0);
    const bx = ceilDiv(w, 8);
    const by = ceilDiv(h, 8);
    var y: i32 = 0;
    while (y < by) : (y += 1) {
        var x: i32 = 0;
        while (x < bx) : (x += 1) encBlock(&e, 0, 0);
    }
    encEnd(&e);
    return e.pos;
}

// --- scale comparison --------------------------------------------------------

fn checkScale(label: []const u8, src: []const u8, sw: i32, sh: i32,
    sc: jpeg.JpegScale, tol: i64) void {
    var fa = std.arena.init(g_arena[0..]);
    var fs = std.arena.init(g_scratch[0..]);
    const full = jpeg.decode(src, &fa, &fs, MAX_PIXELS) catch @panic(label);
    var da = std.arena.init(g_down[0..]);
    const down = image.boxDownscale(full, sw, sh, &da) catch @panic(label);

    var sa = std.arena.init(g_sarena[0..]);
    var ss = std.arena.init(g_sscratch[0..]);
    const got = jpeg.decodeScaled(src, &sa, &ss, MAX_PIXELS, sc) catch @panic(label);

    ck(got.w == sw and got.h == sh, label);
    ck(got.stride == @intCast(usize, @intCast(i64, sw) * 4), label);
    ck(down.w == sw and down.h == sh, label);

    var maxd: i64 = 0;
    var sum: i64 = 0;
    var count: i64 = 0;
    var y: i32 = 0;
    while (y < sh) : (y += 1) {
        var x: i32 = 0;
        while (x < sw) : (x += 1) {
            const o: usize = @intCast(usize,
                @intCast(i64, y) * @intCast(i64, got.stride) + @intCast(i64, x) * 4);
            ck(got.pixels[o + 3] == 255, label);
            var c: usize = 0;
            while (c < 3) : (c += 1) {
                const d = absi(@intCast(i64, got.pixels[o + c])
                    - @intCast(i64, down.pixels[o + c]));
                if (d > maxd) maxd = d;
                sum += d;
                count += 1;
            }
        }
    }
    ck(maxd <= tol, label);
    ck(sum <= count * 3, label);

    const mean100: i64 = (sum * 100) / count;
    std.io.write(label);
    std.io.write(" ");
    std.io.printInt(got.w);
    std.io.write("x");
    std.io.printInt(got.h);
    std.io.write(" max ");
    std.io.printInt(@intCast(i32, maxd));
    std.io.write(" mean_x100 ");
    std.io.printInt(@intCast(i32, mean100));
    std.io.write("\n");
}

fn checkBig(src: []const u8) void {
    const dim = jpeg.jpegDimensions(src) catch @panic("big dims");
    ck(dim.w == 4000 and dim.h == 3000, "big dims");
    std.io.write("big dims ");
    std.io.printInt(dim.w);
    std.io.write("x");
    std.io.printInt(dim.h);
    std.io.write("\n");

    var sa = std.arena.init(g_sarena[0..]);
    var ss = std.arena.init(g_sscratch[0..]);
    const got = jpeg.decodeScaled(src, &sa, &ss, 2000000, .quarter)
        catch @panic("big quarter");
    ck(got.w == 1000 and got.h == 750, "big quarter dims");
    ck(got.stride == 4000, "big quarter stride");
    ck(got.pixels[3] == 255, "big quarter alpha");
    const last: usize = @intCast(usize,
        (@intCast(i64, got.h) - 1) * @intCast(i64, got.stride)
            + (@intCast(i64, got.w) - 1) * 4);
    ck(got.pixels[last + 3] == 255, "big quarter last alpha");
    std.io.write("big quarter ");
    std.io.printInt(got.w);
    std.io.write("x");
    std.io.printInt(got.h);
    std.io.write(" p0 ");
    writeHex2(got.pixels[0]);
    writeHex2(got.pixels[1]);
    writeHex2(got.pixels[2]);
    writeHex2(got.pixels[3]);
    std.io.write("\n");

    var ca = std.arena.init(g_sarena[0..]);
    var cs = std.arena.init(g_sscratch[0..]);
    const over = jpeg.decodeScaled(src, &ca, &cs, 500000, .quarter) catch |e| {
        ck(e == error.TooLarge, "big quarter cap");
        std.io.write("big quarter cap ");
        std.io.write(errorName(e));
        std.io.write("\n");
        checkBigFullCap(src);
        return;
    };
    _ = over;
    ck(false, "big quarter cap");
}

fn checkBigFullCap(src: []const u8) void {
    var fa = std.arena.init(g_arena[0..]);
    var fs = std.arena.init(g_scratch[0..]);
    const full = jpeg.decodeScaled(src, &fa, &fs, 2000000, .full) catch |e| {
        ck(e == error.TooLarge, "big full cap");
        std.io.write("big full cap ");
        std.io.write(errorName(e));
        std.io.write("\n");
        return;
    };
    _ = full;
    ck(false, "big full cap");
}

pub fn main() void {
    // 16x16 4:4:4 RGB (Adobe transform 0), one AC coefficient per block.
    {
        const n = build444(g_src[0..], 16, 16, 0, true);
        const src = g_src[0..n];
        checkScale("444-16 full", src, 16, 16, .full, 0);
        checkScale("444-16 half", src, 8, 8, .half, 8);
        checkScale("444-16 quarter", src, 4, 4, .quarter, 12);
        checkScale("444-16 eighth", src, 2, 2, .eighth, 20);
    }

    // 16x16 4:2:0 YCbCr, neutral chroma.
    {
        const n = build420(g_src[0..], 16, 16, 0);
        const src = g_src[0..n];
        checkScale("420-16 full", src, 16, 16, .full, 0);
        checkScale("420-16 half", src, 8, 8, .half, 8);
        checkScale("420-16 quarter", src, 4, 4, .quarter, 12);
        checkScale("420-16 eighth", src, 2, 2, .eighth, 20);
    }

    // 17x17 4:4:4 RGB: ceil dimensions 9x9, 5x5, 3x3.
    {
        const n = build444(g_src[0..], 17, 17, 0, false);
        const src = g_src[0..n];
        checkScale("444-17 half", src, 9, 9, .half, 8);
        checkScale("444-17 quarter", src, 5, 5, .quarter, 12);
        checkScale("444-17 eighth", src, 3, 3, .eighth, 20);
    }

    // 17x17 4:2:0 YCbCr: ceil dimensions 9x9, 5x5, 3x3.
    {
        const n = build420(g_src[0..], 17, 17, 0);
        const src = g_src[0..n];
        checkScale("420-17 half", src, 9, 9, .half, 8);
        checkScale("420-17 quarter", src, 5, 5, .quarter, 12);
        checkScale("420-17 eighth", src, 3, 3, .eighth, 20);
    }

    // 32x32 4:2:0 (four MCUs) with DRI=1: three real RST markers between MCUs.
    {
        const n = build420(g_src[0..], 32, 32, 1);
        const src = g_src[0..n];
        ck(hasRestart(src), "420-32-rst has RST");
        checkScale("420-32-rst half", src, 16, 16, .half, 8);
        checkScale("420-32-rst quarter", src, 8, 8, .quarter, 12);
        checkScale("420-32-rst eighth", src, 4, 4, .eighth, 20);
    }

    // 4000x3000 grayscale: dimensions without a full decode, and a 1/4
    // decode that fits 2,000,000 output pixels while the source exceeds it.
    {
        const n = buildGray(g_big_src[0..], 4000, 3000);
        checkBig(g_big_src[0..n]);
    }

    std.io.write("jpeg scale ok\n");
}
