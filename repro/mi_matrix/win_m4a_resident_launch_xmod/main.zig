// win_m4a_resident_launch_xmod — Windows/Wine evidence for the Task 3
// launcher. Parent spawns itself with `--child` through residentLaunch +
// std_os.spawnProcessA (CREATE_NO_WINDOW, explicit cwd = exe dir, never
// DEBUG_ONLY_THIS_PROCESS), waits with a MsgWaitForMultipleObjectsEx pump,
// reads the child's exit code 7, and closes the process handle. Child prints
// `child ok` and exits 7; parent prints `parent ok` and exits 0.
//
// MsgWaitForMultipleObjectsEx/PeekMessageA/TranslateMessage/DispatchMessageA
// are fixture-local test declarations (the app owns its Win32 pump); they are
// not new stdlib binding owners and are not added to the Win9x import gate.
// Not pinned in scripts/stdlib/expected_dirs.txt: Windows-only fixture.

const std = @import("std");
const resident = @import("std_resident.zig");
const os = @import("std_os.zig");
const win32_base = @import("std_win32_base.zig");
const io = @import("std_io.zig");

const ProcessInfo = struct {
    hProcess: *void,
    hThread: *void,
    dwProcessId: u32,
    dwThreadId: u32,
};

const QS_ALLINPUT: u32 = 0x04FF;
const PM_REMOVE: u32 = 0x0001;
const MSG_BYTES: usize = 64;

pub extern "stdcall" fn MsgWaitForMultipleObjectsEx(n_count: u32, handles: *void, timeout: u32, mask: u32, flags: u32) u32;
pub extern "stdcall" fn PeekMessageA(msg: *void, hwnd: *void, min: u32, max: u32, remove: u32) i32;
pub extern "stdcall" fn TranslateMessage(msg: *const void) i32;
pub extern "stdcall" fn DispatchMessageA(msg: *const void) i32;

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn strEql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn cstrLen(b: []const u8) usize {
    var i: usize = 0;
    while (i < b.len and b[i] != 0) : (i += 1) {}
    return i;
}

fn copyBaseName(path: []const u8, out: []u8) bool {
    var last: usize = 0;
    var i: usize = 0;
    while (i < path.len) : (i += 1) {
        if (path[i] == '\\' or path[i] == '/') last = i + 1;
    }
    const name = path[last..];
    if (name.len == 0 or name.len >= out.len) return false;
    i = 0;
    while (i < name.len) : (i += 1) out[i] = name[i];
    out[name.len] = 0;
    return true;
}

fn pumpMessages() void {
    var msg: [MSG_BYTES]u8 = undefined;
    while (PeekMessageA(@ptrCast(*void, &msg[0]), nullVoid(), 0, 0, PM_REMOVE) != 0) {
        _ = TranslateMessage(@ptrCast(*const void, &msg[0]));
        _ = DispatchMessageA(@ptrCast(*const void, &msg[0]));
    }
}

// Bounded wait that keeps the resident window messages flowing: wait on the
// process handle, and when the wake is an input message drain it and continue.
fn waitPump(handle: *void, timeout_ms: u32) i32 {
    if (timeout_ms == 0) return os.waitForSingleObject(handle, 0);
    var handles: [1]*void = undefined;
    handles[0] = handle;
    const start = win32_base.GetTickCount();
    while (true) {
        const elapsed = win32_base.GetTickCount() - start;
        if (elapsed >= timeout_ms) return os.waitForSingleObject(handle, 0);
        const r = MsgWaitForMultipleObjectsEx(1, @ptrCast(*void, &handles[0]), timeout_ms - elapsed, QS_ALLINPUT, 0);
        if (r == 0) return 0;
        if (r == 1) {
            pumpMessages();
            continue;
        }
        return @intCast(i32, r);
    }
}

fn fspawn(app: *const void, cmd: [*]u8, cwd: *const void, startup: *void,
    info: *void, flags: u32) i32 {
    if ((flags & 0x08000000) == 0) return 0;
    if ((flags & 0x00000002) != 0) return 0;
    const cwd_c: [*]const u8 = @ptrCast([*]const u8, cwd);
    if (cwd_c[0] == 0) return 0;
    const rc = os.spawnProcessA(app, cmd, cwd, startup, info, flags);
    if (rc == 0) return 0;
    const pi: *ProcessInfo = @ptrCast(*ProcessInfo, info);
    _ = os.closeHandle(pi.hThread);
    return rc;
}

fn fwait(info: *void, timeout_ms: u32) i32 {
    return waitPump(info, timeout_ms);
}

fn fexit(info: *void) u32 {
    var code: u32 = 0;
    _ = os.getExitCodeProcess(info, &code);
    return code;
}

fn fterm(info: *void) void {
    _ = os.terminateProcess(info, 1);
}

fn fclose(info: *void) void {
    _ = os.closeHandle(info);
}

var g_io: resident.LaunchIo = resident.LaunchIo{
    .spawn = fspawn,
    .wait = fwait,
    .exit_code = fexit,
    .terminate = fterm,
    .close = fclose,
};

fn noopInit(c: *resident.Ctx) resident.ResError!void {
    _ = c;
}

fn noopTick(c: *resident.Ctx) void {
    _ = c;
}

fn noopCommand(c: *resident.Ctx, id: u32) void {
    _ = c;
    _ = id;
}

fn noopMessage(c: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = c;
    _ = msg;
    _ = wparam;
    _ = lparam;
}

fn noopShutdown(c: *resident.Ctx) void {
    _ = c;
}

fn makeItem(exe_name: []const u8) resident.MenuItem {
    var m: resident.MenuItem = undefined;
    var i: usize = 0;
    while (i < m.label.len) : (i += 1) m.label[i] = 0;
    i = 0;
    while (i < m.exe.len) : (i += 1) m.exe[i] = 0;
    i = 0;
    while (i < m.args.len) : (i += 1) m.args[i] = 0;
    i = 0;
    while (i < exe_name.len and i + 1 < m.exe.len) : (i += 1) m.exe[i] = exe_name[i];
    const args: []const u8 = "--child";
    i = 0;
    while (i < args.len and i + 1 < m.args.len) : (i += 1) m.args[i] = args[i];
    m.command_id = 42;
    m.mode = resident.LaunchMode.spawn_wait;
    m.timeout_ms = 10000;
    m.singleton = true;
    return m;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    if (os.argc() >= 2 and strEql(os.argv(1), "--child")) {
        io.write("child ok\n");
        os.exit(7);
    }

    var path_buf: [4096]u8 = undefined;
    var path: []const u8 = undefined;
    const path_opt = os.modulePath(path_buf[0..]);
    if (path_opt) |p| {
        path = p;
    } else {
        io.write("module path failed\n");
        os.exit(1);
    }
    var base_buf: [96]u8 = undefined;
    if (!copyBaseName(path, base_buf[0..])) {
        io.write("basename failed\n");
        os.exit(1);
    }
    const base_len = cstrLen(base_buf[0..]);
    var item = makeItem(base_buf[0..base_len]);

    var tasks: [1]resident.Task = [1]resident.Task{
        resident.Task{
            .name = "noop",
            .init = noopInit,
            .tick = noopTick,
            .command = noopCommand,
            .message = noopMessage,
            .shutdown = noopShutdown,
        },
    };
    var ctxs: [1]resident.Ctx = undefined;
    const r = resident.openTest(tasks[0..], ctxs[0..]);

    var failed = false;
    const code = resident.residentLaunch(r, &item, &g_io) catch |e| {
        _ = e;
        failed = true;
        @intCast(u32, 0)
    };
    if (failed) {
        io.write("launch failed\n");
        os.exit(1);
    }
    if (code != 7) {
        io.write("bad exit code\n");
        os.exit(1);
    }
    io.write("parent ok\n");
    os.exit(0);
}
