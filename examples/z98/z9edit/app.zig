// app.zig — z9edit production application module: config/theme selection,
// event-step and paint helpers, interactive window startup, and event loop.
//
// Z98 subset only; direct imports (no std barrel). Shared by production
// main.zig and tests/z9edit_harness.zig so both drive the same editor paths.
// The 12 MB arena backs the gap buffer, undo log, ident table, and clipboard
// fallback. The 16 MB gate is compile-only (compile peak RSS); runtime memory
// is not gated.

const gfx = @import("std_gfx.zig");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const buffer = @import("buffer.zig");
const ui = @import("ui.zig");
const io = @import("std_io.zig");
const os = @import("std_os.zig");

@cInclude("<windows.h>");

// The config lives beside the exe (first) or in the CWD. GetModuleFileNameA is
// the Win9x-safe way to find the exe directory; <windows.h> supplies the
// prototype (Z98 emits no extern prototypes).
pub extern "stdcall" fn GetModuleFileNameA(hModule: *void, lpFilename: [*]u8, nSize: u32) u32;

pub const COLS: u32 = 80;
pub const ROWS: u32 = 25;
pub const ARENA_SIZE: usize = 12 * 1024 * 1024;
pub const TITLE_MAX: usize = 200;
const PATH_MAX: usize = 512;

var g_arena_buf: [ARENA_SIZE]u8 = undefined;

fn putBytes(out: []u8, pos_in: usize, s: []const u8) usize {
    var pos = pos_in;
    var i: usize = 0;
    while (i < s.len and pos < out.len) : (i += 1) {
        out[pos] = s[i];
        pos += 1;
    }
    return pos;
}

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}
fn isSpace(c: u8) bool {
    return c == 32 or c == 9 or c == 13 or c == 10;
}

fn eqIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        var ca = a[i];
        var cb = b[i];
        if (ca >= 'A' and ca <= 'Z') ca = @intCast(u8, ca + 32);
        if (cb >= 'A' and cb <= 'Z') cb = @intCast(u8, cb + 32);
        if (ca != cb) return false;
    }
    return true;
}

pub fn themeName(t: gfx.Theme) []const u8 {
    if (t == .solarized) return "solarized";
    if (t == .dark) return "dark";
    return "white";
}

// Parse one config line: 0 = not a theme assignment, 1 = white, 2 = solarized,
// 3 = dark. A recognized theme key with an unknown/malformed value is white.
fn parseThemeLine(line: []const u8) u8 {
    var a: usize = 0;
    var b: usize = line.len;
    while (a < b and isSpace(line[a])) a += 1;
    while (b > a and isSpace(line[b - 1])) b -= 1;
    var eq: usize = a;
    while (eq < b and line[eq] != '=') eq += 1;
    if (eq >= b) return 0;
    var kb = eq;
    while (kb > a and isSpace(line[kb - 1])) kb -= 1;
    if (!eqIgnoreCase(line[a..kb], "theme")) return 0;
    var va = eq + 1;
    var vb = b;
    while (va < vb and isSpace(line[va])) va += 1;
    while (vb > va and isSpace(line[vb - 1])) vb -= 1;
    if (eqIgnoreCase(line[va..vb], "white")) return 1;
    if (eqIgnoreCase(line[va..vb], "solarized")) return 2;
    if (eqIgnoreCase(line[va..vb], "dark")) return 3;
    return 1;
}

fn themeFromCode(c: u8) gfx.Theme {
    if (c == 2) return .solarized;
    if (c == 3) return .dark;
    return .white;
}

fn parseThemeFile(data: []const u8) gfx.Theme {
    var start: usize = 0;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        if (data[i] == '\n') {
            const c = parseThemeLine(data[start..i]);
            if (c != 0) return themeFromCode(c);
            start = i + 1;
        }
    }
    if (start < data.len) {
        const c = parseThemeLine(data[start..data.len]);
        if (c != 0) return themeFromCode(c);
    }
    return .white;
}

// Exe directory with a trailing separator (empty on failure/non-Windows).
fn exeDir(out: []u8) usize {
    if (!@isWindows()) return 0;
    var buf: [PATH_MAX]u8 = undefined;
    const n = GetModuleFileNameA(nullVoid(), &buf[0], PATH_MAX);
    if (n == 0 or n >= PATH_MAX) return 0;
    var i: usize = @intCast(usize, n);
    while (i > 0) {
        i -= 1;
        if (buf[i] == '\\' or buf[i] == '/') {
            var p: usize = 0;
            while (p <= i and p < out.len) : (p += 1) out[p] = buf[p];
            return p;
        }
    }
    return 0;
}

// Read a config path into `out`; false means absent/unreadable.
fn themeFromPath(arena: *arena_mod.Arena, path: []const u8, out: *gfx.Theme) bool {
    if (!file_mod.exists(path)) return false;
    const data = file_mod.readAll(arena, path) catch {
        return false;
    };
    out.* = parseThemeFile(data);
    return true;
}

fn themeFromDir(arena: *arena_mod.Arena, dir: []const u8, name: []const u8, out: *gfx.Theme) bool {
    var pbuf: [PATH_MAX]u8 = undefined;
    var p = putBytes(pbuf[0..], 0, dir);
    p = putBytes(pbuf[0..], p, name);
    return themeFromPath(arena, pbuf[0..p], out);
}

// Search z9edit.ini then z9edit.cfg (exe directory first, then CWD). Missing,
// unreadable, unknown, or malformed -> white.
pub fn readThemeConfig(arena: *arena_mod.Arena) gfx.Theme {
    var t: gfx.Theme = .white;
    var ebuf: [PATH_MAX]u8 = undefined;
    const elen = exeDir(ebuf[0..]);
    if (elen > 0) {
        if (themeFromDir(arena, ebuf[0..elen], "z9edit.ini", &t)) return t;
    }
    if (themeFromPath(arena, "z9edit.ini", &t)) return t;
    if (elen > 0) {
        if (themeFromDir(arena, ebuf[0..elen], "z9edit.cfg", &t)) return t;
    }
    if (themeFromPath(arena, "z9edit.cfg", &t)) return t;
    return .white;
}

pub fn applyConfigTheme(g: *gfx.Gfx, arena: *arena_mod.Arena) void {
    const t = readThemeConfig(arena);
    _ = gfx.gfxSetTheme(g, t);
    io.write("THEME ");
    io.write(themeName(gfx.gfxGetTheme(g)));
    io.write("\n");
}

fn basenameOf(path: []const u8) []const u8 {
    var i: usize = path.len;
    while (i > 0) {
        i -= 1;
        if (path[i] == '/' or path[i] == '\\') return path[i + 1 ..];
    }
    return path;
}

pub fn buildTitle(buf: []u8, path: []const u8) []const u8 {
    var p: usize = 0;
    p = putBytes(buf, p, "z9edit \xe2\x80\x94 ");
    p = putBytes(buf, p, basenameOf(path));
    return buf[0..p];
}

pub fn evBase(kind: gfx.EventKind) gfx.Event {
    return gfx.Event{
        .kind = kind,
        .ch = 0,
        .code = 0,
        .x = 0,
        .y = 0,
        .px = 0,
        .py = 0,
        .button = 0,
        .wheel = 0,
        .cols = 0,
        .rows = 0,
        .mods = 0,
    };
}

pub fn paintFrame(g: *gfx.Gfx, st: *ui.UiState) bool {
    if (!gfx.gfxBeginFrame(g)) return false;
    if (ui.uiNeedsPaint(st)) {
        ui.uiPaint(st) catch {
            _ = gfx.gfxEndFrame(g);
            return false;
        };
    }
    if (!gfx.gfxEndFrame(g)) return false;
    ui.uiPaintDone(st);
    return true;
}

pub fn stepFrame(g: *gfx.Gfx, st: *ui.UiState, ev: *const gfx.Event) bool {
    if (!ui.uiStep(st, ev)) return false;
    return paintFrame(g, st);
}

pub fn feedKey(g: *gfx.Gfx, st: *ui.UiState, code: u16, ch: u8, mods: u8) bool {
    var ev = evBase(.key_down);
    ev.code = code;
    ev.ch = ch;
    ev.mods = mods;
    return stepFrame(g, st, &ev);
}

pub fn feedText(g: *gfx.Gfx, st: *ui.UiState, s: []const u8) bool {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        var ev = evBase(.key_down);
        ev.ch = s[i];
        if (s[i] == '\n') ev.ch = 13;
        if (!stepFrame(g, st, &ev)) return false;
    }
    return true;
}

pub fn feedMouse(g: *gfx.Gfx, st: *ui.UiState, kind: gfx.EventKind, x: u32, y: u32) bool {
    var ev = evBase(kind);
    ev.x = x;
    ev.y = y;
    ev.button = 0;
    return stepFrame(g, st, &ev);
}

pub fn fail(msg: []const u8) void {
    io.write(msg);
    io.write("\n");
    os.exit(1);
}

// GUI-build fatal path: a live window (or a GUI-subsystem process before the
// window opens) gets a MessageBoxA; console builds keep stderr + rc.
fn failGui(msg: []const u8) void {
    gfx.gfxShowError("z9edit", msg);
    os.exit(1);
}

// Distinguish a missing file (create on first save) from a real read error.
// A real error exits before a window opens, so Ctrl+S can never overwrite the
// unreadable path with an empty buffer.
pub fn loadOrNew(arena: *arena_mod.Arena, path: []const u8) ?*buffer.GapBuffer {
    if (file_mod.exists(path)) {
        return buffer.bufLoad(arena, path) catch |e| {
            if (e == error.OutOfMemory) {
                failGui("z9edit: cannot allocate file buffer");
                return null;
            }
            if (e == error.TooLarge) {
                failGui("z9edit: file is too large");
                return null;
            }
            var mb: [512]u8 = undefined;
            var p = putBytes(mb[0..], 0, "z9edit: cannot read ");
            p = putBytes(mb[0..], p, path);
            gfx.gfxShowError("z9edit", mb[0..p]);
            os.exit(1);
            return null;
        };
    }
    return buffer.bufInit(arena, 4096) catch {
        failGui("z9edit: cannot allocate file buffer");
        return null;
    };
}

fn loop(g: *gfx.Gfx, st: *ui.UiState) void {
    var quit = false;
    while (!quit) {
        var ev: gfx.Event = undefined;
        while (gfx.gfxPollEvent(g, &ev)) {
            if (!ui.uiStep(st, &ev)) {
                quit = true;
                break;
            }
        }
        if (quit) break;
        ui.uiIdleTick(st);
        if (!paintFrame(g, st)) {
            // Minimize/0x0 and transient present failures are retried; the
            // session and unsaved text survive.
            io.sleepMs(16);
            continue;
        }
        io.sleepMs(16);
    }
    gfx.gfxClose(g);
}

fn startWindow(arena: *arena_mod.Arena, path: []const u8, b: *buffer.GapBuffer) void {
    var tb: [TITLE_MAX]u8 = undefined;
    const title = buildTitle(tb[0..], path);
    const g = gfx.gfxOpen(title, COLS, ROWS) catch {
        failGui("z9edit: gfxOpen failed");
        return;
    };
    applyConfigTheme(g, arena);
    const st = ui.uiInit(arena, g, b, path) catch {
        gfx.gfxClose(g);
        failGui("z9edit: uiInit failed");
        return;
    };
    loop(g, st);
}

pub fn runInteractive(path: []const u8) void {
    var arena = arena_mod.init(g_arena_buf[0..]);
    const b = loadOrNew(&arena, path) orelse return;
    startWindow(&arena, path, b);
}
