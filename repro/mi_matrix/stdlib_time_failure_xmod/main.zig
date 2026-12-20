// stdlib_time_failure_xmod — STDLIB std_time (L1) gettimeofday-failure contract
// GREEN fixture.
//
// Contract: msFromTimeval(sec: i64, usec: i32, ok: bool) u32 is the pure
// conversion extracted from ticksMs. ticksMs passes gettimeofday's status into
// it; when that status reports failure (ok == false) the helper returns 0
// instead of converting an uninitialized timeval. The success path is the
// unchanged ticksMs arithmetic: sec*1000 + usec/1000 truncated to u32. The
// 2147483647 s / 999999 us case wraps to 0xFFFFFFFF, pinning the u32 mask.
//
// GREEN (contract): deterministic byte-exact stdout (RUNRC=0):
// ms ok 123456
// ms usec 1999
// ms fail 0
// ms fail2 0
// ms wrap 4294967295
// time failure ok
const std = @import("std");
const time = @import("std_time.zig");

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn writeU32(v: u32) void {
    if (v == 0) {
        std.io.writeByte('0');
        return;
    }
    var buf: [10]u8 = undefined;
    var n: usize = 0;
    var x = v;
    while (x > 0) {
        buf[n] = '0' + @intCast(u8, x % 10);
        n += 1;
        x = x / 10;
    }
    while (n > 0) {
        n -= 1;
        std.io.writeByte(buf[n]);
    }
}

fn emit(label: []const u8, v: u32) void {
    std.io.write("ms ");
    std.io.write(label);
    std.io.writeByte(' ');
    writeU32(v);
    std.io.writeByte('\n');
}

pub fn main() void {
    const ok1 = time.msFromTimeval(@intCast(i64, 123), @intCast(i32, 456000), true);
    const ok2 = time.msFromTimeval(@intCast(i64, 1), @intCast(i32, 999999), true);
    const fail1 = time.msFromTimeval(@intCast(i64, 0), @intCast(i32, 0), false);
    const fail2 = time.msFromTimeval(@intCast(i64, 123), @intCast(i32, 456000), false);
    const wrap = time.msFromTimeval(@intCast(i64, 2147483647), @intCast(i32, 999999), true);

    ck(ok1 == @intCast(u32, 123456), "sec*1000 + usec/1000");
    ck(ok2 == @intCast(u32, 1999), "sub-second truncation");
    ck(fail1 == @intCast(u32, 0), "failure returns zero");
    ck(fail2 == @intCast(u32, 0), "failure ignores timeval");
    ck(wrap == @intCast(u32, 4294967295), "u32 wrap mask");

    emit("ok", ok1);
    emit("usec", ok2);
    emit("fail", fail1);
    emit("fail2", fail2);
    emit("wrap", wrap);
    std.io.write("time failure ok\n");
}
