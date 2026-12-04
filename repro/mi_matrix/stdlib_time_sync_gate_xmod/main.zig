// stdlib_time_sync_gate_xmod — STDLIB std_time_sync (M1 spec §8.4) policy and
// state gate GREEN fixture.
//
// Contract: timeClassify(now, last_good, has_last_good, floor, slack) is pure
// and returns invalid for a now outside 1970..2038/below floor or regressed
// below `last_good - slack`, otherwise ready. timeStateRead(arena, cfg, out)
// parses the CRC-guarded text state (`version=1`, `last_good`, `source`,
// `uncertainty_ms`) through the caller's arena. timeStatus reports
// `approximate` for a manual/last_good state and `ready` for a plausible
// sntp/RTC state. timeEnsure returns `ready` without SNTP when already ready;
// otherwise it attempts SNTP and returns `approximate` only after that fails,
// when `allow_approximate` is true and a manual/last_good state exists;
// without that override a failed rescue is `invalid`. timeSetManual rejects
// out-of-range values without touching the host clock.
//
// No live network and no host-clock mutation: the ensure cases pass an empty
// server list, so `std_sntp.queryBest` fails before any socket/DNS work. The
// status cases use floor=0/last_good=0 so classification is ready for any host
// clock in 1970..2038 without pinning the real value.
//
// GREEN (contract): deterministic byte-exact stdout (RUNRC=0):
// classify 1998 invalid
// classify plausible ready
// classify regressed invalid
// classify boundary ready
// state manual 1760000000 1500
// status manual approximate
// status last_good approximate
// status sntp ready
// ensure ready ready
// ensure noapproximate invalid
// ensure manual approximate
// ensure last_good approximate
// manual low TimeOutOfRange
// manual high TimeOutOfRange
const std = @import("std");
const sync = @import("std_time_sync.zig");
const state = @import("std_state.zig");
const arena_mod = @import("std_arena.zig");
const f = @import("std_file.zig");

@cInclude("<sys/stat.h>");
@cInclude("<unistd.h>");
extern "c" fn mkdir(path: [*]const u8, mode: i32) i32;
extern "c" fn rmdir(path: [*]const u8) i32;

const DIR: []const u8 = "t_time_sync_gate";
const PATH: []const u8 = "t_time_sync_gate/z98time.st";
const FLOOR: i64 = 1767225600;
const LAST_GOOD: i64 = 1760000000;
const REG_LAST_GOOD: i64 = FLOOR + 2 * 86400;

const bogus_server: []const u8 = "invalid.invalid";
const server_store = [_][]const u8{bogus_server};

var g_storage: [65536]u8 = undefined;
var g_arena = arena_mod.init(g_storage[0..]);

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn cstr(path: []const u8, out: []u8) bool {
    if (path.len >= out.len) return false;
    var i: usize = 0;
    while (i < path.len) : (i += 1) {
        out[i] = path[i];
    }
    out[path.len] = 0;
    return true;
}

fn mkdirP(path: []const u8) void {
    var b: [256]u8 = undefined;
    if (!cstr(path, b[0..])) @panic("mkdir path");
    if (mkdir(@ptrCast([*]const u8, &b[0]), 511) != 0) @panic("mkdir");
}

fn rmdirBest(path: []const u8) void {
    var b: [256]u8 = undefined;
    if (!cstr(path, b[0..])) return;
    _ = rmdir(@ptrCast([*]const u8, &b[0]));
}

fn resetDir() void {
    f.remove(PATH) catch {};
    f.remove("t_time_sync_gate/z98time.tp") catch {};
    f.remove("t_time_sync_gate/z98time.bk") catch {};
    rmdirBest(DIR);
    mkdirP(DIR);
}

fn cleanupDir() void {
    f.remove(PATH) catch {};
    f.remove("t_time_sync_gate/z98time.tp") catch {};
    f.remove("t_time_sync_gate/z98time.bk") catch {};
    rmdirBest(DIR);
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

fn statusName(s: sync.TimeStatus) []const u8 {
    if (s == .invalid) {
        var v: []const u8 = "invalid";
        return v;
    }
    if (s == .approximate) {
        var v: []const u8 = "approximate";
        return v;
    }
    var v: []const u8 = "ready";
    return v;
}

fn baseConfig() sync.TimeSyncConfig {
    var cfg = sync.TimeSyncConfig{
        .floor_unix = FLOOR,
        .regress_slack_sec = 86400,
        .state_path = PATH,
        .servers = server_store[0..0],
        .timeout_ms = 1500,
        .allow_approximate = false,
    };
    return cfg;
}

fn relaxedConfig() sync.TimeSyncConfig {
    var cfg = baseConfig();
    cfg.floor_unix = 0;
    cfg.regress_slack_sec = 0;
    return cfg;
}

fn expectClassify(label: []const u8, now: i64, last_good: i64, has_last_good: bool, floor: i64, slack: i64, want: sync.TimeStatus) void {
    const got = sync.timeClassify(now, last_good, has_last_good, floor, slack);
    ck(got == want, label);
    std.io.write(label);
    std.io.write(" ");
    std.io.write(statusName(got));
    std.io.write("\n");
}

fn expectStatus(label: []const u8, cfg: sync.TimeSyncConfig, want: sync.TimeStatus) void {
    const got = sync.timeStatus(&g_arena, cfg) catch @panic(label);
    ck(got == want, label);
    std.io.write(label);
    std.io.write(" ");
    std.io.write(statusName(got));
    std.io.write("\n");
}

fn expectEnsure(label: []const u8, cfg: sync.TimeSyncConfig, want: sync.TimeStatus) void {
    const got = sync.timeEnsure(&g_arena, cfg) catch @panic(label);
    ck(got == want, label);
    std.io.write(label);
    std.io.write(" ");
    std.io.write(statusName(got));
    std.io.write("\n");
}

fn expectManualRange(label: []const u8, unix: i64, cfg: sync.TimeSyncConfig) void {
    sync.timeSetManual(unix, cfg) catch |e| {
        ck(e == error.TimeOutOfRange, label);
        std.io.write(label);
        std.io.write(" TimeOutOfRange\n");
        return;
    };
    @panic(label);
}

fn writeManualBody(last_good: i64) void {
    if (last_good == LAST_GOOD) {
        var body: []const u8 = "version=1\nlast_good=1760000000\nsource=manual\nuncertainty_ms=1500\n";
        state.writeTextState(PATH, body) catch @panic("write manual");
        return;
    }
    var body: []const u8 = "version=1\nlast_good=0\nsource=manual\nuncertainty_ms=1500\n";
    state.writeTextState(PATH, body) catch @panic("write manual");
}

fn writeLastGoodBody() void {
    var body: []const u8 = "version=1\nlast_good=0\nsource=last_good\nuncertainty_ms=1500\n";
    state.writeTextState(PATH, body) catch @panic("write last_good");
}

fn writeSntpBody() void {
    var body: []const u8 = "version=1\nlast_good=0\nsource=sntp\nuncertainty_ms=1500\n";
    state.writeTextState(PATH, body) catch @panic("write sntp");
}

pub fn main() void {
    resetDir();

    expectClassify("classify 1998", 883612800, 0, false, FLOOR, 86400, .invalid);
    expectClassify("classify plausible", FLOOR, 0, false, FLOOR, 86400, .ready);
    expectClassify("classify regressed", REG_LAST_GOOD - 86400 - 1, REG_LAST_GOOD, true, FLOOR, 86400, .invalid);
    expectClassify("classify boundary", REG_LAST_GOOD - 86400, REG_LAST_GOOD, true, FLOOR, 86400, .ready);

    // timeStateRead parses a valid CRC-guarded state file through the arena.
    writeManualBody(LAST_GOOD);
    var got: sync.TimeState = undefined;
    sync.timeStateRead(&g_arena, baseConfig(), &got) catch @panic("state read");
    ck(got.last_good_unix == LAST_GOOD, "state last_good");
    ck(got.source == .manual, "state source");
    ck(got.uncertainty_ms == 1500, "state uncertainty");
    std.io.write("state manual ");
    writeU64(@intCast(u64, got.last_good_unix));
    std.io.write(" ");
    writeU64(@intCast(u64, got.uncertainty_ms));
    std.io.write("\n");

    // timeStatus maps a plausible manual/last_good state to approximate.
    writeManualBody(0);
    expectStatus("status manual", relaxedConfig(), .approximate);
    writeLastGoodBody();
    expectStatus("status last_good", relaxedConfig(), .approximate);

    // A plausible sntp state is ready and timeEnsure returns it without SNTP.
    writeSntpBody();
    expectStatus("status sntp", relaxedConfig(), .ready);
    expectEnsure("ensure ready", relaxedConfig(), .ready);

    // Failed SNTP rescue: approximate only with the explicit override and a
    // manual/last_good state. Empty servers fail inside queryBest before any
    // socket/DNS work (no live network).
    writeManualBody(0);
    var no_approx = relaxedConfig();
    no_approx.allow_approximate = false;
    expectEnsure("ensure noapproximate", no_approx, .invalid);

    var yes_approx = relaxedConfig();
    yes_approx.allow_approximate = true;
    expectEnsure("ensure manual", yes_approx, .approximate);

    writeLastGoodBody();
    expectEnsure("ensure last_good", yes_approx, .approximate);

    // Malformed/out-of-range manual values are rejected before any clock set.
    expectManualRange("manual low", -1, baseConfig());
    expectManualRange("manual high", 2147483648, baseConfig());

    cleanupDir();
}
