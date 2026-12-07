// std_gif.zig — Z98 std lib L5: GIF87a/89a first-frame decoder (design §6, §7.6).
//
// Contract: `decode(src, arena, max_pixels) GifError!Image`. Accepts GIF87a and
// GIF89a, decodes the first image descriptor into canonical top-down tightly
// packed RGBA8 (stride = w*4), and ignores any later frames. The logical screen
// is the output canvas; a first frame smaller than the screen is composited at
// its left/top offset over the global background palette colour (or transparent
// black when there is no global colour table).
//
// LZW supports the full GIF alphabet: clear at 4096, dictionary freeze when a
// stream never clears at 4096, KwKwK, the 3..12-bit code-width boundaries, and
// codes that span any number of data sub-blocks. Global and local colour tables
// are honoured (a local table overrides the global one for its frame), and a
// graphic control extension supplies the transparent index for the next frame.
// The four-pass interlace row order is mapped back to normal top-down rows.
//
// Memory follows §6: the caller's arena holds only the output image; LZW state
// is fixed local storage (8 KiB `u16[4096]` prefix, 4 KiB suffix, 4 KiB
// expansion stack; 16 KiB total) and no full index image or extra output row
// buffer is allocated. `w*h > max_pixels` or a source index row wider than
// 16 KiB is `TooLarge` before any pixel allocation. There is no hidden heap.

const std = @import("std");
const std_image = @import("std_image.zig");

const Arena = std.arena.Arena;
const Image = std_image.Image;

pub const GifError = error{ BadHeader, BadLzw, BadTable, Unsupported, TooLarge, OutOfMemory };


const MAX_CODES: usize = 4096;
const MAX_ROWBYTES: usize = 16384;

fn getU16LE(src: []const u8, off: usize) u16 {
    const lo: u16 = @intCast(u16, src[off]);
    const hi: u16 = @intCast(u16, src[off + 1]);
    return lo | (hi << 8);
}

fn isGifMagic(src: []const u8) bool {
    if (src[0] != 'G' or src[1] != 'I' or src[2] != 'F') return false;
    if (src[3] != '8') return false;
    if (src[4] != '7' and src[4] != '9') return false;
    return src[5] == 'a';
}

fn palEntries(flags: u8) usize {
    const bits: u32 = @intCast(u32, flags & 7);
    return @intCast(usize, @intCast(u32, 2) << bits);
}

// Reads data sub-blocks lazily, so an LZW code may straddle any sub-block edge.
const BlockReader = struct {
    src: []const u8,
    pos: usize,
    left: usize,
    bad: bool,
};

fn blockNext(r: *BlockReader) ?u8 {
    while (r.left == 0) {
        if (r.pos >= r.src.len) {
            r.bad = true;
            return null;
        }
        const sz: usize = @intCast(usize, r.src[r.pos]);
        r.pos += 1;
        if (sz == 0) return null;
        if (sz > r.src.len - r.pos) {
            r.bad = true;
            return null;
        }
        r.left = sz;
    }
    const b: u8 = r.src[r.pos];
    r.pos += 1;
    r.left -= 1;
    return b;
}

// Skips a sub-block chain and returns the offset just past its 0 terminator.
fn skipBlocks(src: []const u8, start: usize) GifError!usize {
    var pos = start;
    while (true) {
        if (pos >= src.len) return error.BadHeader;
        const sz: usize = @intCast(usize, src[pos]);
        pos += 1;
        if (sz == 0) return pos;
        if (sz > src.len - pos) return error.BadHeader;
        pos += sz;
    }
    return error.BadHeader;
}

const Frame = struct {
    src: []const u8,
    left: usize,
    top: usize,
    w: usize,
    h: usize,
    pal: []const u8,
    pal_entries: usize,
    interlaced: bool,
    min_code: u8,
    has_trans: bool,
    trans_index: u8,
};

fn writeIndex(out: []u8, stride: usize, canvas_w: usize, canvas_h: usize,
    f: Frame, cx: usize, cy: usize, idx: u8) GifError!void {
    const pi: usize = @intCast(usize, idx);
    if (pi >= f.pal_entries) return error.BadTable;
    if (cx >= canvas_w or cy >= canvas_h) return error.BadHeader;
    const o: usize = cy * stride + cx * 4;
    out[o] = f.pal[pi * 3];
    out[o + 1] = f.pal[pi * 3 + 1];
    out[o + 2] = f.pal[pi * 3 + 2];
    if (f.has_trans and idx == f.trans_index) {
        out[o + 3] = 0;
    } else {
        out[o + 3] = 255;
    }
}

// Decodes the LZW stream into the already-cleared output canvas. Returns after
// the end code once exactly f.w*f.h pixels have been written.
fn decodeLzw(out: []u8, stride: usize, canvas_w: usize, canvas_h: usize,
    f: Frame, arena: *Arena) GifError!void {
    _ = arena;

    if (f.min_code < 2 or f.min_code > 8) return error.BadLzw;

    var prefix: [MAX_CODES]u16 = undefined;
    var suffix: [MAX_CODES]u8 = undefined;
    var stack: [MAX_CODES]u8 = undefined;

    const clear: u16 = @intCast(u16, @intCast(u32, 1) << @intCast(u32, f.min_code));
    const end_code: u16 = clear + 1;
    var next: usize = @intCast(usize, end_code) + 1;
    var code_size: u8 = f.min_code + 1;
    var prev: i32 = -1;

    var total: usize = 0;
    const expected: usize = f.w * f.h;

    var ipass: usize = 0;
    var iy: usize = 0;
    var ix: usize = 0;

    var rd = BlockReader{ .src = f.src, .pos = 0, .left = 0, .bad = false };
    var bitbuf: u32 = 0;
    var bitcnt: u8 = 0;
    var done = false;

    while (!done) {
        while (bitcnt < code_size) {
            const b = blockNext(&rd) orelse {

                return error.BadLzw;
            };
            bitbuf |= @intCast(u32, b) << @intCast(u32, bitcnt);
            bitcnt += 8;
        }
        const mask: u32 = (@intCast(u32, 1) << @intCast(u32, code_size)) - 1;
        const code_u: u32 = bitbuf & mask;
        bitbuf = bitbuf >> @intCast(u32, code_size);
        bitcnt -= code_size;
        const code: u16 = @intCast(u16, code_u);

        if (code == clear) {
            next = @intCast(usize, end_code) + 1;
            code_size = f.min_code + 1;
            prev = -1;
            continue;
        }
        if (code == end_code) break;

        var first: u8 = 0;
        if (prev < 0) {
            if (code >= clear) {

                return error.BadLzw;
            }
            first = @intCast(u8, code);
            total += 1;
            if (total > expected) {

                return error.BadLzw;
            }
            try emitPixel(out, stride, canvas_w, canvas_h, f, &ipass, &iy, &ix, total - 1, first);
            prev = @intCast(i32, code);
        } else {
            const cur: usize = @intCast(usize, code);
            const kwkwk = cur == next;
            if (cur > next) {

                return error.BadLzw;
            }

            var sp: usize = 0;
            var c: usize = cur;
            if (kwkwk) c = @intCast(usize, prev);
            while (c >= @intCast(usize, clear)) {
                if (c >= next) {

                    return error.BadLzw;
                }
                if (sp >= MAX_CODES) {

                    return error.BadLzw;
                }
                stack[sp] = suffix[c];
                sp += 1;
                c = @intCast(usize, prefix[c]);
            }
            first = @intCast(u8, c);
            if (sp >= MAX_CODES) {

                return error.BadLzw;
            }
            stack[sp] = first;
            sp += 1;

            while (sp > 0) {
                sp -= 1;
                total += 1;
                if (total > expected) {

                    return error.BadLzw;
                }
                try emitPixel(out, stride, canvas_w, canvas_h, f, &ipass, &iy, &ix, total - 1, stack[sp]);
            }
            if (kwkwk) {
                total += 1;
                if (total > expected) {

                    return error.BadLzw;
                }
                try emitPixel(out, stride, canvas_w, canvas_h, f, &ipass, &iy, &ix, total - 1, first);
            }

            if (next < MAX_CODES) {
                prefix[next] = @intCast(u16, prev);
                suffix[next] = first;
                next += 1;
                const lim: usize = @intCast(usize, 1) << @intCast(usize, code_size);
                if (next == lim and code_size < 12) code_size += 1;
            }
            prev = @intCast(i32, cur);
        }

        if (total == expected) done = true;
    }

    if (total != expected) {

        return error.BadLzw;
    }
}

// Advances the interlace cursor after writing linear pixel `k`. For
// non-interlaced frames the row/column come straight from `k`.
fn emitPixel(out: []u8, stride: usize, canvas_w: usize, canvas_h: usize,
    f: Frame, ipass: *usize, iy: *usize, ix: *usize, k: usize,
    idx: u8) GifError!void {
    var x: usize = 0;
    var y: usize = 0;
    if (f.interlaced) {
        x = ix.*;
        y = iy.*;
        const wy = y;
        ix.* += 1;
        if (ix.* == f.w) {
            ix.* = 0;
            const starts = [_]usize{ 0, 4, 2, 1 };
            const steps = [_]usize{ 8, 8, 4, 2 };
            var ny = y + steps[ipass.*];
            while (ny >= f.h) {
                ipass.* += 1;
                if (ipass.* >= 4) {
                    ny = 0;
                    break;
                }
                ny = starts[ipass.*];
            }
            iy.* = ny;
        }
        try writeIndex(out, stride, canvas_w, canvas_h, f, f.left + x, f.top + wy, idx);
        return;
    } else {
        x = k % f.w;
        y = k / f.w;
    }
    try writeIndex(out, stride, canvas_w, canvas_h, f, f.left + x, f.top + y, idx);
}

fn decodeFrame(src: []const u8, pos0: usize, canvas_w: usize, canvas_h: usize,
    gct: []const u8, gct_size: usize, bg_index: u8,
    has_trans: bool, trans_index: u8, arena: *Arena) GifError!Image {
    var pos = pos0;
    if (src.len - pos < 9) return error.BadHeader;
    const left: usize = @intCast(usize, getU16LE(src, pos));
    const top: usize = @intCast(usize, getU16LE(src, pos + 2));
    const fw: usize = @intCast(usize, getU16LE(src, pos + 4));
    const fh: usize = @intCast(usize, getU16LE(src, pos + 6));
    const ipacked: u8 = src[pos + 8];
    pos += 9;
    if (fw == 0 or fh == 0) return error.BadHeader;
    if (fw > MAX_ROWBYTES) return error.TooLarge;
    if (left > canvas_w or fw > canvas_w - left) return error.BadHeader;
    if (top > canvas_h or fh > canvas_h - top) return error.BadHeader;

    var lct: [768]u8 = undefined;
    var lct_size: usize = 0;
    if ((ipacked & 0x80) != 0) {
        lct_size = palEntries(ipacked);
        const need: usize = lct_size * 3;
        if (need > src.len - pos) return error.BadHeader;
        var i: usize = 0;
        while (i < need) : (i += 1) lct[i] = src[pos + i];
        pos += need;
    }
    const interlaced: bool = (ipacked & 0x40) != 0;

    var pal: []const u8 = gct;
    var pal_size: usize = gct_size;
    if (lct_size > 0) {
        pal = lct[0 .. lct_size * 3];
        pal_size = lct_size;
    }
    if (pal_size == 0) return error.BadTable;

    const stride: usize = canvas_w * 4;
    const out_bytes: usize = stride * canvas_h;
    const raw = std.arena.alloc(arena, out_bytes) catch return error.OutOfMemory;
    const out = raw[0..out_bytes];

    var br: u8 = 0;
    var bg: u8 = 0;
    var bb: u8 = 0;
    var ba: u8 = 0;
    if (gct_size > 0) {
        var bi: usize = @intCast(usize, bg_index);
        if (bi >= gct_size) bi = 0;
        br = gct[bi * 3];
        bg = gct[bi * 3 + 1];
        bb = gct[bi * 3 + 2];
        ba = 255;
    }
    var q: usize = 0;
    while (q < out_bytes) : (q += 4) {
        out[q] = br;
        out[q + 1] = bg;
        out[q + 2] = bb;
        out[q + 3] = ba;
    }

    if (pos >= src.len) return error.BadHeader;
    const min_code: u8 = src[pos];
    pos += 1;

    const frame = Frame{
        .src = src[pos..],
        .left = left,
        .top = top,
        .w = fw,
        .h = fh,
        .pal = pal,
        .pal_entries = pal_size,
        .interlaced = interlaced,
        .min_code = min_code,
        .has_trans = has_trans,
        .trans_index = trans_index,
    };
    try decodeLzw(out, stride, canvas_w, canvas_h, frame, arena);

    return Image{
        .w = @intCast(i32, canvas_w),
        .h = @intCast(i32, canvas_h),
        .stride = stride,
        .pixels = out,
        .fmt = std_image.RGBA8,
    };
}

// Decode the first frame of a GIF87a/GIF89a stream into RGBA8.
pub fn decode(src: []const u8, arena: *Arena, max_pixels: i32) GifError!Image {
    if (src.len < 13) return error.BadHeader;
    if (!isGifMagic(src)) return error.BadHeader;

    const sw16 = getU16LE(src, 6);
    const sh16 = getU16LE(src, 8);
    if (sw16 == 0 or sh16 == 0) return error.BadHeader;

    const canvas_w: usize = @intCast(usize, sw16);
    const canvas_h: usize = @intCast(usize, sh16);
    const npix: i64 = @intCast(i64, canvas_w) * @intCast(i64, canvas_h);
    if (npix > @intCast(i64, max_pixels)) return error.TooLarge;
    if (canvas_w > MAX_ROWBYTES) return error.TooLarge;

    const flags: u8 = src[10];
    const bg_index: u8 = src[11];
    const gct_size: usize = if ((flags & 0x80) != 0) palEntries(flags) else 0;

    var gct: [768]u8 = undefined;
    var pos: usize = 13;
    if (gct_size > 0) {
        const need: usize = gct_size * 3;
        if (need > src.len - pos) return error.BadHeader;
        var i: usize = 0;
        while (i < need) : (i += 1) gct[i] = src[pos + i];
        pos += need;
    }

    var has_trans = false;
    var trans_index: u8 = 0;

    while (pos < src.len) {
        const block: u8 = src[pos];
        if (block == 0x21) {
            pos += 1;
            if (pos >= src.len) return error.BadHeader;
            const label: u8 = src[pos];
            pos += 1;
            if (label == 0xF9) {
                if (pos >= src.len) return error.BadHeader;
                const sz: usize = @intCast(usize, src[pos]);
                pos += 1;
                if (sz != 4) return error.BadHeader;
                if (src.len - pos < 4) return error.BadHeader;
                const gce: u8 = src[pos];
                const ti: u8 = src[pos + 3];
                pos += 4;
                if ((gce & 1) != 0) {
                    has_trans = true;
                    trans_index = ti;
                } else {
                    has_trans = false;
                }
                pos = try skipBlocks(src, pos);
            } else {
                pos = try skipBlocks(src, pos);
            }
        } else if (block == 0x2C) {
            pos += 1;
            return decodeFrame(src, pos, canvas_w, canvas_h,
                gct[0 .. gct_size * 3], gct_size, bg_index,
                has_trans, trans_index, arena);
        } else if (block == 0x3B) {
            return error.BadHeader;
        } else {
            return error.BadHeader;
        }
    }
    return error.BadHeader;
}
