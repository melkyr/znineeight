// ingest.zig -- z98res photo-ingest poll, claimed worker supervision, and
// collection open action.

const arena_mod = @import("std_arena.zig");
const os = @import("std_os.zig");
const file_mod = @import("std_file.zig");
const shell = @import("std_shell.zig");
const time = @import("std_time.zig");
const resident = @import("std_resident.zig");
const common_boot = @import("../common/app_boot.zig");
const cache = @import("../z98wall/cache.zig");
const config = @import("config.zig");
const supervision = @import("supervision.zig");

pub const INGEST_TIMER_ID: u32 = 4;
pub const INGEST_TIMER_MS: u32 = 5000;
const INGEST_WORKER_TIMEOUT_MS: u32 = 120000;
const INGEST_MAX_NAME: usize = 96;
const INGEST_CMD_BYTES: usize = 1024;

var g_ingest_cfg: cache.Config = undefined;
var g_ingest_coll_buf: [config.PATH_BUF]u8 = undefined;
var g_ingest_coll_len: usize = 0;
var g_ingest_inbox_buf: [config.PATH_BUF]u8 = undefined;
var g_ingest_inbox_len: usize = 0;
var g_ingest_reject_buf: [config.PATH_BUF]u8 = undefined;
var g_ingest_reject_len: usize = 0;
var g_ingest_work_buf: [config.PATH_BUF]u8 = undefined;
var g_ingest_work_len: usize = 0;
var g_ingest_arena_buf: [config.ARENA_BUF]u8 = undefined;
var g_ingest_ready: bool = false;
var g_ingest_polling: bool = false;
var g_ingest_running: bool = false;
var g_ingest_hproc: *void = undefined;
var g_ingest_start_ms: u32 = 0;
var g_ingest_claim_buf: [config.PATH_BUF]u8 = undefined;
var g_ingest_claim_len: usize = 0;
var g_ingest_spawn_failures: u32 = 0;

fn loadIngestConfig() void {
    cache.defaultConfig(&g_ingest_cfg);
    var tmp: [config.PATH_BUF]u8 = undefined;
    if (config.joinPath(config.baseSlice(), "wall.ini", tmp[0..])) |ini| {
        cache.loadConfig(ini, &g_ingest_cfg);
    }
    g_ingest_coll_len = 0;
    config.storePath(cache.collectionSlice(&g_ingest_cfg), g_ingest_coll_buf[0..],
        &g_ingest_coll_len);
    g_ingest_inbox_len = 0;
    g_ingest_reject_len = 0;
    g_ingest_work_len = 0;
    if (g_ingest_coll_len == 0) return;
    if (config.joinPath(g_ingest_coll_buf[0..g_ingest_coll_len], "INBOX", tmp[0..])) |p| {
        g_ingest_inbox_len = common_boot.copyTo(g_ingest_inbox_buf[0..], p);
    }
    if (g_ingest_inbox_len == 0) return;
    if (config.joinPath(g_ingest_inbox_buf[0..g_ingest_inbox_len], "REJECT", tmp[0..])) |r| {
        g_ingest_reject_len = common_boot.copyTo(g_ingest_reject_buf[0..], r);
    }
    if (config.joinPath(g_ingest_inbox_buf[0..g_ingest_inbox_len], "WORK", tmp[0..])) |w| {
        g_ingest_work_len = common_boot.copyTo(g_ingest_work_buf[0..], w);
    }
}

fn ensureIngestDirs() bool {
    if (g_ingest_coll_len == 0 or g_ingest_inbox_len == 0
        or g_ingest_reject_len == 0 or g_ingest_work_len == 0) {
        return false;
    }
    shell.ensureDir(g_ingest_coll_buf[0..g_ingest_coll_len]) catch return false;
    shell.ensureDir(g_ingest_inbox_buf[0..g_ingest_inbox_len]) catch return false;
    shell.ensureDir(g_ingest_reject_buf[0..g_ingest_reject_len]) catch return false;
    shell.ensureDir(g_ingest_work_buf[0..g_ingest_work_len]) catch return false;
    return true;
}

fn isIngestTemp(name: []const u8) bool {
    if (name.len < 8) return false;
    if (name[0] != 'P' or name[1] != 'A' or name[2] != 'R' or name[3] != 'T') return false;
    if (name[name.len - 4] != '.' or name[name.len - 3] != 'T'
        or name[name.len - 2] != 'M' or name[name.len - 1] != 'P') return false;
    return true;
}

fn validIngestName(name: []const u8) bool {
    if (name.len == 0 or name.len > INGEST_MAX_NAME) return false;
    if (cache.isDotName(name)) return false;
    var i: usize = 0;
    while (i < name.len) : (i += 1) {
        const c = name[i];
        if (c < 32) return false;
        if (c == '\\' or c == '/' or c == ':' or c == '*' or c == '?') return false;
        if (c == '"' or c == '<' or c == '>' or c == '|') return false;
    }
    return true;
}

fn ingestBaseName(path: []const u8) []const u8 {
    var at: usize = path.len;
    var i: usize = path.len;
    while (i > 0) : (i -= 1) {
        const c = path[i - 1];
        if (c == '\\' or c == '/') {
            at = i;
            break;
        }
        at = i - 1;
    }
    return path[at..];
}

fn ingestExePath(out: []u8) ?[]const u8 {
    var tmp: [config.PATH_BUF]u8 = undefined;
    const mp = os.modulePath(tmp[0..]) orelse return null;
    var last: usize = 0;
    var found = false;
    var i: usize = 0;
    while (i < mp.len) : (i += 1) {
        if (mp[i] == '\\' or mp[i] == '/') {
            last = i;
            found = true;
        }
    }
    if (!found) return null;
    var at: usize = 0;
    if (!config.appendStr(out, &at, mp[0 .. last + 1])) return null;
    if (!config.appendStr(out, &at, "z98wall.exe")) return null;
    return out[0..at];
}

fn buildIngestCommand(abs_file: []const u8, out: []u8) ?usize {
    var exe_buf: [config.PATH_BUF]u8 = undefined;
    const exe = ingestExePath(exe_buf[0..]) orelse return null;
    var at: usize = 0;
    if (!config.appendByte(out, &at, '"')) return null;
    if (!config.appendStr(out, &at, exe)) return null;
    if (!config.appendByte(out, &at, '"')) return null;
    if (!config.appendByte(out, &at, ' ')) return null;
    if (!config.appendStr(out, &at, "--ingest ")) return null;
    if (!config.appendByte(out, &at, '"')) return null;
    if (!config.appendStr(out, &at, abs_file)) return null;
    if (!config.appendByte(out, &at, '"')) return null;
    if (at >= out.len) return null;
    out[at] = 0;
    return at;
}

// Spawn one non-blocking detached worker. The cwd is the writable base (not the
// worker cwd) so wall.ini/credit/ntfy resolve the same way as the poller; the
// absolute file path carries the collection so the worker never derives it
// from cwd.
fn spawnIngestWorker(abs_file: []const u8) bool {
    var cmd: [INGEST_CMD_BYTES]u8 = undefined;
    if (buildIngestCommand(abs_file, cmd[0..]) == null) return false;
    var exe_buf: [config.PATH_BUF]u8 = undefined;
    const exe = ingestExePath(exe_buf[0..]) orelse return false;
    var exe_nul: [config.PATH_BUF]u8 = undefined;
    const exe_len = common_boot.copyTo(exe_nul[0..], exe);
    if (exe_len + 1 > exe_nul.len) return false;
    exe_nul[exe_len] = 0;
    var cwd: [config.PATH_BUF]u8 = undefined;
    const n = common_boot.copyTo(cwd[0..], config.baseSlice());
    if (n + 1 > cwd.len) return false;
    cwd[n] = 0;
    var startup: [68]u8 = undefined;
    var i: usize = 0;
    while (i < startup.len) : (i += 1) startup[i] = 0;
    startup[0] = 68;
    var info: supervision.LaunchInfo = undefined;
    const rc = supervision.launchSpawn(
        @ptrCast(*const void, &exe_nul[0]),
        @ptrCast([*]u8, &cmd[0]),
        @ptrCast(*const void, &cwd[0]),
        @ptrCast(*void, &startup[0]),
        @ptrCast(*void, &info),
        os.CREATE_NO_WINDOW);
    if (rc == 0) return false;
    g_ingest_hproc = info.hProcess;
    g_ingest_running = true;
    g_ingest_start_ms = time.ticksMs();
    config.logU32("ingest pid ", info.dwProcessId);
    return true;
}

fn rejectClaimed(reason: []const u8) void {
    if (g_ingest_claim_len == 0) return;
    const claim = g_ingest_claim_buf[0..g_ingest_claim_len];
    if (!file_mod.exists(claim)) return;
    const name = ingestBaseName(claim);
    var tbuf: [config.PATH_BUF]u8 = undefined;
    const target = config.joinPath(g_ingest_reject_buf[0..g_ingest_reject_len],
        if (name.len == 0) "INGEST.BAD" else name, tbuf[0..]) orelse {
        config.logLine("ingest claim reject failed");
        return;
    };
    file_mod.remove(target) catch {};
    file_mod.rename(claim, target) catch {
        config.logLine("ingest claim reject failed");
        return;
    };
    config.logLine(reason);
}

fn ingestReap() void {
    if (!g_ingest_running) return;
    const w = os.waitForSingleObject(g_ingest_hproc, 0);
    if (w != os.WAIT_OBJECT_0) {
        const now = time.ticksMs();
        if (now - g_ingest_start_ms >= INGEST_WORKER_TIMEOUT_MS) {
            _ = os.terminateProcess(g_ingest_hproc, 1);
            _ = os.waitForSingleObject(g_ingest_hproc, 5000);
            var timed_code: u32 = 0;
            _ = os.getExitCodeProcess(g_ingest_hproc, &timed_code);
            _ = os.closeHandle(g_ingest_hproc);
            g_ingest_running = false;
            config.logLine("ingest timed out");
            rejectClaimed("ingest reject worker");
            g_ingest_claim_len = 0;
        }
        return;
    }
    var code: u32 = 0;
    _ = os.getExitCodeProcess(g_ingest_hproc, &code);
    _ = os.closeHandle(g_ingest_hproc);
    g_ingest_running = false;
    config.logU32("ingest exit ", code);
    if (g_ingest_claim_len != 0) {
        rejectClaimed(if (code != 0) "ingest reject worker" else "ingest reject stale");
        g_ingest_claim_len = 0;
    }
}

fn rejectInboxName(name: []const u8) void {
    var sbuf: [config.PATH_BUF]u8 = undefined;
    var tbuf: [config.PATH_BUF]u8 = undefined;
    const src = config.joinPath(g_ingest_inbox_buf[0..g_ingest_inbox_len], name, sbuf[0..]) orelse {
        config.logLine("ingest reject name");
        return;
    };
    const target = config.joinPath(g_ingest_reject_buf[0..g_ingest_reject_len],
        "INGEST.BAD", tbuf[0..]) orelse {
        config.logLine("ingest reject name");
        return;
    };
    file_mod.remove(target) catch {};
    file_mod.rename(src, target) catch {
        config.logLine("ingest reject name");
        return;
    };
    config.logLine("ingest reject name");
}

fn claimAndSpawn(name: []const u8) void {
    var sbuf: [config.PATH_BUF]u8 = undefined;
    var cbuf: [config.PATH_BUF]u8 = undefined;
    const src = config.joinPath(g_ingest_inbox_buf[0..g_ingest_inbox_len], name, sbuf[0..]) orelse {
        rejectInboxName(name);
        return;
    };
    const claim = config.joinPath(g_ingest_work_buf[0..g_ingest_work_len], name, cbuf[0..]) orelse {
        rejectInboxName(name);
        return;
    };
    file_mod.remove(claim) catch {};
    file_mod.rename(src, claim) catch {
        config.logLine("ingest claim failed");
        return;
    };
    g_ingest_claim_len = common_boot.copyTo(g_ingest_claim_buf[0..], claim);
    g_ingest_spawn_failures = 0;
    if (!spawnIngestWorker(claim)) {
        g_ingest_spawn_failures = 1;
        config.logLine("ingest spawn retry");
    }
}

fn ingestPoll() void {
    if (!g_ingest_ready or !supervision.residentReady()) return;
    if (g_ingest_polling) {
        config.logLine("ingest reentry");
        return;
    }
    g_ingest_polling = true;
    ingestReap();
    if (g_ingest_running) {
        config.logLine("ingest busy");
        g_ingest_polling = false;
        return;
    }
    // A prior tick may have claimed a file but failed to create the process
    // (transient CreateProcess failure under load). Retry the same claim before
    // scanning; give up after three attempts so a persistently unspawnable
    // path cannot loop forever.
    if (g_ingest_claim_len != 0) {
        const claim = g_ingest_claim_buf[0..g_ingest_claim_len];
        if (file_mod.exists(claim)) {
            if (!spawnIngestWorker(claim)) {
                g_ingest_spawn_failures += 1;
                if (g_ingest_spawn_failures >= 3) {
                    rejectClaimed("ingest spawn failed");
                    g_ingest_claim_len = 0;
                    g_ingest_spawn_failures = 0;
                } else {
                    config.logLine("ingest spawn retry");
                }
            } else {
                g_ingest_spawn_failures = 0;
            }
            g_ingest_polling = false;
            return;
        }
        g_ingest_claim_len = 0;
        g_ingest_spawn_failures = 0;
    }
    if (!ensureIngestDirs()) {
        config.logLine("ingest dirs failed");
        g_ingest_polling = false;
        return;
    }
    var ar = arena_mod.init(g_ingest_arena_buf[0..]);
    var d = file_mod.openDir(&ar, g_ingest_inbox_buf[0..g_ingest_inbox_len]) catch {
        arena_mod.reset(&ar);
        g_ingest_polling = false;
        return;
    };
    var chosen: [INGEST_MAX_NAME]u8 = undefined;
    var chosen_len: usize = 0;
    while (true) {
        const ent_opt = file_mod.readDir(&ar, &d) catch null;
        if (ent_opt) |ent| {
            if (ent.is_dir or cache.isDotName(ent.name) or isIngestTemp(ent.name)) {
                continue;
            }
            if (!validIngestName(ent.name)) {
                rejectInboxName(ent.name);
                continue;
            }
            if (chosen_len == 0) {
                chosen_len = common_boot.copyTo(chosen[0..], ent.name);
            }
        } else {
            break;
        }
    }
    file_mod.closeDir(&d);
    arena_mod.reset(&ar);
    if (chosen_len != 0) claimAndSpawn(chosen[0..chosen_len]);
    g_ingest_polling = false;
}

pub fn ingestInit(ctx: *resident.Ctx) resident.ResError!void {
    _ = ctx;
    if (config.isSelfTest()) return;
    g_ingest_polling = false;
    g_ingest_running = false;
    g_ingest_claim_len = 0;
    g_ingest_spawn_failures = 0;
    loadIngestConfig();
    if (!ensureIngestDirs()) {
        config.logLine("ingest dirs failed");
        return;
    }
    g_ingest_ready = true;
    config.logLine("ingest ready");
}

pub fn ingestTick(ctx: *resident.Ctx) void {
    if (config.isSelfTest()) return;
    ingestPoll();
    _ = resident.timerSet(ctx.r, INGEST_TIMER_ID, INGEST_TIMER_MS);
    config.logU32("ingest timer ", INGEST_TIMER_MS);
}

pub fn ingestCommand(ctx: *resident.Ctx, id: u32) void {
    _ = ctx;
    _ = id;
}

pub fn ingestMessage(ctx: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = ctx;
    _ = msg;
    _ = wparam;
    _ = lparam;
}

pub fn ingestShutdown(ctx: *resident.Ctx) void {
    _ = ctx;
    if (g_ingest_running) {
        _ = os.terminateProcess(g_ingest_hproc, 1);
        _ = os.waitForSingleObject(g_ingest_hproc, 5000);
        _ = os.closeHandle(g_ingest_hproc);
        g_ingest_running = false;
    }
    if (g_ingest_claim_len != 0) {
        rejectClaimed("ingest reject worker");
        g_ingest_claim_len = 0;
    }
}

pub fn openCollection() void {
    if (g_ingest_coll_len == 0) {
        config.logLine("collection unavailable");
        return;
    }
    shell.shellOpen(g_ingest_coll_buf[0..g_ingest_coll_len]) catch {
        config.showError("Could not open the collection");
        config.logLine("collection open failed");
        return;
    };
    config.logLine("collection open");
}
