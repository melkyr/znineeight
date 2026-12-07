// stdlib_deflate_gzip_xmod -- std_deflate (L4) RFC 1952 gzip fixture.
//
// Covers the gzip wrapper added in P5-M3 §7.1:
//   * valid stream without FNAME
//   * valid stream with FNAME
//   * FEXTRA + FNAME + FCOMMENT + FHCRC header flags (all skipped)
//   * CRC-32 trailer mismatch -> error.Corrupt
//   * ISIZE trailer mismatch -> error.Corrupt
//   * truncated header -> error.Corrupt
//   * 4 MiB output boundary (exact-size dst, consumed-input `used`)
//
// The small vectors are embedded byte arrays (built by an independent zlib
// implementation on the host); the 4 MiB stream is assembled in-module from
// RFC 1951 stored blocks so the fixture stays small. In every success case
// `used` must equal the whole stream length (wrapper included) and the decoded
// bytes must match exactly.
//
// GREEN: deterministic byte-exact stdout (rc 0).
const io = @import("std_io.zig");
const deflate = @import("std_deflate.zig");

const PAYLOAD = "hello gzip\n";
const BIG: usize = 4194304;

var g_dst: [65536]u8 = undefined;
var g_big_src: [BIG + 400]u8 = undefined;
var g_big_out: [BIG]u8 = undefined;

// gzip without FNAME (FLG=0).
const g_no_name = [_]u8{
    0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0x01, 0x0B,
    0x00, 0xF4, 0xFF, 0x68, 0x65, 0x6C, 0x6C, 0x6F, 0x20, 0x67, 0x7A, 0x69,
    0x70, 0x0A, 0x39, 0x7C, 0x63, 0x56, 0x0B, 0x00, 0x00, 0x00,
};

// gzip with FNAME="file.txt".
const g_name = [_]u8{
    0x1F, 0x8B, 0x08, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0x66, 0x69,
    0x6C, 0x65, 0x2E, 0x74, 0x78, 0x74, 0x00, 0x01, 0x0B, 0x00, 0xF4, 0xFF,
    0x68, 0x65, 0x6C, 0x6C, 0x6F, 0x20, 0x67, 0x7A, 0x69, 0x70, 0x0A, 0x39,
    0x7C, 0x63, 0x56, 0x0B, 0x00, 0x00, 0x00,
};

// gzip with FEXTRA + FNAME="n.txt" + FCOMMENT="cmt" + FHCRC (FLG=0x1E).
const g_all = [_]u8{
    0x1F, 0x8B, 0x08, 0x1E, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0x06, 0x00,
    0x41, 0x42, 0x02, 0x00, 0x78, 0x79, 0x6E, 0x2E, 0x74, 0x78, 0x74, 0x00,
    0x63, 0x6D, 0x74, 0x00, 0x77, 0xDD, 0x01, 0x0B, 0x00, 0xF4, 0xFF, 0x68,
    0x65, 0x6C, 0x6C, 0x6F, 0x20, 0x67, 0x7A, 0x69, 0x70, 0x0A, 0x39, 0x7C,
    0x63, 0x56, 0x0B, 0x00, 0x00, 0x00,
};

// Same as g_no_name with the CRC-32 trailer's low byte flipped.
const g_crc_bad = [_]u8{
    0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0x01, 0x0B,
    0x00, 0xF4, 0xFF, 0x68, 0x65, 0x6C, 0x6C, 0x6F, 0x20, 0x67, 0x7A, 0x69,
    0x70, 0x0A, 0xC6, 0x7C, 0x63, 0x56, 0x0B, 0x00, 0x00, 0x00,
};

// Same as g_no_name with ISIZE's high byte flipped.
const g_isize_bad = [_]u8{
    0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0x01, 0x0B,
    0x00, 0xF4, 0xFF, 0x68, 0x65, 0x6C, 0x6C, 0x6F, 0x20, 0x67, 0x7A, 0x69,
    0x70, 0x0A, 0x39, 0x7C, 0x63, 0x56, 0x0B, 0x00, 0x00, 0xFF,
};

// First 8 header bytes only.
const g_trunc = [_]u8{
    0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00,
};

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn bytesEq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn decodeOk(src: []const u8, want: []const u8, label: []const u8) void {
    var used: usize = 0;
    const n = deflate.inflateGzip(src, g_dst[0..], &used) catch {
        @panic(label);
    };
    ck(@intCast(usize, n) == want.len, label);
    ck(used == src.len, label);
    ck(bytesEq(g_dst[0..@intCast(usize, n)], want), label);
    io.write("gzip ");
    io.write(label);
    io.write(" ok\n");
}

fn expectCorrupt(src: []const u8, label: []const u8) void {
    var used: usize = 0;
    _ = deflate.inflateGzip(src, g_dst[0..], &used) catch |e| {
        if (e == error.Corrupt) {
            io.write("gzip ");
            io.write(label);
            io.write(" Corrupt\n");
            return;
        }
        @panic(label);
    };
    @panic(label);
}

fn minU(a: usize, b: usize) usize {
    if (a < b) return a;
    return b;
}

// Incremental bitwise CRC-32 (IEEE 802.3), used only to BUILD the 4 MiB vector.
fn crcRaw(seed: u32, data: []const u8) u32 {
    var crc: u32 = seed;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        crc ^= @intCast(u32, data[i]);
        var k: u8 = 0;
        while (k < 8) : (k += 1) {
            if ((crc & 1) != 0) {
                crc = (crc >> 1) ^ @intCast(u32, 0xEDB88320);
            } else {
                crc = crc >> 1;
            }
        }
    }
    return crc;
}

fn buildBigGzip() usize {
    var p: usize = 0;
    g_big_src[p] = 0x1F;
    p += 1;
    g_big_src[p] = 0x8B;
    p += 1;
    g_big_src[p] = 0x08;
    p += 1;
    g_big_src[p] = 0x08; // FNAME
    p += 1;
    var k: usize = 0;
    while (k < 6) : (k += 1) { // MTIME(4) + XFL + OS
        g_big_src[p] = 0;
        p += 1;
    }
    const nm = [_]u8{ 'b', 'i', 'g', '.', 'b', 'i', 'n' };
    k = 0;
    while (k < nm.len) : (k += 1) {
        g_big_src[p] = nm[k];
        p += 1;
    }
    g_big_src[p] = 0;
    p += 1;

    var crc: u32 = 0xFFFFFFFF;
    var off: usize = 0;
    while (off < BIG) {
        const n = minU(65535, BIG - off);
        const final = (off + n == BIG);
        if (final) {
            g_big_src[p] = 1;
        } else {
            g_big_src[p] = 0;
        }
        p += 1;
        g_big_src[p] = @intCast(u8, n & 0xFF);
        p += 1;
        g_big_src[p] = @intCast(u8, (n >> 8) & 0xFF);
        p += 1;
        const nl = n ^ 0xFFFF;
        g_big_src[p] = @intCast(u8, nl & 0xFF);
        p += 1;
        g_big_src[p] = @intCast(u8, (nl >> 8) & 0xFF);
        p += 1;
        var q: usize = 0;
        while (q < n) : (q += 1) {
            g_big_src[p] = @intCast(u8, (off + q) & 0xFF);
            p += 1;
        }
        crc = crcRaw(crc, g_big_src[p - n .. p]);
        off += n;
    }
    crc ^= 0xFFFFFFFF;
    g_big_src[p] = @intCast(u8, crc & 0xFF);
    p += 1;
    g_big_src[p] = @intCast(u8, (crc >> 8) & 0xFF);
    p += 1;
    g_big_src[p] = @intCast(u8, (crc >> 16) & 0xFF);
    p += 1;
    g_big_src[p] = @intCast(u8, (crc >> 24) & 0xFF);
    p += 1;
    const isz: u32 = @intCast(u32, BIG);
    g_big_src[p] = @intCast(u8, isz & 0xFF);
    p += 1;
    g_big_src[p] = @intCast(u8, (isz >> 8) & 0xFF);
    p += 1;
    g_big_src[p] = @intCast(u8, (isz >> 16) & 0xFF);
    p += 1;
    g_big_src[p] = @intCast(u8, (isz >> 24) & 0xFF);
    p += 1;
    return p;
}

pub fn main() void {
    decodeOk(g_no_name[0..], PAYLOAD, "nofname");
    decodeOk(g_name[0..], PAYLOAD, "fname");
    decodeOk(g_all[0..], PAYLOAD, "allfields");

    expectCorrupt(g_crc_bad[0..], "crcbad");
    expectCorrupt(g_isize_bad[0..], "isizebad");
    expectCorrupt(g_trunc[0..], "trunc");

    const nbig = buildBigGzip();
    var used: usize = 0;
    const nb = deflate.inflateGzip(g_big_src[0..nbig], g_big_out[0..], &used) catch {
        @panic("big");
    };
    ck(@intCast(usize, nb) == BIG, "big length");
    ck(used == nbig, "big used");
    ck(g_big_out[0] == 0, "big first");
    ck(g_big_out[BIG - 1] == @intCast(u8, (BIG - 1) & 0xFF), "big last");
    ck(g_big_out[12345] == @intCast(u8, 12345 & 0xFF), "big mid");
    io.write("gzip big ok\n");

    ck(g_fail == 0, "gzip");
    io.write("gzip ok\n");
}
