// main.zig — z98dav: WebDAV CLI (ls/get/put/rm/mkdir/move).
//
// App-only client over frozen std_dav. Plain http:// uses common/plain_http;
// https:// uses the shared common/tls_http TOFU configuration with
// common/tofu_pins pin persistence in known_hosts.ini (mismatch hard-blocks;
// first contact pins; expired pins are refreshed). Credentials live in
// z98dav.cred beside the executable (or --cred/Z98DAV_CRED) through
// common/cred.zig; passwords are never logged. Default credential path:
// <exe-dir>/z98dav.cred.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const http = @import("std_http.zig");
const tls = @import("std_tls.zig");
const x509 = @import("std_x509.zig");
const rand = @import("std_rand.zig");
const rootca = @import("std_rootca.zig");
const common_boot = @import("../common/app_boot.zig");
const cred = @import("../common/cred.zig");
const tls_http = @import("../common/tls_http.zig");
const plain_http = @import("../common/plain_http.zig");
const known = @import("../common/tofu_pins.zig");
const cli = @import("cli.zig");
const time_mod = @import("std_time.zig");
const gfx = @import("std_gfx.zig");
const ui_gfx = @import("../common/ui_gfx.zig");
const ui_replay = @import("../common/ui_replay.zig");
const app_ui = @import("ui.zig");
const commander = @import("app.zig");

const PATH_BUF: usize = 512;
const CRASH_BUF: usize = 4096;
const WORK_ARENA_BYTES: usize = 512 * 1024;
const TLS_ARENA_BYTES: usize = 1024 * 1024;
const CONNECT_TIMEOUT_MS: u32 = 15000;
const CRED_FILE: []const u8 = "z98dav.cred";
const KNOWN_FILE: []const u8 = "known_hosts.ini";
const KNOWN_BANNER: []const u8 = "# z98dav known_hosts v1\n";

var g_base_buf: [PATH_BUF]u8 = undefined;
var g_base_len: usize = 0;
var g_cred_path: [PATH_BUF]u8 = undefined;
var g_cred_len: usize = 0;
var g_crash_buf: [CRASH_BUF]u8 = undefined;
var g_crash_dmp: [PATH_BUF]u8 = undefined;
var g_crash_dmp_len: usize = 0;
var g_crash_log: [PATH_BUF]u8 = undefined;
var g_crash_log_len: usize = 0;

var g_work_buf: [WORK_ARENA_BYTES]u8 = undefined;
var g_work_arena = arena_mod.init(g_work_buf[0..]);
var g_plain_state: plain_http.PlainState = undefined;
var g_plain_factory: http.TransportFactory = undefined;
var g_dispatch: u8 = 0;
var g_factory: http.TransportFactory = undefined;

var g_gpa: std.gpa.Gpa = undefined;
var g_net_slice: []u8 = undefined;
var g_tls_arena: arena_mod.Arena = undefined;
var g_tls_inited: bool = false;
var g_root_store: x509.TrustStore = undefined;
var g_empty_anchors: [0]x509.TrustAnchor = undefined;
var g_tls_rng: rand.Xoshiro256 = undefined;
var g_known: known.Store = undefined;
var g_cmd_words: [32768]u64 = undefined;
var g_cmd_adapter_ptr: *void = undefined;

extern "c" fn isatty(fd: i32) i32;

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

fn detectTty() bool {
    if (@isWindows()) return false;
    return isatty(2) != 0;
}

fn setBase() void {
    var tmp: [PATH_BUF]u8 = undefined;
    g_base_len = common_boot.moduleBase(g_base_buf[0..], tmp[0..]).len;
    var p: [PATH_BUF]u8 = undefined;
    if (common_boot.joinPath(g_base_buf[0..g_base_len], CRED_FILE, p[0..])) |v| {
        g_cred_len = common_boot.copyTo(g_cred_path[0..], v);
    }
}

fn crashHandler(ctx: *std.debug.TrapContext) void {
    common_boot.crashHandler(ctx, g_crash_buf[0..], g_crash_dmp[0..g_crash_dmp_len], g_crash_log[0..g_crash_log_len]);
}

fn ensureTls() bool {
    if (g_tls_inited) return true;
    var cfg = std.gpa.gpaConfigTarget64();
    g_gpa = std.gpa.gpaInit(cfg) catch return false;
    const p = std.gpa.gpaAlloc(&g_gpa, TLS_ARENA_BYTES, 8) orelse return false;
    g_net_slice = p[0..TLS_ARENA_BYTES];
    g_tls_arena = arena_mod.init(g_net_slice);
    var loaded = true;
    rootca.loadStore(&g_tls_arena, &g_root_store) catch {
        loaded = false;
    };
    if (!loaded) g_root_store = x509.TrustStore{ .anchors = g_empty_anchors[0..] };
    known.init(&g_known);
    known.load(&g_known, KNOWN_FILE);
    g_tls_rng = rand.xoshiroInit(0x5A17C0DE);
    g_tls_inited = true;
    return true;
}

fn openTls(url: []const u8) http.HttpError!http.HttpTransport {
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
    var t = tls_http.openTransportUrlTls(url, &g_tls_arena, &cfg) catch |e| {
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
            _ = known.save(&g_known, KNOWN_FILE, KNOWN_BANNER);
        }
    } else {
        _ = known.add(&g_known, hp.host, hp.port, sha[0..], now, na);
        _ = known.save(&g_known, KNOWN_FILE, KNOWN_BANNER);
    }
    return t;
}

fn openCombined(state: *void, url: []const u8) http.HttpError!http.HttpTransport {
    _ = state;
    if (startsWith(url, "http://")) {
        return g_plain_factory.open_fn(g_plain_factory.state, url);
    }
    if (startsWith(url, "https://")) {
        return openTls(url);
    }
    return error.BadUrl;
}

fn cmdCycleTheme(ctx: *void) bool {
    if (@isWindows()) {
        const st: *commander.State = @ptrCast(*commander.State, ctx);
        const ad: *ui_gfx.Adapter = @ptrCast(*ui_gfx.Adapter, g_cmd_adapter_ptr);
        const cur = ui_gfx.getTheme(ad);
        const next: gfx.Theme = if (cur == .white) .solarized else .white;
        if (!ui_gfx.setTheme(ad, &st.ui, next)) return false;
        return true;
    } else {
        return false;
    }
}

fn cmdProgressDraw(ctx: *void) void {
    if (@isWindows()) {
        const st: *commander.State = @ptrCast(*commander.State, ctx);
        const ad: *ui_gfx.Adapter = @ptrCast(*ui_gfx.Adapter, g_cmd_adapter_ptr);
        app_ui.prepareLayout(st);
        _ = ui_gfx.drawFrame(ad, &st.ui, time_mod.ticksMs());
    }
}

fn runCommander(factory: *http.TransportFactory, cred_path: []const u8) i32 {
    if (@isWindows()) {
        var gptr: *gfx.Gfx = gfx.gfxOpen("z98dav", 100, 40) catch return 3;
        const st: *commander.State = @ptrCast(*commander.State, &g_cmd_words[0]);
        var adapter: ui_gfx.Adapter = undefined;
        ui_gfx.init(&adapter, gptr);
        g_cmd_adapter_ptr = @ptrCast(*void, &adapter);
        var settings = ui_gfx.defaultSettings();
        _ = ui_gfx.loadSettings(ui_gfx.SETTINGS_PATH, &settings);
        commander.initState(st, &g_work_arena, ui_gfx.backend(&adapter), factory, cred_path, ".");
        _ = ui_gfx.setTheme(&adapter, &st.ui, settings.theme);
        st.theme_ctx = @ptrCast(*void, st);
        st.theme_cycle_fn = cmdCycleTheme;
        st.progress_ctx = @ptrCast(*void, st);
        st.progress_hook = cmdProgressDraw;
        app_ui.prepareLayout(st);
        _ = ui_gfx.drawFrame(&adapter, &st.ui, time_mod.ticksMs());
        while (!st.quit_requested) {
            var raw: gfx.Event = undefined;
            if (!gfx.gfxPollEvent(gptr, &raw)) {
                if (!gfx.gfxWaitEvent(gptr, 100)) {
                    const now_i = time_mod.ticksMs();
                    commander.tick(st, now_i);
                    app_ui.prepareLayout(st);
                    _ = ui_gfx.drawFrame(&adapter, &st.ui, time_mod.ticksMs());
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
            _ = commander.handleEvent(st, &ev);
            commander.tick(st, time_mod.ticksMs());
            app_ui.prepareLayout(st);
            _ = ui_gfx.drawFrame(&adapter, &st.ui, time_mod.ticksMs());
        }
        ui_gfx.close(&adapter);
        gfx.gfxClose(gptr);
        return 0;
    } else {
        return 3;
    }
}

fn cleanupTls() void {
    if (g_tls_inited) {
        _ = std.gpa.gpaFree(&g_gpa, g_net_slice);
        g_tls_inited = false;
    }
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    std.os.initArgs(argc, argv);
    setBase();
    common_boot.setCrashPaths(g_base_buf[0..g_base_len], g_crash_dmp[0..], &g_crash_dmp_len, g_crash_log[0..], &g_crash_log_len);
    std.debug.setTrapHandler(crashHandler);
    cred.installCrashRedaction();

    if (g_cred_len == 0) {
        prodErr(nullVoid(), "z98dav: missing credentials\n");
        std.os.exit(2);
    }
    plain_http.init(&g_plain_state, &g_work_arena, CONNECT_TIMEOUT_MS);
    g_plain_factory = plain_http.factory(&g_plain_state);
    g_factory = http.TransportFactory{ .state = @ptrCast(*void, &g_dispatch), .open_fn = openCombined };

    const ac = std.os.argc();
    if (ac > 33) {
        prodErr(nullVoid(), "z98dav: too many arguments\n");
        std.os.exit(2);
    }
    var args_buf: [32][]const u8 = undefined;
    var n: usize = 0;
    var i: usize = 1;
    while (i < ac) : (i += 1) {
        args_buf[n] = std.os.argv(i);
        n += 1;
    }

    if (n > 0 and std.str.eql(args_buf[0], "ui")) {
        if (@isWindows()) {
            const rc_ui = runCommander(&g_factory, g_cred_path[0..g_cred_len]);
            cleanupTls();
            std.os.exit(rc_ui);
        } else {
            prodErr(nullVoid(), "z98dav: ui requires Windows\n");
            std.os.exit(2);
        }
    }

    var env_url: []const u8 = "";
    var env_url_set = false;
    if (std.os.env("Z98DAV_URL")) |u| {
        env_url = u;
        env_url_set = true;
    }
    var env_cred: []const u8 = "";
    var env_cred_set = false;
    if (std.os.env("Z98DAV_CRED")) |c| {
        env_cred = c;
        env_cred_set = true;
    }

    var out = cli.Output{
        .ctx = nullVoid(),
        .out_fn = prodOut,
        .err_fn = prodErr,
        .tty = detectTty(),
    };
    const rc = cli.run(args_buf[0..n], env_url, env_url_set, env_cred, env_cred_set,
        g_cred_path[0..g_cred_len], &g_factory, &g_work_arena, &out);
    cleanupTls();
    std.os.exit(rc);
}
