const CArgs = struct { out: *i32 };
const Ctx = struct { used: u32, capacity: u32, oom: u8 };

fn worker(a: [2][2]i32) [2][2]i32 {
    @asyncSuspend(null);
    var out: [2][2]i32 = a;
    return out;
}

fn caller(out: *i32) void {
    const got = worker([2][2]i32{
        [2]i32{ 1, 2 },
        [2]i32{ 3, 4 },
    });
    if (got[0][0] != 1 or got[0][1] != 2 or got[1][0] != 3 or got[1][1] != 4) @panic("async nested values");
    out.* = got[0][0] + got[0][1] + got[1][0] + got[1][1];
}

pub fn main() void {
    var result: i32 = 0;
    var cbuf: [1024]u8 = undefined;
    var fbuf: [1024]u8 = undefined;
    var ca: CArgs = CArgs{ .out = &result };
    var ctxp: *void = @ptrCast(*void, &cbuf);
    var ctxv: *Ctx = @ptrCast(*Ctx, &cbuf);
    ctxv.capacity = 1024;
    var args: *const void = @ptrCast(*const void, &ca);
    var frame: *void = @asyncInit(ctxp, &fbuf, caller, args);
    var more: ?*void = @asyncResume(frame, null);
    while (more != null) {
        more = @asyncResume(frame, null);
    }
    if (result != 10) @panic("async nested parameter");
}
