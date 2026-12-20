// main.zig -- z98res: resident tray hub for P5-M2 (spec §9.3, plan Task 13).
//
// The hub owns one std_resident hidden window/menu/tray and five tasks:
//   slot 0 clock -- 30 s retry, then 24 h `timeEnsure`
//   slot 1 drop  -- 1 s housekeeping plus WM_SOCKET async events
//   slot 2 shot  -- on-demand capture into the configured outbox
//   slot 3 wall  -- 6 h launcher plus menu actions
//   slot 4 ingest -- 5 s poll spawning one `z98wall.exe --ingest` worker
//
// It consumes the shared drop engine in `../z98drop/drop.zig` and the shared
// shot writer in `../z98shot/shot.zig`. The drop engine owns resident.ini's
// [drop] section, drop.state, and drop.log; this app owns [resident] and
// [shot], z98time.ini, resident.log, crash.dmp/crash.log, the tray menu, the
// URL/QR action, and the Run-key lifecycle.
//
// Z98 subset only; direct imports (no std barrel except std).

@cInclude("<std_os_prelude.h>");

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const os = @import("std_os.zig");
const shell = @import("std_shell.zig");
const common_cli = @import("../common/cli.zig");
const cred = @import("../common/cred.zig");
const drop = @import("../z98drop/drop.zig");
const resident = @import("std_resident.zig");
const config = @import("config.zig");
const menu = @import("menu.zig");
const qr = @import("qr.zig");
const ingest = @import("ingest.zig");
const supervision = @import("supervision.zig");

const EXIT_OK: i32 = 0;
const EXIT_FAIL: i32 = 1;
const EXIT_ARGS: i32 = 2;

var g_arena_buf: [config.ARENA_BUF]u8 = undefined;
var g_open_status: u8 = 0;

const TASKS = [5]resident.Task{
    resident.Task{
        .name = "clock",
        .init = supervision.clockInit,
        .tick = supervision.clockTick,
        .command = supervision.clockCommand,
        .message = supervision.clockMessage,
        .shutdown = supervision.clockShutdown,
    },
    resident.Task{
        .name = "drop",
        .init = supervision.dropInit,
        .tick = supervision.dropTick,
        .command = supervision.dropCommand,
        .message = supervision.dropMessage,
        .shutdown = supervision.dropShutdown,
    },
    resident.Task{
        .name = "shot",
        .init = supervision.shotInit,
        .tick = supervision.shotTick,
        .command = supervision.shotCommand,
        .message = supervision.shotMessage,
        .shutdown = supervision.shotShutdown,
    },
    resident.Task{
        .name = "wall",
        .init = menu.wallInit,
        .tick = menu.wallTick,
        .command = menu.wallCommand,
        .message = menu.wallMessage,
        .shutdown = menu.wallShutdown,
    },
    resident.Task{
        .name = "ingest",
        .init = ingest.ingestInit,
        .tick = ingest.ingestTick,
        .command = ingest.ingestCommand,
        .message = ingest.ingestMessage,
        .shutdown = ingest.ingestShutdown,
    },
};

// --- lifecycle --------------------------------------------------------------

fn runSelfTest() i32 {
    config.setSelfTest();

    var ctxs: [5]resident.Ctx = undefined;
    const r = resident.openTest(TASKS[0..], ctxs[0..]);
    var i: usize = 0;
    while (i < config.SELF_TEST_TICKS) : (i += 1) {
        resident.dispatchMessage(r, resident.WM_TIMER, 0, 0);
        resident.dispatchMessage(r, resident.WM_TIMER, 1, 0);
        resident.dispatchMessage(r, resident.WM_TIMER, 2, 0);
        resident.dispatchMessage(r, resident.WM_TIMER, ingest.INGEST_TIMER_ID, 0);
    }
    resident.dispatchMessage(r, resident.WM_COMMAND, 0xFFFF, 0);

    var a134: [config.QR_MAX_URL]u8 = undefined;
    i = 0;
    while (i < a134.len) : (i += 1) a134[i] = 'A';
    if (!drop.qrUrlFits(a134[0..])) return EXIT_FAIL;

    var a135: [config.QR_MAX_URL + 1]u8 = undefined;
    i = 0;
    while (i < a135.len) : (i += 1) a135[i] = 'A';
    if (drop.qrUrlFits(a135[0..])) return EXIT_FAIL;

    var path_buf: [config.PATH_BUF]u8 = undefined;
    const path = qr.qrPath(path_buf[0..]) orelse return EXIT_FAIL;
    if (!qr.writeQrBmp(config.workArena(), a134[0..], path)) return EXIT_FAIL;
    return EXIT_OK;
}

fn usage() void {
    std.io.write("usage: z98res [--install|--uninstall|--self-test]\n");
}

fn resolveBase(ar: *arena_mod.Arena) ?[]const u8 {
    return shell.writableDir(ar) catch return null;
}

fn openResident() ?*resident.Resident {
    g_open_status = 0;
    return resident.open(config.TITLE, TASKS[0..]) catch |e| {
        if (e == error.AlreadyRunning) {
            g_open_status = 1;
        } else {
            g_open_status = 2;
        }
        return null;
    };
}

fn runOpened(r: *resident.Resident) void {
    config.setHwnd(r.hwnd);
    supervision.setResident(r);

    _ = resident.menuAdd(r, config.ID_SHOW, "Show upload URL / QR");
    _ = resident.menuAdd(r, config.ID_INBOX, "Open inbox");
    _ = resident.menuAdd(r, config.ID_OUTBOX, "Open outbox");
    _ = resident.menuAdd(r, config.ID_CAPTURE, "Capture screenshot");
    _ = resident.menuAdd(r, config.ID_SYNC, "Sync time now");
    _ = resident.menuAdd(r, config.ID_AUTOSTART, "Start with Windows");
    _ = resident.menuAdd(r, config.ID_CLIP, "Share clipboard");
    _ = resident.menuAdd(r, config.ID_EXIT, "Exit");

    menu.initClipItem();

    menu.loadMenus(r);
    menu.initLanPicker(r);

    _ = resident.timerSet(r, 0, config.CLOCK_RETRY_MS);
    _ = resident.timerSet(r, 1, config.DROP_HOUSEKEEP_MS);
    _ = resident.timerSet(r, ingest.INGEST_TIMER_ID, ingest.INGEST_TIMER_MS);
    _ = resident.trayTip(r, "z98res: LAN transfer ready");

    if (config.autostart()) _ = config.installRunKey();

    config.logLine("start");
    resident.dispatchMessage(r, resident.WM_TIMER, menu.WALL_TIMER_ID, 0);
    supervision.loop(r);
    supervision.clearResidentReady();
    supervision.shutdownDrop();
    config.logLine("stop");
    resident.close(r);
    os.exit(EXIT_OK);
}

fn run() void {
    shell.ensureDir(config.stateDirSlice()) catch {
        config.logLine("state dir failed");
        os.exit(EXIT_FAIL);
    };

    const r_opt = openResident();
    if (r_opt) |r| {
        runOpened(r);
    } else {
        if (g_open_status == 1) os.exit(EXIT_OK);
        config.logLine("resident open failed");
        os.exit(EXIT_FAIL);
    }
}

fn startApp(base: []const u8) void {
    config.setBase(base);
    config.initWorkArena();
    config.setLogPath();
    config.setCrashPaths(config.baseSlice());
    std.debug.setTrapHandler(config.crashHandler);
    cred.installCrashRedaction();

    if (os.argc() >= 2) {
        const arg = os.argv(1);
        if (common_cli.eq(arg, "--install")) {
            if (config.installRunKey()) os.exit(EXIT_OK);
            os.exit(EXIT_FAIL);
        }
        if (common_cli.eq(arg, "--uninstall")) {
            if (config.removeRunKey()) os.exit(EXIT_OK);
            os.exit(EXIT_FAIL);
        }
        if (common_cli.eq(arg, "--self-test")) {
            os.exit(runSelfTest());
        }
        usage();
        os.exit(EXIT_ARGS);
    }

    config.loadResidentConfig();
    config.loadTimeConfig();
    run();
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);

    var ar = arena_mod.init(g_arena_buf[0..]);
    const base_opt = resolveBase(&ar);
    if (base_opt) |base| {
        startApp(base);
    } else {
        os.exit(EXIT_FAIL);
    }
}
