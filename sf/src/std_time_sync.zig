// std_time_sync.zig — Z98 std lib: time trust gate and state policy (M1 spec
// §8.4).
//
// Contract: alloc only through the caller arena | no network beyond the
// caller-bounded std_sntp query | no host-clock mutation except through
// timeSetManual (operator path) and the SNTP-success rescue.
//
// timeClassify is pure: invalid when the RTC is outside 1970..2038/below the
// configured floor or regressed below `last_good - regress_slack_sec`; ready
// otherwise. timeStatus/timeStateRead read the RTC + CRC-guarded text state;
// a missing or corrupt state is ignored. timeEnsure returns ready without SNTP
// when classification is already ready; otherwise it queries queryBest, sets
// the clock + writes `source=sntp` on success, and on SNTP failure returns
// approximate only when `allow_approximate` is set and a manual/last_good
// state exists (otherwise invalid). Network/SNTP errors map to a status, not
// to TimeSyncError; state write failures stay errors.
const arena_mod = @import("std_arena.zig");
const parse = @import("std_parse.zig");
const sntp = @import("std_sntp.zig");
const state = @import("std_state.zig");
const time = @import("std_time.zig");

pub const TimeSource = enum(u8) { rtc = 0, sntp = 1, manual = 2, last_good = 3 };
pub const TimeStatus = enum(u8) { invalid = 0, approximate = 1, ready = 2 };

pub const TimeSyncConfig = struct {
    floor_unix: i64,
    regress_slack_sec: i64,
    state_path: []const u8,
    servers: []const []const u8,
    timeout_ms: u32,
    allow_approximate: bool, // explicit user override
};

pub const TimeState = struct {
    last_good_unix: i64,
    source: TimeSource,
    uncertainty_ms: u32,
};

pub const TimeSyncError = error{
    InvalidCalendar,
    TimeOutOfRange,
    SetTimeFailed,
    StateReadFailed,
    StateWriteFailed,
    OutOfMemory,
};

const MAX_UNIX: i64 = 2147483647;
const STATE_BUF: usize = 192;

fn eql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn append(out: []u8, pos: *usize, s: []const u8) bool {
    if (pos.* + s.len > out.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        out[pos.* + i] = s[i];
    }
    pos.* += s.len;
    return true;
}

fn sourceName(s: TimeSource) []const u8 {
    if (s == .rtc) {
        var v: []const u8 = "rtc";
        return v;
    }
    if (s == .sntp) {
        var v: []const u8 = "sntp";
        return v;
    }
    if (s == .manual) {
        var v: []const u8 = "manual";
        return v;
    }
    var v: []const u8 = "last_good";
    return v;
}

fn parseSource(s: []const u8, out: *TimeSource) bool {
    if (eql(s, "rtc")) {
        out.* = .rtc;
        return true;
    }
    if (eql(s, "sntp")) {
        out.* = .sntp;
        return true;
    }
    if (eql(s, "manual")) {
        out.* = .manual;
        return true;
    }
    if (eql(s, "last_good")) {
        out.* = .last_good;
        return true;
    }
    return false;
}

// First `<key>=<value>` line value. The caller's body is CRC-verified by
// std_state, so this only needs to enforce the documented line set.
fn lineValue(body: []const u8, key: []const u8) ?[]const u8 {
    var start: usize = 0;
    while (start <= body.len) {
        var end: usize = start;
        while (end < body.len and body[end] != '\n') : (end += 1) {}
        const line = body[start..end];
        if (line.len > key.len and eql(line[0..key.len], key) and line[key.len] == '=') {
            return line[key.len + 1 ..];
        }
        if (end == body.len) break;
        start = end + 1;
    }
    return null;
}

fn parseState(body: []const u8) ?TimeState {
    const version = lineValue(body, "version") orelse return null;
    if (!eql(version, "1")) return null;
    const lg_s = lineValue(body, "last_good") orelse return null;
    const lg = parse.parseInt64(lg_s) orelse return null;
    if (lg < 0 or lg > MAX_UNIX) return null;
    const src_s = lineValue(body, "source") orelse return null;
    var src: TimeSource = .rtc;
    if (!parseSource(src_s, &src)) return null;
    const unc_s = lineValue(body, "uncertainty_ms") orelse return null;
    const unc = parse.parseUint(unc_s) orelse return null;
    return TimeState{
        .last_good_unix = lg,
        .source = src,
        .uncertainty_ms = unc,
    };
}

fn formatState(buf: []u8, st: TimeState) ?[]const u8 {
    var p: usize = 0;
    if (!append(buf, &p, "version=1\nlast_good=")) return null;
    var num: [24]u8 = undefined;
    if (!append(buf, &p, parse.itoa64(num[0..], st.last_good_unix))) return null;
    if (!append(buf, &p, "\nsource=")) return null;
    if (!append(buf, &p, sourceName(st.source))) return null;
    if (!append(buf, &p, "\nuncertainty_ms=")) return null;
    var unc_buf: [24]u8 = undefined;
    if (!append(buf, &p, parse.utoa64(unc_buf[0..], @intCast(u64, st.uncertainty_ms)))) return null;
    if (!append(buf, &p, "\n")) return null;
    return buf[0..p];
}

fn writeState(path: []const u8, st: TimeState) TimeSyncError!void {
    var store: [STATE_BUF]u8 = undefined;
    const body = formatState(store[0..], st) orelse return error.StateWriteFailed;
    state.writeTextState(path, body) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.StateWriteFailed;
    };
}

fn mapTimeError(e: time.TimeError) TimeSyncError {
    if (e == error.InvalidCalendar) return error.InvalidCalendar;
    if (e == error.TimeOutOfRange) return error.TimeOutOfRange;
    return error.SetTimeFailed;
}

pub fn timeClassify(now_unix: i64, last_good_unix: i64, has_last_good: bool, floor_unix: i64, regress_slack_sec: i64) TimeStatus {
    if (!time.isPlausible(now_unix, floor_unix)) return .invalid;
    if (has_last_good) {
        const lower = last_good_unix - regress_slack_sec;
        if (now_unix < lower) return .invalid;
    }
    return .ready;
}

pub fn timeStateRead(arena: *arena_mod.Arena, cfg: TimeSyncConfig, out: *TimeState) TimeSyncError!void {
    const body = state.readTextState(arena, cfg.state_path) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.StateReadFailed;
    };
    const st = parseState(body) orelse return error.StateReadFailed;
    out.* = st;
}

// Missing/corrupt state is ignored for policy decisions; only a real
// allocation failure escapes.
fn loadState(arena: *arena_mod.Arena, cfg: TimeSyncConfig, out: *TimeState) TimeSyncError!bool {
    timeStateRead(arena, cfg, out) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return false;
    };
    return true;
}

fn statusFromState(st: TimeState, has_state: bool, cfg: TimeSyncConfig) TimeStatus {
    const now = time.wallClockUnix();
    const status = timeClassify(now, st.last_good_unix, has_state, cfg.floor_unix, cfg.regress_slack_sec);
    if (status == .invalid) return .invalid;
    if (has_state and (st.source == .manual or st.source == .last_good)) return .approximate;
    return .ready;
}

pub fn timeStatus(arena: *arena_mod.Arena, cfg: TimeSyncConfig) TimeSyncError!TimeStatus {
    var st = TimeState{ .last_good_unix = 0, .source = .rtc, .uncertainty_ms = 0 };
    const has_state = try loadState(arena, cfg, &st);
    return statusFromState(st, has_state, cfg);
}

pub fn timeEnsure(arena: *arena_mod.Arena, cfg: TimeSyncConfig) TimeSyncError!TimeStatus {
    var st = TimeState{ .last_good_unix = 0, .source = .rtc, .uncertainty_ms = 0 };
    const has_state = try loadState(arena, cfg, &st);
    const status = statusFromState(st, has_state, cfg);
    if (status == .ready) {
        const ready_now: TimeStatus = .ready;
        return ready_now;
    }

    var sample: sntp.SntpSample = undefined;
    sntp.queryBest(cfg.servers, cfg.timeout_ms, &sample) catch {
        if (cfg.allow_approximate and has_state and (st.source == .manual or st.source == .last_good)) {
            const approx_status: TimeStatus = .approximate;
            return approx_status;
        }
        const invalid_status: TimeStatus = .invalid;
        return invalid_status;
    };

    time.setWallClockUnix(sample.unix) catch |e| return mapTimeError(e);
    const fresh = TimeState{
        .last_good_unix = sample.unix,
        .source = .sntp,
        .uncertainty_ms = sample.rtt_ms,
    };
    try writeState(cfg.state_path, fresh);
    const done_status: TimeStatus = .ready;
    return done_status;
}

pub fn timeSetManual(unix: i64, cfg: TimeSyncConfig) TimeSyncError!void {
    _ = time.unixToSystemTime(unix) catch |e| return mapTimeError(e);
    time.setWallClockUnix(unix) catch |e| return mapTimeError(e);
    const st = TimeState{
        .last_good_unix = unix,
        .source = .manual,
        .uncertainty_ms = 0,
    };
    try writeState(cfg.state_path, st);
}
