// stdlib_time_date_rfc3339_xmod — STDLIB std_time RFC 3339/ISO-8601 parser
// GREEN fixture.
//
// Covers Atom/RSS updated timestamps:
//   - UTC `Z`, lowercase `t`/`z`, fractional seconds (truncated to whole
//     seconds), numeric `+HH:MM` / `-HH:MM` offsets, leap day, epoch/max bounds,
//     and offset-boundary conversion into range;
//   - malformed/out-of-range rejection: missing zone, invalid calendar fields,
//     bad fractions, bad offsets, trailing data, before-epoch/after-max dates.
//
// GREEN (contract): deterministic byte-exact stdout with the parsed epochs and
// final `rfc3339 ok\n` (RUNRC=0).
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
    const got = time.parseRfc3339(src) orelse @panic(what);
    ck(got == want, what);
    writeI64(got);
    std.io.writeByte('\n');
}

fn nullCase(src: []const u8, what: []const u8) void {
    const got = time.parseRfc3339(src);
    ck(got == null, what);
}

pub fn main() void {
    validCase("1970-01-01T00:00:00Z", 0, "epoch");
    validCase("2000-01-01T00:00:00Z", 946684800, "y2k");
    validCase("2006-01-02T15:04:05Z", 1136214245, "atom date");
    validCase("2006-01-02T15:04:05.123456Z", 1136214245, "fractional truncated");
    validCase("2006-01-02T15:04:05+02:00", 1136207045, "positive offset");
    validCase("2006-01-02T15:04:05-05:00", 1136232245, "negative offset");
    validCase("2000-01-01T00:00:00+01:00", 946681200, "offset subtracts");
    validCase("2000-01-01T00:00:00-01:00", 946688400, "offset adds");
    validCase("2006-01-02t15:04:05z", 1136214245, "lowercase t z");
    validCase("2024-02-29T12:34:56Z", 1709210096, "leap day");
    validCase("2038-01-19T03:14:07Z", 2147483647, "max unix");
    validCase("2038-01-19T04:14:07+01:00", 2147483647, "offset brings into range");

    nullCase("", "empty");
    nullCase("2006-01-02T15:04:05", "missing zone");
    nullCase("2006-01-02 15:04:05Z", "space separator");
    nullCase("2006-01-02T15:04Z", "missing seconds");
    nullCase("2006-1-02T15:04:05Z", "one digit month");
    nullCase("2006-02-30T15:04:05Z", "feb 30");
    nullCase("2023-02-29T15:04:05Z", "non-leap feb 29");
    nullCase("2006-13-02T15:04:05Z", "month 13");
    nullCase("2006-00-02T15:04:05Z", "month 00");
    nullCase("2006-01-00T15:04:05Z", "day 00");
    nullCase("2006-01-02T24:00:00Z", "hour 24");
    nullCase("2006-01-02T15:60:00Z", "minute 60");
    nullCase("2006-01-02T15:04:60Z", "second 60");
    nullCase("2006-01-02T15:04:05.Z", "empty fraction");
    nullCase("2006-01-02T15:04:05.12aZ", "bad fraction");
    nullCase("2006-01-02T15:04:05+24:00", "offset hour 24");
    nullCase("2006-01-02T15:04:05+05:60", "offset minute 60");
    nullCase("2006-01-02T15:04:05+0500", "offset no colon");
    nullCase("2006-01-02T15:04:05+5:00", "offset one digit hour");
    nullCase("2006-01-02T15:04:05Zx", "trailing junk");
    nullCase(" 2006-01-02T15:04:05Z", "leading space");
    nullCase("1969-12-31T23:59:59Z", "before epoch");
    nullCase("1970-01-01T00:00:00+01:00", "offset before epoch");
    nullCase("2038-01-19T03:14:08Z", "past max unix");
    nullCase("2038-01-19T03:14:07-01:00", "offset past max unix");
    nullCase("2100-01-01T00:00:00Z", "year 2100 out of range");
    nullCase("2006-01-02T15:04:0aZ", "non-digit second");

    std.io.write("rfc3339 ok\n");
}
