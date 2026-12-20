const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const http = @import("std_http.zig");
const time = @import("std_time.zig");
const rss = @import("std_rss.zig");
const resident = @import("std_resident.zig");
const os = @import("std_os.zig");
const store = @import("store.zig");

pub const CONNECT_TIMEOUT_MS: u32 = 10000;
pub const TOTAL_TIMEOUT_MS: u32 = 30000;
pub const REDIRECT_MAX: u8 = 5;
pub const USER_AGENT: []const u8 = "z98feed/1.0";
pub const ACCEPT: []const u8 = "application/rss+xml, application/atom+xml, application/xml, text/xml, */*";
pub const RESIDENT_TIMER_MS: u32 = 3600000;
pub const RESIDENT_TIMER_ID: u32 = 0;

const CAT_OK: u8 = 0;
const CAT_TRANSPORT: u8 = 1;
const CAT_HTTP: u8 = 2;
const CAT_AUTH: u8 = 3;
const CAT_MALFORMED: u8 = 4;
const CAT_STORE: u8 = 5;

const PATH_BUF: usize = 512;
const AUTH_BUF: usize = 4096;
const META_BUF: usize = 81920;
const LOG_LINE_BUF: usize = 256;

pub const Output = struct {
    ctx: *void,
    out_fn: fn (*void, []const u8) void,
    err_fn: fn (*void, []const u8) void,
};

pub const TimedFactory = struct {
    state: *void,
    open_fn: fn (*void, []const u8, u32, u32, u32) http.HttpError!http.HttpTransport,
};

const WrapTransport = struct {
    inner: http.HttpTransport,
    start_ms: u32,
    timeout_ms: u32,
};

const DeadlineState = struct {
    timed: *const TimedFactory,
    start_ms: u32,
    connect_ms: u32,
    total_ms: u32,
};

const CompatTimedState = struct {
    inner: *const http.TransportFactory,
    arena: *arena_mod.Arena,
};

fn allocAligned(arena: *arena_mod.Arena, size: usize, alignment: usize) ?[*]u8 {
    const extra = alignment - 1;
    const raw = arena_mod.alloc(arena, size + extra) catch return null;
    const addr = @ptrToInt(raw);
    const rem = addr % alignment;
    if (rem == 0) return raw;
    return @intToPtr([*]u8, addr + (alignment - rem));
}

fn deadlineExpired(start_ms: u32, timeout_ms: u32) bool {
    const elapsed = time.ticksMs() -% start_ms;
    return elapsed >= timeout_ms;
}

fn wipeBytes(buf: []u8) void {
    var i: usize = 0;
    while (i < buf.len) : (i += 1) buf[i] = 0;
}

fn resetWiped(arena: *arena_mod.Arena) void {
    if (arena.used > 0 and arena.used <= arena.capacity) {
        wipeBytes(arena.data[0..arena.used]);
    }
    arena_mod.reset(arena);
}

fn wipeArena(arena: *arena_mod.Arena) void {
    resetWiped(arena);
}

fn deadlineRead(state: *void, buf: []u8) !usize {
    const wt: *WrapTransport = @ptrCast(*WrapTransport, state);
    if (deadlineExpired(wt.start_ms, wt.timeout_ms)) return error.Timeout;
    return wt.inner.read_fn(wt.inner.state, buf);
}

fn deadlineWrite(state: *void, data: []const u8) !usize {
    const wt: *WrapTransport = @ptrCast(*WrapTransport, state);
    if (deadlineExpired(wt.start_ms, wt.timeout_ms)) return error.Timeout;
    return wt.inner.write_fn(wt.inner.state, data);
}

fn deadlineClose(state: *void, force: bool) http.CloseStatus {
    const wt: *WrapTransport = @ptrCast(*WrapTransport, state);
    return wt.inner.close_fn(wt.inner.state, force);
}

fn compatTimedOpen(state: *void, url: []const u8, start_ms: u32, connect_ms: u32, total_ms: u32) http.HttpError!http.HttpTransport {
    _ = connect_ms;
    const cs: *CompatTimedState = @ptrCast(*CompatTimedState, state);
    if (deadlineExpired(start_ms, total_ms)) return error.Timeout;
    var inner = cs.inner.open_fn(cs.inner.state, url) catch |e| return e;
    const raw = allocAligned(cs.arena, @sizeOf(WrapTransport), 8) orelse {
        _ = inner.close_fn(inner.state, true);
        return error.OutOfMemory;
    };
    const wt: *WrapTransport = @ptrCast(*WrapTransport, raw);
    wt.inner = inner;
    wt.start_ms = start_ms;
    wt.timeout_ms = total_ms;
    return http.HttpTransport{
        .state = @ptrCast(*void, wt),
        .read_fn = deadlineRead,
        .write_fn = deadlineWrite,
        .close_fn = deadlineClose,
    };
}

fn timedOpenAdapter(state: *void, url: []const u8) http.HttpError!http.HttpTransport {
    const ds: *DeadlineState = @ptrCast(*DeadlineState, state);
    if (deadlineExpired(ds.start_ms, ds.total_ms)) return error.Timeout;
    return ds.timed.open_fn(ds.timed.state, url, ds.start_ms, ds.connect_ms, ds.total_ms) catch |e| return e;
}

fn replayRead(state: *void, dst: []u8) http.HttpError!usize {
    _ = state;
    _ = dst;
    return 0;
}

fn replayReset(state: *void) http.HttpError!void {
    _ = state;
}

const ParseCtx = struct {
    parser: *rss.FeedParser,
    head: *http.Response,
    saw_parse_err: bool,
};

fn parseSinkWrite(state: *void, data: []const u8) http.HttpError!void {
    const pc: *ParseCtx = @ptrCast(*ParseCtx, state);
    if (pc.head.status < 200 or pc.head.status >= 300) return;
    rss.feed(pc.parser, data) catch {
        pc.saw_parse_err = true;
        return error.BadResponse;
    };
}

fn statusName(cat: u8) []const u8 {
    if (cat == CAT_OK) return "ok";
    if (cat == CAT_AUTH) return "auth";
    if (cat == CAT_HTTP) return "http";
    if (cat == CAT_MALFORMED) return "malformed";
    if (cat == CAT_STORE) return "store";
    return "transport";
}

fn appendStr(dst: []u8, at: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and at.* < dst.len) : (i += 1) {
        dst[at.*] = s[i];
        at.* += 1;
    }
}

fn appendU32(dst: []u8, at: *usize, v0: u32) void {
    var tmp: [12]u8 = undefined;
    var n: usize = 0;
    var v = v0;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (v > 0) : (v /= 10) {
            tmp[n] = @intCast(u8, '0' + v % 10);
            n += 1;
        }
    }
    var i: usize = 0;
    while (i < n and at.* < dst.len) : (i += 1) {
        dst[at.*] = tmp[n - 1 - i];
        at.* += 1;
    }
}

fn emitFeedLine(out: *const Output, quiet: bool, prefix: []const u8, index: u32, status: []const u8, to_err: bool) void {
    if (quiet and !to_err) return;
    var buf: [128]u8 = undefined;
    var at: usize = 0;
    appendStr(buf[0..], &at, prefix);
    appendU32(buf[0..], &at, index);
    appendStr(buf[0..], &at, " ");
    appendStr(buf[0..], &at, status);
    appendStr(buf[0..], &at, "\n");
    if (to_err) {
        out.err_fn(out.ctx, buf[0..at]);
    } else {
        out.out_fn(out.ctx, buf[0..at]);
    }
}

fn refreshOne(arena: *arena_mod.Arena, base: []const u8, feed_index: u32, url: []const u8, auth_value: []const u8, timed: *const TimedFactory) u8 {
    var parser = rss.init(arena) catch return CAT_STORE;

    var headers: [2]http.Header = undefined;
    var hcount: usize = 0;
    if (auth_value.len > 0) {
        headers[hcount] = http.Header{ .name = "Authorization", .value = auth_value };
        hcount += 1;
    }
    headers[hcount] = http.Header{ .name = "User-Agent", .value = USER_AGENT };
    hcount += 1;

    var replay = http.ReplaySource{
        .state = @ptrCast(*void, @intToPtr(*void, 0)),
        .read_fn = replayRead,
        .reset_fn = replayReset,
    };

    const start_ms = time.ticksMs();
    var ds = DeadlineState{
        .timed = timed,
        .start_ms = start_ms,
        .connect_ms = CONNECT_TIMEOUT_MS,
        .total_ms = TOTAL_TIMEOUT_MS,
    };
    var df = http.TransportFactory{
        .state = @ptrCast(*void, &ds),
        .open_fn = timedOpenAdapter,
    };

    var empty_headers: [1]http.Header = undefined;
    var empty_body: [1]u8 = undefined;
    var head = http.Response{
        .status = 0,
        .headers = empty_headers[0..0],
        .body = empty_body[0..0],
    };
    var pc = ParseCtx{ .parser = &parser, .head = &head, .saw_parse_err = false };
    var sink = http.ResponseSink{
        .state = @ptrCast(*void, &pc),
        .write_fn = parseSinkWrite,
    };
    const policy = http.RedirectPolicy{
        .max_hops = REDIRECT_MAX,
        .https_only = false,
        .allow_host_suffix = "",
        .forward_sensitive_headers = true,
    };

    http.httpRequestRedirectOver(arena, &df, "GET", url, headers[0..hcount], 0, "", ACCEPT, &replay, policy, &sink, &head) catch |e| {
        if (pc.saw_parse_err) return CAT_MALFORMED;
        if (e == error.OutOfMemory) return CAT_STORE;
        return CAT_TRANSPORT;
    };

    if (head.status < 200 or head.status >= 300) {
        if (head.status == 401 or head.status == 403) return CAT_AUTH;
        return CAT_HTTP;
    }

    const feed = rss.finish(&parser) catch |e| {
        if (e == error.OutOfMemory) return CAT_STORE;
        return CAT_MALFORMED;
    };

    const n = feed.items.len;
    var incoming: []store.NewItem = undefined;
    if (n > 0) {
        const raw = allocAligned(arena, n * @sizeOf(store.NewItem), 8) orelse return CAT_STORE;
        incoming = @ptrCast([*]store.NewItem, raw)[0..n];
        var i: usize = 0;
        while (i < n) : (i += 1) {
            const it = &feed.items[i];
            const id = store.computeItemId(arena, it.title, it.link, it.guid, it.published_raw) catch return CAT_STORE;
            incoming[i] = store.NewItem{
                .id = id,
                .published_unix = it.published_unix,
                .title = it.title,
                .link = it.link,
                .summary = it.description,
            };
        }
    } else {
        const raw = allocAligned(arena, 0, 8) orelse return CAT_STORE;
        incoming = @ptrCast([*]store.NewItem, raw)[0..0];
    }

    var old_items: []store.Item = undefined;
    store.loadCache(arena, base, feed_index, &old_items) catch return CAT_STORE;
    const merged = store.mergeItems(arena, old_items, incoming) catch return CAT_STORE;
    _ = store.saveCacheFitted(arena, base, feed_index, merged) catch return CAT_STORE;
    return CAT_OK;
}

pub fn run(arena: *arena_mod.Arena, base_dir: []const u8, feed_filter: i32, quiet: bool, now_unix: i64, auth_value: []const u8, factory: *http.TransportFactory, out: *const Output) i32 {
    var cs = CompatTimedState{ .inner = factory, .arena = arena };
    var tf = TimedFactory{ .state = @ptrCast(*void, &cs), .open_fn = compatTimedOpen };
    return runCore(arena, base_dir, feed_filter, quiet, now_unix, auth_value, &tf, out);
}

pub fn runTimed(arena: *arena_mod.Arena, base_dir: []const u8, feed_filter: i32, quiet: bool, now_unix: i64, auth_value: []const u8, timed: *const TimedFactory, out: *const Output) i32 {
    return runCore(arena, base_dir, feed_filter, quiet, now_unix, auth_value, timed, out);
}

fn runCore(arena: *arena_mod.Arena, base_dir: []const u8, feed_filter: i32, quiet: bool, now_unix: i64, auth_value: []const u8, timed: *const TimedFactory, out: *const Output) i32 {
    defer wipeArena(arena);
    if (base_dir.len > PATH_BUF) return 2;
    var base_buf: [PATH_BUF]u8 = undefined;
    var base_len: usize = 0;
    while (base_len < base_dir.len) : (base_len += 1) base_buf[base_len] = base_dir[base_len];
    const base = base_buf[0..base_len];

    if (auth_value.len > AUTH_BUF) return 3;
    var auth_buf: [AUTH_BUF]u8 = undefined;
    var auth_len: usize = 0;
    while (auth_len < auth_value.len) : (auth_len += 1) auth_buf[auth_len] = auth_value[auth_len];
    defer wipeBytes(auth_buf[0..]);
    const auth = auth_buf[0..auth_len];

    var meta_buf: [META_BUF]u8 = undefined;
    var meta_ar = arena_mod.init(meta_buf[0..]);
    var feeds: store.FeedList = undefined;
    store.loadFeeds(&meta_ar, base, &feeds) catch {
        out.err_fn(out.ctx, "z98feed: cannot read feeds.ini\n");
        return 1;
    };

    var filter: i32 = feed_filter;
    if (filter >= 0) {
        const fi: usize = @intCast(usize, filter);
        if (fi >= feeds.len) {
            out.err_fn(out.ctx, "z98feed: bad feed index\n");
            return 2;
        }
    }

    var st: store.RefreshState = undefined;
    store.loadRefreshState(&meta_ar, base, &st) catch {
        out.err_fn(out.ctx, "z98feed: cannot read refresh.state\n");
        return 1;
    };
    store.stateEnsureCount(&st, feeds.len);

    var selected: u32 = 0;
    var ok_count: u32 = 0;
    var local_count: u32 = 0;
    var net_count: u32 = 0;
    var rejected_count: u32 = 0;

    var ci: usize = 0;
    while (ci < feeds.len) : (ci += 1) {
        if (filter >= 0 and ci != @intCast(usize, filter)) continue;
        selected += 1;
        resetWiped(arena);
        var cat = refreshOne(arena, base, @intCast(u32, ci), feeds.feeds[ci].url, auth, timed);
        if (cat == CAT_OK) {
            resetWiped(arena);
            store.enforceGlobalBudget(arena, base, feeds.len) catch {
                cat = CAT_STORE;
            };
        }
        const status = statusName(cat);
        var prev_fail: u32 = st.feeds[ci].failures;
        if (cat == CAT_OK) {
            ok_count += 1;
            prev_fail = 0;
        } else {
            if (prev_fail < 4294967295) prev_fail += 1;
            if (cat == CAT_STORE) {
                local_count += 1;
            } else if (cat == CAT_MALFORMED) {
                rejected_count += 1;
            } else {
                net_count += 1;
            }
        }
        store.setFeedStatus(&st, ci, status, prev_fail) catch {};
        if (!quiet) emitFeedLine(out, quiet, "feed ", @intCast(u32, ci), status, false);
        if (cat != CAT_OK) emitFeedLine(out, quiet, "z98feed: feed ", @intCast(u32, ci), status, true);
    }

    st.last_attempt_unix = now_unix;
    if (selected == 0 or ok_count == selected) st.last_success_unix = now_unix;
    resetWiped(arena);
    store.saveRefreshState(arena, base, &st) catch {
        out.err_fn(out.ctx, "z98feed: cannot write refresh.state\n");
        return 1;
    };

    if (selected == 0 or ok_count == selected) return 0;
    if (ok_count > 0) return 4;
    if (local_count == selected) return 1;
    if (net_count == selected) return 3;
    if (rejected_count == selected) return 4;
    if (local_count > 0) return 1;
    if (net_count > 0) return 3;
    return 4;
}

var g_svc_base_buf: [PATH_BUF]u8 = undefined;
var g_svc_base_len: usize = 0;
var g_svc_launch_io: *const resident.LaunchIo = undefined;
var g_svc_item: resident.MenuItem = undefined;
var g_svc_configured: bool = false;

fn svcCopy(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < dst.len) : (i += 1) dst[i] = 0;
    i = 0;
    while (i < src.len and i + 1 < dst.len) : (i += 1) dst[i] = src[i];
}

fn svcLogPath(out: []u8) ?[]const u8 {
    var sep = false;
    if (g_svc_base_len > 0) {
        const last = g_svc_base_buf[g_svc_base_len - 1];
        if (last != '/' and last != '\\') sep = true;
    }
    const name: []const u8 = "resident.log";
    var need = g_svc_base_len + name.len;
    if (sep) need += 1;
    if (need > out.len) return null;
    var at: usize = 0;
    var i: usize = 0;
    while (i < g_svc_base_len) : (i += 1) {
        out[at] = g_svc_base_buf[i];
        at += 1;
    }
    if (sep) {
        out[at] = '/';
        if (@isWindows()) out[at] = '\\';
        at += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        out[at] = name[i];
        at += 1;
    }
    return out[0..at];
}

fn svcLog(line: []const u8) void {
    var pbuf: [PATH_BUF]u8 = undefined;
    const path = svcLogPath(pbuf[0..]) orelse return;
    var tiny: [1]u8 = undefined;
    var ta = arena_mod.init(tiny[0..]);
    var f = file_mod.open(&ta, path, file_mod.Mode.Append) catch return;
    var len = line.len;
    if (len > LOG_LINE_BUF) len = LOG_LINE_BUF;
    var tmp: [LOG_LINE_BUF]u8 = undefined;
    var i: usize = 0;
    while (i < len) : (i += 1) tmp[i] = line[i];
    _ = file_mod.write(&f, tmp[0..len]) catch {};
    file_mod.close(&f);
}

fn svcLogPid(prefix: []const u8, pid: u32) void {
    var buf: [LOG_LINE_BUF]u8 = undefined;
    var at: usize = 0;
    appendStr(buf[0..], &at, prefix);
    appendU32(buf[0..], &at, pid);
    appendStr(buf[0..], &at, "\n");
    svcLog(buf[0..at]);
}

pub fn serviceConfigure(base: []const u8, launch_io: *const resident.LaunchIo) void {
    g_svc_base_len = 0;
    while (g_svc_base_len < base.len and g_svc_base_len < PATH_BUF) : (g_svc_base_len += 1) {
        g_svc_base_buf[g_svc_base_len] = base[g_svc_base_len];
    }
    g_svc_launch_io = launch_io;
    svcCopy(g_svc_item.label[0..], "z98feed refresh");
    svcCopy(g_svc_item.exe[0..], "z98feed.exe");
    svcCopy(g_svc_item.args[0..], "--refresh");
    g_svc_item.command_id = 0;
    g_svc_item.mode = resident.LaunchMode.spawn_detached;
    g_svc_item.timeout_ms = 0;
    g_svc_item.singleton = true;
    g_svc_configured = true;
}

pub fn serviceInit(ctx: *resident.Ctx) resident.ResError!void {
    _ = resident.timerSet(ctx.r, RESIDENT_TIMER_ID, RESIDENT_TIMER_MS);
    svcLog("feed timer 3600000\n");
}

pub fn serviceTick(ctx: *resident.Ctx) void {
    if (!g_svc_configured) return;
    const pid = resident.residentLaunch(ctx.r, &g_svc_item, g_svc_launch_io) catch {
        svcLog("feed spawn failed\n");
        _ = resident.timerSet(ctx.r, RESIDENT_TIMER_ID, RESIDENT_TIMER_MS);
        return;
    };
    svcLogPid("feed spawn ", pid);
    _ = resident.timerSet(ctx.r, RESIDENT_TIMER_ID, RESIDENT_TIMER_MS);
}

pub fn serviceCommand(ctx: *resident.Ctx, id: u32) void {
    _ = ctx;
    _ = id;
}

pub fn serviceMessage(ctx: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = ctx;
    _ = msg;
    _ = wparam;
    _ = lparam;
}

pub fn serviceShutdown(ctx: *resident.Ctx) void {
    _ = ctx;
}

pub const SERVICE_TASKS = [1]resident.Task{
    resident.Task{
        .name = "refresh",
        .init = serviceInit,
        .tick = serviceTick,
        .command = serviceCommand,
        .message = serviceMessage,
        .shutdown = serviceShutdown,
    },
};

fn launchSpawn(app: *const void, cmd: [*]u8, cwd: *const void, startup: *void, info: *void, flags: u32) i32 {
    const rc = os.spawnProcessA(app, cmd, cwd, startup, info, flags);
    if (rc == 0) return 0;
    const Proc = struct { hProcess: *void, hThread: *void, dwProcessId: u32, dwThreadId: u32 };
    const pi: *Proc = @ptrCast(*Proc, info);
    _ = os.closeHandle(pi.hThread);
    return rc;
}

fn launchWait(info: *void, timeout_ms: u32) i32 {
    return os.waitForSingleObject(info, timeout_ms);
}

fn launchExitCode(info: *void) u32 {
    var code: u32 = 0;
    _ = os.getExitCodeProcess(info, &code);
    return code;
}

fn launchTerminate(info: *void) void {
    _ = os.terminateProcess(info, 1);
}

fn launchClose(info: *void) void {
    _ = os.closeHandle(info);
}

var g_default_launch_io = resident.LaunchIo{
    .spawn = launchSpawn,
    .wait = launchWait,
    .exit_code = launchExitCode,
    .terminate = launchTerminate,
    .close = launchClose,
};

pub fn serviceDefaultLaunchIo() *const resident.LaunchIo {
    return &g_default_launch_io;
}
