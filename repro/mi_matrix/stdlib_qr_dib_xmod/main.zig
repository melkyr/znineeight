// stdlib_qr_dib_xmod — pure std_resident QR DIB GREEN fixture (Task 4).
//
// Contract: `std_resident.renderQrDib(qr, scale, out) usize` writes a 24-bit
// bottom-up DIB of `(qr.size + 8) * scale` square pixels into a caller buffer
// and returns the exact byte count. Each DIB row is 4-byte aligned; the
// four-module quiet zone is white; a dark module is black; scaling is
// integer-only (one module is a solid scale x scale block); and the returned
// count is exactly the bytes written on a buffer large enough to hold it.
//
// A 29-module version-3 code at scale 13 is the 481-pixel bound case (within
// the 512-pixel cap). A scale that would exceed 512, and an undersized caller
// buffer, both return 0 and leave the buffer untouched.
//
// GREEN (contract): deterministic byte-exact stdout (RUNRC=0), ending
// `qr dib ok`. The short URL is version 2 (25 modules); the long URL is
// version 3 (29 modules).
const std = @import("std");
const qr = @import("std_qr.zig");
const resident = @import("std_resident.zig");

const SHORT_URL: []const u8 = "https://z98.example/abc";
const LONG_URL: []const u8 = "https://z98.example/abcdefghijklmnopqrstuvwxyz";
const LARGE_URL: []const u8 = "http://z98clip-long-host-name-that-fits-version-six.example.invalid:8080/clip?t=ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

const WHITE: u8 = 0xFF;
const SENTINEL: u8 = 0xAB;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn line(tag: []const u8, value: i32) void {
    std.io.write(tag);
    std.io.printInt(value);
    std.io.write("\n");
}

fn dibStride(dim: usize) usize {
    return ((dim * 3 + 3) / 4) * 4;
}

fn fillRange(b: []u8, n: usize, v: u8) void {
    var i: usize = 0;
    while (i < n) : (i += 1) b[i] = v;
}

// DIB rows are bottom-up: image row y lives at memory row (dim - 1 - y).
fn pixel(out: []const u8, stride: usize, dim: usize, x: usize, y: usize) [3]u8 {
    const row = dim - 1 - y;
    const off = row * stride + x * 3;
    return [3]u8{ out[off], out[off + 1], out[off + 2] };
}

fn isColor(out: []const u8, stride: usize, dim: usize, x: usize, y: usize, v: u8) bool {
    const p = pixel(out, stride, dim, x, y);
    return p[0] == v and p[1] == v and p[2] == v;
}

fn findModule(q: *const qr.QrCode, want: u8, ox: *usize, oy: *usize) bool {
    const n: usize = @intCast(usize, q.size);
    var mods: [qr.MAX_MODULES][qr.MAX_MODULES]u8 = q.modules;
    var y: usize = 0;
    while (y < n) : (y += 1) {
        var x: usize = 0;
        while (x < n) : (x += 1) {
            if (mods[y][x] == want) {
                ox.* = x;
                oy.* = y;
                return true;
            }
        }
    }
    return false;
}

fn checkScale(q: *const qr.QrCode, scale: u32, out: []u8) usize {
    const n: usize = @intCast(usize, q.size);
    const cells: usize = n + 8;
    const s: usize = @intCast(usize, scale);
    const dim: usize = cells * s;
    const stride = dibStride(dim);
    const need = stride * dim;

    const probe = need + 16;
    ck(probe <= out.len, "probe fits");
    fillRange(out, probe, SENTINEL);

    const got = resident.renderQrDib(q, scale, out);
    ck(got == need, "dib need");
    ck(out[need] == SENTINEL and out[need + 15] == SENTINEL, "dib exact");

    // Quiet zone: the 4-module border on all four sides is white.
    const qz = 4 * s;
    ck(isColor(out, stride, dim, 0, 0, WHITE), "quiet tl");
    ck(isColor(out, stride, dim, qz - 1, 0, WHITE), "quiet tr");
    ck(isColor(out, stride, dim, 0, qz - 1, WHITE), "quiet bl");
    ck(isColor(out, stride, dim, dim - 1, dim - 1, WHITE), "quiet br");

    // Module colors: find one dark and one light module and sample the center.
    var dx: usize = 0;
    var dy: usize = 0;
    ck(findModule(q, 1, &dx, &dy), "dark module");
    var lx: usize = 0;
    var ly: usize = 0;
    ck(findModule(q, 0, &lx, &ly), "light module");
    ck(isColor(out, stride, dim, (dx + 4) * s + s / 2, (dy + 4) * s + s / 2, 0x00), "dark pixel");
    ck(isColor(out, stride, dim, (lx + 4) * s + s / 2, (ly + 4) * s + s / 2, WHITE), "light pixel");

    // Integer-only scaling: every pixel in the dark module is the same black.
    var yy: usize = 0;
    while (yy < s) : (yy += 1) {
        var xx: usize = 0;
        while (xx < s) : (xx += 1) {
            ck(isColor(out, stride, dim, (dx + 4) * s + xx, (dy + 4) * s + yy, 0x00), "scale block");
        }
    }

    std.io.write("dib ");
    std.io.printInt(@intCast(i32, scale));
    std.io.write(" dim ");
    std.io.printInt(@intCast(i32, dim));
    std.io.write(" stride ");
    std.io.printInt(@intCast(i32, stride));
    std.io.write(" bytes ");
    std.io.printInt(@intCast(i32, need));
    std.io.write("\n");
    return need;
}

pub fn main() void {
    var cfg = std.gpa.gpaConfigTarget64();
    var g = std.gpa.gpaInit(cfg) catch @panic("gpa");
    const cap = resident.QR_DIB_MAX_BYTES;
    const p = std.gpa.gpaAlloc(&g, cap, 8) orelse @panic("oom");
    const buf = p[0..cap];

    var short: qr.QrCode = undefined;
    qr.encodeBytes(SHORT_URL, &short) catch @panic("short encode");
    line("qr-dib size ", @intCast(i32, short.size));

    _ = checkScale(&short, 4, buf);
    _ = checkScale(&short, 5, buf);
    _ = checkScale(&short, 6, buf);

    var long: qr.QrCode = undefined;
    qr.encodeBytes(LONG_URL, &long) catch @panic("long encode");
    const bound_need = checkScale(&long, 13, buf);
    const bound_dim: usize = (@intCast(usize, long.size) + 8) * 13;
    line("bound dim ", @intCast(i32, bound_dim));
    line("bound bytes ", @intCast(i32, bound_need));
    ck(bound_need <= cap, "bound within cap");

    // Version 6 (41 modules, 49 cells) is the largest QrCode the renderer
    // must accept: scale 10 is 490 pixels and fits the 512-pixel cap.
    var large: qr.QrCode = undefined;
    qr.encodeBytes(LARGE_URL, &large) catch @panic("large encode");
    line("qr-dib large size ", @intCast(i32, large.size));
    _ = checkScale(&large, 10, buf);

    // A scale that pushes the DIB past 512 pixels is rejected (0) and the
    // caller buffer is untouched.
    fillRange(buf, 32, SENTINEL);
    ck(resident.renderQrDib(&long, 14, buf) == 0, "reject overflow");
    ck(buf[0] == SENTINEL and buf[31] == SENTINEL, "overflow untouched");
    line("reject overflow ", 0);

    // An undersized caller buffer is rejected (0) and left untouched.
    fillRange(buf, 32, SENTINEL);
    var tiny: [32]u8 = undefined;
    fillRange(tiny[0..], tiny.len, SENTINEL);
    ck(resident.renderQrDib(&short, 4, tiny[0..]) == 0, "reject small");
    ck(tiny[0] == SENTINEL, "small untouched");
    line("reject small ", 0);

    line("dib max ", @intCast(i32, cap));
    std.io.write("qr dib ok\n");

    _ = std.gpa.gpaFree(&g, p);
}
