// std_pngenc.zig — Z98 std lib: deterministic RGBA8 PNG encoder (design §7.4).
//
// Contract: `encode(img, out)` writes a PNG (color type 6, bit depth 8) into
// the caller-owned buffer and returns the byte count. `encode` has no compressor:
// scanlines are stored in DEFLATE "stored" blocks inside a zlib wrapper (header
// 0x78 0x01, Adler-32 from std_deflate.adler32). Chunk order is fixed (IHDR,
// IDAT, IEND) and every CRC comes from std_crypto.crc32, so output is
// byte-deterministic for a given Image. The caller supplies all storage; the
// encoder never allocates, so OutOfMemory is in the error set but unused.
//
// `TooLarge` covers non-RGBA input, non-positive dimensions, images exceeding
// std_image.max_pixels, and undersized pixel storage. `OutputFull` means `out`
// cannot hold the fixed-size result. Adler-32 is computed over the raw
// (filter-byte + pixels) stream: that stream is first laid contiguously in the
// tail of `out` as scratch, then expanded leftward into stored blocks in place,
// so no separate raw buffer is required.

const std = @import("std");
const crypto = @import("std_crypto.zig");
const deflate = @import("std_deflate.zig");
const std_image = @import("std_image.zig");

const Image = std_image.Image;

pub const PngEncodeError = error{ TooLarge, OutputFull, OutOfMemory, WorkspaceTooSmall };

const WINDOW: usize = 32768;
const WMASK: usize = WINDOW - 1;
const HASH_SIZE: usize = 4096;
const HASH_MASK: usize = HASH_SIZE - 1;
const CHAIN_MAX: usize = 128;
const SENTINEL: u16 = 0xFFFF;

const LEN_BASE = [_]u16{
    3, 4, 5, 6, 7, 8, 9, 10,
    11, 13, 15, 17, 19, 23, 27, 31,
    35, 43, 51, 59, 67, 83, 99, 115,
    131, 163, 195, 227, 258,
};

const LEN_EXTRA = [_]u8{
    0, 0, 0, 0, 0, 0, 0, 0,
    1, 1, 1, 1, 2, 2, 2, 2,
    3, 3, 3, 3, 4, 4, 4, 4,
    5, 5, 5, 5, 0,
};

const DIST_BASE = [_]u16{
    1, 2, 3, 4, 5, 7, 9, 13,
    17, 25, 33, 49, 65, 97, 129, 193,
    257, 385, 513, 769, 1025, 1537, 2049, 3073,
    4097, 6145, 8193, 12289, 16385, 24577,
};

const DIST_EXTRA = [_]u8{
    0, 0, 0, 0, 1, 1, 2, 2,
    3, 3, 4, 4, 5, 5, 6, 6,
    7, 7, 8, 8, 9, 9, 10, 10,
    11, 11, 12, 12, 13, 13,
};

fn putU32BE(out: []u8, off: usize, v: u32) void {
    out[off] = @intCast(u8, (v >> 24) & 255);
    out[off + 1] = @intCast(u8, (v >> 16) & 255);
    out[off + 2] = @intCast(u8, (v >> 8) & 255);
    out[off + 3] = @intCast(u8, v & 255);
}

fn writeSignature(out: []u8) void {
    out[0] = 137;
    out[1] = 80;
    out[2] = 78;
    out[3] = 71;
    out[4] = 13;
    out[5] = 10;
    out[6] = 26;
    out[7] = 10;
}

pub fn encode(img: Image, out: []u8) PngEncodeError!usize {
    if (img.fmt != std_image.RGBA8) return error.TooLarge;
    if (img.w <= 0 or img.h <= 0) return error.TooLarge;

    const w64: i64 = @intCast(i64, img.w);
    const h64: i64 = @intCast(i64, img.h);
    const pixels64: i64 = w64 * h64;
    if (pixels64 > @intCast(i64, std_image.max_pixels)) return error.TooLarge;

    const row64: i64 = w64 * 4;
    if (@intCast(i64, img.stride) < row64) return error.TooLarge;
    const need_pixels64: i64 = @intCast(i64, img.stride) * h64;
    if (@intCast(i64, img.pixels.len) < need_pixels64) return error.TooLarge;

    // Raw stream = per-row filter byte 0 followed by tightly packed RGBA.
    const raw64: i64 = h64 * (row64 + 1);
    const blocks64: i64 = (raw64 + 65534) / 65535;
    const raw: usize = @intCast(usize, raw64);
    const blocks: usize = @intCast(usize, blocks64);
    const stored_len: usize = raw + blocks * 5;
    const zlib_len: usize = 2 + stored_len + 4;
    const total: usize = 57 + zlib_len;

    if (@intCast(i64, out.len) < @intCast(i64, total)) return error.OutputFull;

    // --- fixed framing ---
    writeSignature(out);

    // IHDR: length 13 at 8, type at 12, data at 16, CRC at 29.
    putU32BE(out, 8, 13);
    out[12] = 'I';
    out[13] = 'H';
    out[14] = 'D';
    out[15] = 'R';
    putU32BE(out, 16, @intCast(u32, img.w));
    putU32BE(out, 20, @intCast(u32, img.h));
    out[24] = 8; // bit depth
    out[25] = 6; // color type: RGBA
    out[26] = 0; // compression
    out[27] = 0; // filter
    out[28] = 0; // interlace
    putU32BE(out, 29, crypto.crc32(out[12..29]));

    // IDAT: length at 33, type at 37, zlib stream at 41.
    putU32BE(out, 33, @intCast(u32, zlib_len));
    out[37] = 'I';
    out[38] = 'D';
    out[39] = 'A';
    out[40] = 'T';
    out[41] = 0x78;
    out[42] = 0x01;

    // Lay the raw scanline stream in the tail of the IDAT region as scratch.
    const raw_base: usize = 43 + blocks * 5;
    var rp: usize = raw_base;
    var y: i32 = 0;
    const rowbytes: usize = @intCast(usize, row64);
    while (y < img.h) : (y += 1) {
        out[rp] = 0; // filter: None
        rp += 1;
        const src: usize = @intCast(usize,
            @intCast(i64, y) * @intCast(i64, img.stride));
        var x: usize = 0;
        while (x < rowbytes) : (x += 1) {
            out[rp + x] = img.pixels[src + x];
        }
        rp += rowbytes;
    }

    const adler = deflate.adler32(out[raw_base .. raw_base + raw]);

    // Expand the contiguous scratch into stored blocks in place. The
    // destination always trails the source by at least the 5-byte block
    // header, so a forward copy never clobbers unread input.
    var src_pos: usize = raw_base;
    var dst_pos: usize = 43;
    var remaining: usize = raw;
    while (remaining > 0) {
        var n: usize = remaining;
        if (n > 65535) n = 65535;
        const final = (n == remaining);

        out[dst_pos] = if (final) 1 else 0; // BFINAL, BTYPE=00 (stored)
        out[dst_pos + 1] = @intCast(u8, n & 255);
        out[dst_pos + 2] = @intCast(u8, (n >> 8) & 255);
        const nlen: usize = 65535 - n;
        out[dst_pos + 3] = @intCast(u8, nlen & 255);
        out[dst_pos + 4] = @intCast(u8, (nlen >> 8) & 255);

        var j: usize = 0;
        while (j < n) : (j += 1) {
            out[dst_pos + 5 + j] = out[src_pos + j];
        }
        dst_pos += 5 + n;
        src_pos += n;
        remaining -= n;
    }

    // Adler-32 trailer (big-endian) ends the zlib stream.
    putU32BE(out, 43 + stored_len, adler);

    // IDAT CRC over type+data, then IEND.
    putU32BE(out, 41 + zlib_len, crypto.crc32(out[37 .. 41 + zlib_len]));

    const iend: usize = 45 + zlib_len;
    putU32BE(out, iend, 0);
    out[iend + 4] = 'I';
    out[iend + 5] = 'E';
    out[iend + 6] = 'N';
    out[iend + 7] = 'D';
    putU32BE(out, iend + 8, crypto.crc32(out[iend + 4 .. iend + 8]));

    return total;
}

const Match = struct {
    len: usize,
    dist: usize,
};

const BitWriter = struct {
    out: []u8,
    pos: usize,
    buf: u32,
    cnt: u8,
};

fn wsGet(ws: []u8, idx: usize) u16 {
    const lo: u16 = @intCast(u16, ws[idx * 2]);
    const hi: u16 = @intCast(u16, ws[idx * 2 + 1]);
    return lo | (hi << 8);
}

fn wsSet(ws: []u8, idx: usize, v: u16) void {
    ws[idx * 2] = @intCast(u8, v & 255);
    ws[idx * 2 + 1] = @intCast(u8, (v >> 8) & 255);
}

fn rawByte(img: Image, rowbytes: usize, p: usize) u8 {
    const stride: usize = rowbytes + 1;
    const row: usize = p / stride;
    const col: usize = p % stride;
    if (col == 0) return 0;
    return img.pixels[row * img.stride + (col - 1)];
}

fn rawHash(img: Image, rowbytes: usize, p: usize) usize {
    const b0: usize = @intCast(usize, rawByte(img, rowbytes, p));
    const b1: usize = @intCast(usize, rawByte(img, rowbytes, p + 1));
    const b2: usize = @intCast(usize, rawByte(img, rowbytes, p + 2));
    return ((b0 << 10) ^ (b1 << 5) ^ b2) & HASH_MASK;
}

fn chainInsert(img: Image, rowbytes: usize, raw_len: usize, ws: []u8,
    head: []u16, p: usize) void {
    if (p + 2 >= raw_len) return;
    const h: usize = rawHash(img, rowbytes, p);
    const idx: u16 = @intCast(u16, p & WMASK);
    wsSet(ws, @intCast(usize, idx), head[h]);
    head[h] = idx;
}

fn findMatch(img: Image, rowbytes: usize, raw_len: usize, ws: []u8,
    head: []u16, cur: usize) Match {
    var best = Match{ .len = 0, .dist = 0 };
    if (cur + 2 >= raw_len) return best;

    const h: usize = rawHash(img, rowbytes, cur);
    var cand: u16 = head[h];
    const cur_masked: usize = cur & WMASK;
    var max_len: usize = raw_len - cur;
    if (max_len > 258) max_len = 258;

    var steps: usize = 0;
    while (cand != SENTINEL and steps < CHAIN_MAX) : (steps += 1) {
        const cidx: usize = @intCast(usize, cand);
        const dist: usize = (cur_masked + WINDOW - cidx) & WMASK;
        var actual: usize = dist;
        if (dist == 0) actual = WINDOW;
        if (actual > cur) break;

        var l: usize = 0;
        while (l < max_len) : (l += 1) {
            if (rawByte(img, rowbytes, cur - actual + l) !=
                rawByte(img, rowbytes, cur + l)) break;
        }
        if (l > best.len) {
            best.len = l;
            best.dist = actual;
        }
        if (best.len >= max_len) break;
        if (actual == WINDOW) break;
        cand = wsGet(ws, cidx);
    }

    if (best.len < 3) {
        best.len = 0;
        best.dist = 0;
    }
    return best;
}

fn reverseBits(code: u32, n: u8) u32 {
    var v: u32 = code;
    var r: u32 = 0;
    var i: u8 = 0;
    while (i < n) : (i += 1) {
        r = (r << 1) | (v & 1);
        v = v >> 1;
    }
    return r;
}

fn bwByte(w: *BitWriter, b: u8) PngEncodeError!void {
    if (w.pos >= w.out.len) return error.OutputFull;
    w.out[w.pos] = b;
    w.pos += 1;
}

fn bwBits(w: *BitWriter, value: u32, n: u8) PngEncodeError!void {
    if (n == 0) return;
    const mask: u32 = (@intCast(u32, 1) << @intCast(u32, n)) - 1;
    w.buf |= (value & mask) << @intCast(u32, w.cnt);
    w.cnt += n;
    while (w.cnt >= 8) {
        try bwByte(w, @intCast(u8, w.buf & 255));
        w.buf = w.buf >> 8;
        w.cnt -= 8;
    }
}

fn bwFlush(w: *BitWriter) PngEncodeError!void {
    if (w.cnt == 0) return;
    try bwByte(w, @intCast(u8, w.buf & 255));
    w.buf = 0;
    w.cnt = 0;
}

fn bwLitSym(w: *BitWriter, sym: usize) PngEncodeError!void {
    var code: u32 = 0;
    var len: u8 = 0;
    if (sym < 144) {
        code = 0x30 + @intCast(u32, sym);
        len = 8;
    } else if (sym < 256) {
        code = 0x190 + @intCast(u32, sym - 144);
        len = 9;
    } else if (sym < 280) {
        code = @intCast(u32, sym - 256);
        len = 7;
    } else {
        code = 0xC0 + @intCast(u32, sym - 280);
        len = 8;
    }
    try bwBits(w, reverseBits(code, len), len);
}

fn bwDistSym(w: *BitWriter, sym: usize) PngEncodeError!void {
    try bwBits(w, reverseBits(@intCast(u32, sym), 5), 5);
}

fn lengthIndexOf(len: usize) usize {
    if (len >= 258) return 28;
    var i: usize = 0;
    while (i < 28) : (i += 1) {
        const base: usize = @intCast(usize, LEN_BASE[i]);
        const extra: u8 = LEN_EXTRA[i];
        const limit: usize = base + (@intCast(usize, 1) << @intCast(usize, extra));
        if (len >= base and len < limit) return i;
    }
    return 28;
}

fn distIndexOf(dist: usize) usize {
    var i: usize = 0;
    while (i < 30) : (i += 1) {
        const base: usize = @intCast(usize, DIST_BASE[i]);
        const extra: u8 = DIST_EXTRA[i];
        const limit: usize = base + (@intCast(usize, 1) << @intCast(usize, extra));
        if (dist >= base and dist < limit) return i;
    }
    return 29;
}

fn emitMatch(w: *BitWriter, len: usize, dist: usize) PngEncodeError!void {
    const li: usize = lengthIndexOf(len);
    try bwLitSym(w, 257 + li);
    const lextra: u8 = LEN_EXTRA[li];
    if (lextra > 0) {
        try bwBits(w, @intCast(u32, len - @intCast(usize, LEN_BASE[li])), lextra);
    }

    const di: usize = distIndexOf(dist);
    try bwDistSym(w, di);
    const dextra: u8 = DIST_EXTRA[di];
    if (dextra > 0) {
        try bwBits(w, @intCast(u32, dist - @intCast(usize, DIST_BASE[di])), dextra);
    }
}

fn rawAdler(img: Image, rowbytes: usize, raw_len: usize) u32 {
    var s1: u32 = 1;
    var s2: u32 = 0;
    var i: usize = 0;
    while (i < raw_len) : (i += 1) {
        s1 += @intCast(u32, rawByte(img, rowbytes, i));
        if (s1 >= 65521) s1 -= 65521;
        s2 += s1;
        if (s2 >= 65521) s2 -= 65521;
    }
    return (s2 << 16) | s1;
}

pub fn encodeCompressed(img: Image, out: []u8, workspace: []u8) PngEncodeError!usize {
    if (workspace.len < WINDOW * 2) return error.WorkspaceTooSmall;
    if (img.fmt != std_image.RGBA8) return error.TooLarge;
    if (img.w <= 0 or img.h <= 0) return error.TooLarge;

    const w64: i64 = @intCast(i64, img.w);
    const h64: i64 = @intCast(i64, img.h);
    const pixels64: i64 = w64 * h64;
    if (pixels64 > @intCast(i64, std_image.max_pixels)) return error.TooLarge;

    const row64: i64 = w64 * 4;
    if (@intCast(i64, img.stride) < row64) return error.TooLarge;
    const need_pixels64: i64 = @intCast(i64, img.stride) * h64;
    if (@intCast(i64, img.pixels.len) < need_pixels64) return error.TooLarge;

    const raw: usize = @intCast(usize, h64 * (row64 + 1));
    const rowbytes: usize = @intCast(usize, row64);
    if (out.len < 43) return error.OutputFull;

    writeSignature(out);
    putU32BE(out, 8, 13);
    out[12] = 'I';
    out[13] = 'H';
    out[14] = 'D';
    out[15] = 'R';
    putU32BE(out, 16, @intCast(u32, img.w));
    putU32BE(out, 20, @intCast(u32, img.h));
    out[24] = 8;
    out[25] = 6;
    out[26] = 0;
    out[27] = 0;
    out[28] = 0;
    putU32BE(out, 29, crypto.crc32(out[12..29]));

    out[37] = 'I';
    out[38] = 'D';
    out[39] = 'A';
    out[40] = 'T';
    out[41] = 0x78;
    out[42] = 0x01;

    var head: [HASH_SIZE]u16 = undefined;
    var hi: usize = 0;
    while (hi < HASH_SIZE) : (hi += 1) head[hi] = SENTINEL;

    var bw = BitWriter{ .out = out, .pos = 43, .buf = 0, .cnt = 0 };
    try bwBits(&bw, 1, 1);
    try bwBits(&bw, 1, 2);

    var p: usize = 0;
    while (p < raw) {
        const m = findMatch(img, rowbytes, raw, workspace, head[0..], p);
        if (m.len >= 3) {
            try emitMatch(&bw, m.len, m.dist);
            var k: usize = 0;
            while (k < m.len) : (k += 1) {
                chainInsert(img, rowbytes, raw, workspace, head[0..], p + k);
            }
            p += m.len;
        } else {
            try bwLitSym(&bw, @intCast(usize, rawByte(img, rowbytes, p)));
            chainInsert(img, rowbytes, raw, workspace, head[0..], p);
            p += 1;
        }
    }
    try bwLitSym(&bw, 256);
    try bwFlush(&bw);

    const clen: usize = bw.pos - 43;
    const zlib_len: usize = clen + 6;
    const total: usize = 57 + zlib_len;
    if (out.len < total) return error.OutputFull;

    putU32BE(out, 33, @intCast(u32, zlib_len));
    putU32BE(out, 43 + clen, rawAdler(img, rowbytes, raw));
    putU32BE(out, 41 + zlib_len, crypto.crc32(out[37 .. 41 + zlib_len]));

    const iend: usize = 45 + zlib_len;
    putU32BE(out, iend, 0);
    out[iend + 4] = 'I';
    out[iend + 5] = 'E';
    out[iend + 6] = 'N';
    out[iend + 7] = 'D';
    putU32BE(out, iend + 8, crypto.crc32(out[iend + 4 .. iend + 8]));

    return total;
}
