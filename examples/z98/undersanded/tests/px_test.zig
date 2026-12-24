// px_test.zig — UNDERSANDED M9 native art-dump / terminal-parity driver.
//
// Prints the deterministic art-fight 640x480 565 framebuffer checksum, the four
// §28 button rects and the full tool-status line, then asserts:
//   * the checksum matches ART_GOLDEN (default committed art_fight.golden)
//   * the art dump is exactly 640*480*2 bytes
//   * the four button rects and hit-testing are pinned
//   * the tool-status line occupies at most 80 columns with a fixed width
//   * the perf log shape is the pinned `perf frames=...` line
//   * a simulated surface-lost restore forces a full repaint and re-rendering
//     the full frame reproduces the same 565 checksum
//
// Build/run (repo root):
//   "$ZIG" -fsafe -W -osl --output-dir "$OUT" \
//       examples/z98/undersanded/tests/px_test.zig
//   sh "$OUT/build_target.sh" linux "$OUT/px_test"
//   "$OUT/px_test"
//
// Env: ART_GOLDEN  golden checksum path override (used by the tier for its
//                  non-vacuity mutation; M10 Task 4 re-pinned the committed
//                  fixture exactly once when sprites/backgrounds were wired).

const io = @import("std_io");
const os = @import("std_os");
const arena_mod = @import("std_arena");
const file_mod = @import("std_file");
const def = @import("../def.zig");
const nav = @import("../nav.zig");
const game = @import("../game.zig");
const fight = @import("../fight.zig");
const render = @import("../render_term.zig");
const art = @import("../render_art.zig");
const assets = @import("../assets.zig");
const creatures = @import("../creatures_t1.zig");
const perf = @import("../perf.zig");
const core = @import("std_gfx_px_core.zig");

const GOLDEN_PATH = "examples/z98/undersanded/tests/fixtures/art_fight.golden";
const ASSETS_DIR = "examples/z98/undersanded/assets";
const W: usize = 640;
const H: usize = 480;

var fails: usize = 0;
var arena_buf: [128 * 1024]u8 = undefined;
var arena: arena_mod.Arena = undefined;
var empty_px: [1]u8 = [1]u8{0};
var core_canvas: [640 * 480 * 2]u8 = undefined;
var rgb32_canvas: [4 * 4 * 4]u8 = undefined;

fn report(name: []const u8, ok: bool) void {
    if (ok) {
        io.write("ok - ");
    } else {
        io.write("FAIL - ");
        fails += 1;
    }
    io.write(name);
    io.write("\n");
}

fn writeHex8(v: u32) void {
    io.write("0x");
    var i: u32 = 8;
    while (i > 0) {
        i -= 1;
        const nib: u32 = (v >> @intCast(u32, i * 4)) & @intCast(u32, 15);
        var c: u8 = 0;
        if (nib < 10) {
            c = @intCast(u8, nib) + '0';
        } else {
            c = @intCast(u8, nib - 10) + 'a';
        }
        io.writeByte(c);
    }
}

fn fnv(data: []const u8) u32 {
    var h: u32 = 2166136261;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        h = (h ^ @intCast(u32, data[i])) *% 16777619;
    }
    return h;
}

fn parseHex(text: []const u8) u32 {
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        const c = text[i];
        if (c == '0' and i + 1 < text.len and (text[i + 1] == 'x' or text[i + 1] == 'X')) {
            i += 2;
            break;
        }
        if ((c >= '0' and c <= '9') or (c >= 'a' and c <= 'f') or (c >= 'A' and c <= 'F')) break;
    }
    var v: u32 = 0;
    while (i < text.len) : (i += 1) {
        const c = text[i];
        var d: u32 = 0;
        if (c >= '0' and c <= '9') {
            d = @intCast(u32, c - '0');
        } else if (c >= 'a' and c <= 'f') {
            d = @intCast(u32, c - 'a') + 10;
        } else if (c >= 'A' and c <= 'F') {
            d = @intCast(u32, c - 'A') + 10;
        } else {
            break;
        }
        v = v * 16 + d;
    }
    return v;
}

fn setJournalBit(g: *def.GameState, d: i32) void {
    if (d < 0 or d >= 64) return;
    const word: usize = @intCast(usize, d / 32);
    const bit: u32 = @intCast(u32, d % 32);
    var mask: *[2]u32 = &g.world.journal_mask;
    mask[word] = mask[word] | (@intCast(u32, 1) << bit);
}

fn baseFight(g: *def.GameState) void {
    game.newGame(g);
    game.startFight(g, 0);
    g.exp.active = 1;
    g.exp.zone = 0;
    g.exp.fight_index = 0;
    g.exp.seed = 98;
    g.world.phase = 1;
    g.world.money = 123;
    g.fight.hp = 42;
    g.fight.max_hp = 70;
    g.fight.res = 8;
    g.fight.max_res = 10;
    g.fight.hull = 80;
    g.fight.max_hull = 100;
    g.fight.margin_pct = 10;
    g.fight.tool = 4;
    g.fight.tool_charge = 1;
    g.fight.tool_broken = 0;
    g.fight.tool_active = 1;
    g.fight.round = 1;
    g.screen = def.SCREEN_FIGHT;
}

fn goldenFight(g: *def.GameState) void {
    baseFight(g);
    setJournalBit(g, g.fight.def_index);
    g.log_n = 3;
    g.log[0] = def.LogEntry{
        .class = def.LOG_NORMAL, .msg_id = def.MSG_STRIKE, .a = 17, .b = 0,
    };
    g.log[1] = def.LogEntry{
        .class = def.LOG_NORMAL, .msg_id = def.MSG_CREATURE_ATTACK,
        .a = 9, .b = 91,
    };
    g.log[2] = def.LogEntry{
        .class = def.LOG_NORMAL, .msg_id = def.MSG_INK, .a = 0, .b = 0,
    };
}

fn assetView(g: *const def.GameState) art.ArtAssets {
    var view = art.emptyAssets();
    const a = assets.current() orelse return view;
    view.bg = assets.ensureBackgroundZone(g.exp.zone);
    if (g.fight.def_index >= 0 and g.fight.def_index < creatures.defCount()) {
        const d = creatures.defAt(g.fight.def_index);
        view.sprite = assets.spriteForDef(a, d.id);
    }
    return view;
}

fn goldenDump() []const u8 {
    var g: def.GameState = undefined;
    goldenFight(&g);
    art.resetFrame();
    const handle = core.gfxPxOpenMemory(W, H, core_canvas[0..]) catch return empty_px[0..0];
    var sf = core.pxCoreSurface(handle.opaque);
    art.renderScreen(&sf, &g, "", true, assetView(&g));
    return core.gfxPxDump(handle);
}

fn goldenMatches(got: u32) bool {
    const path = os.env("ART_GOLDEN") orelse GOLDEN_PATH;
    arena = arena_mod.init(arena_buf[0..]);
    const raw = file_mod.readAll(&arena, path) catch return false;
    return got == parseHex(raw);
}

fn tButtons() bool {
    if (art.BUTTON_Y != 372 or art.BUTTON_H != 56) return false;
    if (art.BUTTON_W != 160) return false;
    var b: i32 = 0;
    while (b < 4) : (b += 1) {
        const r = art.BUTTON_RECTS[@intCast(usize, b)];
        if (r.x != b * art.BUTTON_W or r.y != art.BUTTON_Y) return false;
        if (r.w != art.BUTTON_W or r.h != art.BUTTON_H) return false;
        if (art.hitButton(r.x + 2, r.y + 2) != b) return false;
    }
    if (art.hitButton(639, 371) != -1) return false;
    return art.hitButton(0, 480) == -1;
}

fn printButtons() void {
    var b: i32 = 0;
    while (b < 4) : (b += 1) {
        const r = art.BUTTON_RECTS[@intCast(usize, b)];
        io.write("button");
        io.printInt(b);
        io.write("=");
        io.printInt(r.x);
        io.write(",");
        io.printInt(r.y);
        io.write(",");
        io.printInt(r.w);
        io.write(",");
        io.printInt(r.h);
        io.write("\n");
    }
}

fn toolStatusWidth() usize {
    var g: def.GameState = undefined;
    baseFight(&g);
    var sc: render.Screen = undefined;
    render.clear(&sc);
    render.renderToolStatus(&sc, &g, 0);
    var last: usize = 0;
    var i: usize = 0;
    while (i < render.COLS) : (i += 1) {
        if (sc.cells[i] != ' ') last = i + 1;
    }
    return last;
}

fn printToolStatus() void {
    var g: def.GameState = undefined;
    baseFight(&g);
    var sc: render.Screen = undefined;
    render.clear(&sc);
    render.renderToolStatus(&sc, &g, 0);
    const last = toolStatusWidth();
    io.write("tool_status=");
    var i: usize = 0;
    while (i < last) : (i += 1) {
        io.writeByte(sc.cells[i]);
    }
    io.write("\n");
}

fn tToolStatus() bool {
    const last = toolStatusWidth();
    if (last != 69) return false;
    return last * 8 <= 640;
}

fn tPerfShape() bool {
    var p: perf.Perf = undefined;
    perf.reset(&p);
    perf.addMs(&p, 4);
    perf.addMs(&p, 1);
    perf.addMs(&p, 3);
    perf.addMs(&p, 2);
    var buf: [128]u8 = undefined;
    const line = perf.format(&p, buf[0..]);
    var want: []const u8 = "perf frames=4 p50=2ms p95=4ms p99=4ms";
    if (line.len != want.len) return false;
    var i: usize = 0;
    while (i < line.len) : (i += 1) {
        if (line[i] != want[i]) return false;
    }
    return true;
}

fn printPerfShape() void {
    var p: perf.Perf = undefined;
    perf.reset(&p);
    perf.addMs(&p, 4);
    perf.addMs(&p, 1);
    perf.addMs(&p, 3);
    perf.addMs(&p, 2);
    var buf: [128]u8 = undefined;
    const line = perf.format(&p, buf[0..]);
    io.write("perf_shape=");
    io.write(line);
    io.write("\n");
}

fn tSurfaceLostRepaint() bool {
    var g: def.GameState = undefined;
    goldenFight(&g);
    const handle = core.gfxPxOpenMemory(W, H, core_canvas[0..]) catch return false;
    art.resetFrame();
    var sf = core.pxCoreSurface(handle.opaque);
    art.renderScreen(&sf, &g, "", true, assetView(&g));
    const c1 = fnv(core.gfxPxDump(handle));
    if (!goldenMatches(c1)) return false;

    // The loss must set the restored/full-repaint transition, and the buffer
    // is poisoned so a skipped re-render cannot pass vacuously.
    core.pxCoreMarkSurfaceLost(handle.opaque);
    if (!core.pxCoreSurfaceLost(handle.opaque)) return false;
    sf = core.pxCoreSurface(handle.opaque);
    core.pxCoreFill(&sf, 0, 0, def.SCREEN_W, def.SCREEN_H, 0xDEAD);
    if (fnv(core.gfxPxDump(handle)) == c1) return false;

    core.pxCoreMarkRestored(handle.opaque);
    if (core.pxCoreSurfaceLost(handle.opaque)) return false;
    if (!core.pxCoreNeedsFullRepaint(handle.opaque)) return false;

    art.resetFrame();
    sf = core.pxCoreSurface(handle.opaque);
    art.renderScreen(&sf, &g, "", true, assetView(&g));
    const c2 = fnv(core.gfxPxDump(handle));
    core.pxCoreClearFullRepaint(handle.opaque);
    if (core.pxCoreNeedsFullRepaint(handle.opaque)) return false;
    return goldenMatches(c2);
}

fn srcEq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn srcContains(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > hay.len) return false;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        if (srcEq(hay[i .. i + needle.len], needle)) return true;
    }
    return false;
}

fn readSrc(path: []const u8) ?[]const u8 {
    arena = arena_mod.init(arena_buf[0..]);
    const data = file_mod.readAll(&arena, path) catch return null;
    return data;
}

fn tPresenterDamageRestore() bool {
    const handle = core.gfxPxOpenRgb32Memory(4, 4, rgb32_canvas[0..]) catch return false;
    const info = core.gfxPxPresenterInfo(handle);
    if (@enumToInt(info.kind) != 0 or !srcEq(info.name, "memory")) return false;
    var st: core.PresenterStats = undefined;
    core.gfxPxPresenterStats(handle, &st);
    if (st.presents != 0 or st.pixel_rects != 0 or st.forced_presents != 0) return false;
    if (handle.opaque.damage_count != 0) return false;

    core.gfxPxDamage(handle, 0, 0, 2, 2);
    core.gfxPxDamage(handle, 2, 0, 2, 2);
    if (handle.opaque.damage_count != 1) return false;
    if (handle.opaque.damage[0].x != 0 or handle.opaque.damage[0].y != 0
        or handle.opaque.damage[0].w != 4 or handle.opaque.damage[0].h != 2) return false;
    if (!core.gfxPxPresentScaled(handle, 1, 0)) return false;
    core.gfxPxPresenterStats(handle, &st);
    if (handle.opaque.damage_count != 0) return false;
    if (st.presents != 1 or st.pixel_rects != 1 or st.forced_presents != 0) return false;

    core.pxCoreMarkSurfaceLost(handle.opaque);
    if (!core.pxCoreSurfaceLost(handle.opaque)) return false;
    core.pxCoreMarkRestored(handle.opaque);
    if (core.pxCoreSurfaceLost(handle.opaque)) return false;
    if (!core.pxCoreNeedsFullRepaint(handle.opaque)) return false;
    core.gfxPxDamage(handle, 0, 0, 4, 4);
    if (!core.gfxPxPresentScaled(handle, 1, 0)) return false;
    core.pxCoreClearFullRepaint(handle.opaque);
    core.gfxPxPresenterStats(handle, &st);
    if (handle.opaque.damage_count != 0) return false;
    if (st.presents != 2 or st.pixel_rects != 2 or st.forced_presents != 1) return false;
    return !core.pxCoreNeedsFullRepaint(handle.opaque);
}

fn tHybridSourceWiring() bool {
    const frame_src = readSrc("examples/z98/undersanded/frame_gfx.zig") orelse return false;
    if (!srcContains(frame_src, "px.gfxPxDamage(")) return false;
    if (!srcContains(frame_src, "px.gfxPxRestore(")) return false;
    if (!srcContains(frame_src, "px.gfxPxPresenterInfo(")) return false;
    if (!srcContains(frame_src, "px.gfxPxPresenterStats(")) return false;
    if (!srcContains(frame_src, "layer.begin(")) return false;
    if (!srcContains(frame_src, "layer.LAYER_CELL, false, fallback")) return false;
    if (!srcContains(frame_src, "layer.LAYER_PIXEL")) return false;
    if (!srcContains(frame_src, "cell_layer.paint(")) return false;
    if (srcContains(frame_src, "gfx.gfxDrawText(")) return false;
    if (srcContains(frame_src, "gfx.gfxFillRect(")) return false;
    if (srcContains(frame_src, "gfx.gfxBeginFrame(")) return false;
    if (srcContains(frame_src, "gfx.gfxEndFrame(")) return false;

    const cell_src = readSrc("examples/z98/undersanded/cell_layer.zig") orelse return false;
    if (!srcContains(cell_src, "gfx.gfxPresentCells(")) return false;
    if (srcContains(cell_src, "gfx.gfxDrawText(")) return false;
    if (srcContains(cell_src, "gfx.gfxFillRect(")) return false;
    if (srcContains(cell_src, "gfx.gfxScroll(")) return false;

    const app_src = readSrc("examples/z98/undersanded/app.zig") orelse return false;
    if (!srcContains(app_src, "frame.drawSkeletonLine(")) return false;
    if (!srcContains(app_src, "gfx_px.gfxPxAttach(")) return false;
    if (srcContains(app_src, "gfx.gfxDrawText(")) return false;

    if (srcContains(app_src, "gfx.gfxBeginFrame(")) return false;
    if (srcContains(app_src, "gfx.gfxEndFrame(")) return false;

    const px_src = readSrc("sf/src/std_gfx_px.zig") orelse return false;
    if (!srcContains(px_src, "d3d7PixelCreate(")) return false;
    if (!srcContains(px_src, "d3d7PixelUpdate(")) return false;
    if (!srcContains(px_src, "d3d7PixelPresent(")) return false;
    if (!srcContains(px_src, "d3d7PixelDestroy(")) return false;
    if (!srcContains(px_src, "Z98_GFX_PRESENTER")) return false;
    if (!srcContains(px_src, "gfxPxRestore")) return false;
    const d3_src = readSrc("sf/src/std_gfx_d3d7_pal.zig") orelse return false;
    if (!srcContains(d3_src, "target_rgb32")) return false;
    if (!srcContains(d3_src, "d3d7ReadTarget32(")) return false;
    if (!srcContains(d3_src, "SetTexture(s.device, 0, nullVoid())")) return false;
    return true;
}

fn tD3d7PixelOwnershipSource() bool {
    const pal_src = readSrc("sf/src/std_gfx_pal.zig") orelse return false;
    if (!srcContains(pal_src, "pub const OpenOptions = struct")) return false;
    if (!srcContains(pal_src, "cell_d3d7: bool,")) return false;
    if (!srcContains(pal_src, "pub fn openOptions(")) return false;
    if (!srcContains(pal_src, "opts.cell_d3d7 and")) return false;
    if (!srcContains(pal_src, "return openOptions(title, cols, rows, st, .{ .cell_d3d7 = true });")) return false;
    const px_src = readSrc("sf/src/std_gfx_px.zig") orelse return false;
    if (!srcContains(px_src, "pal.openOptions(title, 80, 30, &g_px_win_state, .{ .cell_d3d7 = false })")) return false;
    if (srcContains(px_src, "pal.open(title, 80, 30")) return false;
    if (!srcContains(px_src, "d3d7ClientDims(s, &target_w, &target_h)")) return false;
    if (!srcContains(px_src, "d3d7CurrentFor(s.win, target_w, target_h)")) return false;
    if (!srcContains(px_src, "sharedD3d7Current(s)")) return false;
    if (!srcContains(px_src, "if (d3d7_pal.d3d7Opened())")) return false;

    const d3_src = readSrc("sf/src/std_gfx_d3d7_pal.zig") orelse return false;
    if (!srcContains(d3_src, "pub fn d3d7Opened() bool")) return false;
    if (!srcContains(d3_src, "if (@isWindows()) return g_opened;")) return false;
    return true;
}

fn tD3d7FrameDcOwnershipSource() bool {
    const gfx_src = readSrc("sf/src/std_gfx.zig") orelse return false;
    if (!srcContains(gfx_src, "fn releaseD3d7FrameDc(s: *GfxState) void {\n    if (pal.presenterInfo(&s.st).kind == .d3d7) pal.abortFrame(&s.st);\n}")) return false;
    if (!srcContains(gfx_src, "pub fn gfxPresentCells(g: *Gfx, surface: *std_cell.Surface) bool {\n    const s = g.opaque;\n    if (surface.cols == 0 or surface.rows == 0) {\n        releaseD3d7FrameDc(s);\n        return false;\n    }")) return false;
    if (!srcContains(gfx_src, "    const need: usize = @intCast(usize, surface.cols) * @intCast(usize, surface.rows);\n    if (surface.front.len < need or surface.back.len < need) {\n        releaseD3d7FrameDc(s);\n        return false;\n    }")) return false;
    if (!srcContains(gfx_src, "        pal.abortFrame(&s.st);\n        if (presentCellsD3d7(s, surface)) {")) return false;
    if (!srcContains(gfx_src, "pub fn gfxScrollCells(g: *Gfx, surface: *std_cell.Surface,\n    x: i32, y: i32, w: i32, h: i32, dy: i32) bool {\n    const s = g.opaque;\n    if (surface.cols == 0 or surface.rows == 0) return false;\n    if (w <= 0 or h <= 0) return false;")) return false;
    if (!srcContains(gfx_src, "    if (x1 <= x0 or y1 <= y0) return false;")) return false;
    if (!srcContains(gfx_src, "    } else {\n        releaseD3d7FrameDc(s);\n        ok = pal.scrollBackend(&s.st, @intCast(u32, x0), @intCast(u32, y0),\n            @intCast(u32, cw), @intCast(u32, ch), dy);\n    }")) return false;
    if (!srcContains(gfx_src, "if (ctx.started) pal.abortFrame(&s.st);")) return false;
    if (!srcContains(gfx_src, "if (!pal.endFrame(&s.st)) return false;")) return false;
    return true;
}

fn tPresenterPathReportingSource() bool {
    const frame_src = readSrc("examples/z98/undersanded/frame_gfx.zig") orelse return false;
    if (!srcContains(frame_src, "var g_last_present_cell: bool = true;")) return false;
    if (!srcContains(frame_src, "fn benchPresent(p: *px.Gfx, x: i32, y: i32, w: i32, h: i32) void {\n    g_last_present_cell = false;\n    if (!g_bench_on) {\n        px.gfxPxPresent(p, x, y, w, h);\n        return;\n    }")) return false;
    if (!srcContains(frame_src, "fn benchPresentRects(p: *px.Gfx, rects: []const px.PxRect) void {\n    g_last_present_cell = false;\n    if (!g_bench_on) {\n        px.gfxPxPresentRects(p, rects);\n        return;\n    }")) return false;
    if (!srcContains(frame_src, "pub fn blitScreen(g: *gfx.Gfx, sc: *render.Screen) void {\n    g_last_present_cell = true;\n    const p = placementOf(g);\n    cell_layer.paint(g, sc, p.off_col, p.off_row, true);\n}")) return false;
    if (!srcContains(frame_src, "pub fn drawSkeletonLine(g: *gfx.Gfx, line: []const u8) void {\n    g_last_present_cell = true;\n    cell_layer.paintLine(g, line);\n}")) return false;
    if (!srcContains(frame_src, "fn paintCell(g: *gfx.Gfx, sc: *render.Screen, full: bool) void {\n    g_last_present_cell = true;\n    const p = placementOf(g);")) return false;
    if (!srcContains(frame_src, "pub fn presenterName(g: *gfx.Gfx, p: ?*px.Gfx) []const u8 {\n    if (p) |pp| {\n        if (!g_last_present_cell) {\n            const info = px.gfxPxPresenterInfo(pp);\n            return info.name;\n        }\n    }\n    const info = gfx.gfxPresenterInfo(g);\n    return info.name;\n}")) return false;
    if (!srcContains(frame_src, "pub fn presenterFallback(g: *gfx.Gfx, p: ?*px.Gfx) bool {\n    if (p) |pp| {\n        if (!g_last_present_cell) return pp.opaque.fallback;\n    }\n    return gfx.gfxPresenterFallback(g);\n}")) return false;
    if (!srcContains(frame_src, "pub fn presenterStats(g: *gfx.Gfx, p: ?*px.Gfx,\n    out: *px.PresenterStats) void {\n    if (p) |pp| {\n        if (!g_last_present_cell) {\n            px.gfxPxPresenterStats(pp, out);\n            return;\n        }\n    }\n    gfx.gfxPresenterStats(g, out);\n}")) return false;
    return true;
}

fn tPresenterPathVerifySource() bool {
    const frame_src = readSrc("examples/z98/undersanded/frame_gfx.zig") orelse return false;
    if (!srcContains(frame_src, "pub fn lastPresentIsCell() bool {\n    return g_last_present_cell;\n}")) return false;
    const app_src = readSrc("examples/z98/undersanded/app.zig") orelse return false;
    if (!srcContains(app_src, "            const pixel_presented = p_opt != null and !frame.lastPresentIsCell();")) return false;
    if (!srcContains(app_src, "            if (pixel_presented) {\n                if (p_opt) |pxp| {\n                    if (pxp.opaque.damage_count != 0) {")) return false;
    if (!srcContains(app_src, "                    if (gfx_px.gfxPxNeedsFullRepaint(pxp)) {")) return false;
    if (srcContains(app_src, "            if (p_opt) |pxp| {\n                if (pxp.opaque.damage_count != 0) {")) return false;
    if (!srcContains(app_src, "                var h: u32 = 0;\n                var want: u32 = 0;\n                if (pixel_presented) {\n                    if (p_opt) |pxp| h = bsupport.benchSurfaceHash(pxp);\n                    want = bsupport.UNDER_BENCH_HASH_TYPING;\n                } else {\n                    h = metrics.hashBytes(gfx.gfxDumpGrid(g));\n                    want = bsupport.UNDER_BENCH_HASH_CELL_TYPING;\n                }")) return false;
    if (!srcContains(app_src, "                var h: u32 = 0;\n                var want: u32 = 0;\n                if (pixel_presented) {\n                    if (p_opt) |pxp| h = bsupport.benchSurfaceHash(pxp);\n                    want = bsupport.UNDER_BENCH_HASH_FULL;\n                } else {\n                    h = metrics.hashBytes(gfx.gfxDumpGrid(g));\n                    want = bsupport.UNDER_BENCH_HASH_CELL_FULL;\n                }")) return false;
    return true;
}

fn cellDumpHash(sc: *const render.Screen) u32 {
    var buf: [render.COLS * render.ROWS + render.ROWS]u8 = undefined;
    var p: usize = 0;
    var y: usize = 0;
    while (y < render.ROWS) : (y += 1) {
        const start = p;
        var x: usize = 0;
        while (x < render.COLS) : (x += 1) {
            buf[p] = sc.cells[y * render.COLS + x];
            p += 1;
        }
        while (p > start and buf[p - 1] == 32) p -= 1;
        buf[p] = 10;
        p += 1;
    }
    return fnv(buf[0..p]);
}

fn modelCellTypingHash() u32 {
    var g: def.GameState = undefined;
    var st = nav.initState();
    game.newGame(&g);
    g.screen = def.NAV_DOCK;
    var sc: render.Screen = undefined;
    nav.drawScreen(&g, &st, &sc);
    const y: usize = render.ROWS - 1;
    var x: usize = 0;
    while (x < render.COLS) : (x += 1) sc.cells[y * render.COLS + x] = ' ';
    sc.cells[y * render.COLS + 0] = 'f';
    sc.cells[y * render.COLS + 1] = '=';
    sc.cells[y * render.COLS + 2] = '3';
    sc.cells[y * render.COLS + 3] = '0';
    return cellDumpHash(&sc);
}

fn modelCellFullHash() u32 {
    var g: def.GameState = undefined;
    var st = nav.initState();
    game.newGame(&g);
    game.startFight(&g, 0);
    var sc: render.Screen = undefined;
    nav.drawScreen(&g, &st, &sc);
    return cellDumpHash(&sc);
}

fn tCellPathHashModel() bool {
    const typing = modelCellTypingHash();
    const full = modelCellFullHash();
    const bench_src = readSrc("examples/z98/undersanded/bench_support.zig") orelse return false;
    if (!srcContains(bench_src, "pub const UNDER_BENCH_HASH_TYPING: u32 = 2458497378;")) return false;
    if (!srcContains(bench_src, "pub const UNDER_BENCH_HASH_FULL: u32 = 2002445704;")) return false;
    if (!srcContains(bench_src, "pub const UNDER_BENCH_HASH_CELL_TYPING: u32 = 3727539936;")) return false;
    if (!srcContains(bench_src, "pub const UNDER_BENCH_HASH_CELL_FULL: u32 = 2197608437;")) return false;
    if (typing != 3727539936) return false;
    if (full != 2197608437) return false;
    if (typing == 2458497378 or typing == 2002445704) return false;
    if (full == 2458497378 or full == 2002445704) return false;
    return typing != full;
}

pub fn main() void {
    _ = assets.load(ASSETS_DIR);
    const dump = goldenDump();
    const got = fnv(dump);
    io.write("art_fight_checksum=");
    writeHex8(got);
    io.write("\n");
    printButtons();
    printToolStatus();
    printPerfShape();

    report("art_fight_640x480_565_dump", dump.len == W * H * 2);
    report("art_fight_checksum_matches_golden", dump.len == W * H * 2 and goldenMatches(got));
    report("button_rects_four", tButtons());
    report("tool_status_line_69_cols", tToolStatus());
    report("perf_log_shape_pinned", tPerfShape());
    report("surface_lost_full_repaint_after_restore", tSurfaceLostRepaint());
    report("presenter_damage_restore_transitions", tPresenterDamageRestore());
    report("hybrid_source_wiring", tHybridSourceWiring());
    report("d3d7_pixel_ownership_source", tD3d7PixelOwnershipSource());
    report("d3d7_frame_dc_ownership_source", tD3d7FrameDcOwnershipSource());
    report("undersanded_presenter_reporting_source", tPresenterPathReportingSource());
    report("undersanded_verify_path_hash_source", tPresenterPathVerifySource());
    report("undersanded_cell_path_hash_model", tCellPathHashModel());

    if (fails != 0) {
        io.write("px_test FAIL\n");
        os.exit(1);
        return;
    }
    io.write("px_test PASS\n");
}
