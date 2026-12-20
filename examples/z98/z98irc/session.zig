// session.zig — z98irc production session/transport module.
//
// Owns profile/client transport wiring, crash redaction, credential load/save/
// forget, time ensure, TLS 1.3 configuration/connect, IRC line reading with
// overlong discard, the live session loop, and reconnect/backoff. Shared by
// production main.zig and the replay harness tests/z98irc_replay.zig. Contains
// no test flags, recorded server/event file handling, emit/dump helpers, or
// transcript selection.

const std = @import("std");
const gfx = @import("std_gfx.zig");
const arena_mod = @import("std_arena.zig");
const time = @import("std_time.zig");
const time_sync = @import("std_time_sync.zig");
const tls = @import("std_tls.zig");
const tls_io = @import("std_tls_io.zig");
const rand = @import("std_rand.zig");
const x509 = @import("std_x509.zig");
const rootca = @import("std_rootca.zig");
const stream = @import("std_stream.zig");
const cred = @import("../common/cred.zig");
const common_boot = @import("../common/app_boot.zig");
const tls_conn = @import("../common/tls_conn.zig");
const irc = @import("client.zig");
const profile = @import("profile.zig");
const ui = @import("ui.zig");

const STORE_ARENA_SIZE: usize = 512 * 1024;
const TIME_FLOOR: i64 = 1767225600;
const TIME_SLACK: i64 = 86400;
const TIME_TIMEOUT_MS: u32 = 1500;
const CRASH_LOG: []const u8 = "crash.log";
const CRASH_DMP: []const u8 = "crash.dmp";

var g_store_arena_buf: [STORE_ARENA_SIZE]u8 = undefined;
var g_store_arena: arena_mod.Arena = undefined;
var g_store: x509.TrustStore = undefined;
var g_profile: profile.Profile = undefined;
var g_cred: cred.CredentialSlot = undefined;
var g_cred_loaded: bool = false;
var g_crash_installed: bool = false;
var g_now: i64 = 0;

var g_tls_session: tls.TlsSession = undefined;
var g_tls_cfg: tls.TlsConfig = undefined;
var g_tls_rng: rand.Xoshiro256 = undefined;
var g_conn: tls_conn.Conn = undefined;

var g_crash_buf: [4096]u8 = undefined;
var g_crash_log_buf: [256]u8 = undefined;
var g_crash_log_len: usize = 0;
var g_crash_dmp_buf: [256]u8 = undefined;
var g_crash_dmp_len: usize = 0;

fn out(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

pub fn init() void {
    g_conn.connected = false;
    g_cred_loaded = false;
    g_crash_installed = false;
    g_store_arena = arena_mod.init(g_store_arena_buf[0..]);
}

// ---------------------------------------------------------------------------
// Credentials and crash redaction.
// ---------------------------------------------------------------------------

fn setCrashPaths() void {
    g_crash_log_len = common_boot.copyTo(g_crash_log_buf[0..], CRASH_LOG);
    g_crash_dmp_len = common_boot.copyTo(g_crash_dmp_buf[0..], CRASH_DMP);
}

fn crashHandler(ctx: *std.debug.TrapContext) void {
    common_boot.crashHandler(ctx, g_crash_buf[0..], g_crash_dmp_buf[0..g_crash_dmp_len], g_crash_log_buf[0..g_crash_log_len]);
}

pub fn installCrashRedaction() void {
    setCrashPaths();
    std.debug.setTrapHandler(crashHandler);
    cred.installCrashRedaction();
    g_crash_installed = true;
}

pub fn crashInstalled() bool {
    return g_crash_installed;
}

pub fn credLoaded() bool {
    return g_cred_loaded;
}

pub fn initProfile() void {
    profile.init(&g_profile);
}

pub fn loadProfile(path: []const u8) void {
    _ = profile.load(&g_profile, path);
}

pub fn profilePtr() *profile.Profile {
    return &g_profile;
}

pub fn initClient() void {
    irc.init(ui.client(), profile.nick(&g_profile),
        profile.user(&g_profile),
        profile.realname(&g_profile),
        profile.channel(&g_profile));
}

pub fn setSend(ctx: *void, send_fn: fn (*void, []const u8) bool) void {
    irc.setSend(ui.client(), ctx, send_fn);
}

pub fn loadCredential() void {
    g_cred_loaded = false;
    g_cred.len = 0;
    cred.load(&g_cred, profile.credFile(&g_profile)) catch {
        return;
    };
    g_cred_loaded = g_cred.len > 0;
    if (g_cred_loaded) irc.setCredential(ui.client(), g_cred.bytes[0..g_cred.len]);
}

pub fn savePassword(arg: []const u8) i32 {
    if (arg.len == 0 or arg.len > cred.SLOT_BYTES) {
        out("z98irc: bad password\n");
        return 1;
    }
    var w: usize = 0;
    while (w < arg.len) : (w += 1) {
        const c = arg[w];
        if (c < 32 or c > 126) {
            out("z98irc: bad password\n");
            return 1;
        }
    }
    var slot: cred.CredentialSlot = undefined;
    if (hasByte(arg, ':')) {
        slot.len = common_boot.copyTo(slot.bytes[0..], arg);
    } else {
        var at: usize = common_boot.copyTo(slot.bytes[0..], profile.nick(&g_profile));
        slot.bytes[at] = ':';
        at += 1;
        at += common_boot.copyTo(slot.bytes[at..], arg);
        slot.len = at;
    }
    cred.save(&slot, profile.credFile(&g_profile)) catch {
        out("z98irc: credential error\n");
        return 1;
    };
    out("z98irc: password saved\n");
    return 0;
}

pub fn forgetPassword() i32 {
    g_cred.len = 0;
    cred.forget(&g_cred, profile.credFile(&g_profile));
    out("z98irc: credentials forgotten\n");
    return 0;
}

fn hasByte(s: []const u8, b: u8) bool {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == b) return true;
    }
    return false;
}

pub fn redactionMasked() bool {
    if (!g_cred_loaded or g_cred.len == 0) return false;
    var buf: [cred.SLOT_BYTES]u8 = undefined;
    const n = common_boot.copyTo(buf[0..], g_cred.bytes[0..g_cred.len]);
    cred.redactCrashState(buf[0..n]);
    var i: usize = 0;
    while (i < n) : (i += 1) {
        if (buf[i] != '*') return false;
    }
    return true;
}

// ---------------------------------------------------------------------------
// Time and transport.
// ---------------------------------------------------------------------------

pub fn ensureTimeWith(servers: []const []const u8) void {
    var buf: [2048]u8 = undefined;
    var ar = arena_mod.init(buf[0..]);
    const cfg = time_sync.TimeSyncConfig{
        .floor_unix = TIME_FLOOR,
        .regress_slack_sec = TIME_SLACK,
        .state_path = profile.timeState(&g_profile),
        .servers = servers,
        .timeout_ms = TIME_TIMEOUT_MS,
        .allow_approximate = false,
    };
    _ = time_sync.timeEnsure(&ar, cfg) catch {};
    g_now = time.wallClockUnix();
    if (g_now <= 0) g_now = TIME_FLOOR;
}

pub fn ensureTime() void {
    var servers: [2][]const u8 = undefined;
    servers[0] = "pool.ntp.org";
    servers[1] = "time.windows.com";
    ensureTimeWith(servers[0..2]);
}

fn makeTlsConfig(host: []const u8) tls.TlsConfig {
    return tls.TlsConfig{
        .hostname = host,
        .store = &g_store,
        .rng = &g_tls_rng,
        .now_unix = g_now,
        .min_version = tls.TLS_VERSION_13,
        .max_version = tls.TLS_VERSION_13,
        .trust_mode = .ca,
        .alpn_h2 = false,
        .prefer_chacha20 = false,
        .offer_aes256 = true,
        .offer_pq = false,
        .x509_policy = .{
            .require_ca = true,
            .enforce_path_len = true,
            .enforce_key_usage = true,
            .enforce_eku = true,
            .enforce_name_constraints = false,
        },
    };
}

pub fn configureTls(host: []const u8, seed: u64) void {
    g_tls_rng = rand.xoshiroInit(seed);
    g_tls_cfg = makeTlsConfig(host);
}

pub fn tlsConfig() *const tls.TlsConfig {
    return &g_tls_cfg;
}

pub fn loadTrustStore() void {
    rootca.loadStore(&g_store_arena, &g_store) catch {};
}

fn openConnection(host: []const u8, port: u16) bool {
    g_tls_cfg = makeTlsConfig(host);
    return tls_conn.open(&g_conn, host, port, &g_tls_session, &g_tls_rng, &g_tls_cfg);
}

fn closeConnection() void {
    tls_conn.close(&g_conn);
}

fn tlsSrcRead(ctx: *void, buf: []u8) i32 {
    const io: *tls_io.TlsIo = @ptrCast(*tls_io.TlsIo, ctx);
    const n = tls_io.tlsIoReadPump(io, buf) catch |e| {
        if (e == error.WouldBlock) return 0;
        return -1;
    };
    if (n == 0) return -1;
    return @intCast(i32, n);
}

// Two-byte pushback in front of the raw byte source. It lets the IRC overflow
// path peek at the byte after an 8192-byte full-buffer line: a terminator means
// the line is a valid maximum-length line; anything else is an overlong
// continuation that must be discarded.
pub const PushSource = struct {
    inner: stream.ByteSource,
    pending: [2]u8,
    pending_len: usize,
    wait_ctx: *void,
    wait_fn: fn (*void) bool,
};

pub fn pushRead(ctx: *void, buf: []u8) i32 {
    const p: *PushSource = @ptrCast(*PushSource, ctx);
    if (buf.len == 0) return 0;
    if (p.pending_len > 0) {
        var n = p.pending_len;
        if (n > buf.len) n = buf.len;
        var i: usize = 0;
        while (i < n) : (i += 1) buf[i] = p.pending[i];
        var j: usize = n;
        while (j < p.pending_len) : (j += 1) p.pending[j - n] = p.pending[j];
        p.pending_len -= n;
        return @intCast(i32, n);
    }
    return p.inner.read_fn(p.inner.ctx, buf);
}

fn pushUnread(p: *PushSource, bytes: []const u8) void {
    const n = bytes.len;
    if (n > p.pending.len or p.pending_len + n > p.pending.len) return;
    var i: usize = p.pending_len;
    while (i > 0) {
        i -= 1;
        p.pending[i + n] = p.pending[i];
    }
    i = 0;
    while (i < n) : (i += 1) p.pending[i] = bytes[i];
    p.pending_len += n;
}

fn pushPeek(p: *PushSource, dst: *u8) i32 {
    var one: [1]u8 = undefined;
    const r = pushRead(@ptrCast(*void, p), one[0..]);
    if (r <= 0) return r;
    dst.* = one[0];
    return r;
}

// Live sockets may not have the byte after a full-buffer line yet. Wait for it
// so the terminator-vs-continuation decision is not made from would-block.
// A wait failure is reported as would-block so the caller preserves state.
fn pushPeekWait(p: *PushSource, dst: *u8) i32 {
    while (true) {
        const r = pushPeek(p, dst);
        if (r != 0) return r;
        if (!p.wait_fn(p.wait_ctx)) return 0;
    }
    return 0;
}

// Discard bytes through the next LF. Returns 1 when the line ended, 0 when the
// source would block, and -1 when the source closed. Byte-at-a-time so no
// bytes after the newline are consumed and the call is retry-safe.
fn pushDiscardRest(p: *PushSource) i32 {
    var one: [1]u8 = undefined;
    while (true) {
        const r = pushRead(@ptrCast(*void, p), one[0..]);
        if (r < 0) return -1;
        if (r == 0) return 0;
        if (one[0] == '\n') return 1;
    }
    return -1;
}

// Persistent overflow state: the 8192-byte prefix survives a would-block while
// peeking at the next byte, and discard continues across retries until the
// physical line's LF is consumed.
pub const LineState = struct {
    have_prefix: bool,
    prefix_len: usize,
    prefix: [8192]u8,
    cr_boundary: bool,
    discarding: bool,
    overlongs: u32,
};

// Read one IRC line, swallowing the remainder of any overlong physical line.
// The reader returns a full 8192-byte prefix first; the 8192nd byte can be the
// end of a valid maximum-length line or the start of a discarded continuation.
// The prefix is never surfaced when a continuation exists.
pub fn readIrcLine(lr: *stream.TlsLineReader, ps: *PushSource, outbuf: []u8, st: *LineState) ![]const u8 {
    while (true) {
        if (st.discarding) {
            const d = pushDiscardRest(ps);
            if (d == 0) return error.WouldBlock;
            st.discarding = false;
            st.cr_boundary = false;
            lr.overflow_cont = false;
            lr.pending_cr = false;
            lr.len = 0;
            continue;
        }

        if (!st.have_prefix) {
            const line = try stream.tlsLineReaderRead(lr, outbuf);
            const full = (line.len == 8192 and lr.overflow_cont);
            const cr_full = (line.len == 8191 and lr.pending_cr);
            if (!full and !cr_full) return line;
            st.prefix_len = common_boot.copyTo(st.prefix[0..], line);
            st.have_prefix = true;
            st.cr_boundary = cr_full;
        }

        var b0: u8 = 0;
        const r0 = pushPeekWait(ps, &b0);
        if (r0 == 0) return error.WouldBlock;
        if (r0 < 0) {
            st.have_prefix = false;
            st.cr_boundary = false;
            return st.prefix[0..st.prefix_len];
        }
        if (b0 == '\n') {
            pushUnread(ps, "\n");
            st.have_prefix = false;
            st.cr_boundary = false;
            return st.prefix[0..st.prefix_len];
        }
        if (b0 == '\r' and !st.cr_boundary) {
            var b1: u8 = 0;
            const r1 = pushPeekWait(ps, &b1);
            if (r1 == 0) {
                pushUnread(ps, "\r");
                return error.WouldBlock;
            }
            if (r1 > 0 and b1 == '\n') {
                var pair: [2]u8 = undefined;
                pair[0] = '\r';
                pair[1] = '\n';
                pushUnread(ps, pair[0..]);
                st.have_prefix = false;
                st.cr_boundary = false;
                return st.prefix[0..st.prefix_len];
            }
        }

        st.have_prefix = false;
        st.cr_boundary = false;
        st.overlongs += 1;
        st.discarding = true;
    }
    return error.Closed;
}

fn tlsSend(ctx: *void, text: []const u8) bool {
    const io: *tls_io.TlsIo = @ptrCast(*tls_io.TlsIo, ctx);
    var buf: [irc.INPUT_MAX + 2]u8 = undefined;
    const n = common_boot.copyTo(buf[0..], text);
    buf[n] = '\r';
    buf[n + 1] = '\n';
    var off: usize = 0;
    const total = n + 2;
    while (off < total) {
        const w = tls_io.tlsIoWritePump(io, buf[off..total]) catch |e| {
            if (e == error.WouldBlock) {
                if (!tls_conn.waitIo(io, tls_conn.IO_TIMEOUT_MS)) return false;
                continue;
            }
            return false;
        };
        if (w == 0) return false;
        off += w;
    }
    return true;
}

pub fn setLiveSend() void {
    irc.setSend(ui.client(), @ptrCast(*void, &g_conn.io), tlsSend);
}

fn tlsWait(ctx: *void) bool {
    const io: *tls_io.TlsIo = @ptrCast(*tls_io.TlsIo, ctx);
    return tls_conn.waitIo(io, tls_conn.IO_TIMEOUT_MS);
}

// ---------------------------------------------------------------------------
// Live connection loop.
// ---------------------------------------------------------------------------

fn runSession() bool {
    const inner = stream.ByteSource{ .ctx = @ptrCast(*void, &g_conn.io), .read_fn = tlsSrcRead };
    var ps = PushSource{
        .inner = inner,
        .pending = [_]u8{ 0, 0 },
        .pending_len = 0,
        .wait_ctx = @ptrCast(*void, &g_conn.io),
        .wait_fn = tlsWait,
    };
    const bs = stream.ByteSource{ .ctx = @ptrCast(*void, &ps), .read_fn = pushRead };
    var lr = stream.tlsLineReaderInit(bs);
    var scratch: [8192]u8 = undefined;
    var st: LineState = undefined;
    st.have_prefix = false;
    st.prefix_len = 0;
    st.cr_boundary = false;
    st.discarding = false;
    st.overlongs = 0;
    g_conn.connected = true;
    const c = ui.client();
    irc.begin(c);
    var last_draw: u32 = time.ticksMs();
    while (true) {
        var raw: gfx.Event = undefined;
        while (gfx.gfxPollEvent(ui.gfxPtr(), &raw)) {
            if (raw.kind == .close) {
                closeConnection();
                return false;
            }
            ui.handleRawEvent(&raw, time.ticksMs());
        }
        while (true) {
            const line = readIrcLine(&lr, &ps, scratch[0..], &st) catch |e| {
                var k: u32 = 0;
                while (k < st.overlongs) : (k += 1) irc.noteOverflow(c);
                st.overlongs = 0;
                if (e == error.WouldBlock) break;
                closeConnection();
                return true;
            };
            var k: u32 = 0;
            while (k < st.overlongs) : (k += 1) irc.noteOverflow(c);
            st.overlongs = 0;
            irc.handleServerLine(c, line, time.ticksMs());
            if (c.disconnected) {
                closeConnection();
                return true;
            }
            ui.updateTabs();
            ui.updateTopic();
            ui.setStatus();
        }
        const now = time.ticksMs();
        if (now - last_draw >= 100) {
            ui.layoutAndDraw(now);
            last_draw = now;
        }
        if (!gfx.gfxWaitEvent(ui.gfxPtr(), 50)) {
            ui.layoutAndDraw(time.ticksMs());
        }
    }
    return true;
}

fn waitBackoff(total_ms: u32) bool {
    var remaining = total_ms;
    ui.setReconnectRemaining(remaining);
    ui.setStatus();
    ui.layoutAndDraw(time.ticksMs());
    while (remaining > 0) {
        var raw: gfx.Event = undefined;
        while (gfx.gfxPollEvent(ui.gfxPtr(), &raw)) {
            if (raw.kind == .close) {
                ui.setReconnectRemaining(0);
                closeConnection();
                return false;
            }
            ui.handleRawEvent(&raw, time.ticksMs());
        }
        const step: u32 = if (remaining > 100) 100 else remaining;
        time.sleepMs(step);
        remaining -= step;
        ui.setReconnectRemaining(remaining);
        ui.setStatus();
        ui.layoutAndDraw(time.ticksMs());
    }
    ui.setReconnectRemaining(0);
    return true;
}

pub fn runLive() void {
    ensureTime();
    var attempt: u32 = 0;
    while (attempt < 6) {
        if (openConnection(profile.server(&g_profile), g_profile.port)) {
            const ret = runSession();
            closeConnection();
            if (!ret) return;
            attempt = 0;
        }
        attempt += 1;
        const c = ui.client();
        c.disconnected = true;
        c.reconnect_attempt = attempt;
        c.reconnect_delay = irc.backoffMs(attempt);
        if (!waitBackoff(irc.backoffMs(attempt))) return;
    }
}
