// z9edit_harness.zig — z9edit test harness executable.
//
// Owns all test modes and test flag dispatch/usage. Imports the production
// modules (app.zig, ui.zig, buffer.zig, ...) so the harness exercises the same
// editor/UI/config/event-step paths as the production binary.

const gfx = @import("std_gfx.zig");
const std_cell = @import("std_cell.zig");
const std_present = @import("std_present.zig");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const buffer = @import("../buffer.zig");
const ui = @import("../ui.zig");
const io = @import("std_io.zig");
const os = @import("std_os.zig");
const common_cli = @import("../../common/cli.zig");
const metrics = @import("../../common/present_metrics.zig");
const time_mod = @import("std_time.zig");
const app = @import("../app.zig");

var test_arena_buf: [app.ARENA_SIZE]u8 = undefined;
var pt_cells_a: [4200]u8 = undefined;
var pt_tokens_a: [8400]u8 = undefined;
var pt_cells_b: [4200]u8 = undefined;
var pt_tokens_b: [8400]u8 = undefined;

const BENCH_GRID_MAX: usize = 80 * 25 + 25 + 2;
const Z9EDIT_BENCH_HASH_TYPING: u32 = 3066521168;
const Z9EDIT_BENCH_HASH_SCROLL: u32 = 1911787146;
const SCROLL_SEED_LINE: []const u8 =
    "bench scroll line 0123456789abcdefghijklmnopqrstuvwxyz\n";
const BENCH_FIXTURES = [_][]const u8{
    "fixtures/edit_smoke.z98",
    "edit_smoke.z98",
    "examples/z98/z9edit/tests/fixtures/edit_smoke.z98",
};

fn runSmoke(in_path: []const u8, out_path: []const u8) void {
    var arena = arena_mod.init(test_arena_buf[0..]);
    const b = buffer.bufLoad(&arena, in_path) catch {
        app.fail("z9edit: cannot read smoke input");
        return;
    };
    var tb: [app.TITLE_MAX]u8 = undefined;
    const title = app.buildTitle(tb[0..], in_path);
    const g = gfx.gfxOpen(title, app.COLS, app.ROWS) catch {
        app.fail("z9edit: gfxOpen failed");
        return;
    };
    app.applyConfigTheme(g, &arena);
    const st = ui.uiInit(&arena, g, b, in_path) catch {
        gfx.gfxClose(g);
        app.fail("z9edit: uiInit failed");
        return;
    };
    ui.uiSetSavePath(st, out_path);

    if (!app.paintFrame(g, st)) {
        gfx.gfxClose(g);
        app.fail("z9edit: initial paint failed");
        return;
    }
    io.write("READY\n");
    // Keep presenting frames before the scripted sequence so the Xvfb/Wine
    // screenshot sees a live window (windowed DDraw needs a few presents).
    var hold: u32 = 0;
    while (hold < 12) : (hold += 1) {
        if (!app.paintFrame(g, st)) return;
        io.sleepMs(100);
    }

    // click-to-cursor at line 2, col 0 (gutter is 2 cells for this fixture)
    if (!app.feedMouse(g, st, .mouse_down, 2, 2)) return;
    if (!app.feedMouse(g, st, .mouse_up, 2, 2)) return;
    // End of line, then type a new declarations/comment/number line.
    if (!app.feedKey(g, st, 0x23, 0, 0)) return;
    if (!app.feedText(g, st, "\n    const tmp = error[3000]; // note 7")) return;

    // drag-select "const" on the new line (cols 4..9), delete, undo.
    if (!app.feedMouse(g, st, .mouse_down, 6, 3)) return;
    if (!app.feedMouse(g, st, .mouse_move, 11, 3)) return;
    if (!app.feedMouse(g, st, .mouse_up, 11, 3)) return;
    if (!app.feedKey(g, st, 0x2E, 127, 0)) return;
    if (!app.feedKey(g, st, 0, 'z', 2)) return;

    // Shift+arrows extend select, clipboard copy/cut/paste round-trip.
    if (!app.feedMouse(g, st, .mouse_down, 6, 3)) return;
    if (!app.feedMouse(g, st, .mouse_up, 6, 3)) return;
    var k: usize = 0;
    while (k < 5) : (k += 1) {
        if (!app.feedKey(g, st, 0x27, 0, 1)) return;
    }
    if (!app.feedKey(g, st, 0, 'c', 2)) return;
    if (!app.feedKey(g, st, 0, 'x', 2)) return;
    if (!app.feedKey(g, st, 0, 'v', 2)) return;

    // select-all + type-over replaces the whole buffer; undo twice restores.
    if (!app.feedKey(g, st, 0, 'a', 2)) return;
    if (!app.feedKey(g, st, 0, 'X', 0)) return;
    if (!app.feedKey(g, st, 0, 'z', 2)) return;
    if (!app.feedKey(g, st, 0, 'z', 2)) return;

    // save to <out>, then quit.
    if (!app.feedKey(g, st, 0, 's', 2)) return;
    _ = app.feedKey(g, st, 0, 'q', 2);

    io.sleepMs(200);
    gfx.gfxClose(g);
}

fn liveLoop(g: *gfx.Gfx, st: *ui.UiState) void {
    var quit = false;
    var frames: u32 = 0;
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
        if (!app.paintFrame(g, st)) {
            io.sleepMs(16);
            continue;
        }
        frames += 1;
        if (frames == 20) {
            _ = gfx.gfxTestMinimize(g);
            io.write("LIVE minimize\n");
        }
        if (frames == 40) {
            _ = gfx.gfxTestRestore(g);
            io.write("LIVE restore\n");
        }
        if (frames == 60) {
            _ = gfx.gfxTestClose(g);
            io.write("LIVE close\n");
        }
        io.sleepMs(16);
    }
    io.write("LIVE OK\n");
    gfx.gfxClose(g);
}

fn runLiveSmoke(path: []const u8) void {
    var arena = arena_mod.init(test_arena_buf[0..]);
    const b = app.loadOrNew(&arena, path) orelse return;
    var tb: [app.TITLE_MAX]u8 = undefined;
    const title = app.buildTitle(tb[0..], path);
    const g = gfx.gfxOpen(title, app.COLS, app.ROWS) catch {
        app.fail("z9edit: gfxOpen failed");
        return;
    };
    app.applyConfigTheme(g, &arena);
    const st = ui.uiInit(&arena, g, b, path) catch {
        gfx.gfxClose(g);
        app.fail("z9edit: uiInit failed");
        return;
    };
    // Direct C1 regression: a 0x0/minimized client is a successful no-op.
    _ = gfx.gfxTestMinimize(g);
    if (!app.paintFrame(g, st)) {
        gfx.gfxClose(g);
        app.fail("z9edit: minimized frame was not a no-op");
        return;
    }
    _ = gfx.gfxTestRestore(g);
    io.write("READY\n");
    liveLoop(g, st);
}

fn runWheelTest() void {
    var arena = arena_mod.init(test_arena_buf[0..]);
    const b = buffer.bufInit(&arena, 64) catch {
        app.fail("z9edit: wheel-test buffer init failed");
        return;
    };
    var line: []const u8 = "line\n";
    var i: usize = 0;
    while (i < 40) : (i += 1) {
        buffer.bufInsert(b, buffer.bufLen(b), line) catch {
            app.fail("z9edit: wheel-test insert failed");
            return;
        };
    }
    const g = gfx.gfxOpenMemory(80, 10) catch {
        app.fail("z9edit: wheel-test gfxOpenMemory failed");
        return;
    };
    const st = ui.uiInit(&arena, g, b, "wheel-test") catch {
        gfx.gfxClose(g);
        app.fail("z9edit: wheel-test uiInit failed");
        return;
    };
    var ev = app.evBase(.wheel);
    ev.wheel = -3;
    _ = ui.uiStep(st, &ev);
    if (ui.uiTestScroll(st) != 3) {
        gfx.gfxClose(g);
        io.write("WHEELTEST FAIL (negative did not scroll down)\n");
        os.exit(1);
        return;
    }
    ev.wheel = 3;
    _ = ui.uiStep(st, &ev);
    if (ui.uiTestScroll(st) != 0) {
        gfx.gfxClose(g);
        io.write("WHEELTEST FAIL (positive did not scroll up)\n");
        os.exit(1);
        return;
    }
    ev.wheel = 3;
    _ = ui.uiStep(st, &ev);
    if (ui.uiTestScroll(st) != 0) {
        gfx.gfxClose(g);
        io.write("WHEELTEST FAIL (scroll did not clamp at 0)\n");
        os.exit(1);
        return;
    }
    ev.wheel = -3;
    _ = ui.uiStep(st, &ev);
    if (ui.uiTestScroll(st) != 3) {
        gfx.gfxClose(g);
        io.write("WHEELTEST FAIL (negative increment)\n");
        os.exit(1);
        return;
    }
    gfx.gfxClose(g);
    io.write("WHEELTEST OK\n");
}

fn runKeyTest() void {
    const g = gfx.gfxOpen("z9edit keytest", app.COLS, app.ROWS) catch {
        app.fail("z9edit: keytest gfxOpen failed");
        return;
    };
    if (!gfx.gfxTestKey(g, 0x2E)) {
        gfx.gfxClose(g);
        app.fail("z9edit: keytest PostMessage failed");
        return;
    }
    var got = false;
    var spins: usize = 0;
    while (spins < 200 and !got) : (spins += 1) {
        var ev: gfx.Event = undefined;
        while (gfx.gfxPollEvent(g, &ev)) {
            if (ev.kind == .key_down and ev.code == 0x2E and ev.ch == 127) got = true;
        }
        if (!got) io.sleepMs(10);
    }
    gfx.gfxClose(g);
    if (got) {
        io.write("KEYTEST OK\n");
    } else {
        io.write("KEYTEST FAIL (VK_DELETE did not map to ch=127)\n");
        os.exit(1);
    }
}

fn bufEquals(b: *buffer.GapBuffer, s: []const u8) bool {
    if (buffer.bufLen(b) != s.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (buffer.bufByteAt(b, i) != s[i]) return false;
    }
    return true;
}

fn stepCtrlCode(st: *ui.UiState, vk: u16) bool {
    var ev = app.evBase(.key_down);
    ev.code = vk;
    ev.mods = 2;
    return ui.uiStep(st, &ev);
}

fn stepCtrlCh(st: *ui.UiState, c: u8) bool {
    var ev = app.evBase(.key_down);
    ev.ch = c;
    ev.mods = 2;
    return ui.uiStep(st, &ev);
}

fn stepPlainKey(st: *ui.UiState, code: u16, ch: u8) bool {
    var ev = app.evBase(.key_down);
    ev.code = code;
    ev.ch = ch;
    return ui.uiStep(st, &ev);
}

fn ctrlFail(msg: []const u8) void {
    io.write("CTRLTEST FAIL ");
    io.write(msg);
    io.write("\n");
    os.exit(1);
}

// Windows/Wine evidence for the raw-chord -> Ctrl-command path. The shared PAL
// delivers Ctrl/Alt with ch=0 and the virtual key in code, so drive each
// shortcut through the same uiStep the live pump uses and assert its effect.
fn runCtrlTest() void {
    var arena = arena_mod.init(test_arena_buf[0..]);
    const b = buffer.bufInit(&arena, 64) catch {
        app.fail("z9edit: ctrl-test buffer init failed");
        return;
    };
    buffer.bufInsert(b, 0, "abc") catch {
        app.fail("z9edit: ctrl-test insert failed");
        return;
    };
    const g = gfx.gfxOpenMemory(80, 25) catch {
        app.fail("z9edit: ctrl-test gfxOpenMemory failed");
        return;
    };
    const st = ui.uiInit(&arena, g, b, "ctrl-test") catch {
        gfx.gfxClose(g);
        app.fail("z9edit: ctrl-test uiInit failed");
        return;
    };
    ui.uiSetSavePath(st, "ctrltest.out");
    _ = file_mod.remove("ctrltest.out") catch {};

    // Code-path frames (ch=0, mods=Ctrl): A C V Z A X Z S.
    if (!stepCtrlCode(st, 0x41)) ctrlFail("Ctrl+A step");
    if (!stepCtrlCode(st, 0x43)) ctrlFail("Ctrl+C step");
    if (!stepPlainKey(st, 0x24, 0)) ctrlFail("Home step");
    if (!stepPlainKey(st, 0x2E, 127)) ctrlFail("Delete step");
    if (!bufEquals(b, "bc")) ctrlFail("Ctrl+C/Home/Delete changed the wrong range");
    if (!stepCtrlCode(st, 0x56)) ctrlFail("Ctrl+V step");
    if (!bufEquals(b, "abcbc")) ctrlFail("Ctrl+C then Ctrl+V did not paste the copy");
    if (!stepCtrlCode(st, 0x5A)) ctrlFail("Ctrl+Z step");
    if (!bufEquals(b, "bc")) ctrlFail("Ctrl+Z did not undo the paste");
    if (!stepCtrlCode(st, 0x41)) ctrlFail("Ctrl+A reselect step");
    if (!stepCtrlCode(st, 0x58)) ctrlFail("Ctrl+X step");
    if (!bufEquals(b, "")) ctrlFail("Ctrl+A then Ctrl+X did not cut");
    if (!stepCtrlCode(st, 0x5A)) ctrlFail("Ctrl+Z undo cut step");
    if (!bufEquals(b, "bc")) ctrlFail("Ctrl+Z did not undo the cut");
    if (!stepCtrlCode(st, 0x53)) ctrlFail("Ctrl+S step");
    if (!file_mod.exists("ctrltest.out")) ctrlFail("Ctrl+S did not write ctrltest.out");
    const saved = file_mod.readAll(&arena, "ctrltest.out") catch {
        ctrlFail("Ctrl+S output unreadable");
        return;
    };
    if (!common_cli.eq(saved, "bc")) ctrlFail("Ctrl+S saved unexpected bytes");

    // Injected-ch frames (the smoke path) must still work.
    if (!stepCtrlCh(st, 'a')) ctrlFail("injected Ctrl+A step");
    if (!stepCtrlCh(st, 'x')) ctrlFail("injected Ctrl+X step");
    if (!bufEquals(b, "")) ctrlFail("injected Ctrl+A/X did not cut");
    if (!stepCtrlCh(st, 'z')) ctrlFail("injected Ctrl+Z step");
    if (!bufEquals(b, "bc")) ctrlFail("injected Ctrl+Z did not undo");

    // Ctrl+Q is the quit command: uiStep must report false.
    if (stepCtrlCode(st, 0x51)) ctrlFail("Ctrl+Q did not request quit");
    gfx.gfxClose(g);
    io.write("CTRLTEST OK\n");
}

fn runClipTest() void {
    var arena = arena_mod.init(test_arena_buf[0..]);
    const g = gfx.gfxOpen("z9edit cliptest", app.COLS, app.ROWS) catch {
        app.fail("z9edit: cliptest gfxOpen failed");
        return;
    };
    if (!gfx.gfxClipboardSet(g, "a\nb\n")) {
        gfx.gfxClose(g);
        app.fail("z9edit: cliptest clipboardSet failed");
        return;
    }
    const expected: []const u8 = "a\r\nb\r\n";
    var ok = false;
    if (gfx.gfxClipboardGet(g, &arena)) |got| {
        ok = true;
        if (got.len != expected.len) {
            ok = false;
        } else {
            var i: usize = 0;
            while (i < expected.len) : (i += 1) {
                if (got[i] != expected[i]) ok = false;
            }
        }
    }
    gfx.gfxClose(g);
    if (ok) {
        io.write("CLIPTEST OK\n");
    } else {
        io.write("CLIPTEST FAIL (CF_TEXT was not CRLF)\n");
        os.exit(1);
    }
}

// Headless theme evidence: config selection, memory-mode safety, and the F2
// cycle through uiStep (no window/atlas in memory mode).
fn runThemeTest() void {
    var arena = arena_mod.init(test_arena_buf[0..]);
    const cfg = app.readThemeConfig(&arena);
    io.write("THEME initial ");
    io.write(app.themeName(cfg));
    io.write("\n");
    const g = gfx.gfxOpenMemory(80, 25) catch {
        app.fail("z9edit: theme-test gfxOpenMemory failed");
        return;
    };
    if (!gfx.gfxSetTheme(g, cfg)) {
        gfx.gfxClose(g);
        app.fail("z9edit: theme-test gfxSetTheme failed");
        return;
    }
    io.write("THEME memory ");
    io.write(app.themeName(gfx.gfxGetTheme(g)));
    io.write("\n");
    const b = buffer.bufInit(&arena, 64) catch {
        gfx.gfxClose(g);
        app.fail("z9edit: theme-test buffer init failed");
        return;
    };
    const st = ui.uiInit(&arena, g, b, "theme-test") catch {
        gfx.gfxClose(g);
        app.fail("z9edit: theme-test uiInit failed");
        return;
    };
    var k: usize = 0;
    while (k < 4) : (k += 1) {
        var ev = app.evBase(.key_down);
        ev.code = 0x71;
        _ = ui.uiStep(st, &ev);
        io.write("THEME cycle ");
        io.write(app.themeName(gfx.gfxGetTheme(g)));
        io.write("\n");
    }
    gfx.gfxClose(g);
    io.write("THEMETEST OK\n");
}

// Paint-only capture path for the per-theme pixel assertions. It opens a real
// window, selects the config theme, puts the caret on line 2 col 6 and selects
// line 2 cols 1..5, then holds the frame so the tier can sample known cells.
fn runThemePaint(in_path: []const u8) void {
    var arena = arena_mod.init(test_arena_buf[0..]);
    const b = buffer.bufLoad(&arena, in_path) catch {
        app.fail("z9edit: cannot read theme-paint input");
        return;
    };
    var tb: [app.TITLE_MAX]u8 = undefined;
    const title = app.buildTitle(tb[0..], in_path);
    const g = gfx.gfxOpen(title, app.COLS, app.ROWS) catch {
        app.fail("z9edit: theme-paint gfxOpen failed");
        return;
    };
    app.applyConfigTheme(g, &arena);
    const st = ui.uiInit(&arena, g, b, in_path) catch {
        gfx.gfxClose(g);
        app.fail("z9edit: theme-paint uiInit failed");
        return;
    };
    if (!app.paintFrame(g, st)) {
        gfx.gfxClose(g);
        app.fail("z9edit: theme-paint initial paint failed");
        return;
    }
    if (!app.feedMouse(g, st, .mouse_down, 2, 1)) return;
    if (!app.feedMouse(g, st, .mouse_up, 2, 1)) return;
    var k: usize = 0;
    while (k < 5) : (k += 1) {
        if (!app.feedKey(g, st, 0x27, 0, 1)) return;
    }
    if (!app.paintFrame(g, st)) return;
    io.write("READY\n");
    var hold: u32 = 0;
    while (hold < 40) : (hold += 1) {
        // Test-only hold: pump the real window so the X map is processed and
        // explicitly present the held frame before the tier's screenshot. The
        // normal app loop does neither of these extra steps.
        var ev: gfx.Event = undefined;
        while (gfx.gfxPollEvent(g, &ev)) {}
        gfx.gfxRequestPresent(g);
        if (!app.paintFrame(g, st)) return;
        io.sleepMs(100);
    }
    gfx.gfxClose(g);
}

// Idle-repaint evidence: type a new declaration, paint it while the ident cache
// still lacks the name, then run the real event loop for long enough that the
// 2 s idle rebuild fires. The tier screenshots line 1 before and after; only a
// repaint after the rebuild changes the new name from fg to the decl color.
fn runIdleTest(in_path: []const u8) void {
    var arena = arena_mod.init(test_arena_buf[0..]);
    const b = buffer.bufLoad(&arena, in_path) catch {
        app.fail("z9edit: cannot read idle-test input");
        return;
    };
    var tb: [app.TITLE_MAX]u8 = undefined;
    const title = app.buildTitle(tb[0..], in_path);
    const g = gfx.gfxOpen(title, app.COLS, app.ROWS) catch {
        app.fail("z9edit: idle-test gfxOpen failed");
        return;
    };
    app.applyConfigTheme(g, &arena);
    const st = ui.uiInit(&arena, g, b, in_path) catch {
        gfx.gfxClose(g);
        app.fail("z9edit: idle-test uiInit failed");
        return;
    };
    if (!app.paintFrame(g, st)) {
        gfx.gfxClose(g);
        app.fail("z9edit: idle-test initial paint failed");
        return;
    }
    if (!app.feedText(g, st, "const zzidle = 1\n")) return;
    if (!app.paintFrame(g, st)) return;
    io.write("READY\n");
    var hold: u32 = 0;
    while (hold < 70) : (hold += 1) {
        var ev: gfx.Event = undefined;
        while (gfx.gfxPollEvent(g, &ev)) {
            if (!ui.uiStep(st, &ev)) {
                gfx.gfxClose(g);
                return;
            }
        }
        ui.uiIdleTick(st);
        if (!app.paintFrame(g, st)) return;
        io.sleepMs(100);
    }
    gfx.gfxClose(g);
}

fn presentFail(msg: []const u8) noreturn {
    io.write("PRESENTTEST FAIL ");
    io.write(msg);
    io.write("\n");
    os.exit(1);
    while (true) {}
}

fn presentOk(name: []const u8) void {
    io.write("PRESENTTEST ok ");
    io.write(name);
    io.write("\n");
}

fn presentLoad(arena: *arena_mod.Arena) *buffer.GapBuffer {
    const fixture = benchFindFixture("");
    const b = buffer.bufLoad(arena, fixture) catch {
        presentFail("cannot read fixture");
        return undefined;
    };
    var ln: u32 = 0;
    while (ln < 60) : (ln += 1) {
        buffer.bufInsert(b, buffer.bufLen(b), SCROLL_SEED_LINE) catch {
            presentFail("cannot seed scroll lines");
            return undefined;
        };
    }
    return b;
}

fn presentSame(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn presentDump(st: *ui.UiState, cells: []u8, tokens: []u8, nc: *usize, nt: *usize) void {
    const surf = ui.uiTestSurface(st);
    nc.* = std_cell.surfaceDumpCells(surf, cells);
    nt.* = std_cell.surfaceDumpTokens(surf, tokens);
}

fn runPresentTest() void {
    const total: u32 = app.COLS * app.ROWS;

    var arena = arena_mod.init(test_arena_buf[0..]);
    const b = presentLoad(&arena);
    const g = gfx.gfxOpenMemory(app.COLS, app.ROWS) catch {
        presentFail("gfxOpenMemory failed");
        return;
    };
    _ = gfx.gfxSetTheme(g, .white);
    const st = ui.uiInit(&arena, g, b, "present-test") catch {
        gfx.gfxClose(g);
        presentFail("uiInit failed");
        return;
    };
    if (!app.paintFrame(g, st)) presentFail("initial paint failed");
    var s: std_present.PresenterStats = undefined;
    gfx.gfxPresenterStats(g, &s);
    if (s.presents != 1 or s.forced_presents != 1 or s.changed_cells != total) {
        presentFail("initial paint was not a forced full present");
    }
    presentOk("initial_forced_full");

    gfx.gfxTestWorkReset(g);
    var ev = app.evBase(.mouse_move);
    ev.x = 10;
    ev.y = 5;
    if (!ui.uiStep(st, &ev)) presentFail("mouse move step failed");
    if (ui.uiNeedsPaint(st)) presentFail("non-drag mouse move marked dirty");
    if (!app.paintFrame(g, st)) presentFail("mouse move frame failed");
    gfx.gfxPresenterStats(g, &s);
    if (s.presents != 0 or s.changed_cells != 0) {
        presentFail("non-drag mouse move presented/changed cells");
    }
    presentOk("mouse_move_zero");

    gfx.gfxTestWorkReset(g);
    ev = app.evBase(.key_down);
    ev.code = 0x24;
    if (!ui.uiStep(st, &ev)) presentFail("no-op Home step failed");
    if (ui.uiNeedsPaint(st)) presentFail("no-op key marked dirty");
    if (!app.paintFrame(g, st)) presentFail("no-op key frame failed");
    gfx.gfxPresenterStats(g, &s);
    if (s.presents != 0 or s.changed_cells != 0) {
        presentFail("no-op key presented/changed cells");
    }
    presentOk("noop_key_zero");

    ev = app.evBase(.key_down);
    ev.code = 0x23;
    if (!ui.uiStep(st, &ev)) presentFail("End step failed");
    if (!app.paintFrame(g, st)) presentFail("End frame failed");
    gfx.gfxTestWorkReset(g);
    ev = app.evBase(.key_down);
    ev.ch = 'x';
    if (!ui.uiStep(st, &ev)) presentFail("keystroke step failed");
    if (!ui.uiNeedsPaint(st)) presentFail("keystroke did not dirty");
    if (!app.paintFrame(g, st)) presentFail("keystroke frame failed");
    gfx.gfxPresenterStats(g, &s);
    if (s.presents != 1 or s.changed_cells == 0 or s.changed_cells > 20) {
        io.write("PRESENTTEST keystroke changed_cells=");
        io.printInt(@intCast(i32, s.changed_cells));
        io.write("\n");
        presentFail("keystroke changed-cell bound exceeded");
    }
    presentOk("keystroke_le_20");

    gfx.gfxTestWorkReset(g);
    ev = app.evBase(.key_down);
    ev.code = 0x71;
    if (!ui.uiStep(st, &ev)) presentFail("F2 step failed");
    if (!ui.uiNeedsPaint(st)) presentFail("theme cycle did not dirty");
    if (!app.paintFrame(g, st)) presentFail("theme frame failed");
    gfx.gfxPresenterStats(g, &s);
    if (gfx.gfxGetTheme(g) != .solarized or s.forced_presents != 1 or
        s.changed_cells != total)
    {
        presentFail("theme cycle did not force full presentation");
    }
    presentOk("theme_force_all");

    const cap_before = ui.uiTestCellCap(st);
    const used_before = arena.used;
    if (cap_before != 200 * 100) presentFail("surface capacity is not fixed max");
    const grow_cols = [_]u32{ 90, 120, 160, 200 };
    const grow_rows = [_]u32{ 28, 40, 60, 100 };
    var gi: usize = 0;
    while (gi < grow_cols.len) : (gi += 1) {
        const gc = grow_cols[gi];
        const gr = grow_rows[gi];
        gfx.gfxTestWorkReset(g);
        if (!gfx.gfxTestResize(g, gc, gr)) presentFail("memory resize failed");
        ev = app.evBase(.resize);
        ev.cols = gc;
        ev.rows = gr;
        if (!ui.uiStep(st, &ev)) presentFail("resize step failed");
        if (!app.paintFrame(g, st)) presentFail("resize frame failed");
        gfx.gfxPresenterStats(g, &s);
        if (s.forced_presents != 1 or s.changed_cells != gc * gr) {
            presentFail("resize did not force full presentation");
        }
    }
    if (ui.uiTestCellCap(st) != cap_before or arena.used != used_before) {
        presentFail("repeated grow resizes churned arena/surface capacity");
    }
    presentOk("resize_force_all");
    presentOk("resize_repeated_grow_bounded");
    gfx.gfxClose(g);

    // Scroll optimized path vs a fresh full first paint at the same scroll.
    arena_mod.reset(&arena);
    const sb = presentLoad(&arena);
    const sg = gfx.gfxOpenMemory(app.COLS, app.ROWS) catch {
        presentFail("scroll gfx open failed");
        return;
    };
    _ = gfx.gfxSetTheme(sg, .white);
    const sst = ui.uiInit(&arena, sg, sb, "present-scroll") catch {
        gfx.gfxClose(sg);
        presentFail("scroll uiInit failed");
        return;
    };
    if (!app.paintFrame(sg, sst)) presentFail("scroll prime failed");
    gfx.gfxTestWorkReset(sg);
    ev = app.evBase(.wheel);
    ev.wheel = -3;
    if (!ui.uiStep(sst, &ev)) presentFail("scroll wheel step failed");
    if (ui.uiTestScroll(sst) != 3) presentFail("scroll target mismatch");
    if (!app.paintFrame(sg, sst)) presentFail("scroll frame failed");
    gfx.gfxPresenterStats(sg, &s);
    if (s.scroll_calls == 0 or s.scroll_ok == 0 or s.presents == 0 or
        s.changed_cells == 0 or s.changed_cells >= total)
    {
        presentFail("scroll path stats unexpected");
    }
    var nca: usize = 0;
    var nta: usize = 0;
    presentDump(sst, pt_cells_a[0..], pt_tokens_a[0..], &nca, &nta);
    gfx.gfxClose(sg);

    arena_mod.reset(&arena);
    const rb = presentLoad(&arena);
    const rg = gfx.gfxOpenMemory(app.COLS, app.ROWS) catch {
        presentFail("reference gfx open failed");
        return;
    };
    _ = gfx.gfxSetTheme(rg, .white);
    const rst = ui.uiInit(&arena, rg, rb, "present-scroll-ref") catch {
        gfx.gfxClose(rg);
        presentFail("reference uiInit failed");
        return;
    };
    ev = app.evBase(.wheel);
    ev.wheel = -3;
    if (!ui.uiStep(rst, &ev)) presentFail("reference wheel step failed");
    if (ui.uiTestScroll(rst) != 3) presentFail("reference scroll mismatch");
    if (!app.paintFrame(rg, rst)) presentFail("reference paint failed");
    var ncb: usize = 0;
    var ntb: usize = 0;
    presentDump(rst, pt_cells_b[0..], pt_tokens_b[0..], &ncb, &ntb);
    gfx.gfxClose(rg);
    if (!presentSame(pt_cells_a[0..nca], pt_cells_b[0..ncb]) or
        !presentSame(pt_tokens_a[0..nta], pt_tokens_b[0..ntb]))
    {
        presentFail("scroll result differs from full repaint");
    }
    presentOk("scroll_full_equiv");
    io.write("PRESENTTEST OK\n");
}

const BenchOpts = struct {
    mode: []const u8,
    scenario: []const u8,
    frames: u32,
    windowed: bool,
    verify: bool,
    presenter: []const u8,
    hardware: []const u8,
    fixture: []const u8,
};

fn benchFail(msg: []const u8) noreturn {
    io.write("z9edit_harness: ");
    io.write(msg);
    io.write("\n");
    os.exit(2);
    while (true) {}
}

fn benchPresenterValid(s: []const u8) bool {
    return common_cli.eq(s, "auto") or common_cli.eq(s, "gdi") or
        common_cli.eq(s, "glyph") or common_cli.eq(s, "memory") or
        common_cli.eq(s, "d3d7");
}

fn benchFindFixture(given: []const u8) []const u8 {
    if (given.len != 0) return given;
    var i: usize = 0;
    while (i < BENCH_FIXTURES.len) : (i += 1) {
        if (file_mod.exists(BENCH_FIXTURES[i])) return BENCH_FIXTURES[i];
    }
    app.fail("z9edit_harness: bench fixture edit_smoke.z98 not found");
    return "";
}

fn benchCopyGrid(dst: *[BENCH_GRID_MAX]u8, src: []const u8) usize {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

fn benchDiff(prev: []const u8, cur: []const u8, cells: *u32, runs: *u32) void {
    var p: usize = 0;
    var c: usize = 0;
    while (p < prev.len or c < cur.len) {
        var pe = p;
        while (pe < prev.len and prev[pe] != '\n') : (pe += 1) {}
        var ce = c;
        while (ce < cur.len and cur[ce] != '\n') : (ce += 1) {}
        const alen = pe - p;
        const blen = ce - c;
        var maxlen = alen;
        if (blen > maxlen) maxlen = blen;
        var in_run = false;
        var i: usize = 0;
        while (i < maxlen) : (i += 1) {
            var ca: u8 = ' ';
            var cb: u8 = ' ';
            if (i < alen) ca = prev[p + i];
            if (i < blen) cb = cur[c + i];
            if (ca != cb) {
                cells.* += 1;
                if (!in_run) {
                    runs.* += 1;
                    in_run = true;
                }
            } else {
                in_run = false;
            }
        }
        if (pe < prev.len) {
            p = pe + 1;
        } else {
            p = prev.len;
        }
        if (ce < cur.len) {
            c = ce + 1;
        } else {
            c = cur.len;
        }
    }
}

fn benchWriteHash(v: u32) void {
    if (v == 0) {
        io.write("0");
        return;
    }
    var tmp: [12]u8 = undefined;
    var n: usize = 0;
    var x: u32 = v;
    while (x > 0) : (x = x / 10) {
        tmp[n] = @intCast(u8, 48 + (x % 10));
        n += 1;
    }
    var out: [12]u8 = undefined;
    var i: usize = 0;
    while (i < n) : (i += 1) out[i] = tmp[n - 1 - i];
    io.write(out[0..n]);
}

fn benchScenarioFail(g: *gfx.Gfx, msg: []const u8) bool {
    gfx.gfxClose(g);
    io.write("z9edit_harness: ");
    io.write(msg);
    io.write("\n");
    return false;
}

fn benchPaintFrame(g: *gfx.Gfx, st: *ui.UiState,
    paint_us: *u64, present_us: *u64, freq: u64, painted: *bool) bool {
    _ = g;
    painted.* = false;
    if (ui.uiNeedsPaint(st)) {
        const t2 = time_mod.highRes();
        ui.uiPaint(st) catch {
            return false;
        };
        const t3 = time_mod.highRes();
        paint_us.* += metrics.ticksToUs(t3 - t2, freq);
        painted.* = true;
    }
    const tp0 = time_mod.highRes();
    if (!ui.uiPresent(st)) return false;
    const tp1 = time_mod.highRes();
    present_us.* += metrics.ticksToUs(tp1 - tp0, freq);
    ui.uiPaintDone(st);
    return true;
}

fn benchRunScenario(sc: metrics.Scenario, opt: *const BenchOpts,
    out: *metrics.Sample) bool {
    var arena = arena_mod.init(test_arena_buf[0..]);
    const fixture = benchFindFixture(opt.fixture);
    const b = buffer.bufLoad(&arena, fixture) catch {
        app.fail("z9edit_harness: cannot read bench fixture");
        return false;
    };
    if (sc == .cell_scroll) {
        var ln: u32 = 0;
        while (ln < 80) : (ln += 1) {
            buffer.bufInsert(b, buffer.bufLen(b), SCROLL_SEED_LINE) catch {
                app.fail("z9edit_harness: bench scroll seed failed");
                return false;
            };
        }
    }
    var g: *gfx.Gfx = undefined;
    if (opt.windowed) {
        g = gfx.gfxOpen("z9edit bench", app.COLS, app.ROWS) catch {
            app.fail("z9edit_harness: bench gfxOpen failed");
            return false;
        };
    } else {
        g = gfx.gfxOpenMemory(app.COLS, app.ROWS) catch {
            app.fail("z9edit_harness: bench gfxOpenMemory failed");
            return false;
        };
    }
    _ = gfx.gfxSetTheme(g, .white);
    const st = ui.uiInit(&arena, g, b, fixture) catch {
        gfx.gfxClose(g);
        app.fail("z9edit_harness: bench uiInit failed");
        return false;
    };
    const mem_bytes: u64 = @intCast(u64, arena.used);
    if (sc == .cell_typing) {
        if (!app.feedKey(g, st, 0x23, 0, 0)) {
            return benchScenarioFail(g, "bench typing-end setup failed");
        }
    } else {
        if (!app.paintFrame(g, st)) {
            return benchScenarioFail(g, "bench prime paint failed");
        }
    }

    var prev_buf: [BENCH_GRID_MAX]u8 = undefined;
    var prev_len = benchCopyGrid(&prev_buf, gfx.gfxDumpGrid(g));
    const initial_hash = metrics.hashBytes(prev_buf[0..prev_len]);
    gfx.gfxTestWorkReset(g);

    var presenter: []const u8 = "memory";
    var fallback = false;
    if (opt.windowed) {
        const pst = gfx.gfxNativeState(g);
        if (@ptrToInt(pst.primary) != 0) {
            presenter = "glyph";
            fallback = false;
        } else {
            presenter = "gdi";
            fallback = true;
        }
    }
    var sample = metrics.Sample{
        .mode = opt.mode,
        .scenario = metrics.scenarioName(sc),
        .app = "z9edit",
        .hardware = opt.hardware,
        .presenter = presenter,
        .fallback = fallback,
        .cells = 0,
        .runs = 0,
        .presents = 0,
        .skips = 0,
        .glyph_blits = 0,
        .glyph_hits = 0,
        .glyph_misses = 0,
        .fills = 0,
        .scroll_us = 0,
        .paint_us = 0,
        .present_us = 0,
        .total_us = 0,
        .mem_bytes = mem_bytes,
    };
    const freq = time_mod.highResFreq();
    const total_start = time_mod.highRes();
    var paint_us: u64 = 0;
    var present_us: u64 = 0;
    var scroll_us: u64 = 0;
    var lcells: u32 = 0;
    var lruns: u32 = 0;
    var lpresents: u32 = 0;
    var lskips: u32 = 0;
    var lfills: u32 = 0;

    var f: u32 = 0;
    while (f < opt.frames) : (f += 1) {
        var step_ok = true;
        const te0 = time_mod.highRes();
        if (sc == .cell_typing) {
            var ev = app.evBase(.key_down);
            ev.ch = metrics.typingChar(f);
            step_ok = ui.uiStep(st, &ev);
        } else if (sc == .cell_mouse_move) {
            var mx: u32 = 0;
            var my: u32 = 0;
            metrics.mouseMoveCell(f, &mx, &my);
            var ev = app.evBase(.mouse_move);
            ev.x = mx;
            ev.y = my;
            step_ok = ui.uiStep(st, &ev);
        } else if (sc == .cell_scroll) {
            var ev = app.evBase(.wheel);
            ev.wheel = -3;
            step_ok = ui.uiStep(st, &ev);
        } else if (sc == .cell_theme) {
            var ev = app.evBase(.key_down);
            ev.code = 0x71;
            step_ok = ui.uiStep(st, &ev);
        } else {
            ui.uiIdleTick(st);
        }
        const te1 = time_mod.highRes();
        if (sc == .cell_scroll) {
            scroll_us += metrics.ticksToUs(te1 - te0, freq);
        } else {
            paint_us += metrics.ticksToUs(te1 - te0, freq);
        }
        if (!step_ok) return benchScenarioFail(g, "bench event step failed");

        var painted = false;
        if (!benchPaintFrame(g, st, &paint_us, &present_us, freq, &painted)) {
            return benchScenarioFail(g, "bench paint frame failed");
        }
        const cur = gfx.gfxDumpGrid(g);
        if (sc == .cell_theme) {
            lcells += app.COLS * app.ROWS;
            lruns += 1;
        } else {
            var dc: u32 = 0;
            var dr: u32 = 0;
            benchDiff(prev_buf[0..prev_len], cur, &dc, &dr);
            lcells += dc;
            lruns += dr;
        }
        prev_len = benchCopyGrid(&prev_buf, cur);
        if (painted) {
            lpresents += 1;
            lfills += 2;
        } else {
            lskips += 1;
        }
    }
    const total_end = time_mod.highRes();
    sample.total_us = metrics.ticksToUs(total_end - total_start, freq);
    sample.scroll_us = scroll_us;

    const final_hash = metrics.hashBytes(gfx.gfxDumpGrid(g));
    if (opt.verify) {
        if (sc == .cell_mouse_move or sc == .cell_idle) {
            if (final_hash != initial_hash) {
                return benchScenarioFail(g, "VERIFY FAIL unchanged grid hash");
            }
        }
        if (sc == .cell_theme) {
            if (final_hash != initial_hash) {
                return benchScenarioFail(g, "VERIFY FAIL theme grid hash");
            }
        }
        if (sc == .cell_typing and opt.frames == 30) {
            if (final_hash != Z9EDIT_BENCH_HASH_TYPING) {
                io.write("z9edit_harness: VERIFY FAIL scenario=cell_typing hash=");
                benchWriteHash(final_hash);
                io.write("\n");
                return benchScenarioFail(g, "typing hash mismatch");
            }
        }
        if (sc == .cell_scroll and opt.frames == 30) {
            if (final_hash != Z9EDIT_BENCH_HASH_SCROLL) {
                io.write("z9edit_harness: VERIFY FAIL scenario=cell_scroll hash=");
                benchWriteHash(final_hash);
                io.write("\n");
                return benchScenarioFail(g, "scroll hash mismatch");
            }
        }
    }

    if (opt.windowed) {
        var w: gfx.GfxWork = undefined;
        gfx.gfxTestWork(g, &w);
        sample.cells = lcells;
        sample.runs = w.text_runs;
        sample.presents = w.presents;
        sample.skips = w.clean_skips;
        sample.glyph_blits = w.text_glyph_blits;
        sample.glyph_hits = 0;
        sample.glyph_misses = w.text_uploads;
        sample.fills = w.fill_calls;
    } else {
        sample.cells = lcells;
        sample.runs = lruns;
        sample.presents = lpresents;
        sample.skips = lskips;
        sample.glyph_blits = 0;
        sample.glyph_hits = 0;
        sample.glyph_misses = 0;
        sample.fills = lfills;
    }
    sample.paint_us = paint_us;
    sample.present_us = present_us;
    gfx.gfxClose(g);
    out.* = sample;
    return true;
}

fn benchParse(argc: i32, argv: [*][*]u8) BenchOpts {
    var opt = BenchOpts{
        .mode = "legacy",
        .scenario = "all",
        .frames = 30,
        .windowed = false,
        .verify = false,
        .presenter = "auto",
        .hardware = "unspecified",
        .fixture = "",
    };
    var headless = false;
    var windowed = false;
    var i: i32 = 1;
    while (i < argc) : (i += 1) {
        const a = common_cli.argAt(argv, @intCast(usize, i));
        if (common_cli.eq(a, "--present-bench")) {
        } else if (common_cli.eq(a, "--mode")) {
            i += 1;
            if (i >= argc) benchFail("--mode requires a value");
            opt.mode = common_cli.argAt(argv, @intCast(usize, i));
        } else if (common_cli.eq(a, "--scenario")) {
            i += 1;
            if (i >= argc) benchFail("--scenario requires a value");
            opt.scenario = common_cli.argAt(argv, @intCast(usize, i));
        } else if (common_cli.eq(a, "--frames")) {
            i += 1;
            if (i >= argc) benchFail("--frames requires a value");
            const pv = common_cli.parseU32(common_cli.argAt(argv, @intCast(usize, i)));
            if (pv) |v| {
                if (v == 0) benchFail("--frames must be a positive integer");
                opt.frames = v;
            } else {
                benchFail("--frames must be a positive integer");
            }
        } else if (common_cli.eq(a, "--headless")) {
            headless = true;
        } else if (common_cli.eq(a, "--windowed")) {
            windowed = true;
        } else if (common_cli.eq(a, "--verify")) {
            opt.verify = true;
        } else if (common_cli.eq(a, "--presenter")) {
            i += 1;
            if (i >= argc) benchFail("--presenter requires a value");
            opt.presenter = common_cli.argAt(argv, @intCast(usize, i));
        } else if (common_cli.eq(a, "--fixture")) {
            i += 1;
            if (i >= argc) benchFail("--fixture requires a value");
            opt.fixture = common_cli.argAt(argv, @intCast(usize, i));
        } else if (a.len != 0 and a[0] == '-') {
            benchFail("unknown bench argument");
        } else {
            if (opt.fixture.len != 0) benchFail("unexpected positional argument");
            opt.fixture = a;
        }
    }
    if (headless and windowed) benchFail("choose only one of --headless or --windowed");
    opt.windowed = windowed;
    if (os.env("PRESENT_HARDWARE")) |v| {
        if (v.len != 0) opt.hardware = v;
    }
    return opt;
}

fn runPresentBench(argc: i32, argv: [*][*]u8) void {
    const opt = benchParse(argc, argv);
    if (!common_cli.eq(opt.mode, "legacy") and !common_cli.eq(opt.mode, "shared")) {
        benchFail("--mode must be legacy or shared");
    }
    if (!benchPresenterValid(opt.presenter)) {
        benchFail("--presenter must be auto|gdi|glyph|memory|d3d7");
    }
    var scenarios: [5]metrics.Scenario = undefined;
    var n: usize = 0;
    if (common_cli.eq(opt.scenario, "all")) {
        scenarios[0] = .cell_typing;
        scenarios[1] = .cell_mouse_move;
        scenarios[2] = .cell_scroll;
        scenarios[3] = .cell_theme;
        scenarios[4] = .cell_idle;
        n = 5;
    } else if (common_cli.eq(opt.scenario, "cell_typing")) {
        scenarios[0] = .cell_typing;
        n = 1;
    } else if (common_cli.eq(opt.scenario, "cell_mouse_move")) {
        scenarios[0] = .cell_mouse_move;
        n = 1;
    } else if (common_cli.eq(opt.scenario, "cell_scroll")) {
        scenarios[0] = .cell_scroll;
        n = 1;
    } else if (common_cli.eq(opt.scenario, "cell_theme")) {
        scenarios[0] = .cell_theme;
        n = 1;
    } else if (common_cli.eq(opt.scenario, "cell_idle")) {
        scenarios[0] = .cell_idle;
        n = 1;
    } else {
        benchFail("unsupported --scenario for z9edit (use cell_typing, cell_mouse_move, cell_scroll, cell_theme, cell_idle, all)");
    }
    var idx: usize = 0;
    while (idx < n) : (idx += 1) {
        var sample: metrics.Sample = undefined;
        if (!benchRunScenario(scenarios[idx], &opt, &sample)) {
            os.exit(1);
            return;
        }
        if (opt.verify) {
            const sc = scenarios[idx];
            if ((sc == .cell_idle or sc == .cell_mouse_move) and
                (sample.presents != 0 or sample.cells != 0)) {
                io.write("z9edit_harness: VERIFY FAIL idle/mouse non-zero presents/cells\n");
                os.exit(1);
                return;
            }
            if ((sc == .cell_typing or sc == .cell_scroll or sc == .cell_theme) and
                sample.presents == 0) {
                io.write("z9edit_harness: VERIFY FAIL active zero presents\n");
                os.exit(1);
                return;
            }
        }
        var lbuf: [1024]u8 = undefined;
        const line = metrics.formatLine(&sample, lbuf[0..]) orelse {
            io.write("z9edit_harness: formatLine failed\n");
            os.exit(1);
            return;
        };
        io.write(line);
        io.write("\n");
    }
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    var bi: i32 = 1;
    while (bi < argc) : (bi += 1) {
        if (common_cli.eq(common_cli.argAt(argv, @intCast(usize, bi)), "--present-bench")) {
            runPresentBench(argc, argv);
            return;
        }
    }
    if (argc >= 4 and common_cli.eq(common_cli.argAt(argv, 1), "--smoke")) {
        runSmoke(common_cli.argAt(argv, 2), common_cli.argAt(argv, 3));
        return;
    }
    if (argc >= 3 and common_cli.eq(common_cli.argAt(argv, 1), "--live-smoke")) {
        runLiveSmoke(common_cli.argAt(argv, 2));
        return;
    }
    if (argc >= 2 and common_cli.eq(common_cli.argAt(argv, 1), "--wheel-test")) {
        runWheelTest();
        return;
    }
    if (argc >= 2 and common_cli.eq(common_cli.argAt(argv, 1), "--keytest")) {
        runKeyTest();
        return;
    }
    if (argc >= 2 and common_cli.eq(common_cli.argAt(argv, 1), "--clip-test")) {
        runClipTest();
        return;
    }
    if (argc >= 2 and common_cli.eq(common_cli.argAt(argv, 1), "--ctrl-test")) {
        runCtrlTest();
        return;
    }
    if (argc >= 2 and common_cli.eq(common_cli.argAt(argv, 1), "--theme-test")) {
        runThemeTest();
        return;
    }
    if (argc >= 3 and common_cli.eq(common_cli.argAt(argv, 1), "--theme-paint")) {
        runThemePaint(common_cli.argAt(argv, 2));
        return;
    }
    if (argc >= 3 and common_cli.eq(common_cli.argAt(argv, 1), "--idle-test")) {
        runIdleTest(common_cli.argAt(argv, 2));
        return;
    }
    if (argc >= 2 and common_cli.eq(common_cli.argAt(argv, 1), "--present-test")) {
        runPresentTest();
        return;
    }
    io.write("usage: z9edit_harness --smoke <in> <out> | --live-smoke <in> | --wheel-test | --keytest | --clip-test | --ctrl-test | --theme-test | --theme-paint <in> | --idle-test <in> | --present-test | --present-bench ...\n");
    os.exit(2);
}
