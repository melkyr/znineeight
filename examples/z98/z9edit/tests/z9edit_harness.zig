// z9edit_harness.zig — z9edit test harness executable.
//
// Owns all test modes and test flag dispatch/usage. Imports the production
// modules (app.zig, ui.zig, buffer.zig, ...) so the harness exercises the same
// editor/UI/config/event-step paths as the production binary.

const gfx = @import("std_gfx.zig");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const buffer = @import("../buffer.zig");
const ui = @import("../ui.zig");
const io = @import("std_io.zig");
const os = @import("std_os.zig");
const common_cli = @import("../../common/cli.zig");
const app = @import("../app.zig");

var test_arena_buf: [app.ARENA_SIZE]u8 = undefined;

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

pub fn main(argc: i32, argv: [*][*]u8) void {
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
    io.write("usage: z9edit_harness --smoke <in> <out> | --live-smoke <in> | --wheel-test | --keytest | --clip-test | --ctrl-test | --theme-test | --theme-paint <in> | --idle-test <in>\n");
    os.exit(2);
}
