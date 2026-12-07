// std_png.zig — Z98 std lib L5: PNG decoder to canonical RGBA8 (design §7.3).
//
// Contract: `decode(src, arena, max_pixels) PngError!Image`. Accepts PNG color
// types 0/2/3/4/6; bit depths 1/2/4/8 for gray/palette and 8/16 for every type
// (16-bit samples contribute their high byte to the output). CRC-32 is verified
// over each chunk's type+data. IDAT chunks are concatenated, and the zlib stream
// may split at any chunk boundary. All five filters (None/Sub/Up/Average/Paeth)
// are applied with row streaming and one previous unfiltered row. `tRNS` palette
// alpha and color-key transparency are supported; Adam7 is `Unsupported`.
//
// Output is top-down tightly packed RGBA8 with stride w*4. `w*h > max_pixels`
// is `TooLarge` before any pixel allocation. All storage comes from the caller's
// arena; there is no hidden heap and no allocation beyond the IDAT buffer, the
// filtered scanline buffer, and the output image.

const std = @import("std");
const crypto = @import("std_crypto.zig");
const deflate = @import("std_deflate.zig");
const std_image = @import("std_image.zig");

const Arena = std.arena.Arena;
const Image = std_image.Image;

pub const PngError = error{ BadSignature, BadChunk, BadCrc, Unsupported, TooLarge, OutOfMemory };

fn getU16BE(src: []const u8, off: usize) u16 {
    return (@intCast(u16, src[off]) << 8) | @intCast(u16, src[off + 1]);
}

fn getU32BE(src: []const u8, off: usize) u32 {
    var v: u32 = @intCast(u32, src[off]) << 24;
    v = v | (@intCast(u32, src[off + 1]) << 16);
    v = v | (@intCast(u32, src[off + 2]) << 8);
    v = v | @intCast(u32, src[off + 3]);
    return v;
}

fn channelCount(ct: u8) i32 {
    if (ct == 0) return 1;
    if (ct == 2) return 3;
    if (ct == 3) return 1;
    if (ct == 4) return 2;
    return 4;
}

fn validDepth(ct: u8, bd: u8) bool {
    if (ct == 0) return bd == 1 or bd == 2 or bd == 4 or bd == 8 or bd == 16;
    if (ct == 2) return bd == 8 or bd == 16;
    if (ct == 3) return bd == 1 or bd == 2 or bd == 4 or bd == 8;
    if (ct == 4) return bd == 8 or bd == 16;
    if (ct == 6) return bd == 8 or bd == 16;
    return false;
}

fn paeth(a: i32, b: i32, c: i32) i32 {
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

fn extractSample(row: []const u8, off: usize, x: usize, depth: u8) u8 {
    const d: usize = @intCast(usize, depth);
    const bit: usize = x * d;
    const byte: u8 = row[off + bit / 8];
    const sh: u32 = @intCast(u32, 8 - @intCast(i32, d) - @intCast(i32, bit & 7));
    var v: u8 = @intCast(u8, (byte >> sh) & 255);
    if (depth == 1) {
        v = v & 1;
    } else if (depth == 2) {
        v = v & 3;
    } else {
        v = v & 15;
    }
    return v;
}

fn scaleSample(s: u8, depth: u8) u8 {
    if (depth == 1) {
        if (s != 0) return 255;
        return 0;
    }
    if (depth == 2) return @intCast(u8, @intCast(u32, s) * 85);
    return @intCast(u8, @intCast(u32, s) * 17);
}

fn isChunkType(src: []const u8, off: usize, a: u8, b: u8, c: u8, d: u8) bool {
    return src[off] == a and src[off + 1] == b and src[off + 2] == c and src[off + 3] == d;
}

// Decode one PNG into top-down tightly packed RGBA8.
pub fn decode(src: []const u8, arena: *Arena, max_pixels: i32) PngError!Image {
    if (src.len < 8) return error.BadSignature;
    if (src[0] != 137 or src[1] != 80 or src[2] != 78 or src[3] != 71) {
        return error.BadSignature;
    }
    if (src[4] != 13 or src[5] != 10 or src[6] != 26 or src[7] != 10) {
        return error.BadSignature;
    }

    var w32: u32 = 0;
    var h32: u32 = 0;
    var bit_depth: u8 = 0;
    var color_type: u8 = 0;
    var have_ihdr = false;
    var have_plte = false;
    var have_trns = false;
    var have_idat = false;
    var idat_done = false;
    var saw_iend = false;
    var plte_entries: usize = 0;
    var trns_plte_len: usize = 0;
    var trns_gray_key: u16 = 0;
    var trns_key_r: u16 = 0;
    var trns_key_g: u16 = 0;
    var trns_key_b: u16 = 0;
    var idat_total: usize = 0;
    var pal: [768]u8 = undefined;
    var trns_alpha: [256]u8 = undefined;

    // Pass 1: validate the chunk stream, CRCs, and structural ordering.
    var pos: usize = 8;
    while (pos < src.len) {
        if (src.len - pos < 12) return error.BadChunk;
        const len32: u32 = getU32BE(src, pos);
        const len: usize = @intCast(usize, len32);
        const end64: i64 = @intCast(i64, pos) + 12 + @intCast(i64, len32);
        if (end64 > @intCast(i64, src.len)) return error.BadChunk;
        const data_off: usize = pos + 8;
        const crc_off: usize = data_off + len;

        var st = crypto.crc32Init();
        st = crypto.crc32Update(st, src[pos + 4 .. pos + 8]);
        st = crypto.crc32Update(st, src[data_off..crc_off]);
        if (crypto.crc32Final(st) != getU32BE(src, crc_off)) return error.BadCrc;

        const is_ihdr = isChunkType(src, pos + 4, 'I', 'H', 'D', 'R');
        const is_plte = isChunkType(src, pos + 4, 'P', 'L', 'T', 'E');
        const is_trns = isChunkType(src, pos + 4, 't', 'R', 'N', 'S');
        const is_idat = isChunkType(src, pos + 4, 'I', 'D', 'A', 'T');
        const is_iend = isChunkType(src, pos + 4, 'I', 'E', 'N', 'D');

        if (!have_ihdr and !is_ihdr) return error.BadChunk;
        if (have_idat and !is_idat) idat_done = true;

        if (is_ihdr) {
            if (have_ihdr) return error.BadChunk;
            if (len != 13) return error.BadChunk;
            w32 = getU32BE(src, data_off);
            h32 = getU32BE(src, data_off + 4);
            bit_depth = src[data_off + 8];
            color_type = src[data_off + 9];
            if (src[data_off + 10] != 0 or src[data_off + 11] != 0) return error.BadChunk;
            const interlace: u8 = src[data_off + 12];
            if (interlace == 1) return error.Unsupported;
            if (interlace > 1) return error.BadChunk;
            if (!validDepth(color_type, bit_depth)) return error.BadChunk;
            if (w32 == 0 or h32 == 0) return error.BadChunk;
            if (w32 > 2147483647 or h32 > 2147483647) return error.TooLarge;
            const npix: i64 = @intCast(i64, w32) * @intCast(i64, h32);
            if (npix > @intCast(i64, max_pixels)) return error.TooLarge;
            have_ihdr = true;
        } else if (is_plte) {
            if (have_plte or have_idat) return error.BadChunk;
            if (len == 0 or len > 768 or (len % 3) != 0) return error.BadChunk;
            var i: usize = 0;
            while (i < len) : (i += 1) pal[i] = src[data_off + i];
            plte_entries = len / 3;
            have_plte = true;
        } else if (is_trns) {
            if (have_trns or have_idat) return error.BadChunk;
            if (color_type == 3) {
                if (!have_plte) return error.BadChunk;
                if (len > plte_entries) return error.BadChunk;
                var i: usize = 0;
                while (i < len) : (i += 1) trns_alpha[i] = src[data_off + i];
                trns_plte_len = len;
            } else if (color_type == 0) {
                if (len != 2) return error.BadChunk;
                trns_gray_key = getU16BE(src, data_off);
            } else if (color_type == 2) {
                if (len != 6) return error.BadChunk;
                trns_key_r = getU16BE(src, data_off);
                trns_key_g = getU16BE(src, data_off + 2);
                trns_key_b = getU16BE(src, data_off + 4);
            } else {
                return error.BadChunk;
            }
            have_trns = true;
        } else if (is_idat) {
            if (idat_done) return error.BadChunk;
            if (color_type == 3 and !have_plte) return error.BadChunk;
            have_idat = true;
            idat_total += len;
        } else if (is_iend) {
            if (len != 0) return error.BadChunk;
            saw_iend = true;
            break;
        } else {
            if ((src[pos + 4] & 0x20) == 0) return error.BadChunk;
        }

        pos = crc_off + 4;
    }

    if (!saw_iend) return error.BadChunk;
    if (!have_idat or idat_total == 0) return error.BadChunk;
    if (color_type == 3 and !have_plte) return error.BadChunk;

    const w: i32 = @intCast(i32, w32);
    const h: i32 = @intCast(i32, h32);
    const wu: usize = @intCast(usize, w32);
    const hu: usize = @intCast(usize, h32);
    const ch: i32 = channelCount(color_type);
    const bits_pp: i32 = ch * @intCast(i32, bit_depth);

    const rowbytes64: i64 = (@intCast(i64, w32) * @intCast(i64, bits_pp) + 7) / 8;
    const raw_len64: i64 = (rowbytes64 + 1) * @intCast(i64, h32);
    if (raw_len64 < 0 or raw_len64 > 2147483647) return error.TooLarge;
    const rowbytes: usize = @intCast(usize, rowbytes64);
    const raw_len: usize = @intCast(usize, raw_len64);
    const out_bytes: usize = wu * hu * 4;

    const idat_buf = std.arena.alloc(arena, idat_total) catch return error.OutOfMemory;
    const raw_buf = std.arena.alloc(arena, raw_len) catch return error.OutOfMemory;
    const out_buf = std.arena.alloc(arena, out_bytes) catch return error.OutOfMemory;
    const raw = raw_buf[0..raw_len];
    const out = out_buf[0..out_bytes];

    // Pass 2: copy the already-validated IDAT payloads into one buffer.
    var ipos: usize = 0;
    var p2: usize = 8;
    while (p2 < src.len) {
        const l2: usize = @intCast(usize, getU32BE(src, p2));
        const d2: usize = p2 + 8;
        const is_idat = isChunkType(src, p2 + 4, 'I', 'D', 'A', 'T');
        const is_iend = isChunkType(src, p2 + 4, 'I', 'E', 'N', 'D');
        if (is_idat) {
            var i: usize = 0;
            while (i < l2) : (i += 1) {
                idat_buf[ipos] = src[d2 + i];
                ipos += 1;
            }
        }
        if (is_iend) break;
        p2 = d2 + l2 + 4;
    }
    if (ipos != idat_total) return error.BadChunk;

    var used: usize = 0;
    const produced = deflate.inflateZlib(idat_buf[0..idat_total], raw[0..], &used) catch {
        return error.BadChunk;
    };
    if (@intCast(usize, produced) != raw_len) return error.BadChunk;
    if (used != idat_total) return error.BadChunk;

    const img = Image{
        .w = w,
        .h = h,
        .stride = wu * 4,
        .pixels = out,
        .fmt = std_image.RGBA8,
    };

    const filter_bpp: usize = if (bits_pp < 8) 1 else @intCast(usize, bits_pp / 8);

    var y: usize = 0;
    while (y < hu) : (y += 1) {
        const base: usize = y * (rowbytes + 1);
        const f: u8 = raw[base];
        if (f > 4) return error.BadChunk;

        // Unfilter this row in place; `raw` keeps the previous unfiltered row.
        var i: usize = 0;
        while (i < rowbytes) : (i += 1) {
            const cur: i32 = @intCast(i32, raw[base + 1 + i]);
            var left: i32 = 0;
            var up: i32 = 0;
            var ul: i32 = 0;
            if (i >= filter_bpp) left = @intCast(i32, raw[base + 1 + i - filter_bpp]);
            if (y > 0) up = @intCast(i32, raw[base - (rowbytes + 1) + 1 + i]);
            if (y > 0 and i >= filter_bpp) {
                ul = @intCast(i32, raw[base - (rowbytes + 1) + 1 + i - filter_bpp]);
            }
            if (f == 1) {
                raw[base + 1 + i] = @intCast(u8, (cur + left) & 255);
            } else if (f == 2) {
                raw[base + 1 + i] = @intCast(u8, (cur + up) & 255);
            } else if (f == 3) {
                raw[base + 1 + i] = @intCast(u8, (cur + (left + up) / 2) & 255);
            } else if (f == 4) {
                raw[base + 1 + i] = @intCast(u8, (cur + paeth(left, up, ul)) & 255);
            }
        }

        const rb: usize = base + 1;
        const dst_base: usize = y * img.stride;
        var x: usize = 0;
        while (x < wu) : (x += 1) {
            const o: usize = dst_base + x * 4;
            if (color_type == 0) {
                var v: u8 = 0;
                var match_key = false;
                if (bit_depth == 8) {
                    v = raw[rb + x];
                    if (have_trns and trns_gray_key == @intCast(u16, v)) match_key = true;
                } else if (bit_depth == 16) {
                    const hi: u8 = raw[rb + x * 2];
                    const lo: u8 = raw[rb + x * 2 + 1];
                    const s16: u16 = (@intCast(u16, hi) << 8) | @intCast(u16, lo);
                    v = hi;
                    if (have_trns and trns_gray_key == s16) match_key = true;
                } else {
                    const s: u8 = extractSample(raw, rb, x, bit_depth);
                    v = scaleSample(s, bit_depth);
                    if (have_trns and trns_gray_key == @intCast(u16, s)) match_key = true;
                }
                out[o] = v;
                out[o + 1] = v;
                out[o + 2] = v;
                out[o + 3] = if (match_key) 0 else 255;
            } else if (color_type == 2) {
                var r: u8 = 0;
                var g: u8 = 0;
                var b: u8 = 0;
                var match_key = false;
                if (bit_depth == 8) {
                    r = raw[rb + x * 3];
                    g = raw[rb + x * 3 + 1];
                    b = raw[rb + x * 3 + 2];
                    if (have_trns and trns_key_r == @intCast(u16, r)
                        and trns_key_g == @intCast(u16, g)
                        and trns_key_b == @intCast(u16, b)) match_key = true;
                } else {
                    r = raw[rb + x * 6];
                    g = raw[rb + x * 6 + 2];
                    b = raw[rb + x * 6 + 4];
                    const r16: u16 = (@intCast(u16, r) << 8) | @intCast(u16, raw[rb + x * 6 + 1]);
                    const g16: u16 = (@intCast(u16, g) << 8) | @intCast(u16, raw[rb + x * 6 + 3]);
                    const b16: u16 = (@intCast(u16, b) << 8) | @intCast(u16, raw[rb + x * 6 + 5]);
                    if (have_trns and trns_key_r == r16 and trns_key_g == g16
                        and trns_key_b == b16) match_key = true;
                }
                out[o] = r;
                out[o + 1] = g;
                out[o + 2] = b;
                out[o + 3] = if (match_key) 0 else 255;
            } else if (color_type == 3) {
                var idx: u8 = 0;
                if (bit_depth == 8) {
                    idx = raw[rb + x];
                } else {
                    idx = extractSample(raw, rb, x, bit_depth);
                }
                const pi: usize = @intCast(usize, idx);
                if (pi >= plte_entries) return error.BadChunk;
                out[o] = pal[pi * 3];
                out[o + 1] = pal[pi * 3 + 1];
                out[o + 2] = pal[pi * 3 + 2];
                if (have_trns and pi < trns_plte_len) {
                    out[o + 3] = trns_alpha[pi];
                } else {
                    out[o + 3] = 255;
                }
            } else if (color_type == 4) {
                var v: u8 = 0;
                var a: u8 = 0;
                if (bit_depth == 8) {
                    v = raw[rb + x * 2];
                    a = raw[rb + x * 2 + 1];
                } else {
                    v = raw[rb + x * 4];
                    a = raw[rb + x * 4 + 2];
                }
                out[o] = v;
                out[o + 1] = v;
                out[o + 2] = v;
                out[o + 3] = a;
            } else {
                if (bit_depth == 8) {
                    out[o] = raw[rb + x * 4];
                    out[o + 1] = raw[rb + x * 4 + 1];
                    out[o + 2] = raw[rb + x * 4 + 2];
                    out[o + 3] = raw[rb + x * 4 + 3];
                } else {
                    out[o] = raw[rb + x * 8];
                    out[o + 1] = raw[rb + x * 8 + 2];
                    out[o + 2] = raw[rb + x * 8 + 4];
                    out[o + 3] = raw[rb + x * 8 + 6];
                }
            }
        }
    }

    return img;
}
