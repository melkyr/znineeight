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

// The real PAL is target-neutral only on Windows; the non-Windows arm points
// at a pure module so the Win32 file is never opened by the native fixture.
// Every std_resident_pal body remains @isWindows-guarded as well.
const pal = if (@isWindows()) @import("std_resident_pal.zig") else @import("std_mem.zig");

pub const ResError = error{
    ClassFailed,
    WindowFailed,
    TrayFailed,
    TimerFailed,
    AlreadyRunning,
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

pub const Resident = struct {
    tasks: []const Task,
    ctxs: []Ctx,
    count: usize,
    hwnd: *void,
    is_test: bool,
    running: bool,
    quitting: bool,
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

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn dispatchFromPal(owner: *void, msg: u32, wparam: u32, lparam: i32) void {
    const r: *Resident = @ptrCast(*Resident, owner);
    dispatchMessage(r, msg, wparam, lparam);
}

pub fn open(title: []const u8, tasks: []const Task) ResError!*Resident {
    if (@isWindows()) {
        if (tasks.len > MAX_TASKS) return error.WindowFailed;

        g_resident = Resident{
            .tasks = tasks,
            .ctxs = g_ctxs[0..tasks.len],
            .count = tasks.len,
            .hwnd = nullVoid(),
            .is_test = false,
            .running = true,
            .quitting = false,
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
    } else {
        return error.WindowFailed;
    }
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
