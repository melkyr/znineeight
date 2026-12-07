// std_pnm.zig — Z98 std lib: binary PNM decoder (design §6, §7.7).
//
// Contract: `decode(src, arena, max_pixels) PnmError!Image`. Accepts binary PGM
// (P5) and binary PPM (P6) with 1 <= maxval <= 255 and writes canonical
// top-down tightly packed RGBA8 (stride = w*4). P5 expands one gray sample to
// R=G=B and P6 maps RGB triplets in order; alpha is always 255. Header comments
// (`#` to end of line) are skipped between tokens, and the single whitespace
// character after maxval is consumed as the raster delimiter (a CRLF pair is
// treated as one delimiter). Samples are scaled from 0..maxval to 0..255 so the
// full output range is used; maxval 255 is an exact pass-through.
//
// ASCII PNM (P1/P2/P3), binary PBM (P4), PAM (P7), and maxval > 255 are cleanly
// `Unsupported`. Malformed/truncated headers and rasters are `BadHeader`; a
// `w*h` over max_pixels is `TooLarge` before allocation.
//
// The raster is copied row-major straight into the output image, so only the
// image itself is allocated from the caller's arena and there is no hidden heap.
// §6's 16 KiB row-buffer cap names PNG/GIF only and is not applied here.

const std = @import("std");
const std_image = @import("std_image.zig");

const Arena = std.arena.Arena;
const Image = std_image.Image;

pub const PnmError = error{ BadHeader, Unsupported, TooLarge, OutOfMemory };

const Parser = struct {
    src: []const u8,
    pos: usize,
};

fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == 11 or c == 12;
}

fn skipHeaderSpace(p: *Parser) void {
    while (p.pos < p.src.len) {
        const c = p.src[p.pos];
        if (isSpace(c)) {
            p.pos += 1;
            continue;
        }
        if (c == '#') {
            while (p.pos < p.src.len) {
                const d = p.src[p.pos];
                p.pos += 1;
                if (d == '\n' or d == '\r') break;
            }
            continue;
        }
        break;
    }
}

fn readUInt(p: *Parser) PnmError!u32 {
    skipHeaderSpace(p);
    if (p.pos >= p.src.len) return error.BadHeader;
    var v: u64 = 0;
    var any = false;
    while (p.pos < p.src.len) {
        const c = p.src[p.pos];
        if (c < '0' or c > '9') break;
        any = true;
        v = v * 10 + @intCast(u64, c - '0');
        if (v > 2147483647) return error.BadHeader;
        p.pos += 1;
    }
    if (!any) return error.BadHeader;
    return @intCast(u32, v);
}

fn mapSample(v: u8, maxval: u32) u8 {
    if (maxval == 255) return v;
    return @intCast(u8, (@intCast(u64, v) * 255) / @intCast(u64, maxval));
}

// Decode a binary PGM/PPM stream into top-down tightly packed RGBA8.
pub fn decode(src: []const u8, arena: *Arena, max_pixels: i32) PnmError!Image {
    if (src.len < 2) return error.BadHeader;
    if (src[0] != 'P') return error.BadHeader;
    const kind: u8 = src[1];
    if (kind == '1' or kind == '2' or kind == '3' or kind == '4' or kind == '7') {
        return error.Unsupported;
    }
    if (kind != '5' and kind != '6') return error.BadHeader;
    const chans: usize = if (kind == '6') 3 else 1;

    var p = Parser{ .src = src, .pos = 2 };
    const w32 = try readUInt(&p);
    const h32 = try readUInt(&p);
    const maxval = try readUInt(&p);
    if (w32 == 0 or h32 == 0) return error.BadHeader;
    if (maxval == 0) return error.BadHeader;
    if (maxval > 255) return error.Unsupported;

    if (p.pos >= src.len) return error.BadHeader;
    const delim = src[p.pos];
    if (delim == '\r') {
        p.pos += 1;
        if (p.pos < src.len and src[p.pos] == '\n') p.pos += 1;
    } else if (isSpace(delim)) {
        p.pos += 1;
    } else {
        return error.BadHeader;
    }

    const w: usize = @intCast(usize, w32);
    const h: usize = @intCast(usize, h32);
    const npix: i64 = @intCast(i64, w) * @intCast(i64, h);
    if (npix > @intCast(i64, max_pixels)) return error.TooLarge;

    const sample_count: usize = @intCast(usize, npix) * chans;
    if (sample_count > src.len - p.pos) return error.BadHeader;

    const out_bytes: usize = @intCast(usize, npix) * 4;
    const raw_out = std.arena.alloc(arena, out_bytes) catch return error.OutOfMemory;
    const out = raw_out[0..out_bytes];

    var si: usize = p.pos;
    var o: usize = 0;
    if (chans == 1) {
        var k: usize = 0;
        while (k < npix) : (k += 1) {
            const g = src[si];
            if (@intCast(u32, g) > maxval) return error.BadHeader;
            const v = mapSample(g, maxval);
            out[o] = v;
            out[o + 1] = v;
            out[o + 2] = v;
            out[o + 3] = 255;
            si += 1;
            o += 4;
        }
    } else {
        var k: usize = 0;
        while (k < npix) : (k += 1) {
            const r = src[si];
            const g = src[si + 1];
            const b = src[si + 2];
            if (@intCast(u32, r) > maxval or @intCast(u32, g) > maxval
                or @intCast(u32, b) > maxval) {
                return error.BadHeader;
            }
            out[o] = mapSample(r, maxval);
            out[o + 1] = mapSample(g, maxval);
            out[o + 2] = mapSample(b, maxval);
            out[o + 3] = 255;
            si += 3;
            o += 4;
        }
    }

    return Image{
        .w = @intCast(i32, w32),
        .h = @intCast(i32, h32),
        .stride = w * 4,
        .pixels = out,
        .fmt = std_image.RGBA8,
    };
}
