// stdlib_bmp_write_xmod — STDLIB std_bmp (M1 spec §8.7) GREEN fixture.
//
// Contract: streaming 1-bit and 24-bit BMP writer. 14-byte BITMAPFILEHEADER,
// 40-byte BITMAPINFOHEADER, little-endian fields, bottom-up rows, 4-byte row
// padding, 1-bit MSB-first pixels (non-multiple-of-8 width 3), 24-bit BGR.
// The caller opens a writable std_file.File and writes rows bottom-up; the
// header sets width/height/bpp/row_stride/rows_written, writeRow requires
// row.len == row_stride and rows_written < height, finish requires
// rows_written == height and flushes without closing the caller's file.
//
// The fixtures are 3x2 1-bit (off 62, row stride 4, image size 8) and 2x2
// 24-bit (off 54, row stride 8, image size 16), each 70 bytes with a 70-byte
// bfSize. Both files are compared byte-for-byte against literal expected bytes.
//
// GREEN (contract): deterministic byte-exact stdout (RUNRC=0):
// bmp 1bit off 62 size 70 bisize 40 width 3 height 2 planes 1 bpp 1 comp 0 stride 4 isize 8
// bmp 1bit bytes ok
// bmp 24bit off 54 size 70 bisize 40 width 2 height 2 planes 1 bpp 24 comp 0 stride 8 isize 16
// bmp 24bit bytes ok
// bmp validation ok
// bmp ok
const std = @import("std");
const f = @import("std_file.zig");
const bmp = @import("std_bmp.zig");
const arena_mod = @import("std_arena.zig");

var g_storage: [65536]u8 = undefined;
var g_arena = arena_mod.init(g_storage[0..]);

// 3x2 1-bit: 14+40+8 palette + 2 rows * 4 bytes. Bottom-up file order, so the
// 0x80 bottom row precedes the 0x40 top row. Width 3 leaves five zero pad bits.
const want1 = [_]u8{
    0x42, 0x4d, 0x46, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x3e, 0x00, 0x00, 0x00,
    0x28, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0xff, 0xff, 0xff, 0x00,
    0x80, 0x00, 0x00, 0x00,
    0x40, 0x00, 0x00, 0x00,
};

// 2x2 24-bit: 54-byte header + 2 BGR rows padded to 8 bytes. Bottom-up file
// order; top row RGB (1,2,3),(4,5,6), bottom row RGB (7,8,9),(10,11,12).
const want24 = [_]u8{
    0x42, 0x4d, 0x46, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x36, 0x00, 0x00, 0x00,
    0x28, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x01, 0x00, 0x18, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x09, 0x08, 0x07, 0x0c, 0x0b, 0x0a, 0x00, 0x00,
    0x03, 0x02, 0x01, 0x06, 0x05, 0x04, 0x00, 0x00,
};

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn le16(b: []const u8, off: usize) u16 {
    var v: u16 = @intCast(u16, b[off]);
    v = v | (@intCast(u16, b[off + 1]) << 8);
    return v;
}

fn le32(b: []const u8, off: usize) u32 {
    var v: u32 = @intCast(u32, b[off]);
    v = v | (@intCast(u32, b[off + 1]) << 8);
    v = v | (@intCast(u32, b[off + 2]) << 16);
    v = v | (@intCast(u32, b[off + 3]) << 24);
    return v;
}

fn writeUnsigned(v: u64) void {
    if (v == 0) {
        std.io.writeByte('0');
        return;
    }
    var buf: [20]u8 = undefined;
    var n: usize = 0;
    var x = v;
    while (x > 0) {
        buf[n] = '0' + @intCast(u8, x % 10);
        n += 1;
        x = x / 10;
    }
    while (n > 0) {
        n -= 1;
        std.io.writeByte(buf[n]);
    }
}

fn checkImage(label: []const u8, path: []const u8, want: []const u8,
    off: u32, w: u32, h: u32, bpp: u32, stride: u32, isize: u32) void {
    var got = f.readAll(&g_arena, path) catch @panic("readAll");
    ck(got.len == want.len, "file length");
    var i: usize = 0;
    while (i < want.len) : (i += 1) ck(got[i] == want[i], "file bytes");

    ck(got[0] == 'B' and got[1] == 'M', "bfType BM");
    ck(le32(got[0..], 2) == @intCast(u32, want.len), "bfSize");
    ck(le32(got[0..], 10) == off, "bfOffBits");
    ck(le32(got[0..], 14) == 40, "biSize");
    ck(le32(got[0..], 18) == w, "biWidth");
    ck(le32(got[0..], 22) == h, "biHeight");
    ck(le16(got[0..], 26) == 1, "biPlanes");
    ck(le16(got[0..], 28) == bpp, "biBitCount");
    ck(le32(got[0..], 30) == 0, "biCompression");
    ck(le32(got[0..], 34) == isize, "biSizeImage");
    ck(((w * bpp + 31) / 32) * 4 == stride, "row stride formula");

    std.io.write("bmp ");
    std.io.write(label);
    std.io.write(" off ");
    writeUnsigned(@intCast(u64, le32(got[0..], 10)));
    std.io.write(" size ");
    writeUnsigned(@intCast(u64, le32(got[0..], 2)));
    std.io.write(" bisize ");
    writeUnsigned(@intCast(u64, le32(got[0..], 14)));
    std.io.write(" width ");
    writeUnsigned(@intCast(u64, le32(got[0..], 18)));
    std.io.write(" height ");
    writeUnsigned(@intCast(u64, le32(got[0..], 22)));
    std.io.write(" planes ");
    writeUnsigned(@intCast(u64, le16(got[0..], 26)));
    std.io.write(" bpp ");
    writeUnsigned(@intCast(u64, le16(got[0..], 28)));
    std.io.write(" comp ");
    writeUnsigned(@intCast(u64, le32(got[0..], 30)));
    std.io.write(" stride ");
    writeUnsigned(@intCast(u64, stride));
    std.io.write(" isize ");
    writeUnsigned(@intCast(u64, le32(got[0..], 34)));
    std.io.writeByte('\n');

    std.io.write("bmp ");
    std.io.write(label);
    std.io.write(" bytes ok\n");
}

pub fn main() void {
    var file = f.open(&g_arena, "t_bmp1.bmp", f.Mode.Write) catch @panic("open1");
    var w: bmp.BmpWriter = undefined;
    w.file = &file;
    bmp.write1BitHeader(&w, 3, 2) catch @panic("header1");

    const bottom1 = [_]u8{ 0x80, 0x00, 0x00, 0x00 };
    const top1 = [_]u8{ 0x40, 0x00, 0x00, 0x00 };
    bmp.writeRow(&w, bottom1[0..]) catch @panic("row1 bottom");

    const short_row = [_]u8{ 0x80, 0x00, 0x00 };
    var bad = false;
    bmp.writeRow(&w, short_row[0..]) catch |err| { bad = err == error.InvalidSize; };
    ck(bad, "short row InvalidSize");

    bad = false;
    bmp.finish(&w) catch |err| { bad = err == error.InvalidSize; };
    ck(bad, "unfinished finish InvalidSize");

    bmp.writeRow(&w, top1[0..]) catch @panic("row1 top");

    const extra_row = [_]u8{ 0x00, 0x00, 0x00, 0x00 };
    bad = false;
    bmp.writeRow(&w, extra_row[0..]) catch |err| { bad = err == error.InvalidSize; };
    ck(bad, "extra row InvalidSize");

    bmp.finish(&w) catch @panic("finish1");

    bad = false;
    bmp.write1BitHeader(&w, 0, 2) catch |err| { bad = err == error.InvalidSize; };
    ck(bad, "zero width InvalidSize");
    bad = false;
    bmp.write1BitHeader(&w, 3, -1) catch |err| { bad = err == error.InvalidSize; };
    ck(bad, "negative height InvalidSize");

    f.close(&file);
    checkImage("1bit", "t_bmp1.bmp", want1[0..], 62, 3, 2, 1, 4, 8);

    var file24 = f.open(&g_arena, "t_bmp24.bmp", f.Mode.Write) catch @panic("open24");
    var w24: bmp.BmpWriter = undefined;
    w24.file = &file24;
    bmp.write24Header(&w24, 2, 2) catch @panic("header24");

    const bottom24 = [_]u8{ 0x09, 0x08, 0x07, 0x0c, 0x0b, 0x0a, 0x00, 0x00 };
    const top24 = [_]u8{ 0x03, 0x02, 0x01, 0x06, 0x05, 0x04, 0x00, 0x00 };
    bmp.writeRow(&w24, bottom24[0..]) catch @panic("row24 bottom");
    bmp.writeRow(&w24, top24[0..]) catch @panic("row24 top");
    bmp.finish(&w24) catch @panic("finish24");
    f.close(&file24);
    checkImage("24bit", "t_bmp24.bmp", want24[0..], 54, 2, 2, 24, 8, 16);

    f.remove("t_bmp1.bmp") catch {};
    f.remove("t_bmp24.bmp") catch {};
    std.io.write("bmp validation ok\n");
    std.io.write("bmp ok\n");
}
