// supervision.zig -- z98res resident supervision: launch adapters, message
// pump, and clock/drop/shot task callbacks.

const arena_mod = @import("std_arena.zig");
const os = @import("std_os.zig");
const shell = @import("std_shell.zig");
const time = @import("std_time.zig");
const resident = @import("std_resident.zig");
const drop = @import("../z98drop/drop.zig");
const shot = @import("../z98shot/shot.zig");
const config = @import("config.zig");
const qr = @import("qr.zig");

const QS_ALLINPUT: u32 = 0x04FF;
const PM_REMOVE: u32 = 0x0001;
const MSG_BYTES: usize = 64;

pub extern "stdcall" fn MsgWaitForMultipleObjectsEx(n_count: u32, handles: *void, timeout: u32, mask: u32, flags: u32) u32;
pub extern "stdcall" fn PeekMessageA(msg: *void, hwnd: *void, min: u32, max: u32, remove: u32) i32;
pub extern "stdcall" fn TranslateMessage(msg: *const void) i32;
pub extern "stdcall" fn DispatchMessageA(msg: *const void) i32;

pub const LaunchInfo = struct {
    hProcess: *void,
    hThread: *void,
    dwProcessId: u32,
    dwThreadId: u32,
};

pub fn launchSpawn(app: *const void, cmd: [*]u8, cwd: *const void, startup: *void, info: *void, flags: u32) i32 {
    const rc = os.spawnProcessA(app, cmd, cwd, startup, info, flags);
    if (rc == 0) return 0;
    const pi: *LaunchInfo = @ptrCast(*LaunchInfo, info);
    _ = os.closeHandle(pi.hThread);
    return rc;
}

fn launchExitCode(info: *void) u32 {
    var code: u32 = 0;
    _ = os.getExitCodeProcess(info, &code);
    return code;
}

fn launchTerminate(info: *void) void {
    _ = os.terminateProcess(info, 1);
}

fn launchClose(info: *void) void {
    _ = os.closeHandle(info);
}

var g_launch_io: resident.LaunchIo = resident.LaunchIo{
    .spawn = launchSpawn,
    .wait = launchWait,
    .exit_code = launchExitCode,
    .terminate = launchTerminate,
    .close = launchClose,
};

pub fn launchIo() *resident.LaunchIo {
    return &g_launch_io;
}

var g_resident_ptr: *resident.Resident = undefined;
var g_resident_ready: bool = false;

pub fn setResident(r: *resident.Resident) void {
    g_resident_ptr = r;
    g_resident_ready = true;
}

pub fn clearResidentReady() void {
    g_resident_ready = false;
}

pub fn residentPtr() *resident.Resident {
    return g_resident_ptr;
}

pub fn residentReady() bool {
    return g_resident_ready;
}

fn drainMessages() void {
    var msg: [MSG_BYTES]u8 = undefined;
    while (PeekMessageA(@ptrCast(*void, &msg[0]), config.nullVoid(), 0, 0, PM_REMOVE) != 0) {
        _ = TranslateMessage(@ptrCast(*const void, &msg[0]));
        _ = DispatchMessageA(@ptrCast(*const void, &msg[0]));
    }
}

// Bounded spawn_wait pump. The resident owns this loop: poll the QR window
// before dispatch so Esc/click is seen, then drain resident messages. Never a
// second GetMessage/run pump and never gfxPxWaitEvent.
fn launchWait(info: *void, timeout_ms: u32) i32 {
    if (timeout_ms == 0) return os.waitForSingleObject(info, 0);
    var handles: [1]*void = undefined;
    handles[0] = info;
    const start = time.ticksMs();
    while (true) {
        const elapsed = time.ticksMs() - start;
        if (elapsed >= timeout_ms) return os.waitForSingleObject(info, 0);
        const r = MsgWaitForMultipleObjectsEx(1, @ptrCast(*void, &handles[0]), timeout_ms - elapsed, QS_ALLINPUT, 0);
        if (r == 0) return 0;
        if (r == 1) {
            if (g_resident_ready) _ = resident.pollQrWindow(g_resident_ptr);
            drainMessages();
            continue;
        }
        return os.waitForSingleObject(info, 0);
    }
}

fn runMessageLoop(r: *resident.Resident) void {
    while (r.running) {
        _ = resident.pollQrWindow(r);
        var msg: [MSG_BYTES]u8 = undefined;
        var got = false;
        while (PeekMessageA(@ptrCast(*void, &msg[0]), config.nullVoid(), 0, 0, PM_REMOVE) != 0) {
            got = true;
            _ = TranslateMessage(@ptrCast(*const void, &msg[0]));
            _ = DispatchMessageA(@ptrCast(*const void, &msg[0]));
        }
        if (!r.running) break;
        if (!got) _ = MsgWaitForMultipleObjectsEx(0, config.nullVoid(), 100, QS_ALLINPUT, 0);
    }
}

pub fn loop(r: *resident.Resident) void {
    runMessageLoop(r);
}

// --- clock task -------------------------------------------------------------

pub fn clockInit(ctx: *resident.Ctx) resident.ResError!void {
    _ = ctx;
}

pub fn clockTick(ctx: *resident.Ctx) void {
    if (config.isSelfTest()) return;
    const ok = config.syncNow();
    const ms: u32 = if (ok) config.CLOCK_READY_MS else config.CLOCK_RETRY_MS;
    _ = resident.timerSet(ctx.r, 0, ms);
}

pub fn clockCommand(ctx: *resident.Ctx, id: u32) void {
    if (id == config.ID_SHOW) {
        if (config.isSelfTest()) return;
        qr.showUrlQr();
    } else if (id == config.ID_INBOX) {
        if (config.isSelfTest()) return;
        shell.shellOpen(drop.inboxSlice(config.dropPtr())) catch config.showError("Could not open the inbox");
    } else if (id == config.ID_OUTBOX) {
        if (config.isSelfTest()) return;
        shell.shellOpen(drop.outboxSlice(config.dropPtr())) catch config.showError("Could not open the outbox");
    } else if (id == config.ID_SYNC) {
        if (config.isSelfTest()) return;
        const ok = config.syncNow();
        _ = resident.timerSet(ctx.r, 0, if (ok) config.CLOCK_READY_MS else config.CLOCK_RETRY_MS);
    } else if (id == config.ID_AUTOSTART) {
        if (config.isSelfTest()) return;
        config.toggleAutostart();
    } else if (id == config.ID_EXIT) {
        if (config.isSelfTest()) return;
        config.logLine("exit");
        resident.close(ctx.r);
    }
}

pub fn clockMessage(ctx: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = ctx;
    _ = msg;
    _ = wparam;
    _ = lparam;
}

pub fn clockShutdown(ctx: *resident.Ctx) void {
    _ = ctx;
}

// --- drop task --------------------------------------------------------------

pub fn dropInit(ctx: *resident.Ctx) resident.ResError!void {
    if (config.isSelfTest()) return;
    drop.init(config.dropPtr(), config.baseSlice(), ctx.hwnd) catch return error.WindowFailed;
    config.setDropActive(true);
}

pub fn dropTick(ctx: *resident.Ctx) void {
    _ = ctx;
    if (config.isSelfTest()) return;
    drop.tick(config.dropPtr());
}

pub fn dropCommand(ctx: *resident.Ctx, id: u32) void {
    _ = ctx;
    _ = id;
}

pub fn dropMessage(ctx: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = ctx;
    if (config.isSelfTest()) return;
    if (msg == resident.WM_SOCKET) drop.asyncEvent(config.dropPtr(), wparam, lparam);
}

pub fn shutdownDrop() void {
    if (config.dropActive()) {
        drop.shutdown(config.dropPtr());
        config.setDropActive(false);
    }
}

pub fn dropShutdown(ctx: *resident.Ctx) void {
    _ = ctx;
    shutdownDrop();
}

// --- shot task --------------------------------------------------------------

pub fn shotInit(ctx: *resident.Ctx) resident.ResError!void {
    _ = ctx;
}

pub fn shotTick(ctx: *resident.Ctx) void {
    _ = ctx;
}

pub fn shotCommand(ctx: *resident.Ctx, id: u32) void {
    _ = ctx;
    if (config.isSelfTest()) return;
    if (id == config.ID_CAPTURE) captureNow();
}

pub fn shotMessage(ctx: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = ctx;
    _ = msg;
    _ = wparam;
    _ = lparam;
}

pub fn shotShutdown(ctx: *resident.Ctx) void {
    _ = ctx;
}

fn captureNow() void {
    if (config.shotDelay() > 0) time.sleepMs(config.shotDelay());
    var path_buf: [config.PATH_BUF]u8 = undefined;
    arena_mod.reset(config.workArena());
    _ = shot.writeShot(config.workArena(), config.shotOutSlice(), config.shotCursor(), path_buf[0..]) catch {
        config.showError("Capture failed");
        config.logLine("capture failed");
        return;
    };
    config.logLine("capture ok");
}
