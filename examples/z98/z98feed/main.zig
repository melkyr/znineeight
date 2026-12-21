const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const http = @import("std_http.zig");
const tls = @import("std_tls.zig");
const x509 = @import("std_x509.zig");
const rand = @import("std_rand.zig");
const rootca = @import("std_rootca.zig");
const resident = @import("std_resident.zig");
const common_boot = @import("../common/app_boot.zig");
const common_cli = @import("../common/cli.zig");
const common_ini = @import("../common/ini.zig");
const cred = @import("../common/cred.zig");
const tls_http = @import("../common/tls_http.zig");
const plain_http = @import("../common/plain_http.zig");
const known = @import("../common/tofu_pins.zig");
const refresh = @import("refresh.zig");
const time_mod = @import("std_time.zig");
const gfx = @import("std_gfx.zig");
const ui_gfx = @import("../common/ui_gfx.zig");
const ui_replay = @import("../common/ui_replay.zig");
const ui = @import("ui.zig");
const app = @import("app.zig");

const PATH_BUF: usize = 512;
const CRASH_BUF: usize = 4096;
const WORK_ARENA_BYTES: usize = app.PRODUCTION_WORK_ARENA_BYTES;
const TLS_ARENA_BYTES: usize = 1024 * 1024;
const CRED_BUF: usize = 2048;
const CRED_FILE: []const u8 = "z98feed.cred";
const KNOWN_FILE: []const u8 = "known_hosts.ini";
const KNOWN_BANNER: []const u8 = "# z98feed known_hosts v1\n";

const USAGE: []const u8 = "usage: z98feed --refresh [--feed N] [--quiet]\n       z98feed --resident\n       z98feed ui\n";

const EXIT_OK: i32 = 0;
const EXIT_LOCAL: i32 = 1;
const EXIT_USAGE: i32 = 2;
const EXIT_AUTH: i32 = 3;

var g_base_buf: [PATH_BUF]u8 = undefined;
var g_base_len: usize = 0;
var g_cred_path: [PATH_BUF]u8 = undefined;
var g_cred_len: usize = 0;
var g_known_path: [PATH_BUF]u8 = undefined;
var g_known_len: usize = 0;
var g_crash_buf: [CRASH_BUF]u8 = undefined;
var g_crash_dmp: [PATH_BUF]u8 = undefined;
var g_crash_dmp_len: usize = 0;
var g_crash_log: [PATH_BUF]u8 = undefined;
var g_crash_log_len: usize = 0;

var g_gpa: std.gpa.Gpa = undefined;
var g_gpa_inited: bool = false;
var g_work_slice: []u8 = undefined;
var g_work_arena: arena_mod.Arena = undefined;
var g_work_inited: bool = false;
var g_plain_timed: plain_http.TimedState = undefined;
var g_dispatch: u8 = 0;
var g_timed_factory: refresh.TimedFactory = undefined;

var g_net_slice: []u8 = undefined;
var g_tls_arena: arena_mod.Arena = undefined;
var g_tls_inited: bool = false;
var g_root_store: x509.TrustStore = undefined;
var g_empty_anchors: [0]x509.TrustAnchor = undefined;
var g_tls_rng: rand.Xoshiro256 = undefined;
var g_known: known.Store = undefined;
var g_reader_state: app.State = undefined;
var g_reader_adapter_ptr: *void = undefined;

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn startsWith(s: []const u8, p: []const u8) bool {
    if (p.len > s.len) return false;
    var i: usize = 0;
    while (i < p.len) : (i += 1) {
        if (s[i] != p[i]) return false;
    }
    return true;
}

fn prodOut(ctx: *void, data: []const u8) void {
    _ = ctx;
    if (data.len != 0) std.io.write(data);
}

fn prodErr(ctx: *void, data: []const u8) void {
    _ = ctx;
    if (data.len != 0) @stderrWrite(data.ptr, data.len);
}

fn wipeBytes(buf: []u8) void {
    var i: usize = 0;
    while (i < buf.len) : (i += 1) buf[i] = 0;
}

fn setBase() void {
    var tmp: [PATH_BUF]u8 = undefined;
    g_base_len = common_boot.moduleBase(g_base_buf[0..], tmp[0..]).len;
    var p: [PATH_BUF]u8 = undefined;
    if (common_boot.joinPath(g_base_buf[0..g_base_len], CRED_FILE, p[0..])) |v| {
        g_cred_len = common_boot.copyTo(g_cred_path[0..], v);
    }
    if (common_boot.joinPath(g_base_buf[0..g_base_len], KNOWN_FILE, p[0..])) |v| {
        g_known_len = common_boot.copyTo(g_known_path[0..], v);
    }
    if (std.os.env("Z98FEED_CRED")) |ev| {
        if (ev.len > 0 and ev.len <= PATH_BUF) {
            g_cred_len = common_boot.copyTo(g_cred_path[0..], ev);
        }
    }
}

fn crashHandler(ctx: *std.debug.TrapContext) void {
    common_boot.crashHandler(ctx, g_crash_buf[0..], g_crash_dmp[0..g_crash_dmp_len], g_crash_log[0..g_crash_log_len]);
}

fn ensureGpa() bool {
    if (g_gpa_inited) return true;
    var cfg = std.gpa.gpaConfigTarget64();
    g_gpa = std.gpa.gpaInit(cfg) catch return false;
    g_gpa_inited = true;
    return true;
}

fn ensureWorkArena() bool {
    if (g_work_inited) return true;
    if (!ensureGpa()) return false;
    const p = std.gpa.gpaAlloc(&g_gpa, WORK_ARENA_BYTES, 8) orelse return false;
    g_work_slice = p[0..WORK_ARENA_BYTES];
    g_work_arena = arena_mod.init(g_work_slice);
    g_work_inited = true;
    return true;
}

fn cleanupWork() void {
    if (g_work_inited) {
        _ = std.gpa.gpaFree(&g_gpa, g_work_slice);
        g_work_inited = false;
    }
}

fn ensureTls() bool {
    if (g_tls_inited) return true;
    if (!ensureGpa()) return false;
    const p = std.gpa.gpaAlloc(&g_gpa, TLS_ARENA_BYTES, 8) orelse return false;
    g_net_slice = p[0..TLS_ARENA_BYTES];
    g_tls_arena = arena_mod.init(g_net_slice);
    var loaded = true;
    rootca.loadStore(&g_tls_arena, &g_root_store) catch {
        loaded = false;
    };
    if (!loaded) g_root_store = x509.TrustStore{ .anchors = g_empty_anchors[0..] };
    known.init(&g_known);
    known.load(&g_known, g_known_path[0..g_known_len]);
    g_tls_rng = rand.xoshiroInit(0x5A17F00D);
    g_tls_inited = true;
    return true;
}

fn openTlsTimed(url: []const u8, start_ms: u32, connect_ms: u32, total_ms: u32) http.HttpError!http.HttpTransport {
    if (!ensureTls()) return error.ConnectFailed;
    const hp = tls_http.parseHostPort(url) catch return error.ConnectFailed;
    var now = tls_http.currentUnix();
    if (now <= 0) now = 1;
    const cfg = tls.TlsConfig{
        .hostname = hp.host,
        .store = &g_root_store,
        .rng = &g_tls_rng,
        .now_unix = now,
        .min_version = tls.TLS_VERSION_12,
        .max_version = tls.TLS_VERSION_13,
        .trust_mode = .tofu,
        .alpn_h2 = false,
        .prefer_chacha20 = false,
        .offer_aes256 = false,
        .offer_pq = false,
        .x509_policy = .{
            .require_ca = true,
            .enforce_path_len = true,
            .enforce_key_usage = true,
            .enforce_eku = true,
            .enforce_name_constraints = false,
        },
    };
    var t = tls_http.openTransportUrlTlsTimed(url, &g_tls_arena, &cfg, start_ms, connect_ms, total_ms) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.ConnectFailed;
    };
    var sha: [32]u8 = undefined;
    if (!tls_http.peerFingerprint(&t, &sha)) {
        _ = t.close_fn(t.state, true);
        return error.ConnectFailed;
    }
    const na = tls_http.peerNotAfter(&t);
    if (known.find(&g_known, hp.host, hp.port)) |idx| {
        const k = &g_known.entries[idx];
        if (!known.shaEquals(k, sha[0..])) {
            _ = t.close_fn(t.state, true);
            return error.ConnectFailed;
        }
        var expired = false;
        if (k.not_after != 0 and now > k.not_after) expired = true;
        if (na != 0 and now > na) expired = true;
        if (expired) {
            k.not_after = na;
            _ = known.save(&g_known, g_known_path[0..g_known_len], KNOWN_BANNER);
        }
    } else {
        _ = known.add(&g_known, hp.host, hp.port, sha[0..], now, na);
        _ = known.save(&g_known, g_known_path[0..g_known_len], KNOWN_BANNER);
    }
    return t;
}

fn openCombinedTimed(state: *void, url: []const u8, start_ms: u32, connect_ms: u32, total_ms: u32) http.HttpError!http.HttpTransport {
    _ = state;
    if (startsWith(url, "http://")) {
        return plain_http.openTimed(&g_plain_timed, url, start_ms, connect_ms, total_ms);
    }
    if (startsWith(url, "https://")) {
        return openTlsTimed(url, start_ms, connect_ms, total_ms);
    }
    return error.BadUrl;
}

fn cleanupTls() void {
    if (g_tls_inited) {
        _ = std.gpa.gpaFree(&g_gpa, g_net_slice);
        g_tls_inited = false;
    }
}

fn readCredBody(path: []const u8, out_body: []u8, out_len: *usize) i32 {
    out_len.* = 0;
    if (path.len == 0 or !file_mod.exists(path)) return EXIT_OK;
    var slot: cred.CredentialSlot = undefined;
    slot.len = 0;
    cred.load(&slot, path) catch {
        slot.len = 0;
    };
    if (slot.len > 0) {
        if (slot.len > out_body.len) {
            wipeBytes(slot.bytes[0..slot.len]);
            return EXIT_AUTH;
        }
        var i: usize = 0;
        while (i < slot.len) : (i += 1) out_body[i] = slot.bytes[i];
        const copied = slot.len;
        wipeBytes(slot.bytes[0..slot.len]);
        out_len.* = copied;
        return EXIT_OK;
    }
    const fd = std.io.fileOpen(path, false) orelse return EXIT_AUTH;
    var n: usize = 0;
    while (n < out_body.len) {
        const r = std.io.fileRead(fd, out_body[n..]);
        if (r == 0) break;
        n += r;
    }
    var extra: [1]u8 = undefined;
    const e = std.io.fileRead(fd, extra[0..]);
    std.io.fileClose(fd);
    if (e != 0) return EXIT_AUTH;
    out_len.* = n;
    return EXIT_OK;
}

fn loadAuth(arena: *arena_mod.Arena, cred_path: []const u8, out_auth: *[]const u8) i32 {
    out_auth.* = "";
    var body: [CRED_BUF]u8 = undefined;
    var body_len: usize = 0;
    const rc = readCredBody(cred_path, body[0..], &body_len);
    if (rc != EXIT_OK) return rc;
    if (body_len == 0) return EXIT_OK;
    var user: []const u8 = "";
    var pass: []const u8 = "";
    var in_feed = false;
    var pos: usize = 0;
    while (common_ini.nextLine(body[0..body_len], &pos)) |line| {
        if (common_ini.sectionName(line)) |name| {
            in_feed = common_cli.eq(name, "feed");
        } else if (in_feed) {
            if (common_ini.splitKeyValue(line)) |kv| {
                if (common_cli.eq(kv.key, "user")) {
                    user = kv.value;
                } else if (common_cli.eq(kv.key, "pass")) {
                    pass = kv.value;
                }
            }
        }
    }
    cred.registerRedactionSecret(body[0..body_len]);
    if (pass.len > 0) cred.registerRedactionSecret(pass);
    if (user.len == 0 or pass.len == 0) {
        wipeBytes(body[0..body_len]);
        return EXIT_OK;
    }
    const auth = http.basicAuthValue(arena, user, pass) catch {
        wipeBytes(body[0..body_len]);
        return EXIT_AUTH;
    };
    wipeBytes(body[0..body_len]);
    out_auth.* = auth;
    return EXIT_OK;
}

fn parseFeedArg(s: []const u8) i32 {
    const pv = common_cli.parseU32(s);
    if (pv) |v| {
        if (v > 2147483647) return -1;
        return @intCast(i32, v);
    }
    return -1;
}

fn usageExit() void {
    prodErr(nullVoid(), USAGE);
    std.os.exit(EXIT_USAGE);
}

fn runRefresh(feed_filter: i32, quiet: bool) void {
    if (!ensureWorkArena()) {
        prodErr(nullVoid(), "z98feed: out of memory\n");
        std.os.exit(EXIT_LOCAL);
    }
    plain_http.timedInit(&g_plain_timed, &g_work_arena);
    g_dispatch = 0;
    g_timed_factory = refresh.TimedFactory{ .state = @ptrCast(*void, &g_dispatch), .open_fn = openCombinedTimed };

    var auth: []const u8 = "";
    const auth_rc = loadAuth(&g_work_arena, g_cred_path[0..g_cred_len], &auth);
    if (auth_rc != EXIT_OK) {
        prodErr(nullVoid(), "z98feed: credential error\n");
        cleanupTls();
        cleanupWork();
        std.os.exit(auth_rc);
    }

    var now = tls_http.currentUnix();
    if (now <= 0) now = 1;
    var out = refresh.Output{
        .ctx = nullVoid(),
        .out_fn = prodOut,
        .err_fn = prodErr,
    };
    const rc = refresh.runTimed(&g_work_arena, g_base_buf[0..g_base_len], feed_filter, quiet, now, auth, &g_timed_factory, &out);
    cleanupTls();
    cleanupWork();
    std.os.exit(rc);
}

fn readerInit(ctx: *resident.Ctx) resident.ResError!void {
    _ = ctx;
}

fn readerTick(ctx: *resident.Ctx) void {
    _ = ctx;
}

fn readerCommand(ctx: *resident.Ctx, id: u32) void {
    _ = ctx;
    _ = id;
}

fn readerMessage(ctx: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = ctx;
    _ = msg;
    _ = wparam;
    _ = lparam;
}

fn readerShutdown(ctx: *resident.Ctx) void {
    _ = ctx;
}

const READER_TASKS = [1]resident.Task{
    resident.Task{
        .name = "reader",
        .init = readerInit,
        .tick = readerTick,
        .command = readerCommand,
        .message = readerMessage,
        .shutdown = readerShutdown,
    },
};

fn readerCycleTheme(ctx: *void) bool {
    if (@isWindows()) {
        const st: *app.State = @ptrCast(*app.State, ctx);
        const ad: *ui_gfx.Adapter = @ptrCast(*ui_gfx.Adapter, g_reader_adapter_ptr);
        const cur = ui_gfx.getTheme(ad);
        const next: gfx.Theme = if (cur == .white) .solarized else .white;
        if (!ui_gfx.setTheme(ad, &st.ui, next)) return false;
        return true;
    }
    return false;
}

fn runReader() i32 {
    if (@isWindows()) {
    if (!ensureWorkArena()) return EXIT_LOCAL;
    const r = resident.open("z98feed reader", READER_TASKS[0..]) catch return EXIT_LOCAL;
    var gptr: *gfx.Gfx = gfx.gfxOpen("z98feed", 100, 40) catch {
        resident.close(r);
        cleanupWork();
        return 3;
    };
    var adapter: ui_gfx.Adapter = undefined;
    ui_gfx.init(&adapter, gptr);
    g_reader_adapter_ptr = @ptrCast(*void, &adapter);
    var settings = ui_gfx.defaultSettings();
    _ = ui_gfx.loadSettings(ui_gfx.SETTINGS_PATH, &settings);
    app.initState(&g_reader_state, &g_work_arena, ui_gfx.backend(&adapter), g_base_buf[0..g_base_len]);
    app.setResident(&g_reader_state, @ptrCast(*void, r));
    app.setThemeCycle(&g_reader_state, @ptrCast(*void, &g_reader_state), readerCycleTheme);
    _ = ui_gfx.setTheme(&adapter, &g_reader_state.ui, settings.theme);
    ui.prepareLayout(&g_reader_state);
    _ = ui_gfx.drawFrame(&adapter, &g_reader_state.ui, time_mod.ticksMs());
    while (!g_reader_state.quit_requested) {
        _ = resident.pollQrWindow(r);
        var raw: gfx.Event = undefined;
        if (!gfx.gfxPollEvent(gptr, &raw)) {
            if (!gfx.gfxWaitEvent(gptr, 100)) {
                const now = time_mod.ticksMs();
                var tev = ui_replay.baseEvent(now);
                tev.kind = .timer;
                _ = app.handleEvent(&g_reader_state, &tev);
                _ = resident.pollQrWindow(r);
                ui.prepareLayout(&g_reader_state);
                _ = ui_gfx.drawFrame(&adapter, &g_reader_state.ui, time_mod.ticksMs());
                continue;
            }
            if (!gfx.gfxPollEvent(gptr, &raw)) continue;
        }
        if (raw.kind == .close) break;
        const now = time_mod.ticksMs();
        var ev = ui_replay.mapGfxEvent(&raw, now);
        if (raw.kind == .resize) {
            const geom = ui_gfx.fitGrid(gptr, ev.cols, ev.rows);
            ev.cols = geom.cols;
            ev.rows = geom.rows;
        }
        _ = app.handleEvent(&g_reader_state, &ev);
        _ = resident.pollQrWindow(r);
        ui.prepareLayout(&g_reader_state);
        _ = ui_gfx.drawFrame(&adapter, &g_reader_state.ui, time_mod.ticksMs());
    }
    ui_gfx.close(&adapter);
    gfx.gfxClose(gptr);
    resident.close(r);
    cleanupWork();
    return EXIT_OK;
    } else {
        return EXIT_USAGE;
    }
}

var g_open_busy: bool = false;

fn openResident() ?*resident.Resident {
    return resident.open("z98feed", refresh.SERVICE_TASKS[0..]) catch |e| {
        if (e == error.AlreadyRunning) {
            g_open_busy = true;
            return null;
        }
        g_open_busy = false;
        return null;
    };
}

fn runResident() void {
    refresh.serviceConfigure(g_base_buf[0..g_base_len], refresh.serviceDefaultLaunchIo());
    const ro = openResident();
    if (ro) |r| {
        _ = resident.timerSet(r, refresh.RESIDENT_TIMER_ID, refresh.RESIDENT_TIMER_MS);
        resident.dispatchMessage(r, resident.WM_TIMER, refresh.RESIDENT_TIMER_ID, 0);
        resident.run(r);
        resident.close(r);
        std.os.exit(EXIT_OK);
    } else {
        if (g_open_busy) std.os.exit(EXIT_OK);
        std.os.exit(EXIT_LOCAL);
    }
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    std.os.initArgs(argc, argv);
    setBase();
    common_boot.setCrashPaths(g_base_buf[0..g_base_len], g_crash_dmp[0..], &g_crash_dmp_len, g_crash_log[0..], &g_crash_log_len);
    std.debug.setTrapHandler(crashHandler);
    cred.installCrashRedaction();

    var mode: u8 = 0;
    var quiet = false;
    var feed_filter: i32 = -1;
    var i: usize = 1;
    while (i < std.os.argc()) : (i += 1) {
        const a = std.os.argv(i);
        if (common_cli.eq(a, "--refresh")) {
            if (mode != 0 and mode != 1) usageExit();
            mode = 1;
        } else if (common_cli.eq(a, "--resident")) {
            if (mode != 0 and mode != 2) usageExit();
            mode = 2;
        } else if (common_cli.eq(a, "ui")) {
            if (mode != 0) usageExit();
            mode = 3;
        } else if (common_cli.eq(a, "--quiet")) {
            quiet = true;
        } else if (common_cli.eq(a, "--feed")) {
            if (i + 1 >= std.os.argc()) usageExit();
            i += 1;
            const idx = parseFeedArg(std.os.argv(i));
            if (idx < 0) usageExit();
            feed_filter = idx;
        } else if (startsWith(a, "--feed=")) {
            const idx = parseFeedArg(a[7..]);
            if (idx < 0) usageExit();
            feed_filter = idx;
        } else {
            usageExit();
        }
    }
    if (mode == 0) usageExit();
    if (mode == 2 and (quiet or feed_filter >= 0)) usageExit();
    if (mode == 3 and (quiet or feed_filter >= 0)) usageExit();

    if (mode == 1) {
        runRefresh(feed_filter, quiet);
    } else if (mode == 2) {
        runResident();
    } else {
        if (@isWindows()) {
            const rc_ui = runReader();
            std.os.exit(rc_ui);
        } else {
            prodErr(nullVoid(), "z98feed: ui requires Windows\n");
            std.os.exit(EXIT_USAGE);
        }
    }
}
