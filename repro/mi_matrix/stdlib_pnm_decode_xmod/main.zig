// stdlib_pnm_decode_xmod — STDLIB std_pnm (M3 spec §6, §7.7) decoder GREEN fixture.
//
// Contract: `decode(src, arena, max_pixels)` decodes binary PGM (P5, one gray
// sample per pixel) and PPM (P6, three RGB samples per pixel) with maxval <= 255
// into canonical top-down tightly packed RGBA8 (stride = w*4). Header comments
// (`#` to end of line) are skipped between tokens; the single whitespace that
// terminates the maxval token is consumed as the raster delimiter. Samples are
// scaled from 0..maxval to 0..255 (maxval 255 is a pass-through). ASCII P1/P2/P3
// and binary PBM P4, PAM P7, and maxval > 255 are cleanly `Unsupported`.
//
// Inputs are generated in-fixture. Small images are dumped as
// `name WxH rrggbbaa...`; the 4,000,000 / 4,000,001 cap boundary is condensed.
// GREEN (contract): deterministic byte-exact stdout with RUNRC=0, ending in
// `pnm decode ok`.
const std = @import("std");
const pnm = @import("std_pnm.zig");
const image = @import("std_image.zig");

const MAX_PIXELS: i32 = 4000000;

var g_big_src: [4000032]u8 = undefined;
var g_big_out: [16000000]u8 = undefined;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn writeHex2(v: u8) void {
    const digits: []const u8 = "0123456789abcdef";
    var b: [2]u8 = undefined;
    b[0] = digits[@intCast(usize, v >> 4)];
    b[1] = digits[@intCast(usize, v & 15)];
    std.io.write(b[0..]);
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

fn errorName(e: pnm.PnmError) []const u8 {
    if (e == error.BadHeader) {
        var v: []const u8 = "BadHeader";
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

fn dump(label: []const u8, im: image.Image) void {
    std.io.write(label);
    std.io.write(" ");
    std.io.printInt(im.w);
    std.io.write("x");
    std.io.printInt(im.h);
    std.io.write(" ");
    var i: usize = 0;
    while (i < im.pixels.len) : (i += 1) writeHex2(im.pixels[i]);
    std.io.write("\n");
}

fn dumpCap(label: []const u8, im: image.Image) void {
    std.io.write(label);
    std.io.write(" w ");
    writeUnsigned(@intCast(u64, im.w));
    std.io.write(" h ");
    writeUnsigned(@intCast(u64, im.h));
    std.io.write(" stride ");
    writeUnsigned(@intCast(u64, im.stride));
    std.io.write(" p0 ");
    writeHex2(im.pixels[0]);
    writeHex2(im.pixels[1]);
    writeHex2(im.pixels[2]);
    writeHex2(im.pixels[3]);
    const last: usize = @intCast(usize,
        (@intCast(i64, im.h) - 1) * @intCast(i64, im.stride)
            + (@intCast(i64, im.w) - 1) * 4);
    std.io.write(" pend ");
    writeHex2(im.pixels[last]);
    writeHex2(im.pixels[last + 1]);
    writeHex2(im.pixels[last + 2]);
    writeHex2(im.pixels[last + 3]);
    std.io.write("\n");
}

fn expectError(label: []const u8, src: []const u8, ar: *std.arena.Arena,
    want: pnm.PnmError) void {
    const im = pnm.decode(src, ar, MAX_PIXELS) catch |e| {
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

fn expectErrorCap(label: []const u8, src: []const u8, ar: *std.arena.Arena,
    cap: i32, want: pnm.PnmError) void {
    const im = pnm.decode(src, ar, cap) catch |e| {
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

fn ckImage(label: []const u8, im: image.Image, rgba: []const u8, w: i32,
    h: i32) void {
    ck(im.w == w and im.h == h, label);
    ck(im.stride == @intCast(usize, w) * 4, label);
    ck(im.pixels.len == @intCast(usize, w) * @intCast(usize, h) * 4, label);
    ck(im.pixels.len == rgba.len, label);
    var i: usize = 0;
    while (i < rgba.len) : (i += 1) ck(im.pixels[i] == rgba[i], label);
}

pub fn main() void {
    var backing: [1048576]u8 = undefined;
    var ar = std.arena.init(backing[0..]);

    // --- P5 with comments before the dimensions and before maxval ---
    const p5_comments = [_]u8{
        'P', '5', '\n', '#', ' ', 'f', 'i', 'r', 's', 't', '\n', '3',
        ' ', '2', '\n', '#', 's', 'e', 'c', 'o', 'n', 'd', '\n', '2',
        '5', '5', '\n', 0,   1,   2,   3,   254, 255,
    };
    const want_p5 = [_]u8{
        0,   0,   0,   255, 1,   1,   1,   255, 2,   2,   2,   255,
        3,   3,   3,   255, 254, 254, 254, 255, 255, 255, 255, 255,
    };
    const im_p5 = pnm.decode(p5_comments[0..], &ar, MAX_PIXELS) catch @panic("p5 comments");
    ckImage("p5 comments", im_p5, want_p5[0..], 3, 2);
    dump("p5 comments", im_p5);
    std.arena.reset(&ar);

    // --- P6 with a comment and CRLF header lines ---
    const p6_comments = [_]u8{
        'P', '6', '\r', '\n', '#', 'x', '\r', '\n', '2', ' ', '2', '\r',
        '\n', '2', '5', '5', '\r', '\n',
        1,   2,   3,   4,   5,   6,
        7,   8,   9,   250, 251, 252,
    };
    const want_p6 = [_]u8{
        1,   2,   3,   255, 4,   5,   6,   255,
        7,   8,   9,   255, 250, 251, 252, 255,
    };
    const im_p6 = pnm.decode(p6_comments[0..], &ar, MAX_PIXELS) catch @panic("p6 comments");
    ckImage("p6 comments", im_p6, want_p6[0..], 2, 2);
    dump("p6 comments", im_p6);
    std.arena.reset(&ar);

    // --- maxval below 255 is scaled to 0..255 ---
    const p5_max15 = [_]u8{
        'P', '5', '\n', '3', ' ', '1', '\n', '1', '5', '\n', 0, 7, 15,
    };
    const want_max15 = [_]u8{
        0,   0,   0,   255, 119, 119, 119, 255, 255, 255, 255, 255,
    };
    const im_max15 = pnm.decode(p5_max15[0..], &ar, MAX_PIXELS) catch @panic("p5 maxval 15");
    ckImage("p5 maxval 15", im_max15, want_max15[0..], 3, 1);
    dump("p5 maxval 15", im_max15);
    std.arena.reset(&ar);

    // --- passed cap 3: a valid 4x1 P5 (4 pixels) is TooLarge below 4M ---
    const low_pnm = [_]u8{
        'P', '5', '\n', '4', ' ', '1', '\n', '2', '5', '5', '\n', 1, 2, 3, 4,
    };
    expectErrorCap("low cap 3", low_pnm[0..], &ar, 3, error.TooLarge);

    // --- 4,000,000 pixels accepted (4000x1000 P5) ---
    var i: usize = 0;
    while (i < g_big_src.len) : (i += 1) g_big_src[i] = 0;
    const big_hdr: []const u8 = "P5\n4000 1000\n255\n";
    i = 0;
    while (i < big_hdr.len) : (i += 1) g_big_src[i] = big_hdr[i];
    const big_len: usize = big_hdr.len + 4000000;
    var big_ar = std.arena.init(g_big_out[0..]);
    const im_big = pnm.decode(g_big_src[0..big_len], &big_ar, MAX_PIXELS) catch @panic("cap accept");
    ck(im_big.w == 4000 and im_big.h == 1000 and im_big.stride == 16000, "cap dims");
    dumpCap("cap 4000000", im_big);

    // --- 4,000,001 pixels -> TooLarge from the header alone ---
    const cap_bad = "P5\n4001 1000\n255\n";
    expectError("cap 4000001", cap_bad[0..], &ar, error.TooLarge);

    // --- ASCII forms and binary PBM/PAM are Unsupported ---
    const p1 = "P1\n1 1\n0\n";
    expectError("ascii p1", p1[0..], &ar, error.Unsupported);
    const p2 = "P2\n1 1\n255\n0\n";
    expectError("ascii p2", p2[0..], &ar, error.Unsupported);
    const p3 = "P3\n1 1\n255\n0 0 0\n";
    expectError("ascii p3", p3[0..], &ar, error.Unsupported);
    const p4 = [_]u8{ 'P', '4', '\n', '1', ' ', '1', '\n', 0 };
    expectError("binary p4", p4[0..], &ar, error.Unsupported);
    const pam = "P7\nWIDTH 1\n";
    expectError("pam p7", pam[0..], &ar, error.Unsupported);

    // --- error probes ---
    const max256: []const u8 = "P5\n1 1\n256\n";
    expectError("maxval 256", max256, &ar, error.Unsupported);
    const max0: []const u8 = "P5\n1 1\n0\n";
    expectError("maxval 0", max0, &ar, error.BadHeader);
    const trunc = [_]u8{ 'P', '5', '\n', '2', ' ', '2', '\n', '2', '5', '5', '\n', 7, 8 };
    expectError("truncated raster", trunc[0..], &ar, error.BadHeader);
    const short_p6 = [_]u8{ 'P', '6', '\n', '1', ' ', '1', '\n', '2', '5', '5', '\n', 1, 2 };
    expectError("short p6 raster", short_p6[0..], &ar, error.BadHeader);
    expectError("empty", "", &ar, error.BadHeader);
    const bad_magic: []const u8 = "P9\n1 1\n255\n";
    expectError("bad magic", bad_magic, &ar, error.BadHeader);
    const no_delim = "P5\n1 1\n255";
    expectError("missing raster delim", no_delim[0..], &ar, error.BadHeader);

    std.io.write("pnm decode ok\n");
}
