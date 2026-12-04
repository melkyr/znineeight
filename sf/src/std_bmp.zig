// std_bmp.zig — Z98 std lib L5: streaming 1-bit / 24-bit BMP writer (M1 §8.7).
//
// Contract: the caller opens a writable std_file.File and stores it in
// BmpWriter.file; the header function sets width, height, bpp, row_stride and
// rows_written = 0. writeRow requires row.len == row_stride and
// rows_written < height, then increments rows_written. finish requires
// rows_written == height and flushes the caller's file without closing it.
//
// Format: 14-byte BITMAPFILEHEADER + 40-byte BITMAPINFOHEADER; little-endian
// fields; positive height (bottom-up rows supplied by the caller); row stride
// ((width * bpp + 31) / 32) * 4; 1-bit pixels MSB-first with a black/white
// palette; 24-bit rows BGR zero-padded to 4 bytes. No allocation; any file
// write/flush failure maps to WriteFailed, and contract violations map to
// InvalidSize. OutOfMemory is in the spec error set but the writer never
// allocates.

const std_file = @import("std_file.zig");

pub const BmpError = error{ WriteFailed, InvalidSize, OutOfMemory };

pub const BmpWriter = struct {
    file: *std_file.File,
    width: i32,
    height: i32,
    bpp: u8,
    row_stride: i32,
    rows_written: i32,
};

fn writeAll(w: *BmpWriter, bytes: []const u8) BmpError!void {
    var off: usize = 0;
    while (off < bytes.len) {
        const n = std_file.write(w.file, bytes[off..]) catch return error.WriteFailed;
        if (n == 0) return error.WriteFailed;
        off += n;
    }
}

fn putU16(out: []u8, off: usize, v: u16) void {
    out[off] = @intCast(u8, v & 255);
    out[off + 1] = @intCast(u8, (v >> 8) & 255);
}

fn putU32(out: []u8, off: usize, v: u32) void {
    out[off] = @intCast(u8, v & 255);
    out[off + 1] = @intCast(u8, (v >> 8) & 255);
    out[off + 2] = @intCast(u8, (v >> 16) & 255);
    out[off + 3] = @intCast(u8, (v >> 24) & 255);
}

// Validate the dimensions, set the caller-contract fields, and derive the
// 4-byte-padded row stride with a 64-bit intermediate.
fn setup(w: *BmpWriter, width: i32, height: i32, bpp: u8) BmpError!void {
    if (width <= 0 or height <= 0) return error.InvalidSize;
    const bits: i64 = @intCast(i64, width) * @intCast(i64, bpp);
    const stride: i64 = ((bits + 31) / 32) * 4;
    if (stride > 2147483647) return error.InvalidSize;
    w.width = width;
    w.height = height;
    w.bpp = bpp;
    w.row_stride = @intCast(i32, stride);
    w.rows_written = 0;
}

fn writeHeader(w: *BmpWriter) BmpError!void {
    var offbits: u32 = 54;
    if (w.bpp == 1) offbits = 62;

    const image64: i64 = @intCast(i64, w.row_stride) * @intCast(i64, w.height);
    if (image64 < 0 or image64 > 4294967295) return error.InvalidSize;
    const image: u32 = @intCast(u32, image64);
    const file_size: u32 = offbits + image;

    var fh: [14]u8 = undefined;
    fh[0] = 'B';
    fh[1] = 'M';
    putU32(fh[0..], 2, file_size);
    putU16(fh[0..], 6, 0);
    putU16(fh[0..], 8, 0);
    putU32(fh[0..], 10, offbits);

    var ih: [40]u8 = undefined;
    putU32(ih[0..], 0, 40);
    putU32(ih[0..], 4, @intCast(u32, w.width));
    putU32(ih[0..], 8, @intCast(u32, w.height));
    putU16(ih[0..], 12, 1);
    putU16(ih[0..], 14, @intCast(u16, w.bpp));
    putU32(ih[0..], 16, 0);
    putU32(ih[0..], 20, image);
    putU32(ih[0..], 24, 0);
    putU32(ih[0..], 28, 0);
    var clr_used: u32 = 0;
    if (w.bpp == 1) clr_used = 2;
    putU32(ih[0..], 32, clr_used);
    putU32(ih[0..], 36, 0);

    try writeAll(w, fh[0..]);
    try writeAll(w, ih[0..]);
    if (w.bpp == 1) {
        const palette = [_]u8{ 0, 0, 0, 0, 255, 255, 255, 0 };
        try writeAll(w, palette[0..]);
    }
}

pub fn write1BitHeader(w: *BmpWriter, width: i32, height: i32) BmpError!void {
    try setup(w, width, height, 1);
    try writeHeader(w);
}

pub fn write24Header(w: *BmpWriter, width: i32, height: i32) BmpError!void {
    try setup(w, width, height, 24);
    try writeHeader(w);
}

pub fn writeRow(w: *BmpWriter, row: []const u8) BmpError!void {
    if (w.row_stride <= 0) return error.InvalidSize;
    if (row.len != @intCast(usize, w.row_stride)) return error.InvalidSize;
    if (w.rows_written >= w.height) return error.InvalidSize;
    try writeAll(w, row);
    w.rows_written += 1;
}

pub fn finish(w: *BmpWriter) BmpError!void {
    if (w.rows_written != w.height) return error.InvalidSize;
    std_file.flush(w.file) catch {
        return error.WriteFailed;
    };
}
