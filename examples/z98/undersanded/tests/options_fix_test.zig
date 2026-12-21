// options_fix_test.zig — M12 Task 4 review-round coverage.
//
// Native only. Covers Esc-menu Help, configured-digit precedence over 1-4
// aliases, exact colour-blind terminal/art goldens, malformed [options]
// rejection, and all-or-nothing options on a failed load.

@cInclude("<unistd.h>");
@cInclude("<sys/stat.h>");

extern "c" fn mkdir(path: [*]const u8, mode: u32) i32;
extern "c" fn rmdir(path: [*]const u8) i32;

const io = @import("std_io");
const os = @import("std_os");
const arena_mod = @import("std_arena");
const file_mod = @import("std_file");
const def = @import("../def.zig");
const game = @import("../game.zig");
const creatures = @import("../creatures_t1.zig");
const nav = @import("../nav.zig");
const input = @import("../input.zig");
const options = @import("../options.zig");
const persist = @import("../persist.zig");
const save_ux = @import("../save_ux.zig");
const journal = @import("../journal.zig");
const render = @import("../render_term.zig");
const art = @import("../render_art.zig");
const core = @import("std_gfx_px_core.zig");

const TERM_GOLDEN = "examples/z98/undersanded/tests/fixtures/fight_colorblind.golden";
const ART_GOLDEN = "examples/z98/undersanded/tests/fixtures/art_fight_colorblind.golden";
const SAVE = "/tmp/m12t4fix_save.dat";
const OPT_DIR = "/tmp/m12t4fix_opt";
const OPT_CFG = "/tmp/m12t4fix_opt/options.cfg";

var fails: usize = 0;
var file_buf: [256 * 1024]u8 = undefined;
var raw_buf: [32768]u8 = undefined;
var core_canvas: [640 * 480 * 2]u8 = undefined;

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

fn contains(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (hay.len < needle.len) return false;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        if (eq(hay[i .. i + needle.len], needle)) return true;
    }
    return false;
}

fn key(c: u8) input.Key {
    return input.Key{ .ch = c, .code = 0 };
}

fn escKey() input.Key {
    return input.Key{ .ch = input.KEY_ESC, .code = 0 };
}

fn removeIfExists(path: []const u8) void {
    if (file_mod.exists(path)) file_mod.remove(path) catch {};
}

fn ensureDir(path: []const u8) bool {
    var buf: [128]u8 = undefined;
    if (path.len + 1 > buf.len) return false;
    var i: usize = 0;
    while (i < path.len) : (i += 1) buf[i] = path[i];
    buf[path.len] = 0;
    return mkdir(@ptrCast([*]const u8, &buf[0]), 493) == 0;
}

fn optionsCfgExists() bool {
    return file_mod.exists(OPT_CFG);
}

fn clean() void {
    removeIfExists("/tmp/m12t4fix_save.dat");
    removeIfExists("/tmp/m12t4fix_save.dat.rt");
    removeIfExists("/tmp/m12t4fix_save.tmp");
    removeIfExists("/tmp/m12t4fix_save.bak");
    removeIfExists(OPT_CFG);
}

fn fightState(g: *def.GameState) void {
    game.newGame(g);
    game.startFight(g, 0);
    g.exp.active = 1;
    g.exp.zone = 0;
    g.screen = def.SCREEN_FIGHT;
    g.world.phase = 1;
    g.world.money = 123;
    g.fight.hp = 42;
    g.fight.max_hp = 70;
    g.fight.res = 8;
    g.fight.max_res = 10;
    g.fight.hull = 80;
    g.fight.max_hull = 100;
    g.fight.margin_pct = 10;
    g.fight.round = 1;
}

fn tEscMenuHelp() bool {
    options.reset();
    var g: def.GameState = undefined;
    game.newGame(&g);
    g.screen = def.NAV_DOCK;
    var st = nav.initState();
    var it = nav.navIntercept(&g, &st, "/tmp", escKey(), null);
    if (!it.handled or g.screen != def.NAV_ESC_MENU) return false;

    const cycle = g.world.cycle;
    const phase = g.world.phase;
    const fphases = g.world.field_phases;
    const wrng = g.world.rng_state;
    const frng = g.fight.rng_state;
    const from = st.esc_from;
    const pending = st.esc_quit_pending;
    const sel = st.journal_sel;

    it = nav.navIntercept(&g, &st, "/tmp", key('?'), null);
    if (!it.handled or it.quit) return false;
    if (st.help_page != journal.helpPageNumber(def.NAV_ESC_MENU)) return false;
    if (g.screen != def.NAV_ESC_MENU) return false;
    if (g.world.cycle != cycle or g.world.phase != phase) return false;
    if (g.world.field_phases != fphases) return false;
    if (g.world.rng_state != wrng or g.fight.rng_state != frng) return false;
    if (st.esc_from != from or st.esc_quit_pending != pending) return false;
    if (st.journal_sel != sel) return false;

    var sc: render.Screen = undefined;
    var text_buf: [8192]u8 = undefined;
    nav.drawScreen(&g, &st, &sc);
    const text = render.dump(&sc, text_buf[0..]);
    if (!contains(text, "UNDERSANDED  HELP")) return false;

    it = nav.navIntercept(&g, &st, "/tmp", key('x'), null);
    if (!it.handled or st.help_page != nav.HELP_PAGE_NONE) return false;
    if (g.screen != def.NAV_ESC_MENU) return false;

    options.reset();
    if (!options.setKey(options.ACTION_HELP, 'h')) return false;
    g.screen = def.NAV_DOCK;
    it = nav.navIntercept(&g, &st, "/tmp", escKey(), null);
    if (!it.handled or g.screen != def.NAV_ESC_MENU) return false;
    it = nav.navIntercept(&g, &st, "/tmp", key('h'), null);
    if (!it.handled) return false;
    if (st.help_page != journal.helpPageNumber(def.NAV_ESC_MENU)) return false;
    options.reset();
    return true;
}

fn tDigitRebindPrecedence() bool {
    options.reset();
    if (!options.setKey(options.ACTION_RESTRAIN, '1')) return false;
    const r = input.mapKey(def.SCREEN_FIGHT, key('1')) orelse return false;
    if (r.kind != def.ACT_RESTRAIN) return false;

    options.reset();
    if (!options.setKey(options.ACTION_STRIKE, '2')) return false;
    const s = input.mapKey(def.SCREEN_FIGHT, key('2')) orelse return false;
    if (s.kind != def.ACT_STRIKE) return false;

    options.reset();
    const a = input.mapKey(def.SCREEN_FIGHT, key('1')) orelse return false;
    const b = input.mapKey(def.SCREEN_FIGHT, key('2')) orelse return false;
    const c = input.mapKey(def.SCREEN_FIGHT, key('3')) orelse return false;
    const d = input.mapKey(def.SCREEN_FIGHT, key('4')) orelse return false;
    if (a.kind != def.ACT_STRIKE or b.kind != def.ACT_RESTRAIN) return false;
    if (c.kind != def.ACT_EQUIP or d.kind != def.ACT_FLEE) return false;
    return true;
}

fn terminalText(g: *def.GameState, out: []u8) []const u8 {
    var d = creatures.defAt(g.fight.def_index);
    var sc: render.Screen = undefined;
    render.renderFrame(g, &d, &sc);
    return render.dump(&sc, out);
}

fn tTerminalHatchGolden() bool {
    options.reset();
    var g: def.GameState = undefined;
    fightState(&g);
    options.current.colorblind = 1;
    var buf: [8192]u8 = undefined;
    const got = terminalText(&g, buf[0..]);
    var arena = arena_mod.init(file_buf[0..]);
    const want = file_mod.readAll(&arena, TERM_GOLDEN) catch {
        io.write("TERM_GOLDEN_BEGIN\n");
        io.write(got);
        io.write("TERM_GOLDEN_END\n");
        options.reset();
        return false;
    };
    options.reset();
    return eq(got, want);
}

fn fnv(data: []const u8) u32 {
    var h: u32 = 2166136261;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        h = (h ^ @intCast(u32, data[i])) *% 16777619;
    }
    return h;
}

fn tArtHatchGolden() bool {
    options.reset();
    var g: def.GameState = undefined;
    fightState(&g);
    options.current.colorblind = 1;
    const handle = core.gfxPxOpenMemory(640, 480, core_canvas[0..]) catch return false;
    var sf = core.pxCoreSurface(handle.opaque);
    art.resetFrame();
    art.renderScreen(&sf, &g, "", true, art.emptyAssets());
    const got = fnv(core.gfxPxDump(handle));
    options.reset();

    var arena = arena_mod.init(file_buf[0..]);
    const raw = file_mod.readAll(&arena, ART_GOLDEN) catch {
        var tmp: [32]u8 = undefined;
        var n: usize = 0;
        tmp[n] = '0';
        n += 1;
        tmp[n] = 'x';
        n += 1;
        var shift: i32 = 28;
        while (shift >= 0) : (shift -= 4) {
            const nib = (got >> @intCast(u32, shift)) & 0xF;
            tmp[n] = if (nib < 10) @intCast(u8, @intCast(u32, '0') + nib)
                else @intCast(u8, @intCast(u32, 'a') + nib - 10);
            n += 1;
        }
        io.write("ART_GOLDEN_BEGIN\n");
        io.write(tmp[0..n]);
        io.write("\nART_GOLDEN_END\n");
        return false;
    };
    if (raw.len < 3) return false;
    var v: u32 = 0;
    var i: usize = 2;
    while (i < raw.len) : (i += 1) {
        const ch = raw[i];
        var nib: u32 = 0;
        if (ch >= '0' and ch <= '9') {
            nib = @intCast(u32, ch - '0');
        } else if (ch >= 'a' and ch <= 'f') {
            nib = @intCast(u32, ch - 'a') + 10;
        } else if (ch >= 'A' and ch <= 'F') {
            nib = @intCast(u32, ch - 'A') + 10;
        } else if (ch == '\n' or ch == '\r') {
            break;
        } else {
            return false;
        }
        v = v * 16 + nib;
    }
    return v == got;
}

fn findSeq(hay: []const u8, needle: []const u8) ?usize {
    if (needle.len == 0) return 0;
    if (hay.len < needle.len) return null;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        if (eq(hay[i .. i + needle.len], needle)) return i;
    }
    return null;
}

fn copyTo(out: []u8, at: *usize, src: []const u8) bool {
    if (at.* + src.len > out.len) return false;
    var i: usize = 0;
    while (i < src.len) : (i += 1) out[at.* + i] = src[i];
    at.* += src.len;
    return true;
}

fn hexNib(n: u32) u8 {
    if (n < 10) return @intCast(u8, @intCast(u32, '0') + n);
    return @intCast(u8, @intCast(u32, 'a') + n - 10);
}

fn appendHex8(out: []u8, at: *usize, v: u32) bool {
    if (at.* + 8 > out.len) return false;
    var shift: i32 = 28;
    while (shift >= 0) : (shift -= 4) {
        out[at.*] = hexNib((v >> @intCast(u32, shift)) & 0xF);
        at.* += 1;
    }
    return true;
}

fn craft(raw: []const u8, old: []const u8, new: []const u8, out: []u8) ?[]const u8 {
    const idx = findSeq(raw, old) orelse return null;
    const crc = findSeq(raw, "[crc32]\n") orelse return null;
    if (crc < idx) return null;
    var at: usize = 0;
    if (!copyTo(out, &at, raw[0..idx])) return null;
    if (!copyTo(out, &at, new)) return null;
    if (!copyTo(out, &at, raw[idx + old.len .. crc])) return null;
    const hash = persist.crcOf(out[0..at]);
    if (!copyTo(out, &at, "[crc32]\nhash=0x")) return null;
    if (!appendHex8(out, &at, hash)) return null;
    if (!copyTo(out, &at, "\n")) return null;
    return out[0..at];
}

fn rejectOne(raw: []const u8, old: []const u8, new: []const u8) bool {
    var crafted: [32768]u8 = undefined;
    const bytes = craft(raw, old, new, crafted[0..]) orelse return false;
    file_mod.writeAll(SAVE, bytes) catch return false;

    options.reset();
    options.current.volume = 42;
    options.current.colorblind = 1;
    if (!options.setKey(options.ACTION_STRIKE, 'z')) return false;
    var w: def.World = undefined;
    var exp: def.Expedition = undefined;
    var got: ?persist.SaveErr = null;
    persist.saveRead(SAVE, &w, &exp) catch |e| {
        got = e;
    };
    const err = got orelse return false;
    if (err != error.Damaged) return false;
    if (options.current.volume != 42 or options.current.colorblind != 1) return false;
    return options.current.keys[0] == 'z';
}

fn tMalformedOptions() bool {
    clean();
    options.reset();
    var g: def.GameState = undefined;
    game.newGame(&g);
    options.current.volume = 42;
    options.current.colorblind = 1;
    if (!options.setKey(options.ACTION_STRIKE, 'z')) return false;
    persist.saveWrite(SAVE, &g.world, &g.exp) catch return false;
    var storage: [32768]u8 = undefined;
    var arena = arena_mod.init(storage[0..]);
    const raw = file_mod.readAll(&arena, SAVE) catch return false;

    if (!rejectOne(raw, "volume=42", "volume=101")) return false;
    if (!rejectOne(raw, "colorblind=1", "colorblind=2")) return false;
    if (!rejectOne(raw, "keys=122,114,101,102,97,100,99,106,63",
        "keys=122,114,101")) return false;
    if (!rejectOne(raw, "keys=122,114,101,102,97,100,99,106,63",
        "keys=115,115,101,102,97,100,99,106,63")) return false;
    clean();
    options.reset();
    return true;
}

fn tBootOptionsSaveFailureStays() bool {
    _ = ensureDir(OPT_DIR);
    clean();
    options.reset();
    var g: def.GameState = undefined;
    game.newGame(&g);
    // A live fight blocks the save-back, forcing the failure path.
    g.fight.def_index = 0;
    g.fight.outcome = def.OUT_ONGOING;

    var st = nav.initState();
    var msg: [256]u8 = undefined;
    var out = nav.bootKey(&g, &st, OPT_DIR, def.NAV_OPTIONS, escKey(), msg[0..]);
    if (out.screen != def.NAV_OPTIONS) return false;
    if (st.opt_msg_len != save_ux.SAVE_FAILED.len) return false;
    if (!eq(st.opt_msg[0..st.opt_msg_len], save_ux.SAVE_FAILED)) return false;
    return !optionsCfgExists();
}

pub fn main() void {
    clean();
    report("esc_menu_help_overlay_no_nav_or_rng_change", tEscMenuHelp());
    report("configured_digit_rebind_beats_alias", tDigitRebindPrecedence());
    report("colour_blind_terminal_golden", tTerminalHatchGolden());
    report("colour_blind_art_golden", tArtHatchGolden());
    report("malformed_options_damaged_and_all_or_nothing", tMalformedOptions());
    report("boot_options_save_failure_stays", tBootOptionsSaveFailureStays());
    clean();
    if (fails != 0) os.exit(1);
    io.write("options_fix_test PASS\n");
}
