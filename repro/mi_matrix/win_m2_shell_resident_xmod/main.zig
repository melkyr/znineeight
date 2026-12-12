const resident = @import("std_resident.zig");
const shell = @import("std_shell.zig");

fn taskInit(ctx: *resident.Ctx) resident.ResError!void {
    _ = ctx;
}

fn taskTick(ctx: *resident.Ctx) void {
    _ = ctx;
}

fn taskCommand(ctx: *resident.Ctx, id: u32) void {
    _ = ctx;
    _ = id;
}

fn taskMessage(ctx: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = ctx;
    _ = msg;
    _ = wparam;
    _ = lparam;
}

fn taskShutdown(ctx: *resident.Ctx) void {
    _ = ctx;
}

const tasks = [_]resident.Task{
    resident.Task{
        .name = "probe",
        .init = taskInit,
        .tick = taskTick,
        .command = taskCommand,
        .message = taskMessage,
        .shutdown = taskShutdown,
    },
};

pub fn main() void {
    var ctxs: [1]resident.Ctx = undefined;
    const r = resident.openTest(tasks[0..], ctxs[0..]);
    resident.dispatchMessage(r, resident.WM_TIMER, 0, 0);
    shell.ensureDir("C:\\P5T10") catch {};
}
