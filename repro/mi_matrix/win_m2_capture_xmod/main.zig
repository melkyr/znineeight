// win_m2_capture_xmod — Windows-only cross/Wine evidence for spec §8.7.
//
// Captures the Xvfb 1024x768 screen through std_gdi_capture.screen, attempts
// the optional drawCursor, writes the top-down DIB to a 24-bit BMP through
// std_bmp (rows reversed to bottom-up file order), then parses the header back
// for width/height/bpp/stride/header/file size. Hardware pixel check remains
// PENDING. This program is cross-built, not part of the native fixture gate.
const std = @import("std");
const f = @import("std_file.zig");
const bmp = @import("std_bmp.zig");
const cap = @import("std_gdi_capture.zig");
const arena_mod = @import("std_arena.zig");

const PATH: []const u8 = "p5m2_capture.bmp";

var g_storage: [65536]u8 = undefined;
var g_arena = arena_mod.init(g_storage[0..]);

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

pub fn main() void {
    var c = cap.screen(&g_arena) catch |e| {
        if (e == error.TooLarge) @panic("capture TooLarge");
        if (e == error.ScreenFailed) @panic("capture ScreenFailed");
        if (e == error.DibFailed) @panic("capture DibFailed");
        if (e == error.BltFailed) @panic("capture BltFailed");
        @panic("capture failed");
    };

    var cursor_ok = true;
    cap.drawCursor(&c) catch |e| {
        if (e == error.CursorFailed) cursor_ok = false;
    };

    var file = f.open(&g_arena, PATH, f.Mode.Write) catch @panic("open write");
    var w: bmp.BmpWriter = undefined;
    w.file = &file;
    bmp.write24Header(&w, c.width, c.height) catch @panic("bmp header");

    var y: i32 = c.height - 1;
    while (y >= 0) : (y -= 1) {
        const off: usize = @intCast(usize, y) * @intCast(usize, c.stride);
        const end: usize = off + @intCast(usize, c.stride);
        bmp.writeRow(&w, c.pixels[off..end]) catch @panic("bmp row");
    }
    bmp.finish(&w) catch @panic("bmp finish");
    f.close(&file);

    var rf = f.open(&g_arena, PATH, f.Mode.Read) catch @panic("open read");
    var hdr: [54]u8 = undefined;
    var got: usize = 0;
    while (got < 54) {
        const r = f.read(&rf, hdr[got..54]) catch @panic("read header");
        if (r == 0) @panic("short header");
        got += r;
    }
    const fsize = f.size(&rf) catch @panic("file size");
    f.close(&rf);

    ck(hdr[0] == 'B' and hdr[1] == 'M', "bfType BM");
    const header = le32(hdr[0..], 10);
    const width = le32(hdr[0..], 18);
    const height = le32(hdr[0..], 22);
    const bpp = le16(hdr[0..], 28);
    const isize = le32(hdr[0..], 34);
    const stride = isize / height;

    ck(width == 1024, "width 1024");
    ck(height == 768, "height 768");
    ck(bpp == 24, "bpp 24");
    ck(stride == 3072, "stride 3072");
    ck(header == 54, "header 54");
    ck(fsize == @intCast(i64, 54 + 768 * 3072), "file size");

    std.io.write("capture width=");
    writeUnsigned(@intCast(u64, width));
    std.io.write(" height=");
    writeUnsigned(@intCast(u64, height));
    std.io.write(" bpp=");
    writeUnsigned(@intCast(u64, bpp));
    std.io.write(" stride=");
    writeUnsigned(@intCast(u64, stride));
    std.io.write(" header=");
    writeUnsigned(@intCast(u64, header));
    std.io.write(" size=");
    writeUnsigned(@intCast(u64, fsize));
    std.io.writeByte('\n');

    if (cursor_ok) {
        std.io.write("cursor ok\n");
    } else {
        std.io.write("cursor unavailable\n");
    }

    cap.release(&c);
    f.remove(PATH) catch {};
    std.io.write("capture ok\n");
}
