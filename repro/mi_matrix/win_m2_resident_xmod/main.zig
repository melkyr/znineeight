// win_m2_resident_xmod — resident PAL compile/link proof (P5-M2 Task 5).
//
// This program is Windows-only evidence: it imports std_resident, supplies a
// fake task table, and references the public open/tray/menu/timer/close path so
// the Win32 window, tray, menu, mutex, and timer bindings are emitted and
// linked. It is cross-built, not run under the native fixture gate.
const resident = @import("std_resident.zig");
const io = @import("std_io.zig");

fn initTask(c: *resident.Ctx) resident.ResError!void {
    _ = c;
}

fn tickTask(c: *resident.Ctx) void {
    _ = c;
}

fn commandTask(c: *resident.Ctx, id: u32) void {
    _ = c;
    _ = id;
}

fn messageTask(c: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = c;
    _ = msg;
    _ = wparam;
    _ = lparam;
}

fn shutdownTask(c: *resident.Ctx) void {
    _ = c;
}

pub fn main() void {
    var tasks: [1]resident.Task = [1]resident.Task{
        resident.Task{
            .name = "cross",
            .init = initTask,
            .tick = tickTask,
            .command = commandTask,
            .message = messageTask,
            .shutdown = shutdownTask,
        },
    };

    const r = resident.open("Z98ResidentCross", tasks[0..]) catch |e| {
        if (e == error.AlreadyRunning) return;
        @panic("resident open");
    };
    _ = resident.trayTip(r, "z98res cross");
    _ = resident.menuAdd(r, 101, "Exit");
    _ = resident.timerSet(r, 1, 1000);
    resident.close(r);
    io.write("resident cross ok\n");
}
