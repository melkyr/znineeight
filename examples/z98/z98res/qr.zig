// qr.zig -- z98res upload URL and in-process QR actions.

const arena_mod = @import("std_arena.zig");
const shell = @import("std_shell.zig");
const net = @import("std_net.zig");
const qr_bmp = @import("../common/qr_bmp.zig");
const parse = @import("std_parse.zig");
const resident = @import("std_resident.zig");
const drop = @import("../z98drop/drop.zig");
const config = @import("config.zig");

fn buildUploadUrl(out: []u8) ?[]const u8 {
    var host_buf: [16]u8 = undefined;
    var host = drop.hostSlice(config.dropPtr());
    if (!config.validDottedIp(host)) {
        var lan_buf: [16]u8 = undefined;
        if (net.lanAddress(lan_buf[0..], config.lanIpSlice())) |selected| {
            host = selected;
        } else {
            const ip = net.localIp() catch return null;
            host = net.formatIp(host_buf[0..], ip);
        }
    }
    var p: usize = 0;
    if (!config.appendStr(out, &p, "http://")) return null;
    if (!config.appendStr(out, &p, host)) return null;
    if (!config.appendByte(out, &p, ':')) return null;
    var nb: [16]u8 = undefined;
    if (!config.appendStr(out, &p, parse.utoa64(nb[0..], @intCast(u64, drop.portOf(config.dropPtr()))))) return null;
    if (!config.appendStr(out, &p, "/?t=")) return null;
    if (!config.appendStr(out, &p, drop.tokenSlice(config.dropPtr()))) return null;
    return out[0..p];
}

pub fn qrPath(out: []u8) ?[]const u8 {
    return config.joinPath(config.baseSlice(), config.QR_NAME, out);
}

// 1-bit BMP: QR cells expanded at 4 px/module with the standard 4-module
// quiet zone. The shared writer inverts renderCells (1 = dark) to the
// std_bmp palette (index 0 black, index 1 white).
pub fn writeQrBmp(arena: *arena_mod.Arena, url: []const u8, path: []const u8) bool {
    arena_mod.reset(arena);
    return qr_bmp.writeQrEncoded(arena, path, url);
}

pub fn showUrlQr() void {
    var url_buf: [160]u8 = undefined;
    const url = buildUploadUrl(url_buf[0..]) orelse {
        config.showError("Upload URL unavailable (local IP lookup failed)");
        config.logLine("url unavailable");
        return;
    };
    if (!drop.qrUrlFits(url)) {
        config.showError("Upload URL is longer than 134 bytes; QR skipped");
        config.logLine("url too long for qr");
        return;
    }
    var path_buf: [config.PATH_BUF]u8 = undefined;
    const path = qrPath(path_buf[0..]) orelse {
        config.showError("QR path is too long");
        return;
    };
    if (!writeQrBmp(config.workArena(), url, path)) {
        config.showError("QR BMP write failed");
        config.logLine("qr write failed");
        return;
    }
    _ = shell.clipboardSetText(url) catch {};
    shell.shellOpen(path) catch config.showError("Could not open qr.bmp");
    config.logLine("show url/qr");
}

pub fn dropQrShow(r: *resident.Resident) void {
    if (!config.dropActive()) {
        config.logLine("qr no listener");
        return;
    }
    var url_buf: [160]u8 = undefined;
    const url = buildUploadUrl(url_buf[0..]) orelse {
        config.logLine("qr url unavailable");
        return;
    };
    if (!drop.qrUrlFits(url)) {
        config.logLine("qr url too long");
        return;
    }
    resident.showQrWindow(r, url, "z98res QR") catch {
        config.logLine("qr window failed");
        return;
    };
    config.logLine("qr window");
}
