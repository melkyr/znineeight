// stdlib_pwg_xmod — STDLIB std_pwg (P5-M4D §6.10) PWG Raster encoder GREEN
// fixture.
//
// Drives the pure PWG encoder with caller buffers only (no files, no
// allocation, no app state). The 2x2 page bytes (1796-byte page header plus
// two PackBits-like rows) are the stdout golden; internal checks pin the
// header fields, the row encoding, and the full-page arithmetic.
//
// GREEN (contract): deterministic byte-exact stdout is the 2x2 page
// (RUNRC=0). Any mismatch increments g_fail and calls @panic.
const std = @import("std");
const pwg = @import("std_pwg.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn allZero(a: []const u8) bool {
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != 0) return false;
    }
    return true;
}

fn be32(a: []const u8) u32 {
    return (@intCast(u32, a[0]) << 24) |
        (@intCast(u32, a[1]) << 16) |
        (@intCast(u32, a[2]) << 8) |
        @intCast(u32, a[3]);
}

pub fn main() void {
    const page = pwg.PwgPage{
        .width = 2,
        .height = 2,
        .dpi = 600,
    };

    var header: [1796]u8 = undefined;
    const header_n = pwg.pwgHeader(page, header[0..]);
    ck(header_n == 1796, "header size");

    // PwgRaster CString and the zero-filled media/processing fields.
    ck(eqBytes(header[0..9], "PwgRaster"), "PwgRaster signature");
    ck(allZero(header[9..64]), "PwgRaster NUL padding");
    ck(allZero(header[64..276]), "media and reserved fields");
    ck(be32(header[276..280]) == 600, "HWResolution x");
    ck(be32(header[280..284]) == 600, "HWResolution y");
    ck(allZero(header[284..340]), "reserved fields 284..340");
    ck(be32(header[340..344]) == 1, "NumCopies");
    ck(allZero(header[344..352]), "orientation fields");
    ck(be32(header[352..356]) == 0, "PageSize width (2px/600dpi)");
    ck(be32(header[356..360]) == 0, "PageSize height (2px/600dpi)");
    ck(allZero(header[360..372]), "reserved fields 360..372");
    ck(be32(header[372..376]) == 2, "Width");
    ck(be32(header[376..380]) == 2, "Height");
    ck(allZero(header[380..384]), "reserved field 380..384");
    ck(be32(header[384..388]) == 8, "BitsPerColor");
    ck(be32(header[388..392]) == 24, "BitsPerPixel");
    ck(be32(header[392..396]) == 6, "BytesPerLine");
    ck(be32(header[396..400]) == 0, "ColorOrder chunky");
    ck(be32(header[400..404]) == 19, "ColorSpace sRGB");
    ck(allZero(header[404..420]), "reserved fields 404..420");
    ck(be32(header[420..424]) == 3, "NumColors");
    ck(allZero(header[424..452]), "reserved fields 424..452");
    ck(be32(header[452..456]) == 1, "TotalPageCount");
    ck(be32(header[456..460]) == 1, "CrossFeedTransform");
    ck(be32(header[460..464]) == 1, "FeedTransform");
    ck(allZero(header[464..480]), "ImageBox fields");
    ck(be32(header[480..484]) == 0x00ffffff, "AlternatePrimary");
    ck(allZero(header[484..508]), "PrintQuality and reserved");
    ck(be32(header[508..512]) == 0, "VendorIdentifier");
    ck(be32(header[512..516]) == 0, "VendorLength");
    ck(allZero(header[516..1796]), "vendor data and trailing strings");

    // 2x2 sRGB page: row 0 red/green (non-repeating), row 1 blue/blue
    // (repeating). Each row starts with the line repetition count 0.
    const rgb0 = [_]u8{ 255, 0, 0, 0, 255, 0 };
    const rgb1 = [_]u8{ 0, 0, 255, 0, 0, 255 };

    var row0: [16]u8 = undefined;
    const row0_n = pwg.pwgRow(page, 0, rgb0[0..], row0[0..]);
    const want0 = [_]u8{ 0, 0xff, 0xff, 0, 0, 0, 0xff, 0 };
    ck(row0_n == 8, "row0 length");
    ck(eqBytes(row0[0..row0_n], want0[0..]), "row0 bytes");

    var row1: [16]u8 = undefined;
    const row1_n = pwg.pwgRow(page, 1, rgb1[0..], row1[0..]);
    const want1 = [_]u8{ 0, 1, 0, 0, 255 };
    ck(row1_n == 5, "row1 length");
    ck(eqBytes(row1[0..row1_n], want1[0..]), "row1 bytes");

    // A short buffer and invalid inputs are rejected with 0.
    ck(pwg.pwgRow(page, 0, rgb0[0..], row0[0 .. row0_n - 1]) == 0, "row short");
    ck(pwg.pwgRow(page, 2, rgb0[0..], row0[0..]) == 0, "row out of range");
    ck(pwg.pwgRow(page, 0, rgb0[0..5], row0[0..]) == 0, "row length");
    ck(pwg.pwgHeader(page, header[0 .. header_n - 1]) == 0, "header short");

    const bad_dpi = pwg.PwgPage{ .width = 2, .height = 2, .dpi = 300 };
    ck(pwg.pwgHeader(bad_dpi, header[0..]) == 0, "dpi must be 600");
    const bad_width = pwg.PwgPage{ .width = 5101, .height = 2, .dpi = 600 };
    ck(pwg.pwgHeader(bad_width, header[0..]) == 0, "width upper bound");
    const bad_height = pwg.PwgPage{ .width = 2, .height = 6601, .dpi = 600 };
    ck(pwg.pwgHeader(bad_height, header[0..]) == 0, "height upper bound");

    // Full-page arithmetic at the 5100x6600 bound, using one row buffer.
    const full = pwg.PwgPage{
        .width = 5100,
        .height = 6600,
        .dpi = 600,
    };
    var full_header: [1796]u8 = undefined;
    const full_n = pwg.pwgHeader(full, full_header[0..]);
    ck(full_n == 1796, "full header size");
    ck(be32(full_header[352..356]) == 612, "full PageSize width");
    ck(be32(full_header[356..360]) == 792, "full PageSize height");
    ck(be32(full_header[372..376]) == 5100, "full Width");
    ck(be32(full_header[376..380]) == 6600, "full Height");
    ck(be32(full_header[392..396]) == 15300, "full BytesPerLine");

    var bigrow: [15300]u8 = undefined;
    var i: usize = 0;
    while (i < bigrow.len) : (i += 1) bigrow[i] = @intCast(u8, i & 0xff);

    var bigout: [15500]u8 = undefined;
    const first_n = pwg.pwgRow(full, 0, bigrow[0..], bigout[0..]);
    ck(first_n > 0, "full row 0");
    const last_n = pwg.pwgRow(full, 6599, bigrow[0..], bigout[0..]);
    ck(last_n > 0, "full last row");

    // Walk every row through the single row buffer; no page is materialized.
    var rows: u32 = 0;
    var coded: u32 = 0;
    while (rows < full.height) : (rows += 1) {
        const n = pwg.pwgRow(full, rows, bigrow[0..], bigout[0..]);
        ck(n > 0, "full page row");
        coded += @intCast(u32, n);
    }
    ck(rows == 6600, "row count");
    ck(coded > 0, "coded bytes");
    const uncompressed: u32 = 15300 * 6600;
    ck(uncompressed == 100980000, "uncompressed page bytes");

    // stdout golden: the complete 2x2 page (header followed by both rows).
    var pagebuf: [1820]u8 = undefined;
    var pos: usize = 0;
    i = 0;
    while (i < 1796) : (i += 1) pagebuf[i] = header[i];
    pos = 1796;

    const out0 = pwg.pwgRow(page, 0, rgb0[0..], pagebuf[pos..]);
    ck(out0 == 8, "page row0");
    pos += out0;

    const out1 = pwg.pwgRow(page, 1, rgb1[0..], pagebuf[pos..]);
    ck(out1 == 5, "page row1");
    pos += out1;

    ck(pos == 1809, "page size");
    ck(g_fail == 0, "failures");
    std.io.write(pagebuf[0..pos]);
}
