// win_m3_px_variable_xmod — Windows-only cross/Wine evidence for the v164
// variable-size windowed px open and the banded GDI present (P5-M3 Task 11b,
// spec §8.1).
//
// Opens gfxPxOpen at 800x600 and 1024x768, locks, fills a deterministic
// per-row 565 pattern, unlocks, presents the full frame through the px present
// path, calls the GDI 565 present directly at full frame size (it is banded in
// 32-row chunks), then reads back rows around the band boundaries (0, 31, 32,
// 63, 64, last) through GetPixel to prove the band mapping is upright and not
// swapped. It also checks the memory-only dump guard. Every step must succeed
// or the program panics; a clean run prints deterministic lines and exits 0.
//
// This is a Windows cross fixture, not part of the native fixture gate and not
// an expected_dirs.txt entry.
const px = @import("std_gfx_px.zig");
const pal = @import("std_gfx_pal.zig");
const pxpal = @import("std_gfx_px_pal.zig");
const io = @import("std_io.zig");
const os = @import("std_os.zig");

// Test-only local declaration: read a client pixel back after the GDI present.
pub extern "stdcall" fn GetPixel(hdc: *void, x: i32, y: i32) u32;

fn report(tag: []const u8, w: u32, h: u32) void {
    io.write("pxvar ");
    io.write(tag);
    io.write(" ");
    io.printInt(@intCast(i32, w));
    io.write("x");
    io.printInt(@intCast(i32, h));
    io.write("\n");
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn reportPresenter(g: *px.Gfx, w: u32, h: u32) void {
    const info = px.gfxPxPresenterInfo(g);
    if (@enumToInt(info.kind) != 2 or !eq(info.name, "gdi")) {
        @panic("presenter info");
    }
    io.write("pxvar presenter gdi ");
    io.printInt(@intCast(i32, w));
    io.write("x");
    io.printInt(@intCast(i32, h));
    io.write("\n");
}

fn reportStats(g: *px.Gfx, w: u32, h: u32) void {
    var st: px.PresenterStats = undefined;
    px.gfxPxPresenterStats(g, &st);
    if (st.presents != 1 or st.pixel_rects != 1 or st.forced_presents != 0) {
        @panic("presenter stats");
    }
    if (g.opaque.damage_count != 0) @panic("damage not cleared");
    io.write("pxvar stats presents=1 rects=1 ");
    io.printInt(@intCast(i32, w));
    io.write("x");
    io.printInt(@intCast(i32, h));
    io.write("\n");
}

// Row y has a unique 6-bit green ramp and matching red/blue; rows 31/32 and
// 63/64 therefore differ, so a band swap or vertical flip is observable.
fn pattern565(y: i32) u16 {
    const gy: u16 = @intCast(u16, y & 63);
    const r5: u16 = gy >> 1;
    const b5: u16 = gy >> 1;
    return (r5 << 11) | (gy << 5) | b5;
}

// COLORREF is 0x00BBGGRR (low byte red), unlike the BGRX DIB word.
fn colorref565(c: u16) u32 {
    const r5: u32 = @intCast(u32, (c >> 11) & 31);
    const g6: u32 = @intCast(u32, (c >> 5) & 63);
    const b5: u32 = @intCast(u32, c & 31);
    const r8: u32 = (r5 << 3) | (r5 >> 2);
    const g8: u32 = (g6 << 2) | (g6 >> 4);
    const b8: u32 = (b5 << 3) | (b5 >> 2);
    return r8 | (g8 << 8) | (b8 << 16);
}

fn fillRows(sf: px.Surface, w: u32, h: u32) void {
    const pitch: usize = @intCast(usize, sf.pitch);
    var y: i32 = 0;
    while (y < @intCast(i32, h)) : (y += 1) {
        const c = pattern565(y);
        const lo: u8 = @intCast(u8, c & 0xFF);
        const hi: u8 = @intCast(u8, (c >> 8) & 0xFF);
        const row = sf.pixels + @intCast(usize, y) * pitch;
        var x: i32 = 0;
        while (x < @intCast(i32, w)) : (x += 1) {
            const off = @intCast(usize, x) * 2;
            row[off] = lo;
            row[off + 1] = hi;
        }
    }
}

fn checkPixel(dc: *void, x: i32, y: i32) void {
    const want = colorref565(pattern565(y));
    const got = GetPixel(dc, x, y);
    if (got != want) {
        io.write("pxvar band-bad y=");
        io.printInt(y);
        io.write(" x=");
        io.printInt(x);
        io.write(" got=");
        io.printInt(@intCast(i32, got & 0x7FFFFFFF));
        io.write(" want=");
        io.printInt(@intCast(i32, want & 0x7FFFFFFF));
        io.write("\n");
        @panic("band pixel");
    }
}

fn run(w: u32, h: u32) void {
    const g = px.gfxPxOpen("Z98 PX VARIABLE PROBE", w, h) catch @panic("gfxPxOpen");
    report("open", w, h);
    reportPresenter(g, w, h);

    const sf = px.gfxPxLock(g) catch @panic("gfxPxLock");
    fillRows(sf, w, h);
    px.gfxPxUnlock(g);
    report("fill", w, h);

    px.gfxPxPresent(g, 0, 0, @intCast(i32, w), @intCast(i32, h));
    report("present", w, h);
    reportStats(g, w, h);

    if (!pxpal.pxGdiPresent565(g.opaque.win, g.opaque.px_surface, 0, 0,
        @intCast(i32, w), @intCast(i32, h))) {
        @panic("pxGdiPresent565");
    }
    report("gdi", w, h);

    const dc = pal.GetDC(g.opaque.win);
    if (@ptrToInt(dc) == 0) @panic("GetDC");
    const xmid: i32 = @intCast(i32, w / 2);
    const xlast: i32 = @intCast(i32, w - 1);
    checkPixel(dc, 0, 0);
    checkPixel(dc, xmid, 0);
    checkPixel(dc, xlast, 0);
    checkPixel(dc, 0, 31);
    checkPixel(dc, xmid, 31);
    checkPixel(dc, xlast, 31);
    checkPixel(dc, 0, 32);
    checkPixel(dc, xmid, 32);
    checkPixel(dc, xlast, 32);
    checkPixel(dc, 0, 63);
    checkPixel(dc, xmid, 63);
    checkPixel(dc, 0, 64);
    checkPixel(dc, xmid, 64);
    checkPixel(dc, 0, @intCast(i32, h - 1));
    checkPixel(dc, xlast, @intCast(i32, h - 1));
    _ = pal.ReleaseDC(g.opaque.win, dc);
    report("band", w, h);

    if (px.gfxPxDump(g).len != 0) @panic("windowed dump");
    report("dump-memory-only", w, h);

    px.gfxPxClose(g);
    report("close", w, h);
}

pub fn main() void {
    run(800, 600);
    run(1024, 768);
    io.write("px variable ok\n");
    os.exit(0);
}
