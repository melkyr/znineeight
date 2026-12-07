// std_pngenc.zig — Z98 std lib: deterministic RGBA8 PNG encoder (design §7.4).
//
// Contract: `encode(img, out)` writes a PNG (color type 6, bit depth 8) into
// the caller-owned buffer and returns the byte count. There is no compressor:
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

pub const PngEncodeError = error{ TooLarge, OutputFull, OutOfMemory };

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
