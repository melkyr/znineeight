// std_time.zig — Z98 std lib L1: monotonic and wall-clock time.
//
// Contract (blueprint §3 L1): alloc no | errors no | coroutine no.
// OS specifics live in the std-side PAL std_time_pal.zig (R8); the compiler PAL
// (pal.zig / zig_pal.c) is never touched. Per-OS C prototypes come from the
// authorized std_time_prelude.h (the net_prelude.h analog).
//
// ticksMs wraps (win32 GetTickCount; ~49.7 days). highRes is the monotonic
// counter whose unit is 1/highResFreq() seconds: win32
// QueryPerformanceCounter, POSIX clock_gettime(CLOCK_MONOTONIC) when the
// target defines it, else gettimeofday (operator fix, Plan A Task 3 review).
// clockMonotonicAvailable() exposes the POSIX compile-time selection. On
// hardware without a high-res timer highRes falls back to ticksMs() * 1000
// (R6, documented and deterministic — consecutive samples are then equal,
// which the monotonicity fixture allows).

const pal = @import("std_time_pal.zig");

@cInclude("<std_time_prelude.h>");

// The null `void*` that gettimeofday's obsolete tz and time's obsolete t must
// receive (Z98 `null` is optional-only; same construction std_net uses).
fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

// win32: query the QueryPerformanceCounter/Frequency pair atomically. Returns 0
// when either query fails or the frequency is zero; otherwise stores the counter
// and frequency into the out params and returns 1. A single guard governs both,
// so highRes and highResFreq can never disagree about whether the counter is
// usable (the Plan A Task 3 review fix: previously highRes gated on QPC alone
// and highResFreq on QPF alone, so a 0 QPF could report the 1e6 fallback while
// highRes returned raw QPC counts). The @isWindows() guard keeps the QPC calls
// out of the emitted linux C (the function is emitted regardless of its
// comptime-dead call sites).
fn winQpcPair(counter: *i64, freq: *i64) u32 {
    if (@isWindows()) {
        var c: i64 = undefined;
        var f: i64 = undefined;
        const ok_c = pal.QueryPerformanceCounter(&c);
        if (ok_c == 0) return 0;
        const ok_f = pal.QueryPerformanceFrequency(&f);
        if (ok_f == 0) return 0;
        if (f == 0) return 0;
        counter.* = c;
        freq.* = f;
        return 1;
    } else {
        return 0;
    }
}

// Pure timeval -> wrapping u32 milliseconds conversion. The caller passes
// gettimeofday's status: a failed read is not a valid timestamp, so return 0
// rather than converting an uninitialized timeval. The success path is the
// ticksMs arithmetic (sec*1000 + usec/1000, truncated to u32).
pub fn msFromTimeval(sec: i64, usec: i32, ok: bool) u32 {
    if (!ok) return 0;
    const secs: u64 = @intCast(u64, sec);
    const usecs: u64 = @intCast(u64, usec);
    const ms: u64 = secs * @intCast(u64, 1000) + usecs / @intCast(u64, 1000);
    return @intCast(u32, ms & @intCast(u64, 0xFFFFFFFF));
}

// Milliseconds since boot on win32; on POSIX, wall-clock milliseconds since the
// epoch truncated to 32 bits (wraps every ~49.7 days, matching GetTickCount's
// wrapping contract). A failed gettimeofday returns 0 via msFromTimeval.
pub fn ticksMs() u32 {
    if (@isWindows()) {
        return pal.GetTickCount();
    } else {
        var tv: pal.TimeVal = undefined;
        const status = pal.gettimeofday(@ptrCast(*void, &tv), nullVoid());
        return msFromTimeval(@intCast(i64, tv.tv_sec), tv.tv_usec, status == 0);
    }
}

// High-resolution monotonic counter. win32: the atomic QPC/QPF pair (falling
// back to ticksMs() * 1000 when unusable); POSIX: the prelude's compile-time
// selected monotonic read (clock_gettime(CLOCK_MONOTONIC) or gettimeofday).
pub fn highRes() u64 {
    if (@isWindows()) {
        var c: i64 = undefined;
        var f: i64 = undefined;
        if (winQpcPair(&c, &f) == 0) {
            return @intCast(u64, ticksMs()) * @intCast(u64, 1000);
        }
        return @intCast(u64, c);
    } else {
        return @intCast(u64, pal.z98_time_monotonic_ns());
    }
}

// True when the POSIX target provides clock_gettime(CLOCK_MONOTONIC), selected
// at C compile time by `#if defined(CLOCK_MONOTONIC)` in std_time_prelude.h
// (the probe is a function-like macro, so the emitted call folds to a
// constant). Always false on win32, which uses QueryPerformanceCounter.
pub fn clockMonotonicAvailable() bool {
    if (@isWindows()) {
        return false;
    } else {
        return pal.z98_time_clock_monotonic_available() != 0;
    }
}

// Counter ticks per second. win32: the atomic QPC/QPF pair (1e6 fallback when
// unusable, matching the ticksMs() * 1000 unit); POSIX: 1e9 for the monotonic
// nanosecond source, 1e6 for the gettimeofday microsecond fallback.
pub fn highResFreq() u64 {
    if (@isWindows()) {
        var c: i64 = undefined;
        var f: i64 = undefined;
        if (winQpcPair(&c, &f) == 0) return @intCast(u64, 1000000);
        return @intCast(u64, f);
    } else {
        if (clockMonotonicAvailable()) {
            return @intCast(u64, 1000000000);
        } else {
            return @intCast(u64, 1000000);
        }
    }
}

// UTC seconds since the epoch.
pub fn wallClockUnix() i64 {
    if (@isWindows()) {
        return pal.pal_wallclock_unix();
    } else {
        return pal.time(nullVoid());
    }
}

// Sleep for ms milliseconds; wraps the @sleepMs builtin directly (no std_io
// import; R3).
pub fn sleepMs(ms: u32) void {
    @sleepMs(ms);
}

// --- UTC setter + civil conversion (M1 spec §8.1) -------------------------

pub const TimeError = error{
    TimeOutOfRange,
    SetTimeFailed,
    InvalidCalendar,
};

// Portable UTC calendar value. month/day/hour/minute/second/millis are the
// fields the Win32 SYSTEMTIME marshal needs; unixToSystemTime fills millis = 0.
pub const SystemTime = struct {
    year: i32,
    month: i32, // 1..12
    day: i32, // 1..31
    hour: i32, // 0..23
    minute: i32, // 0..59
    second: i32, // 0..59
    millis: i32, // 0..999
};

// Signed 32-bit time_t upper bound: 2038-01-19T03:14:07Z.
const maxUnix: i64 = 2147483647;

fn isLeapYear(y: i32) bool {
    if (y % 4 != 0) return false;
    if (y % 100 != 0) return true;
    return y % 400 == 0;
}

fn daysInMonth(y: i32, m: i32) i32 {
    if (m == 1 or m == 3 or m == 5 or m == 7 or m == 8 or m == 10 or m == 12) return 31;
    if (m == 4 or m == 6 or m == 9 or m == 11) return 30;
    if (m == 2) {
        if (isLeapYear(y)) return 29;
        return 28;
    }
    return 0;
}

// Floor division for the Hinnant era split (C/Z98 `/` truncates toward zero).
fn floorDiv(a: i64, b: i64) i64 {
    var q = a / b;
    const r = a % b;
    if (r != 0 and ((r < 0) != (b < 0))) q -= 1;
    return q;
}

// Howard Hinnant days_from_civil: days since 1970-01-01 in the proleptic
// Gregorian calendar.
pub fn daysFromCivil(y_in: i32, m_in: i32, d_in: i32) i64 {
    var y: i64 = @intCast(i64, y_in);
    const m: i64 = @intCast(i64, m_in);
    const d: i64 = @intCast(i64, d_in);
    if (m <= 2) y -= 1;
    const era = if (y >= 0) y / 400 else (y - 399) / 400;
    const yoe = y - era * 400;
    var mp = m - 3;
    if (m <= 2) mp = m + 9;
    const doy = (153 * mp + 2) / 5 + d - 1;
    const doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + doe - 719468;
}

// Howard Hinnant civil_from_days: inverse of daysFromCivil. The supported
// wall-clock range only reaches non-negative days; the negative branch keeps
// the algorithm exact for any caller.
pub fn civilFromDays(days: i64) SystemTime {
    const z = days + 719468;
    const era = if (z >= 0) z / 146097 else (z - 146096) / 146097;
    const doe = z - era * 146097;
    const yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    var y = yoe + era * 400;
    const doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    const mp = (5 * doy + 2) / 153;
    const d = doy - (153 * mp + 2) / 5 + 1;
    var m = mp + 3;
    if (mp >= 10) m = mp - 9;
    if (m <= 2) y += 1;
    return SystemTime{
        .year = @intCast(i32, y),
        .month = @intCast(i32, m),
        .day = @intCast(i32, d),
        .hour = 0,
        .minute = 0,
        .second = 0,
        .millis = 0,
    };
}

// 0 = Sunday .. 6 = Saturday. Unix day 0 (1970-01-01) was a Thursday (4).
pub fn weekday(unix: i64) i32 {
    const days = floorDiv(unix, 86400);
    var w = (days + 4) % 7;
    if (w < 0) w += 7;
    return @intCast(i32, w);
}

// True when unix is inside the supported UTC window (1970..2038) and at or
// after floor_unix.
pub fn isPlausible(unix: i64, floor_unix: i64) bool {
    return unix >= 0 and unix <= maxUnix and unix >= floor_unix;
}

// Bounded UTC seconds -> proleptic-Gregorian SystemTime. Rejects values
// outside 0..2147483647 before any calendar conversion.
pub fn unixToSystemTime(unix: i64) TimeError!SystemTime {
    if (unix < 0 or unix > maxUnix) return error.TimeOutOfRange;
    const days = unix / 86400;
    const sod = unix % 86400;
    var st = civilFromDays(days);
    st.hour = @intCast(i32, sod / 3600);
    st.minute = @intCast(i32, (sod % 3600) / 60);
    st.second = @intCast(i32, sod % 60);
    st.millis = 0;
    return st;
}

// Validate calendar fields before conversion; then bound the result to the
// signed 32-bit time_t window. millis is validated but not part of Unix
// seconds.
pub fn systemTimeToUnix(st: SystemTime) TimeError!i64 {
    if (st.month < 1 or st.month > 12) return error.InvalidCalendar;
    if (st.day < 1 or st.day > daysInMonth(st.year, st.month)) return error.InvalidCalendar;
    if (st.hour < 0 or st.hour > 23) return error.InvalidCalendar;
    if (st.minute < 0 or st.minute > 59) return error.InvalidCalendar;
    if (st.second < 0 or st.second > 59) return error.InvalidCalendar;
    if (st.millis < 0 or st.millis > 999) return error.InvalidCalendar;
    const days = daysFromCivil(st.year, st.month, st.day);
    const unix = days * 86400 + @intCast(i64, st.hour) * 3600 + @intCast(i64, st.minute) * 60 + @intCast(i64, st.second);
    if (unix < 0 or unix > maxUnix) return error.TimeOutOfRange;
    return unix;
}

// --- ISO8601 UTC formatting (M4C Task 4) ----------------------------------

fn putByte(out: []u8, pos: *usize, b: u8) void {
    out[pos.*] = b;
    pos.* += 1;
}

// Write the non-negative value as exactly `width` zero-padded decimal digits.
// Callers guarantee the destination has room and value fits the width.
fn putPadded(out: []u8, pos: *usize, value: i64, width: usize) void {
    var digits: [20]u8 = undefined;
    var n: usize = 0;
    var x: u64 = @intCast(u64, value);
    if (x == 0) {
        digits[0] = '0';
        n = 1;
    } else {
        while (x > 0) {
            digits[n] = '0' + @intCast(u8, x % 10);
            n += 1;
            x = x / 10;
        }
    }
    var pad: usize = 0;
    while (n + pad < width) : (pad += 1) {
        out[pos.*] = '0';
        pos.* += 1;
    }
    while (n > 0) {
        n -= 1;
        out[pos.*] = digits[n];
        pos.* += 1;
    }
}

// Write YYYY-MM-DDTHH:MM:SS (19 bytes) and return the next write position.
fn putCivilDateTime(unix: i64, out: []u8) usize {
    const days = unix / 86400;
    const sod = unix % 86400;
    const st = civilFromDays(days);
    var pos: usize = 0;
    putPadded(out, &pos, @intCast(i64, st.year), 4);
    putByte(out, &pos, '-');
    putPadded(out, &pos, @intCast(i64, st.month), 2);
    putByte(out, &pos, '-');
    putPadded(out, &pos, @intCast(i64, st.day), 2);
    putByte(out, &pos, 'T');
    putPadded(out, &pos, sod / 3600, 2);
    putByte(out, &pos, ':');
    putPadded(out, &pos, (sod % 3600) / 60, 2);
    putByte(out, &pos, ':');
    putPadded(out, &pos, sod % 60, 2);
    return pos;
}

// Fixed-width ISO8601 in UTC: YYYY-MM-DDTHH:MM:SSZ. Returns null for a value
// outside the 0..2147483647 std_time window or a buffer shorter than 21 bytes
// (20 payload + one reserved NUL slot); a refusal writes nothing.
pub fn formatIso8601Utc(unix: i64, out: []u8) ?[]const u8 {
    if (unix < 0 or unix > maxUnix) return null;
    if (out.len < 21) return null;
    var pos = putCivilDateTime(unix, out);
    putByte(out, &pos, 'Z');
    return out[0..pos];
}

// Fixed-width ISO8601 in UTC with a fixed millisecond suffix:
// YYYY-MM-DDTHH:MM:SS.000Z (no sub-second source). Returns null for a value
// outside the std_time window or a buffer shorter than 25 bytes (24 payload +
// one reserved NUL slot); a refusal writes nothing.
pub fn formatIso8601UtcMillis(unix: i64, out: []u8) ?[]const u8 {
    if (unix < 0 or unix > maxUnix) return null;
    if (out.len < 25) return null;
    var pos = putCivilDateTime(unix, out);
    putByte(out, &pos, '.');
    putByte(out, &pos, '0');
    putByte(out, &pos, '0');
    putByte(out, &pos, '0');
    putByte(out, &pos, 'Z');
    return out[0..pos];
}

// Set the host UTC wall clock. The value is validated/bounded first; win32
// marshals into the exact WinSystemTime layout (never a direct cast of the
// portable struct), POSIX uses settimeofday with a zeroed obsolete tz.
pub fn setWallClockUnix(unix: i64) TimeError!void {
    const st = try unixToSystemTime(unix);
    if (@isWindows()) {
        var wst: pal.WinSystemTime = undefined;
        wst.year = @intCast(u16, st.year);
        wst.month = @intCast(u16, st.month);
        wst.day_of_week = @intCast(u16, weekday(unix));
        wst.day = @intCast(u16, st.day);
        wst.hour = @intCast(u16, st.hour);
        wst.minute = @intCast(u16, st.minute);
        wst.second = @intCast(u16, st.second);
        wst.millis = @intCast(u16, st.millis);
        if (pal.SetSystemTime(@ptrCast(*const void, &wst)) == 0) return error.SetTimeFailed;
    } else {
        var tv: pal.TimeVal = undefined;
        tv.tv_sec = @intCast(i32, unix);
        tv.tv_usec = 0;
        if (pal.settimeofday(@ptrCast(*void, &tv), nullVoid()) != 0) return error.SetTimeFailed;
    }

}

// --- RFC 1123 HTTP-date + RFC 3339 parsers (P5M5 W0) -----------------------

fn dateEq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn dateDigitsAt(src: []const u8, off: usize, n: usize) bool {
    if (off + n > src.len) return false;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const c = src[off + i];
        if (c < '0' or c > '9') return false;
    }
    return true;
}

fn dateTwoDigits(src: []const u8, off: usize) i32 {
    const hi: i32 = @intCast(i32, src[off] - 48);
    const lo: i32 = @intCast(i32, src[off + 1] - 48);
    return hi * 10 + lo;
}

fn dateFourDigits(src: []const u8, off: usize) i32 {
    var v: i32 = 0;
    var i: usize = 0;
    while (i < 4) : (i += 1) {
        v = v * 10 + @intCast(i32, src[off + i] - 48);
    }
    return v;
}

fn monthFromName(s: []const u8) i32 {
    if (s.len != 3) return 0;
    if (dateEq(s, "Jan")) return 1;
    if (dateEq(s, "Feb")) return 2;
    if (dateEq(s, "Mar")) return 3;
    if (dateEq(s, "Apr")) return 4;
    if (dateEq(s, "May")) return 5;
    if (dateEq(s, "Jun")) return 6;
    if (dateEq(s, "Jul")) return 7;
    if (dateEq(s, "Aug")) return 8;
    if (dateEq(s, "Sep")) return 9;
    if (dateEq(s, "Oct")) return 10;
    if (dateEq(s, "Nov")) return 11;
    if (dateEq(s, "Dec")) return 12;
    return 0;
}

fn weekdayFromName(s: []const u8) i32 {
    if (s.len != 3) return -1;
    if (dateEq(s, "Sun")) return 0;
    if (dateEq(s, "Mon")) return 1;
    if (dateEq(s, "Tue")) return 2;
    if (dateEq(s, "Wed")) return 3;
    if (dateEq(s, "Thu")) return 4;
    if (dateEq(s, "Fri")) return 5;
    if (dateEq(s, "Sat")) return 6;
    return -1;
}

// RFC 1123 IMF-fixdate HTTP-date: "Sun, 06 Nov 1994 08:49:37 GMT". Fixed
// 29-byte shape; month/weekday names case-sensitive, verified calendar fields
// and weekday match; UTC Unix seconds in the std_time 0..2038 window.
pub fn parseRfc1123HttpDate(src: []const u8) ?i64 {
    if (src.len != 29) return null;
    if (src[3] != ',' or src[4] != ' ' or src[7] != ' ' or src[11] != ' ') return null;
    if (src[16] != ' ' or src[19] != ':' or src[22] != ':' or src[25] != ' ') return null;
    if (src[26] != 'G' or src[27] != 'M' or src[28] != 'T') return null;

    const wd = weekdayFromName(src[0..3]);
    if (wd < 0) return null;
    if (!dateDigitsAt(src, 5, 2)) return null;
    if (!dateDigitsAt(src, 12, 4)) return null;
    if (!dateDigitsAt(src, 17, 2)) return null;
    if (!dateDigitsAt(src, 20, 2)) return null;
    if (!dateDigitsAt(src, 23, 2)) return null;

    const month = monthFromName(src[8..11]);
    if (month < 1 or month > 12) return null;
    const year = dateFourDigits(src, 12);
    const day = dateTwoDigits(src, 5);
    if (day < 1 or day > daysInMonth(year, month)) return null;
    const hour = dateTwoDigits(src, 17);
    const minute = dateTwoDigits(src, 20);
    const second = dateTwoDigits(src, 23);
    if (hour < 0 or hour > 23) return null;
    if (minute < 0 or minute > 59) return null;
    if (second < 0 or second > 59) return null;

    const unix = daysFromCivil(year, month, day) * 86400 +
        @intCast(i64, hour) * 3600 + @intCast(i64, minute) * 60 + @intCast(i64, second);
    if (unix < 0 or unix > maxUnix) return null;
    if (weekday(unix) != wd) return null;
    return unix;
}

// RFC 3339 timestamp: YYYY-MM-DDTHH:MM:SS[.fraction](Z|z|+HH:MM|-HH:MM).
// Fractional seconds are validated then truncated to whole seconds; numeric
// offsets convert to UTC; malformed/out-of-range (outside 0..2038 window) null.
pub fn parseRfc3339(src: []const u8) ?i64 {
    if (src.len < 20) return null;
    if (src[4] != '-' or src[7] != '-') return null;
    if (src[10] != 'T' and src[10] != 't') return null;
    if (src[13] != ':' or src[16] != ':') return null;

    if (!dateDigitsAt(src, 0, 4)) return null;
    if (!dateDigitsAt(src, 5, 2)) return null;
    if (!dateDigitsAt(src, 8, 2)) return null;
    if (!dateDigitsAt(src, 11, 2)) return null;
    if (!dateDigitsAt(src, 14, 2)) return null;
    if (!dateDigitsAt(src, 17, 2)) return null;

    const year = dateFourDigits(src, 0);
    const month = dateTwoDigits(src, 5);
    const day = dateTwoDigits(src, 8);
    if (month < 1 or month > 12) return null;
    if (day < 1 or day > daysInMonth(year, month)) return null;
    const hour = dateTwoDigits(src, 11);
    const minute = dateTwoDigits(src, 14);
    const second = dateTwoDigits(src, 17);
    if (hour < 0 or hour > 23) return null;
    if (minute < 0 or minute > 59) return null;
    if (second < 0 or second > 59) return null;

    var zone: usize = 19;
    if (zone < src.len and src[zone] == '.') {
        zone += 1;
        const frac_start = zone;
        while (zone < src.len and src[zone] >= '0' and src[zone] <= '9') : (zone += 1) {}
        if (zone == frac_start) return null;
    }
    if (zone >= src.len) return null;

    var offset_secs: i64 = 0;
    const zc = src[zone];
    if (zc == 'Z' or zc == 'z') {
        if (zone + 1 != src.len) return null;
    } else if (zc == '+' or zc == '-') {
        if (zone + 6 != src.len) return null;
        if (src[zone + 3] != ':') return null;
        if (!dateDigitsAt(src, zone + 1, 2)) return null;
        if (!dateDigitsAt(src, zone + 4, 2)) return null;
        const oh = dateTwoDigits(src, zone + 1);
        const om = dateTwoDigits(src, zone + 4);
        if (oh < 0 or oh > 23) return null;
        if (om < 0 or om > 59) return null;
        offset_secs = @intCast(i64, oh) * 3600 + @intCast(i64, om) * 60;
        if (zc == '-') offset_secs = -offset_secs;
    } else {
        return null;
    }

    const local = daysFromCivil(year, month, day) * 86400 +
        @intCast(i64, hour) * 3600 + @intCast(i64, minute) * 60 + @intCast(i64, second);
    const unix = local - offset_secs;
    if (unix < 0 or unix > maxUnix) return null;
    return unix;
}
