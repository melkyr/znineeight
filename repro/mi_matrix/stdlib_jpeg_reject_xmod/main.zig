// stdlib_jpeg_reject_xmod — STDLIB std_jpeg (M3 spec §7.5) reject GREEN fixture.
//
// Pins the decoder's clean failure taxonomy:
//   - progressive SOF2                    -> Unsupported
//   - arithmetic SOF9                     -> Unsupported
//   - 12-bit sample precision (SOF0)      -> Unsupported
//   - truncated entropy scan              -> BadHuffman
//   - truncated marker sequence           -> BadHeader
//
// The truncated cases start from a complete, valid 8x8 baseline grayscale JPEG
// built below and cut either the final entropy byte + EOI or the stream in the
// middle of the first marker.
//
// GREEN (contract): deterministic byte-exact stdout with RUNRC=0, ending in
// `jpeg reject ok`.
const std = @import("std");
const jpeg = @import("std_jpeg.zig");
const image = @import("std_image.zig");

var g_buf: [1024]u8 = undefined;
var g_backing: [1048576]u8 = undefined;
var g_scratch: [1048576]u8 = undefined;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn errorName(e: jpeg.JpegError) []const u8 {
    if (e == error.BadHeader) {
        var v: []const u8 = "BadHeader";
        return v;
    }
    if (e == error.BadHuffman) {
        var v: []const u8 = "BadHuffman";
        return v;
    }
    if (e == error.BadCoefficient) {
        var v: []const u8 = "BadCoefficient";
        return v;
    }
    if (e == error.Unsupported) {
        var v: []const u8 = "Unsupported";
        return v;
    }
    if (e == error.TooLarge) {
        var v: []const u8 = "TooLarge";
        return v;
    }
    var v: []const u8 = "OutOfMemory";
    return v;
}

fn expectError(label: []const u8, src: []const u8, ar: *std.arena.Arena,
    scratch: *std.arena.Arena, want: jpeg.JpegError) void {
    const im = jpeg.decode(src, ar, scratch, image.max_pixels) catch |e| {
        ck(e == want, label);
        std.io.write(label);
        std.io.write(" ");
        std.io.write(errorName(e));
        std.io.write("\n");
        return;
    };
    _ = im;
    ck(false, label);
}

const W = struct {
    out: []u8,
    pos: usize,
};

fn putU8(w: *W, v: u8) void {
    w.out[w.pos] = v;
    w.pos += 1;
}

fn putU16BE(w: *W, v: u16) void {
    w.out[w.pos] = @intCast(u8, (v >> 8) & 255);
    w.out[w.pos + 1] = @intCast(u8, v & 255);
    w.pos += 2;
}

fn beginMarker(w: *W, m: u8) usize {
    putU8(w, 0xFF);
    putU8(w, m);
    const lp = w.pos;
    putU16BE(w, 0);
    return lp;
}

fn endMarker(w: *W, lp: usize) void {
    const n = w.pos - lp;
    w.out[lp] = @intCast(u8, (n >> 8) & 255);
    w.out[lp + 1] = @intCast(u8, n & 255);
}

fn buildSof(w: *W, marker: u8, precision: u8) void {
    putU8(w, 0xFF);
    putU8(w, 0xD8);
    const lp = beginMarker(w, marker);
    putU8(w, precision);
    putU16BE(w, 8);
    putU16BE(w, 8);
    putU8(w, 1);
    putU8(w, 1);
    putU8(w, 0x11);
    putU8(w, 0);
    endMarker(w, lp);
    putU8(w, 0xFF);
    putU8(w, 0xD9);
}

fn buildValid(w: *W) void {
    putU8(w, 0xFF);
    putU8(w, 0xD8);

    var lp = beginMarker(w, 0xDB);
    putU8(w, 0x00);
    var i: usize = 0;
    while (i < 64) : (i += 1) putU8(w, 8);
    endMarker(w, lp);

    lp = beginMarker(w, 0xC4);
    putU8(w, 0x00);
    i = 0;
    while (i < 16) : (i += 1) {
        if (i == 3) putU8(w, 12) else putU8(w, 0);
    }
    i = 0;
    while (i < 12) : (i += 1) putU8(w, @intCast(u8, i));
    endMarker(w, lp);

    lp = beginMarker(w, 0xC4);
    putU8(w, 0x10);
    i = 0;
    while (i < 16) : (i += 1) {
        if (i == 0) putU8(w, 1) else putU8(w, 0);
    }
    putU8(w, 0x00);
    endMarker(w, lp);

    lp = beginMarker(w, 0xC0);
    putU8(w, 8);
    putU16BE(w, 8);
    putU16BE(w, 8);
    putU8(w, 1);
    putU8(w, 1);
    putU8(w, 0x11);
    putU8(w, 0);
    endMarker(w, lp);

    lp = beginMarker(w, 0xDA);
    putU8(w, 1);
    putU8(w, 1);
    putU8(w, 0x00);
    putU8(w, 0x00);
    putU8(w, 0x3F);
    putU8(w, 0x00);
    endMarker(w, lp);

    putU8(w, 0x07);
    putU8(w, 0xFF);
    putU8(w, 0xD9);
}

// A DC Huffman table with three 1-bit codes: the canonical code space at
// length 1 has only two entries, so the table is over-subscribed.
fn buildBadDht(w: *W) void {
    putU8(w, 0xFF);
    putU8(w, 0xD8);
    const lp = beginMarker(w, 0xC4);
    putU8(w, 0x00);
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        if (i == 0) putU8(w, 3) else putU8(w, 0);
    }
    putU8(w, 0x00);
    putU8(w, 0x01);
    putU8(w, 0x02);
    endMarker(w, lp);
    putU8(w, 0xFF);
    putU8(w, 0xD9);
}

// A valid SOF with three components, but the single SOS decodes only
// component 1. Components 2 and 3 are never covered.
fn buildIncomplete(w: *W) void {
    putU8(w, 0xFF);
    putU8(w, 0xD8);

    var lp = beginMarker(w, 0xDB);
    putU8(w, 0x00);
    var i: usize = 0;
    while (i < 64) : (i += 1) putU8(w, 8);
    endMarker(w, lp);

    lp = beginMarker(w, 0xC4);
    putU8(w, 0x00);
    i = 0;
    while (i < 16) : (i += 1) {
        if (i == 3) putU8(w, 12) else putU8(w, 0);
    }
    i = 0;
    while (i < 12) : (i += 1) putU8(w, @intCast(u8, i));
    endMarker(w, lp);

    lp = beginMarker(w, 0xC4);
    putU8(w, 0x10);
    i = 0;
    while (i < 16) : (i += 1) {
        if (i == 0) putU8(w, 1) else putU8(w, 0);
    }
    putU8(w, 0x00);
    endMarker(w, lp);

    lp = beginMarker(w, 0xC0);
    putU8(w, 8);
    putU16BE(w, 8);
    putU16BE(w, 8);
    putU8(w, 3);
    putU8(w, 1);
    putU8(w, 0x11);
    putU8(w, 0);
    putU8(w, 2);
    putU8(w, 0x11);
    putU8(w, 0);
    putU8(w, 3);
    putU8(w, 0x11);
    putU8(w, 0);
    endMarker(w, lp);

    lp = beginMarker(w, 0xDA);
    putU8(w, 1);
    putU8(w, 1);
    putU8(w, 0x00);
    putU8(w, 0x00);
    putU8(w, 0x3F);
    putU8(w, 0x00);
    endMarker(w, lp);

    putU8(w, 0x07);
    putU8(w, 0xFF);
    putU8(w, 0xD9);
}

pub fn main() void {
    var ar = std.arena.init(g_backing[0..]);
    var scratch = std.arena.init(g_scratch[0..]);
    var w = W{ .out = g_buf[0..], .pos = 0 };

    buildSof(&w, 0xC2, 8);
    expectError("progressive", g_buf[0..w.pos], &ar, &scratch, error.Unsupported);
    std.arena.reset(&ar);
    std.arena.reset(&scratch);

    w.pos = 0;
    buildSof(&w, 0xC9, 8);
    expectError("arithmetic", g_buf[0..w.pos], &ar, &scratch, error.Unsupported);
    std.arena.reset(&ar);
    std.arena.reset(&scratch);

    w.pos = 0;
    buildSof(&w, 0xC0, 12);
    expectError("precision 12", g_buf[0..w.pos], &ar, &scratch, error.Unsupported);
    std.arena.reset(&ar);
    std.arena.reset(&scratch);

    w.pos = 0;
    buildValid(&w);
    const full = w.pos;
    expectError("truncated scan", g_buf[0 .. full - 3], &ar, &scratch, error.BadHuffman);
    std.arena.reset(&ar);
    std.arena.reset(&scratch);

    w.pos = 0;
    buildValid(&w);
    expectError("truncated header", g_buf[0..10], &ar, &scratch, error.BadHeader);
    std.arena.reset(&ar);
    std.arena.reset(&scratch);

    w.pos = 0;
    buildBadDht(&w);
    expectError("oversubscribed huffman", g_buf[0..w.pos], &ar, &scratch, error.BadHuffman);
    std.arena.reset(&ar);
    std.arena.reset(&scratch);

    w.pos = 0;
    buildIncomplete(&w);
    expectError("incomplete components", g_buf[0..w.pos], &ar, &scratch, error.BadHeader);

    std.io.write("jpeg reject ok\n");
}
