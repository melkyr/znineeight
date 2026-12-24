// frame_gfx.zig — UNDERSANDED M16/P46 dirty-first frame scheduler.
//
// Owns the retained page/art frame state and the presentation strategy used by
// loop_gfx: Option A resident-background pages with transparent shadowed text,
// dirty page-row bands, progressive full-page chunks, and fight dirty rects
// after the first full frame. Also parks an input event seen between chunks so
// the loop can cancel/restart a job without losing the key.

const gfx = @import("std_gfx.zig");
const px = @import("std_gfx_px.zig");
const time = @import("std_time.zig");
const def = @import("def.zig");
const nav = @import("nav.zig");
const render = @import("render_term.zig");
const art = @import("render_art.zig");
const assets = @import("assets.zig");
const creatures = @import("creatures_t1.zig");
const journal = @import("journal.zig");
const expedition = @import("expedition.zig");
const perf = @import("perf.zig");
const geometry = @import("geometry.zig");
const metrics = @import("../common/present_metrics.zig");
const cell_layer = @import("cell_layer.zig");
const layer = @import("hybrid_layer.zig");
const under_diag = @import("under_diag.zig");

var g_bench_on: bool = false;
var g_bench_presents: u32 = 0;
var g_bench_present_us: u64 = 0;
var g_bench_freq: u64 = 0;
// Last presentation path that actually presented: cell (including no attached
// pixel handle) or the attached pixel path. Reporting follows this path.
var g_last_present_cell: bool = true;

pub fn benchBegin() void {
    g_bench_on = true;
    g_bench_presents = 0;
    g_bench_present_us = 0;
    g_bench_freq = time.highResFreq();
}

pub fn benchEnd(presents: *u32, present_us: *u64) void {
    presents.* = g_bench_presents;
    present_us.* = g_bench_present_us;
    g_bench_on = false;
}

fn benchPresent(p: *px.Gfx, x: i32, y: i32, w: i32, h: i32) void {
    g_last_present_cell = false;
    if (!g_bench_on) {
        px.gfxPxPresent(p, x, y, w, h);
        return;
    }
    const t0 = time.highRes();
    px.gfxPxPresent(p, x, y, w, h);
    const t1 = time.highRes();
    g_bench_present_us += metrics.ticksToUs(t1 - t0, g_bench_freq);
    g_bench_presents += 1;
}

fn benchPresentRects(p: *px.Gfx, rects: []const px.PxRect) void {
    g_last_present_cell = false;
    if (!g_bench_on) {
        px.gfxPxPresentRects(p, rects);
        return;
    }
    const t0 = time.highRes();
    px.gfxPxPresentRects(p, rects);
    const t1 = time.highRes();
    g_bench_present_us += metrics.ticksToUs(t1 - t0, g_bench_freq);
    g_bench_presents += 1;
}

// Actual path that presented last (cell vs attached pixel).
pub fn lastPresentIsCell() bool {
    return g_last_present_cell;
}

// Shared presenter reporting for the production bench path: follow the path
// that actually presented last (attached pixel path or cell presenter).
pub fn presenterName(g: *gfx.Gfx, p: ?*px.Gfx) []const u8 {
    if (p) |pp| {
        if (!g_last_present_cell) {
            const info = px.gfxPxPresenterInfo(pp);
            return info.name;
        }
    }
    const info = gfx.gfxPresenterInfo(g);
    return info.name;
}

pub fn presenterFallback(g: *gfx.Gfx, p: ?*px.Gfx) bool {
    if (p) |pp| {
        if (!g_last_present_cell) return pp.opaque.fallback;
    }
    return gfx.gfxPresenterFallback(g);
}

pub fn presenterStats(g: *gfx.Gfx, p: ?*px.Gfx,
    out: *px.PresenterStats) void {
    if (p) |pp| {
        if (!g_last_present_cell) {
            px.gfxPxPresenterStats(pp, out);
            return;
        }
    }
    gfx.gfxPresenterStats(g, out);
}

// Letterbox placement of the fixed 80x30 logical grid in the live client. The
// client is normally exactly the logical grid (identity); a larger client keeps
// the fixed grid centred in whole cells with painted margins.
fn placementOf(g: *gfx.Gfx) geometry.Placement {
    var cw: u32 = 0;
    var ch: u32 = 0;
    gfx.gfxCharSize(g, &cw, &ch);
    var bw: u32 = 0;
    var bh: u32 = 0;
    gfx.gfxBufferSize(g, &bw, &bh);
    return geometry.letterbox(bw, bh, cw, ch);
}

// The fixed 640x480 px art/page surfaces assume the documented 8x16 cell and
// the exact logical client. Anything else stays on the letterboxed cell path.
fn pxFrameOk(g: *gfx.Gfx) bool {
    const p = placementOf(g);
    return geometry.isIdentity(&p) and p.cw == 8 and p.ch == 16;
}

// One pending event parked by a frame job that polled input between chunks; the
// next loop nextWindowInput call consumes it before blocking.
var g_pending: gfx.Event = undefined;
var g_has_pending: bool = false;

// Page diff/progressive state (M16/P46).
var g_page_prev: render.Screen = undefined;
var g_page_have: bool = false;
var g_page_screen: i32 = -999;
var g_page_help: i32 = -1;

// Fight retained-frame state: first frame full, later frames dirty-only.
var g_art_inited: bool = false;
var g_art_screen: i32 = -999;
var g_art_prev_notice: bool = false;

// Hybrid layer state shared by cell and attached-pixel paths.
var g_layer: layer.State = undefined;
var g_layer_ready: bool = false;

fn layerState() *layer.State {
    if (!g_layer_ready) {
        g_layer = layer.init();
        g_layer_ready = true;
    }
    return &g_layer;
}

fn layerBegin(g: *gfx.Gfx, want: u8, restored: bool, fallback: bool) bool {
    const p = placementOf(g);
    const m = layer.Metrics{
        .cols = p.canvas_cols,
        .rows = p.canvas_rows,
        .cw = p.cw,
        .ch = p.ch,
        .off_col = p.off_col,
        .off_row = p.off_row,
        .theme = @intCast(u8, @enumToInt(gfx.gfxGetTheme(g))),
    };
    const full = layer.begin(layerState(), want, m, restored, fallback);
    if (full) {
        g_page_have = false;
        g_art_inited = false;
        g_art_prev_notice = false;
        art.resetFrame();
    }
    return full;
}

pub fn resetFrameState() void {
    g_page_have = false;
    g_art_inited = false;
    g_art_prev_notice = false;
    art.resetFrame();
    layer.forceFull(layerState());
}

pub fn hasPendingInput() bool {
    return g_has_pending;
}

pub fn takePending(ev: *gfx.Event) bool {
    if (!g_has_pending) return false;
    ev.* = g_pending;
    g_has_pending = false;
    return true;
}

// Non-blocking poll used between progressive frame chunks. Key-up, mouse,
// resize, paint and every other non-game event is drained and ignored so the
// remaining chunks still paint. Only a close/focus/key-down is parked, so the
// loop returns it and the next frame restarts the job (M16/P46).
fn pollPendingEvent(g: *gfx.Gfx) bool {
    if (g_has_pending) return true;
    while (gfx.gfxPollEvent(g, &g_pending)) {
        const kind = @intCast(i32, @enumToInt(g_pending.kind));
        if (art.shouldCancelPageJob(kind, g_pending.kind == .key_down)) {
            g_has_pending = true;
            return true;
        }
    }
    return false;
}

// Draw one 80x30 cell Screen into the shared retained cell surface (bg 0,
// fg 15). Full invalidation clears the whole client through the cell layer's
// full-surface clear; incremental cell frames diff/present through the shared
// presenter with per-layer forced invalidation owned by hybrid_layer.
pub fn blitScreen(g: *gfx.Gfx, sc: *render.Screen) void {
    g_last_present_cell = true;
    const p = placementOf(g);
    cell_layer.paint(g, sc, p.off_col, p.off_row, true);
}

pub fn drawSkeletonLine(g: *gfx.Gfx, line: []const u8) void {
    g_last_present_cell = true;
    cell_layer.paintLine(g, line);
}

fn paintCell(g: *gfx.Gfx, sc: *render.Screen, full: bool) void {
    g_last_present_cell = true;
    const p = placementOf(g);
    if (!g_bench_on) {
        cell_layer.paint(g, sc, p.off_col, p.off_row, full);
        return;
    }
    const t0 = time.highRes();
    cell_layer.paint(g, sc, p.off_col, p.off_row, full);
    const t1 = time.highRes();
    g_bench_present_us += metrics.ticksToUs(t1 - t0, g_bench_freq);
    g_bench_presents += 1;
}

pub fn setStatusRow(sc: *render.Screen, text: []const u8) void {
    const y: usize = render.ROWS - 1;
    var x: usize = 0;
    while (x < render.COLS) : (x += 1) {
        sc.cells[y * render.COLS + x] = ' ';
    }
    x = 0;
    while (x < render.COLS and x < text.len) : (x += 1) {
        sc.cells[y * render.COLS + x] = text[x];
    }
}

fn sampleFrame(pp: *perf.Perf, perf_on: bool, t0: u64, freq: u64) void {
    if (!perf_on) return;
    const t1 = time.highRes();
    perf.addTicks(pp, t1 - t0, freq);
    perf.addFrame(pp);
}

fn splitMark(pp: *perf.Perf, perf_on: bool, t0: u64, freq: u64,
    kind: i32) void {
    if (!perf_on) return;
    perf.addSliceTicks(pp, kind, time.highRes() - t0, freq);
}

fn presentFullTimed(pp: *perf.Perf, p: *px.Gfx, perf_on: bool,
    freq: u64) void {
    px.gfxPxDamage(p, 0, 0, 640, 480);
    var t0: u64 = 0;
    if (perf_on) t0 = time.highRes();
    benchPresent(p, 0, 0, 640, 480);
    splitMark(pp, perf_on, t0, freq, perf.SLICE_FULL_PRESENT);
}

fn presentRectTimed(pp: *perf.Perf, p: *px.Gfx, x: i32, y: i32, w: i32,
    h: i32, perf_on: bool, freq: u64) void {
    px.gfxPxDamage(p, x, y, w, h);
    var t0: u64 = 0;
    if (perf_on) t0 = time.highRes();
    benchPresent(p, x, y, w, h);
    splitMark(pp, perf_on, t0, freq, perf.SLICE_DIRTY_PRESENT);
}

fn artMode(g: *def.GameState, p: ?*px.Gfx) bool {
    if (p == null) return false;
    if (expedition.isInFight(g) and g.screen == def.SCREEN_FIGHT) return true;
    if (g.screen == def.NAV_SUBDUE_INTRO) return true;
    if (g.screen == def.SCREEN_SUBDUE or g.screen == def.SCREEN_SUBDUE_POST) return true;
    if (g.screen == def.NAV_SCORE or g.screen == def.NAV_CREDITS) return true;
    return false;
}

// Decoded art pointers for the current screen. A failed/missing asset load
// leaves them null, so render_art uses its deterministic placeholder.
fn artView(g: *def.GameState) art.ArtAssets {
    var view = art.emptyAssets();
    const a = assets.current() orelse return view;
    view.bg = assets.ensureBackgroundZone(g.exp.zone);
    if (g.fight.def_index >= 0 and g.fight.def_index < creatures.defCount()) {
        const d = creatures.defAt(g.fight.def_index);
        if ((d.flags & def.F_BOSS) != 0) {
            view.sprite = assets.bossSpriteForPhase(
                a, g.fight.boss_variant, g.fight.boss_phase);
        } else {
            view.sprite = assets.spriteForDef(a, d.id);
        }
    }

    view.boat = assets.boatSprite(a);
    view.paints = assets.boatPaints(a);
    view.overlays = assets.overlays(a);
    return view;
}

// Fight: first frame full, then renderScreen(full=false) + dirtyRects and
// present only changed rects. The boss sprite is part of W_SPRITE, whose
// signature includes boss phase/variant, so it repaints only when it changes.
fn drawArtFrame(pp: *perf.Perf, g: *def.GameState, p: *px.Gfx,
    st: *const nav.NavState, notice: []const u8, perf_on: bool) bool {
    const freq = time.highResFreq();
    var sf = px.gfxPxLock(p) catch return false;

    var help_text: []const u8 = "";
    if (st.help_page != nav.HELP_PAGE_NONE) {
        help_text = journal.helpPage(g.screen) orelse "(manual text unavailable)";
    }

    var full = true;
    if (g_art_inited and g_art_screen == g.screen
        and !px.gfxPxNeedsFullRepaint(p)) {
        full = false;
    }

    art.shakeUpdate(g, time.highRes(), time.highResFreq());
    var tp: u64 = 0;
    if (perf_on) tp = time.highRes();
    art.renderScreen(&sf, g, help_text, full, artView(g));

    // A notice owns a log row; repaint the log band so a removed notice cannot
    // leave stale pixels when the log widgets did not themselves change.
    if (notice.len > 0 or g_art_prev_notice) {
        art.redrawLogBand(&sf, g);
        art.drawNotice(&sf, g, notice);
    }
    splitMark(pp, perf_on, tp, freq, perf.SLICE_ART_PAINT);

    var rects: [art.MAX_PRESENT]art.Rect = undefined;
    const n = art.dirtyRects(rects[0..]);
    px.gfxPxUnlock(p);

    var did_full = false;
    if (full) {
        presentFullTimed(pp, p, perf_on, freq);
        did_full = true;
    } else if (n == 1 and rects[0].w >= 640 and rects[0].h >= 480) {
        presentFullTimed(pp, p, perf_on, freq);
        did_full = true;
    } else {
        // One present union: the log/status band carries the action result and
        // the changed widgets (bars/log/buttons/sprite) follow; the stdlib
        // coalesces touching rects (log band may merge; order does not affect
        // pixels).
        var pbuf: [art.MAX_PRESENT + 1]px.PxRect = undefined;
        const lr = art.logBandRect();
        pbuf[0] = px.PxRect{ .x = lr.x, .y = lr.y, .w = lr.w, .h = lr.h };
        var pn: usize = 1;
        var i: i32 = 0;
        while (i < n) : (i += 1) {
            const r = rects[@intCast(usize, i)];
            pbuf[pn] = px.PxRect{ .x = r.x, .y = r.y, .w = r.w, .h = r.h };
            pn += 1;
        }
        var di: usize = 0;
        while (di < pn) : (di += 1) {
            const rr = pbuf[di];
            px.gfxPxDamage(p, rr.x, rr.y, rr.w, rr.h);
        }
        var t0: u64 = 0;
        if (perf_on) t0 = time.highRes();
        benchPresentRects(p, pbuf[0..pn]);
        splitMark(pp, perf_on, t0, freq, perf.SLICE_DIRTY_PRESENT);
    }
    if (did_full) px.gfxPxClearFullRepaint(p);

    g_art_inited = true;
    g_art_screen = g.screen;
    g_art_prev_notice = notice.len > 0;
    return true;
}

// Resident zone background for top-level dock/map/node pages (settle renders as
// a node page); journal/help/submenus pass null for a full dark panel.
fn pageBackground(g: *def.GameState, st: *const nav.NavState) ?*const px.Sprite {
    if (st.help_page != nav.HELP_PAGE_NONE) return null;
    if (!art.isTopLevelPage(g.screen)) return null;
    return assets.ensureBackgroundZone(g.exp.zone);
}

// One lock/fill/blit/present for a whole cell-screen page (boot screens).
fn drawPageRaw(p: *px.Gfx, sc: *render.Screen,
    bg: ?*const px.Sprite) bool {
    const sf = px.gfxPxLock(p) catch return false;
    art.renderPage(&sf, sc, bg);
    px.gfxPxUnlock(p);
    px.gfxPxDamage(p, 0, 0, 640, 480);
    benchPresent(p, 0, 0, 640, 480);
    px.gfxPxClearFullRepaint(p);
    return true;
}

const PageBand = struct { start: i32, count: i32 };

// Same-screen incremental frame: present row 29 (status/footer) immediately,
// then repaint and present only the dirty rows.
fn drawPageIncremental(pp: *perf.Perf, p: *px.Gfx, sc: *render.Screen,
    bg: ?*const px.Sprite, perf_on: bool) bool {
    const freq = time.highResFreq();
    const last_row = @intCast(i32, render.ROWS) - 1;

    var sf = px.gfxPxLock(p) catch return false;
    var tp: u64 = 0;
    if (perf_on) tp = time.highRes();
    art.renderPageBand(&sf, sc, bg, last_row, 1);
    splitMark(pp, perf_on, tp, freq, perf.SLICE_PAGE_TEXT);
    px.gfxPxUnlock(p);
    presentRectTimed(pp, p, 0, last_row * art.GLYPH_H, 640, art.GLYPH_H,
        perf_on, freq);

    var rows: [render.ROWS]i32 = undefined;
    const n = art.pageDiffRows(&g_page_prev, sc, rows[0..]);
    var bands: [render.ROWS]PageBand = undefined;
    var bn: i32 = 0;
    var i: i32 = 0;
    while (i < n) {
        const start = rows[@intCast(usize, i)];
        var end = start;
        while (i + 1 < n and rows[@intCast(usize, i + 1)] == end + 1
            and end + 1 < last_row) {
            end += 1;
            i += 1;
        }
        if (start < last_row) {
            var bend = end;
            if (bend >= last_row) bend = last_row - 1;
            bands[@intCast(usize, bn)] = PageBand{
                .start = start, .count = bend - start + 1,
            };
            bn += 1;
        }
        i += 1;
    }
    if (bn == 0) return true;

    sf = px.gfxPxLock(p) catch return false;
    tp = 0;
    if (perf_on) tp = time.highRes();
    var k: i32 = 0;
    while (k < bn) : (k += 1) {
        const b = bands[@intCast(usize, k)];
        art.renderPageBand(&sf, sc, bg, b.start, b.count);
    }
    splitMark(pp, perf_on, tp, freq, perf.SLICE_PAGE_TEXT);
    px.gfxPxUnlock(p);

    k = 0;
    while (k < bn) : (k += 1) {
        const b = bands[@intCast(usize, k)];
        presentRectTimed(pp, p, 0, b.start * art.GLYPH_H, 640,
            b.count * art.GLYPH_H, perf_on, freq);
    }
    return true;
}

// Full-page transition: background/title/footer first (row 29 presented before
// the full chrome), then body rows in bounded chunks while polling input. A new
// key parks the event, cancels the job and forces the next frame to start over.
fn drawPageProgressive(pp: *perf.Perf, win: *gfx.Gfx, p: *px.Gfx,
    sc: *render.Screen, bg: ?*const px.Sprite, perf_on: bool) bool {
    const freq = time.highResFreq();
    const last_row = @intCast(i32, render.ROWS) - 1;

    var sf = px.gfxPxLock(p) catch return false;
    var tp: u64 = 0;
    if (perf_on) tp = time.highRes();
    art.renderPageChrome(&sf, sc, bg);
    splitMark(pp, perf_on, tp, freq, perf.SLICE_PAGE_TEXT);
    px.gfxPxUnlock(p);

    presentRectTimed(pp, p, 0, last_row * art.GLYPH_H, 640, art.GLYPH_H,
        perf_on, freq);
    presentFullTimed(pp, p, perf_on, freq);
    px.gfxPxClearFullRepaint(p);

    var job: art.PageJob = undefined;
    art.pageJobBegin(&job, last_row - 1, art.PAGE_CHUNK_ROWS);
    while (true) {
        var start: i32 = 0;
        var count: i32 = 0;
        if (!art.pageJobNext(&job, &start, &count)) break;
        sf = px.gfxPxLock(p) catch return false;
        tp = 0;
        if (perf_on) tp = time.highRes();
        art.renderPageBand(&sf, sc, bg, start + 1, count);
        splitMark(pp, perf_on, tp, freq, perf.SLICE_PAGE_TEXT);
        px.gfxPxUnlock(p);
        presentRectTimed(pp, p, 0, (start + 1) * art.GLYPH_H, 640,
            count * art.GLYPH_H, perf_on, freq);
        if (pollPendingEvent(win)) return true;
    }
    return true;
}

fn drawPageManaged(pp: *perf.Perf, win: *gfx.Gfx, g: *def.GameState,
    p: *px.Gfx, st: *const nav.NavState, sc: *render.Screen,
    perf_on: bool) bool {
    const bg = pageBackground(g, st);
    const full = !g_page_have or g.screen != g_page_screen
        or st.help_page != g_page_help or px.gfxPxNeedsFullRepaint(p);
    if (full) {
        if (!drawPageProgressive(pp, win, p, sc, bg, perf_on)) return false;
    } else {
        if (!drawPageIncremental(pp, p, sc, bg, perf_on)) return false;
    }
    if (hasPendingInput()) {
        g_page_have = false;
    } else {
        g_page_prev = sc.*;
        g_page_have = true;
        g_page_screen = g.screen;
        g_page_help = st.help_page;
    }
    return true;
}

// Boot/menu screens have no zone background; route them through the same dark
// px page path when px is live, else keep the cell fallback.
pub fn bootDraw(pp: *perf.Perf, win: *gfx.Gfx, p_in: ?*px.Gfx,
    sc: *render.Screen, perf_on: bool) ?*px.Gfx {
    const freq = time.highResFreq();
    var t0: u64 = 0;
    if (perf_on) t0 = time.highRes();
    var p_opt = p_in;
    const px_ok = pxFrameOk(win);
    if (p_opt) |p| {
        if (!px.gfxPxRestore(p)) p_opt = null;
    }
    if (p_opt) |p| {
        if (px_ok) {
            const restored = px.gfxPxNeedsFullRepaint(p);
            _ = layerBegin(win, layer.LAYER_PIXEL, restored, false);
            if (drawPageRaw(p, sc, null)) {
                sampleFrame(pp, perf_on, t0, freq);
                return p_opt;
            }
            if (!px.gfxPxRestore(p)) p_opt = null;
        }
    }
    const fallback = p_in != null and p_opt == null;
    const full = layerBegin(win, layer.LAYER_CELL, false, fallback);
    paintCell(win, sc, full);
    sampleFrame(pp, perf_on, t0, freq);
    return p_opt;
}

// Presentation step for one rendered frame. Returns the (possibly disabled) px
// handle: a failed lock+restore falls back to cell mode for the rest of the
// session.
pub fn sceneDraw(pp: *perf.Perf, win: *gfx.Gfx, g: *def.GameState,
    p_in: ?*px.Gfx, st: *const nav.NavState, notice: []const u8,
    perf_on: bool) ?*px.Gfx {
    under_diag.marker("scene_entry");
    var p_opt = p_in;
    const freq = time.highResFreq();
    var t0: u64 = 0;
    if (perf_on) t0 = time.highRes();
    const px_ok = pxFrameOk(win);
    if (p_opt) |p| {
        if (!px.gfxPxRestore(p)) p_opt = null;
    }
    under_diag.marker("scene_after_px_restore");

    if (p_opt) |p| {
        if (px_ok and artMode(g, p_opt)) {
            g_page_have = false;
            _ = layerBegin(win, layer.LAYER_PIXEL,
                px.gfxPxNeedsFullRepaint(p), false);
            under_diag.marker("scene_art_after_layer_begin");
            under_diag.marker("scene_art_before_draw_art_frame");
            if (drawArtFrame(pp, g, p, st, notice, perf_on)) {
                under_diag.marker("scene_art_after_draw_art_frame");
                sampleFrame(pp, perf_on, t0, freq);
                return p_opt;
            }
            under_diag.marker("scene_art_draw_art_frame_fail");
            if (!px.gfxPxRestore(p)) p_opt = null;
        }
    }
    g_art_inited = false;

    var sc: render.Screen = undefined;
    nav.drawScreen(g, st, &sc);
    under_diag.marker("scene_after_nav_draw_screen");
    if (notice.len > 0) setStatusRow(&sc, notice);

    if (p_opt) |p| {
        if (px_ok) {
            _ = layerBegin(win, layer.LAYER_PIXEL,
                px.gfxPxNeedsFullRepaint(p), false);
            under_diag.marker("scene_page_after_layer_begin");
            under_diag.marker("scene_page_before_draw_page");
            if (drawPageManaged(pp, win, g, p, st, &sc, perf_on)) {
                under_diag.marker("scene_page_after_draw_page");
                sampleFrame(pp, perf_on, t0, freq);
                return p_opt;
            }
            under_diag.marker("scene_page_draw_page_fail");
            if (!px.gfxPxRestore(p)) p_opt = null;
        }
        g_page_have = false;
    }

    const fallback = p_in != null and p_opt == null;
    const full = layerBegin(win, layer.LAYER_CELL, false, fallback);
    under_diag.marker("scene_after_layer_begin");
    under_diag.marker("scene_before_paint_cell");
    paintCell(win, &sc, full);
    under_diag.marker("scene_after_paint_cell");
    sampleFrame(pp, perf_on, t0, freq);
    return p_opt;
}
