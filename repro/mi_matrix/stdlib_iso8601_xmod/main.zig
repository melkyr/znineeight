// stdlib_iso8601_xmod — STDLIB std_time ISO8601 UTC formatting GREEN fixture.
//
// Contract: formatIso8601Utc writes YYYY-MM-DDTHH:MM:SSZ (20 bytes) into the
// caller buffer and refuses a buffer shorter than 21 bytes; formatIso8601UtcMillis
// writes YYYY-MM-DDTHH:MM:SS.000Z (24 bytes, millis fixed 000) and refuses a
// buffer shorter than 25 bytes. Pre-1970 (and beyond the 2038 signed-32-bit
// window) values return null. A refusal returns null and writes NOTHING.
//
// GREEN (deterministic byte-exact stdout, RUNRC=0):
// 1970-01-01T00:00:00Z 1970-01-01T00:00:00.000Z
// 2000-01-01T00:00:00Z 2000-01-01T00:00:00.000Z
// 2026-01-01T00:00:00Z 2026-01-01T00:00:00.000Z
// 2000-02-29T12:34:56Z 2000-02-29T12:34:56.000Z
// 2038-01-19T03:14:07Z 2038-01-19T03:14:07.000Z
// guard=ok
const std = @import("std");
const time = @import("std_time.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn eql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn emitSample(u: i64, want_s: []const u8, want_ms: []const u8) void {
    var sbuf: [21]u8 = undefined;
    const s = time.formatIso8601Utc(u, sbuf[0..]) orelse @panic("seconds null");
    ck(s.len == 20, "seconds length");
    ck(eql(s, want_s), "seconds text");

    var mbuf: [25]u8 = undefined;
    const ms = time.formatIso8601UtcMillis(u, mbuf[0..]) orelse @panic("millis null");
    ck(ms.len == 24, "millis length");
    ck(eql(ms, want_ms), "millis text");

    std.io.write(s);
    std.io.writeByte(' ');
    std.io.write(ms);
    std.io.writeByte('\n');
}

fn expectReject(u: i64) void {
    var sbuf: [21]u8 = undefined;
    ck(time.formatIso8601Utc(u, sbuf[0..]) == null, "seconds reject");
    var mbuf: [25]u8 = undefined;
    ck(time.formatIso8601UtcMillis(u, mbuf[0..]) == null, "millis reject");
}

fn expectSmallSeconds(u: i64) void {
    var buf: [21]u8 = undefined;
    var i: usize = 0;
    while (i < buf.len) : (i += 1) buf[i] = 0xAA;
    ck(time.formatIso8601Utc(u, buf[0..20]) == null, "seconds too small null");
    var j: usize = 0;
    while (j < buf.len) : (j += 1) ck(buf[j] == 0xAA, "seconds too small no write");
}

fn expectSmallMillis(u: i64) void {
    var buf: [25]u8 = undefined;
    var i: usize = 0;
    while (i < buf.len) : (i += 1) buf[i] = 0xAA;
    ck(time.formatIso8601UtcMillis(u, buf[0..24]) == null, "millis too small null");
    var j: usize = 0;
    while (j < buf.len) : (j += 1) ck(buf[j] == 0xAA, "millis too small no write");
}

pub fn main() void {
    emitSample(0, "1970-01-01T00:00:00Z", "1970-01-01T00:00:00.000Z");
    emitSample(946684800, "2000-01-01T00:00:00Z", "2000-01-01T00:00:00.000Z");
    emitSample(1767225600, "2026-01-01T00:00:00Z", "2026-01-01T00:00:00.000Z");
    emitSample(951827696, "2000-02-29T12:34:56Z", "2000-02-29T12:34:56.000Z");
    emitSample(2147483647, "2038-01-19T03:14:07Z", "2038-01-19T03:14:07.000Z");

    expectReject(-1);
    expectReject(2147483648);

    expectSmallSeconds(0);
    expectSmallMillis(0);

    std.io.write("guard=ok\n");
}
