// stdlib_time_date_http_xmod — STDLIB std_time RFC 1123 HTTP-date parser GREEN
// fixture.
//
// Covers DAV getlastmodified / RSS pubDate RFC 1123 forms (GMT), known epochs,
// epoch/max boundaries, leap day, and malformed/out-of-range rejection:
//   - bad/missing weekday, month, day-of-month, hour/minute/second;
//   - single-digit day, missing GMT, extra trailing bytes, lowercase gmt;
//   - dates before 1970 and past 2038-01-19T03:14:07Z.
//
// GREEN (contract): deterministic byte-exact stdout with the parsed epochs and
// final `rfc1123 ok\n` (RUNRC=0).
const std = @import("std");
const time = @import("std_time.zig");

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn writeI64(v: i64) void {
    if (v < 0) @panic("negative");
    if (v == 0) {
        std.io.writeByte('0');
        return;
    }
    var buf: [20]u8 = undefined;
    var n: usize = 0;
    var x: u64 = @intCast(u64, v);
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

fn validCase(src: []const u8, want: i64, what: []const u8) void {
    const got = time.parseRfc1123HttpDate(src) orelse @panic(what);
    ck(got == want, what);
    writeI64(got);
    std.io.writeByte('\n');
}

fn nullCase(src: []const u8, what: []const u8) void {
    const got = time.parseRfc1123HttpDate(src);
    ck(got == null, what);
}

pub fn main() void {
    validCase("Sun, 06 Nov 1994 08:49:37 GMT", 784111777, "rfc1123 example");
    validCase("Thu, 01 Jan 1970 00:00:00 GMT", 0, "epoch");
    validCase("Tue, 19 Jan 2038 03:14:07 GMT", 2147483647, "max i32 time");
    validCase("Sat, 01 Jan 2000 00:00:00 GMT", 946684800, "y2k");
    validCase("Mon, 02 Jan 2006 15:04:05 GMT", 1136214245, "rss date");
    validCase("Wed, 21 Oct 2015 07:28:00 GMT", 1445412480, "dav date");
    validCase("Thu, 29 Feb 2024 12:34:56 GMT", 1709210096, "leap day");

    nullCase("", "empty");
    nullCase("Sun, 06 Nov 1994 08:49:37", "missing gmt");
    nullCase("Sun, 06 Nov 1994 08:49:37 gmt", "lowercase gmt");
    nullCase("Sun, 06 Nov 1994 08:49:37 UTC", "wrong zone");
    nullCase("Mon, 06 Nov 1994 08:49:37 GMT", "wrong weekday");
    nullCase("Xxx, 06 Nov 1994 08:49:37 GMT", "bad weekday");
    nullCase("Sun, 06 Foo 1994 08:49:37 GMT", "bad month");
    nullCase("Sun, 6 Nov 1994 08:49:37 GMT", "one digit day");
    nullCase("Sun, 06 Nov 199 08:49:37 GMT", "short year");
    nullCase("Sun, 31 Apr 2024 08:49:37 GMT", "april 31");
    nullCase("Sun, 30 Feb 2024 08:49:37 GMT", "feb 30");
    nullCase("Sun, 29 Feb 2023 08:49:37 GMT", "non-leap feb 29");
    nullCase("Sun, 06 Nov 1994 24:00:00 GMT", "hour 24");
    nullCase("Sun, 06 Nov 1994 23:60:00 GMT", "minute 60");
    nullCase("Sun, 06 Nov 1994 23:59:60 GMT", "second 60");
    nullCase("Sun, 06 Nov 1994 08:49:37 GMTx", "trailing junk");
    nullCase(" Sun, 06 Nov 1994 08:49:37 GMT", "leading space");
    nullCase("Sun, 06 Nov 1994 08:49:37 GMT ", "trailing space");
    nullCase("Wed, 31 Dec 1969 23:59:59 GMT", "before epoch");
    nullCase("Tue, 19 Jan 2038 03:14:08 GMT", "past max unix");
    nullCase("Sat, 01 Jan 2100 00:00:00 GMT", "year 2100 out of range");
    nullCase("Sun, 06 Nov 1994 08:4a:37 GMT", "non-digit");

    std.io.write("rfc1123 ok\n");
}
