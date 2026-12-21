// art_test.zig — native gate for the M9 Task 4 art fight frame.
//
// Covers the pure glyph helper, §27 bar geometry (including max_res == 0),
// dotted borders + inline numerics, hidden / journal / Sonar Speed, the full
// tool status width, dirty coalescing/area, tween equal samples, shared
// msgLine parity, art modal/help determinism, and the pinned 640x480 art-fight
// framebuffer checksum.
//
// Build/run (repo root):
//   "$ZIG" -fsafe -W -osl --output-dir "$OUT" \
//       examples/z98/undersanded/tests/art_test.zig
//   sh "$OUT/build_target.sh" linux "$OUT/art_test"
//   "$OUT/art_test"

const io = @import("std_io");
const os = @import("std_os");
const arena_mod = @import("std_arena");
const file_mod = @import("std_file");
const def = @import("../def.zig");
const game = @import("../game.zig");
const fight = @import("../fight.zig");
const creatures = @import("../creatures_t1.zig");
const render = @import("../render_term.zig");
const render_text = @import("../render_text.zig");
const art = @import("../render_art.zig");
const assets = @import("../assets.zig");
const nav = @import("../nav.zig");
const tween = @import("../tween.zig");
const font = @import("std_font8x16.zig");
const paths = @import("../paths.zig");
const core = @import("std_gfx_px_core.zig");
const std_cell = @import("std_cell.zig");
const cell_surface = @import("../cell_surface.zig");

@cInclude("<sys/stat.h>");

extern "c" fn mkdir(path: [*]const u8, mode: u32) i32;

const GOLDEN_PATH = "examples/z98/undersanded/tests/fixtures/art_fight.golden";
const ASSETS_DIR = "examples/z98/undersanded/assets";
const MAL_DIR = "/tmp/z98_m10_art_manifest";
const MAL_OUT = "/tmp/z98_m10_art_manifest/out";

var fails: usize = 0;
var arena_buf: [64 * 1024]u8 = undefined;
var arena: arena_mod.Arena = undefined;
var copy_dir_arena_buf: [16 * 1024]u8 = undefined;
var copy_file_arena_buf: [64 * 1024]u8 = undefined;
var copy_man_buf: [16 * 1024]u8 = undefined;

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

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn dumpPix(d: []const u8, x: i32, y: i32) u16 {
    const off = (@intCast(usize, y) * 640 + @intCast(usize, x)) * 2;
    return @intCast(u16, d[off]) | (@intCast(u16, d[off + 1]) << 8);
}

fn surfPix(sf: *const core.Surface, x: i32, y: i32) u16 {
    const off = @intCast(usize, y) * @intCast(usize, sf.pitch)
        + @intCast(usize, x * 2);
    return @intCast(u16, sf.pixels[off])
        | (@intCast(u16, sf.pixels[off + 1]) << 8);
}

fn fnv(data: []const u8) u32 {
    var h: u32 = 2166136261;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        h = (h ^ @intCast(u32, data[i])) *% 16777619;
    }
    return h;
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

var empty_px: [1]u8 = [1]u8{0};
var core_canvas: [640 * 480 * 2]u8 = undefined;
var cell_front_a: [render.COLS * render.ROWS]std_cell.Cell = undefined;
var cell_back_a: [render.COLS * render.ROWS]std_cell.Cell = undefined;
var cell_front_b: [render.COLS * render.ROWS]std_cell.Cell = undefined;
var cell_back_b: [render.COLS * render.ROWS]std_cell.Cell = undefined;
var cell_dump_a: [8192]u8 = undefined;
var cell_dump_b: [8192]u8 = undefined;
var art_dirty_buf: [640 * 480 * 2]u8 = undefined;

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

fn renderIntoView(g: *def.GameState, help_text: []const u8, full: bool,
    view: art.ArtAssets) []const u8 {
    const handle = core.gfxPxOpenMemory(640, 480, core_canvas[0..]) catch return empty_px[0..0];
    var sf = core.pxCoreSurface(handle.opaque);
    art.renderScreen(&sf, g, help_text, full, view);
    return core.gfxPxDump(handle);
}

fn renderInto(g: *def.GameState, help_text: []const u8, full: bool) []const u8 {
    return renderIntoView(g, help_text, full, assetView(g));
}

fn renderWithNotice(g: *def.GameState, notice: []const u8) []const u8 {
    const handle = core.gfxPxOpenMemory(640, 480, core_canvas[0..]) catch return empty_px[0..0];
    var sf = core.pxCoreSurface(handle.opaque);
    art.renderScreen(&sf, g, "", true, assetView(g));
    art.drawNotice(&sf, g, notice);
    return core.gfxPxDump(handle);
}

fn findWidget(g: *def.GameState, kind: i32, slot: i32) art.Widget {
    var ws: [art.MAX_WIDGETS]art.Widget = undefined;
    const n = art.layoutFight(g, &ws);
    var i: i32 = 0;
    while (i < n) : (i += 1) {
        const w = ws[@intCast(usize, i)];
        if (w.kind == kind and (slot < 0 or w.a == slot)) return w;
    }
    return art.Widget{
        .x = 0, .y = 0, .w = 0, .h = 0, .kind = 0, .dirty = 0,
        .a = 0, .b = 0, .c = 0, .text_off = 0, .sprite = 0,
    };
}

fn fontGlyphPtr(c: u8) [*]const u8 {
    var idx: usize = 0;
    if (c >= 32 and c <= 126) idx = @intCast(usize, c - 32);
    return @ptrCast([*]const u8, &font.GLYPHS[idx][0]);
}

fn tFontGlyphBlit() bool {
    if (font.GLYPH_COUNT != 95) return false;
    const space = fontGlyphPtr(' ');
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        if (space[i] != 0) return false;
    }
    const a = fontGlyphPtr('A');
    var sum: u32 = 0;
    i = 0;
    while (i < 16) : (i += 1) sum += @intCast(u32, a[i]);
    if (sum == 0) return false;
    const high = fontGlyphPtr(200);
    i = 0;
    while (i < 16) : (i += 1) {
        if (high[i] != 0) return false;
    }

    var buf: [64]u8 = [64]u8{
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    };
    const sf = core.Surface{
        .pixels = @ptrCast([*]u8, &buf[0]),
        .pitch = 32,
        .w = 8,
        .h = 2,
    };
    const bits: [2]u8 = [2]u8{ 0x80, 0x01 };
    core.pxCoreBlit1bpp(&sf, 0, 0, @ptrCast([*]const u8, &bits[0]),
        8, 2, 0xF800, 0x001F);
    if (surfPix(&sf, 0, 0) != 0xF800) return false;
    if (surfPix(&sf, 1, 0) != 0x001F) return false;
    if (surfPix(&sf, 7, 1) != 0xF800) return false;
    var k: usize = 16;
    while (k < 20) : (k += 1) {
        if (buf[k] != 0) return false;
    }
    return true;
}

fn tBarGeometry() bool {
    const z = art.barGeometry(100, 0, 100, 10);
    if (z.fill != 0 or z.red != 15) return false;
    const h = art.barGeometry(100, 50, 100, 10);
    if (h.fill != 50 or h.red != 15) return false;
    const m = art.barGeometry(100, 100, 100, 10);
    if (m.fill != 100 or m.red != 15) return false;
    const m25 = art.barGeometry(100, 50, 100, 25);
    if (m25.fill != 50 or m25.red != 0) return false;
    const over = art.barGeometry(100, 150, 100, 10);
    if (over.fill != 100 or over.red != 15) return false;
    const boss = art.barGeometry(100, 0, 0, 10);
    if (boss.fill != 0 or boss.red != 0) return false;
    const boss2 = art.barGeometry(100, 50, 0, 10);
    if (boss2.fill != 0 or boss2.red != 0) return false;
    const neg = art.barGeometry(100, 50, -5, 10);
    if (neg.fill != 0 or neg.red != 0) return false;
    const wide = art.barGeometry(200, 100, 100, 10);
    if (wide.fill != 200 or wide.red != 30) return false;
    return true;
}

fn tBarBorderAndNumeric() bool {
    var g: def.GameState = undefined;
    baseFight(&g);
    art.resetFrame();
    const d = renderInto(&g, "", true);
    const hp = findWidget(&g, art.W_HP, -1);
    if (hp.w != 520 or hp.h != 36) return false;
    if (dumpPix(d, hp.x, hp.y) != art.C_DOT) return false;
    if (dumpPix(d, hp.x + 1, hp.y) == art.C_DOT) return false;
    if (dumpPix(d, hp.x, hp.y + 1) == art.C_DOT) return false;
    if (dumpPix(d, hp.x, hp.y + 2) != art.C_DOT) return false;
    if (dumpPix(d, hp.x + hp.w - 1, hp.y) != art.C_DOT) return false;
    if (dumpPix(d, hp.x, hp.y + art.BAR_H - 1) != art.C_DOT) return false;
    if (dumpPix(d, hp.x + 1, hp.y + 1) == art.C_RED) return false;

    var numeric: i32 = 0;
    var y: i32 = hp.y + 4;
    while (y < hp.y + 20) : (y += 1) {
        var x: i32 = hp.x + 6;
        while (x < hp.x + 72) : (x += 1) {
            if (dumpPix(d, x, y) == art.C_TEXT) numeric += 1;
        }
    }
    if (numeric == 0) return false;

    g.fight.res = 0;
    g.fight.max_res = 0;
    art.resetFrame();
    const boss = renderInto(&g, "", true);
    const res = findWidget(&g, art.W_RES, -1);
    if (art.barGeometry(res.w - 2, res.a, res.b, res.c).fill != 0) return false;
    numeric = 0;
    y = res.y + 4;
    while (y < res.y + 20) : (y += 1) {
        var x: i32 = res.x + 6;
        while (x < res.x + 72) : (x += 1) {
            if (dumpPix(boss, x, y) == art.C_TEXT) numeric += 1;
        }
    }
    return numeric != 0;
}

fn tBarRedZoneBorder() bool {
    var g: def.GameState = undefined;
    baseFight(&g);
    art.resetFrame();
    const d = renderInto(&g, "", true);
    const hp = findWidget(&g, art.W_HP, -1);
    const bw = hp.w;
    const bh = art.BAR_H;
    const bar = art.barGeometry(bw - 2, hp.a, hp.b, hp.c);
    if (bar.red <= 4) return false;
    const rx = hp.x + 1 + (bw - 2) - bar.red;
    if (dumpPix(d, rx, hp.y + 1) != art.C_DOT) return false;
    if (dumpPix(d, rx + 2, hp.y + 1) != art.C_DOT) return false;
    if (dumpPix(d, rx + 1, hp.y + 1) == art.C_DOT) return false;
    if (dumpPix(d, rx, hp.y + 3) != art.C_DOT) return false;
    if (dumpPix(d, rx + bar.red - 1, hp.y + 1) != art.C_DOT) return false;
    if (dumpPix(d, rx + 1, hp.y + bh - 2) == art.C_DOT) return false;
    return true;
}

fn tShakeOnSubdueFail() bool {
    var g: def.GameState = undefined;
    baseFight(&g);
    art.resetFrame();
    art.shakeUpdate(&g, 1000, 1000);
    if (art.shakeOffsetX() != 0 or art.shakeOffsetY() != 0) return false;

    var i: usize = @intCast(usize, g.log_n);
    g.log[i] = def.LogEntry{
        .class = def.LOG_WARN, .msg_id = def.MSG_SUBDUE_FAIL, .a = 0, .b = 0,
    };
    g.log_n = g.log_n + 1;
    art.shakeUpdate(&g, 1000, 1000);
    const x0 = art.shakeOffsetX();
    const y0 = art.shakeOffsetY();
    if (x0 == 0 and y0 == 0) return false;

    art.shakeUpdate(&g, 1090, 1000);
    if (art.shakeOffsetX() == x0) return false;
    const x1 = art.shakeOffsetX();
    art.shakeUpdate(&g, 1090, 1000);
    if (art.shakeOffsetX() != x1) return false;

    art.shakeUpdate(&g, 1180, 1000);
    if (art.shakeOffsetX() != 0 or art.shakeOffsetY() != 0) return false;
    art.shakeUpdate(&g, 2000, 1000);
    if (art.shakeOffsetX() != 0) return false;

    i = @intCast(usize, g.log_n);
    g.log[i] = def.LogEntry{
        .class = def.LOG_WARN, .msg_id = def.MSG_SUBDUE_FAIL, .a = 0, .b = 0,
    };
    g.log_n = g.log_n + 1;
    art.shakeUpdate(&g, 2000, 1000);
    const retriggered = art.shakeOffsetX() != 0 or art.shakeOffsetY() != 0;
    art.resetFrame();
    return retriggered;
}

fn tSpeedReveal() bool {
    var g: def.GameState = undefined;
    baseFight(&g);
    g.fight.tool = 0;
    g.fight.tool_active = 0;
    if (render.speedRevealed(&g)) return false;
    var w = findWidget(&g, art.W_STATS, -1);
    if (w.a != -1) return false;

    setJournalBit(&g, g.fight.def_index);
    if (!render.speedRevealed(&g)) return false;
    var d = creatures.defAt(g.fight.def_index);
    w = findWidget(&g, art.W_STATS, -1);
    if (w.a != render.effectiveSpeed(&g, &d)) return false;

    var mask: *[2]u32 = &g.world.journal_mask;
    mask[0] = 0;
    mask[1] = 0;
    g.fight.tool = def.TOOL_SONAR;
    g.fight.tool_active = 1;
    if (!render.speedRevealed(&g)) return false;
    w = findWidget(&g, art.W_STATS, -1);
    if (w.a != render.effectiveSpeed(&g, &d)) return false;

    g.fight.tool_active = 0;
    if (render.speedRevealed(&g)) return false;
    w = findWidget(&g, art.W_STATS, -1);
    return w.a == -1;
}

fn tStatsCondition() bool {
    var g: def.GameState = undefined;
    baseFight(&g);
    g.fight.cond = def.COND_EXPOSED;
    const w = findWidget(&g, art.W_STATS, -1);
    if (w.sprite != def.COND_EXPOSED) return false;
    if (!eq(render.conditionName(w.sprite), "Exposed")) return false;

    art.resetFrame();
    const shown = fnv(renderInto(&g, "", true));
    g.fight.cond = def.COND_NONE;
    art.resetFrame();
    const plain = fnv(renderInto(&g, "", true));
    return shown != plain;
}

fn tStatsPhase() bool {
    var g: def.GameState = undefined;
    game.newGame(&g);
    game.startFight(&g, 14);
    g.fight.round = 1;
    var w = findWidget(&g, art.W_STATS, -1);
    if (w.text_off != fight.PHASE_SOLID) return false;
    g.fight.round = 3;
    w = findWidget(&g, art.W_STATS, -1);
    if (w.text_off != fight.PHASE_PHASED) return false;
    g.fight.def_index = 0;
    w = findWidget(&g, art.W_STATS, -1);
    return w.text_off == -1;
}

fn tNoticeKeepsNewestLog() bool {
    const newest = art.LOG_Y + (art.LOG_LINES - 1) * art.LINE_H;
    if (art.noticeY(2) != art.LOG_Y + 2 * art.LINE_H) return false;
    if (art.noticeY(art.LOG_LINES) == newest) return false;
    if (art.noticeY(art.LOG_LINES + 4) == newest) return false;

    var g: def.GameState = undefined;
    goldenFight(&g);
    g.log_n = art.LOG_LINES;
    var i: i32 = 0;
    while (i < art.LOG_LINES) : (i += 1) {
        g.log[@intCast(usize, i)] = def.LogEntry{
            .class = def.LOG_NORMAL, .msg_id = def.MSG_STRIKE,
            .a = 10 + i, .b = 0,
        };
    }

    art.resetFrame();
    const plain = renderInto(&g, "", true);
    art.resetFrame();
    const noted = renderWithNotice(&g, "Status line");
    if (plain.len != noted.len) return false;

    var x: i32 = 0;
    while (x < 640) : (x += 1) {
        if (dumpPix(plain, x, newest) != dumpPix(noted, x, newest)) return false;
    }
    return true;
}

fn tToolStatusWidth() bool {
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
    if (last != 69) return false;
    if (last * 8 > 640) return false;

    art.resetFrame();
    const d = renderInto(&g, "", true);
    var max_x: i32 = -1;
    var y: i32 = art.HUD_Y + 16;
    while (y < art.HUD_Y + art.HUD_H) : (y += 1) {
        var x: i32 = 0;
        while (x < 640) : (x += 1) {
            if (dumpPix(d, x, y) == art.C_TEXT and x > max_x) max_x = x;
        }
    }
    return max_x >= 4 and max_x < 640;
}

fn tLayoutButtons() bool {
    if (art.HUD_Y != 0 or art.HUD_H != 32) return false;
    if (art.STAGE_Y != 32 or art.STAGE_H != 200) return false;
    if (art.LOG_Y != 232 or art.LOG_H != 140) return false;
    if (art.BUTTON_Y != 372 or art.BUTTON_H != 56) return false;
    if (art.SPRITE_X != 8 or art.SPRITE_Y != 56) return false;
    if (art.SPRITE_W != 96 or art.SPRITE_H != 96) return false;
    if (art.STATS_X != 120) return false;

    var b: i32 = 0;
    while (b < 4) : (b += 1) {
        const r = art.BUTTON_RECTS[@intCast(usize, b)];
        if (r.x != b * art.BUTTON_W or r.y != art.BUTTON_Y) return false;
        if (r.w != art.BUTTON_W or r.h != art.BUTTON_H) return false;
        if (art.hitButton(r.x + 2, r.y + 2) != b) return false;
    }
    if (art.hitButton(639, 371) != -1) return false;
    if (art.hitButton(0, 480) != -1) return false;

    var g: def.GameState = undefined;
    baseFight(&g);
    var ws: [art.MAX_WIDGETS]art.Widget = undefined;
    const n = art.layoutFight(&g, &ws);
    if (n != 18) return false;
    var i: i32 = 0;
    while (i < n) : (i += 1) {
        const w = ws[@intCast(usize, i)];
        if (w.y < 0 or w.y + w.h > 480) return false;
        if (w.x < 0 or w.x + w.w > 640) return false;
    }
    return true;
}

fn tDirtyCoalesce() bool {
    var out: [32]art.Rect = undefined;
    const overlap = [2]art.Rect{
        art.Rect{ .x = 0, .y = 0, .w = 10, .h = 10 },
        art.Rect{ .x = 5, .y = 5, .w = 10, .h = 10 },
    };
    if (art.coalesceRects(overlap[0..], out[0..]) != 1) return false;
    if (out[0].w != 15 or out[0].h != 15) return false;

    const touch = [2]art.Rect{
        art.Rect{ .x = 20, .y = 0, .w = 10, .h = 10 },
        art.Rect{ .x = 30, .y = 0, .w = 10, .h = 10 },
    };
    if (art.coalesceRects(touch[0..], out[0..]) != 1) return false;
    if (out[0].x != 20 or out[0].w != 20) return false;

    const apart = [2]art.Rect{
        art.Rect{ .x = 0, .y = 0, .w = 10, .h = 10 },
        art.Rect{ .x = 20, .y = 0, .w = 10, .h = 10 },
    };
    if (art.coalesceRects(apart[0..], out[0..]) != 2) return false;
    if (out[0].x != 0 or out[1].x != 20) return false;

    var many: [33]art.Rect = undefined;
    var i: usize = 0;
    while (i < 33) : (i += 1) {
        many[i] = art.Rect{
            .x = @intCast(i32, i) * 4, .y = 0, .w = 1, .h = 1,
        };
    }
    const on = art.coalesceRects(many[0..], out[0..]);
    if (on != 1) return false;
    if (out[0].w != 640 or out[0].h != 480) return false;

    var exact: [32]art.Rect = undefined;
    i = 0;
    while (i < 32) : (i += 1) {
        exact[i] = art.Rect{
            .x = @intCast(i32, i) * 4, .y = 0, .w = 1, .h = 1,
        };
    }
    if (art.coalesceRects(exact[0..], out[0..]) != 32) return false;
    return true;
}

fn tDirtyActionArea() bool {
    var g: def.GameState = undefined;
    game.newGame(&g);
    game.startFight(&g, 0);
    g.exp.active = 1;
    g.exp.zone = 0;
    g.exp.fight_index = 0;
    g.world.phase = 1;
    g.fight.margin_pct = 10;
    g.screen = def.SCREEN_FIGHT;

    art.resetFrame();
    _ = renderInto(&g, "", true);
    game.gameStep(&g, def.Action{ .kind = def.ACT_STRIKE, .arg = 0 });
    if (g.log_n == 0) return false;
    const d = renderInto(&g, "", false);
    _ = d;

    var rs: [art.MAX_PRESENT]art.Rect = undefined;
    const n = art.dirtyRects(rs[0..]);
    if (n <= 0 or n > art.MAX_PRESENT) return false;
    if (rs[0].w == 640 and rs[0].h == 480) return false;
    const area = art.areaOf(rs[0..@intCast(usize, n)]);
    const total = 640 * 480;
    if (area < total * 8 / 100) return false;
    if (area > total * 25 / 100) return false;
    return true;
}

fn tTweenEqualSamples() bool {
    var tw: tween.Tween = undefined;
    tween.tweenBegin(&tw, 0, 100, 1000);
    tween.tweenAdvance(&tw, 1000, 1000);
    if (tw.pos != 0 or tw.done != 0) return false;
    tween.tweenAdvance(&tw, 1000, 1000);
    if (tw.pos != 0 or tw.done != 0) return false;
    tween.tweenAdvance(&tw, 1090, 1000);
    if (tw.pos != 50 or tw.done != 0) return false;
    tween.tweenAdvance(&tw, 1180, 1000);
    if (tw.pos != 100 or tw.done != 1) return false;

    tween.tweenBegin(&tw, 5, 9, 7);
    tween.tweenAdvance(&tw, 7, 0);
    if (tw.done != 1) return false;

    tween.tweenBegin(&tw, 10, 4, 200);
    tween.tweenAdvance(&tw, 290, 1000);
    if (tw.pos != 7 or tw.done != 0) return false;
    return true;
}

fn tMsgLineParity() bool {
    const ids = [26]i32{
        1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12,
        13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 37,
    };
    var d = creatures.defAt(0);
    var i: usize = 0;
    while (i < ids.len) : (i += 1) {
        const e = def.LogEntry{
            .class = def.LOG_NORMAL, .msg_id = ids[i], .a = 7, .b = 3,
        };
        var a_buf: [128]u8 = undefined;
        var b_buf: [128]u8 = undefined;
        const a = art.logLine(e, &d, a_buf[0..]);
        const b = render.msgLine(e, &d, b_buf[0..]);
        if (!eq(a, b)) return false;
        if (a.len == 0) return false;
    }
    return true;
}

fn tModalHelpDeterministic() bool {
    var g: def.GameState = undefined;
    baseFight(&g);

    g.screen = def.SCREEN_SUBDUE;
    art.resetFrame();
    const m1 = fnv(renderInto(&g, "", true));
    art.resetFrame();
    const m2 = fnv(renderInto(&g, "", true));
    if (m1 != m2) return false;

    var sc: render.Screen = undefined;
    render.clear(&sc);
    var d = creatures.defAt(g.fight.def_index);
    render.renderModal(&sc, &g, &d);
    var found: bool = false;
    var i: usize = 0;
    while (i < render.CELLS) : (i += 1) {
        if (sc.cells[i] == 'S') found = true;
    }
    if (!found) return false;

    g.screen = def.SCREEN_FIGHT;
    art.resetFrame();
    const fight_cs = fnv(renderInto(&g, "", true));
    art.resetFrame();
    const h1 = fnv(renderInto(&g, "Manual page two text.", true));
    art.resetFrame();
    const h2 = fnv(renderInto(&g, "Manual page two text.", true));
    if (h1 != h2) return false;
    if (h1 == fight_cs) return false;
    return m1 != fight_cs;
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

fn spriteHash(sprite: *const core.Sprite) u32 {
    const total: usize = @intCast(usize, sprite.w) * @intCast(usize, sprite.h);
    return fnv(sprite.idx[0..total]);
}

fn tAssetsDecode() bool {
    const a = assets.current() orelse return false;
    if (assets.spriteForDef(a, 1) == null) return false;
    if (assets.spriteForDef(a, 17) == null) return false;
    if (assets.spriteForDef(a, 2) == null) return false;
    if (assets.spriteForDef(a, 19) == null) return false;
    var d: i32 = 20;
    while (d <= 52) : (d += 1) {
        if (assets.spriteForDef(a, d) == null) return false;
    }
    const base = assets.spriteForDef(a, 1) orelse return false;
    const recolor = assets.spriteForDef(a, 2) orelse return false;
    return base.lut != recolor.lut;
}

fn tBackgroundResidency() bool {
    if (!assets.load(ASSETS_DIR)) return false;
    if (assets.backgroundLoaded()) return false;

    const zones = [9]i32{ 0, 1, 2, 3, 4, 5, 6, 7, 8 };
    var hashes: [9]u32 = undefined;
    var buf: [*]const u8 = undefined;

    var z: usize = 0;
    while (z < zones.len) : (z += 1) {
        const s = assets.ensureBackgroundZone(zones[z]) orelse return false;
        if (!assets.backgroundLoaded()) return false;
        if (z == 0) {
            buf = s.idx;
            if (spriteHash(assets.ensureBackgroundZone(99) orelse return false) != spriteHash(s)) {
                return false;
            }
        } else if (s.idx != buf) {
            return false;
        }
        const h = spriteHash(s);
        var k: usize = 0;
        while (k < z) : (k += 1) {
            if (hashes[k] == h) return false;
        }
        hashes[z] = h;
    }

    const s0b = assets.ensureBackgroundZone(0) orelse return false;
    return s0b.idx == buf and spriteHash(s0b) == hashes[0];
}

fn ensureMalDir(path: []const u8) void {
    var b: [512]u8 = undefined;
    if (path.len + 1 > b.len) return;
    var i: usize = 0;
    while (i < path.len) : (i += 1) b[i] = path[i];
    b[path.len] = 0;
    _ = mkdir(@ptrCast([*]const u8, &b[0]), 493);
}

fn copyZspTree(src_dir: []const u8, dst_dir: []const u8) bool {
    var dir_arena = arena_mod.init(copy_dir_arena_buf[0..]);
    var file_arena = arena_mod.init(copy_file_arena_buf[0..]);
    var d = file_mod.openDir(&dir_arena, src_dir) catch return false;
    defer file_mod.closeDir(&d);
    while (true) {
        const ent = (file_mod.readDir(&dir_arena, &d) catch return false) orelse break;
        if (ent.is_dir) continue;
        if (ent.name.len < 5 or !eq(ent.name[ent.name.len - 4 ..], ".zsp")) continue;

        var src_path_buf: [512]u8 = undefined;
        const src_path = paths.join(src_dir, ent.name, src_path_buf[0..]) orelse return false;
        arena_mod.reset(&file_arena);
        const data = file_mod.readAll(&file_arena, src_path) catch return false;

        var dst_path_buf: [512]u8 = undefined;
        const dst_path = paths.join(dst_dir, ent.name, dst_path_buf[0..]) orelse return false;
        file_mod.writeAll(dst_path, data) catch return false;
    }
    return true;
}

// Write assets.man to `dst_dir`; when `needle` is non-empty, replace that
// exact-length line/field sequence with `repl` (used to corrupt one V row).
fn writeManifestVariant(dst_dir: []const u8, needle: []const u8, repl: []const u8) bool {
    var man_arena = arena_mod.init(copy_file_arena_buf[0..]);
    const src = file_mod.readAll(&man_arena, "examples/z98/undersanded/assets/assets.man") catch return false;
    if (src.len > copy_man_buf.len) return false;

    var i: usize = 0;
    while (i < src.len) : (i += 1) copy_man_buf[i] = src[i];
    if (needle.len > 0) {
        if (needle.len != repl.len) return false;
        var found = false;
        i = 0;
        while (i + needle.len <= src.len) : (i += 1) {
            var j: usize = 0;
            while (j < needle.len and copy_man_buf[i + j] == needle[j]) : (j += 1) {}
            if (j == needle.len) {
                j = 0;
                while (j < repl.len) : (j += 1) copy_man_buf[i + j] = repl[j];
                found = true;
                break;
            }
        }
        if (!found) return false;
    }

    var path_buf: [512]u8 = undefined;
    const path = paths.join(dst_dir, "assets.man", path_buf[0..]) orelse return false;
    file_mod.writeAll(path, copy_man_buf[0..src.len]) catch return false;
    return true;
}

fn tMalformedVManifestFallsBack() bool {
    ensureMalDir(MAL_DIR);
    ensureMalDir(MAL_OUT);

    var out_buf: [512]u8 = undefined;
    const src_out = paths.join(ASSETS_DIR, "out", out_buf[0..]) orelse return false;
    if (!copyZspTree(src_out, MAL_OUT)) return false;

    if (!writeManifestVariant(MAL_DIR, "", "")) return false;
    if (!assets.load(MAL_DIR) or !assets.available()) return false;

    // V base must be a decoded creature A row, not a lazily loaded background.
    // from_ramp 0 matches the background base's un-decoded runtime ramp slot,
    // so only the isCreatureA guard can reject this row.
    if (!writeManifestVariant(MAL_DIR, "V id2 eel00 6 1", "V id2 bg_a  0 5")) return false;
    if (assets.load(MAL_DIR)) return false;
    if (assets.available()) return false;

    // from_ramp must match the decoded creature base .ZSP header ramp.
    if (!writeManifestVariant(MAL_DIR, "V id2 eel00 6 1", "V id2 eel00 5 1")) return false;
    if (assets.load(MAL_DIR)) return false;
    if (assets.available()) return false;

    return assets.load(ASSETS_DIR);
}

fn tAssetsMissingFallback() bool {
    if (assets.load("examples/z98/undersanded/tests/fixtures/no_such_assets")) {
        return false;
    }
    if (assets.available()) return false;

    var g: def.GameState = undefined;
    goldenFight(&g);
    const none = art.emptyAssets();
    art.resetFrame();
    const h1 = fnv(renderIntoView(&g, "", true, none));
    art.resetFrame();
    const h2 = fnv(renderIntoView(&g, "", true, none));
    if (h1 != h2) return false;

    if (!assets.load(ASSETS_DIR)) return false;
    art.resetFrame();
    const real = fnv(renderInto(&g, "", true));
    return real != h1;
}

fn tScoreCreditsArtDeterministic() bool {
    var g: def.GameState = undefined;
    game.newGame(&g);
    g.screen = def.NAV_SCORE;
    g.world.boss_variants_seen = 0x15;
    g.world.boss_kills = 1;
    g.world.score_subdued = 2;
    g.world.score_killed = 3;
    g.world.score_overkilled = 1;
    g.world.score_money_earned = 55;
    g.world.field_record_written = 1;
    g.world.last_run.outcome = def.OUT_KILL;

    art.resetFrame();
    const score1 = fnv(renderInto(&g, "", true));
    art.resetFrame();
    const score2 = fnv(renderInto(&g, "", true));
    if (score1 != score2) return false;

    g.screen = def.NAV_CREDITS;
    art.resetFrame();
    const credits1 = fnv(renderInto(&g, "", true));
    art.resetFrame();
    const credits2 = fnv(renderInto(&g, "", true));
    if (credits1 != credits2) return false;
    return score1 != credits1;
}

fn tGolden() bool {
    var g: def.GameState = undefined;
    goldenFight(&g);
    art.resetFrame();
    const d = renderInto(&g, "", true);
    if (d.len != 640 * 480 * 2) return false;
    const got = fnv(d);
    arena = arena_mod.init(arena_buf[0..]);
    const raw = file_mod.readAll(&arena, GOLDEN_PATH) catch return false;
    const want = parseHex(raw);
    return got == want;
}

// --- M16/P45 window page path ---------------------------------------------

var page_a_buf: [640 * 480 * 2]u8 = undefined;
var page_b_buf: [640 * 480 * 2]u8 = undefined;
var page_c_buf: [640 * 480 * 2]u8 = undefined;

fn renderPageDock(g: *def.GameState, st: *const nav.NavState,
    bg: ?*const core.Sprite) []const u8 {
    const handle = core.gfxPxOpenMemory(640, 480, core_canvas[0..]) catch return empty_px[0..0];
    var sf = core.pxCoreSurface(handle.opaque);
    var sc: render.Screen = undefined;
    nav.drawScreen(g, st, &sc);
    art.renderPage(&sf, &sc, bg);
    return core.gfxPxDump(handle);
}

fn copyDump(dst: []u8, src: []const u8) bool {
    if (src.len != dst.len) return false;
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[i] = src[i];
    return true;
}

fn pageCellInked(d: []const u8, col: i32, row: i32) bool {
    var dy: i32 = 0;
    while (dy < art.GLYPH_H) : (dy += 1) {
        var dx: i32 = 0;
        while (dx < art.GLYPH_W) : (dx += 1) {
            const p = dumpPix(d, col * art.GLYPH_W + dx, row * art.GLYPH_H + dy);
            if (p != art.C_BG) return true;
        }
    }
    return false;
}

// Full dark panel with no background: every pixel of a cleared page is the
// dark page colour (no white terminal).
fn tPageDarkPanel() bool {
    const handle = core.gfxPxOpenMemory(640, 480, core_canvas[0..]) catch return false;
    var sf = core.pxCoreSurface(handle.opaque);
    var sc: render.Screen = undefined;
    render.clear(&sc);
    art.renderPage(&sf, &sc, null);
    const d = core.gfxPxDump(handle);
    if (d.len != 640 * 480 * 2) return false;
    if (dumpPix(d, 0, 0) != art.C_BG) return false;
    if (dumpPix(d, 320, 240) != art.C_BG) return false;
    if (dumpPix(d, 639, 479) != art.C_BG) return false;
    return art.C_BG != 0xFFFF;
}

// Representative rows preserve every non-space cell; a blank cell stays dark.
fn tPageTextPreserved() bool {
    const handle = core.gfxPxOpenMemory(640, 480, core_canvas[0..]) catch return false;
    var sf = core.pxCoreSurface(handle.opaque);
    var sc: render.Screen = undefined;
    render.clear(&sc);
    _ = render_text.put(&sc, 0, 0, "UNDERSANDED  DOCK");
    _ = render_text.put(&sc, 2, 5, "ROW FIVE TEXT");
    _ = render_text.put(&sc, 4, 15, "MIDDLE");
    _ = render_text.put(&sc, 1, 29, "BOTTOM ROW");
    art.renderPage(&sf, &sc, null);
    const d = core.gfxPxDump(handle);
    if (d.len != 640 * 480 * 2) return false;

    const rows = [4]i32{ 0, 5, 15, 29 };
    var r: usize = 0;
    while (r < rows.len) : (r += 1) {
        const row = rows[r];
        var col: i32 = 0;
        while (col < @intCast(i32, render.COLS)) : (col += 1) {
            const c = sc.cells[@intCast(usize, row) * render.COLS
                + @intCast(usize, col)];
            if (c != ' ') {
                if (!pageCellInked(d, col, row)) return false;
            }
        }
    }
    // A blank cell far from the text stays entirely dark.
    if (pageCellInked(d, 60, 15)) return false;
    return true;
}

fn fontBlank(c: u8) bool {
    const bits = fontGlyphPtr(c);
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        if (bits[i] != 0) return false;
    }
    return true;
}

// §10.6: renderPage batches one glyph run per visible row (the transparent row
// also draws its 1px shadow as a second run) and never falls back to the legacy
// per-glyph blit. N is the screen's non-blank cell count; blank cells are
// excluded from glyph_run_cells.
fn tPageGlyphRunCounters() bool {
    var g: def.GameState = undefined;
    game.newGame(&g);
    g.screen = def.NAV_DOCK;
    const st = nav.initState();
    var sc: render.Screen = undefined;
    nav.drawScreen(&g, &st, &sc);

    var n: u32 = 0;
    var i: usize = 0;
    while (i < render.COLS * render.ROWS) : (i += 1) {
        if (!fontBlank(sc.cells[i])) n += 1;
    }
    if (n == 0 or n > render.COLS * render.ROWS) return false;

    const zbg = assets.ensureBackgroundZone(g.exp.zone) orelse return false;
    const handle = core.gfxPxOpenMemory(640, 480, core_canvas[0..]) catch return false;
    var sf = core.pxCoreSurface(handle.opaque);

    core.pxCoreWorkReset();
    art.renderPage(&sf, &sc, zbg);
    const wbg = core.pxCoreWorkGet();
    if (wbg.glyph_run_calls != 60) return false;
    if (wbg.glyph_run_cells != 2 * n) return false;
    if (wbg.glyph_single_calls != 0) return false;

    core.pxCoreWorkReset();
    art.renderPage(&sf, &sc, null);
    const wplain = core.pxCoreWorkGet();
    if (wplain.glyph_run_calls != 30) return false;
    if (wplain.glyph_run_cells != n) return false;
    if (wplain.glyph_single_calls != 0) return false;
    return true;
}

// M16/P46 Option A: a full-screen resident background (not a 16px header) that
// the dark body panel no longer covers; text pixels are the only opaque ink.
fn tPageChecksum() bool {
    var g: def.GameState = undefined;
    game.newGame(&g);
    g.screen = def.NAV_DOCK;
    const st = nav.initState();

    const plain1 = fnv(renderPageDock(&g, &st, null));
    if (!copyDump(page_a_buf[0..], renderPageDock(&g, &st, null))) return false;
    const plain2 = fnv(renderPageDock(&g, &st, null));
    if (plain1 != plain2) return false;

    const zbg = assets.ensureBackgroundZone(g.exp.zone) orelse return false;
    const full1 = fnv(renderPageDock(&g, &st, zbg));
    if (!copyDump(page_b_buf[0..], renderPageDock(&g, &st, zbg))) return false;
    const full2 = fnv(renderPageDock(&g, &st, zbg));
    if (full1 != full2) return false;
    if (full1 == plain1) return false;

    // The body (well below the old 16px header) must carry background ink too.
    var off: usize = @intCast(usize, art.PAGE_TOP_H * 4) * 640 * 2;
    while (off < page_a_buf.len) : (off += 1) {
        if (page_a_buf[off] != page_b_buf[off]) return true;
    }
    return false;
}

fn tPageChecksumPinned() bool {
    var g: def.GameState = undefined;
    game.newGame(&g);
    g.screen = def.NAV_DOCK;
    const st = nav.initState();
    const plain = fnv(renderPageDock(&g, &st, null));
    const zbg = assets.ensureBackgroundZone(g.exp.zone) orelse return false;
    const full = fnv(renderPageDock(&g, &st, zbg));
    return plain == 0x1f2a4843 and full == 0x264adee3;
}

fn renderPageScreenDump(dst: []u8, sc: *const render.Screen,
    bg: ?*const core.Sprite) bool {
    const handle = core.gfxPxOpenMemory(640, 480, core_canvas[0..]) catch return false;
    var sf = core.pxCoreSurface(handle.opaque);
    art.renderPage(&sf, sc, bg);
    return copyDump(dst, core.gfxPxDump(handle));
}

// Find a blank cell whose left and upper neighbours are also blank, so a
// neighbouring glyph shadow cannot bleed into the background-only comparison.
fn findBlankCell(sc: *const render.Screen, col: *i32, row: *i32) bool {
    var y: i32 = 1;
    while (y < @intCast(i32, render.ROWS)) : (y += 1) {
        var x: i32 = 1;
        while (x < @intCast(i32, render.COLS)) : (x += 1) {
            const c = sc.cells[@intCast(usize, y) * render.COLS
                + @intCast(usize, x)];
            const l = sc.cells[@intCast(usize, y) * render.COLS
                + @intCast(usize, x - 1)];
            const u = sc.cells[@intCast(usize, y - 1) * render.COLS
                + @intCast(usize, x)];
            if (c == ' ' and l == ' ' and u == ' ') {
                col.* = x;
                row.* = y;
                return true;
            }
        }
    }
    return false;
}

fn cellsEqual(dst: []const u8, src: []const u8, col: i32, row: i32) bool {
    var dy: i32 = 0;
    while (dy < art.GLYPH_H) : (dy += 1) {
        var dx: i32 = 0;
        while (dx < art.GLYPH_W) : (dx += 1) {
            if (dumpPix(dst, col * art.GLYPH_W + dx, row * art.GLYPH_H + dy)
                != dumpPix(src, col * art.GLYPH_W + dx,
                    row * art.GLYPH_H + dy)) return false;
        }
    }
    return true;
}

// Option A: the resident background fills the whole body (not just a header)
// and blank cells stay byte-identical to a background-only frame.
fn tPageFullBackground() bool {
    const zbg = assets.ensureBackgroundZone(0) orelse return false;
    var g: def.GameState = undefined;
    game.newGame(&g);
    g.screen = def.NAV_DOCK;
    g.exp.zone = 0;
    const st = nav.initState();
    var sc: render.Screen = undefined;
    nav.drawScreen(&g, &st, &sc);

    var clear_sc: render.Screen = undefined;
    render.clear(&clear_sc);
    if (!renderPageScreenDump(page_a_buf[0..], &clear_sc, zbg)) return false;
    if (!renderPageScreenDump(page_b_buf[0..], &sc, zbg)) return false;
    if (!renderPageScreenDump(page_c_buf[0..], &sc, null)) return false;

    var col: i32 = 0;
    var row: i32 = 0;
    if (!findBlankCell(&sc, &col, &row)) return false;
    if (!cellsEqual(page_a_buf[0..], page_b_buf[0..], col, row)) return false;

    // Body pixels below the old header differ from the dark body panel.
    var diff: usize = 0;
    var off: usize = @intCast(usize, art.PAGE_TOP_H) * 640 * 2;
    while (off < page_b_buf.len) : (off += 1) {
        if (page_b_buf[off] != page_c_buf[off]) diff += 1;
    }
    return diff > 20000;
}

// Transparent glyphs over the resident background with a 1px dark shadow.
fn tPageTransparentShadow() bool {
    const zbg = assets.ensureBackgroundZone(0) orelse return false;
    var sc: render.Screen = undefined;
    render.clear(&sc);
    _ = render_text.put(&sc, 2, 5, "X");
    var clear_sc: render.Screen = undefined;
    render.clear(&clear_sc);
    if (!renderPageScreenDump(page_a_buf[0..], &clear_sc, zbg)) return false;
    if (!renderPageScreenDump(page_b_buf[0..], &sc, zbg)) return false;

    const bx = 2 * art.GLYPH_W;
    const by = 5 * art.GLYPH_H;
    var fg_pixels: i32 = 0;
    var shadow_pixels: i32 = 0;
    var dy: i32 = 0;
    while (dy < art.GLYPH_H + 1) : (dy += 1) {
        var dx: i32 = 0;
        while (dx < art.GLYPH_W + 1) : (dx += 1) {
            const p = dumpPix(page_b_buf[0..], bx + dx, by + dy);
            if (p == art.C_TEXT) fg_pixels += 1;
            if (p == art.C_SHADOW) shadow_pixels += 1;
        }
    }
    if (fg_pixels == 0 or shadow_pixels == 0) return false;

    // Within the glyph cell every non-glyph, non-shadow pixel is untouched
    // background (no per-cell opaque box), and the glyph was not present in the
    // background-only frame.
    var transparent_seen: bool = false;
    dy = 0;
    while (dy < art.GLYPH_H) : (dy += 1) {
        var dx: i32 = 0;
        while (dx < art.GLYPH_W) : (dx += 1) {
            const p = dumpPix(page_b_buf[0..], bx + dx, by + dy);
            const q = dumpPix(page_a_buf[0..], bx + dx, by + dy);
            if (p == art.C_TEXT) {
                if (p == q) return false;
            } else if (p != art.C_SHADOW) {
                if (p != q) return false;
                transparent_seen = true;
            }
        }
    }
    return transparent_seen;
}

// Dirty page rows: only rows whose 80 cells changed are reported.
fn tPageDirtyRows() bool {
    var a: render.Screen = undefined;
    var b: render.Screen = undefined;
    render.clear(&a);
    render.clear(&b);
    _ = render_text.put(&a, 0, 0, "TITLE");
    _ = render_text.put(&b, 0, 0, "TITLE");
    _ = render_text.put(&a, 3, 5, "ROW FIVE");
    _ = render_text.put(&b, 3, 5, "ROW FIVE");
    _ = render_text.put(&a, 1, 15, "OLD");
    _ = render_text.put(&b, 1, 15, "NEW");
    _ = render_text.put(&a, 1, 29, "STATUS");
    _ = render_text.put(&b, 1, 29, "STATUS");

    var rows: [render.ROWS]i32 = undefined;
    if (art.pageDiffRows(&a, &b, rows[0..]) != 1) return false;
    if (rows[0] != 15) return false;

    _ = render_text.put(&a, 1, 15, "NEW");
    if (art.pageDiffRows(&a, &b, rows[0..]) != 0) return false;

    _ = render_text.put(&b, 2, 22, "EXTRA");
    if (art.pageDiffRows(&a, &b, rows[0..]) != 1) return false;
    return rows[0] == 22;
}

// Progressive full-page job: bounded chunks, cancel, and restart from row 1.
fn tPageProgressiveJob() bool {
    var j: art.PageJob = undefined;
    art.pageJobBegin(&j, 28, art.PAGE_CHUNK_ROWS);
    var start: i32 = 0;
    var count: i32 = 0;
    if (!art.pageJobNext(&j, &start, &count)) return false;
    if (start != 0 or count != art.PAGE_CHUNK_ROWS) return false;
    if (!art.pageJobNext(&j, &start, &count)) return false;
    if (start != art.PAGE_CHUNK_ROWS) return false;

    art.pageJobCancel(&j);
    if (art.pageJobNext(&j, &start, &count)) return false;

    art.pageJobRestart(&j);
    if (!art.pageJobNext(&j, &start, &count)) return false;
    if (start != 0 or count != art.PAGE_CHUNK_ROWS) return false;

    var rows: i32 = count;
    while (art.pageJobNext(&j, &start, &count)) rows += count;
    if (rows != 28) return false;
    return art.pageJobDone(&j);
}

// Cancel policy truth table: only close/focus/key-down stop a page job.
fn tPageCancelPolicy() bool {
    if (!art.shouldCancelPageJob(art.PAGE_EV_KEY_DOWN, true)) return false;
    if (!art.shouldCancelPageJob(art.PAGE_EV_CLOSE, false)) return false;
    if (!art.shouldCancelPageJob(art.PAGE_EV_FOCUS_LOST, false)) return false;
    if (!art.shouldCancelPageJob(art.PAGE_EV_FOCUS_GAINED, false)) return false;
    if (art.shouldCancelPageJob(art.PAGE_EV_KEY_DOWN, false)) return false;
    if (art.shouldCancelPageJob(art.PAGE_EV_KEY_UP, false)) return false;
    if (art.shouldCancelPageJob(art.PAGE_EV_MOUSE_MOVE, false)) return false;
    if (art.shouldCancelPageJob(art.PAGE_EV_MOUSE_DOWN, false)) return false;
    if (art.shouldCancelPageJob(art.PAGE_EV_MOUSE_UP, false)) return false;
    if (art.shouldCancelPageJob(art.PAGE_EV_WHEEL, false)) return false;
    if (art.shouldCancelPageJob(art.PAGE_EV_RESIZE, false)) return false;
    if (art.shouldCancelPageJob(art.PAGE_EV_OTHER, false)) return false;
    return true;
}

// Ignored events polled between chunks must not end a multi-chunk page job.
fn tPageJobIgnoresNonGameEvents() bool {
    const ignored = [_]i32{
        art.PAGE_EV_KEY_UP, art.PAGE_EV_MOUSE_MOVE, art.PAGE_EV_MOUSE_UP,
        art.PAGE_EV_MOUSE_DOWN, art.PAGE_EV_WHEEL, art.PAGE_EV_RESIZE,
        art.PAGE_EV_OTHER,
    };
    var j: art.PageJob = undefined;
    art.pageJobBegin(&j, 28, art.PAGE_CHUNK_ROWS);
    var start: i32 = 0;
    var count: i32 = 0;
    var chunks: i32 = 0;
    var rows: i32 = 0;
    while (art.pageJobNext(&j, &start, &count)) {
        chunks += 1;
        rows += count;
        var i: usize = 0;
        while (i < ignored.len) : (i += 1) {
            if (art.shouldCancelPageJob(ignored[i], false)) {
                art.pageJobCancel(&j);
                return false;
            }
        }
    }
    if (rows != 28 or chunks != 4) return false;
    if (!art.pageJobDone(&j)) return false;

    // A real game key still cancels/restarts the job.
    art.pageJobBegin(&j, 28, art.PAGE_CHUNK_ROWS);
    if (!art.pageJobNext(&j, &start, &count)) return false;
    if (!art.shouldCancelPageJob(art.PAGE_EV_KEY_DOWN, true)) return false;
    art.pageJobCancel(&j);
    return !art.pageJobNext(&j, &start, &count);
}

fn cellEq(a: std_cell.Cell, b: std_cell.Cell) bool {
    return a.ch == b.ch and a.fg == b.fg and a.bg == b.bg
        and a.attr == b.attr;
}

fn tCellSurfaceFullDumpGolden() bool {
    var g: def.GameState = undefined;
    game.newGame(&g);
    g.screen = def.NAV_DOCK;
    const st = nav.initState();
    var sc: render.Screen = undefined;
    nav.drawScreen(&g, &st, &sc);

    var surf: std_cell.Surface = undefined;
    if (!std_cell.surfaceInit(&surf, cell_front_a[0..], cell_back_a[0..],
        @intCast(u16, render.COLS), @intCast(u16, render.ROWS))) return false;
    cell_surface.paintScreen(&surf, &sc, 0, 0);
    std_cell.surfaceCommit(&surf);

    const n = std_cell.surfaceDumpCells(&surf, cell_dump_a[0..]);
    var rbuf: [8192]u8 = undefined;
    const want = render.dump(&sc, rbuf[0..]);
    if (!eq(cell_dump_a[0..n], want)) return false;

    var saw_text: bool = false;
    var i: usize = 0;
    while (i < surf.front.len) : (i += 1) {
        if (surf.front[i].ch != ' ') {
            saw_text = true;
            if (surf.front[i].fg != 15 or surf.front[i].bg != 0) return false;
        }
    }
    return saw_text;
}

fn tCellSurfaceDirtyFullEquiv() bool {
    var a: render.Screen = undefined;
    var b: render.Screen = undefined;
    render.clear(&a);
    render.clear(&b);
    _ = render_text.put(&a, 0, 0, "UNDERSANDED  DOCK");
    _ = render_text.put(&b, 0, 0, "UNDERSANDED  DOCK");
    _ = render_text.put(&a, 2, 5, "OLD ROW TEXT");
    _ = render_text.put(&b, 2, 5, "NEW ROW TEXT");
    _ = render_text.put(&a, 1, 29, "status old");
    _ = render_text.put(&b, 1, 29, "status new");

    var surf: std_cell.Surface = undefined;
    if (!std_cell.surfaceInit(&surf, cell_front_a[0..], cell_back_a[0..],
        @intCast(u16, render.COLS), @intCast(u16, render.ROWS))) return false;
    cell_surface.paintScreen(&surf, &a, 0, 0);
    std_cell.surfaceCommit(&surf);
    cell_surface.paintScreen(&surf, &b, 0, 0);

    var runs: [256]std_cell.Run = undefined;
    var rects: [32]std_cell.Rect = undefined;
    var dmg: std_cell.Damage = undefined;
    if (!std_cell.surfaceDiff(&surf, runs[0..], rects[0..], &dmg)) return false;
    var expect: usize = 0;
    var i: usize = 0;
    while (i < surf.front.len) : (i += 1) {
        if (!cellEq(surf.front[i], surf.back[i])) expect += 1;
    }
    if (expect == 0 or dmg.changed_cells != expect) return false;
    if (dmg.run_count == 0 or dmg.rect_count != 0) return false;
    std_cell.surfaceCommit(&surf);
    const n1 = std_cell.surfaceDumpCells(&surf, cell_dump_a[0..]);

    var full: std_cell.Surface = undefined;
    if (!std_cell.surfaceInit(&full, cell_front_b[0..], cell_back_b[0..],
        @intCast(u16, render.COLS), @intCast(u16, render.ROWS))) return false;
    cell_surface.paintScreen(&full, &b, 0, 0);
    std_cell.surfaceCommit(&full);
    const n2 = std_cell.surfaceDumpCells(&full, cell_dump_b[0..]);
    if (n1 != n2 or !eq(cell_dump_a[0..n1], cell_dump_b[0..n2])) return false;

    std_cell.surfaceInvalidateAll(&surf);
    if (!std_cell.surfaceDiff(&surf, runs[0..], rects[0..], &dmg)) return false;
    if (dmg.changed_cells != surf.back.len) return false;
    if (dmg.run_count != render.ROWS or dmg.rect_count != 1) return false;
    return rects[0].w == render.COLS and rects[0].h == render.ROWS;
}

fn tArtDirtyEqualsFullRender() bool {
    var g: def.GameState = undefined;
    baseFight(&g);
    art.resetFrame();
    _ = renderInto(&g, "", true);
    g.fight.hp = 30;
    g.log_n = 1;
    g.log[0] = def.LogEntry{
        .class = def.LOG_NORMAL, .msg_id = def.MSG_STRIKE, .a = 9, .b = 0,
    };
    const dirty = renderInto(&g, "", false);
    if (!copyDump(art_dirty_buf[0..], dirty)) return false;
    art.resetFrame();
    const full = renderInto(&g, "", true);
    if (full.len != art_dirty_buf.len) return false;
    return eq(art_dirty_buf[0..], full);
}

fn tPageBandEqualsFullRender() bool {
    var sc: render.Screen = undefined;
    render.clear(&sc);
    _ = render_text.put(&sc, 0, 0, "UNDERSANDED  DOCK");
    _ = render_text.put(&sc, 3, 7, "BODY ROW SEVEN");
    _ = render_text.put(&sc, 2, 28, "BOTTOM");
    _ = render_text.put(&sc, 1, 29, "[D]epart  [Q]uit");
    const zbg = assets.ensureBackgroundZone(0) orelse return false;

    if (!renderPageScreenDump(page_a_buf[0..], &sc, zbg)) return false;
    const handle = core.gfxPxOpenMemory(640, 480, core_canvas[0..]) catch return false;
    var sf = core.pxCoreSurface(handle.opaque);
    art.renderPageChrome(&sf, &sc, zbg);
    var job: art.PageJob = undefined;
    art.pageJobBegin(&job, 28, art.PAGE_CHUNK_ROWS);
    while (true) {
        var start: i32 = 0;
        var count: i32 = 0;
        if (!art.pageJobNext(&job, &start, &count)) break;
        art.renderPageBand(&sf, &sc, zbg, start + 1, count);
    }
    if (!copyDump(page_b_buf[0..], core.gfxPxDump(handle))) return false;
    return eq(page_a_buf[0..], page_b_buf[0..]);
}

fn sliceContains(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > hay.len) return false;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        if (eq(hay[i .. i + needle.len], needle)) return true;
    }
    return false;
}

// The window loop must route cell screens through the px page renderer, use the
// resident background only for top-level pages, and drive progressive/dirty
// frames instead of always presenting a full frame.
fn tPagePathSource() bool {
    arena = arena_mod.init(arena_buf[0..]);
    const src = file_mod.readAll(&arena,
        "examples/z98/undersanded/frame_gfx.zig") catch return false;
    if (!sliceContains(src, "art.renderPageChrome(")) return false;
    if (!sliceContains(src, "art.renderPageBand(")) return false;
    if (!sliceContains(src, "art.pageDiffRows(")) return false;
    if (!sliceContains(src, "drawPageManaged")) return false;
    if (!sliceContains(src, "drawPageProgressive")) return false;
    if (!sliceContains(src, "art.isTopLevelPage")) return false;
    if (!sliceContains(src, "assets.ensureBackgroundZone")) return false;
    if (!sliceContains(src, "pollPendingEvent")) return false;
    if (sliceContains(src, "gfx.gfxDrawText(")) return false;
    if (sliceContains(src, "gfx.gfxFillRect(")) return false;
    if (sliceContains(src, "gfx.gfxBeginFrame(")) return false;
    if (!sliceContains(src, "px.gfxPxDamage(")) return false;
    if (!sliceContains(src, "px.gfxPxRestore(")) return false;
    if (!sliceContains(src, "layer.begin(")) return false;
    arena = arena_mod.init(arena_buf[0..]);
    const loop = file_mod.readAll(&arena,
        "examples/z98/undersanded/loop_gfx.zig") catch return false;
    if (!sliceContains(loop, "frame.sceneDraw(")) return false;
    if (!sliceContains(loop, "frame.takePending(")) return false;
    arena = arena_mod.init(arena_buf[0..]);
    const cell_layer_src = file_mod.readAll(&arena,
        "examples/z98/undersanded/cell_layer.zig") catch return false;
    if (!sliceContains(cell_layer_src, "gfx.gfxPresentCells(")) return false;
    if (sliceContains(cell_layer_src, "gfx.gfxDrawText(")) return false;
    if (sliceContains(cell_layer_src, "gfx.gfxFillRect(")) return false;
    arena = arena_mod.init(arena_buf[0..]);
    const cell_surface_src = file_mod.readAll(&arena,
        "examples/z98/undersanded/cell_surface.zig") catch return false;
    if (!sliceContains(cell_surface_src, "std_cell.surfaceClear(")) return false;
    if (!sliceContains(cell_surface_src, "std_cell.surfaceDrawText(")) return false;
    arena = arena_mod.init(arena_buf[0..]);
    const app_src = file_mod.readAll(&arena,
        "examples/z98/undersanded/app.zig") catch return false;
    if (!sliceContains(app_src, "frame.drawSkeletonLine(")) return false;
    if (!sliceContains(app_src, "gfx_px.gfxPxAttach(")) return false;
    if (sliceContains(app_src, "gfx.gfxDrawText(")) return false;
    if (sliceContains(app_src, "gfx.gfxBeginFrame(")) return false;
    if (sliceContains(app_src, "gfx.gfxEndFrame(")) return false;
    return true;
}

// Fight: the first frame is full; a later change uses renderScreen(full=false)
// and reports only dirty rects (not a full-screen present).
fn tFightFirstFullThenDirty() bool {
    var g: def.GameState = undefined;
    baseFight(&g);
    art.resetFrame();
    _ = renderInto(&g, "", true);
    var rs: [art.MAX_PRESENT]art.Rect = undefined;
    var n = art.dirtyRects(rs[0..]);
    if (n != 1 or rs[0].w != 640 or rs[0].h != 480) return false;

    g.fight.hp = 30;
    g.log_n = 1;
    g.log[0] = def.LogEntry{
        .class = def.LOG_NORMAL, .msg_id = def.MSG_STRIKE, .a = 9, .b = 0,
    };
    _ = renderInto(&g, "", false);
    n = art.dirtyRects(rs[0..]);
    if (n <= 0 or n > art.MAX_PRESENT) return false;
    var i: i32 = 0;
    while (i < n) : (i += 1) {
        if (rs[@intCast(usize, i)].w >= 640
            and rs[@intCast(usize, i)].h >= 480) return false;
    }
    return art.areaOf(rs[0..@intCast(usize, n)]) > 0;
}


pub fn main() void {
    _ = assets.load(ASSETS_DIR);
    report("font_glyph_blit_pitch_pad", tFontGlyphBlit());
    report("bar_geometry_zero_half_max", tBarGeometry());
    report("bar_dotted_border_numeric", tBarBorderAndNumeric());
    report("bar_red_zone_dotted_border", tBarRedZoneBorder());
    report("shake_on_subdue_fail", tShakeOnSubdueFail());
    report("speed_hidden_journal_sonar", tSpeedReveal());
    report("stats_condition_visible", tStatsCondition());
    report("stats_phase_visible", tStatsPhase());
    report("notice_keeps_newest_log_line", tNoticeKeepsNewestLog());
    report("tool_status_69_cols_80_safe", tToolStatusWidth());
    report("layout_bands_buttons", tLayoutButtons());
    report("dirty_coalesce_order_overflow", tDirtyCoalesce());
    report("dirty_action_area_bounds", tDirtyActionArea());
    report("tween_equal_samples", tTweenEqualSamples());
    report("msg_line_parity_all_ids", tMsgLineParity());
    report("modal_help_deterministic", tModalHelpDeterministic());
    report("assets_manifest_decode_31a_12v", tAssetsDecode());
    report("background_one_resident_slot", tBackgroundResidency());
    report("assets_missing_fallback_deterministic", tAssetsMissingFallback());
    report("assets_malformed_v_manifest_falls_back", tMalformedVManifestFallsBack());
    report("score_credits_art_deterministic", tScoreCreditsArtDeterministic());
    report("golden_art_fight_640x480", tGolden());
    report("page_dark_panel", tPageDarkPanel());
    report("page_text_preserved", tPageTextPreserved());
    report("page_glyph_run_counters", tPageGlyphRunCounters());
    report("page_checksum_with_without_background", tPageChecksum());
    report("page_checksum_pinned", tPageChecksumPinned());
    report("page_full_screen_background", tPageFullBackground());
    report("page_transparent_shadowed_text", tPageTransparentShadow());
    report("page_dirty_rows", tPageDirtyRows());
    report("page_progressive_job_cancel_restart", tPageProgressiveJob());
    report("page_cancel_policy_truth_table", tPageCancelPolicy());
    report("page_job_ignores_non_game_events", tPageJobIgnoresNonGameEvents());
    report("fight_first_frame_full_then_dirty", tFightFirstFullThenDirty());
    report("cell_surface_full_dump_golden", tCellSurfaceFullDumpGolden());
    report("cell_surface_dirty_full_equiv", tCellSurfaceDirtyFullEquiv());
    report("art_dirty_equals_full_render", tArtDirtyEqualsFullRender());
    report("page_band_equals_full_render", tPageBandEqualsFullRender());
    report("page_path_source_wiring", tPagePathSource());

    if (fails != 0) os.exit(1);
    io.write("art_test PASS\n");
}
