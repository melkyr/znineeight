// stdlib_px_core_damage_xmod — pure std_gfx_px_core damage/stats/RGB32/scaling.
//
// Imports only std_gfx_px_core (std_gfx_px imports Windows PAL and cannot run
// under the host fixture runner). Covers damage clipping/coalesce/overflow and
// full-repaint arming, presenter info/stats counters and reset, RGB32 fixed
// canvas dimensions/dump/lock layout, pure RGB32 fill/clip/pitch layout, and
// scaled geometry/nearest-neighbour helpers.
//
// GREEN: deterministic stdout `px core damage ok\n` (RUNRC=0).
const std = @import("std");
const core = @import("std_gfx_px_core.zig");

var g_words: [128]u32 = undefined;
var g_src_words: [16]u32 = undefined;
var g_dst_words: [64]u32 = undefined;
var g_canvas: [640 * 480 * 4]u8 = undefined;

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

fn kindIs(kind: core.PresenterKind, want_memory: bool) bool {
    if (want_memory) return @enumToInt(kind) == 0;
    return @enumToInt(kind) != 0;
}

fn rectEq(a: core.PxRect, b: core.PxRect) bool {
    return a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h;
}

fn statsZero(s: *const core.PresenterStats) bool {
    return s.presents == 0 and s.clean_skips == 0 and s.forced_presents == 0
        and s.changed_cells == 0 and s.cell_runs == 0 and s.glyph_blits == 0
        and s.glyph_cache_hits == 0 and s.glyph_cache_misses == 0
        and s.fill_calls == 0 and s.scroll_calls == 0 and s.scroll_ok == 0
        and s.pixel_rects == 0 and s.present_ticks == 0;
}

fn failOpenRgb32(w: u32, h: u32) bool {
    var ok = false;
    core.gfxPxOpenRgb32Memory(w, h, g_canvas[0..]) catch |err| {
        ok = err == error.OpenFailed;
    };
    return ok;
}

fn shortOpenRgb32(w: u32, h: u32) bool {
    var ok = false;
    core.gfxPxOpenRgb32Memory(w, h, g_canvas[0..8]) catch |err| {
        ok = err == error.OutOfMemory;
    };
    return ok;
}

fn testOpenLayout() void {
    ck(failOpenRgb32(0, 8), "rgb32 open zero width");
    ck(failOpenRgb32(8, 0), "rgb32 open zero height");
    ck(failOpenRgb32(641, 8), "rgb32 open width limit");
    ck(failOpenRgb32(8, 481), "rgb32 open height limit");
    ck(shortOpenRgb32(8, 4), "rgb32 open short buffer");

    const g = core.gfxPxOpenRgb32Memory(8, 4, g_canvas[0..]) catch @panic("rgb32 open 8x4");
    ck(@ptrToInt(core.gfxPxWindowHandle(g)) == 0, "memory window handle null");
    ck(core.gfxPxDump(g).len == 8 * 4 * 4, "rgb32 memory dump bytes");

    const lock_opt = core.gfxPxRgb32Lock(g);
    if (lock_opt) |slice| {
        ck(slice.len == 8 * 4, "rgb32 lock slice length");
        var y: u32 = 0;
        while (y < 4) : (y += 1) {
            var x: u32 = 0;
            while (x < 8) : (x += 1) {
                slice[@intCast(usize, y * 8 + x)] =
                    0x00010203 + @intCast(u32, y * 16 + x);
            }
        }
    } else {
        @panic("rgb32 memory lock null");
    }
    core.gfxPxRgb32Unlock(g);
    core.gfxPxRgb32Unlock(g);

    const lock2 = core.gfxPxRgb32Lock(g);
    if (lock2) |slice| {
        ck(slice[0] == 0x00010203, "rgb32 lock preserves pixel 0");
        ck(slice[31] == 0x00010203 + 55, "rgb32 lock preserves pixel 31");
    } else {
        @panic("rgb32 relock null");
    }
    core.gfxPxRgb32Unlock(g);
    ck(core.gfxPxDump(g).len == 128, "rgb32 dump stays tight after lock");

    const gmax = core.gfxPxOpenRgb32Memory(640, 480, g_canvas[0..]) catch @panic("rgb32 open max");
    ck(core.gfxPxDump(gmax).len == 640 * 480 * 4, "rgb32 max dump bytes");
    const max_lock = core.gfxPxRgb32Lock(gmax);
    if (max_lock) |slice| {
        ck(slice.len == 640 * 480, "rgb32 max lock slice");
    } else {
        @panic("rgb32 max lock null");
    }
    core.gfxPxRgb32Unlock(gmax);

    const g565 = core.gfxPxOpenMemory(8, 4, g_canvas[0..]) catch @panic("565 open");
    ck(core.gfxPxDump(g565).len == 8 * 4 * 2, "565 dump unchanged");
    ck(core.gfxPxRgb32Lock(g565) == null, "565 rgb32 lock null");
}

fn surf32(words: [*]u32, pitch: i32, w: u32, h: u32) core.Surface32 {
    return core.Surface32{
        .pixels = words,
        .pitch = pitch,
        .w = w,
        .h = h,
    };
}

fn testFill32() void {
    var i: usize = 0;
    while (i < 128) : (i += 1) g_words[i] = 0x00DEAD00 + @intCast(u32, i);
    var sf = surf32(@ptrCast([*]u32, &g_words[0]), 40, 8, 4);
    // 8x4 surface, pitch 40 bytes (10 words): columns 8..9 are row padding.
    core.pxCoreFill32(&sf, 0, 0, 8, 4, 0x00112233);
    var y: usize = 0;
    while (y < 4) : (y += 1) {
        var x: usize = 0;
        while (x < 8) : (x += 1) {
            ck(g_words[y * 10 + x] == 0x00112233, "fill32 body");
        }
        ck(g_words[y * 10 + 8] == 0x00DEAD00 + @intCast(u32, y * 10 + 8),
            "fill32 pad 0 untouched");
        ck(g_words[y * 10 + 9] == 0x00DEAD00 + @intCast(u32, y * 10 + 9),
            "fill32 pad 1 untouched");
    }

    // Top byte is normalized to the 0x00RRGGBB lane.
    core.pxCoreFill32(&sf, 0, 0, 1, 1, 0xFF445566);
    ck(g_words[0] == 0x00445566, "fill32 masks alpha lane");

    // Negative clip and right/bottom clip.
    core.pxCoreFill32(&sf, -2, -1, 4, 3, 0x00AABBCC);
    ck(g_words[0] == 0x00AABBCC and g_words[1] == 0x00AABBCC, "fill32 neg top row");
    ck(g_words[10] == 0x00AABBCC and g_words[11] == 0x00AABBCC, "fill32 neg row 1");
    ck(g_words[2] == 0x00112233, "fill32 left clip right edge");
    ck(g_words[20] == 0x00112233, "fill32 bottom clip below");
    ck(g_words[10 + 8] == 0x00DEAD00 + 18, "fill32 clipped pad");

    core.pxCoreFill32(&sf, 6, 2, 10, 10, 0x00010203);
    ck(g_words[20 + 6] == 0x00010203 and g_words[30 + 7] == 0x00010203,
        "fill32 right/bottom clip filled");
    ck(g_words[20 + 5] == 0x00112233, "fill32 right clip left neighbor");
    ck(g_words[10 + 6] == 0x00112233, "fill32 bottom clip upper neighbor");

    core.pxCoreFill32(&sf, 0, 0, 0, 4, 0x00FFFFFF);
    core.pxCoreFill32(&sf, 0, 0, 4, -1, 0x00FFFFFF);
    core.pxCoreFill32(&sf, 20, 20, 4, 4, 0x00FFFFFF);
    ck(g_words[0] == 0x00AABBCC, "fill32 zero/outside ignored");
}

fn testScaleHelpers() void {
    ck(!core.pxCoreScaleValid(0, 0), "scale 0 invalid");
    ck(core.pxCoreScaleValid(1, 0), "scale 1 valid");
    ck(core.pxCoreScaleValid(4, 0), "scale 4 valid");
    ck(!core.pxCoreScaleValid(5, 0), "scale 5 invalid");
    ck(!core.pxCoreScaleValid(2, 1), "bilinear filter reserved pre-D3D7");

    const s2 = core.pxCoreScaledSize(160, 144, 2);
    ck(s2.w == 320 and s2.h == 288, "scaled size 2x");
    const s4 = core.pxCoreScaledSize(400, 300, 4);
    ck(s4.w == 1600 and s4.h == 1200, "scaled size 4x");
    const bad = core.pxCoreScaledSize(10, 10, 0);
    ck(bad.w == 0 and bad.h == 0, "scaled size invalid zero");

    ck(core.pxCoreScaleMap(-5, 2) == 0, "scale map negative clamp");
    ck(core.pxCoreScaleMap(0, 2) == 0, "scale map origin");
    ck(core.pxCoreScaleMap(5, 2) == 2, "scale map floor 2x");
    ck(core.pxCoreScaleMap(7, 3) == 2, "scale map floor 3x");
    ck(core.pxCoreScaleMap(7, 4) == 1, "scale map floor 4x");

    const c = core.pxCoreScaleClip(320, 288, 160, 120);
    ck(c.w == 160 and c.h == 120, "scale clip to client");
    const c2 = core.pxCoreScaleClip(80, 60, 160, 120);
    ck(c2.w == 80 and c2.h == 60, "scale clip keeps smaller dest");

    // 3x2 source at pitch 16 bytes (4 words): row pad word 3/7 untouched.
    var i: usize = 0;
    while (i < 16) : (i += 1) g_src_words[i] = 0x00EEEEEE;
    i = 0;
    while (i < 64) : (i += 1) g_dst_words[i] = 0x00DDDDDD;
    g_src_words[0] = 1;
    g_src_words[1] = 2;
    g_src_words[2] = 3;
    g_src_words[4] = 4;
    g_src_words[5] = 5;
    g_src_words[6] = 6;
    var src = surf32(@ptrCast([*]u32, &g_src_words[0]), 16, 3, 2);
    var dst = surf32(@ptrCast([*]u32, &g_dst_words[0]), 32, 6, 4);
    ck(core.pxCoreScaleNearest32(&src, &dst, 2, 6, 4), "scale nearest 2x");
    ck(g_dst_words[0] == 1 and g_dst_words[1] == 1 and g_dst_words[2] == 2
        and g_dst_words[3] == 2 and g_dst_words[4] == 3 and g_dst_words[5] == 3,
        "scale nearest row 0");
    ck(g_dst_words[8] == 1 and g_dst_words[9] == 1 and g_dst_words[13] == 3,
        "scale nearest row 1 repeats");
    ck(g_dst_words[16] == 4 and g_dst_words[17] == 4 and g_dst_words[21] == 6,
        "scale nearest row 2");
    ck(g_dst_words[29] == 6, "scale nearest row 3 last");
    ck(g_dst_words[6] == 0x00DDDDDD and g_dst_words[7] == 0x00DDDDDD,
        "scale nearest dst pad untouched");
    ck(g_src_words[3] == 0x00EEEEEE and g_src_words[7] == 0x00EEEEEE,
        "scale nearest src pad untouched");

    // Partial copy clips to copy_w/copy_h and leaves the rest untouched.
    i = 0;
    while (i < 64) : (i += 1) g_dst_words[i] = 0x00CCCCCC;
    ck(core.pxCoreScaleNearest32(&src, &dst, 2, 3, 2), "scale nearest partial");
    ck(g_dst_words[2] == 2 and g_dst_words[8] == 1, "scale nearest partial body");
    ck(g_dst_words[3] == 0x00CCCCCC and g_dst_words[16] == 0x00CCCCCC,
        "scale nearest partial tail untouched");
    ck(!core.pxCoreScaleNearest32(&src, &dst, 0, 6, 4), "scale nearest rejects 0");
}

fn testDamageStats() void {
    const g = core.gfxPxOpenRgb32Memory(16, 16, g_canvas[0..]) catch @panic("damage open");
    const info = core.gfxPxPresenterInfo(g);
    ck(kindIs(info.kind, true), "memory info kind");
    ck(strEq(info.name, "memory"), "memory info name");
    ck(!info.caps.hardware_scroll and !info.caps.hardware_scale
        and !info.caps.glyph_cache, "memory info caps false");
    var st: core.PresenterStats = undefined;
    core.gfxPxPresenterStats(g, &st);
    ck(statsZero(&st), "fresh stats zero");
    ck(g.opaque.damage_count == 0 and !core.pxCoreNeedsFullRepaint(g.opaque),
        "fresh damage clear");

    core.gfxPxDamage(g, 0, 0, 4, 4);
    ck(g.opaque.damage_count == 1, "damage one rect");
    ck(rectEq(g.opaque.damage[0], core.PxRect{ .x = 0, .y = 0, .w = 4, .h = 4 }),
        "damage rect exact");
    core.gfxPxDamage(g, 4, 0, 4, 4);
    ck(g.opaque.damage_count == 1, "damage horizontal touch coalesce");
    ck(rectEq(g.opaque.damage[0], core.PxRect{ .x = 0, .y = 0, .w = 8, .h = 4 }),
        "damage horizontal merged rect");
    core.gfxPxDamage(g, 0, 4, 8, 2);
    ck(g.opaque.damage_count == 1, "damage vertical touch coalesce");
    ck(rectEq(g.opaque.damage[0], core.PxRect{ .x = 0, .y = 0, .w = 8, .h = 6 }),
        "damage vertical merged rect");
    core.gfxPxDamage(g, 10, 10, 2, 2);
    ck(g.opaque.damage_count == 2, "damage disjoint second rect");
    ck(rectEq(g.opaque.damage[1], core.PxRect{ .x = 10, .y = 10, .w = 2, .h = 2 }),
        "damage second rect exact");

    // PresentScaled consumes pending damage and records stats.
    ck(core.gfxPxPresentScaled(g, 2, 0), "present scaled memory 2");
    ck(g.opaque.damage_count == 0, "present clears pending damage");
    core.gfxPxPresenterStats(g, &st);
    ck(st.presents == 1 and st.pixel_rects == 1 and st.forced_presents == 0,
        "present stats first");
    ck(!core.gfxPxPresentScaled(g, 0, 0), "present scaled rejects 0");
    ck(!core.gfxPxPresentScaled(g, 5, 0), "present scaled rejects 5");
    ck(!core.gfxPxPresentScaled(g, 2, 1), "present scaled rejects bilinear");
    core.gfxPxPresenterStats(g, &st);
    ck(st.presents == 1, "invalid scaled no stat change");
    var sc: u8 = 1;
    while (sc <= 4) : (sc += 1) {
        ck(core.gfxPxPresentScaled(g, sc, 0), "present scaled 1..4");
    }
    core.gfxPxPresenterStats(g, &st);
    ck(st.presents == 5 and st.pixel_rects == 5, "present stats 1..4");
    core.pxCoreStatsReset(g.opaque);
    core.gfxPxPresenterStats(g, &st);
    ck(statsZero(&st), "stats reset");

    // Clipping and ignored damage rects.
    const gc = core.gfxPxOpenRgb32Memory(8, 8, g_canvas[0..]) catch @panic("clip open");
    core.gfxPxDamage(gc, -2, -3, 4, 5);
    ck(gc.opaque.damage_count == 1, "clipped damage count");
    ck(rectEq(gc.opaque.damage[0], core.PxRect{ .x = 0, .y = 0, .w = 2, .h = 2 }),
        "clipped damage rect");
    core.gfxPxDamage(gc, 7, 7, 4, 4);
    ck(gc.opaque.damage_count == 2, "clipped edge damage added");
    core.gfxPxDamage(gc, 8, 0, 4, 4);
    core.gfxPxDamage(gc, 0, 8, 4, 4);
    core.gfxPxDamage(gc, 0, 0, 0, 4);
    core.gfxPxDamage(gc, 0, 0, 4, -1);
    ck(gc.opaque.damage_count == 2, "outside/zero damage ignored");

    // 32 disjoint rects fit; the 33rd arms full repaint and clears the list.
    const go = core.gfxPxOpenRgb32Memory(32, 32, g_canvas[0..]) catch @panic("overflow open");
    var i: u32 = 0;
    while (i < 16) : (i += 1) {
        core.gfxPxDamage(go, @intCast(i32, i * 2), 0, 1, 1);
        core.gfxPxDamage(go, @intCast(i32, i * 2), 16, 1, 1);
    }
    ck(go.opaque.damage_count == 32, "damage 32 disjoint retained");
    ck(!core.pxCoreNeedsFullRepaint(go.opaque), "under overflow not full");
    core.gfxPxDamage(go, 30, 30, 1, 1);
    ck(go.opaque.damage_count == 0, "overflow clears damage list");
    ck(core.pxCoreNeedsFullRepaint(go.opaque), "overflow arms full repaint");
    core.pxCoreClearFullRepaint(go.opaque);
    ck(!core.pxCoreNeedsFullRepaint(go.opaque), "clear full repaint");
}

fn testD3d7PixelContract() void {
    ck(core.pxCorePixelFormatOk(@enumToInt(core.PixelFormat.rgb565)),
        "d3d7 format rgb565");
    ck(core.pxCorePixelFormatOk(@enumToInt(core.PixelFormat.rgb32)),
        "d3d7 format rgb32");
    ck(!core.pxCorePixelFormatOk(2), "d3d7 format reject 2");
    ck(!core.pxCorePixelFormatOk(255), "d3d7 format reject 255");
    ck(core.pxCorePixelFormatBpp(@enumToInt(core.PixelFormat.rgb565)) == 2,
        "d3d7 bpp 565");
    ck(core.pxCorePixelFormatBpp(@enumToInt(core.PixelFormat.rgb32)) == 4,
        "d3d7 bpp 32");
    ck(core.pxCorePixelFormatBpp(2) == 0, "d3d7 bpp invalid");

    ck(core.pxCoreD3d7PixelFilterOk(0), "d3d7 filter nearest ok");
    ck(!core.pxCoreD3d7PixelFilterOk(1), "d3d7 filter bilinear rejected");
    ck(!core.pxCoreD3d7PixelFilterOk(2), "d3d7 filter other rejected");

    // 1:1 full and damage-rect geometry equivalence, plus scaled destination
    // outside the texture/client bounds (target clipping is the caller's job).
    ck(core.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 8, 4, 0, 0, 8, 4, 0),
        "d3d7 present 1:1 full");
    ck(core.pxCoreD3d7PresentRectOk(8, 4, 2, 1, 3, 2, 2, 1, 3, 2, 0),
        "d3d7 present damage rect");
    ck(core.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 32, 16, 0, 0, 8, 4, 0),
        "d3d7 present scaled dest");
    ck(!core.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 8, 4, 0, 0, 8, 4, 1),
        "d3d7 present rejects bilinear");
    ck(!core.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 8, 4, 1, 0, 8, 4, 0),
        "d3d7 present source x bounds");
    ck(!core.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 8, 4, 0, 1, 8, 4, 0),
        "d3d7 present source y bounds");
    ck(!core.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 0, 4, 0, 0, 8, 4, 0),
        "d3d7 present zero dest");
    ck(!core.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 8, 4, 0, 0, 0, 4, 0),
        "d3d7 present zero source");
    ck(!core.pxCoreD3d7PresentRectOk(8, 4, 0, 0, 8, 4, -1, 0, 4, 4, 0),
        "d3d7 present negative source");

    // Nearest scale mapping matches the shared CPU/GDI scale rule.
    var s: u8 = 1;
    while (s <= 4) : (s += 1) {
        ck(core.pxCoreScaleValid(s, 0), "d3d7 scale valid");
        ck(!core.pxCoreScaleValid(s, 1), "d3d7 scale bilinear invalid");
        const sz = core.pxCoreScaledSize(8, 4, s);
        ck(sz.w == 8 * @intCast(u32, s) and sz.h == 4 * @intCast(u32, s),
            "d3d7 scaled size");
        ck(core.pxCoreScaleMap(@intCast(i32, s) - 1, s) == 0,
            "d3d7 scaled map first");
        ck(core.pxCoreScaleMap(@intCast(i32, s), s) == 1,
            "d3d7 scaled map boundary");
    }

    const g = core.gfxPxOpenRgb32Memory(16, 16, g_canvas[0..]) catch @panic("d3d7 info open");
    const info0 = core.gfxPxPresenterInfo(g);
    ck(@enumToInt(info0.kind) == 0 and strEq(info0.name, "memory"),
        "d3d7 info memory default");
    ck(!core.pxCoreD3d7Active(g.opaque), "d3d7 active default false");
    core.pxCoreSetD3d7(g.opaque, true);
    ck(core.pxCoreD3d7Active(g.opaque), "d3d7 active set");
    const info1 = core.gfxPxPresenterInfo(g);
    ck(@enumToInt(info1.kind) == 3 and strEq(info1.name, "d3d7"),
        "d3d7 info kind/name");
    ck(info1.caps.hardware_scale and !info1.caps.hardware_scroll
        and !info1.caps.glyph_cache, "d3d7 info caps");
    core.pxCoreSetD3d7(g.opaque, false);
    const info2 = core.gfxPxPresenterInfo(g);
    ck(@enumToInt(info2.kind) == 0 and strEq(info2.name, "memory"),
        "d3d7 info back memory");
}

pub fn main() void {
    testOpenLayout();
    testFill32();
    testScaleHelpers();
    testDamageStats();
    testD3d7PixelContract();
    std.io.write("px core damage ok\n");
}
