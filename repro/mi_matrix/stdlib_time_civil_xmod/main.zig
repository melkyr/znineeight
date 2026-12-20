// stdlib_time_civil_xmod — STDLIB std_time (M1 §8.1) UTC civil conversion
// GREEN fixture.
//
// Contract (M1 spec §8.1): unixToSystemTime converts bounded UTC seconds
// (0..2147483647) to a proleptic-Gregorian SystemTime with the Hinnant
// days_from_civil/civil_from_days algorithm; weekday is 0=Sunday..6=Saturday;
// systemTimeToUnix validates calendar fields (month 13, day 32, hour 24 are
// rejected) and round-trips the sample values. The fixture never calls
// setWallClockUnix: CI must not mutate the host clock.
//
// GREEN (contract): deterministic byte-exact stdout (RUNRC=0):
// 0 1970-01-01 4
// 946684800 2000-01-01 6
// 1767225600 2026-01-01 4
// 2082758400 2036-01-01 2
// 2147483647 2038-01-19 2
// roundtrip=ok
const std = @import("std");
const time = @import("std_time.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn writeU64(v: u64) void {
    if (v == 0) {
        std.io.writeByte('0');
        return;
    }
    var buf: [20]u8 = undefined;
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

fn writePadded(v: i32, width: usize) void {
    var buf: [12]u8 = undefined;
    var n: usize = 0;
    var x: u32 = @intCast(u32, v);
    if (x == 0) {
        buf[0] = '0';
        n = 1;
    } else {
        while (x > 0) {
            buf[n] = '0' + @intCast(u8, x % 10);
            n += 1;
            x = x / 10;
        }
    }
    var pad: usize = 0;
    while (n + pad < width) : (pad += 1) {
        std.io.writeByte('0');
    }
    while (n > 0) {
        n -= 1;
        std.io.writeByte(buf[n]);
    }
}

fn writeDate(st: time.SystemTime) void {
    writePadded(st.year, 4);
    std.io.writeByte('-');
    writePadded(st.month, 2);
    std.io.writeByte('-');
    writePadded(st.day, 2);
}

fn expectInvalid(st: time.SystemTime, what: []const u8) void {
    _ = time.systemTimeToUnix(st) catch |e| {
        ck(e == error.InvalidCalendar, what);
        return;
    };
    ck(false, what);
}

pub fn main() void {
    const samples = [_]i64{ 0, 946684800, 1767225600, 2082758400, 2147483647 };
    var i: usize = 0;
    while (i < samples.len) : (i += 1) {
        const u = samples[i];
        const st = time.unixToSystemTime(u) catch @panic("unixToSystemTime");
        writeU64(@intCast(u64, u));
        std.io.writeByte(' ');
        writeDate(st);
        std.io.writeByte(' ');
        writePadded(time.weekday(u), 1);
        std.io.writeByte('\n');
        const back = time.systemTimeToUnix(st) catch @panic("systemTimeToUnix");
        ck(back == u, "unix roundtrip");
    }

    // Invalid calendar fields are rejected before conversion.
    expectInvalid(time.SystemTime{ .year = 2000, .month = 13, .day = 1, .hour = 0, .minute = 0, .second = 0, .millis = 0 }, "month 13 rejected");
    expectInvalid(time.SystemTime{ .year = 2000, .month = 1, .day = 32, .hour = 0, .minute = 0, .second = 0, .millis = 0 }, "day 32 rejected");
    expectInvalid(time.SystemTime{ .year = 2000, .month = 1, .day = 1, .hour = 24, .minute = 0, .second = 0, .millis = 0 }, "hour 24 rejected");

    std.io.write("roundtrip=ok\n");
}
