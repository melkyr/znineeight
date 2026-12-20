// stdlib_resident_launch_xmod — pure std_resident launcher GREEN fixture.
//
// The fake LaunchIo makes every launch branch reachable on Linux without any
// Win32 symbol: spawn_wait success, TimedOut (terminate + close), SpawnFailed,
// spawn_detached singleton AlreadyRunning and reaping, and in-process
// WM_COMMAND dispatch. residentMenuLoad parses [menu.N] INI sections and rejects
// a missing exe, an unknown mode, and a duplicate number. residentLaunch builds
// the executable path from exeDir (".", on POSIX) and passes CREATE_NO_WINDOW
// (0x08000000), never DEBUG_ONLY_THIS_PROCESS (0x00000002).

const std = @import("std");
const resident = @import("std_resident.zig");
const file = @import("std_file.zig");
const io = @import("std_io.zig");



const ProcessInfo = struct {
    hProcess: *void,
    hThread: *void,
    dwProcessId: u32,
    dwThreadId: u32,
};

var g_spawn_ok: bool = true;
var g_wait_rc: i32 = 0;
var g_exit_code: u32 = 0;
var g_next_pid: u32 = 5000;
var g_spawn_calls: u32 = 0;
var g_terminate_calls: u32 = 0;
var g_close_calls: u32 = 0;
var g_last_flags: u32 = 0;
var g_last_cmd: [256]u8 = undefined;
var g_last_cwd: [256]u8 = undefined;

var g_cmd: u32 = 0;
var g_cmd_count: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn fieldLen(b: []const u8) usize {
    var i: usize = 0;
    while (i < b.len and b[i] != 0) : (i += 1) {}
    return i;
}

fn fieldEql(b: []const u8, s: []const u8) bool {
    const n = fieldLen(b);
    if (n != s.len) return false;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        if (b[i] != s[i]) return false;
    }
    return true;
}

fn cstrCopy(src: [*]const u8, out: []u8) void {
    var i: usize = 0;
    while (i + 1 < out.len) : (i += 1) {
        const c = src[i];
        out[i] = c;
        if (c == 0) return;
    }
    out[out.len - 1] = 0;
}

fn fakeSpawn(app: *const void, cmd: [*]u8, cwd: *const void, startup: *void,
    info: *void, flags: u32) i32 {
    _ = app;
    _ = startup;
    g_spawn_calls += 1;
    g_last_flags = flags;
    cstrCopy(@ptrCast([*]const u8, cmd), g_last_cmd[0..]);
    cstrCopy(@ptrCast([*]const u8, cwd), g_last_cwd[0..]);
    if (!g_spawn_ok) return 0;
    var pi: *ProcessInfo = @ptrCast(*ProcessInfo, info);
    const pid = g_next_pid;
    g_next_pid += 1;
    pi.hProcess = info;
    pi.hThread = info;
    pi.dwProcessId = pid;
    pi.dwThreadId = pid + 1;
    return 1;
}

fn fakeWait(info: *void, timeout_ms: u32) i32 {
    _ = info;
    _ = timeout_ms;
    return g_wait_rc;
}

fn fakeExit(info: *void) u32 {
    _ = info;
    return g_exit_code;
}

fn fakeTerminate(info: *void) void {
    _ = info;
    g_terminate_calls += 1;
}

fn fakeClose(info: *void) void {
    _ = info;
    g_close_calls += 1;
}

var g_io: resident.LaunchIo = resident.LaunchIo{
    .spawn = fakeSpawn,
    .wait = fakeWait,
    .exit_code = fakeExit,
    .terminate = fakeTerminate,
    .close = fakeClose,
};

fn zeroBytes(b: []u8) void {
    var i: usize = 0;
    while (i < b.len) : (i += 1) b[i] = 0;
}

fn setBytes(src: []const u8, out: []u8) void {
    zeroBytes(out);
    var i: usize = 0;
    while (i < src.len and i + 1 < out.len) : (i += 1) out[i] = src[i];
}

fn makeItem(label: []const u8, exe: []const u8, args: []const u8,
    command_id: u32, mode: resident.LaunchMode, timeout_ms: u32, singleton: bool) resident.MenuItem {
    var m: resident.MenuItem = undefined;
    setBytes(label, m.label[0..]);
    setBytes(exe, m.exe[0..]);
    setBytes(args, m.args[0..]);
    m.command_id = command_id;
    m.mode = mode;
    m.timeout_ms = timeout_ms;
    m.singleton = singleton;
    return m;
}

fn writeIni(path: []const u8, data: []const u8) void {
    file.writeAll(path, data) catch @panic("write ini");
}

fn expectMenuParse(r: *resident.Resident, path: []const u8, data: []const u8,
    what: []const u8) void {
    writeIni(path, data);
    var got = false;
    resident.residentMenuLoad(r, path) catch |e| {
        ck(e == error.MenuParse, what);
        got = true;
    };
    ck(got, what);
}

fn recInit(c: *resident.Ctx) resident.ResError!void {
    _ = c;
}

fn recTick(c: *resident.Ctx) void {
    _ = c;
}

fn recCommand(c: *resident.Ctx, id: u32) void {
    _ = c;
    g_cmd = id;
    g_cmd_count += 1;
}

fn recMessage(c: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = c;
    _ = msg;
    _ = wparam;
    _ = lparam;
}

fn recShutdown(c: *resident.Ctx) void {
    _ = c;
}

const VALID_INI: []const u8 = "[resident]\nautostart=0\n\n[menu.0]\nlabel=Wall\nexe=z98wall.exe\nargs=--once\ncommand_id=100\nmode=spawn_wait\ntimeout_ms=120000\nsingleton=1\n\n[menu.1]\nlabel=Qr\nexe=z98drop.exe\ncommand_id=200\nmode=in_process\ntimeout_ms=0\nsingleton=0\n\n[menu.2]\nlabel=Detached\nexe=worker.exe\nargs=-x 7\ncommand_id=300\nmode=spawn_detached\ntimeout_ms=5000\nsingleton=1\n";


pub fn main() void {
    var tasks: [1]resident.Task = [1]resident.Task{
        resident.Task{
            .name = "rec",
            .init = recInit,
            .tick = recTick,
            .command = recCommand,
            .message = recMessage,
            .shutdown = recShutdown,
        },
    };
    var ctxs: [1]resident.Ctx = undefined;
    const r = resident.openTest(tasks[0..], ctxs[0..]);

    const path: []const u8 = "resident_launch_test.ini";

    writeIni(path, VALID_INI);
    resident.residentMenuLoad(r, path) catch @panic("menu load");
    ck(r.menu_count == 3, "menu count");
    ck(fieldEql(r.menu[0].label[0..], "Wall"), "menu0 label");
    ck(fieldEql(r.menu[0].exe[0..], "z98wall.exe"), "menu0 exe");
    ck(fieldEql(r.menu[0].args[0..], "--once"), "menu0 args");
    ck(r.menu[0].command_id == 100, "menu0 id");
    ck(r.menu[0].mode == resident.LaunchMode.spawn_wait, "menu0 mode");
    ck(r.menu[0].timeout_ms == 120000, "menu0 timeout");
    ck(r.menu[0].singleton, "menu0 singleton");
    ck(fieldEql(r.menu[1].label[0..], "Qr"), "menu1 label");
    ck(fieldEql(r.menu[1].exe[0..], "z98drop.exe"), "menu1 exe");
    ck(fieldLen(r.menu[1].args[0..]) == 0, "menu1 args");
    ck(r.menu[1].command_id == 200, "menu1 id");
    ck(r.menu[1].mode == resident.LaunchMode.in_process, "menu1 mode");
    ck(r.menu[1].timeout_ms == 0, "menu1 timeout");
    ck(!r.menu[1].singleton, "menu1 singleton");
    ck(fieldEql(r.menu[2].label[0..], "Detached"), "menu2 label");
    ck(fieldEql(r.menu[2].exe[0..], "worker.exe"), "menu2 exe");
    ck(fieldEql(r.menu[2].args[0..], "-x 7"), "menu2 args");
    ck(r.menu[2].command_id == 300, "menu2 id");
    ck(r.menu[2].mode == resident.LaunchMode.spawn_detached, "menu2 mode");
    ck(r.menu[2].timeout_ms == 5000, "menu2 timeout");
    ck(r.menu[2].singleton, "menu2 singleton");
    io.write("menu load ok\n");

    expectMenuParse(r, path,
        "[menu.0]\nlabel=NoExe\nmode=spawn_wait\n",
        "menu missing exe");
    io.write("menu missing exe MenuParse\n");

    expectMenuParse(r, path,
        "[menu.0]\nexe=x.exe\nmode=bogus\n",
        "menu unknown mode");
    io.write("menu unknown mode MenuParse\n");

    expectMenuParse(r, path,
        "[menu.0]\nexe=a.exe\n[menu.0]\nexe=b.exe\n",
        "menu duplicate number");
    io.write("menu duplicate number MenuParse\n");

    g_spawn_ok = true;
    g_wait_rc = 0;
    g_exit_code = 7;
    g_spawn_calls = 0;
    g_terminate_calls = 0;
    g_close_calls = 0;
    g_last_flags = 0;
    g_last_cmd[0] = 0;
    g_last_cwd[0] = 0;
    const wait_item = makeItem("Wall", "z98wall.exe", "--once", 100,
        resident.LaunchMode.spawn_wait, 120000, true);
    const code = resident.residentLaunch(r, &wait_item, &g_io) catch @panic("spawn wait");
    ck(code == 7, "spawn wait code");
    ck(g_spawn_calls == 1, "spawn wait calls");
    ck((g_last_flags & 0x08000000) != 0, "spawn no-window flag");
    ck((g_last_flags & 0x00000002) == 0, "spawn no-debug flag");
    ck(fieldEql(g_last_cwd[0..], "."), "spawn cwd");
    ck(fieldEql(g_last_cmd[0..], "\"./z98wall.exe\" --once"), "spawn cmd");
    ck(g_terminate_calls == 0, "spawn no terminate");
    ck(g_close_calls == 1, "spawn wait close");
    io.write("spawn wait ok code 7\n");

    g_wait_rc = 258;
    g_spawn_calls = 0;
    g_terminate_calls = 0;
    g_close_calls = 0;
    var timed_out = false;
    const tcode = resident.residentLaunch(r, &wait_item, &g_io) catch |e| {
        ck(e == error.TimedOut, "timeout error");
        timed_out = true;
        @intCast(u32, 0)
    };
    ck(timed_out, "timeout reached");
    ck(tcode == 0, "timeout code");
    ck(g_spawn_calls == 1, "timeout spawn calls");
    ck(g_terminate_calls == 1, "timeout terminate once");
    ck(g_close_calls == 1, "timeout close once");
    io.write("spawn wait timeout TimedOut\n");

    g_spawn_ok = false;
    g_wait_rc = 0;
    g_spawn_calls = 0;
    g_terminate_calls = 0;
    g_close_calls = 0;
    var spawn_failed = false;
    _ = resident.residentLaunch(r, &wait_item, &g_io) catch |e| {
        ck(e == error.SpawnFailed, "spawn failed error");
        spawn_failed = true;
        @intCast(u32, 0)
    };
    ck(spawn_failed, "spawn failed reached");
    ck(g_spawn_calls == 1, "spawn failed calls");
    ck(g_terminate_calls == 0, "spawn failed no terminate");
    ck(g_close_calls == 0, "spawn failed no close");
    io.write("spawn failed SpawnFailed\n");

    g_spawn_ok = true;
    g_wait_rc = 258;
    g_next_pid = 5000;
    g_spawn_calls = 0;
    g_terminate_calls = 0;
    g_close_calls = 0;
    const det_item = makeItem("Detached", "worker.exe", "", 300,
        resident.LaunchMode.spawn_detached, 5000, true);
    const pid = resident.residentLaunch(r, &det_item, &g_io) catch @panic("detached");
    ck(pid == 5000, "detached pid");
    ck(r.pid_count == 1, "detached pid count");
    io.write("detached pid 5000\n");

    const before = g_spawn_calls;
    var already = false;
    _ = resident.residentLaunch(r, &det_item, &g_io) catch |e| {
        ck(e == error.AlreadyRunning, "already running error");
        already = true;
        @intCast(u32, 0)
    };
    ck(already, "already running reached");
    ck(g_spawn_calls == before, "already running no spawn");
    io.write("detached singleton AlreadyRunning\n");

    g_wait_rc = 0;
    g_close_calls = 0;
    const pid2 = resident.residentLaunch(r, &det_item, &g_io) catch @panic("detached reap");
    ck(pid2 == 5001, "detached reap pid");
    ck(g_close_calls == 1, "detached reap close");
    ck(r.pid_count == 1, "detached reap pid count");
    io.write("detached reap ok\n");

    g_cmd = 0;
    g_cmd_count = 0;
    const ip_item = makeItem("Qr", "z98drop.exe", "", 200,
        resident.LaunchMode.in_process, 0, false);
    const cid = resident.residentLaunch(r, &ip_item, &g_io) catch @panic("in process");
    ck(cid == 200, "in process return");
    ck(g_cmd == 200, "in process command id");
    ck(g_cmd_count == 1, "in process dispatch count");
    io.write("in process 200\n");

    io.write("resident launch ok\n");
}
