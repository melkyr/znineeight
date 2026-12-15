// menu.zig -- z98res tray menu loading, item launches, LAN picker, and wall
// task callbacks.

const net = @import("std_net.zig");
const resident = @import("std_resident.zig");
const common_boot = @import("../common/app_boot.zig");
const config = @import("config.zig");
const qr = @import("qr.zig");
const ingest = @import("ingest.zig");
const supervision = @import("supervision.zig");

pub const WALL_TIMER_ID: u32 = 3;
pub const WALL_TIMER_MS: u32 = 6 * 60 * 60 * 1000;
const WALL_TIMEOUT_MS: u32 = 120000;

var g_wall_item: resident.MenuItem = undefined;
var g_wall_item_ready: bool = false;
var g_wall_running: bool = false;
var g_clip_item: resident.MenuItem = undefined;
var g_clip_item_ready: bool = false;
var g_arch_item: resident.MenuItem = undefined;
var g_arch_item_ready: bool = false;
var g_sky_item: resident.MenuItem = undefined;
var g_sky_item_ready: bool = false;
var g_up_item: resident.MenuItem = undefined;
var g_up_item_ready: bool = false;

fn zeroItem(m: *resident.MenuItem) void {
    var i: usize = 0;
    while (i < m.label.len) : (i += 1) m.label[i] = 0;
    i = 0;
    while (i < m.exe.len) : (i += 1) m.exe[i] = 0;
    i = 0;
    while (i < m.args.len) : (i += 1) m.args[i] = 0;
    m.command_id = 0;
    m.mode = resident.LaunchMode.in_process;
    m.timeout_ms = 0;
    m.singleton = false;
}

fn defaultWallItem() resident.MenuItem {
    var m: resident.MenuItem = undefined;
    zeroItem(&m);
    _ = common_boot.copyTo(m.label[0..], "Refresh wallpaper now");
    _ = common_boot.copyTo(m.exe[0..], "z98wall.exe");
    _ = common_boot.copyTo(m.args[0..], "--once");
    m.command_id = config.ID_WALL;
    m.mode = resident.LaunchMode.spawn_wait;
    m.timeout_ms = WALL_TIMEOUT_MS;
    m.singleton = true;
    return m;
}

fn defaultClipItem() resident.MenuItem {
    var m: resident.MenuItem = undefined;
    zeroItem(&m);
    _ = common_boot.copyTo(m.label[0..], "Share clipboard");
    _ = common_boot.copyTo(m.exe[0..], "z98clip.exe");
    _ = common_boot.copyTo(m.args[0..], "");
    m.command_id = config.ID_CLIP;
    m.mode = resident.LaunchMode.spawn_detached;
    m.timeout_ms = 0;
    m.singleton = true;
    return m;
}

pub fn initClipItem() void {
    g_clip_item = defaultClipItem();
    g_clip_item_ready = true;
}

fn cstrSlice(buf: []const u8) []const u8 {
    var i: usize = 0;
    while (i < buf.len and buf[i] != 0) : (i += 1) {}
    return buf[0..i];
}

fn findMenuItem(r: *resident.Resident, id: u32) ?resident.MenuItem {
    var i: usize = 0;
    while (i < r.menu_count) : (i += 1) {
        if (r.menu[i].command_id == id) return r.menu[i];
    }
    return null;
}

pub fn loadMenus(r: *resident.Resident) void {
    var tmp: [config.PATH_BUF]u8 = undefined;
    if (config.joinPath(config.baseSlice(), config.INI_NAME, tmp[0..])) |ini| {
        resident.residentMenuLoad(r, ini) catch {
            config.logLine("menu parse failed");
            r.menu_count = 0;
        };
    }
    config.logU32("menu count ", @intCast(u32, r.menu_count));

    var i: usize = 0;
    while (i < r.menu_count) : (i += 1) {
        _ = resident.menuAdd(r, r.menu[i].command_id, cstrSlice(r.menu[i].label[0..]));
    }

    g_wall_item_ready = false;
    g_arch_item_ready = false;
    g_sky_item_ready = false;
    g_up_item_ready = false;
    if (findMenuItem(r, config.ID_WALL)) |item| {
        g_wall_item = item;
        g_wall_item_ready = true;
    } else {
        g_wall_item = defaultWallItem();
        g_wall_item_ready = true;
    }
    if (findMenuItem(r, config.ID_ARCH)) |item| {
        g_arch_item = item;
        g_arch_item_ready = true;
    }
    if (findMenuItem(r, config.ID_SKY)) |item| {
        g_sky_item = item;
        g_sky_item_ready = true;
    }
    if (findMenuItem(r, config.ID_UP)) |item| {
        g_up_item = item;
        g_up_item_ready = true;
    }
}

pub fn initLanPicker(r: *resident.Resident) void {
    var cands: [8]net.IpAddr = undefined;
    const n = net.lanCandidates(&cands);
    if (n > 1) {
        var i: usize = 0;
        while (i < n) : (i += 1) {
            var ipb: [config.LAN_IP_BUF]u8 = undefined;
            const ip = net.formatIp(ipb[0..], cands[i]);
            var label: [48]u8 = undefined;
            var at: usize = 0;
            _ = config.appendStr(label[0..], &at, "LAN: ");
            _ = config.appendStr(label[0..], &at, ip);
            _ = resident.menuAdd(r, config.ID_LAN_BASE + @intCast(u32, i), label[0..at]);
        }
        config.logU32("lan candidates ", @intCast(u32, n));
    } else if (n == 1 and config.lanIpSlice().len == 0) {
        var ipb: [config.LAN_IP_BUF]u8 = undefined;
        const ip = net.formatIp(ipb[0..], cands[0]);
        config.setLanIpRaw(ip);
    }
}

fn lanPick(id: u32) bool {
    if (id < config.ID_LAN_BASE) return false;
    const idx: usize = @intCast(usize, id - config.ID_LAN_BASE);
    var cands: [8]net.IpAddr = undefined;
    const n = net.lanCandidates(&cands);
    if (idx >= n) return false;
    var ipb: [config.LAN_IP_BUF]u8 = undefined;
    const ip = net.formatIp(ipb[0..], cands[idx]);
    config.setLanIp(ip);
    return true;
}

fn lanPickerAction() void {
    var cands: [8]net.IpAddr = undefined;
    const n = net.lanCandidates(&cands);
    if (n == 1) {
        var ipb: [config.LAN_IP_BUF]u8 = undefined;
        const ip = net.formatIp(ipb[0..], cands[0]);
        config.setLanIp(ip);
        return;
    }
    config.logU32("lan picker ", @intCast(u32, n));
}

fn wallLaunch() void {
    if (!g_wall_item_ready or !supervision.residentReady()) return;
    if (g_wall_running) {
        config.logLine("wall busy");
        return;
    }
    g_wall_running = true;
    const code = resident.residentLaunch(supervision.residentPtr(), &g_wall_item, supervision.launchIo()) catch |e| {
        if (e == error.TimedOut) {
            config.logLine("wall timed out");
        } else if (e == error.AlreadyRunning) {
            config.logLine("wall already running");
        } else if (e == error.SpawnFailed) {
            config.logLine("wall spawn failed");
        } else {
            config.logLine("wall path failed");
        }
        @intCast(u32, 0xFFFFFFFF)
    };
    if (code != @intCast(u32, 0xFFFFFFFF)) config.logU32("wall exit ", code);
    g_wall_running = false;
}

fn clipLaunch() void {
    if (!g_clip_item_ready or !supervision.residentReady()) return;
    const pid = resident.residentLaunch(supervision.residentPtr(), &g_clip_item, supervision.launchIo()) catch |e| {
        if (e == error.AlreadyRunning) {
            config.logLine("clip already running");
        } else if (e == error.SpawnFailed) {
            config.logLine("clip spawn failed");
        } else {
            config.logLine("clip path failed");
        }
        @intCast(u32, 0xFFFFFFFF)
    };
    if (pid != @intCast(u32, 0xFFFFFFFF)) config.logU32("clip pid ", pid);
}

fn archLaunch() void {
    if (!g_arch_item_ready or !supervision.residentReady()) {
        config.logLine("arch not configured");
        return;
    }
    const pid = resident.residentLaunch(supervision.residentPtr(), &g_arch_item, supervision.launchIo()) catch |e| {
        if (e == error.AlreadyRunning) {
            config.logLine("arch already running");
        } else if (e == error.SpawnFailed) {
            config.logLine("arch spawn failed");
        } else {
            config.logLine("arch path failed");
        }
        return;
    };
    config.logU32("arch pid ", pid);
}

fn skyLaunch() void {
    if (!g_sky_item_ready or !supervision.residentReady()) {
        config.logLine("sky not configured");
        return;
    }
    const pid = resident.residentLaunch(supervision.residentPtr(), &g_sky_item, supervision.launchIo()) catch |e| {
        if (e == error.AlreadyRunning) {
            config.logLine("sky already running");
        } else if (e == error.SpawnFailed) {
            config.logLine("sky spawn failed");
        } else {
            config.logLine("sky path failed");
        }
        return;
    };
    config.logU32("sky pid ", pid);
}

fn upLaunch() void {
    if (!g_up_item_ready or !supervision.residentReady()) {
        config.logLine("up not configured");
        return;
    }
    const pid = resident.residentLaunch(supervision.residentPtr(), &g_up_item, supervision.launchIo()) catch |e| {
        if (e == error.AlreadyRunning) {
            config.logLine("up already running");
        } else if (e == error.SpawnFailed) {
            config.logLine("up spawn failed");
        } else {
            config.logLine("up path failed");
        }
        return;
    };
    config.logU32("up pid ", pid);
}

pub fn wallInit(ctx: *resident.Ctx) resident.ResError!void {
    _ = ctx;
}

pub fn wallTick(ctx: *resident.Ctx) void {
    if (config.isSelfTest()) return;
    wallLaunch();
    _ = resident.timerSet(ctx.r, WALL_TIMER_ID, WALL_TIMER_MS);
    config.logU32("wall timer ", WALL_TIMER_MS);
}

pub fn wallCommand(ctx: *resident.Ctx, id: u32) void {
    if (config.isSelfTest()) return;
    if (id == config.ID_WALL) {
        wallLaunch();
        _ = resident.timerSet(ctx.r, WALL_TIMER_ID, WALL_TIMER_MS);
        config.logU32("wall timer ", WALL_TIMER_MS);
        return;
    }
    if (id == config.ID_DROP_QR) {
        qr.dropQrShow(ctx.r);
        return;
    }
    if (id == config.ID_LAN) {
        lanPickerAction();
        return;
    }
    if (id == config.ID_CLIP) {
        clipLaunch();
        return;
    }
    if (id == config.ID_ARCH) {
        archLaunch();
        return;
    }
    if (id == config.ID_SKY) {
        skyLaunch();
        return;
    }
    if (id == config.ID_UP) {
        upLaunch();
        return;
    }
    if (id == config.ID_COLLECTION) {
        ingest.openCollection();
        return;
    }
    if (id >= config.ID_LAN_BASE and id < config.ID_LAN_BASE + 8) {
        if (!lanPick(id)) config.logLine("lan pick failed");
    }
}

pub fn wallMessage(ctx: *resident.Ctx, msg: u32, wparam: u32, lparam: i32) void {
    _ = ctx;
    _ = msg;
    _ = wparam;
    _ = lparam;
}

pub fn wallShutdown(ctx: *resident.Ctx) void {
    _ = ctx;
}
