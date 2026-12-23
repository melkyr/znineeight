// stdlib_present_d3d7_xmod — pure std_present D3D7 helper contract.
//
// Covers D3D7 atlas constants/layout, runtime A8/A4/A1 format descriptors and
// 1bpp mask -> white-alpha fixup (exact pixels, strides, edge clipping,
// bounds), quad/vertex geometry including the D3D7 half-pixel convention and
// single-glyph atlas UVs, selection/fallback/status helpers, and
// resource-cleanup/error mapping.
//
// GREEN: deterministic stdout `present d3d7 ok\n` (RUNRC=0).
const std = @import("std");
const std_present = @import("std_present.zig");
const std_cell = @import("std_cell.zig");

var g_atlas_dst: [131072]u8 = undefined;
var g_atlas_mask: [4096]u8 = undefined;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn strEq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn kindEq(a: std_present.PresenterKind, b: std_present.PresenterKind) bool {
    return @enumToInt(a) == @enumToInt(b);
}

fn fillBytes(buf: []u8, v: u8) void {
    var i: usize = 0;
    while (i < buf.len) : (i += 1) buf[i] = v;
}

fn pixelEq(dst: []const u8, stride: u32, x: u32, y: u32, lo: u8, hi: u8) bool {
    const off: usize = @intCast(usize, y * stride + x * 2);
    return off + 1 < dst.len and dst[off] == lo and dst[off + 1] == hi;
}

fn pixelEq4(dst: []const u8, stride: u32, x: u32, y: u32,
    b0: u8, b1: u8, b2: u8, b3: u8) bool {
    const off: usize = @intCast(usize, y * stride + x * 4);
    return off + 3 < dst.len and dst[off] == b0 and dst[off + 1] == b1 and
        dst[off + 2] == b2 and dst[off + 3] == b3;
}

fn vertexEq(a: *const std_present.D3d7Vertex, b: *const std_present.D3d7Vertex) bool {
    return a.x == b.x and a.y == b.y and a.z == b.z and a.rhw == b.rhw and
        a.diffuse == b.diffuse and a.u == b.u and a.v == b.v;
}

fn testConstants() void {
    ck(std_present.D3D7_ATLAS_W == 1024, "atlas width");
    ck(std_present.D3D7_ATLAS_H == 32, "atlas height");
    ck(std_present.D3D7_ATLAS_BYTES == 65536, "atlas bytes");
    ck(std_present.D3D7_ATLAS_MAX_BYTES == 131072, "atlas max bytes");
    ck(std_present.D3D7_PIXELFORMAT_ALPHAPIXELS == 0x41, "pixelformat flags");
    ck(std_present.D3D7_GLYPH_W == 8, "glyph width");
    ck(std_present.D3D7_GLYPH_H == 16, "glyph height");
    ck(std_present.D3D7_ATLAS_COLS == 128, "atlas cols");
    ck(std_present.D3D7_ATLAS_SLOTS == 256, "atlas slots");
    ck(std_present.D3D7_ASCII_COUNT == 95, "ascii count");
    ck(std_present.D3D7_VERTEX_BYTES == 28, "vertex bytes");
    ck(std_present.D3D7_FVF == 0x144, "vertex fvf");
    ck(std_present.D3D7_HALF_PIXEL == -0.5, "half pixel constant");
    ck(@sizeOf(std_present.D3d7Vertex) == 28, "vertex struct size");
    ck(@sizeOf(std_present.D3d7Quad) == 112, "quad struct size");
    ck(std_present.D3D7_ATLAS_BYTES ==
        @intCast(usize, std_present.D3D7_ATLAS_W) *
        @intCast(usize, std_present.D3D7_ATLAS_H) * 2, "atlas byte product");
    ck(std_present.D3D7_ATLAS_MAX_BYTES ==
        @intCast(usize, std_present.D3D7_ATLAS_W) *
        @intCast(usize, std_present.D3D7_ATLAS_H) * 4, "atlas max byte product");
    ck(std_present.D3D7_ATLAS_SLOTS ==
        @intCast(usize, std_present.D3D7_ATLAS_COLS) *
        @intCast(usize, std_present.D3D7_ATLAS_H / std_present.D3D7_GLYPH_H), "slot product");
}

fn testGlyphLayout() void {
    ck(std_present.d3d7AtlasGlyphSlot(' ') == 0, "slot space");
    ck(std_present.d3d7AtlasGlyphSlot('!') == 1, "slot bang");
    ck(std_present.d3d7AtlasGlyphSlot('?') == 31, "slot question");
    ck(std_present.d3d7AtlasGlyphSlot('A') == 33, "slot A");
    ck(std_present.d3d7AtlasGlyphSlot('~') == 94, "slot tilde");
    ck(std_present.d3d7AtlasGlyphSlot(0) == 31, "slot low normalize");
    ck(std_present.d3d7AtlasGlyphSlot(31) == 31, "slot ch31 normalize");
    ck(std_present.d3d7AtlasGlyphSlot(127) == 31, "slot ch127 normalize");
    ck(std_present.d3d7AtlasGlyphSlot(255) == 31, "slot high normalize");

    const ra = std_present.d3d7AtlasGlyphRect('A');
    ck(ra.x == 264 and ra.y == 0 and ra.w == 8 and ra.h == 16, "rect A");
    const rq = std_present.d3d7AtlasGlyphRect('?');
    ck(rq.x == 248 and rq.y == 0 and rq.w == 8 and rq.h == 16, "rect question");
    const rt = std_present.d3d7AtlasGlyphRect('~');
    ck(rt.x == 752 and rt.y == 0 and rt.w == 8 and rt.h == 16, "rect tilde");
    const rn = std_present.d3d7AtlasGlyphRect(200);
    ck(rn.x == 248 and rn.y == 0, "rect invalid normalizes");
    ck(ra.x + ra.w <= std_present.D3D7_ATLAS_W, "rect in atlas width");
    ck(ra.y + ra.h <= std_present.D3D7_ATLAS_H, "rect in atlas height");
}

fn testAtlasFormats() void {
    ck(@enumToInt(std_present.D3d7AtlasFormat.a8r8g8b8) == 0, "format order a8");
    ck(@enumToInt(std_present.D3d7AtlasFormat.a4r4g4b4) == 1, "format order a4");
    ck(@enumToInt(std_present.D3d7AtlasFormat.a1r5g5b5) == 2, "format order a1");
    ck(strEq(std_present.d3d7AtlasFormatName(.a8r8g8b8), "a8r8g8b8"),
        "format name a8");
    ck(strEq(std_present.d3d7AtlasFormatName(.a4r4g4b4), "a4r4g4b4"),
        "format name a4");
    ck(strEq(std_present.d3d7AtlasFormatName(.a1r5g5b5), "a1r5g5b5"),
        "format name a1");
    ck(std_present.d3d7AtlasFormatBpp(.a8r8g8b8) == 4, "format bpp a8");
    ck(std_present.d3d7AtlasFormatBpp(.a4r4g4b4) == 2, "format bpp a4");
    ck(std_present.d3d7AtlasFormatBpp(.a1r5g5b5) == 2, "format bpp a1");
    ck(std_present.d3d7AtlasFormatBytes(.a8r8g8b8) == 131072,
        "format bytes a8");
    ck(std_present.d3d7AtlasFormatBytes(.a4r4g4b4) == 65536,
        "format bytes a4");
    ck(std_present.d3d7AtlasFormatBytes(.a1r5g5b5) == 65536,
        "format bytes a1");
    var fi: u32 = 0;
    while (fi < 3) : (fi += 1) {
        const fmt: std_present.D3d7AtlasFormat = if (fi == 0)
            .a8r8g8b8 else if (fi == 1) .a4r4g4b4 else .a1r5g5b5;
        ck(std_present.d3d7AtlasFormatBytes(fmt) ==
            @intCast(usize, std_present.D3D7_ATLAS_W) *
            @intCast(usize, std_present.D3D7_ATLAS_H) *
            @intCast(usize, std_present.d3d7AtlasFormatBpp(fmt)),
            "format byte product");
    }

    const da8 = std_present.d3d7AtlasFormatDesc(.a8r8g8b8);
    ck(da8.flags == 0x41 and da8.bit_count == 32, "desc a8 flags/bits");
    ck(da8.r_mask == 0x00FF0000 and da8.g_mask == 0x0000FF00 and
        da8.b_mask == 0x000000FF and da8.a_mask == 0xFF000000, "desc a8 masks");
    const da4 = std_present.d3d7AtlasFormatDesc(.a4r4g4b4);
    ck(da4.flags == 0x41 and da4.bit_count == 16, "desc a4 flags/bits");
    ck(da4.r_mask == 0x0F00 and da4.g_mask == 0x00F0 and
        da4.b_mask == 0x000F and da4.a_mask == 0xF000, "desc a4 masks");
    const da1 = std_present.d3d7AtlasFormatDesc(.a1r5g5b5);
    ck(da1.flags == 0x41 and da1.bit_count == 16, "desc a1 flags/bits");
    ck(da1.r_mask == 0x7C00 and da1.g_mask == 0x03E0 and
        da1.b_mask == 0x001F and da1.a_mask == 0x8000, "desc a1 masks");

    ck(std_present.d3d7AtlasFormatMatches(.a8r8g8b8, 0x41, 32,
        0x00FF0000, 0x0000FF00, 0x000000FF, 0xFF000000), "match a8");
    ck(std_present.d3d7AtlasFormatMatches(.a4r4g4b4, 0x41, 16,
        0x0F00, 0x00F0, 0x000F, 0xF000), "match a4");
    ck(std_present.d3d7AtlasFormatMatches(.a1r5g5b5, 0x41, 16,
        0x7C00, 0x03E0, 0x001F, 0x8000), "match a1");
    ck(!std_present.d3d7AtlasFormatMatches(.a8r8g8b8, 0x40, 32,
        0x00FF0000, 0x0000FF00, 0x000000FF, 0xFF000000), "match reject flags");
    ck(!std_present.d3d7AtlasFormatMatches(.a4r4g4b4, 0x41, 16,
        0x0F00, 0x00F0, 0x000F, 0x0000), "match reject mask");
    ck(!std_present.d3d7AtlasFormatMatches(.a1r5g5b5, 0x41, 32,
        0x7C00, 0x03E0, 0x001F, 0x8000), "match reject bitcount");
    ck(!std_present.d3d7AtlasFormatMatches(.a8r8g8b8, 0x41, 16,
        0x0F00, 0x00F0, 0x000F, 0xF000), "match reject cross format");
}

fn testAtlasFixupFormats() void {
    var dst: [128]u8 = undefined;
    var mask: [16]u8 = undefined;

    fillBytes(dst[0..], 0xAA);
    fillBytes(mask[0..], 0x00);
    mask[0] = 0x80;
    mask[1] = 0xFF;
    ck(std_present.d3d7AtlasFixup(dst[0..64], 32, mask[0..2], 1, 8, 2,
        .a8r8g8b8), "fixup a8 basic ok");
    ck(pixelEq4(dst[0..64], 32, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF),
        "fixup a8 opaque");
    ck(pixelEq4(dst[0..64], 32, 1, 0, 0xFF, 0xFF, 0xFF, 0x00),
        "fixup a8 transparent");
    ck(pixelEq4(dst[0..64], 32, 0, 1, 0xFF, 0xFF, 0xFF, 0xFF),
        "fixup a8 row1 opaque");
    ck(pixelEq4(dst[0..64], 32, 7, 1, 0xFF, 0xFF, 0xFF, 0xFF),
        "fixup a8 row1 last");

    fillBytes(dst[0..], 0xAA);
    fillBytes(mask[0..], 0x00);
    mask[0] = 0x80;
    mask[1] = 0x40;
    ck(std_present.d3d7AtlasFixup(dst[0..48], 12, mask[0..2], 1, 2, 2,
        .a8r8g8b8), "fixup a8 stride ok");
    ck(pixelEq4(dst[0..48], 12, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF),
        "fixup a8 stride x0");
    ck(pixelEq4(dst[0..48], 12, 1, 0, 0xFF, 0xFF, 0xFF, 0x00),
        "fixup a8 stride x1");
    ck(pixelEq4(dst[0..48], 12, 0, 1, 0xFF, 0xFF, 0xFF, 0x00),
        "fixup a8 stride row1 x0");
    ck(pixelEq4(dst[0..48], 12, 1, 1, 0xFF, 0xFF, 0xFF, 0xFF),
        "fixup a8 stride row1 x1");
    ck(dst[8] == 0xAA and dst[11] == 0xAA and dst[20] == 0xAA and
        dst[23] == 0xAA, "fixup a8 stride padding untouched");

    fillBytes(dst[0..], 0xAA);
    fillBytes(mask[0..], 0x00);
    mask[0] = 0x80;
    mask[1] = 0xFF;
    ck(std_present.d3d7AtlasFixup(dst[0..32], 16, mask[0..2], 1, 8, 2,
        .a1r5g5b5), "fixup a1 basic ok");
    ck(pixelEq(dst[0..32], 16, 0, 0, 0xFF, 0xFF), "fixup a1 opaque");
    ck(pixelEq(dst[0..32], 16, 1, 0, 0xFF, 0x7F), "fixup a1 transparent");
    ck(pixelEq(dst[0..32], 16, 0, 1, 0xFF, 0xFF), "fixup a1 row1");

    fillBytes(dst[0..], 0xAA);
    fillBytes(mask[0..], 0x00);
    mask[0] = 0x80;
    mask[1] = 0x40;
    ck(std_present.d3d7AtlasFixup(dst[0..32], 6, mask[0..2], 1, 2, 2,
        .a1r5g5b5), "fixup a1 stride ok");
    ck(pixelEq(dst[0..32], 6, 0, 0, 0xFF, 0xFF), "fixup a1 stride x0");
    ck(pixelEq(dst[0..32], 6, 1, 0, 0xFF, 0x7F), "fixup a1 stride x1");
    ck(pixelEq(dst[0..32], 6, 0, 1, 0xFF, 0x7F), "fixup a1 stride row1 x0");
    ck(pixelEq(dst[0..32], 6, 1, 1, 0xFF, 0xFF), "fixup a1 stride row1 x1");
    ck(dst[4] == 0xAA and dst[5] == 0xAA and dst[10] == 0xAA and
        dst[11] == 0xAA, "fixup a1 stride padding untouched");

    fillBytes(dst[0..], 0xAA);
    fillBytes(mask[0..], 0x00);
    mask[0] = 0x80;
    mask[1] = 0x40;
    ck(std_present.d3d7AtlasFixup(dst[0..32], 6, mask[0..2], 1, 2, 2,
        .a4r4g4b4), "fixup a4 stride ok");
    ck(pixelEq(dst[0..32], 6, 0, 0, 0xFF, 0xFF), "fixup a4 stride x0");
    ck(pixelEq(dst[0..32], 6, 1, 0, 0xFF, 0x0F), "fixup a4 stride x1");
    ck(pixelEq(dst[0..32], 6, 0, 1, 0xFF, 0x0F), "fixup a4 stride row1 x0");
    ck(pixelEq(dst[0..32], 6, 1, 1, 0xFF, 0xFF), "fixup a4 stride row1 x1");

    fillBytes(g_atlas_dst[0..], 0xAA);
    fillBytes(g_atlas_mask[0..], 0x00);
    g_atlas_mask[0] = 0x80;
    g_atlas_mask[128] = 0x80;
    ck(std_present.d3d7AtlasFixup(g_atlas_dst[0..], 4096,
        g_atlas_mask[0..], 128, 1024, 32, .a8r8g8b8),
        "fixup full atlas a8 ok");
    ck(pixelEq4(g_atlas_dst[0..], 4096, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF),
        "fixup full atlas a8 top-left");
    ck(pixelEq4(g_atlas_dst[0..], 4096, 1, 0, 0xFF, 0xFF, 0xFF, 0x00),
        "fixup full atlas a8 x1");
    ck(pixelEq4(g_atlas_dst[0..], 4096, 0, 1, 0xFF, 0xFF, 0xFF, 0xFF),
        "fixup full atlas a8 row1");
    ck(pixelEq4(g_atlas_dst[0..], 4096, 0, 2, 0xFF, 0xFF, 0xFF, 0x00),
        "fixup full atlas a8 row2");
    ck(pixelEq4(g_atlas_dst[0..], 4096, 1023, 31, 0xFF, 0xFF, 0xFF, 0x00),
        "fixup full atlas a8 bottom-right");

    fillBytes(dst[0..], 0xAA);
    fillBytes(mask[0..], 0x00);
    ck(!std_present.d3d7AtlasFixup(dst[0..32], 32, mask[0..2], 1, 0, 2,
        .a8r8g8b8), "fixup a8 reject zero width");
    ck(!std_present.d3d7AtlasFixup(dst[0..32], 32, mask[0..2], 1, 8, 0,
        .a8r8g8b8), "fixup a8 reject zero height");
    ck(!std_present.d3d7AtlasFixup(dst[0..32], 28, mask[0..2], 1, 8, 2,
        .a8r8g8b8), "fixup a8 reject narrow dst stride");
    ck(!std_present.d3d7AtlasFixup(dst[0..63], 32, mask[0..2], 1, 8, 2,
        .a8r8g8b8), "fixup a8 reject short dst slice");
    ck(!std_present.d3d7AtlasFixup(dst[0..64], 32, mask[0..1], 1, 8, 2,
        .a8r8g8b8), "fixup a8 reject short mask slice");
    ck(!std_present.d3d7AtlasFixup(dst[0..64], 32, mask[0..2], 0, 8, 2,
        .a8r8g8b8), "fixup a8 reject narrow mask stride");
    ck(!std_present.d3d7AtlasFixup(dst[0..32], 9, mask[0..2], 1, 5, 1,
        .a1r5g5b5), "fixup a1 reject narrow dst stride");
    ck(!std_present.d3d7AtlasFixup(dst[0..31], 16, mask[0..2], 1, 8, 2,
        .a1r5g5b5), "fixup a1 reject short dst slice");
    ck(!std_present.d3d7AtlasFixup(dst[0..32], 16, mask[0..2], 1, 9, 2,
        .a1r5g5b5), "fixup a1 reject mask stride for 9px");
    ck(!std_present.d3d7AtlasFixup(dst[0..32], 16, mask[0..1], 1, 8, 2,
        .a1r5g5b5), "fixup a1 reject short mask slice");
}

fn testAlphaFixup() void {
    var dst: [64]u8 = undefined;
    var mask: [8]u8 = undefined;

    fillBytes(dst[0..], 0xAA);
    fillBytes(mask[0..], 0x00);
    mask[0] = 0x80;
    mask[1] = 0xFF;
    ck(std_present.d3d7AtlasAlphaFixup(dst[0..32], 16, mask[0..2], 1, 8, 2),
        "fixup basic ok");
    ck(pixelEq(dst[0..32], 16, 0, 0, 0xFF, 0xFF), "fixup basic opaque pixel 0");
    var x: u32 = 1;
    while (x < 8) : (x += 1) {
        ck(pixelEq(dst[0..32], 16, x, 0, 0xFF, 0x0F), "fixup basic transparent row0");
        ck(pixelEq(dst[0..32], 16, x, 1, 0xFF, 0xFF), "fixup basic opaque row1");
    }
    ck(pixelEq(dst[0..32], 16, 0, 1, 0xFF, 0xFF), "fixup basic row1 x0");

    fillBytes(dst[0..], 0xAA);
    fillBytes(mask[0..], 0x00);
    mask[0] = 0xA0;
    mask[1] = 0xFF;
    mask[2] = 0x50;
    mask[3] = 0xAA;
    ck(std_present.d3d7AtlasAlphaFixup(dst[0..24], 12, mask[0..4], 2, 4, 2),
        "fixup extra stride ok");
    ck(pixelEq(dst[0..24], 12, 0, 0, 0xFF, 0xFF), "fixup stride x0 opaque");
    ck(pixelEq(dst[0..24], 12, 1, 0, 0xFF, 0x0F), "fixup stride x1 transparent");
    ck(pixelEq(dst[0..24], 12, 2, 0, 0xFF, 0xFF), "fixup stride x2 opaque");
    ck(pixelEq(dst[0..24], 12, 3, 0, 0xFF, 0x0F), "fixup stride x3 transparent");
    ck(pixelEq(dst[0..24], 12, 0, 1, 0xFF, 0x0F), "fixup stride row1 x0 transparent");
    ck(pixelEq(dst[0..24], 12, 1, 1, 0xFF, 0xFF), "fixup stride row1 x1 opaque");
    ck(pixelEq(dst[0..24], 12, 2, 1, 0xFF, 0x0F), "fixup stride row1 x2 transparent");
    ck(pixelEq(dst[0..24], 12, 3, 1, 0xFF, 0xFF), "fixup stride row1 x3 opaque");
    ck(dst[8] == 0xAA and dst[9] == 0xAA and dst[10] == 0xAA and dst[11] == 0xAA,
        "fixup stride row0 padding untouched");
    ck(dst[20] == 0xAA and dst[21] == 0xAA and dst[22] == 0xAA and dst[23] == 0xAA,
        "fixup stride row1 padding untouched");
    ck(dst[24] == 0xAA and dst[32] == 0xAA, "fixup tail bytes untouched");

    fillBytes(dst[0..], 0xAA);
    fillBytes(mask[0..], 0x00);
    mask[0] = 0x00;
    mask[1] = 0x80;
    ck(std_present.d3d7AtlasAlphaFixup(dst[0..20], 20, mask[0..2], 2, 9, 1),
        "fixup wide edge ok");
    x = 0;
    while (x < 8) : (x += 1) {
        ck(pixelEq(dst[0..20], 20, x, 0, 0xFF, 0x0F), "fixup wide edge low bits");
    }
    ck(pixelEq(dst[0..20], 20, 8, 0, 0xFF, 0xFF), "fixup wide edge bit 8 opaque");
    ck(dst[18] == 0xAA and dst[19] == 0xAA, "fixup wide edge padding untouched");

    fillBytes(g_atlas_dst[0..], 0xAA);
    fillBytes(g_atlas_mask[0..], 0x00);
    g_atlas_mask[0] = 0x80;
    g_atlas_mask[128] = 0x80;
    ck(std_present.d3d7AtlasAlphaFixup(g_atlas_dst[0..], 2048,
        g_atlas_mask[0..], 128, 1024, 32), "fixup full atlas ok");
    ck(pixelEq(g_atlas_dst[0..], 2048, 0, 0, 0xFF, 0xFF), "fixup full atlas top-left");
    ck(pixelEq(g_atlas_dst[0..], 2048, 1, 0, 0xFF, 0x0F), "fixup full atlas x1");
    ck(pixelEq(g_atlas_dst[0..], 2048, 0, 1, 0xFF, 0xFF), "fixup full atlas row1");
    ck(pixelEq(g_atlas_dst[0..], 2048, 0, 2, 0xFF, 0x0F), "fixup full atlas row2");
    ck(pixelEq(g_atlas_dst[0..], 2048, 1023, 31, 0xFF, 0x0F), "fixup full atlas bottom-right");

    fillBytes(dst[0..], 0xAA);
    fillBytes(mask[0..], 0x00);
    ck(!std_present.d3d7AtlasAlphaFixup(dst[0..32], 16, mask[0..2], 1, 0, 2),
        "fixup reject zero width");
    ck(!std_present.d3d7AtlasAlphaFixup(dst[0..32], 16, mask[0..2], 1, 8, 0),
        "fixup reject zero height");
    ck(!std_present.d3d7AtlasAlphaFixup(dst[0..32], 15, mask[0..2], 1, 8, 2),
        "fixup reject narrow dst stride");
    ck(!std_present.d3d7AtlasAlphaFixup(dst[0..32], 16, mask[0..2], 0, 8, 2),
        "fixup reject narrow mask stride");
    ck(!std_present.d3d7AtlasAlphaFixup(dst[0..32], 16, mask[0..2], 1, 9, 2),
        "fixup reject mask stride for 9px");
    ck(!std_present.d3d7AtlasAlphaFixup(dst[0..31], 16, mask[0..2], 1, 8, 2),
        "fixup reject short dst slice");
    ck(!std_present.d3d7AtlasAlphaFixup(dst[0..32], 16, mask[0..1], 1, 8, 2),
        "fixup reject short mask slice");
}

fn testMaskContrast() void {
    var m: [8]u8 = undefined;
    const r2 = std_present.D3d7AtlasRect{ .x = 0, .y = 0, .w = 8, .h = 2 };

    fillBytes(m[0..], 0x00);
    ck(!std_present.d3d7MaskRectHasContrast(m[0..4], 2, r2), "contrast all clear");
    fillBytes(m[0..], 0xFF);
    ck(!std_present.d3d7MaskRectHasContrast(m[0..4], 2, r2), "contrast all set");
    fillBytes(m[0..], 0x00);
    m[0] = 0x80;
    ck(std_present.d3d7MaskRectHasContrast(m[0..4], 2, r2), "contrast one set");
    fillBytes(m[0..], 0xFF);
    m[2] = 0x7F;
    ck(std_present.d3d7MaskRectHasContrast(m[0..4], 2, r2), "contrast one clear");

    const r_edge = std_present.D3d7AtlasRect{ .x = 0, .y = 0, .w = 5, .h = 1 };
    fillBytes(m[0..], 0xFF);
    ck(!std_present.d3d7MaskRectHasContrast(m[0..1], 1, r_edge),
        "contrast ignores bits beyond width");
    m[0] = 0xF8;
    ck(!std_present.d3d7MaskRectHasContrast(m[0..1], 1, r_edge),
        "contrast clear bit beyond width ignored");
    m[0] = 0xEF;
    ck(std_present.d3d7MaskRectHasContrast(m[0..1], 1, r_edge),
        "contrast in-width clear bit detected");

    const ra = std_present.d3d7AtlasGlyphRect('A');
    fillBytes(g_atlas_mask[0..], 0x00);
    g_atlas_mask[@intCast(usize, (ra.y + 1) * 128 + (ra.x >> 3))] =
        @intCast(u8, 0x80 >> @intCast(u32, ra.x & 7));
    ck(std_present.d3d7MaskRectHasContrast(g_atlas_mask[0..], 128, ra),
        "contrast A rect mixed");
    fillBytes(g_atlas_mask[0..], 0x00);
    ck(!std_present.d3d7MaskRectHasContrast(g_atlas_mask[0..], 128, ra),
        "contrast A rect empty");

    ck(!std_present.d3d7MaskRectHasContrast(m[0..1], 1,
        std_present.D3d7AtlasRect{ .x = 0, .y = 0, .w = 0, .h = 1 }),
        "contrast reject zero width");
    ck(!std_present.d3d7MaskRectHasContrast(m[0..3], 2, r2),
        "contrast reject short mask");
    ck(!std_present.d3d7MaskRectHasContrast(m[0..4], 0, r2),
        "contrast reject zero stride");
}

fn testColorsAndQuads() void {
    ck(std_present.d3d7Diffuse(0x000000FF, 255) == 0xFFFF0000, "diffuse red opaque");
    ck(std_present.d3d7Diffuse(0x00563412, 0x80) == 0x80123456, "diffuse rgb order");
    ck(std_present.d3d7Diffuse(0x00FFFFFF, 0) == 0x00FFFFFF, "diffuse alpha zero");

    ck(std_present.d3d7Rgb565(0x000000FF) == 0xF800, "rgb565 red");
    ck(std_present.d3d7Rgb565(0x0000FF00) == 0x07E0, "rgb565 green");
    ck(std_present.d3d7Rgb565(0x00FF0000) == 0x001F, "rgb565 blue");
    ck(std_present.d3d7Rgb565(0x00FFFFFF) == 0xFFFF, "rgb565 white");
    ck(std_present.d3d7Rgb565(0x00000000) == 0x0000, "rgb565 black");
    ck(std_present.d3d7Rgb565(0x00563412) == 0x11AA, "rgb565 mixed");

    var q: std_present.D3d7Quad = undefined;
    ck(std_present.d3d7QuadSetup(&q, 8, 16, 8, 16, 0.0, 0.0, 0.25, 0.5, 0xFF112233),
        "quad setup ok");
    ck(q.v[0].x == 7.5 and q.v[0].y == 15.5 and q.v[0].u == 0.0 and q.v[0].v == 0.0,
        "quad v0");
    ck(q.v[1].x == 15.5 and q.v[1].y == 15.5 and q.v[1].u == 0.25 and q.v[1].v == 0.0,
        "quad v1");
    ck(q.v[2].x == 15.5 and q.v[2].y == 31.5 and q.v[2].u == 0.25 and q.v[2].v == 0.5,
        "quad v2");
    ck(q.v[3].x == 7.5 and q.v[3].y == 31.5 and q.v[3].u == 0.0 and q.v[3].v == 0.5,
        "quad v3");
    var vi: usize = 0;
    while (vi < 4) : (vi += 1) {
        ck(q.v[vi].z == 0.0 and q.v[vi].rhw == 1.0, "quad z/rhw");
        ck(q.v[vi].diffuse == 0xFF112233, "quad diffuse");
    }
    ck(!std_present.d3d7QuadSetup(&q, 8, 16, 0, 16, 0.0, 0.0, 1.0, 1.0, 0),
        "quad reject zero width");
    ck(!std_present.d3d7QuadSetup(&q, 8, 16, 8, -1, 0.0, 0.0, 1.0, 1.0, 0),
        "quad reject negative height");

    ck(std_present.d3d7FillQuad(&q, 2, 3, 4, 5, 0xFF00FF00), "fill quad ok");
    ck(q.v[0].x == 1.5 and q.v[0].y == 2.5 and q.v[2].x == 5.5 and q.v[2].y == 7.5,
        "fill quad half pixel");
    ck(q.v[0].u == 0.0 and q.v[0].v == 0.0 and q.v[2].u == 0.0 and q.v[2].v == 0.0,
        "fill quad uv zero");

    ck(std_present.d3d7GlyphQuad(&q, 'A', 8, 16, 8, 16, 0xFFFFFFFF), "glyph quad A ok");
    ck(q.v[0].x == 7.5 and q.v[0].y == 15.5 and q.v[2].x == 15.5 and q.v[2].y == 31.5,
        "glyph quad A dest");
    ck(q.v[0].u == 0.2578125 and q.v[1].u == 0.265625, "glyph quad A u");
    ck(q.v[0].v == 0.0 and q.v[2].v == 0.5, "glyph quad A v");
    ck(std_present.d3d7GlyphQuad(&q, 200, 16, 0, 8, 16, 0xFFFFFFFF), "glyph quad invalid ok");
    ck(q.v[0].u == 0.2421875 and q.v[1].u == 0.25, "glyph quad invalid normalizes");
    ck(std_present.d3d7GlyphQuad(&q, '~', 0, 0, 8, 16, 0xFFFFFFFF), "glyph quad tilde ok");
    ck(q.v[0].u == 0.734375 and q.v[1].u == 0.7421875, "glyph quad tilde u");
    ck(q.v[0].x == -0.5 and q.v[0].y == -0.5, "glyph quad origin half pixel");

    ck(std_present.d3d7QuadSetup(&q, 8, 16, 8, 16, 0.0, 0.0, 1.0, 1.0, 0xABCDEF01),
        "quad setup for triangles");
    var tris: [6]std_present.D3d7Vertex = undefined;
    std_present.d3d7QuadTriangles(&q, &tris);
    ck(vertexEq(&tris[0], &q.v[0]) and vertexEq(&tris[1], &q.v[1]) and
        vertexEq(&tris[2], &q.v[2]), "triangle first");
    ck(vertexEq(&tris[3], &q.v[0]) and vertexEq(&tris[4], &q.v[2]) and
        vertexEq(&tris[5], &q.v[3]), "triangle second");
}

fn testCellMetricsGeometry() void {
    const a815 = std_present.d3d7AtlasGlyphActiveRect('A', 8, 15);
    ck(a815.x == 264 and a815.y == 0 and a815.w == 8 and a815.h == 15,
        "active rect A 8x15");
    const a816 = std_present.d3d7AtlasGlyphActiveRect('A', 8, 16);
    ck(a816.x == 264 and a816.y == 0 and a816.w == 8 and a816.h == 16,
        "active rect A 8x16 preserved");
    const a412 = std_present.d3d7AtlasGlyphActiveRect('A', 4, 12);
    ck(a412.x == 264 and a412.y == 0 and a412.w == 4 and a412.h == 12,
        "active rect A 4x12");
    const bad = std_present.d3d7AtlasGlyphActiveRect('A', 9, 16);
    ck(bad.w == 0 and bad.h == 0, "active rect reject width");
    const bad2 = std_present.d3d7AtlasGlyphActiveRect('A', 8, 17);
    ck(bad2.w == 0 and bad2.h == 0, "active rect reject height");

    var q: std_present.D3d7Quad = undefined;
    ck(std_present.d3d7GlyphQuadMetrics(&q, 'A', 8, 15, 8, 15, 8, 15, 0xFFFFFFFF),
        "glyph metrics quad 8x15 ok");
    ck(q.v[0].x == 7.5 and q.v[0].y == 14.5 and q.v[2].x == 15.5 and
        q.v[2].y == 29.5, "glyph metrics quad 8x15 dest");
    ck(q.v[0].u == 0.2578125 and q.v[1].u == 0.265625,
        "glyph metrics quad 8x15 u");
    ck(q.v[0].v == 0.0 and q.v[2].v == 0.46875, "glyph metrics quad 8x15 v");

    ck(std_present.d3d7GlyphQuadMetrics(&q, 'A', 0, 0, 4, 12, 4, 12, 0xFFFFFFFF),
        "glyph metrics quad 4x12 ok");
    ck(q.v[0].x == -0.5 and q.v[0].y == -0.5 and q.v[2].x == 3.5 and
        q.v[2].y == 11.5, "glyph metrics quad 4x12 dest");
    ck(q.v[0].u == 0.2578125 and q.v[1].u == 0.26171875,
        "glyph metrics quad 4x12 u");
    ck(q.v[0].v == 0.0 and q.v[2].v == 0.375, "glyph metrics quad 4x12 v");

    ck(std_present.d3d7GlyphQuadMetrics(&q, 'A', 0, 0, 8, 16, 8, 16, 0xFFFFFFFF),
        "glyph metrics quad 8x16 preserved");
    ck(q.v[0].u == 0.2578125 and q.v[1].u == 0.265625 and
        q.v[0].v == 0.0 and q.v[2].v == 0.5, "glyph metrics quad 8x16 uv");

    ck(!std_present.d3d7GlyphQuadMetrics(&q, 'A', 0, 0, 8, 16, 0, 16, 0),
        "glyph metrics quad reject zero width");
    ck(!std_present.d3d7GlyphQuadMetrics(&q, 'A', 0, 0, 8, 16, 9, 16, 0),
        "glyph metrics quad reject width");
    ck(!std_present.d3d7GlyphQuadMetrics(&q, 'A', 0, 0, 8, 16, 8, 17, 0),
        "glyph metrics quad reject height");
    ck(!std_present.d3d7GlyphQuadMetrics(&q, 'A', 0, 0, 0, 16, 8, 16, 0),
        "glyph metrics quad reject zero dest");
}

fn testTextureCapsAndAcquire() void {
    ck(std_present.D3D7_TEXTURECAPS_POW2 == 0x2, "pow2 cap constant");
    ck(std_present.D3D7_TEXTURECAPS_NONPOW2CONDITIONAL == 0x100,
        "nonpow2conditional cap constant");
    ck(std_present.d3d7NextPow2(0) == 0, "next pow2 zero");
    ck(std_present.d3d7NextPow2(1) == 1, "next pow2 one");
    ck(std_present.d3d7NextPow2(2) == 2, "next pow2 two");
    ck(std_present.d3d7NextPow2(3) == 4, "next pow2 three");
    ck(std_present.d3d7NextPow2(144) == 256, "next pow2 144");
    ck(std_present.d3d7NextPow2(160) == 256, "next pow2 160");
    ck(std_present.d3d7NextPow2(1200) == 2048, "next pow2 1200");
    ck(std_present.d3d7NextPow2(1600) == 2048, "next pow2 1600");
    ck(std_present.d3d7NextPow2(2048) == 2048, "next pow2 exact");

    ck(std_present.d3d7TextureRequiresPow2(0x2), "caps pow2 requires pot");
    ck(std_present.d3d7TextureRequiresPow2(0x34C8F),
        "target caps pow2 requires pot");
    ck(!std_present.d3d7TextureRequiresPow2(0x2 | 0x100),
        "caps nonpow2conditional allows npot");
    ck(!std_present.d3d7TextureRequiresPow2(0x100), "caps conditional only");
    ck(!std_present.d3d7TextureRequiresPow2(0), "caps none");

    var aw: u32 = 0;
    var ah: u32 = 0;
    ck(std_present.d3d7TextureAllocDims(160, 144, 2048, 2048, true, &aw, &ah) and
        aw == 256 and ah == 256, "pot dims 160x144");
    ck(std_present.d3d7TextureAllocDims(1600, 1200, 2048, 2048, true, &aw, &ah) and
        aw == 2048 and ah == 2048, "pot dims 1600x1200");
    ck(std_present.d3d7TextureAllocDims(8, 4, 2048, 2048, true, &aw, &ah) and
        aw == 8 and ah == 4, "pot dims exact powers");
    ck(std_present.d3d7TextureAllocDims(1024, 1024, 2048, 2048, true, &aw, &ah) and
        aw == 1024 and ah == 1024, "pot dims 1024 square");
    ck(std_present.d3d7TextureAllocDims(160, 144, 2048, 2048, false, &aw, &ah) and
        aw == 160 and ah == 144, "npot dims passthrough");
    ck(!std_present.d3d7TextureAllocDims(160, 144, 128, 2048, true, &aw, &ah),
        "pot dims reject width max");
    ck(!std_present.d3d7TextureAllocDims(160, 144, 2048, 128, true, &aw, &ah),
        "pot dims reject height max");
    ck(!std_present.d3d7TextureAllocDims(2049, 1200, 2048, 2048, true, &aw, &ah),
        "pot dims reject rounded max");
    ck(!std_present.d3d7TextureAllocDims(4097, 1200, 4096, 4096, false, &aw, &ah),
        "npot dims reject over max");
    ck(!std_present.d3d7TextureAllocDims(0, 144, 2048, 2048, true, &aw, &ah),
        "pot dims reject zero width");
    ck(!std_present.d3d7TextureAllocDims(160, 0, 2048, 2048, true, &aw, &ah),
        "pot dims reject zero height");
    ck(!std_present.d3d7TextureAllocDims(160, 144, 0, 2048, true, &aw, &ah),
        "pot dims reject zero max width");
    ck(!std_present.d3d7TextureAllocDims(0xFFFFFFFF, 144, 2048, 2048, false, &aw, &ah),
        "pot dims overflow reject");

    ck(std_present.d3d7AtlasCapsOk(2048, 2048), "atlas caps 2048 ok");
    ck(std_present.d3d7AtlasCapsOk(1024, 32), "atlas caps exact ok");
    ck(!std_present.d3d7AtlasCapsOk(512, 2048), "atlas caps reject width");
    ck(!std_present.d3d7AtlasCapsOk(2048, 16), "atlas caps reject height");

    ck(std_present.d3d7RenderDepthOk(0x500, 16), "render depth 16 from 0x500");
    ck(std_present.d3d7RenderDepthOk(0x500, 32), "render depth 32 from 0x500");
    ck(std_present.d3d7RenderDepthOk(0x400, 16), "render depth 16 only");
    ck(!std_present.d3d7RenderDepthOk(0x400, 32), "render depth 32 absent");
    ck(std_present.d3d7RenderDepthOk(0x100, 32), "render depth 32 only");
    ck(!std_present.d3d7RenderDepthOk(0x100, 16), "render depth 16 absent");
    ck(!std_present.d3d7RenderDepthOk(0, 16), "render depth none");
    ck(!std_present.d3d7RenderDepthOk(0x500, 24), "render depth reject 24");

    ck(std_present.d3d7DdrawPath(true, true, true) == .create_ex,
        "acquire prefer ex");
    ck(std_present.d3d7DdrawPath(false, true, true) == .create_legacy,
        "acquire missing ex export fallback");
    ck(std_present.d3d7DdrawPath(true, false, true) == .create_legacy,
        "acquire ex create failure fallback");
    ck(std_present.d3d7DdrawPath(true, true, false) == .create_legacy,
        "acquire ex d3d7 qi failure fallback");
}

fn testCellBatchPlanning() void {
    ck(std_present.D3D7_BATCH_MAX_QUADS == 1024, "batch max quads");
    ck(std_present.D3D7_BATCH_MAX_VERTS == 6144, "batch max verts");
    ck(std_present.D3D7_BATCH_MAX_BYTES == 172032, "batch max bytes");
    ck(std_present.D3D7_BATCH_MAX_BYTES <= 262144, "batch bytes within 256 KiB");
    ck(std_present.d3d7CellMetricsOk(8, 16), "metrics 8x16 ok");
    ck(std_present.d3d7CellMetricsOk(8, 15), "metrics 8x15 ok");
    ck(std_present.d3d7CellMetricsOk(1, 1), "metrics 1x1 ok");
    ck(std_present.d3d7CellMetricsOk(8, 1), "metrics 8x1 ok");
    ck(std_present.d3d7CellMetricsOk(1, 16), "metrics 1x16 ok");
    ck(!std_present.d3d7CellMetricsOk(9, 16), "metrics reject width");
    ck(!std_present.d3d7CellMetricsOk(8, 17), "metrics reject height");
    ck(!std_present.d3d7CellMetricsOk(0, 16), "metrics reject zero width");
    ck(!std_present.d3d7CellMetricsOk(8, 0), "metrics reject zero height");

    const cap = std_present.D3D7_BATCH_MAX_QUADS;
    ck(std_present.d3d7BatchFlushCount(0, cap) == 0, "flush zero quads");
    ck(std_present.d3d7BatchFlushCount(1, cap) == 1, "flush one quad");
    ck(std_present.d3d7BatchFlushCount(cap, cap) == 1, "flush exact cap");
    ck(std_present.d3d7BatchFlushCount(cap + 1, cap) == 2, "flush cap plus one");
    ck(std_present.d3d7BatchFlushCount(cap * 2, cap) == 2, "flush double cap");
    ck(std_present.d3d7BatchFlushCount(cap * 2 + 1, cap) == 3, "flush double cap plus one");
    ck(std_present.d3d7BatchFlushCount(7, 0) == 0, "flush reject zero cap");

    var cells_a: [2]std_cell.Cell = undefined;
    cells_a[0] = std_cell.Cell{ .ch = 'A', .fg = 1, .bg = 3, .attr = 0 };
    cells_a[1] = std_cell.Cell{ .ch = 'B', .fg = 1, .bg = 3, .attr = 0 };
    var cells_b: [3]std_cell.Cell = undefined;
    cells_b[0] = std_cell.Cell{ .ch = 'C', .fg = 2, .bg = 3, .attr = 0 };
    cells_b[1] = std_cell.Cell{ .ch = ' ', .fg = 2, .bg = 3, .attr = 0 };
    cells_b[2] = std_cell.Cell{ .ch = 'D', .fg = 2, .bg = 3, .attr = 0 };
    var cells_c: [1]std_cell.Cell = undefined;
    cells_c[0] = std_cell.Cell{ .ch = 'E', .fg = 1, .bg = 4, .attr = 0 };
    var cells_d: [2]std_cell.Cell = undefined;
    cells_d[0] = std_cell.Cell{ .ch = 'F', .fg = 1, .bg = 3, .attr = 0 };
    cells_d[1] = std_cell.Cell{ .ch = ' ', .fg = 1, .bg = 3, .attr = 0 };

    var runs: [4]std_cell.Run = undefined;
    runs[0] = std_cell.Run{ .x = 0, .y = 0, .len = 2, .fg = 1, .bg = 3,
        .attr = 0, .cells = cells_a[0..] };
    runs[1] = std_cell.Run{ .x = 2, .y = 0, .len = 3, .fg = 2, .bg = 3,
        .attr = 0, .cells = cells_b[0..] };
    runs[2] = std_cell.Run{ .x = 5, .y = 0, .len = 1, .fg = 1, .bg = 4,
        .attr = 0, .cells = cells_c[0..] };
    runs[3] = std_cell.Run{ .x = 0, .y = 1, .len = 2, .fg = 1, .bg = 3,
        .attr = 0, .cells = cells_d[0..] };

    var counts: std_present.D3d7RunQuadCounts = undefined;
    ck(std_present.d3d7CountRunQuads(runs[0..], 8, 4, &counts), "count runs ok");
    ck(counts.runs == 4 and counts.cells == 8, "count runs/cells");
    ck(counts.fills == 3, "count merged fills across same row/bg");
    ck(counts.glyphs == 6, "count non-space glyphs");

    var empty: [0]std_cell.Run = undefined;
    ck(std_present.d3d7CountRunQuads(empty[0..], 8, 4, &counts), "count empty ok");
    ck(counts.runs == 0 and counts.cells == 0 and counts.fills == 0 and
        counts.glyphs == 0, "count empty zeros");

    var bad: [1]std_cell.Run = undefined;
    bad[0] = std_cell.Run{ .x = 0, .y = 0, .len = 0, .fg = 1, .bg = 3,
        .attr = 0, .cells = cells_a[0..] };
    ck(!std_present.d3d7CountRunQuads(bad[0..], 8, 4, &counts), "count reject zero len");
    bad[0] = std_cell.Run{ .x = 0, .y = 0, .len = 2, .fg = 1, .bg = 3,
        .attr = 0, .cells = cells_a[0..1] };
    ck(!std_present.d3d7CountRunQuads(bad[0..], 8, 4, &counts), "count reject short cells");
    bad[0] = std_cell.Run{ .x = 7, .y = 0, .len = 2, .fg = 1, .bg = 3,
        .attr = 0, .cells = cells_a[0..] };
    ck(!std_present.d3d7CountRunQuads(bad[0..], 8, 4, &counts), "count reject x overflow");
    bad[0] = std_cell.Run{ .x = 0, .y = 4, .len = 1, .fg = 1, .bg = 3,
        .attr = 0, .cells = cells_a[0..] };
    ck(!std_present.d3d7CountRunQuads(bad[0..], 8, 4, &counts), "count reject y overflow");
    ck(!std_present.d3d7CountRunQuads(runs[0..], 0, 4, &counts), "count reject zero cols");
    ck(!std_present.d3d7CountRunQuads(runs[0..], 8, 0, &counts), "count reject zero rows");
}

fn testSelectionStatusCleanup() void {
    ck(@enumToInt(std_present.D3d7Status.unavailable) == 0, "status unavailable ordinal");
    ck(@enumToInt(std_present.D3d7Status.ready) == 1, "status ready ordinal");
    ck(@enumToInt(std_present.D3d7Status.lost) == 2, "status lost ordinal");
    ck(strEq(std_present.d3d7StatusName(.unavailable), "unavailable"), "status name unavailable");
    ck(strEq(std_present.d3d7StatusName(.ready), "ready"), "status name ready");
    ck(strEq(std_present.d3d7StatusName(.lost), "lost"), "status name lost");
    ck(std_present.d3d7Status(false, false) == .unavailable, "status closed");
    ck(std_present.d3d7Status(false, true) == .unavailable, "status closed dominates lost");
    ck(std_present.d3d7Status(true, false) == .ready, "status ready");
    ck(std_present.d3d7Status(true, true) == .lost, "status lost");

    ck(std_present.d3d7AvailableMask(false, false, false) == 1, "mask memory only");
    ck(std_present.d3d7AvailableMask(false, false, true) == 3, "mask gdi");
    ck(std_present.d3d7AvailableMask(false, true, false) == 5, "mask glyph");
    ck(std_present.d3d7AvailableMask(true, false, false) == 9, "mask d3d7");
    ck(std_present.d3d7AvailableMask(true, true, true) == 15, "mask all");

    ck(kindEq(std_present.d3d7SelectPresenter(.d3d7, true, false, false), .d3d7),
        "select d3d7 available");
    ck(kindEq(std_present.d3d7SelectPresenter(.d3d7, true, true, true), .d3d7),
        "select d3d7 preferred");
    ck(kindEq(std_present.d3d7SelectPresenter(.d3d7, false, true, true), .glyph),
        "select fallback glyph");
    ck(kindEq(std_present.d3d7SelectPresenter(.d3d7, false, false, true), .gdi),
        "select fallback gdi");
    ck(kindEq(std_present.d3d7SelectPresenter(.d3d7, false, false, false), .memory),
        "select fallback memory");
    ck(kindEq(std_present.d3d7SelectPresenter(.glyph, true, false, true), .gdi),
        "select no upgrade to d3d7");
    ck(kindEq(std_present.d3d7SelectPresenter(.memory, true, true, true), .memory),
        "select memory unconditional");
    ck(!std_present.d3d7FallbackRequired(.d3d7, .d3d7), "fallback not required");
    ck(std_present.d3d7FallbackRequired(.d3d7, .glyph), "fallback d3d7->glyph");
    ck(std_present.d3d7FallbackRequired(.glyph, .gdi), "fallback glyph->gdi");
    ck(!std_present.d3d7FallbackRequired(.memory, .memory), "fallback memory same");

    const owned_all = std_present.D3d7Owned{
        .has_atlas = true,
        .has_target = true,
        .has_device = true,
        .has_d3d = true,
        .has_primary = true,
        .has_clipper = true,
        .owns_primary = true,
        .has_ddraw7 = true,
        .owns_ddraw7 = true,
        .has_ddraw_v1 = true,
        .has_lib = true,
    };
    const plan_all = std_present.d3d7CleanupPlan(owned_all);
    ck(plan_all.release_atlas and plan_all.release_target and plan_all.release_device,
        "cleanup owned device resources");
    ck(plan_all.release_d3d and plan_all.release_primary and plan_all.release_clipper,
        "cleanup owned ddraw resources");
    ck(plan_all.release_ddraw7 and plan_all.release_ddraw_v1 and plan_all.free_library,
        "cleanup owned library resources");

    const owned_borrowed = std_present.D3d7Owned{
        .has_atlas = true,
        .has_target = true,
        .has_device = true,
        .has_d3d = true,
        .has_primary = true,
        .has_clipper = false,
        .owns_primary = false,
        .has_ddraw7 = true,
        .owns_ddraw7 = false,
        .has_ddraw_v1 = false,
        .has_lib = false,
    };
    const plan_borrowed = std_present.d3d7CleanupPlan(owned_borrowed);
    ck(plan_borrowed.release_atlas and plan_borrowed.release_target and plan_borrowed.release_device,
        "cleanup borrowed-owned resources");
    ck(plan_borrowed.release_d3d, "cleanup borrowed d3d owned");
    ck(!plan_borrowed.release_primary and !plan_borrowed.release_clipper and
        !plan_borrowed.release_ddraw7 and !plan_borrowed.release_ddraw_v1 and
        !plan_borrowed.free_library, "cleanup borrowed ddraw not released");

    const owned_empty = std_present.D3d7Owned{
        .has_atlas = false,
        .has_target = false,
        .has_device = false,
        .has_d3d = false,
        .has_primary = false,
        .has_clipper = false,
        .owns_primary = true,
        .has_ddraw7 = false,
        .owns_ddraw7 = true,
        .has_ddraw_v1 = false,
        .has_lib = false,
    };
    const plan_empty = std_present.d3d7CleanupPlan(owned_empty);
    ck(!plan_empty.release_atlas and !plan_empty.release_target and !plan_empty.release_device,
        "cleanup absent device resources");
    ck(!plan_empty.release_d3d and !plan_empty.release_primary and !plan_empty.release_clipper and
        !plan_empty.release_ddraw7 and !plan_empty.release_ddraw_v1 and
        !plan_empty.free_library, "cleanup absent ddraw resources");

    ck(std_present.d3d7StageFailure(.host) == .unavailable, "stage host unavailable");
    ck(std_present.d3d7StageFailure(.ddraw_load) == .unavailable, "stage ddraw load");
    ck(std_present.d3d7StageFailure(.ddraw_create) == .device_failed, "stage ddraw create");
    ck(std_present.d3d7StageFailure(.d3d7_query) == .device_failed, "stage d3d7 query");
    ck(std_present.d3d7StageFailure(.device_create) == .device_failed, "stage device create");
    ck(std_present.d3d7StageFailure(.primary) == .surface_failed, "stage primary");
    ck(std_present.d3d7StageFailure(.target) == .surface_failed, "stage target");
    ck(std_present.d3d7StageFailure(.atlas) == .surface_failed, "stage atlas");
    ck(std_present.d3d7StageFailure(.allocation) == .out_of_memory, "stage allocation");
    ck(std_present.d3d7StageFailure(.done) == .none, "stage done none");
    ck(strEq(std_present.d3d7FailureName(.none), "none"), "failure name none");
    ck(strEq(std_present.d3d7FailureName(.unavailable), "unavailable"), "failure name unavailable");
    ck(strEq(std_present.d3d7FailureName(.device_failed), "device_failed"), "failure name device");
    ck(strEq(std_present.d3d7FailureName(.surface_failed), "surface_failed"), "failure name surface");
    ck(strEq(std_present.d3d7FailureName(.out_of_memory), "out_of_memory"), "failure name oom");
}

fn testScrollPlan() void {
    ck(std_present.D3D7_SCROLL_COPY_MAX_BYTES == 2097152, "scroll budget constant");
    ck(std_present.d3d7ScrollCopyBudgetOk(640, 480, 2), "scroll budget 640x480 565");
    ck(std_present.d3d7ScrollCopyBudgetOk(800, 640, 2), "scroll budget 800x640 565");
    ck(std_present.d3d7ScrollCopyBudgetOk(1024, 1024, 2), "scroll budget exact limit");
    ck(!std_present.d3d7ScrollCopyBudgetOk(1025, 1024, 2), "scroll budget over limit");
    ck(!std_present.d3d7ScrollCopyBudgetOk(2048, 1024, 2), "scroll budget POT overflow reject");
    ck(!std_present.d3d7ScrollCopyBudgetOk(0, 480, 2), "scroll budget zero width");
    ck(!std_present.d3d7ScrollCopyBudgetOk(640, 0, 2), "scroll budget zero height");
    ck(!std_present.d3d7ScrollCopyBudgetOk(640, 480, 0), "scroll budget zero bpp");
    ck(!std_present.d3d7ScrollCopyBudgetOk(0xFFFFFFFF, 0xFFFFFFFF, 2),
        "scroll budget overflow reject");

    var p: std_present.D3d7ScrollPlan = undefined;
    ck(std_present.d3d7CellScrollPlan(1, 1, 4, 3, 1, 8, 16, 64, 64, &p),
        "scroll plan down ok");
    ck(p.needs_shift and p.src_x == 8 and p.src_y == 16 and
        p.src_w == 32 and p.src_h == 32, "scroll plan down src");
    ck(p.dst_x == 8 and p.dst_y == 32 and p.dst_w == 32 and p.dst_h == 32,
        "scroll plan down dst");

    ck(std_present.d3d7CellScrollPlan(1, 1, 4, 3, -2, 8, 16, 64, 64, &p),
        "scroll plan up ok");
    ck(p.needs_shift and p.src_x == 8 and p.src_y == 48 and
        p.src_w == 32 and p.src_h == 16, "scroll plan up src");
    ck(p.dst_x == 8 and p.dst_y == 16 and p.dst_w == 32 and p.dst_h == 16,
        "scroll plan up dst");

    ck(std_present.d3d7CellScrollPlan(1, 1, 4, 3, 1, 8, 15, 64, 60, &p),
        "scroll plan metrics down ok");
    ck(p.needs_shift and p.src_x == 8 and p.src_y == 15 and
        p.src_w == 32 and p.src_h == 30, "scroll plan metrics down src");
    ck(p.dst_x == 8 and p.dst_y == 30 and p.dst_w == 32 and p.dst_h == 30,
        "scroll plan metrics down dst");

    ck(std_present.d3d7CellScrollPlan(1, 1, 4, 3, -2, 8, 15, 64, 60, &p),
        "scroll plan metrics up ok");
    ck(p.needs_shift and p.src_x == 8 and p.src_y == 45 and
        p.src_w == 32 and p.src_h == 15, "scroll plan metrics up src");
    ck(p.dst_x == 8 and p.dst_y == 15 and p.dst_w == 32 and p.dst_h == 15,
        "scroll plan metrics up dst");

    ck(std_present.d3d7CellScrollPlan(0, 0, 8, 4, 0, 8, 16, 64, 64, &p) and
        !p.needs_shift, "scroll plan zero dy");
    ck(std_present.d3d7CellScrollPlan(0, 0, 8, 4, 4, 8, 16, 64, 64, &p) and
        !p.needs_shift, "scroll plan full down exposed");
    ck(std_present.d3d7CellScrollPlan(0, 0, 8, 4, -4, 8, 16, 64, 64, &p) and
        !p.needs_shift, "scroll plan full up exposed");
    ck(std_present.d3d7CellScrollPlan(0, 0, 8, 4, 9, 8, 16, 64, 64, &p) and
        !p.needs_shift, "scroll plan over-height exposed");
    ck(std_present.d3d7CellScrollPlan(0, 0, 8, 4, 0, 8, 15, 64, 60, &p) and
        !p.needs_shift, "scroll plan metrics zero dy");

    ck(!std_present.d3d7CellScrollPlan(-1, 0, 8, 4, 1, 8, 16, 64, 64, &p),
        "scroll plan reject negative x");
    ck(!std_present.d3d7CellScrollPlan(0, -1, 8, 4, 1, 8, 16, 64, 64, &p),
        "scroll plan reject negative y");
    ck(!std_present.d3d7CellScrollPlan(0, 0, 0, 4, 1, 8, 16, 64, 64, &p),
        "scroll plan reject zero width");
    ck(!std_present.d3d7CellScrollPlan(0, 0, 8, 0, 1, 8, 16, 64, 64, &p),
        "scroll plan reject zero height");
    ck(!std_present.d3d7CellScrollPlan(7, 0, 2, 4, 1, 8, 16, 64, 64, &p),
        "scroll plan reject x overflow");
    ck(!std_present.d3d7CellScrollPlan(0, 3, 8, 2, 1, 8, 16, 64, 64, &p),
        "scroll plan reject y overflow");
    ck(!std_present.d3d7CellScrollPlan(0, 3, 8, 2, 1, 8, 15, 64, 60, &p),
        "scroll plan metrics reject y overflow");
    ck(!std_present.d3d7CellScrollPlan(0, 0, 8, 4, 1, 0, 16, 64, 64, &p),
        "scroll plan reject zero cell width");
    ck(!std_present.d3d7CellScrollPlan(0, 0, 8, 4, 1, 9, 16, 64, 64, &p),
        "scroll plan reject cell width");
    ck(!std_present.d3d7CellScrollPlan(0, 0, 8, 4, 1, 8, 17, 64, 64, &p),
        "scroll plan reject cell height");
    ck(!std_present.d3d7CellScrollPlan(0, 0, 8, 4, 1, 8, 16, 0, 64, &p),
        "scroll plan reject zero client width");
    ck(!std_present.d3d7CellScrollPlan(0, 0, 8, 4, 1, 8, 16, 64, 0, &p),
        "scroll plan reject zero client height");
}

pub fn main() void {
    testConstants();
    testGlyphLayout();
    testAtlasFormats();
    testAtlasFixupFormats();
    testAlphaFixup();
    testMaskContrast();
    testColorsAndQuads();
    testCellMetricsGeometry();
    testTextureCapsAndAcquire();
    testCellBatchPlanning();
    testScrollPlan();
    testSelectionStatusCleanup();
    std.io.write("present d3d7 ok\n");
}
