// ui_replay.zig — app-common real-event replay parsing and raw-event mapping.
//
// The kit UI apps replay a fixed 14-field text record per event:
//
//   kind target ch code mods x y button clicks wheel cmd now_ms cols rows
//
// Parsing (kindFromName/parseEvent) and the PAL raw -> UiEvent mapping
// (baseEvent/mapGfxEvent) are shared so Gemini/IRC/print cannot drift. App
// dispatch stays local: each app still owns its replay loop, resize/command
// handling, global shortcuts, and test-only output.

const std_ui = @import("std_ui.zig");
const gfx = @import("std_gfx.zig");
const parse = @import("std_parse.zig");
const std_ui_keys = @import("std_ui_keys.zig");

pub const FIELD_COUNT: usize = 14;


fn eql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

pub fn kindFromName(s: []const u8, dst: *std_ui.UiEventKind) bool {
    if (eql(s, "key")) {
        dst.* = .key;
    } else if (eql(s, "char")) {
        dst.* = .char;
    } else if (eql(s, "mouse_down")) {
        dst.* = .mouse_down;
    } else if (eql(s, "mouse_up")) {
        dst.* = .mouse_up;
    } else if (eql(s, "mouse_move")) {
        dst.* = .mouse_move;
    } else if (eql(s, "wheel")) {
        dst.* = .wheel;
    } else if (eql(s, "focus_in")) {
        dst.* = .focus_in;
    } else if (eql(s, "focus_out")) {
        dst.* = .focus_out;
    } else if (eql(s, "resize")) {
        dst.* = .resize;
    } else if (eql(s, "close")) {
        dst.* = .close;
    } else if (eql(s, "command")) {
        dst.* = .command;
    } else if (eql(s, "timer")) {
        dst.* = .timer;
    } else {
        return false;
    }
    return true;
}

// Parse one whitespace-separated 14-field record. `line` must already have its
// trailing CR/LF removed. Returns false on a short line, unknown kind, or a
// malformed number; `ev` is only written on success.
pub fn parseEvent(line: []const u8, ev: *std_ui.UiEvent) bool {
    var toks: [FIELD_COUNT][]const u8 = undefined;
    var n: usize = 0;
    var p: usize = 0;
    while (p < line.len and n < FIELD_COUNT) {
        while (p < line.len and (line[p] == ' ' or line[p] == '\t')) : (p += 1) {}
        const s = p;
        while (p < line.len and line[p] != ' ' and line[p] != '\t') : (p += 1) {}
        if (s == p) break;
        toks[n] = line[s..p];
        n += 1;
    }
    if (n < FIELD_COUNT) return false;
    var kind: std_ui.UiEventKind = undefined;
    if (!kindFromName(toks[0], &kind)) return false;
    const target = parse.parseUint(toks[1]) orelse return false;
    const chv = parse.parseUint(toks[2]) orelse return false;
    const code = parse.parseUint(toks[3]) orelse return false;
    const mods = parse.parseUint(toks[4]) orelse return false;
    const x = parse.parseInt(toks[5]) orelse return false;
    const y = parse.parseInt(toks[6]) orelse return false;
    const button = parse.parseUint(toks[7]) orelse return false;
    const clicks = parse.parseUint(toks[8]) orelse return false;
    const wheel = parse.parseInt(toks[9]) orelse return false;
    const cmd = parse.parseUint(toks[10]) orelse return false;
    const now_ms = parse.parseUint(toks[11]) orelse return false;
    const cols = parse.parseUint(toks[12]) orelse return false;
    const rows = parse.parseUint(toks[13]) orelse return false;

    ev.* = std_ui.UiEvent{
        .kind = kind,
        .target = @intCast(u16, target),
        .ch = @intCast(u8, chv),
        .code = @intCast(u16, code),
        .mods = @intCast(u8, mods),
        .x = x,
        .y = y,
        .button = @intCast(u8, button),
        .clicks = @intCast(u8, clicks),
        .wheel = wheel,
        .cmd = @intCast(u16, cmd),
        .cols = cols,
        .rows = rows,
        .now_ms = now_ms,
    };
    return true;
}

// Neutral template for a raw event. Only an unmodified printable `key_down`
// becomes `.char`; every other pump event keeps a non-char kind.
pub fn baseEvent(now_ms: u32) std_ui.UiEvent {
    return std_ui.UiEvent{
        .kind = .timer,
        .target = 0,
        .ch = 0,
        .code = 0,
        .mods = 0,
        .x = 0,
        .y = 0,
        .button = 0,
        .clicks = 1,
        .wheel = 0,
        .cols = 100,
        .rows = 40,
        .cmd = 0,
        .now_ms = now_ms,
    };
}

// Raw PAL virtual-key codes -> std_ui key codes. Special keys arrive with the
// VK in `code` (modified Ctrl/Alt chords have ch = 0); Delete is VK_DELETE
// (0x2E) on the wire but std_ui edits match KEY_DELETE (127). Keep the mapping
// in one place so live input and replayed 14-field records cannot drift.
pub fn normalizeEventCode(ev: *std_ui.UiEvent) void {
    if (ev.kind != .key) return;
    ev.code = std_ui_keys.mapRawVk(ev.code);
    if (ev.code == 0x25) {
        ev.code = std_ui.KEY_LEFT;
    } else if (ev.code == 0x27) {
        ev.code = std_ui.KEY_RIGHT;
    } else if (ev.code == 0x26) {
        ev.code = std_ui.KEY_UP;
    } else if (ev.code == 0x28) {
        ev.code = std_ui.KEY_DOWN;
    } else if (ev.code == 0x24) {
        ev.code = std_ui.KEY_HOME;
    } else if (ev.code == 0x23) {
        ev.code = std_ui.KEY_END;
    } else if (ev.code == 0x2E) {
        ev.code = std_ui.KEY_DELETE;
    }
}

pub fn mapGfxEvent(raw: *const gfx.Event, now_ms: u32) std_ui.UiEvent {
    var ev = baseEvent(now_ms);
    ev.ch = raw.ch;
    ev.code = raw.code;
    ev.mods = raw.mods;
    ev.x = @intCast(i32, raw.x);
    ev.y = @intCast(i32, raw.y);
    ev.button = raw.button;
    ev.wheel = raw.wheel;
    ev.cols = raw.cols;
    ev.rows = raw.rows;
    if (raw.kind == .key_down) {
        if (raw.ch >= 32 and raw.ch <= 126) ev.kind = .char else ev.kind = .key;
    } else if (raw.kind == .mouse_down) {
        ev.kind = .mouse_down;
    } else if (raw.kind == .mouse_up) {
        ev.kind = .mouse_up;
    } else if (raw.kind == .mouse_move) {
        ev.kind = .mouse_move;
    } else if (raw.kind == .wheel) {
        ev.kind = .wheel;
    } else if (raw.kind == .resize) {
        ev.kind = .resize;
    } else if (raw.kind == .close) {
        ev.kind = .close;
    } else if (raw.kind == .focus_gained) {
        ev.kind = .focus_in;
    } else if (raw.kind == .focus_lost) {
        ev.kind = .focus_out;
    }
    normalizeEventCode(&ev);
    return ev;
}
