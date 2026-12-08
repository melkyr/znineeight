// std_jpeg.zig — Z98 std lib: baseline JPEG decoder (design §6, §7.5).
//
// Contract: `decode(src, arena, scratch, max_pixels) JpegError!Image`. Decodes
// baseline sequential DCT (SOF0; SOF1 accepted) to canonical top-down tightly
// packed RGBA8 (stride = w*4). `decode` is `decodeScaled(..., .full)`; the
// additive `decodeScaled` runs a 1/2, 1/4, or 1/8 reduced IDCT with scaled
// chroma upsampling and caps the scaled output (not the source) with `max_px`.
// `jpegDimensions` reads the SOF dimensions without decoding pixels.
// Progressive (SOF2) and arithmetic (SOF9 and the
// other arithmetic/lossless SOF markers) are `Unsupported`; so are non-8-bit
// sample precision and CMYK/YCCK four-component streams.
//
// Supported colour layouts: grayscale, 4:4:4, 4:2:2, 4:2:0 (and other uniform
// sampling factors up to 4 where the ratios divide). Huffman decoding uses a
// 9-bit lookahead table with a canonical fallback and a 32-bit bit buffer.
// Dequantization is folded into an integer AAN (AA&N / jidctfst) separable
// IDCT. Chroma upsampling is merged with the YCbCr->RGB (or Adobe RGB) colour
// transform using nearest-sample replication; range is clamped to 0..255.
// DRI restart markers reset the DC predictors; Adobe APP14 transform 0 is RGB
// and transform 1 is YCbCr. EXIF APP1 orientation 1-8 is parsed from IFD0 tag
// 0x0112 and applied while writing the final image, preserving the existing
// dihedral map and pixel values without a second full RGBA image.
//
// Component planes and MCU/row buffers are allocated from the caller-owned
// `scratch`; only the final RGBA8 image comes from `arena`. `w*h > max_pixels`
// is `TooLarge` before any plane allocation. There is no hidden heap. Pixel
// arithmetic is i64 inside the IDCT, so `-fsafe` cannot trap on u8 overflow.

const std = @import("std");
const std_image = @import("std_image.zig");

const Arena = std.arena.Arena;
const Image = std_image.Image;

pub const JpegError = error{ BadHeader, BadHuffman, BadCoefficient, Unsupported, TooLarge, OutOfMemory };

pub const JpegScale = enum(u8) { full = 1, half = 2, quarter = 4, eighth = 8 };

// Natural (row-major) index for each zigzag position.
const ZIGZAG = [64]u8{
    0,  1,  8,  16, 9,  2,  3,  10, 17, 24, 32, 25, 18, 11, 4,  5,
    12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6,  7,  14, 21, 28,
    35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51,
    58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63,
};

// AA&N scale factors (jidctmgr.c aanscales), scaled by 1<<14. Folding these
// into the quantization table is what makes the IFAST/AA&N IDCT exact.
const AANSCALE = [64]i32{
    16384, 22725, 21407, 19266, 16384, 12873, 8867,  4520,
    22725, 31521, 29692, 26722, 22725, 17855, 12299, 6270,
    21407, 29692, 27969, 25172, 21407, 16819, 11585, 5906,
    19266, 26722, 25172, 22654, 19266, 15137, 10426, 5315,
    16384, 22725, 21407, 19266, 16384, 12873, 8867,  4520,
    12873, 17855, 16819, 15137, 12873, 10114, 6967,  3552,
    8867,  12299, 11585, 10426, 8867,  6967,  4799,  2446,
    4520,  6270,  5906,  5315,  4520,  3552,  2446,  1247,
};

const Quant = struct {
    valid: bool,
    val: [64]i32,
};

const Huff = struct {
    valid: bool,
    total: usize,
    bits: [17]u8,
    vals: [256]u8,
    mincode: [17]i32,
    maxcode: [17]i32,
    valptr: [17]i32,
    look: [512]u16,
};

const Comp = struct {
    id: u8,
    h: i32,
    v: i32,
    tq: usize,
    td: usize,
    ta: usize,
    pw: i32,
    ph: i32,
    plane: []u8,
    pred: i32,
    covered: bool,
};

const Decoder = struct {
    src: []const u8,
    pos: usize,
    arena: *Arena,
    scratch: *Arena,
    max_pixels: i32,
    scale: i32,
    s: i32,
    w: i32,
    h: i32,
    ncomp: i32,
    comps: [3]Comp,
    max_h: i32,
    max_v: i32,
    mcu_cols: i32,
    mcu_rows: i32,
    qt: [4]Quant,
    dc: [4]Huff,
    ac: [4]Huff,
    restart_interval: i32,
    adobe: i32,
    orientation: i32,
    have_sof: bool,
    scan_ns: i32,
    scan_idx: [4]usize,
};

fn getU16(src: []const u8, off: usize) u16 {
    return (@intCast(u16, src[off]) << 8) | @intCast(u16, src[off + 1]);
}

fn getU32(src: []const u8, off: usize) u32 {
    var v: u32 = @intCast(u32, src[off]) << 24;
    v = v | (@intCast(u32, src[off + 1]) << 16);
    v = v | (@intCast(u32, src[off + 2]) << 8);
    v = v | @intCast(u32, src[off + 3]);
    return v;
}

fn rd16(p: []const u8, off: usize, little: bool) u16 {
    if (little) {
        return @intCast(u16, p[off]) | (@intCast(u16, p[off + 1]) << 8);
    }
    return (@intCast(u16, p[off]) << 8) | @intCast(u16, p[off + 1]);
}

fn rd32(p: []const u8, off: usize, little: bool) u32 {
    if (little) {
        var v: u32 = @intCast(u32, p[off + 3]) << 24;
        v = v | (@intCast(u32, p[off + 2]) << 16);
        v = v | (@intCast(u32, p[off + 1]) << 8);
        v = v | @intCast(u32, p[off]);
        return v;
    }
    return getU32(p, off);
}

fn clamp8(v: i64) u8 {
    if (v < 0) return 0;
    if (v > 255) return 255;
    return @intCast(u8, v);
}

fn scaledDim(n: i32, scale: i32) i32 {
    return @intCast(i32, (@intCast(i64, n) + @intCast(i64, scale) - 1)
        / @intCast(i64, scale));
}

// --- entropy bit reader ------------------------------------------------------

const BitReader = struct {
    src: []const u8,
    pos: usize,
    buf: u32,
    cnt: u8,
    marker: bool,
    eof: bool,
};

fn readEntropyByte(br: *BitReader) i32 {
    if (br.pos >= br.src.len) {
        br.eof = true;
        return -1;
    }
    const c = br.src[br.pos];
    br.pos += 1;
    if (c == 0xFF) {
        if (br.pos >= br.src.len) {
            br.eof = true;
            return -1;
        }
        const d = br.src[br.pos];
        if (d == 0x00) {
            br.pos += 1;
            return 255;
        }
        br.marker = true;
        br.pos -= 1;
        return -1;
    }
    return @intCast(i32, c);
}

fn fillTo(br: *BitReader, target: u8) void {
    while (br.cnt < target) {
        const b = readEntropyByte(br);
        if (b < 0) break;
        br.buf = (br.buf << 8) | @intCast(u32, b);
        br.cnt += 8;
    }
}

fn bitMask(n: u8) u32 {
    var one: u32 = 1;
    return (one << @intCast(u32, n)) - 1;
}

fn peekBits(br: *BitReader, n: u8) u32 {
    const sh: u8 = br.cnt - n;
    return (br.buf >> @intCast(u32, sh)) & bitMask(n);
}

fn dropBits(br: *BitReader, n: u8) void {
    br.cnt -= n;
    if (br.cnt == 0) {
        br.buf = 0;
    } else {
        br.buf = br.buf & bitMask(br.cnt);
    }
}

fn readBit(br: *BitReader) JpegError!u32 {
    if (br.cnt == 0) fillTo(br, 1);
    if (br.cnt == 0) return error.BadHuffman;
    const v = peekBits(br, 1);
    dropBits(br, 1);
    return v;
}

fn buildHuff(h: *Huff, bits: [17]u8, vals: []const u8) JpegError!void {
    var l: usize = 0;
    while (l <= 16) : (l += 1) h.bits[l] = bits[l];
    var total: usize = 0;
    l = 1;
    while (l <= 16) : (l += 1) total += @intCast(usize, bits[l]);
    if (total == 0 or total > 256 or total > vals.len) return error.BadHuffman;
    h.total = total;
    var i: usize = 0;
    while (i < total) : (i += 1) h.vals[i] = vals[i];

    var code: i32 = 0;
    var k: i32 = 0;
    l = 1;
    while (l <= 16) : (l += 1) {
        const nb: i32 = @intCast(i32, bits[l]);
        const space: i32 = @intCast(i32, @intCast(u32, 1) << @intCast(u32, l));
        if (code < 0 or code + nb > space) return error.BadHuffman;
        h.valptr[l] = k;
        h.mincode[l] = code;
        code += nb;
        if (nb == 0) h.maxcode[l] = -1 else h.maxcode[l] = code - 1;
        k += nb;
        code = code << 1;
    }
    if (k > 256) return error.BadHuffman;

    i = 0;
    while (i < 512) : (i += 1) h.look[i] = 0;
    code = 0;
    k = 0;
    l = 1;
    while (l <= 16) : (l += 1) {
        const nb: i32 = @intCast(i32, bits[l]);
        if (l <= 9 and nb != 0) {
            const shift: u8 = @intCast(u8, 9 - @intCast(i32, l));
            const count: usize = @intCast(usize, @intCast(u32, 1) << @intCast(u32, shift));
            var j: i32 = 0;
            while (j < nb) : (j += 1) {
                const sym: u8 = h.vals[@intCast(usize, k + j)];
                const c: i32 = code + j;
                const start: usize = @intCast(usize, c << @intCast(u32, shift));
                if (start > 512 or count > 512 - start) return error.BadHuffman;
                var t: usize = 0;
                while (t < count) : (t += 1) {
                    h.look[start + t] = (@intCast(u16, l) << 8) | @intCast(u16, sym);
                }
            }
        }
        code = (code + nb) << 1;
        k += nb;
    }
    h.valid = true;
}

fn huffDecode(br: *BitReader, h: *Huff) JpegError!u8 {
    if (!h.valid) return error.BadHeader;
    fillTo(br, 9);
    if (br.cnt >= 9) {
        const idx = peekBits(br, 9);
        const e = h.look[idx];
        if (e != 0) {
            const len: u8 = @intCast(u8, e >> 8);
            if (len <= br.cnt) {
                dropBits(br, len);
                return @intCast(u8, e & 255);
            }
        }
    }

    var code: i32 = 0;
    var l: u8 = 1;
    while (l <= 16) : (l += 1) {
        const bit = try readBit(br);
        code = (code << 1) | @intCast(i32, bit);
        const lu: usize = @intCast(usize, l);
        if (h.bits[lu] != 0 and code >= h.mincode[lu] and code <= h.maxcode[lu]) {
            const idx: i32 = h.valptr[lu] + code - h.mincode[lu];
            if (idx < 0 or idx >= @intCast(i32, h.total) or idx >= 256) {
                return error.BadHuffman;
            }
            return h.vals[@intCast(usize, idx)];
        }
    }
    return error.BadHuffman;
}

fn receiveExtend(br: *BitReader, n: u8) JpegError!i32 {
    if (n == 0) return 0;
    fillTo(br, n);
    if (br.cnt < n) return error.BadHuffman;
    const raw = peekBits(br, n);
    dropBits(br, n);
    const threshold: u32 = @intCast(u32, 1) << @intCast(u32, n - 1);
    if (raw < threshold) {
        const span: u32 = @intCast(u32, 1) << @intCast(u32, n);
        const v: i64 = @intCast(i64, raw) - @intCast(i64, span) + 1;
        return @intCast(i32, v);
    }
    return @intCast(i32, raw);
}

// --- integer AA&N inverse DCT (IJG jidctfst shape) ---------------------------

fn mult(x: i64, c: i64) i64 {
    return (x * c) >> 8;
}

fn setPix(plane: []u8, pw: i32, x: i32, y: i32, v: u8) void {
    const off: usize = @intCast(usize,
        @intCast(i64, y) * @intCast(i64, pw) + @intCast(i64, x));
    plane[off] = v;
}

fn idctBlock(data: []const i64, plane: []u8, pw: i32, x0: i32, y0: i32) void {
    var ws: [64]i64 = undefined;

    var c: usize = 0;
    while (c < 8) : (c += 1) {
        if (data[8 + c] == 0 and data[16 + c] == 0 and data[24 + c] == 0
            and data[32 + c] == 0 and data[40 + c] == 0 and data[48 + c] == 0
            and data[56 + c] == 0) {
            const dcval = data[c];
            var r: usize = 0;
            while (r < 8) : (r += 1) ws[r * 8 + c] = dcval;
        } else {
            const tmp0 = data[c];
            const tmp1 = data[16 + c];
            const tmp2 = data[32 + c];
            const tmp3 = data[48 + c];
            const tmp10 = tmp0 + tmp2;
            const tmp11 = tmp0 - tmp2;
            const tmp13 = tmp1 + tmp3;
            const tmp12 = mult(tmp1 - tmp3, 362) - tmp13;
            const e0 = tmp10 + tmp13;
            const e3 = tmp10 - tmp13;
            const e1 = tmp11 + tmp12;
            const e2 = tmp11 - tmp12;

            const t4 = data[8 + c];
            const t5 = data[24 + c];
            const t6 = data[40 + c];
            const t7 = data[56 + c];
            const z13 = t6 + t5;
            const z10 = t6 - t5;
            const z11 = t4 + t7;
            const z12 = t4 - t7;
            const o7 = z11 + z13;
            const o11 = mult(z11 - z13, 362);
            const z5 = mult(z10 + z12, 473);
            const o10 = mult(z12, 277) - z5;
            const o12 = mult(z10, -669) + z5;
            const o6 = o12 - o7;
            const o5 = o11 - o6;
            const o4 = o10 + o5;

            ws[0 + c] = e0 + o7;
            ws[56 + c] = e0 - o7;
            ws[8 + c] = e1 + o6;
            ws[48 + c] = e1 - o6;
            ws[16 + c] = e2 + o5;
            ws[40 + c] = e2 - o5;
            ws[32 + c] = e3 + o4;
            ws[24 + c] = e3 - o4;
        }
    }

    var r: usize = 0;
    while (r < 8) : (r += 1) {
        const base = r * 8;
        if (ws[base + 1] == 0 and ws[base + 2] == 0 and ws[base + 3] == 0
            and ws[base + 4] == 0 and ws[base + 5] == 0 and ws[base + 6] == 0
            and ws[base + 7] == 0) {
            const pv = clamp8((ws[base] >> 5) + 128);
            var x: i32 = 0;
            while (x < 8) : (x += 1) setPix(plane, pw, x0 + x, y0 + @intCast(i32, r), pv);
        } else {
            const tmp10 = ws[base] + ws[base + 4];
            const tmp11 = ws[base] - ws[base + 4];
            const tmp13 = ws[base + 2] + ws[base + 6];
            const tmp12 = mult(ws[base + 2] - ws[base + 6], 362) - tmp13;
            const e0 = tmp10 + tmp13;
            const e3 = tmp10 - tmp13;
            const e1 = tmp11 + tmp12;
            const e2 = tmp11 - tmp12;

            const z13 = ws[base + 5] + ws[base + 3];
            const z10 = ws[base + 5] - ws[base + 3];
            const z11 = ws[base + 1] + ws[base + 7];
            const z12 = ws[base + 1] - ws[base + 7];
            const o7 = z11 + z13;
            const o11 = mult(z11 - z13, 362);
            const z5 = mult(z10 + z12, 473);
            const o10 = mult(z12, 277) - z5;
            const o12 = mult(z10, -669) + z5;
            const o6 = o12 - o7;
            const o5 = o11 - o6;
            const o4 = o10 + o5;

            const yy: i32 = y0 + @intCast(i32, r);
            setPix(plane, pw, x0 + 0, yy, clamp8(((e0 + o7) >> 5) + 128));
            setPix(plane, pw, x0 + 7, yy, clamp8(((e0 - o7) >> 5) + 128));
            setPix(plane, pw, x0 + 1, yy, clamp8(((e1 + o6) >> 5) + 128));
            setPix(plane, pw, x0 + 6, yy, clamp8(((e1 - o6) >> 5) + 128));
            setPix(plane, pw, x0 + 2, yy, clamp8(((e2 + o5) >> 5) + 128));
            setPix(plane, pw, x0 + 5, yy, clamp8(((e2 - o5) >> 5) + 128));
            setPix(plane, pw, x0 + 4, yy, clamp8(((e3 + o4) >> 5) + 128));
            setPix(plane, pw, x0 + 3, yy, clamp8(((e3 - o4) >> 5) + 128));
        }
    }
}

// --- reduced (scaled) inverse DCT: IJG jidctred shape -----------------------
//
// Produce the 4x4, 2x2, or 1x1 averages of an 8x8 block directly from the raw
// dequantized coefficients (coef * quant) using the LL&M-derived reduced steps
// from IJG jidctred.c (CONST_BITS=13, PASS1_BITS=2). No full-size sample block
// is materialised. Final samples are level-shifted by +128 and clamped 0..255.

fn descaleN(x: i64, n: u32) i64 {
    if (n == 0) return x;
    const half: i64 = @intCast(i64, @intCast(u32, 1) << @intCast(u32, n - 1));
    return (x + half) >> @intCast(u32, n);
}

fn dcSample(ws0: i64) u8 {
    return clamp8(descaleN(ws0, 5) + 128);
}

fn idctBlock4x4(data: []const i64, plane: []u8, pw: i32, x0: i32, y0: i32) void {
    var ws: [32]i64 = undefined;
    var ctr: usize = 0;
    while (ctr < 8) : (ctr += 1) {
        if (ctr == 4) continue;
        if (data[8 + ctr] == 0 and data[16 + ctr] == 0 and data[24 + ctr] == 0
            and data[40 + ctr] == 0 and data[48 + ctr] == 0 and data[56 + ctr] == 0) {
            const dcval = data[ctr] << 2;
            ws[0 * 8 + ctr] = dcval;
            ws[1 * 8 + ctr] = dcval;
            ws[2 * 8 + ctr] = dcval;
            ws[3 * 8 + ctr] = dcval;
            continue;
        }
        var tmp0 = data[ctr] << 14;
        const z2 = data[16 + ctr];
        const z3 = data[48 + ctr];
        const tmp2 = z2 * 15137 + z3 * (-6270);
        const tmp10 = tmp0 + tmp2;
        const tmp12 = tmp0 - tmp2;
        const z1 = data[56 + ctr];
        const z5 = data[40 + ctr];
        const z3o = data[24 + ctr];
        const z4 = data[8 + ctr];
        tmp0 = z1 * (-1730) + z5 * 11893 + z3o * (-17799) + z4 * 8697;
        const tmp2o = z1 * (-4176) + z5 * (-4926) + z3o * 7373 + z4 * 20995;
        ws[0 * 8 + ctr] = descaleN(tmp10 + tmp2o, 12);
        ws[3 * 8 + ctr] = descaleN(tmp10 - tmp2o, 12);
        ws[1 * 8 + ctr] = descaleN(tmp12 + tmp0, 12);
        ws[2 * 8 + ctr] = descaleN(tmp12 - tmp0, 12);
    }
    var r: usize = 0;
    while (r < 4) : (r += 1) {
        const base = r * 8;
        if (ws[base + 1] == 0 and ws[base + 2] == 0 and ws[base + 3] == 0
            and ws[base + 5] == 0 and ws[base + 6] == 0 and ws[base + 7] == 0) {
            const dc = dcSample(ws[base]);
            const yy = y0 + @intCast(i32, r);
            setPix(plane, pw, x0 + 0, yy, dc);
            setPix(plane, pw, x0 + 1, yy, dc);
            setPix(plane, pw, x0 + 2, yy, dc);
            setPix(plane, pw, x0 + 3, yy, dc);
            continue;
        }
        const tmp0 = ws[base] << 14;
        const tmp2 = ws[base + 2] * 15137 + ws[base + 6] * (-6270);
        const tmp10 = tmp0 + tmp2;
        const tmp12 = tmp0 - tmp2;
        const z1 = ws[base + 7];
        const z2 = ws[base + 5];
        const z3 = ws[base + 3];
        const z4 = ws[base + 1];
        const o0 = z1 * (-1730) + z2 * 11893 + z3 * (-17799) + z4 * 8697;
        const o2 = z1 * (-4176) + z2 * (-4926) + z3 * 7373 + z4 * 20995;
        const yy = y0 + @intCast(i32, r);
        setPix(plane, pw, x0 + 0, yy, clamp8(descaleN(tmp10 + o2, 19) + 128));
        setPix(plane, pw, x0 + 3, yy, clamp8(descaleN(tmp10 - o2, 19) + 128));
        setPix(plane, pw, x0 + 1, yy, clamp8(descaleN(tmp12 + o0, 19) + 128));
        setPix(plane, pw, x0 + 2, yy, clamp8(descaleN(tmp12 - o0, 19) + 128));
    }
}

fn idctBlock2x2(data: []const i64, plane: []u8, pw: i32, x0: i32, y0: i32) void {
    var ws: [16]i64 = undefined;
    var ctr: usize = 0;
    while (ctr < 8) : (ctr += 1) {
        if (ctr == 2 or ctr == 4 or ctr == 6) continue;
        if (data[8 + ctr] == 0 and data[24 + ctr] == 0
            and data[40 + ctr] == 0 and data[56 + ctr] == 0) {
            const dcval = data[ctr] << 2;
            ws[0 * 8 + ctr] = dcval;
            ws[1 * 8 + ctr] = dcval;
            continue;
        }
        const tmp10 = data[ctr] << 15;
        var tmp0 = data[56 + ctr] * (-5906);
        tmp0 += data[40 + ctr] * 6967;
        tmp0 += data[24 + ctr] * (-10426);
        tmp0 += data[8 + ctr] * 29692;
        ws[0 * 8 + ctr] = descaleN(tmp10 + tmp0, 13);
        ws[1 * 8 + ctr] = descaleN(tmp10 - tmp0, 13);
    }
    var r: usize = 0;
    while (r < 2) : (r += 1) {
        const base = r * 8;
        if (ws[base + 1] == 0 and ws[base + 3] == 0
            and ws[base + 5] == 0 and ws[base + 7] == 0) {
            const dc = dcSample(ws[base]);
            const yy = y0 + @intCast(i32, r);
            setPix(plane, pw, x0 + 0, yy, dc);
            setPix(plane, pw, x0 + 1, yy, dc);
            continue;
        }
        const tmp10 = ws[base] << 15;
        var tmp0 = ws[base + 7] * (-5906);
        tmp0 += ws[base + 5] * 6967;
        tmp0 += ws[base + 3] * (-10426);
        tmp0 += ws[base + 1] * 29692;
        const yy = y0 + @intCast(i32, r);
        setPix(plane, pw, x0 + 0, yy, clamp8(descaleN(tmp10 + tmp0, 20) + 128));
        setPix(plane, pw, x0 + 1, yy, clamp8(descaleN(tmp10 - tmp0, 20) + 128));
    }
}

fn idctBlock1x1(data: []const i64, plane: []u8, pw: i32, x0: i32, y0: i32) void {
    setPix(plane, pw, x0, y0, clamp8(descaleN(data[0], 3) + 128));
}

// --- marker parsers ----------------------------------------------------------

fn parseDQT(d: *Decoder, p: []const u8) JpegError!void {
    var off: usize = 0;
    while (off < p.len) {
        if (off + 1 > p.len) return error.BadHeader;
        const pq_tq = p[off];
        off += 1;
        const pq: u8 = pq_tq >> 4;
        const tq: usize = @intCast(usize, pq_tq & 15);
        if (tq > 3 or pq > 1) return error.BadHeader;
        const need: usize = if (pq == 0) 64 else 128;
        if (off + need > p.len) return error.BadHeader;
        var i: usize = 0;
        while (i < 64) : (i += 1) {
            var v: i32 = 0;
            if (pq == 0) {
                v = @intCast(i32, p[off + i]);
            } else {
                v = @intCast(i32, getU16(p, off + i * 2));
            }
            const nat: usize = @intCast(usize, ZIGZAG[i]);
            d.qt[tq].val[nat] = v;
        }
        d.qt[tq].valid = true;
        off += need;
    }
}

fn parseDHT(d: *Decoder, p: []const u8) JpegError!void {
    var off: usize = 0;
    while (off < p.len) {
        if (off + 17 > p.len) return error.BadHeader;
        const tc_th = p[off];
        off += 1;
        const tc: u8 = tc_th >> 4;
        const th: usize = @intCast(usize, tc_th & 15);
        if (th > 3 or tc > 1) return error.BadHeader;
        var bits: [17]u8 = undefined;
        bits[0] = 0;
        var total: usize = 0;
        var i: usize = 1;
        while (i <= 16) : (i += 1) {
            bits[i] = p[off];
            total += @intCast(usize, p[off]);
            off += 1;
        }
        if (total == 0 or total > 256 or off + total > p.len) return error.BadHeader;
        if (tc == 0) {
            try buildHuff(&d.dc[th], bits, p[off .. off + total]);
        } else {
            try buildHuff(&d.ac[th], bits, p[off .. off + total]);
        }
        off += total;
    }
}

fn parseDRI(d: *Decoder, p: []const u8) JpegError!void {
    if (p.len < 2) return error.BadHeader;
    d.restart_interval = @intCast(i32, getU16(p, 0));
}

fn allocPlanes(d: *Decoder) JpegError!void {
    var ci: usize = 0;
    while (ci < @intCast(usize, d.ncomp)) : (ci += 1) {
        const comp = &d.comps[ci];
        const bx: i64 = @intCast(i64, d.mcu_cols) * @intCast(i64, comp.h);
        const by: i64 = @intCast(i64, d.mcu_rows) * @intCast(i64, comp.v);
        const pw: i64 = bx * @intCast(i64, d.s);
        const ph: i64 = by * @intCast(i64, d.s);
        if (pw <= 0 or ph <= 0) return error.BadHeader;
        const bytes: usize = @intCast(usize, pw * ph);
        const raw = std.arena.alloc(d.scratch, bytes) catch return error.OutOfMemory;
        comp.plane = raw[0..bytes];
        var z: usize = 0;
        while (z < bytes) : (z += 1) comp.plane[z] = 0;
        comp.pw = @intCast(i32, pw);
        comp.ph = @intCast(i32, ph);
    }
}

fn parseSOF(d: *Decoder, p: []const u8) JpegError!void {
    if (d.have_sof) return error.BadHeader;
    if (p.len < 6) return error.BadHeader;
    if (p[0] != 8) return error.Unsupported;
    const hgt: i32 = @intCast(i32, getU16(p, 1));
    const wid: i32 = @intCast(i32, getU16(p, 3));
    const nc: i32 = @intCast(i32, p[5]);
    if (wid == 0 or hgt == 0) return error.BadHeader;
    if (nc != 1 and nc != 3) return error.Unsupported;
    const need: usize = 6 + @intCast(usize, nc) * 3;
    if (p.len < need) return error.BadHeader;
    const npix: i64 = @intCast(i64, scaledDim(wid, d.scale))
        * @intCast(i64, scaledDim(hgt, d.scale));
    if (npix > @intCast(i64, d.max_pixels)) return error.TooLarge;

    d.max_h = 1;
    d.max_v = 1;
    var i: usize = 0;
    while (i < @intCast(usize, nc)) : (i += 1) {
        const off = 6 + i * 3;
        const id = p[off];
        const hv = p[off + 1];
        const tq = p[off + 2];
        const h: i32 = @intCast(i32, hv >> 4);
        const v: i32 = @intCast(i32, hv & 15);
        if (h < 1 or h > 4 or v < 1 or v > 4) return error.Unsupported;
        if (tq > 3) return error.BadHeader;
        const comp = &d.comps[i];
        comp.id = id;
        comp.h = h;
        comp.v = v;
        comp.tq = @intCast(usize, tq);
        comp.td = 0;
        comp.ta = 0;
        comp.pred = 0;
        comp.covered = false;
        if (h > d.max_h) d.max_h = h;
        if (v > d.max_v) d.max_v = v;
    }
    i = 0;
    while (i < @intCast(usize, nc)) : (i += 1) {
        const comp = &d.comps[i];
        if (d.max_h % comp.h != 0 or d.max_v % comp.v != 0) {
            return error.Unsupported;
        }
    }

    d.w = wid;
    d.h = hgt;
    d.ncomp = nc;
    const mh: i64 = @intCast(i64, d.max_h);
    const mv: i64 = @intCast(i64, d.max_v);
    d.mcu_cols = @intCast(i32, (@intCast(i64, wid) + 8 * mh - 1) / (8 * mh));
    d.mcu_rows = @intCast(i32, (@intCast(i64, hgt) + 8 * mv - 1) / (8 * mv));
    if (d.mcu_cols <= 0 or d.mcu_rows <= 0) return error.BadHeader;
    try allocPlanes(d);
    d.have_sof = true;
}

fn parseSOS(d: *Decoder, p: []const u8) JpegError!void {
    if (!d.have_sof) return error.BadHeader;
    if (p.len < 1) return error.BadHeader;
    const ns: i32 = @intCast(i32, p[0]);
    if (ns < 1 or ns > d.ncomp or ns > 4) return error.BadHeader;
    const need: usize = 1 + @intCast(usize, ns) * 2 + 3;
    if (p.len < need) return error.BadHeader;
    var i: usize = 0;
    while (i < @intCast(usize, ns)) : (i += 1) {
        const id = p[1 + i * 2];
        const tdta = p[2 + i * 2];
        const td: usize = @intCast(usize, tdta >> 4);
        const ta: usize = @intCast(usize, tdta & 15);
        if (td > 3 or ta > 3) return error.BadHeader;
        var found: bool = false;
        var ci: usize = 0;
        while (ci < @intCast(usize, d.ncomp)) : (ci += 1) {
            if (d.comps[ci].id == id) {
                d.comps[ci].td = td;
                d.comps[ci].ta = ta;
                d.scan_idx[i] = ci;
                found = true;
                break;
            }
        }
        if (!found) return error.BadHeader;
    }
    const ss = p[1 + @intCast(usize, ns) * 2];
    const se = p[2 + @intCast(usize, ns) * 2];
    const ahal = p[3 + @intCast(usize, ns) * 2];
    if (ss != 0 or se != 63 or ahal != 0) return error.Unsupported;
    d.scan_ns = ns;
}

fn parseExif(d: *Decoder, p: []const u8) void {
    if (p.len < 6) return;
    if (!(p[0] == 'E' and p[1] == 'x' and p[2] == 'i' and p[3] == 'f'
        and p[4] == 0 and p[5] == 0)) return;
    const t = p[6..];
    if (t.len < 8) return;
    var little: bool = true;
    if (t[0] == 'I' and t[1] == 'I') {
        little = true;
    } else if (t[0] == 'M' and t[1] == 'M') {
        little = false;
    } else {
        return;
    }
    if (rd16(t, 2, little) != 42) return;
    const ifd: usize = @intCast(usize, rd32(t, 4, little));
    if (ifd >= t.len or t.len - ifd < 2) return;
    const count: usize = @intCast(usize, rd16(t, ifd, little));
    var i: usize = 0;
    while (i < count) : (i += 1) {
        const ent: usize = ifd + 2 + i * 12;
        if (ent + 12 > t.len) return;
        const tag = rd16(t, ent, little);
        if (tag == 0x0112) {
            const typ = rd16(t, ent + 2, little);
            const cnt = rd32(t, ent + 4, little);
            if (typ == 3 and cnt >= 1) {
                const val = rd16(t, ent + 8, little);
                if (val >= 1 and val <= 8) d.orientation = @intCast(i32, val);
            }
            return;
        }
    }
}

fn parseAdobe(d: *Decoder, p: []const u8) void {
    if (p.len < 12) return;
    if (!(p[0] == 'A' and p[1] == 'd' and p[2] == 'o' and p[3] == 'b'
        and p[4] == 'e')) return;
    d.adobe = @intCast(i32, p[11]);
}

// --- entropy scan ------------------------------------------------------------

fn decodeBlock(d: *Decoder, br: *BitReader, ci: usize, x0: i32, y0: i32) JpegError!void {
    const comp = &d.comps[ci];
    if (comp.tq > 3) return error.BadHeader;
    if (!d.qt[comp.tq].valid) return error.BadHeader;
    const hdc = &d.dc[comp.td];
    const hac = &d.ac[comp.ta];

    var coef: [64]i32 = undefined;
    var i: usize = 0;
    while (i < 64) : (i += 1) coef[i] = 0;

    const t = try huffDecode(br, hdc);
    if (t > 11) return error.BadCoefficient;
    const diff = try receiveExtend(br, t);
    comp.pred += diff;
    coef[0] = comp.pred;

    var k: i32 = 1;
    while (k < 64) {
        const rs = try huffDecode(br, hac);
        const r: i32 = @intCast(i32, rs >> 4);
        const s: i32 = @intCast(i32, rs & 15);
        if (s == 0) {
            if (r == 15) {
                k += 16;
                continue;
            }
            break;
        }
        if (s > 10) return error.BadCoefficient;
        k += r;
        if (k >= 64) return error.BadCoefficient;
        coef[@intCast(usize, k)] = try receiveExtend(br, @intCast(u8, s));
        k += 1;
    }

    var data: [64]i64 = undefined;
    i = 0;
    while (i < 64) : (i += 1) data[i] = 0;
    i = 0;
    while (i < 64) : (i += 1) {
        const nat: usize = @intCast(usize, ZIGZAG[i]);
        const q = d.qt[comp.tq].val[nat];
        if (d.s == 8) {
            const qs: i64 = (@intCast(i64, q) * @intCast(i64, AANSCALE[nat])) >> 12;
            data[nat] = @intCast(i64, coef[i]) * qs;
        } else {
            data[nat] = @intCast(i64, coef[i]) * @intCast(i64, q);
        }
    }
    if (d.s == 8) {
        idctBlock(data[0..], comp.plane, comp.pw, x0, y0);
    } else if (d.s == 4) {
        idctBlock4x4(data[0..], comp.plane, comp.pw, x0, y0);
    } else if (d.s == 2) {
        idctBlock2x2(data[0..], comp.plane, comp.pw, x0, y0);
    } else {
        idctBlock1x1(data[0..], comp.plane, comp.pw, x0, y0);
    }
}

fn consumeRestart(d: *Decoder, br: *BitReader) JpegError!void {
    br.buf = 0;
    br.cnt = 0;
    br.marker = false;
    br.eof = false;
    var p = br.pos;
    while (p + 1 < d.src.len and d.src[p] == 0xFF and d.src[p + 1] == 0xFF) p += 1;
    if (p + 1 >= d.src.len or d.src[p] != 0xFF) return error.BadHeader;
    const m = d.src[p + 1];
    if (m < 0xD0 or m > 0xD7) return error.BadHeader;
    br.pos = p + 2;
    var i: usize = 0;
    while (i < @intCast(usize, d.ncomp)) : (i += 1) d.comps[i].pred = 0;
}

fn scanToMarker(d: *Decoder, start: usize) usize {
    var p = start;
    while (p + 1 < d.src.len) {
        if (d.src[p] == 0xFF) {
            const m = d.src[p + 1];
            if (m == 0x00) {
                p += 2;
                continue;
            }
            if (m >= 0xD0 and m <= 0xD7) {
                p += 2;
                continue;
            }
            return p;
        }
        p += 1;
    }
    return p;
}

fn decodeScan(d: *Decoder, start: usize) JpegError!usize {
    const ns: i32 = d.scan_ns;
    var br = BitReader{
        .src = d.src,
        .pos = start,
        .buf = 0,
        .cnt = 0,
        .marker = false,
        .eof = false,
    };
    var i: usize = 0;
    while (i < @intCast(usize, d.ncomp)) : (i += 1) d.comps[i].pred = 0;

    var mcu: i64 = 0;
    if (ns > 1) {
        var my: i32 = 0;
        while (my < d.mcu_rows) : (my += 1) {
            var mx: i32 = 0;
            while (mx < d.mcu_cols) : (mx += 1) {
                if (d.restart_interval > 0 and mcu > 0
                    and mcu % @intCast(i64, d.restart_interval) == 0) {
                    try consumeRestart(d, &br);
                }
                var si: usize = 0;
                while (si < @intCast(usize, ns)) : (si += 1) {
                    const ci = d.scan_idx[si];
                    const comp = &d.comps[ci];
                    var vy: i32 = 0;
                    while (vy < comp.v) : (vy += 1) {
                        var hx: i32 = 0;
                        while (hx < comp.h) : (hx += 1) {
                            const x0 = (mx * comp.h + hx) * d.s;
                            const y0 = (my * comp.v + vy) * d.s;
                            try decodeBlock(d, &br, ci, x0, y0);
                        }
                    }
                }
                mcu += 1;
            }
        }
    } else {
        const ci = d.scan_idx[0];
        const comp = &d.comps[ci];
        const cw: i64 = (@intCast(i64, d.w) * @intCast(i64, comp.h)
            + @intCast(i64, d.max_h) - 1) / @intCast(i64, d.max_h);
        const ch: i64 = (@intCast(i64, d.h) * @intCast(i64, comp.v)
            + @intCast(i64, d.max_v) - 1) / @intCast(i64, d.max_v);
        const bxn: i64 = (cw + 7) / 8;
        const byn: i64 = (ch + 7) / 8;
        var by: i64 = 0;
        while (by < byn) : (by += 1) {
            var bx: i64 = 0;
            while (bx < bxn) : (bx += 1) {
                if (d.restart_interval > 0 and mcu > 0
                    and mcu % @intCast(i64, d.restart_interval) == 0) {
                    try consumeRestart(d, &br);
                }
                try decodeBlock(d, &br, ci, @intCast(i32, bx * @intCast(i64, d.s)),
                    @intCast(i32, by * @intCast(i64, d.s)));
                mcu += 1;
            }
        }
    }

    var si: usize = 0;
    while (si < @intCast(usize, ns)) : (si += 1) {
        d.comps[d.scan_idx[si]].covered = true;
    }
    return scanToMarker(d, br.pos);
}

// --- output and orientation --------------------------------------------------

fn compSample(comp: *Comp, x: i32, y: i32, max_h: i32, max_v: i32) u8 {
    const cx: i64 = @intCast(i64, x) * @intCast(i64, comp.h) / @intCast(i64, max_h);
    const cy: i64 = @intCast(i64, y) * @intCast(i64, comp.v) / @intCast(i64, max_v);
    const off: usize = @intCast(usize,
        cy * @intCast(i64, comp.pw) + cx);
    return comp.plane[off];
}

fn buildImage(d: *Decoder) JpegError!Image {
    const w = scaledDim(d.w, d.scale);
    const h = scaledDim(d.h, d.scale);
    const o = d.orientation;
    const swap: bool = (o == 5 or o == 6 or o == 7 or o == 8);
    const ow: i32 = if (swap) h else w;
    const oh: i32 = if (swap) w else h;
    const stride: usize = @intCast(usize, @intCast(i64, ow) * 4);
    const bytes: usize = @intCast(usize, @intCast(i64, ow) * @intCast(i64, oh) * 4);
    const raw = std.arena.alloc(d.arena, bytes) catch return error.OutOfMemory;
    const out = raw[0..bytes];

    const rgb_mode = (d.adobe == 0 and d.ncomp == 3);
    var y: i32 = 0;
    while (y < oh) : (y += 1) {
        var x: i32 = 0;
        while (x < ow) : (x += 1) {
            var sx: i32 = x;
            var sy: i32 = y;
            if (o == 2) {
                sx = w - 1 - x;
            } else if (o == 3) {
                sx = w - 1 - x;
                sy = h - 1 - y;
            } else if (o == 4) {
                sy = h - 1 - y;
            } else if (o == 5) {
                sx = y;
                sy = x;
            } else if (o == 6) {
                sx = y;
                sy = h - 1 - x;
            } else if (o == 7) {
                sx = w - 1 - y;
                sy = h - 1 - x;
            } else if (o == 8) {
                sx = w - 1 - y;
                sy = x;
            }
            const off: usize = @intCast(usize,
                @intCast(i64, y) * @intCast(i64, stride) + @intCast(i64, x) * 4);
            if (d.ncomp == 1) {
                const g = compSample(&d.comps[0], sx, sy, d.max_h, d.max_v);
                out[off] = g;
                out[off + 1] = g;
                out[off + 2] = g;
            } else if (rgb_mode) {
                out[off] = compSample(&d.comps[0], sx, sy, d.max_h, d.max_v);
                out[off + 1] = compSample(&d.comps[1], sx, sy, d.max_h, d.max_v);
                out[off + 2] = compSample(&d.comps[2], sx, sy, d.max_h, d.max_v);
            } else {
                const yy: i32 = @intCast(i32, compSample(&d.comps[0], sx, sy, d.max_h, d.max_v));
                const cb: i32 = @intCast(i32, compSample(&d.comps[1], sx, sy, d.max_h, d.max_v)) - 128;
                const cr: i32 = @intCast(i32, compSample(&d.comps[2], sx, sy, d.max_h, d.max_v)) - 128;
                const yfix: i64 = (@intCast(i64, yy) << 20) + (1 << 19);
                const r = (yfix + @intCast(i64, cr) * 1470208) >> 20;
                const g = (yfix - @intCast(i64, cr) * 748800
                    - @intCast(i64, cb) * 360960) >> 20;
                const b = (yfix + @intCast(i64, cb) * 1858048) >> 20;
                out[off] = clamp8(r);
                out[off + 1] = clamp8(g);
                out[off + 2] = clamp8(b);
            }
            out[off + 3] = 255;
        }
    }
    return Image{
        .w = ow,
        .h = oh,
        .stride = stride,
        .pixels = out,
        .fmt = std_image.RGBA8,
    };
}

// --- top level ---------------------------------------------------------------

// Parse headers only up to the first SOF and report the source dimensions.
// No component planes are allocated and no entropy scan is decoded.
pub fn jpegDimensions(src: []const u8) JpegError!std_image.Dim {
    if (src.len < 2 or src[0] != 0xFF or src[1] != 0xD8) return error.BadHeader;
    var pos: usize = 2;
    while (pos < src.len) {
        if (src[pos] != 0xFF) return error.BadHeader;
        while (pos < src.len and src[pos] == 0xFF) pos += 1;
        if (pos >= src.len) return error.BadHeader;
        const m = src[pos];
        pos += 1;
        if (m == 0xD9) break;
        if (m == 0xD8 or m == 0x01 or (m >= 0xD0 and m <= 0xD7)) continue;
        if (pos + 2 > src.len) return error.BadHeader;
        const seg_len: usize = @intCast(usize, getU16(src, pos));
        if (seg_len < 2 or pos + seg_len > src.len) return error.BadHeader;
        const p = src[pos + 2 .. pos + seg_len];
        if (m == 0xC0 or m == 0xC1) {
            if (p.len < 6) return error.BadHeader;
            if (p[0] != 8) return error.Unsupported;
            const hgt: i32 = @intCast(i32, getU16(p, 1));
            const wid: i32 = @intCast(i32, getU16(p, 3));
            const nc: i32 = @intCast(i32, p[5]);
            if (wid == 0 or hgt == 0) return error.BadHeader;
            if (nc != 1 and nc != 3) return error.Unsupported;
            const need: usize = 6 + @intCast(usize, nc) * 3;
            if (p.len < need) return error.BadHeader;
            return std_image.Dim{ .w = wid, .h = hgt };
        } else if (m == 0xC4 or m == 0xC8) {
            // DHT / JPG extension: not an SOF marker.
        } else if (m >= 0xC0 and m <= 0xCF) {
            return error.Unsupported;
        }
        pos += seg_len;
    }
    return error.BadHeader;
}

pub fn decodeScaled(src: []const u8, arena: *Arena, scratch: *Arena,
    max_px: i32, scale: JpegScale) JpegError!Image {
    if (src.len < 2 or src[0] != 0xFF or src[1] != 0xD8) return error.BadHeader;

    var d: Decoder = undefined;
    d.src = src;
    d.pos = 2;
    d.arena = arena;
    d.scratch = scratch;
    d.max_pixels = max_px;
    d.scale = @intCast(i32, @enumToInt(scale));
    if (d.scale != 1 and d.scale != 2 and d.scale != 4 and d.scale != 8) {
        return error.BadHeader;
    }
    d.s = 8 / d.scale;
    d.w = 0;
    d.h = 0;
    d.ncomp = 0;
    d.max_h = 1;
    d.max_v = 1;
    d.mcu_cols = 0;
    d.mcu_rows = 0;
    d.restart_interval = 0;
    d.adobe = -1;
    d.orientation = 1;
    d.have_sof = false;
    d.scan_ns = 0;
    var i: usize = 0;
    while (i < 4) : (i += 1) {
        d.qt[i].valid = false;
        d.dc[i].valid = false;
        d.ac[i].valid = false;
    }
    i = 0;
    while (i < 3) : (i += 1) {
        d.comps[i].id = 0;
        d.comps[i].h = 1;
        d.comps[i].v = 1;
        d.comps[i].tq = 0;
        d.comps[i].td = 0;
        d.comps[i].ta = 0;
        d.comps[i].pw = 0;
        d.comps[i].ph = 0;
        d.comps[i].pred = 0;
        d.comps[i].covered = false;
        d.scan_idx[i] = 0;
    }

    var saw_sos: bool = false;
    while (d.pos < src.len) {
        if (src[d.pos] != 0xFF) return error.BadHeader;
        while (d.pos < src.len and src[d.pos] == 0xFF) d.pos += 1;
        if (d.pos >= src.len) return error.BadHeader;
        const m = src[d.pos];
        d.pos += 1;
        if (m == 0xD9) break;
        if (m == 0xD8 or m == 0x01 or (m >= 0xD0 and m <= 0xD7)) continue;
        if (d.pos + 2 > src.len) return error.BadHeader;
        const seg_len: usize = @intCast(usize, getU16(src, d.pos));
        if (seg_len < 2 or d.pos + seg_len > src.len) return error.BadHeader;
        const p = src[d.pos + 2 .. d.pos + seg_len];

        if (m == 0xC0 or m == 0xC1) {
            try parseSOF(&d, p);
        } else if (m == 0xC4) {
            try parseDHT(&d, p);
        } else if (m == 0xDB) {
            try parseDQT(&d, p);
        } else if (m == 0xDD) {
            try parseDRI(&d, p);
        } else if (m == 0xE1) {
            parseExif(&d, p);
        } else if (m == 0xEE) {
            parseAdobe(&d, p);
        } else if (m == 0xDA) {
            try parseSOS(&d, p);
            if (d.adobe > 1) return error.Unsupported;
            const next = try decodeScan(&d, d.pos + seg_len);
            d.pos = next;
            saw_sos = true;
            continue;
        } else if (m >= 0xC0 and m <= 0xCF) {
            if (m == 0xC8) {
                // JPG extension marker: no payload of interest.
            } else {
                return error.Unsupported;
            }
        }

        d.pos += seg_len;
    }

    if (!d.have_sof or !saw_sos) return error.BadHeader;
    if (d.adobe > 1) return error.Unsupported;
    var ci: usize = 0;
    while (ci < @intCast(usize, d.ncomp)) : (ci += 1) {
        if (!d.comps[ci].covered) return error.BadHeader;
    }
    return buildImage(&d);
}

pub fn decode(src: []const u8, arena: *Arena, scratch: *Arena, max_pixels: i32) JpegError!Image {
    return decodeScaled(src, arena, scratch, max_pixels, .full);
}
