// std_gfx_px.zig — Z98 Windows binding for the UNDERSANDED M9 pixel tier.
//
// This is the thin wrapper over the shared std_gfx_pal window/pump and the
// directly-imported pixel PAL (std_gfx_px_pal.zig). The pure pixel core
// (std_gfx_px_core.zig) owns Surface/Sprite/PxError/Bar and every locked-pixel
// operation with no owned canvas or heap; this module owns the lazy GPA canvas
// for public memory opens, the 16bpp 565/RGB32 system-memory offscreens, the
// lock state, the 1:1 Blt present, the px-only GDI fallback, and the event
// delegation to std_gfx_pal. It creates no second window when attached to an
// open std_gfx cell window.

const core = @import("std_gfx_px_core.zig");
const pal = @import("std_gfx_pal.zig");
const pxpal = @import("std_gfx_px_pal.zig");
const d3d7_pal = @import("std_gfx_d3d7_pal.zig");
const std_present = @import("std_present.zig");
const gfx = @import("std_gfx.zig");
const gpa_mod = @import("std_gpa.zig");
const io = @import("std_io.zig");
const os = @import("std_os.zig");

pub const PxError = core.PxError;
pub const Surface = core.Surface;
pub const Sprite = core.Sprite;
pub const Bar = core.Bar;
pub const PxRect = core.PxRect;
pub const GlyphFont = core.GlyphFont;
pub const Gfx = core.Gfx;
pub const MAX_PX_W = core.MAX_PX_W;
pub const MAX_PX_H = core.MAX_PX_H;
pub const MAX_VIEW_W = core.MAX_VIEW_W;
pub const MAX_VIEW_H = core.MAX_VIEW_H;
pub const PixelFormat = core.PixelFormat;
pub const PresenterInfo = core.PresenterInfo;
pub const PresenterCaps = core.PresenterCaps;
pub const PresenterStats = core.PresenterStats;
pub const PresenterKind = core.PresenterKind;
pub const Surface32 = core.Surface32;
pub const PxSize = core.PxSize;

var g_px_state: core.GfxState = undefined;
var g_px_gfx: Gfx = undefined;
var g_px_win_state: pal.State = undefined;
var g_fallback_logged: bool = false;
var g_present_rects: [33]PxRect = undefined;

// Wrapper-owned lazy GPA canvas for memory opens. Allocated on first
// gfxPxOpenMemory/gfxPxOpenRgb32Memory, reused while capacity suffices, grown
// on demand, and freed/deinitialized by gfxPxClose. No static canvas BSS.
var g_mem_gpa: gpa_mod.Gpa = undefined;
var g_mem_ptr: [*]u8 = undefined;
var g_mem_cap: usize = 0;
var g_mem_gpa_live: bool = false;

var g_px_d3d7: d3d7_pal.D3d7 = undefined;
var g_px_d3d7_active: bool = false;
var g_px_d3d7_shared: bool = false;
var g_px_d3d7_shared_w: u32 = 0;
var g_px_d3d7_shared_h: u32 = 0;

fn strEq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn envIs(name: []const u8, value: []const u8) bool {
    if (os.env(name)) |v| return strEq(v, value);
    return false;
}

// Startup pixel presenter preference: auto prefers D3D7 unless a CPU/software
// fallback hook is forced; explicit Z98_GFX_PRESENTER=d3d7 always attempts it
// and any other explicit value disables D3D7 (existing CPU/GDI/DD path).
fn d3d7Preferred() bool {
    if (os.env("Z98_GFX_PRESENTER")) |v| {
        if (strEq(v, "d3d7")) return true;
        if (!strEq(v, "auto")) return false;
    }
    if (envIs("Z98_GFX_SOFTWARE", "1")) return false;
    if (envIs("Z98_GFX_FORCE_TEXT_FALLBACK", "1")) return false;
    if (envIs("Z98_GFX_NO_GLYPH_CACHE", "1")) return false;
    return true;
}

fn syncPresenterFallback(s: *core.GfxState) void {
    if (core.pxCoreD3d7Active(s)) {
        s.fallback = false;
        return;
    }
    if (d3d7Preferred()) {
        s.fallback = true;
        return;
    }
    s.fallback = s.gdi_fallback;
}

fn dropD3d7(s: *core.GfxState) void {
    if (g_px_d3d7_active) {
        d3d7_pal.d3d7PixelDestroy(g_px_d3d7);
        if (!g_px_d3d7_shared) d3d7_pal.d3d7Close(g_px_d3d7);
        g_px_d3d7_active = false;
        g_px_d3d7_shared = false;
    }
    g_px_d3d7_shared_w = 0;
    g_px_d3d7_shared_h = 0;
    core.pxCoreSetD3d7(s, false);
}

// The D3D7 target belongs to the window client, not the pixel canvas: a
// standalone px window uses its fixed canvas dims, while an attached px window
// uses the owning cell window's current client dims.
fn d3d7ClientDims(s: *core.GfxState, out_w: *u32, out_h: *u32) void {
    if (s.owned or @ptrToInt(s.pst) == 0) {
        out_w.* = s.w;
        out_h.* = s.h;
        return;
    }
    const pst: *pal.State = @ptrCast(*pal.State, s.pst);
    if (pst.last_client_w != 0 and pst.last_client_h != 0) {
        out_w.* = pst.last_client_w;
        out_h.* = pst.last_client_h;
        return;
    }
    out_w.* = pst.cols * pst.cw;
    out_h.* = pst.rows * pst.ch;
}

fn sharedD3d7Current(s: *core.GfxState) bool {
    var tw: u32 = 0;
    var th: u32 = 0;
    d3d7ClientDims(s, &tw, &th);
    if (tw == 0 or th == 0) return false;
    if (tw != g_px_d3d7_shared_w or th != g_px_d3d7_shared_h) return false;
    return d3d7_pal.d3d7CurrentFor(s.win, tw, th) != null;
}

fn tryD3d7(s: *core.GfxState) void {
    if (s.mem_only) return;
    if (!d3d7Preferred()) {
        core.pxCoreSetD3d7(s, false);
        return;
    }
    if (@ptrToInt(s.win) == 0 or @ptrToInt(s.dd7) == 0 or
        @ptrToInt(s.primary) == 0) {
        return;
    }
    var cell_w: u32 = 8;
    var cell_h: u32 = 16;
    if (@ptrToInt(s.pst) != 0) {
        const pst: *pal.State = @ptrCast(*pal.State, s.pst);
        if (std_present.d3d7CellMetricsOk(pst.cw, pst.ch)) {
            cell_w = pst.cw;
            cell_h = pst.ch;
        } else {
            return;
        }
    }
    var target_w: u32 = 0;
    var target_h: u32 = 0;
    d3d7ClientDims(s, &target_w, &target_h);
    if (target_w == 0 or target_h == 0) return;
    var d: d3d7_pal.D3d7 = undefined;
    var shared = false;
    if (d3d7_pal.d3d7CurrentFor(s.win, target_w, target_h)) |cur| {
        d = cur;
        shared = true;
    } else {
        // Another owner holds the single global D3D7 state at different
        // window/client dims: fall back cleanly, never open a second instance.
        if (d3d7_pal.d3d7Opened()) {
            core.pxCoreSetD3d7(s, false);
            return;
        }
        const cfg = d3d7_pal.D3d7Config{
            .hwnd = s.win,
            .ddraw7 = s.dd7,
            .primary = s.primary,
            .client_w = target_w,
            .client_h = target_h,
            .atlas_w = 1024,
            .atlas_h = 32,
            .cell_w = @intCast(u16, cell_w),
            .cell_h = @intCast(u16, cell_h),
        };
        d = d3d7_pal.d3d7Open(&cfg) catch return;
        if (d3d7_pal.d3d7Lost(d)) {
            d3d7_pal.d3d7Close(d);
            return;
        }
    }
    if (!d3d7_pal.d3d7PixelCreate(d, @enumToInt(s.format), s.w, s.h)) {
        if (!shared) d3d7_pal.d3d7Close(d);
        return;
    }
    g_px_d3d7 = d;
    g_px_d3d7_active = true;
    g_px_d3d7_shared = shared;
    g_px_d3d7_shared_w = 0;
    g_px_d3d7_shared_h = 0;
    if (shared) {
        g_px_d3d7_shared_w = target_w;
        g_px_d3d7_shared_h = target_h;
    }
    core.pxCoreSetD3d7(s, true);
}

fn uploadD3d7(s: *core.GfxState) bool {
    if (!g_px_d3d7_active) return false;
    if (@ptrToInt(s.px_surface) == 0 or s.h == 0) return false;
    var pixels: *void = pal.nullHandle();
    var pitch: i32 = 0;
    if (!pxpal.pxLock(s.px_surface, &pixels, &pitch)) return false;
    if (pitch <= 0) {
        _ = pxpal.pxUnlock(s.px_surface);
        return false;
    }
    const bpp: u32 = if (s.format == .rgb32) 4 else 2;
    const row_bytes: usize = @intCast(usize, s.w) * @intCast(usize, bpp);
    const pitch_u: usize = @intCast(usize, pitch);
    if (pitch_u < row_bytes) {
        _ = pxpal.pxUnlock(s.px_surface);
        return false;
    }
    const len: usize = @intCast(usize, s.h - 1) * pitch_u + row_bytes;
    const base: [*]const u8 = @ptrCast([*]const u8, pixels);
    const ok = d3d7_pal.d3d7PixelUpdate(g_px_d3d7, base[0..len],
        @intCast(u32, pitch));
    if (!pxpal.pxUnlock(s.px_surface)) return false;
    return ok;
}

fn d3d7ReadyUpload(s: *core.GfxState) bool {
    if (!g_px_d3d7_active) return false;
    if (d3d7_pal.d3d7Lost(g_px_d3d7)) {
        if (!d3d7_pal.d3d7Restore(g_px_d3d7)) return false;
        core.pxCoreMarkRestored(s);
    }
    if (uploadD3d7(s)) return true;
    if (!g_px_d3d7_shared) return false;
    // The cell owner may have closed/recreated D3D7 on resize/restore and
    // released the shared pixel texture. Reuse the same shared state when it
    // still matches this window/client by recreating the pixel texture;
    // otherwise let the caller fall back cleanly with full repaint.
    if (!sharedD3d7Current(s)) return false;
    if (!d3d7_pal.d3d7PixelCreate(g_px_d3d7, @enumToInt(s.format), s.w, s.h)) {
        return false;
    }
    core.pxCoreMarkRestored(s);
    return uploadD3d7(s);
}

fn d3d7RuntimeFallback(s: *core.GfxState) void {
    dropD3d7(s);
    core.pxCoreMarkRestored(s);
    s.fallback = true;
}

fn ensureMemoryCanvas(need: usize) PxError![]u8 {
    if (need == 0) return error.OutOfMemory;
    if (!g_mem_gpa_live) {
        g_mem_gpa = gpa_mod.gpaInit(gpa_mod.gpaConfigTarget32()) catch {
            return error.OutOfMemory;
        };
        g_mem_gpa_live = true;
        g_mem_cap = 0;
    }
    if (need > g_mem_cap) {
        if (g_mem_cap == 0) {
            const p = gpa_mod.gpaAlloc(&g_mem_gpa, need, 8) orelse {
                return error.OutOfMemory;
            };
            g_mem_ptr = p;
            g_mem_cap = need;
        } else {
            const p = gpa_mod.gpaResize(&g_mem_gpa, g_mem_ptr, need, 8) orelse {
                return error.OutOfMemory;
            };
            g_mem_ptr = p;
            g_mem_cap = need;
        }
    }
    return g_mem_ptr[0..need];
}

fn freeMemoryCanvas() void {
    if (g_mem_gpa_live) {
        if (g_mem_cap != 0) {
            _ = gpa_mod.gpaFree(&g_mem_gpa, g_mem_ptr);
        }
        gpa_mod.gpaDeinit(&g_mem_gpa);
        g_mem_gpa_live = false;
    }
    g_mem_cap = 0;
}

// Public memory target: validate the 640x480 memory limits, ensure the
// wrapper-owned GPA canvas covers w*h*bpp bytes, and hand the caller-owned
// slice to the pure core.
pub fn gfxPxOpenMemory(w: u32, h: u32) PxError!*Gfx {
    if (w == 0 or h == 0 or w > core.MAX_PX_W or h > core.MAX_PX_H) {
        return error.OpenFailed;
    }
    const need: usize = @intCast(usize, w) * @intCast(usize, h) * 2;
    const buf = ensureMemoryCanvas(need) catch return error.OutOfMemory;
    return core.gfxPxOpenMemory(w, h, buf);
}

pub fn gfxPxOpenRgb32Memory(w: u32, h: u32) PxError!*Gfx {
    if (w == 0 or h == 0 or w > core.MAX_PX_W or h > core.MAX_PX_H) {
        return error.OpenFailed;
    }
    const need: usize = @intCast(usize, w) * @intCast(usize, h) * 4;
    const buf = ensureMemoryCanvas(need) catch return error.OutOfMemory;
    return core.gfxPxOpenRgb32Memory(w, h, buf);
}

pub fn gfxPxDump(g: *Gfx) []const u8 {
    return core.gfxPxDump(g);
}

fn warnUnlocked(s: *core.GfxState) void {
    if (s.unlocked_logged) return;
    s.unlocked_logged = true;
    io.write("gfxPx: fill/blit while unlocked ignored\n");
}

fn warnPresent(s: *core.GfxState, what: []const u8) void {
    if (s.present_failed_logged) return;
    s.present_failed_logged = true;
    io.write("gfxPx: present failed");
    if (what.len != 0) {
        io.write(" (");
        io.write(what);
        io.write(")");
    }
    io.write("\n");
}

fn bind(s: *core.GfxState, pst: *pal.State, surface: *void, owned: bool,
    fmt: core.PixelFormat, w: u32, h: u32) void {
    s.pixels = @ptrCast([*]u8, pal.nullHandle());
    s.pitch = 0;
    s.w = w;
    s.h = h;
    s.mem_only = false;
    s.opened = true;
    s.win = pst.hwnd;
    s.dd7 = pst.dd7;
    s.primary = pst.primary;
    s.px_surface = surface;
    s.pst = @ptrCast(*void, pst);
    s.locked = false;
    s.owned = owned;
    s.format = fmt;
    if (fmt == .rgb32) {
        s.gdi_fallback = @ptrToInt(pst.primary) == 0 or !pxpal.pxPrimaryIsRgb32(pst.primary);
    } else {
        s.gdi_fallback = @ptrToInt(pst.primary) == 0 or !pxpal.pxPrimaryIs565(pst.primary);
    }
    s.fallback = s.gdi_fallback;
    s.d3d7_active = false;
    s.surface_lost = false;
    s.needs_full_repaint = false;
    s.unlocked_logged = false;
    s.present_failed_logged = false;
    s.damage_count = 0;
    s.stage_surface = pal.nullHandle();
    s.stage_w = 0;
    s.stage_h = 0;
    core.pxCoreStatsReset(s);
    g_fallback_logged = s.gdi_fallback;
    // One-time backend evidence on process stdout, the same stream cell's
    // pal.logLine uses (logLine is a thin io.write wrapper); collectors read
    // stdout for both. Keep this exactly once per bind: a non-565 primary is
    // GDI from the start and must not log again on a later DD transition.
    if (s.gdi_fallback) {
        io.write("gfxPx: backend=gdi\n");
    } else {
        io.write("gfxPx: backend=ddraw\n");
    }
    if (g_px_d3d7_active) dropD3d7(s);
    tryD3d7(s);
    syncPresenterFallback(s);
}

// Standalone variable-size px window (w/h in 1..MAX_VIEW_W x MAX_VIEW_H).
// pal.openOptions creates the window + DD7 + primary clipper without opening a
// cell D3D7 instance; pxFixClient makes the client exactly w x h and removes
// the resizable frame, and bind/tryD3d7 opens the one D3D7 state at that fixed
// px client size. The cell/back/atlas resources in pal.State are released by
// gfxPxClose because this px Gfx owns the window. Memory mode and gfxPxAttach
// keep the 640x480 canvas.
pub fn gfxPxOpen(title: []const u8, w: u32, h: u32) PxError!*Gfx {
    if (w == 0 or h == 0 or w > core.MAX_VIEW_W or h > core.MAX_VIEW_H) {
        return error.OpenFailed;
    }
    if (!pxpal.pxDepthOk()) return error.OpenFailed;
    if (!pal.openOptions(title, 80, 30, &g_px_win_state, .{ .cell_d3d7 = false })) return error.OpenFailed;
    if (!pxpal.pxFixClient(&g_px_win_state, w, h)) {
        pal.close(&g_px_win_state);
        return error.OpenFailed;
    }
    if (@ptrToInt(g_px_win_state.dd7) == 0 or @ptrToInt(g_px_win_state.primary) == 0) {
        pal.close(&g_px_win_state);
        return error.OpenFailed;
    }
    const surface = pxpal.pxCreate565(g_px_win_state.dd7, w, h);
    if (@ptrToInt(surface) == 0) {
        pal.close(&g_px_win_state);
        return error.OpenFailed;
    }
    bind(&g_px_state, &g_px_win_state, surface, true, .rgb565, w, h);
    g_px_gfx.opaque = &g_px_state;
    return &g_px_gfx;
}

// Standalone RGB32 window sharing the same fixed-client window/DD7/clipper
// setup as the 565 open, with a 32bpp system-memory offscreen.
pub fn gfxPxOpenRgb32(title: []const u8, w: u32, h: u32) PxError!*Gfx {
    if (w == 0 or h == 0 or w > core.MAX_VIEW_W or h > core.MAX_VIEW_H) {
        return error.OpenFailed;
    }
    if (!pxpal.pxDepthOk()) return error.OpenFailed;
    if (!pal.openOptions(title, 80, 30, &g_px_win_state, .{ .cell_d3d7 = false })) return error.OpenFailed;
    if (!pxpal.pxFixClient(&g_px_win_state, w, h)) {
        pal.close(&g_px_win_state);
        return error.OpenFailed;
    }
    if (@ptrToInt(g_px_win_state.dd7) == 0 or @ptrToInt(g_px_win_state.primary) == 0) {
        pal.close(&g_px_win_state);
        return error.OpenFailed;
    }
    const surface = pxpal.pxCreateRgb32(g_px_win_state.dd7, w, h);
    if (@ptrToInt(surface) == 0) {
        pal.close(&g_px_win_state);
        return error.OpenFailed;
    }
    bind(&g_px_state, &g_px_win_state, surface, true, .rgb32, w, h);
    g_px_gfx.opaque = &g_px_state;
    return &g_px_gfx;
}

// Borrow the already-open cell window/pump. The cell window is never closed
// here; gfxPxClose releases only the px surface for an attached Gfx.
pub fn gfxPxAttach(cell: *gfx.Gfx) ?*Gfx {
    if (!pxpal.pxDepthOk()) return null;
    const pst = gfx.gfxNativeState(cell);
    if (!pal.isWindowOpen(pst)) return null;
    if (@ptrToInt(pst.dd7) == 0 or @ptrToInt(pst.primary) == 0) return null;
    const surface = pxpal.pxCreate565(pst.dd7, MAX_PX_W, MAX_PX_H);
    if (@ptrToInt(surface) == 0) return null;
    bind(&g_px_state, pst, surface, false, .rgb565, MAX_PX_W, MAX_PX_H);
    g_px_gfx.opaque = &g_px_state;
    return &g_px_gfx;
}

pub fn gfxPxLock(g: *Gfx) PxError!Surface {
    const s = g.opaque;
    if (!s.opened) return error.OpenFailed;
    if (s.locked) return core.pxCoreSurface(s);
    if (s.mem_only) {
        s.locked = true;
        return core.pxCoreSurface(s);
    }
    if (core.pxCoreSurfaceLost(s)) {
        if (!gfxPxRestore(g)) return error.LockFailed;
    }
    var pixels: *void = pal.nullHandle();
    var pitch: i32 = 0;
    if (!pxpal.pxLock(s.px_surface, &pixels, &pitch)) {
        if (!pal.surfaceIsLost(s.px_surface)) return error.LockFailed;
        core.pxCoreMarkSurfaceLost(s);
        if (!gfxPxRestore(g)) return error.LockFailed;
        if (!pxpal.pxLock(s.px_surface, &pixels, &pitch)) return error.LockFailed;
    }
    s.pixels = @ptrCast([*]u8, pixels);
    s.pitch = pitch;
    s.locked = true;
    return core.pxCoreSurface(s);
}

pub fn gfxPxUnlock(g: *Gfx) void {
    const s = g.opaque;
    if (!s.opened or !s.locked) return;
    if (!s.mem_only) {
        if (!pxpal.pxUnlock(s.px_surface)) {
            // A failed Unlock leaves the DD surface wedged. Mark it lost and
            // drop our lock flag so the next present/lock can Restore instead
            // of staying permanently locked.
            core.pxCoreMarkSurfaceLost(s);
            s.locked = false;
            return;
        }
    }
    s.locked = false;
}

pub fn gfxPxRgb32Lock(g: *Gfx) ?[]u32 {
    const s = g.opaque;
    if (!s.opened or s.format != .rgb32) return null;
    if (s.mem_only) return core.gfxPxRgb32Lock(g);
    if (!s.locked) {
        _ = gfxPxLock(g) catch return null;
    }
    const p: [*]u32 = @ptrCast([*]u32, s.pixels);
    const n: usize = @intCast(usize, s.w) * @intCast(usize, s.h);
    return p[0..n];
}

pub fn gfxPxRgb32Unlock(g: *Gfx) void {
    const s = g.opaque;
    if (!s.opened or s.format != .rgb32) return;
    if (s.mem_only) {
        core.gfxPxRgb32Unlock(g);
        return;
    }
    gfxPxUnlock(g);
}

pub fn gfxPxPresenterInfo(g: *Gfx) PresenterInfo {
    return core.gfxPxPresenterInfo(g);
}

pub fn gfxPxPresenterStats(g: *Gfx, out: *PresenterStats) void {
    core.gfxPxPresenterStats(g, out);
}

pub fn gfxPxDamage(g: *Gfx, x: i32, y: i32, w: i32, h: i32) void {
    core.gfxPxDamage(g, x, y, w, h);
}

pub fn gfxPxWindowHandle(g: *Gfx) *void {
    return core.gfxPxWindowHandle(g);
}

pub fn gfxPxFill(g: *Gfx, x: i32, y: i32, w: i32, h: i32, rgb565: u16) void {
    const s = g.opaque;
    if (!s.opened) return;
    if (s.mem_only) {
        core.gfxPxFill(g, x, y, w, h, rgb565);
        return;
    }
    if (!s.locked) {
        warnUnlocked(s);
        return;
    }
    var sf = core.pxCoreSurface(s);
    core.pxCoreFill(&sf, x, y, w, h, rgb565);
}

pub fn gfxPxBlit(g: *Gfx, dx: i32, dy: i32, sprite: *const Sprite) void {
    const s = g.opaque;
    if (!s.opened) return;
    if (s.mem_only) {
        core.gfxPxBlit(g, dx, dy, sprite);
        return;
    }
    if (!s.locked) {
        warnUnlocked(s);
        return;
    }
    var sf = core.pxCoreSurface(s);
    core.pxCoreBlit(&sf, dx, dy, sprite);
}

pub fn gfxPxBlitPart(g: *Gfx, dx: i32, dy: i32, sprite: *const Sprite,
    sx: i32, sy: i32, sw: i32, sh: i32) void {
    const s = g.opaque;
    if (!s.opened) return;
    if (s.mem_only) {
        core.gfxPxBlitPart(g, dx, dy, sprite, sx, sy, sw, sh);
        return;
    }
    if (!s.locked) {
        warnUnlocked(s);
        return;
    }
    var sf = core.pxCoreSurface(s);
    core.pxCoreBlitPart(&sf, dx, dy, sprite, sx, sy, sw, sh);
}

pub fn gfxPxGlyphRun(g: *Gfx, x: i32, y: i32, text: []const u8,
    font: *const GlyphFont, fg: u16, bg: u16) void {
    const s = g.opaque;
    if (!s.opened) return;
    if (s.mem_only) {
        var sf = core.pxCoreSurface(s);
        core.pxCoreGlyphRun(&sf, x, y, text, font, fg, bg);
        return;
    }
    if (!s.locked) {
        warnUnlocked(s);
        return;
    }
    var sf = core.pxCoreSurface(s);
    core.pxCoreGlyphRun(&sf, x, y, text, font, fg, bg);
}

pub fn gfxPxGlyphRunT(g: *Gfx, x: i32, y: i32, text: []const u8,
    font: *const GlyphFont, fg: u16) void {
    const s = g.opaque;
    if (!s.opened) return;
    if (s.mem_only) {
        var sf = core.pxCoreSurface(s);
        core.pxCoreGlyphRunT(&sf, x, y, text, font, fg);
        return;
    }
    if (!s.locked) {
        warnUnlocked(s);
        return;
    }
    var sf = core.pxCoreSurface(s);
    core.pxCoreGlyphRunT(&sf, x, y, text, font, fg);
}

fn notePresent(s: *core.GfxState, rects: u32, forced: bool) void {
    s.stats.presents += 1;
    s.stats.pixel_rects += rects;
    if (forced) s.stats.forced_presents += 1;
}

fn releaseStage(s: *core.GfxState) void {
    if (@ptrToInt(s.stage_surface) != 0) {
        pxpal.pxRelease(s.stage_surface);
        s.stage_surface = pal.nullHandle();
    }
    s.stage_w = 0;
    s.stage_h = 0;
}

fn createPxSurface(s: *core.GfxState) *void {
    if (s.format == .rgb32) return pxpal.pxCreateRgb32(s.dd7, s.w, s.h);
    return pxpal.pxCreate565(s.dd7, s.w, s.h);
}

fn gdiPresent(s: *core.GfxState, x: i32, y: i32, w: i32, h: i32) bool {
    if (s.format == .rgb32) {
        return pxpal.pxGdiPresentRgb32(s.win, s.px_surface, x, y, w, h);
    }
    return pxpal.pxGdiPresent565(s.win, s.px_surface, x, y, w, h);
}

// One present rect. D3D7 first when active; otherwise DD-first with a lost
// primary restored/retried once, and any remaining DD failure permanently
// falls back to GDI with one transition log. D3D7 failure falls back
// transparently to the legacy path with a full-surface present.
fn presentOne(g: *Gfx, x: i32, y: i32, w: i32, h: i32) void {
    const s = g.opaque;
    if (s.locked) {
        warnPresent(s, "locked");
        return;
    }
    var restored = false;
    if (core.pxCoreSurfaceLost(s)) {
        restored = true;
        if (!gfxPxRestore(g)) {
            warnPresent(s, "restore");
            return;
        }
    }
    var rx = x;
    var ry = y;
    var rw = w;
    var rh = h;
    if (g_px_d3d7_active) {
        var d3_ok = false;
        if (d3d7ReadyUpload(s)) {
            d3_ok = d3d7_pal.d3d7PixelPresent(g_px_d3d7, x, y, w, h,
                x, y, w, h, 0);
        }
        if (d3_ok) {
            const forced = core.pxCoreNeedsFullRepaint(s);
            s.damage_count = 0;
            notePresent(s, 1, forced);
            return;
        }
        d3d7RuntimeFallback(s);
        rx = 0;
        ry = 0;
        rw = @intCast(i32, s.w);
        rh = @intCast(i32, s.h);
    }
    const forced = core.pxCoreNeedsFullRepaint(s);
    if (s.gdi_fallback) {
        // GDI ignores the primary, and the px offscreen is system memory (it
        // does not become lost), so this path needs no DDERR retry.
        if (!gdiPresent(s, rx, ry, rw, rh)) {
            warnPresent(s, "gdi");
            return;
        }
        s.damage_count = 0;
        notePresent(s, 1, forced);
        return;
    }
    var hr = pxpal.pxPresentRect(s.primary, s.win, s.px_surface, rx, ry, rw, rh);
    if (hr == pal.DDERR_SURFACELOST and !restored) {
        core.pxCoreMarkSurfaceLost(s);
        if (!gfxPxRestore(g)) {
            warnPresent(s, "restore");
            return;
        }
        hr = pxpal.pxPresentRect(s.primary, s.win, s.px_surface, rx, ry, rw, rh);
    }
    if (hr == 0) {
        s.damage_count = 0;
        notePresent(s, 1, forced);
        return;
    }
    s.gdi_fallback = true;
    s.fallback = true;
    if (!g_fallback_logged) {
        g_fallback_logged = true;
        io.write("gfxPx: backend=gdi\n");
    }
    if (!gdiPresent(s, rx, ry, rw, rh)) {
        warnPresent(s, "dd+gdi");
        return;
    }
    s.damage_count = 0;
    notePresent(s, 1, forced);
}

const SCALE_E_FAIL: u32 = 0x80004005;

// DD7 software nearest scaling: expand source into a cached same-format
// staging offscreen with the pure core scaler, then 1:1 Blt to the primary.
fn ensureStage(s: *core.GfxState, dw: u32, dh: u32) bool {
    if (@ptrToInt(s.stage_surface) != 0) {
        if (s.stage_w != dw or s.stage_h != dh) {
            releaseStage(s);
        } else if (pal.surfaceIsLost(s.stage_surface)) {
            if (!pal.surfaceRestore(s.stage_surface) and pal.surfaceIsLost(s.stage_surface)) {
                releaseStage(s);
            }
        }
    }
    if (@ptrToInt(s.stage_surface) == 0) {
        const st = pxpal.pxCreateRgb32(s.dd7, dw, dh);
        if (@ptrToInt(st) == 0) return false;
        s.stage_surface = st;
        s.stage_w = dw;
        s.stage_h = dh;
    }
    return true;
}

fn presentScaledDdraw(s: *core.GfxState, dw: u32, dh: u32, scale: u8) u32 {
    if (!ensureStage(s, dw, dh)) return SCALE_E_FAIL;
    var pixels: *void = pal.nullHandle();
    var pitch: i32 = 0;
    if (!pxpal.pxLock(s.px_surface, &pixels, &pitch)) {
        if (pal.surfaceIsLost(s.px_surface)) return pal.DDERR_SURFACELOST;
        return SCALE_E_FAIL;
    }
    var dstp: *void = pal.nullHandle();
    var dpitch: i32 = 0;
    if (!pxpal.pxLock(s.stage_surface, &dstp, &dpitch)) {
        _ = pxpal.pxUnlock(s.px_surface);
        return SCALE_E_FAIL;
    }
    var src_sf = core.Surface32{
        .pixels = @ptrCast([*]u32, pixels),
        .pitch = pitch,
        .w = s.w,
        .h = s.h,
    };
    var dst_sf = core.Surface32{
        .pixels = @ptrCast([*]u32, dstp),
        .pitch = dpitch,
        .w = dw,
        .h = dh,
    };
    const scaled_ok = core.pxCoreScaleNearest32(&src_sf, &dst_sf, scale, dw, dh);
    if (!pxpal.pxUnlock(s.px_surface)) {
        _ = pxpal.pxUnlock(s.stage_surface);
        return SCALE_E_FAIL;
    }
    if (!pxpal.pxUnlock(s.stage_surface)) return SCALE_E_FAIL;
    if (!scaled_ok) return SCALE_E_FAIL;
    return pxpal.pxPresentRect(s.primary, s.win, s.stage_surface,
        0, 0, @intCast(i32, dw), @intCast(i32, dh));
}

// Additive RGB32 nearest-scaled present. Memory mode records the present in
// the shared stats; windowed D3D7 renders a nearest-filtered quad, else DD7
// software scaling then the banded GDI nearest fallback. Filter 0=nearest;
// other filters (unapproved bilinear) are rejected.
pub fn gfxPxPresentScaled(g: *Gfx, scale: u8, filter: u8) bool {
    const s = g.opaque;
    if (!s.opened or s.format != .rgb32) return false;
    if (!core.pxCoreScaleValid(scale, filter)) return false;
    if (s.locked) {
        warnPresent(s, "locked");
        return false;
    }
    if (s.mem_only) return core.gfxPxPresentScaled(g, scale, filter);
    var restored = false;
    if (core.pxCoreSurfaceLost(s)) {
        restored = true;
        if (!gfxPxRestore(g)) {
            warnPresent(s, "restore");
            return false;
        }
    }
    const scaled = core.pxCoreScaledSize(s.w, s.h, scale);
    if (scaled.w == 0 or scaled.h == 0) return false;
    if (g_px_d3d7_active) {
        var d3_ok = false;
        if (d3d7ReadyUpload(s)) {
            d3_ok = d3d7_pal.d3d7PixelPresent(g_px_d3d7, 0, 0,
                @intCast(i32, scaled.w), @intCast(i32, scaled.h),
                0, 0, @intCast(i32, s.w), @intCast(i32, s.h), filter);
        }
        if (d3_ok) {
            const forced = core.pxCoreNeedsFullRepaint(s);
            s.damage_count = 0;
            notePresent(s, 1, forced);
            return true;
        }
        d3d7RuntimeFallback(s);
    }
    const forced = core.pxCoreNeedsFullRepaint(s);
    if (!s.gdi_fallback) {
        var hr = presentScaledDdraw(s, scaled.w, scaled.h, scale);
        if (hr == pal.DDERR_SURFACELOST and !restored) {
            core.pxCoreMarkSurfaceLost(s);
            if (!gfxPxRestore(g)) {
                warnPresent(s, "restore");
                return false;
            }
            hr = presentScaledDdraw(s, scaled.w, scaled.h, scale);
        }
        if (hr == 0) {
            s.damage_count = 0;
            notePresent(s, 1, forced);
            return true;
        }
        s.gdi_fallback = true;
        s.fallback = true;
        if (!g_fallback_logged) {
            g_fallback_logged = true;
            io.write("gfxPx: backend=gdi\n");
        }
    }
    var ok = false;
    if (scale == 1) {
        ok = pxpal.pxGdiPresentRgb32(s.win, s.px_surface, 0, 0,
            @intCast(i32, s.w), @intCast(i32, s.h));
    } else {
        ok = pxpal.pxGdiPresentRgb32Scaled(s.win, s.px_surface, @intCast(u32, scale));
    }
    if (!ok) {
        warnPresent(s, "gdi-scaled");
        return false;
    }
    s.damage_count = 0;
    notePresent(s, 1, forced);
    return true;
}

// Present requires an unlocked surface. DD path = one 1:1 Blt with the primary
// clipper; any failure at >=16bpp switches to the px-only GDI fallback.
pub fn gfxPxPresent(g: *Gfx, x: i32, y: i32, w: i32, h: i32) void {
    const s = g.opaque;
    if (!s.opened or s.mem_only) return;
    presentOne(g, x, y, w, h);
}

// Coalesce the caller's dirty rects (touching-only; the log band may merge)
// into a static [33]PxRect and present each merged group once. A pending full
// repaint is presented as the whole surface and the flag is left for the caller.
pub fn gfxPxPresentRects(g: *Gfx, rects: []const PxRect) void {
    const s = g.opaque;
    if (!s.opened or s.mem_only) return;
    if (core.pxCoreNeedsFullRepaint(s)) {
        presentOne(g, 0, 0, @intCast(i32, s.w), @intCast(i32, s.h));
        return;
    }
    const n = core.pxCoreCoalesceRects(rects, g_present_rects[0..],
        @intCast(i32, s.w), @intCast(i32, s.h));
    if (n <= 0) return;
    if (g_px_d3d7_active) {
        if (!d3d7ReadyUpload(s)) {
            d3d7RuntimeFallback(s);
            presentOne(g, 0, 0, @intCast(i32, s.w), @intCast(i32, s.h));
            return;
        }
        if (core.pxCoreNeedsFullRepaint(s)) {
            presentOne(g, 0, 0, @intCast(i32, s.w), @intCast(i32, s.h));
            return;
        }
        var d3_ok = true;
        var di: i32 = 0;
        while (di < n) : (di += 1) {
            const r = g_present_rects[@intCast(usize, di)];
            if (!d3d7_pal.d3d7PixelPresent(g_px_d3d7, r.x, r.y, r.w, r.h,
                r.x, r.y, r.w, r.h, 0)) {
                d3_ok = false;
                break;
            }
            const forced = core.pxCoreNeedsFullRepaint(s);
            notePresent(s, 1, forced);
        }
        if (d3_ok) {
            s.damage_count = 0;
            return;
        }
        d3d7RuntimeFallback(s);
        presentOne(g, 0, 0, @intCast(i32, s.w), @intCast(i32, s.h));
        return;
    }
    var i: i32 = 0;
    while (i < n) : (i += 1) {
        const r = g_present_rects[@intCast(usize, i)];
        presentOne(g, r.x, r.y, r.w, r.h);
    }
}

// Restore once, touching only surfaces that actually need it. Win9x Restore()
// can return DDERR_NOTLOST for an already-valid surface, and MinGW's ddraw.h
// does not define that code, so after a failed Restore we trust IsLost rather
// than guessing the numeric value. Re-create the offscreen only if it is still
// lost; a non-lost primary is never required, and a primary failure is non-fatal
// while the GDI fallback is active. Success clears the lost flag and arms a
// full repaint; the caller re-locks through gfxPxLock for the next frame.
pub fn gfxPxRestore(g: *Gfx) bool {
    const s = g.opaque;
    if (!s.opened) return false;
    if (s.mem_only) return true;
    const px_null = @ptrToInt(s.px_surface) == 0;
    const px_lost = px_null or core.pxCoreSurfaceLost(s) or pal.surfaceIsLost(s.px_surface);
    const primary_lost = pal.surfaceIsLost(s.primary);
    var shared_lost = false;
    if (g_px_d3d7_active and g_px_d3d7_shared and
        !sharedD3d7Current(s)) {
        // Shared cell D3D7 was closed/recreated at a different size; drop the
        // borrowed pixel presenter and let the legacy CPU/GDI path repaint.
        dropD3d7(s);
        s.fallback = true;
        shared_lost = true;
    }
    const d3d7_lost = g_px_d3d7_active and d3d7_pal.d3d7Lost(g_px_d3d7);
    if (!px_lost and !primary_lost and !d3d7_lost and !shared_lost) return true;
    core.pxCoreMarkSurfaceLost(s);
    if (s.locked) {
        if (!px_null and !pxpal.pxUnlock(s.px_surface)) return false;
        s.locked = false;
    }
    if (d3d7_lost) {
        if (!d3d7_pal.d3d7Restore(g_px_d3d7)) {
            dropD3d7(s);
            s.fallback = true;
        } else {
            core.pxCoreMarkRestored(s);
        }
    }
    if (px_lost) {
        releaseStage(s);
        if (px_null) {
            const recreated = createPxSurface(s);
            if (@ptrToInt(recreated) == 0) return false;
            s.px_surface = recreated;
        } else if (!pal.surfaceRestore(s.px_surface) and pal.surfaceIsLost(s.px_surface)) {
            pxpal.pxRelease(s.px_surface);
            s.px_surface = pal.nullHandle();
            const recreated = createPxSurface(s);
            if (@ptrToInt(recreated) == 0) return false;
            s.px_surface = recreated;
        }
    }
    var primary_ok = true;
    if (primary_lost) {
        if (pal.surfaceIsLost(s.primary)) {
            primary_ok = pal.surfaceRestore(s.primary);
            if (!primary_ok and pal.surfaceIsLost(s.primary) and !s.gdi_fallback) {
                return false;
            }
        }
    }
    if (primary_ok) {
        if (s.format == .rgb32) {
            s.gdi_fallback = @ptrToInt(s.primary) == 0 or !pxpal.pxPrimaryIsRgb32(s.primary);
        } else {
            s.gdi_fallback = @ptrToInt(s.primary) == 0 or !pxpal.pxPrimaryIs565(s.primary);
        }
    }
    syncPresenterFallback(s);
    core.pxCoreMarkRestored(s);
    return true;
}

pub fn gfxPxNeedsFullRepaint(g: *Gfx) bool {
    return core.pxCoreNeedsFullRepaint(g.opaque);
}

pub fn gfxPxClearFullRepaint(g: *Gfx) void {
    core.pxCoreClearFullRepaint(g.opaque);
}

// Test seam: mark the live px surface lost without a driver event so the tier
// and probe can drive restore -> re-lock -> full-repaint deterministically. A
// real loss invalidates the lock, so unlock here if the caller was locked.
pub fn gfxPxTestRestore(g: *Gfx) bool {
    const s = g.opaque;
    if (!s.opened or s.mem_only) return false;
    if (s.locked) {
        if (!pxpal.pxUnlock(s.px_surface)) return false;
        s.locked = false;
    }
    core.pxCoreMarkSurfaceLost(s);
    return true;
}

pub fn gfxPxClose(g: *Gfx) void {
    const s = g.opaque;
    if (!s.opened) return;
    if (!s.mem_only) {
        if (s.locked) {
            _ = pxpal.pxUnlock(s.px_surface);
            s.locked = false;
        }
        releaseStage(s);
        dropD3d7(s);
        pxpal.pxRelease(s.px_surface);
        s.px_surface = pal.nullHandle();
        if (s.owned) pal.close(&g_px_win_state);
    } else {
        freeMemoryCanvas();
    }
    s.opened = false;
    s.mem_only = true;
    s.format = .rgb565;
    s.pixels = @ptrCast([*]u8, pal.nullHandle());
    s.pitch = 0;
    s.win = pal.nullHandle();
    s.dd7 = pal.nullHandle();
    s.primary = pal.nullHandle();
    s.pst = pal.nullHandle();
    s.surface_lost = false;
    s.needs_full_repaint = false;
    s.damage_count = 0;
    s.fallback = false;
    s.gdi_fallback = false;
    s.d3d7_active = false;
    s.stage_surface = pal.nullHandle();
    s.stage_w = 0;
    s.stage_h = 0;
}

pub fn gfxPxPollEvent(g: *Gfx, ev: *gfx.Event) bool {
    const s = g.opaque;
    if (!s.opened or s.mem_only) return false;
    if (@ptrToInt(s.pst) == 0) return false;
    const pst: *pal.State = @ptrCast(*pal.State, s.pst);
    var raw: pal.RawEvent = undefined;
    if (!pal.pollEvent(pst, &raw)) return false;
    ev.* = gfx.gfxEventFromRaw(raw);
    return true;
}

pub fn gfxPxWaitEvent(g: *Gfx, timeout_ms: u32) bool {
    const s = g.opaque;
    if (!s.opened or s.mem_only) return false;
    if (@ptrToInt(s.pst) == 0) return false;
    const pst: *pal.State = @ptrCast(*pal.State, s.pst);
    var raw: pal.RawEvent = undefined;
    if (!pal.waitEvent(pst, timeout_ms, &raw)) return false;
    const ev = gfx.gfxEventFromRaw(raw);
    _ = ev;
    return true;
}
