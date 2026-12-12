// std_resident.zig — Z98 std lib P5-M2 resident message/tray framework.
//
// std_resident owns the public types, the pure task fan-out (openTest +
// dispatchMessage), and the public API. std_resident_pal.zig owns the Win32
// window/tray/menu/mutex implementation (spec §8.5). openTest constructs a
// static resident with no window, tray, or mutex so the native dispatch
// fixture can run without any Win32 symbol. open/run are the Windows-only
// execution paths; the PAL is target-neutral at compile time.
//
// One static resident per process. open returns AlreadyRunning when the PAL
// mutex already exists; the second launch surfaces the first via
// FindWindowA + PostMessage and exits. WM_TIMER ticks one task slot;
// WM_COMMAND, WM_SOCKET, and WM_HOTKEY fan out to every task (tasks ignore
// unknown IDs). WM_QUERYENDSESSION shuts every task down; WM_ENDSESSION and
// WM_DESTROY end the loop (the PAL removes the tray and posts quit).

const pal = @import("std_resident_pal.zig");
const os = @import("std_os.zig");
const file = @import("std_file.zig");
const arena_mod = @import("std_arena.zig");
const shell = @import("std_shell.zig");
const io = @import("std_io.zig");
const qr_mod = @import("std_qr.zig");

pub const ResError = error{
    ClassFailed,
    WindowFailed,
    TrayFailed,
    TimerFailed,
    AlreadyRunning,
    MenuParse,
};

pub const Ctx = struct {
    r: *Resident,
    index: u32,
    hwnd: *void,
};

pub const Task = struct {
    name: []const u8,
    init: fn (*Ctx) ResError!void,
    tick: fn (*Ctx) void,
    command: fn (*Ctx, u32) void,
    message: fn (*Ctx, u32, u32, i32) void,
    shutdown: fn (*Ctx) void,
};

// Resident menu launch policy (P5-M4A Task 3). `in_process` routes a
// WM_COMMAND to the resident tasks; `spawn_wait` runs a bounded child and
// returns its exit code; `spawn_detached` records the PID/handle and reaps it
// on a later launch.
pub const LaunchMode = enum(u8) {
    in_process = 0,
    spawn_wait = 1,
    spawn_detached = 2,
};

pub const MenuItem = struct {
    label: [48]u8,
    exe: [64]u8,
    args: [96]u8,
    command_id: u32,
    mode: LaunchMode,
    timeout_ms: u32,
    singleton: bool,
};

pub const LaunchError = error{ SpawnFailed, AlreadyRunning, TimedOut, PathFailed };

// The caller owns STARTUPINFO/PROCESS_INFORMATION storage and the cwd/command
// buffers during io.spawn. `LaunchIo.wait`, `exit_code`, `terminate`, and
// `close` operate on the process HANDLE copied out of PROCESS_INFORMATION by
// residentLaunch. `close` runs only after a process is reaped or a wait-mode
// launch finishes.
pub const LaunchIo = struct {
    spawn: fn (app: *const void, cmd: [*]u8, cwd: *const void, startup: *void, info: *void, flags: u32) i32,
    wait: fn (info: *void, timeout_ms: u32) i32,
    exit_code: fn (info: *void) u32,
    terminate: fn (info: *void) void,
    close: fn (info: *void) void,
};

// PROCESS_INFORMATION layout (i386): hProcess, hThread, dwProcessId, dwThreadId.
const ProcessInfo = struct {
    hProcess: *void,
    hThread: *void,
    dwProcessId: u32,
    dwThreadId: u32,
};

const STARTUPINFO_BYTES: usize = 68;
const LAUNCH_DIR_BYTES: usize = 4096;
const LAUNCH_PATH_BYTES: usize = 8192;
const LAUNCH_CMD_BYTES: usize = 8448;

pub const Resident = struct {
    tasks: []const Task,
    ctxs: []Ctx,
    count: usize,
    hwnd: *void,
    is_test: bool,
    running: bool,
    quitting: bool,
    menu: [8]MenuItem,
    menu_count: usize,
    pids: [8]u32,
    pid_count: usize,
    handles: [8]*void,
};

// Exposed so applications (and the dispatch fixture) route socket traffic to
// the same message the resident fans out. WM_SOCKET is WM_USER + 1; the tray
// callback is WM_USER + 2, so the two never collide.
pub const WM_TIMER: u32 = 0x0113;
pub const WM_COMMAND: u32 = 0x0111;
pub const WM_HOTKEY: u32 = 0x0312;
pub const WM_SOCKET: u32 = 0x0401;
pub const WM_QUERYENDSESSION: u32 = 0x0011;
pub const WM_ENDSESSION: u32 = 0x0016;
pub const WM_DESTROY: u32 = 0x0002;

const MAX_TASKS: usize = 8;

var g_resident: Resident = undefined;
var g_ctxs: [MAX_TASKS]Ctx = undefined;

// Launch scratch: residentLaunch owns these buffers for the duration of the
// spawn call. The eight PROCESS_INFORMATION slots feed io.spawn; residentLaunch
// copies each process handle and PID into the Resident side table, and
// `wait`/`close` receive that handle.
var g_proc_infos: [8]ProcessInfo = undefined;
var g_launch_dir: [LAUNCH_DIR_BYTES]u8 = undefined;
var g_launch_path: [LAUNCH_PATH_BYTES]u8 = undefined;
var g_launch_cmd: [LAUNCH_CMD_BYTES]u8 = undefined;
var g_launch_startup: [STARTUPINFO_BYTES]u8 = undefined;

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn dispatchFromPal(owner: *void, msg: u32, wparam: u32, lparam: i32) void {
    const r: *Resident = @ptrCast(*Resident, owner);
    dispatchMessage(r, msg, wparam, lparam);
}

pub fn open(title: []const u8, tasks: []const Task) ResError!*Resident {
    if (tasks.len > MAX_TASKS) return error.WindowFailed;

    g_resident = Resident{
        .tasks = tasks,
        .ctxs = g_ctxs[0..tasks.len],
        .count = tasks.len,
        .hwnd = nullVoid(),
        .is_test = false,
        .running = true,
        .quitting = false,
        .menu = undefined,
        .menu_count = 0,
        .pids = undefined,
        .pid_count = 0,
        .handles = undefined,
    };

    var i: usize = 0;
    while (i < tasks.len) : (i += 1) {
        g_ctxs[i] = Ctx{
            .r = &g_resident,
            .index = @intCast(u32, i),
            .hwnd = nullVoid(),
        };
    }

    pal.setDispatch(@ptrCast(*void, &g_resident), dispatchFromPal);

    const rc = pal.open(title);
    if (rc == pal.OPEN_BUSY) return error.AlreadyRunning;
    if (rc == pal.OPEN_CLASS_FAILED) return error.ClassFailed;
    if (rc == pal.OPEN_WINDOW_FAILED) return error.WindowFailed;
    if (rc == pal.OPEN_TRAY_FAILED) return error.TrayFailed;

    g_resident.hwnd = pal.windowHandle();
    i = 0;
    while (i < tasks.len) : (i += 1) {
        g_ctxs[i].hwnd = g_resident.hwnd;
        tasks[i].init(&g_ctxs[i]) catch |e| {
            pal.close();
            g_resident.running = false;
            return e;
        };
    }
    return &g_resident;
}

pub fn openTest(tasks: []const Task, ctxs: []Ctx) *Resident {
    var n: usize = tasks.len;
    if (ctxs.len < n) n = ctxs.len;

    g_resident = Resident{
        .tasks = tasks,
        .ctxs = ctxs[0..n],
        .count = n,
        .hwnd = nullVoid(),
        .is_test = true,
        .running = true,
        .quitting = false,
        .menu = undefined,
        .menu_count = 0,
        .pids = undefined,
        .pid_count = 0,
        .handles = undefined,
    };

    var i: usize = 0;
    while (i < n) : (i += 1) {
        ctxs[i].r = &g_resident;
        ctxs[i].index = @intCast(u32, i);
        ctxs[i].hwnd = nullVoid();
        tasks[i].init(&ctxs[i]) catch {};
    }
    return &g_resident;
}

pub fn run(r: *Resident) void {
    if (r.is_test) return;
    if (@isWindows()) pal.run();
}

pub fn close(r: *Resident) void {
    r.running = false;
    if (r.is_test) return;
    if (@isWindows()) pal.close();
}

pub fn trayTip(r: *Resident, text: []const u8) bool {
    if (r.is_test) return false;
    if (@isWindows()) {
        return pal.trayTip(text);
    } else {
        return false;
    }
}

pub fn menuAdd(r: *Resident, id: u32, text: []const u8) bool {
    if (r.is_test) return false;
    if (@isWindows()) {
        return pal.menuAdd(id, text);
    } else {
        return false;
    }
}

pub fn timerSet(r: *Resident, id: u32, ms: u32) bool {
    if (r.is_test) return false;
    if (@isWindows()) {
        return pal.timerSet(id, ms);
    } else {
        return false;
    }
}

// --- Resident QR window (P5-M4A Task 4) ------------------------------------
//
// The resident owns one non-blocking QR window. showQrWindow opens a pixel
// window sized to the QR modules + quiet zone + one caption text row, draws
// once, and returns; the resident loop calls pollQrWindow each iteration to
// drain that window's events, so no nested GetMessage pump is ever started.
// std_gfx_px/std_gfx_pal own the window and GDI resources; renderQrDib is a
// pure caller-buffer DIB writer used only for the BMP fallback and fixtures.

pub const QR_DIB_MAX_BYTES: usize = 512 * 4 * 512;

const QR_MAX_DIM: u32 = 512;

// 24-bit bottom-up DIB: image row y at memory row (dim - 1 - y), each row
// aligned up to 4 bytes. Pure: no allocation, no static DIB, returns the
// exact byte count or 0 when the scale exceeds the 512-pixel cap, the buffer
// is too small, or the requested size overflows the DIB budget.
pub fn renderQrDib(qr: *const qr_mod.QrCode, scale: u32, out: []u8) usize {
    if (scale == 0) return 0;
    const n32: u32 = @intCast(u32, qr.size);
    const cells: u32 = n32 + 8;
    if (scale > QR_MAX_DIM / cells) return 0;

    const dim: usize = @intCast(usize, cells * scale);
    const stride: usize = ((dim * 3 + 3) / 4) * 4;
    const need: usize = stride * dim;
    if (need == 0 or need > out.len or need > QR_DIB_MAX_BYTES) return 0;

    const mods: [*]const u8 = @ptrCast([*]const u8, &qr.modules);
    const n: usize = @intCast(usize, n32);
    const s: usize = @intCast(usize, scale);
    const edge: usize = 4 + n;

    var i: usize = 0;
    while (i < need) : (i += 1) out[i] = 0xFF;

    var y: usize = 0;
    while (y < dim) : (y += 1) {
        const cy: usize = y / s;
        if (cy < 4 or cy >= edge) continue;
        const row: usize = dim - 1 - y;
        const roff: usize = row * stride;
        var x: usize = 0;
        while (x < dim) : (x += 1) {
            const cx: usize = x / s;
            if (cx < 4 or cx >= edge) continue;
            if (mods[(cy - 4) * qr_mod.MAX_MODULES + (cx - 4)] != 0) {
                const off: usize = roff + x * 3;
                out[off] = 0;
                out[off + 1] = 0;
                out[off + 2] = 0;
            }
        }
    }
    return need;
}

// Open a non-blocking QR window. The window, its integer scale, the module
// fills, and the caption glyph run live in the Win32 PAL (std_gfx_px owns the
// resources); this entry returns as soon as the frame is drawn.
pub fn showQrWindow(r: *Resident, url: []const u8, caption: []const u8) ResError!void {
    if (!r.running) return error.WindowFailed;
    if (@isWindows()) {
        if (!pal.qrShow(url, caption)) return error.WindowFailed;
    } else {
        return error.WindowFailed;
    }
}

// Drain the QR window queue without a second pump: the PAL polls the shared
// std_gfx_px queue, never a blocking GetMessage loop. Returns true when at
// least one event was processed. Esc, a close, or a left click closes it.
pub fn pollQrWindow(r: *Resident) bool {
    _ = r;
    if (@isWindows()) return pal.qrPoll();
    return false;
}

pub fn closeQrWindow(r: *Resident) void {
    _ = r;
    if (@isWindows()) pal.qrClose();
}

// --- Resident launcher (P5-M4A Task 3) -------------------------------------

fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\r' or c == '\n';
}

fn trim(s: []const u8) []const u8 {
    var a: usize = 0;
    var b: usize = s.len;
    while (a < b and isSpace(s[a])) : (a += 1) {}
    while (b > a and isSpace(s[b - 1])) : (b -= 1) {}
    return s[a..b];
}

fn strEql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn startsWith(s: []const u8, prefix: []const u8) bool {
    if (s.len < prefix.len) return false;
    var i: usize = 0;
    while (i < prefix.len) : (i += 1) {
        if (s[i] != prefix[i]) return false;
    }
    return true;
}

fn indexOf(s: []const u8, c: u8) ?usize {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == c) return i;
    }
    return null;
}

fn parseU32(s: []const u8, out: *u32) bool {
    if (s.len == 0) return false;
    var v: u64 = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c < '0' or c > '9') return false;
        v = v * 10 + @intCast(u64, c - '0');
        if (v > @intCast(u64, 0xFFFFFFFF)) return false;
    }
    out.* = @intCast(u32, v);
    return true;
}

fn parseBool(s: []const u8, out: *bool) bool {
    if (strEql(s, "1") or strEql(s, "true") or strEql(s, "yes") or strEql(s, "on")) {
        out.* = true;
        return true;
    }
    if (strEql(s, "0") or strEql(s, "false") or strEql(s, "no") or strEql(s, "off")) {
        out.* = false;
        return true;
    }
    return false;
}

fn parseMode(s: []const u8, out: *LaunchMode) bool {
    if (strEql(s, "in_process")) {
        out.* = LaunchMode.in_process;
        return true;
    }
    if (strEql(s, "spawn_wait")) {
        out.* = LaunchMode.spawn_wait;
        return true;
    }
    if (strEql(s, "spawn_detached")) {
        out.* = LaunchMode.spawn_detached;
        return true;
    }
    return false;
}

fn copyField(src: []const u8, out: []u8) bool {
    if (src.len >= out.len) return false;
    var i: usize = 0;
    while (i < src.len) : (i += 1) out[i] = src[i];
    out[src.len] = 0;
    return true;
}

fn zeroBytes(b: []u8) void {
    var i: usize = 0;
    while (i < b.len) : (i += 1) b[i] = 0;
}

fn menuClear(m: *MenuItem) void {
    zeroBytes(m.label[0..]);
    zeroBytes(m.exe[0..]);
    zeroBytes(m.args[0..]);
    m.command_id = 0;
    m.mode = LaunchMode.in_process;
    m.timeout_ms = 0;
    m.singleton = false;
}

// Parse `[menu.N]` INI sections. Section numbers are 0..7 and unique; every
// section must set a non-empty exe. Unknown keys and non-menu sections are
// ignored; a malformed menu section, unknown mode, duplicate number, or
// oversized field is MenuParse.
pub fn residentMenuLoad(r: *Resident, ini_path: []const u8) ResError!void {
    var abuf: [4096]u8 = undefined;
    var a = arena_mod.init(abuf[0..]);
    const data = file.readAll(&a, ini_path) catch return error.MenuParse;

    r.menu_count = 0;

    var seen: [8]bool = undefined;
    var si: usize = 0;
    while (si < seen.len) : (si += 1) seen[si] = false;

    var cur: i32 = -1;
    var pos: usize = 0;
    while (pos < data.len) {
        var end = pos;
        while (end < data.len and data[end] != '\n') : (end += 1) {}
        const t = trim(data[pos..end]);
        pos = end + 1;
        if (t.len == 0) continue;
        if (t[0] == '#' or t[0] == ';') continue;

        if (t[0] == '[') {
            if (t[t.len - 1] != ']') return error.MenuParse;
            const inner = trim(t[1 .. t.len - 1]);
            if (startsWith(inner, "menu.")) {
                var num: u32 = 0;
                if (!parseU32(inner[5..], &num)) return error.MenuParse;
                if (num >= 8) return error.MenuParse;
                if (seen[num]) return error.MenuParse;
                if (r.menu_count >= r.menu.len) return error.MenuParse;
                seen[num] = true;
                const slot: usize = r.menu_count;
                menuClear(&r.menu[slot]);
                r.menu_count += 1;
                cur = @intCast(i32, slot);
            } else {
                cur = -1;
            }
            continue;
        }

        if (cur < 0) continue;
        const eq_opt = indexOf(t, '=');
        if (eq_opt) |eq| {
            const key = trim(t[0..eq]);
            const val = trim(t[eq + 1 ..]);
            const slot: usize = @intCast(usize, cur);
            if (strEql(key, "label")) {
                if (!copyField(val, r.menu[slot].label[0..])) return error.MenuParse;
            } else if (strEql(key, "exe")) {
                if (!copyField(val, r.menu[slot].exe[0..])) return error.MenuParse;
            } else if (strEql(key, "args")) {
                if (!copyField(val, r.menu[slot].args[0..])) return error.MenuParse;
            } else if (strEql(key, "command_id")) {
                if (!parseU32(val, &r.menu[slot].command_id)) return error.MenuParse;
            } else if (strEql(key, "mode")) {
                if (!parseMode(val, &r.menu[slot].mode)) return error.MenuParse;
            } else if (strEql(key, "timeout_ms")) {
                if (!parseU32(val, &r.menu[slot].timeout_ms)) return error.MenuParse;
            } else if (strEql(key, "singleton")) {
                if (!parseBool(val, &r.menu[slot].singleton)) return error.MenuParse;
            }
        }
    }

    var mi: usize = 0;
    while (mi < r.menu_count) : (mi += 1) {
        if (r.menu[mi].exe[0] == 0) return error.MenuParse;
    }
}

fn cstrLen(b: []const u8) usize {
    var i: usize = 0;
    while (i < b.len and b[i] != 0) : (i += 1) {}
    return i;
}

// Executable directory for the spawn. Windows uses std_shell.exeDir; POSIX
// returns "." (the Linux fixture only needs a stable explicit cwd).
fn fillExeDir(out: []u8) usize {
    if (@isWindows()) {
        var abuf: [4096]u8 = undefined;
        var a = arena_mod.init(abuf[0..]);
        const d = shell.exeDir(&a) catch return 0;
        if (d.len + 1 > out.len) return 0;
        var i: usize = 0;
        while (i < d.len) : (i += 1) out[i] = d[i];
        out[d.len] = 0;
        return d.len;
    } else {
        if (out.len < 2) return 0;
        out[0] = '.';
        out[1] = 0;
        return 1;
    }
}

// Build cwd (exe dir), NUL-terminated executable path, quoted command line,
// and a zeroed STARTUPINFOA (cb = 68). Resident owns the scratch buffers.
fn buildLaunchBuffers(item: *const MenuItem) LaunchError!void {
    const exe_len = cstrLen(item.exe[0..]);
    if (exe_len == 0) return error.PathFailed;

    const dir_len = fillExeDir(g_launch_dir[0..]);
    if (dir_len == 0) return error.PathFailed;

    var p: usize = 0;
    var i: usize = 0;
    while (i < dir_len) : (i += 1) {
        if (p + 1 >= g_launch_path.len) return error.PathFailed;
        g_launch_path[p] = g_launch_dir[i];
        p += 1;
    }
    var sep: u8 = '/';
    if (@isWindows()) sep = '\\';
    if (p + 1 >= g_launch_path.len) return error.PathFailed;
    g_launch_path[p] = sep;
    p += 1;
    i = 0;
    while (i < exe_len) : (i += 1) {
        if (p + 1 >= g_launch_path.len) return error.PathFailed;
        g_launch_path[p] = item.exe[i];
        p += 1;
    }
    g_launch_path[p] = 0;

    var c: usize = 0;
    if (c + 1 >= g_launch_cmd.len) return error.PathFailed;
    g_launch_cmd[c] = '"';
    c += 1;
    i = 0;
    while (i < p) : (i += 1) {
        if (c + 1 >= g_launch_cmd.len) return error.PathFailed;
        g_launch_cmd[c] = g_launch_path[i];
        c += 1;
    }
    if (c + 1 >= g_launch_cmd.len) return error.PathFailed;
    g_launch_cmd[c] = '"';
    c += 1;

    const args_len = cstrLen(item.args[0..]);
    if (args_len > 0) {
        if (c + 1 >= g_launch_cmd.len) return error.PathFailed;
        g_launch_cmd[c] = ' ';
        c += 1;
        i = 0;
        while (i < args_len) : (i += 1) {
            if (c + 1 >= g_launch_cmd.len) return error.PathFailed;
            g_launch_cmd[c] = item.args[i];
            c += 1;
        }
    }
    g_launch_cmd[c] = 0;

    zeroBytes(g_launch_startup[0..]);
    g_launch_startup[0] = @intCast(u8, STARTUPINFO_BYTES);
}

fn reapExited(r: *Resident, launch_io: *const LaunchIo) void {
    var i: usize = 0;
    while (i < r.pid_count) {
        if (launch_io.wait(r.handles[i], 0) == os.WAIT_OBJECT_0) {
            launch_io.close(r.handles[i]);
            var j: usize = i;
            while (j + 1 < r.pid_count) : (j += 1) {
                r.pids[j] = r.pids[j + 1];
                r.handles[j] = r.handles[j + 1];
            }
            r.pid_count -= 1;
        } else {
            i += 1;
        }
    }
}

pub fn residentLaunch(r: *Resident, item: *const MenuItem, launch_io: *const LaunchIo) LaunchError!u32 {
    if (item.mode == LaunchMode.in_process) {
        dispatchMessage(r, WM_COMMAND, item.command_id, 0);
        return item.command_id;
    }

    buildLaunchBuffers(item) catch |e| {
        if (e == error.PathFailed) io.write("resident launch: path failed\n");
        return e;
    };

    reapExited(r, launch_io);
    if (item.singleton and r.pid_count != 0) {
        io.write("resident launch: already running\n");
        return error.AlreadyRunning;
    }

    const flags: u32 = os.CREATE_NO_WINDOW;
    const app: *const void = @ptrCast(*const void, &g_launch_path[0]);
    const cmd: [*]u8 = @ptrCast([*]u8, &g_launch_cmd[0]);
    const cwd: *const void = @ptrCast(*const void, &g_launch_dir[0]);
    const startup: *void = @ptrCast(*void, &g_launch_startup[0]);

    if (item.mode == LaunchMode.spawn_wait) {
        var proc: ProcessInfo = undefined;
        const rc = launch_io.spawn(app, cmd, cwd, startup, @ptrCast(*void, &proc), flags);
        if (rc == 0) {
            io.write("resident launch: spawn failed\n");
            return error.SpawnFailed;
        }
        const handle: *void = proc.hProcess;
        const w = launch_io.wait(handle, item.timeout_ms);
        if (w != os.WAIT_OBJECT_0) {
            launch_io.terminate(handle);
            _ = launch_io.wait(handle, @intCast(u32, 5000));
            _ = launch_io.exit_code(handle);
            launch_io.close(handle);
            io.write("resident launch: timed out\n");
            return error.TimedOut;
        }
        const code = launch_io.exit_code(handle);
        launch_io.close(handle);
        return code;
    }

    // spawn_detached
    if (r.pid_count >= r.handles.len) {
        io.write("resident launch: spawn failed\n");
        return error.SpawnFailed;
    }
    const slot: usize = r.pid_count;
    const proc: *ProcessInfo = &g_proc_infos[slot];
    const rc = launch_io.spawn(app, cmd, cwd, startup, @ptrCast(*void, proc), flags);
    if (rc == 0) {
        io.write("resident launch: spawn failed\n");
        return error.SpawnFailed;
    }
    r.pids[slot] = proc.dwProcessId;
    r.handles[slot] = proc.hProcess;
    r.pid_count += 1;
    return proc.dwProcessId;
}

pub fn dispatchMessage(r: *Resident, msg: u32, wparam: u32, lparam: i32) void {
    if (msg == WM_TIMER) {
        const id: usize = @intCast(usize, wparam);
        if (id < r.count) r.tasks[id].tick(&r.ctxs[id]);
        return;
    }

    if (msg == WM_COMMAND) {
        var i: usize = 0;
        while (i < r.count) : (i += 1) {
            r.tasks[i].command(&r.ctxs[i], wparam);
        }
        return;
    }

    if (msg == WM_SOCKET or msg == WM_HOTKEY) {
        var i: usize = 0;
        while (i < r.count) : (i += 1) {
            r.tasks[i].message(&r.ctxs[i], msg, wparam, lparam);
        }
        return;
    }

    if (msg == WM_QUERYENDSESSION) {
        var i: usize = 0;
        while (i < r.count) : (i += 1) {
            r.tasks[i].shutdown(&r.ctxs[i]);
        }
        return;
    }

    if (msg == WM_ENDSESSION) {
        r.running = false;
        return;
    }

    if (msg == WM_DESTROY) {
        r.quitting = true;
        r.running = false;
        return;
    }
}
