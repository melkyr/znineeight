// options_test.zig — native Linux tests for M12 Task 4 (options + Esc menu).

@cInclude("<unistd.h>");
@cInclude("<sys/stat.h>");

extern "c" fn mkdir(path: [*]const u8, mode: u32) i32;
extern "c" fn rmdir(path: [*]const u8) i32;

const io = @import("std_io");
const os = @import("std_os");
const parse = @import("std_parse");
const arena_mod = @import("std_arena");
const file_mod = @import("std_file");
const def = @import("../def.zig");
const game = @import("../game.zig");
const fight = @import("../fight.zig");
const creatures = @import("../creatures_t1.zig");
const nav = @import("../nav.zig");
const input = @import("../input.zig");
const options = @import("../options.zig");
const persist = @import("../persist.zig");
const save_scan = @import("../save_scan.zig");
const save_ux = @import("../save_ux.zig");
const render = @import("../render_term.zig");
const art = @import("../render_art.zig");
const core = @import("std_gfx_px_core.zig");

const P_NO_VIEWED = "examples/z98/undersanded/tests/fixtures/save_v2_no_journal_viewed.sav";
const AUDIO_SRC = "examples/z98/undersanded/audio.zig";

var fails: usize = 0;
var prefix_buf: [128]u8 = undefined;
var prefix: []const u8 = prefix_buf[0..0];
var file_buf: [256 * 1024]u8 = undefined;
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
fn copyInto(out: []u8, at: *usize, text: []const u8) void {
    var i: usize = 0;
    while (i < text.len and at.* < out.len) : (i += 1) {
        out[at.*] = text[i];
        at.* += 1;
    }
}
fn initPrefix() void {
    var at: usize = 0;
    copyInto(prefix_buf[0..], &at, "/tmp/m12t4_opt_");
    var digits_buf: [16]u8 = undefined;
    const digits = parse.itoa(digits_buf[0..], os.getpid());
    copyInto(prefix_buf[0..], &at, digits);
    prefix = prefix_buf[0..at];
}
fn filePath(name: []const u8, out: []u8) []const u8 {
    var at: usize = 0;
    copyInto(out, &at, prefix);
    copyInto(out, &at, "/");
    copyInto(out, &at, name);
    return out[0..at];
}
fn ensureDir(path: []const u8) bool {
    var buf: [256]u8 = undefined;
    if (path.len + 1 > buf.len) return false;
    var i: usize = 0;
    while (i < path.len) : (i += 1) buf[i] = path[i];
    buf[path.len] = 0;
    return mkdir(@ptrCast([*]const u8, &buf[0]), 493) == 0;
}
fn removeDir(path: []const u8) void {
    var buf: [256]u8 = undefined;
    if (path.len + 1 > buf.len) return;
    var i: usize = 0;
    while (i < path.len) : (i += 1) buf[i] = path[i];
    buf[path.len] = 0;
    _ = rmdir(@ptrCast([*]const u8, &buf[0]));
}
fn removeIfExists(path: []const u8) void {
    if (file_mod.exists(path)) file_mod.remove(path) catch {};
}
fn cleanAll() void {
    var buf: [256]u8 = undefined;
    removeIfExists(filePath("save0.dat", buf[0..]));
    removeIfExists(filePath("save1.dat", buf[0..]));
    removeIfExists(filePath("save.tmp", buf[0..]));
    removeIfExists(filePath("save.bak", buf[0..]));
    removeIfExists(filePath("options.cfg", buf[0..]));
}
fn readInto(path: []const u8, storage: []u8) []const u8 {
    var arena = arena_mod.init(storage);
    return file_mod.readAll(&arena, path) catch storage[0..0];
}
fn key(c: u8) input.Key {
    return input.Key{ .ch = c, .code = 0 };
}
fn escKey() input.Key {
    return input.Key{ .ch = input.KEY_ESC, .code = 0 };
}
fn tDefaults() bool {
    options.reset();
    const d = options.defaults();
    if (d.volume != 100 or d.colorblind != 0) return false;
    if (d.keys[0] != 's' or d.keys[1] != 'r' or d.keys[2] != 'e') return false;
    if (d.keys[3] != 'f' or d.keys[4] != 'a' or d.keys[5] != 'd') return false;
    if (d.keys[6] != 'c' or d.keys[7] != 'j' or d.keys[8] != '?') return false;
    if (options.current.volume != 100) return false;
    if (options.current.colorblind != 0) return false;
    if (save_scan.SAVE_VERSION != 2) return false;
    if (save_scan.SEC_OPTIONS != 6) return false;
    if (options.KEY_COUNT != 9) return false;
    return true;
}
fn tNewGameResetsOptions() bool {
    options.reset();
    options.current.volume = 3;
    options.current.colorblind = 1;
    options.current.keys[0] = 'z';
    var g: def.GameState = undefined;
    game.newGame(&g);
    return options.current.volume == 100 and options.current.colorblind == 0
        and options.current.keys[0] == 's';
}
fn tRoundTrip() bool {
    cleanAll();
    options.reset();
    var g: def.GameState = undefined;
    game.newGame(&g);
    g.world.cycle = 7;
    g.world.phase = 1;
    g.world.money = 42;
    const ep = &g.exp;
    ep.active = 1;
    ep.zone = 2;
    ep.fight_index = 1;
    ep.seed = 0x00ABCDEF;
    ep.hold_n = 2;
    ep.hold[1] = 5;

    options.current.volume = 30;
    options.current.colorblind = 1;
    if (!options.setKey(options.ACTION_STRIKE, 'z')) return false;

    var b0: [256]u8 = undefined;
    const path = filePath("save0.dat", b0[0..]);
    persist.saveWrite(path, &g.world, &g.exp) catch return false;

    var storage: [32768]u8 = undefined;
    const raw = readInto(path, storage[0..]);
    if (!contains(raw, "version=2\n")) return false;
    if (!contains(raw, "data_version=2\n")) return false;
    if (!contains(raw, "[options]\n")) return false;
    if (!contains(raw, "volume=30\n")) return false;
    if (!contains(raw, "keys=122,114,101,102,97,100,99,106,63\n")) return false;
    if (!contains(raw, "colorblind=1\n")) return false;

    options.reset();
    var w: def.World = undefined;
    var exp: def.Expedition = undefined;
    persist.saveRead(path, &w, &exp) catch return false;
    if (options.current.volume != 30) return false;
    if (options.current.colorblind != 1) return false;
    if (options.current.keys[0] != 'z') return false;
    if (w.cycle != 7 or w.money != 42) return false;
    if (exp.active != 1 or exp.zone != 2 or exp.seed != 0x00ABCDEF) return false;
    return exp.hold_n == 2 and exp.hold[1] == 5;
}
fn tAbsentOptionsUsesDefaults() bool {
    options.reset();
    options.current.volume = 9;
    options.current.colorblind = 1;
    options.current.keys[0] = 'z';
    var w: def.World = undefined;
    var exp: def.Expedition = undefined;
    persist.saveRead(P_NO_VIEWED, &w, &exp) catch return false;
    if (options.current.volume != 100) return false;
    if (options.current.colorblind != 0) return false;
    return options.current.keys[0] == 's';
}
fn tRebindValidation() bool {
    options.reset();
    if (!options.setKey(options.ACTION_STRIKE, 'x')) return false;
    if (options.current.keys[0] != 'x') return false;
    if (!options.keyMatches(options.ACTION_STRIKE, 'X')) return false;

    if (options.setKey(options.ACTION_RESTRAIN, 'x')) return false;
    if (options.current.keys[1] != 'r') return false;
    if (options.setKey(options.ACTION_RESTRAIN, 'X')) return false;
    if (options.setKey(options.ACTION_RESTRAIN, '?')) return false;
    if (options.setKey(options.ACTION_RESTRAIN, 1)) return false;
    if (options.setKey(options.ACTION_RESTRAIN, 13)) return false;
    if (options.setKey(9, 'q')) return false;
    if (!options.setKey(options.ACTION_HELP, '?')) return false;
    return options.current.keys[8] == '?';
}
fn tSlotWriterRoutesSave1() bool {
    cleanAll();
    var b1: [256]u8 = undefined;
    const save1 = filePath("save1.dat", b1[0..]);
    if (!options.writeSaveSlot(prefix, 1)) return false;
    if (save_ux.readSaveSlot(prefix) != 1) return false;

    options.reset();
    var g: def.GameState = undefined;
    game.newGame(&g);
    g.world.cycle = 12;
    g.world.money = 34;
    const out = save_ux.saveTo(&g, prefix);
    if (!out.ok) return false;
    if (!eq(out.text, "Saved to slot 1.")) return false;
    if (!file_mod.exists(save1)) return false;

    var w: def.World = undefined;
    var exp: def.Expedition = undefined;
    persist.saveRead(save1, &w, &exp) catch return false;
    return w.cycle == 12 and w.money == 34;
}
fn tTempLoadSavePreservesWorldExp() bool {
    cleanAll();
    options.reset();
    var g: def.GameState = undefined;
    game.newGame(&g);
    g.world.cycle = 9;
    g.world.money = 77;
    g.exp.active = 1;
    g.exp.zone = 3;
    g.exp.fight_index = 2;
    g.exp.seed = 0x12345678;
    options.current.volume = 55;
    options.current.colorblind = 1;
    if (!options.setKey(options.ACTION_JOURNAL, 'k')) return false;

    const first = save_ux.saveToSlot(&g, prefix, 0);
    if (!first.ok) return false;

    options.reset();
    var loaded: def.GameState = undefined;
    game.newGame(&loaded);
    save_ux.loadSlot(&loaded, prefix, 0) catch return false;
    if (loaded.world.cycle != 9 or loaded.world.money != 77) return false;
    if (loaded.exp.active != 1 or loaded.exp.zone != 3) return false;
    if (loaded.exp.seed != 0x12345678) return false;
    if (options.current.volume != 55 or options.current.colorblind != 1) return false;
    if (options.current.keys[options.ACTION_JOURNAL] != 'k') return false;

    const world_cycle = loaded.world.cycle;
    const world_money = loaded.world.money;
    options.current.volume = 15;
    options.current.colorblind = 0;
    if (!options.setKey(options.ACTION_JOURNAL, 'j')) return false;
    const second = save_ux.saveToSlot(&loaded, prefix, 0);
    if (!second.ok) return false;

    var again: def.GameState = undefined;
    game.newGame(&again);
    save_ux.loadSlot(&again, prefix, 0) catch return false;
    if (again.world.cycle != world_cycle or again.world.money != world_money) return false;
    if (again.exp.active != 1 or again.exp.zone != 3) return false;
    if (again.exp.seed != 0x12345678) return false;
    if (options.current.volume != 15 or options.current.colorblind != 0) return false;
    return options.current.keys[options.ACTION_JOURNAL] == 'j';
}
fn tVolumeAppliedAfterAudioOpen() bool {
    var arena = arena_mod.init(file_buf[0..]);
    const src = file_mod.readAll(&arena, AUDIO_SRC) catch return false;
    if (contains(src, "audioSetVolume(100)")) return false;
    if (!contains(src, "std_audio.audioSetVolume(options.current.volume)")) return false;
    const open_at = indexOf(src, "audioOpen(");
    const vol_at = indexOf(src, "audioSetVolume(options.current.volume)");
    const load_at = indexOf(src, "loadCue(exe_dir, \"ambient.wav\")");
    if (open_at < 0 or vol_at < 0 or load_at < 0) return false;
    if (!(open_at < vol_at and vol_at < load_at)) return false;
    return contains(src, "g_volume_applied != options.current.volume");
}
fn indexOf(hay: []const u8, needle: []const u8) i32 {
    if (needle.len == 0) return 0;
    if (hay.len < needle.len) return -1;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        if (eq(hay[i .. i + needle.len], needle)) return @intCast(i32, i);
    }
    return -1;
}
fn tEscMenuActions() bool {
    cleanAll();
    options.reset();
    if (!nav.screenAllowed(def.NAV_OPTIONS)) return false;
    if (!nav.screenAllowed(def.NAV_ESC_MENU)) return false;
    var g: def.GameState = undefined;
    game.newGame(&g);
    g.screen = def.NAV_DOCK;
    var st = nav.initState();

    var it = nav.navIntercept(&g, &st, prefix, escKey(), null);
    if (!it.handled or it.quit) return false;
    if (g.screen != def.NAV_ESC_MENU) return false;

    it = nav.navIntercept(&g, &st, prefix, key('j'), null);
    if (!it.handled) return false;
    if (g.screen != def.NAV_JOURNAL) return false;
    const back = nav.navStep(&g, &st, escKey());
    if (back != def.NAV_DOCK) return false;
    if (st.esc_from != nav.ESC_FROM_NONE) return false;

    it = nav.navIntercept(&g, &st, prefix, escKey(), null);
    it = nav.navIntercept(&g, &st, prefix, key('m'), null);
    if (!it.handled) return false;
    if (g.screen != def.NAV_MAP) return false;

    game.newGame(&g);
    game.startFight(&g, 0);
    g.exp.active = 1;
    g.exp.zone = 0;
    g.screen = def.SCREEN_FIGHT;
    st = nav.initState();
    it = nav.navIntercept(&g, &st, prefix, escKey(), null);
    if (!it.handled) return false;
    if (g.screen != def.NAV_ESC_MENU) return false;

    var sc: render.Screen = undefined;
    var sc_buf: [8192]u8 = undefined;
    nav.drawScreen(&g, &st, &sc);
    const esc_text = render.dump(&sc, sc_buf[0..]);
    if (!contains(esc_text, "UNDERSANDED  ESC MENU")) return false;
    if (contains(esc_text, "UNDERSANDED  FIGHT")) return false;

    it = nav.navIntercept(&g, &st, prefix, key('m'), null);
    if (!it.handled or !contains(it.msg, "unavailable during a fight")) return false;
    if (g.screen != def.NAV_ESC_MENU) return false;

    it = nav.navIntercept(&g, &st, prefix, key('s'), null);
    if (!it.handled) return false;
    if (!contains(it.msg, "Cannot save during a fight.")) return false;
    if (g.screen != def.NAV_ESC_MENU) return false;

    it = nav.navIntercept(&g, &st, prefix, escKey(), null);
    if (!it.handled) return false;
    if (g.screen != def.SCREEN_FIGHT) return false;
    return true;
}
fn tEscMenuSaveAndQuit() bool {
    cleanAll();
    options.reset();
    var b0: [256]u8 = undefined;
    const save0 = filePath("save0.dat", b0[0..]);

    var g: def.GameState = undefined;
    game.newGame(&g);
    g.screen = def.NAV_DOCK;
    g.world.cycle = 21;
    var st = nav.initState();
    _ = nav.navIntercept(&g, &st, prefix, escKey(), null);
    var it = nav.navIntercept(&g, &st, prefix, key('s'), null);
    if (!it.handled or it.quit) return false;
    if (!eq(it.msg, "Saved to slot 0.")) return false;
    if (!file_mod.exists(save0)) return false;

    it = nav.navIntercept(&g, &st, prefix, key('q'), null);
    if (!it.handled or it.quit) return false;
    if (!eq(it.msg, save_ux.QUIT_PROMPT)) return false;
    it = nav.navIntercept(&g, &st, prefix, key('n'), null);
    if (!it.handled or !it.quit) return false;

    removeIfExists(save0);
    g.screen = def.NAV_DOCK;
    st = nav.initState();
    _ = nav.navIntercept(&g, &st, prefix, escKey(), null);
    _ = nav.navIntercept(&g, &st, prefix, key('q'), null);
    it = nav.navIntercept(&g, &st, prefix, key('y'), null);
    if (!it.handled or !it.quit) return false;
    return file_mod.exists(save0);
}
fn tPendingBlocksEscMenu() bool {
    options.reset();
    var g: def.GameState = undefined;
    game.newGame(&g);
    g.exp.active = 1;
    g.exp.zone = 1;
    g.fight.def_index = 0;
    g.fight.outcome = def.OUT_SUBDUE;
    g.screen = def.NAV_SETTLE;
    var st = nav.initState();
    const it = nav.navIntercept(&g, &st, prefix, escKey(), null);
    if (it.handled) return false;
    const next = nav.navStep(&g, &st, escKey());
    if (next != def.NAV_SETTLE) return false;
    return g.screen == def.NAV_SETTLE;
}
fn tHatchTerminal() bool {
    options.reset();
    var g: def.GameState = undefined;
    game.newGame(&g);
    game.startFight(&g, 0);
    var d = creatures.defAt(0);
    var sc: render.Screen = undefined;
    var b1: [8192]u8 = undefined;
    options.current.colorblind = 0;
    render.renderFrame(&g, &d, &sc);
    const off = render.dump(&sc, b1[0..]);

    var b2: [8192]u8 = undefined;
    options.current.colorblind = 1;
    render.renderFrame(&g, &d, &sc);
    const on = render.dump(&sc, b2[0..]);
    options.reset();
    if (eq(off, on)) return false;
    return contains(on, "/");
}
fn fnv(data: []const u8) u32 {
    var h: u32 = 2166136261;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        h = (h ^ @intCast(u32, data[i])) *% 16777619;
    }
    return h;
}
fn renderArtHash(g: *def.GameState) u32 {
    const handle = core.gfxPxOpenMemory(640, 480, core_canvas[0..]) catch return 0;
    var sf = core.pxCoreSurface(handle.opaque);
    art.resetFrame();
    art.renderScreen(&sf, g, "", true, art.emptyAssets());
    return fnv(core.gfxPxDump(handle));
}
fn tHatchArt() bool {
    options.reset();
    var g: def.GameState = undefined;
    game.newGame(&g);
    game.startFight(&g, 0);
    g.exp.active = 1;
    g.exp.zone = 0;
    g.screen = def.SCREEN_FIGHT;
    g.fight.hp = 42;
    g.fight.max_hp = 70;
    options.current.colorblind = 0;
    const off = renderArtHash(&g);
    options.current.colorblind = 1;
    const on = renderArtHash(&g);
    options.reset();
    if (off == 0 or on == 0) return false;
    return off != on;
}
fn tDumpOptionsAndEsc() bool {
    options.reset();
    var sc: render.Screen = undefined;
    var buf: [8192]u8 = undefined;
    render.renderOptions(0, 0, 0, "", &sc);
    const opt = render.dump(&sc, buf[0..]);
    if (!contains(opt, "UNDERSANDED  OPTIONS")) return false;
    if (!contains(opt, "Volume:")) return false;
    if (!contains(opt, "Save slot:")) return false;
    if (!contains(opt, "Colour-blind:")) return false;
    if (!contains(opt, "Strike")) return false;
    if (!contains(opt, "Help")) return false;
    if (!contains(opt, "[Esc] Save and back")) return false;

    render.renderEscMenu("", false, "", &sc);
    const esc = render.dump(&sc, buf[0..]);
    if (!contains(esc, "UNDERSANDED  ESC MENU")) return false;
    if (!contains(esc, "[J]ournal")) return false;
    if (!contains(esc, "[M]ap")) return false;
    if (!contains(esc, "[S]ave")) return false;
    if (!contains(esc, "[Q]uit")) return false;
    if (!contains(esc, "[Esc] Back")) return false;
    return true;
}
fn tMenuAvailability() bool {
    var sc: render.Screen = undefined;
    var b1: [8192]u8 = undefined;
    render.renderMenuState(false, &sc);
    const no_save = render.dump(&sc, b1[0..]);
    if (!contains(no_save, "[O]ptions (no save)")) return false;

    var b2: [8192]u8 = undefined;
    render.renderMenuState(true, &sc);
    const with_save = render.dump(&sc, b2[0..]);
    if (!contains(with_save, "[O]ptions")) return false;
    if (contains(with_save, "(no save)")) return false;

    var b3: [8192]u8 = undefined;
    render.renderMenu(&sc);
    const legacy = render.dump(&sc, b3[0..]);
    if (!contains(legacy, "[O]ptions")) return false;
    return !contains(legacy, "unavailable");
}
fn tBootOptionsEntry() bool {
    cleanAll();
    options.reset();
    var b0: [256]u8 = undefined;
    const save0 = filePath("save0.dat", b0[0..]);
    var g: def.GameState = undefined;

    var st = nav.initState();
    var msg: [256]u8 = undefined;
    var out = nav.bootKey(&g, &st, prefix, def.NAV_MENU, key('o'), msg[0..]);
    if (out.screen != def.NAV_MENU) return false;

    var seed: def.GameState = undefined;
    game.newGame(&seed);
    seed.world.cycle = 44;
    seed.world.money = 88;
    options.current.volume = 40;
    options.current.colorblind = 1;
    const saved = save_ux.saveToSlot(&seed, prefix, 0);
    if (!saved.ok) return false;
    if (!file_mod.exists(save0)) return false;

    options.reset();
    st = nav.initState();
    out = nav.bootKey(&g, &st, prefix, def.NAV_MENU, key('o'), msg[0..]);
    if (out.screen != def.NAV_OPTIONS) return false;
    if (g.world.cycle != 44 or g.world.money != 88) return false;
    if (options.current.volume != 40 or options.current.colorblind != 1) return false;
    if (st.opt_slot != 0) return false;

    out = nav.bootKey(&g, &st, prefix, def.NAV_OPTIONS, key('='), msg[0..]);
    if (out.screen != def.NAV_OPTIONS) return false;
    if (options.current.volume != 50) return false;
    out = nav.bootKey(&g, &st, prefix, def.NAV_OPTIONS, key('c'), msg[0..]);
    if (out.screen != def.NAV_OPTIONS) return false;
    if (options.current.colorblind != 0) return false;

    out = nav.bootKey(&g, &st, prefix, def.NAV_OPTIONS, key('1'), msg[0..]);
    if (st.opt_rebind != 1) return false;
    out = nav.bootKey(&g, &st, prefix, def.NAV_OPTIONS, key('r'), msg[0..]);
    if (st.opt_rebind != 0) return false;
    if (options.current.keys[0] != 's') return false;
    if (st.opt_msg_len == 0) return false;

    out = nav.bootKey(&g, &st, prefix, def.NAV_OPTIONS, key('2'), msg[0..]);
    if (st.opt_rebind != 2) return false;
    out = nav.bootKey(&g, &st, prefix, def.NAV_OPTIONS, key('x'), msg[0..]);
    if (st.opt_rebind != 0) return false;
    if (options.current.keys[1] != 'x') return false;

    out = nav.bootKey(&g, &st, prefix, def.NAV_OPTIONS, key('t'), msg[0..]);
    if (st.opt_slot != 1) return false;
    out = nav.bootKey(&g, &st, prefix, def.NAV_OPTIONS, escKey(), msg[0..]);
    if (out.screen != def.NAV_MENU) return false;
    if (save_ux.readSaveSlot(prefix) != 1) return false;

    var b1: [256]u8 = undefined;
    const save1 = filePath("save1.dat", b1[0..]);
    if (!file_mod.exists(save1)) return false;

    var w: def.World = undefined;
    var exp: def.Expedition = undefined;
    persist.saveRead(save1, &w, &exp) catch return false;
    return w.cycle == 44 and w.money == 88;
}

pub fn main() void {
    initPrefix();
    _ = ensureDir(prefix);
    cleanAll();

    report("defaults", tDefaults());
    report("new_game_resets_options", tNewGameResetsOptions());
    report("options_section_round_trip", tRoundTrip());
    report("absent_options_use_defaults", tAbsentOptionsUsesDefaults());
    report("rebind_collision_unknown_nonprintable", tRebindValidation());
    report("options_cfg_save_slot_routes_save1", tSlotWriterRoutesSave1());
    report("temp_load_save_preserves_world_exp", tTempLoadSavePreservesWorldExp());
    report("volume_applied_after_audio_open", tVolumeAppliedAfterAudioOpen());
    report("esc_menu_actions_and_block_reasons", tEscMenuActions());
    report("esc_menu_save_and_quit", tEscMenuSaveAndQuit());
    report("pending_settle_blocks_esc_menu", tPendingBlocksEscMenu());
    report("colour_blind_terminal_hatch", tHatchTerminal());
    report("colour_blind_art_hatch", tHatchArt());
    report("dump_grid_options_and_esc", tDumpOptionsAndEsc());
    report("menu_options_availability", tMenuAvailability());
    report("boot_options_temp_load_edit_save", tBootOptionsEntry());

    cleanAll();
    removeDir(prefix);
    if (fails != 0) os.exit(1);
    io.write("options_test PASS\n");
}
