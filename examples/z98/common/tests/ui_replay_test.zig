// ui_replay_test.zig — native gate for the shared event replay parser/mapping
// and the theme/geometry wiring the kit apps use.
//
// Builds against tests/stubs for `std_gfx` (the real module pulls the Win32 PAL
// layer) and asserts: every 14-field record kind parses to the right UiEvent;
// malformed records are rejected; raw pump events map to the same UiEvent the
// apps used to build by hand; and ui_settings (solarized default) plus
// ui_geom.uiGeomFit (floor/ceiling) agree on the persisted grid.

const std = @import("std");
const file_mod = @import("std_file.zig");
const gfx = @import("std_gfx.zig");
const std_ui = @import("std_ui.zig");
const std_ui_keys = @import("std_ui_keys.zig");
const ui_replay = @import("../ui_replay.zig");
const ui_geom = @import("../ui_geom.zig");
const ui_settings = @import("../ui_settings.zig");

const PATH: []const u8 = "t_uireplay.ini";

var g_fail: u32 = 0;

fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) {
        std.io.write(" 1\n");
    } else {
        std.io.write(" 0\n");
        g_fail += 1;
    }
}

fn eql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn isDefault(s: *const ui_settings.Settings) bool {
    return s.theme == .solarized and s.cols == 100 and s.rows == 40;
}

fn checkKind(name: []const u8, line: []const u8, kind: std_ui.UiEventKind) void {
    var ev: std_ui.UiEvent = undefined;
    const ok = ui_replay.parseEvent(line, &ev);
    ck(name, ok and ev.kind == kind);
}

fn rawBase() gfx.Event {
    return gfx.Event{
        .kind = .timer,
        .ch = 0,
        .code = 0,
        .x = 0,
        .y = 0,
        .px = 0,
        .py = 0,
        .button = 0,
        .wheel = 0,
        .cols = 100,
        .rows = 40,
        .mods = 0,
    };
}

fn run() void {
    // --- every record kind round-trips through the shared parser ------------
    checkKind("parse_key", "key 12 0 13 0 0 0 0 0 0 0 0 100 40", .key);
    checkKind("parse_char", "char 12 65 65 0 0 0 0 1 0 0 0 100 40", .char);
    checkKind("parse_mouse_down", "mouse_down 2 0 0 0 5 7 1 2 0 0 11 80 25", .mouse_down);
    checkKind("parse_mouse_up", "mouse_up 2 0 0 0 5 7 1 1 0 0 11 80 25", .mouse_up);
    checkKind("parse_mouse_move", "mouse_move 0 0 0 0 5 7 0 0 0 0 11 80 25", .mouse_move);
    checkKind("parse_wheel", "wheel 0 0 0 0 5 7 0 0 -3 0 11 80 25", .wheel);
    checkKind("parse_focus_in", "focus_in 2 0 0 0 0 0 0 0 0 0 0 100 40", .focus_in);
    checkKind("parse_focus_out", "focus_out 0 0 0 0 0 0 0 0 0 0 0 100 40", .focus_out);
    checkKind("parse_resize", "resize 0 0 0 0 0 0 0 0 0 0 0 80 25", .resize);
    checkKind("parse_close", "close 0 0 0 0 0 0 0 0 0 0 0 100 40", .close);
    checkKind("parse_command", "command 0 0 0 0 0 0 0 0 0 7 0 100 40", .command);
    checkKind("parse_timer", "timer 0 0 0 0 0 0 0 0 0 0 55 100 40", .timer);

    var ev: std_ui.UiEvent = undefined;
    const ok = ui_replay.parseEvent("mouse_down 2 0 0 0 -5 7 1 2 -3 9 11 80 25", &ev);
    ck("parse_fields", ok and ev.target == 2 and ev.x == -5 and ev.y == 7 and
        ev.button == 1 and ev.clicks == 2 and ev.wheel == -3 and ev.cmd == 9 and
        ev.now_ms == 11 and ev.cols == 80 and ev.rows == 25);

    ck("reject_short", !ui_replay.parseEvent("key 1 2", &ev));
    ck("reject_unknown_kind", !ui_replay.parseEvent("bogus 0 0 0 0 0 0 0 0 0 0 0 1 1", &ev));
    ck("reject_bad_number", !ui_replay.parseEvent("key x 0 0 0 0 0 0 0 0 0 0 100 40", &ev));

    // --- raw pump -> UiEvent mapping ---------------------------------------
    const base = ui_replay.baseEvent(42);
    ck("base_timer", base.kind == .timer and base.clicks == 1 and
        base.cols == 100 and base.rows == 40 and base.now_ms == 42);

    var raw = rawBase();
    raw.kind = .key_down;
    raw.ch = 'A';
    raw.code = 65;
    var mapped = ui_replay.mapGfxEvent(&raw, 100);
    ck("map_printable_char", mapped.kind == .char and mapped.ch == 'A' and mapped.code == 65);

    raw = rawBase();
    raw.kind = .key_down;
    raw.ch = 0;
    raw.code = 83;
    raw.mods = std_ui.MOD_CTRL;
    mapped = ui_replay.mapGfxEvent(&raw, 100);
    ck("map_ctrl_key", mapped.kind == .key and mapped.ch == 0 and
        mapped.code == 83 and mapped.mods == std_ui.MOD_CTRL);

    raw = rawBase();
    raw.kind = .key_down;
    raw.ch = 127;
    raw.code = 0x2E;
    mapped = ui_replay.mapGfxEvent(&raw, 100);
    ck("map_delete_key", mapped.kind == .key and mapped.ch == 127 and
        mapped.code == std_ui.KEY_DELETE);

    raw = rawBase();
    raw.kind = .key_down;
    raw.code = 0x21;
    mapped = ui_replay.mapGfxEvent(&raw, 100);
    ck("map_pgup_key", mapped.kind == .key and mapped.code == std_ui_keys.KEY_PGUP);

    raw = rawBase();
    raw.kind = .key_down;
    raw.code = 0x22;
    mapped = ui_replay.mapGfxEvent(&raw, 100);
    ck("map_pgdn_key", mapped.kind == .key and mapped.code == std_ui_keys.KEY_PGDN);

    raw = rawBase();
    raw.kind = .key_down;
    raw.code = 0x2D;
    mapped = ui_replay.mapGfxEvent(&raw, 100);
    ck("map_insert_key", mapped.kind == .key and mapped.code == std_ui_keys.KEY_INSERT);

    raw = rawBase();
    raw.kind = .key_down;
    raw.code = 0x70;
    mapped = ui_replay.mapGfxEvent(&raw, 100);
    ck("map_f1_key", mapped.kind == .key and mapped.code == std_ui_keys.KEY_F1);
    raw = rawBase();
    raw.kind = .key_down;
    raw.code = 0x79;
    mapped = ui_replay.mapGfxEvent(&raw, 100);
    ck("map_f10_key", mapped.kind == .key and mapped.code == std_ui_keys.KEY_F10);

    raw = rawBase();
    raw.kind = .mouse_down;
    raw.x = 3;
    raw.y = 4;
    raw.button = 1;
    mapped = ui_replay.mapGfxEvent(&raw, 100);
    ck("map_mouse", mapped.kind == .mouse_down and mapped.x == 3 and mapped.y == 4 and mapped.button == 1);

    raw = rawBase();
    raw.kind = .mouse_move;
    raw.x = 5;
    raw.y = 6;
    mapped = ui_replay.mapGfxEvent(&raw, 100);
    ck("map_mouse_move", mapped.kind == .mouse_move and mapped.x == 5 and mapped.y == 6);

    raw = rawBase();
    raw.kind = .mouse_up;
    raw.x = 5;
    raw.y = 6;
    raw.button = 1;
    mapped = ui_replay.mapGfxEvent(&raw, 100);
    ck("map_mouse_up", mapped.kind == .mouse_up and mapped.x == 5 and mapped.y == 6 and mapped.button == 1);

    raw = rawBase();
    raw.kind = .wheel;
    raw.wheel = -3;
    mapped = ui_replay.mapGfxEvent(&raw, 100);
    ck("map_wheel", mapped.kind == .wheel and mapped.wheel == -3);

    raw = rawBase();
    raw.kind = .resize;
    raw.cols = 80;
    raw.rows = 25;
    mapped = ui_replay.mapGfxEvent(&raw, 100);
    ck("map_resize", mapped.kind == .resize and mapped.cols == 80 and mapped.rows == 25);

    raw = rawBase();
    raw.kind = .focus_gained;
    mapped = ui_replay.mapGfxEvent(&raw, 100);
    ck("map_focus_in", mapped.kind == .focus_in);
    raw.kind = .focus_lost;
    mapped = ui_replay.mapGfxEvent(&raw, 100);
    ck("map_focus_out", mapped.kind == .focus_out);
    raw.kind = .close;
    mapped = ui_replay.mapGfxEvent(&raw, 100);
    ck("map_close", mapped.kind == .close);

    // --- theme/geometry wiring ---------------------------------------------
    var s: ui_settings.Settings = undefined;
    ck("load_missing_default", !ui_settings.load(PATH, &s) and isDefault(&s));

    var white = ui_settings.Settings{ .theme = .white, .cols = 90, .rows = 30 };
    ck("save_white", ui_settings.save(PATH, &white));
    ck("load_white", ui_settings.load(PATH, &s));
    ck("roundtrip_white", s.theme == .white and s.cols == 90 and s.rows == 30);
    file_mod.remove(PATH) catch {};

    const fit = ui_geom.uiGeomFit(800, 600, 8, 16);
    ck("geom_fit", fit.cols == 100 and fit.rows == 37 and fit.cw == 8 and
        fit.ch == 16 and fit.rem_w == 0 and fit.rem_h == 8);
    // Resolution matrix: 640x480 fits the 80x30 client, 800x600 fits the full
    // 100-column width at 37 rows, and 1024x768 clamps to the 100x40 ceiling.
    const m640 = ui_geom.uiGeomFit(640, 480, 8, 16);
    ck("geom_640x480", m640.cols == 80 and m640.rows == 30 and
        m640.cols * m640.cw <= 640 and m640.rows * m640.ch <= 480);
    const m1024 = ui_geom.uiGeomFit(1024, 768, 8, 16);
    ck("geom_1024x768_clamp", m1024.cols == ui_geom.MAX_COLS and
        m1024.rows == ui_geom.MAX_ROWS);
    const floor = ui_geom.uiGeomFit(200, 100, 8, 16);
    ck("geom_floor", floor.cols == ui_geom.MIN_COLS and floor.rows == ui_geom.MIN_ROWS);
    const ceil = ui_geom.uiGeomFit(4000, 4000, 8, 16);
    ck("geom_ceiling", ceil.cols == ui_geom.MAX_COLS and ceil.rows == ui_geom.MAX_ROWS);
    const clamped = ui_geom.uiGeomFit(120, 50, 1, 1);
    ck("geom_clamped_grid", clamped.cols == 100 and clamped.rows == 40);
    // Startup saved-grid fit: default 100x40 shrinks to the work area, while a
    // smaller persisted grid is honored unchanged.
    const saved640 = ui_geom.uiGeomFitSaved(640, 480, 8, 16, 100, 40);
    ck("saved_640", saved640.cols == 80 and saved640.rows == 30);
    const saved800 = ui_geom.uiGeomFitSaved(800, 600, 8, 16, 100, 40);
    ck("saved_800", saved800.cols == 100 and saved800.rows == 37);
    const saved1024 = ui_geom.uiGeomFitSaved(1024, 768, 8, 16, 100, 40);
    ck("saved_1024", saved1024.cols == 100 and saved1024.rows == 40);
    const kept = ui_geom.uiGeomFitSaved(1024, 768, 8, 16, 90, 30);
    ck("saved_kept", kept.cols == 90 and kept.rows == 30);
}

pub fn main() void {
    run();
    if (g_fail == 0) {
        std.io.write("ui_replay_test ok\n");
        std.os.exit(0);
    }
    std.io.write("ui_replay_test FAIL\n");
    std.os.exit(1);
}
