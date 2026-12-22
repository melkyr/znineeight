// win_m5_px_shared_xmod — Windows cross/Wine evidence for the C5 shared pixel
// presenter, additive RGB32 surface, HWND accessor and nearest scaling (1..4)
// on memory, GDI and Wine window paths (D3D7 when available else GDI).
//
// Not in scripts/stdlib/expected_dirs.txt: Windows cross fixture driven by
// scripts/stdlib/run_present_backend_fixtures.sh. The fixture-local GetPixel
// declaration is test-only evidence; no stdlib binding owner is added.
const px = @import("std_gfx_px.zig");
const pal = @import("std_gfx_pal.zig");
const pxpal = @import("std_gfx_px_pal.zig");
const io = @import("std_io.zig");
const os = @import("std_os.zig");

pub extern "stdcall" fn GetPixel(hdc: *void, x: i32, y: i32) u32;

const W: i32 = 160;
const H: i32 = 120;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        io.write("pxshared FAIL ");
        io.write(what);
        io.write("\n");
        os.exit(1);
    }
}

fn strEq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn pattern(x: i32, y: i32) u32 {
    const r: u32 = @intCast(u32, x & 255);
    const g: u32 = @intCast(u32, (y * 3) & 255);
    const b: u32 = @intCast(u32, (x + y) & 255);
    return (r << 16) | (g << 8) | b;
}

// COLORREF is 0x00BBGGRR; RGB32 source lanes are 0x00RRGGBB.
fn colorref(v: u32) u32 {
    const r: u32 = (v >> 16) & 255;
    const g: u32 = (v >> 8) & 255;
    const b: u32 = v & 255;
    return r | (g << 8) | (b << 16);
}

fn checkMapped(dc: *void, x: i32, y: i32, sx: i32, sy: i32) void {
    const want = colorref(pattern(sx, sy));
    const got = GetPixel(dc, x, y);
    if (got != want) {
        io.write("pxshared pixel-bad x=");
        io.printInt(x);
        io.write(" y=");
        io.printInt(y);
        io.write(" got=");
        io.printInt(@intCast(i32, got & 0x7FFFFFFF));
        io.write(" want=");
        io.printInt(@intCast(i32, want & 0x7FFFFFFF));
        io.write("\n");
        @panic("pixel");
    }
}

fn lockAndFill(g: *px.Gfx, w: i32, h: i32) void {
    const lock_opt = px.gfxPxRgb32Lock(g);
    if (lock_opt) |slice| {
        ck(slice.len == @intCast(usize, w * h), "rgb32 lock length");
        var y: i32 = 0;
        while (y < h) : (y += 1) {
            var x: i32 = 0;
            while (x < w) : (x += 1) {
                slice[@intCast(usize, y * w + x)] = pattern(x, y);
            }
        }
    } else {
        @panic("gfxPxRgb32Lock null");
    }
    px.gfxPxRgb32Unlock(g);
}

pub fn main() void {
    // Memory path (no window).
    const gm = px.gfxPxOpenRgb32Memory(8, 4) catch @panic("rgb32 memory open");
    const info_m = px.gfxPxPresenterInfo(gm);
    ck(@enumToInt(info_m.kind) == 0, "memory kind");
    ck(strEq(info_m.name, "memory"), "memory name");
    ck(!info_m.caps.hardware_scroll and !info_m.caps.hardware_scale
        and !info_m.caps.glyph_cache, "memory caps");
    ck(@ptrToInt(px.gfxPxWindowHandle(gm)) == 0, "memory hwnd null");
    lockAndFill(gm, 8, 4);
    px.gfxPxDamage(gm, 0, 0, 4, 4);
    px.gfxPxDamage(gm, 4, 0, 4, 4);
    ck(gm.opaque.damage_count == 1, "memory damage coalesce");
    ck(px.gfxPxPresentScaled(gm, 1, 0), "memory scaled 1");
    var s: u8 = 2;
    while (s <= 4) : (s += 1) {
        ck(px.gfxPxPresentScaled(gm, s, 0), "memory scaled 2..4");
    }
    ck(!px.gfxPxPresentScaled(gm, 0, 0), "memory reject scale 0");
    ck(!px.gfxPxPresentScaled(gm, 5, 0), "memory reject scale 5");
    ck(!px.gfxPxPresentScaled(gm, 2, 1), "memory reject bilinear");
    var stats_m: px.PresenterStats = undefined;
    px.gfxPxPresenterStats(gm, &stats_m);
    ck(stats_m.presents == 4 and stats_m.pixel_rects == 4, "memory stats");
    px.gfxPxClose(gm);
    io.write("pxshared memory ok\n");

    // Windowed RGB32 path: D3D7 when available, else GDI/DD software fallback.
    const g = px.gfxPxOpenRgb32("Z98 PX SHARED PROBE", @intCast(u32, W),
        @intCast(u32, H)) catch @panic("rgb32 window open");
    const hwnd = px.gfxPxWindowHandle(g);
    ck(@ptrToInt(hwnd) != 0, "window hwnd non-null");
    ck(@ptrToInt(hwnd) == @ptrToInt(g.opaque.win), "window hwnd matches state");
    const info = px.gfxPxPresenterInfo(g);
    if (@enumToInt(info.kind) == 3) {
        ck(strEq(info.name, "d3d7"), "window presenter name d3d7");
        ck(!info.caps.hardware_scroll and info.caps.hardware_scale
            and !info.caps.glyph_cache, "d3d7 window caps");
    } else {
        ck(@enumToInt(info.kind) == 2, "window presenter kind gdi");
        ck(strEq(info.name, "gdi"), "window presenter name gdi");
        ck(!info.caps.hardware_scroll and !info.caps.hardware_scale
            and !info.caps.glyph_cache, "gdi window caps");
    }
    lockAndFill(g, W, H);
    px.gfxPxDamage(g, 0, 0, W, H);
    io.write("pxshared windowed ok\n");

    var scale: u8 = 1;
    while (scale <= 4) : (scale += 1) {
        ck(px.gfxPxPresentScaled(g, scale, 0), "window scaled 1..4");
    }
    ck(!px.gfxPxPresentScaled(g, 0, 0), "window reject scale 0");
    ck(!px.gfxPxPresentScaled(g, 5, 0), "window reject scale 5");
    ck(!px.gfxPxPresentScaled(g, 2, 1), "window reject bilinear");
    var stats_w: px.PresenterStats = undefined;
    px.gfxPxPresenterStats(g, &stats_w);
    ck(stats_w.presents == 4 and stats_w.pixel_rects == 4, "window stats");
    io.write("pxshared scaled ok\n");

    // Explicit GDI nearest path evidence + Wine readback at scale 2.
    if (!pxpal.pxGdiPresentRgb32Scaled(hwnd, g.opaque.px_surface, 2)) {
        @panic("pxGdiPresentRgb32Scaled");
    }
    const dc = pal.GetDC(hwnd);
    ck(@ptrToInt(dc) != 0, "GetDC");
    checkMapped(dc, 0, 0, 0, 0);
    checkMapped(dc, 1, 0, 0, 0);
    checkMapped(dc, 2, 0, 1, 0);
    checkMapped(dc, 3, 2, 1, 1);
    checkMapped(dc, 10, 8, 5, 4);
    checkMapped(dc, 79, 59, 39, 29);
    _ = pal.ReleaseDC(hwnd, dc);
    io.write("pxshared gdi readback ok\n");

    px.gfxPxClose(g);
    io.write("pxshared ok\n");
    os.exit(0);
}
