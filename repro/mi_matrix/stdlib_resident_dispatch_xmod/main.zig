// stdlib_resident_dispatch_xmod — pure std_resident fan-out GREEN fixture.
//
// std_resident.zig owns the public resident types and the pure dispatch path;
// std_resident_pal.zig owns the Win32 window/tray/menu/mutex calls. openTest
// constructs the static resident with no window, tray, or mutex, so this
// fixture links and runs on Linux without any Win32 symbol.
//
// Two fake tasks record init/tick/command/message/shutdown. The resident is
// driven through WM_TIMER (slot 0 tick), WM_COMMAND (every task's command),
// the synthetic WM_SOCKET message (every task's message), WM_QUERYENDSESSION
// (every task's shutdown), WM_ENDSESSION, and WM_DESTROY. Event codes are
// checked against the exact expected order before `order ok` is printed. The
// final open("proof") call forces the PAL module to be emitted on Linux and
// asserts its guarded false branch returns WindowFailed, making the nm proof
// cover the real PAL translation unit.
//
// GREEN (contract): deterministic byte-exact stdout below (RUNRC=0):
//   init 0
//   init 1
//   dispatch timer 0
//   tick 0
//   dispatch command 7
//   command 0 7
//   command 1 7
//   dispatch socket 3 4660
//   message 0 1025 3 4660
//   message 1 1025 3 4660
//   dispatch query
//   shutdown 0
//   shutdown 1
//   dispatch end
//   dispatch destroy
//   order ok
//   open WindowFailed
const resident = @import("std_resident.zig");
const io = @import("std_io.zig");

const N_TASKS: usize = 2;

var seq: [16]u8 = undefined;
var seq_n: usize = 0;

fn note(code: u8) void {
    if (seq_n < seq.len) {
        seq[seq_n] = code;
        seq_n += 1;
    }
}

fn put(s: []const u8) void {
    io.write(s);
}

fn putIdx(label: []const u8, idx: u32) void {
    put(label);
    io.printInt(@intCast(i32, idx));
    io.writeByte('\n');
}

fn putCommand(idx: u32, id: u32) void {
    put("command ");
    io.printInt(@intCast(i32, idx));
    io.write(" ");
    io.printInt(@intCast(i32, id));
    io.writeByte('\n');
}

fn putMessage(idx: u32, msg: u32, wparam: u32, lparam: i32) void {
    put("message ");
    io.printInt(@intCast(i32, idx));
    io.write(" ");
    io.printInt(@intCast(i32, msg));
    io.write(" ");
    io.printInt(@intCast(i32, wparam));
    io.write(" ");
    io.printInt(lparam);
    io.writeByte('\n');
}

fn init0(c: *resident.Ctx) resident.ResError!void {
    note(1);
    putIdx("init ", c.index);
}

fn init1(c: *resident.Ctx) resident.ResError!void {
    note(2);
    putIdx("init ", c.index);
}

fn tick0(c: *resident.Ctx) void {
    note(3);
    putIdx("tick ", c.index);
}

fn command0(c: *resident.Ctx, id: u32) void {
    note(4);
    putCommand(c.index, id);
}

fn command1(c: *resident.Ctx, id: u32) void {
    note(5);
    putCommand(c.index, id);
}

fn message0(c: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    note(6);
    putMessage(c.index, msg, wparam, lparam);
}

fn message1(c: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    note(7);
    putMessage(c.index, msg, wparam, lparam);
}

fn shutdown0(c: *resident.Ctx) void {
    note(8);
    putIdx("shutdown ", c.index);
}

fn shutdown1(c: *resident.Ctx) void {
    note(9);
    putIdx("shutdown ", c.index);
}

fn expectOrder() void {
    const want: [9]u8 = [9]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9 };
    if (seq_n != want.len) @panic("order count");
    var i: usize = 0;
    while (i < want.len) : (i += 1) {
        if (seq[i] != want[i]) @panic("order mismatch");
    }
}

fn proveOpenFails(tasks: []const resident.Task) bool {
    _ = resident.open("proof", tasks) catch |e| {
        if (e == error.WindowFailed) return true;
        return false;
    };
    return false;
}

pub fn main() void {
    var tasks: [N_TASKS]resident.Task = [N_TASKS]resident.Task{
        resident.Task{
            .name = "zero",
            .init = init0,
            .tick = tick0,
            .command = command0,
            .message = message0,
            .shutdown = shutdown0,
        },
        resident.Task{
            .name = "one",
            .init = init1,
            .tick = tick0,
            .command = command1,
            .message = message1,
            .shutdown = shutdown1,
        },
    };
    var ctxs: [N_TASKS]resident.Ctx = undefined;
    const r = resident.openTest(tasks[0..], ctxs[0..]);

    var i: usize = 0;
    while (i < N_TASKS) : (i += 1) {
        if (@ptrToInt(ctxs[i].r) != @ptrToInt(r)) @panic("ctx r");
        if (ctxs[i].index != @intCast(u32, i)) @panic("ctx index");
        if (@ptrToInt(ctxs[i].hwnd) != 0) @panic("ctx hwnd");
    }

    put("dispatch timer 0\n");
    resident.dispatchMessage(r, resident.WM_TIMER, 0, 0);
    put("dispatch command 7\n");
    resident.dispatchMessage(r, resident.WM_COMMAND, 7, 0);
    put("dispatch socket 3 4660\n");
    resident.dispatchMessage(r, resident.WM_SOCKET, 3, 4660);
    put("dispatch query\n");
    resident.dispatchMessage(r, resident.WM_QUERYENDSESSION, 0, 0);
    put("dispatch end\n");
    resident.dispatchMessage(r, resident.WM_ENDSESSION, 1, 0);
    put("dispatch destroy\n");
    resident.dispatchMessage(r, resident.WM_DESTROY, 0, 0);

    expectOrder();
    put("order ok\n");

    if (!proveOpenFails(tasks[0..])) @panic("open proof");
    put("open WindowFailed\n");
}
