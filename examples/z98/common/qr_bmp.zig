// qr_bmp.zig — shared QR/text 1-bit BMP writer for Z98 publish apps
// (P5 Task 26).
//
// Two deterministic BMP shapes are produced here, both bottom-up with the
// std_bmp 1-bit palette (index 0 black, index 1 white):
//
//   - writeQr: QR cells expanded at 4 px/module with the standard 4-module
//     quiet zone. A dark renderCells module (1) clears the pixel bit and a
//     light/quiet module (0) sets it.
//   - writeUrl: a 16 px tall row of 8x16 ROM glyphs for a URL that is longer
//     than std_qr.MAX_URL. The row has a 4-px left/right margin and the glyph
//     pixels clear bits in a 0xFF-filled row.
//
// Shared functions never reset the caller arena; callers keep their existing
// reset semantics. On a header/row/flush/write failure the partial file is
// closed and removed. writeQrSized is the qrtool size-returning variant.
//
// Z98 subset only; direct imports.

const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const bmp = @import("std_bmp.zig");
const qr = @import("std_qr.zig");
const font = @import("std_font8x16.zig");

pub const MAX_CELLS: usize = 2401;
pub const MAX_DIM: usize = 196;
pub const MAX_STRIDE: usize = 64;
pub const MAX_URL_ROW: usize = 2048;

const SCALE: usize = 4;
const BMP_BIT = [8]u8{ 0x80, 0x40, 0x20, 0x10, 0x08, 0x04, 0x02, 0x01 };

// QR writer returning the finished file size, or null if the QR dimensions are
// too large or any header/row/flush write fails.
pub fn writeQrSized(arena: *arena_mod.Arena, path: []const u8, q: *const qr.QrCode) ?i64 {
    const n: usize = @intCast(usize, q.size);
    const cells: usize = n + 8;
    const dim: usize = cells * SCALE;
    if (dim > MAX_DIM) return null;
    const stride: usize = ((dim + 31) / 32) * 4;
    if (stride > MAX_STRIDE) return null;

    var file = file_mod.open(arena, path, file_mod.Mode.Write) catch return null;
    var w: bmp.BmpWriter = undefined;
    w.file = &file;

    var ok = true;
    var out_size: i64 = 0;
    bmp.write1BitHeader(&w, @intCast(i32, dim), @intCast(i32, dim)) catch {
        ok = false;
    };

    var cellbuf: [MAX_CELLS]u8 = undefined;
    var rowbuf: [MAX_STRIDE]u8 = undefined;
    if (ok) {
        qr.renderCells(q, cellbuf[0..], cells);
        var by: usize = 0;
        while (ok and by < dim) : (by += 1) {
            var i: usize = 0;
            while (i < stride) : (i += 1) rowbuf[i] = 0;
            const y: usize = dim - 1 - by;
            const cy: usize = y / SCALE;
            var x: usize = 0;
            while (x < dim) : (x += 1) {
                const cx: usize = x / SCALE;
                if (cellbuf[cy * cells + cx] == 0) {
                    const bi: usize = x >> 3;
                    rowbuf[bi] = rowbuf[bi] | BMP_BIT[x & 7];
                }
            }
            bmp.writeRow(&w, rowbuf[0..stride]) catch {
                ok = false;
            };
        }
    }

    if (ok) {
        bmp.finish(&w) catch {
            ok = false;
        };
    }
    if (ok) {
        out_size = file_mod.size(&file) catch 0;
        if (out_size <= 0) ok = false;
    }
    file_mod.close(&file);
    if (!ok) {
        file_mod.remove(path) catch {};
        return null;
    }
    return out_size;
}

pub fn writeQr(arena: *arena_mod.Arena, path: []const u8, q: *const qr.QrCode) bool {
    return writeQrSized(arena, path, q) != null;
}

pub fn writeQrEncoded(arena: *arena_mod.Arena, path: []const u8, url: []const u8) bool {
    var q: qr.QrCode = undefined;
    qr.encodeBytes(url, &q) catch return false;
    return writeQr(arena, path, &q);
}

// 16 px text BMP for a URL beyond the QR capacity. row_cap is the caller's
// per-app row-buffer cap; a stride above it is rejected before opening.
pub fn writeUrl(arena: *arena_mod.Arena, path: []const u8, url: []const u8, row_cap: usize) bool {
    if (url.len == 0) return false;
    const width: usize = 8 * url.len + 8;
    const height: usize = 16;
    const stride: usize = ((width + 31) / 32) * 4;
    if (stride > row_cap or stride > MAX_URL_ROW) return false;

    var file = file_mod.open(arena, path, file_mod.Mode.Write) catch return false;
    var w: bmp.BmpWriter = undefined;
    w.file = &file;

    var ok = true;
    bmp.write1BitHeader(&w, @intCast(i32, width), @intCast(i32, height)) catch {
        ok = false;
    };

    var row: [MAX_URL_ROW]u8 = undefined;
    var my: usize = 0;
    while (ok and my < height) : (my += 1) {
        var z: usize = 0;
        while (z < stride) : (z += 1) row[z] = 0xFF;
        const gy: usize = height - 1 - my;
        var ci: usize = 0;
        while (ci < url.len) : (ci += 1) {
            var code: u8 = url[ci];
            if (code < 32 or code > 126) code = 32;
            const gi: usize = @intCast(usize, code - 32);
            const bits: u8 = font.GLYPHS[gi][gy];
            if (bits == 0) continue;
            var mask: u8 = 0x80;
            var gx: usize = 0;
            while (gx < 8) : (gx += 1) {
                if ((bits & mask) != 0) {
                    const px: usize = 4 + ci * 8 + gx;
                    const bit: u32 = @intCast(u32, 1) << @intCast(u32, 7 - (px & 7));
                    row[px >> 3] = row[px >> 3] & ~@intCast(u8, bit);
                }
                mask = mask >> 1;
            }
        }
        bmp.writeRow(&w, row[0..stride]) catch {
            ok = false;
        };
    }

    if (ok) {
        bmp.finish(&w) catch {
            ok = false;
        };
    }
    file_mod.close(&file);
    if (!ok) {
        file_mod.remove(path) catch {};
        return false;
    }
    return true;
}

pub fn writeQrOrUrl(arena: *arena_mod.Arena, path: []const u8, url: []const u8, row_cap: usize) bool {
    if (url.len <= qr.MAX_URL) return writeQrEncoded(arena, path, url);
    return writeUrl(arena, path, url, row_cap);
}
