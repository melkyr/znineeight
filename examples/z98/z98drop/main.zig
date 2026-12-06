// main.zig -- z98drop: foreground LAN upload/download for P5-M2 (spec §9.2).
//
// `z98drop` runs the shared drop engine under one std_resident task with no
// tray. The foreground driver uses a non-blocking listener and std_net.select;
// the resident task fan-out supplies the one task and its 1 s housekeeping
// tick. Logs go to drop.log in the writable directory, never stdout.
//
// Z98 subset only; direct imports (no std barrel beyond std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const os = @import("std_os.zig");
const shell = @import("std_shell.zig");
const resident = @import("std_resident.zig");
const drop = @import("drop.zig");

const ARENA_BUF: usize = 65536;
const EXIT_FAIL: i32 = 1;
const EXIT_OK: i32 = 0;

var g_arena_buf: [ARENA_BUF]u8 = undefined;
var g_drop: drop.Drop = undefined;

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn dropInit(ctx: *resident.Ctx) resident.ResError!void {
    _ = ctx;
}

fn dropTick(ctx: *resident.Ctx) void {
    _ = ctx;
    drop.tick(&g_drop);
}

fn dropCommand(ctx: *resident.Ctx, id: u32) void {
    _ = ctx;
    _ = id;
}

fn dropMessage(ctx: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = ctx;
    if (msg == resident.WM_SOCKET) drop.asyncEvent(&g_drop, wparam, lparam);
}

fn dropShutdown(ctx: *resident.Ctx) void {
    _ = ctx;
    drop.shutdown(&g_drop);
}

fn writableBase(arena: *arena_mod.Arena) []const u8 {
    return shell.writableDir(arena) catch return "";
}

fn initDrop(base: []const u8) bool {
    drop.init(&g_drop, base, nullVoid()) catch return false;
    drop.setConsole(&g_drop, true);
    drop.announceListen(&g_drop);
    return true;
}

fn run(base: []const u8) void {
    if (!initDrop(base)) os.exit(EXIT_FAIL);


    var ctxs: [1]resident.Ctx = undefined;
    const tasks = [_]resident.Task{
        resident.Task{
            .name = "drop",
            .init = dropInit,
            .tick = dropTick,
            .command = dropCommand,
            .message = dropMessage,
            .shutdown = dropShutdown,
        },
    };
    const r = resident.openTest(tasks[0..], ctxs[0..]);

    while (r.running) {
        resident.dispatchMessage(r, resident.WM_TIMER, 0, 0);
        drop.poll(&g_drop, 500);
    }

    drop.shutdown(&g_drop);
    os.exit(EXIT_OK);
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    var arena = arena_mod.init(g_arena_buf[0..]);
    const base = writableBase(&arena);
    if (base.len == 0) os.exit(EXIT_FAIL);
    run(base);
}
