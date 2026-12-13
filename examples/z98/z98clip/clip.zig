// clip.zig -- clipboard handoff engine for z98clip (P5-M4C Task 13).
//
// Routes: GET /clip?t=TOKEN renders the current OS clipboard in a textarea;
// POST /clip?t=TOKEN replaces the OS clipboard with the request body. Every
// route requires the per-run 22-character Base64url token in `t=TOKEN`.
// Responses always carry `Connection: close`; HEAD writes headers only.
//
// The engine is a standalone listener. z98res launches z98clip.exe detached;
// it does not share the z98drop listener and never pumps a second message
// loop. The resident hub passes its hidden window to start(); the engine then
// uses WSAAsyncSelect and receives FD_* events through asyncEvent().
//
// The ANSI filter and 32 KiB cap come from the shared std_shell_clip module;
// this file has no local duplicate. Clipboard access goes through std_shell's
// clipboardSetText/clipboardGetText (the getter retries and reports busy as
// null instead of hanging).
//
// Z98 subset only; free functions, no generics, strict @intCast, switch else.

@cInclude("<std_os_prelude.h>");
@cInclude("<wincrypt.h>");

const std = @import("std");
const net = @import("std_net.zig");
const wsa = @import("std_wsa_async.zig");
const http1 = @import("std_http1.zig");
const lan_http = @import("../common/lan_http.zig");
const file_mod = @import("std_file.zig");
const arena_mod = @import("std_arena.zig");
const time = @import("std_time.zig");
const parse = @import("std_parse.zig");
const shell_mod = @import("std_shell.zig");
const cliplib = @import("std_shell_clip.zig");

pub const MAX_CONN: usize = 2;
pub const HARD_MAX_CONN: u32 = 2;
pub const HEADER_CAP: usize = 8192;
pub const BODY_CAP: usize = 96 * 1024;
pub const PAGE_CAP: usize = 96 * 1024;
pub const RESP_CAP: usize = 4096;
pub const DEFAULT_PORT: u16 = 8081;
pub const DEFAULT_TTL_SEC: u32 = 300;
pub const HARD_MAX_TTL_SEC: u32 = 3600;
pub const HEADER_TIMEOUT_MS: u32 = 10000;
pub const BODY_TIMEOUT_MS: u32 = 30000;
pub const TOTAL_TIMEOUT_MS: u32 = 600000;

pub const STATE_NAME: []const u8 = "clip.state";
pub const LOG_NAME: []const u8 = "clip.log";
pub const TOKEN_LEN: usize = 22;

const PATH_CAP: usize = 300;
const ARENA_CAP: usize = 65536;
const LAN_IP_CAP: usize = 16;
const HOST_CAP: usize = 160;
const LOG_ARENA_CAP: usize = 1024;


pub const ClipError = error{
    PathFailed,
    BindFailed,
    StateFailed,
    WsaFailed,
    Disabled,
};


const Phase = enum(u8) {
    idle = 0,
    read_headers = 1,
    read_body = 2,
    send_continue = 3,
    write_response = 4,
};

const Conn = struct {
    active: bool,
    fd: net.Socket,
    phase: Phase,
    header_buf: [HEADER_CAP]u8,
    header_len: usize,
    body_buf: [BODY_CAP]u8,
    body_used: usize,
    body_remaining: i64,
    resp_buf: [RESP_CAP]u8,
    w: http1.Conn,
    req: http1.Request,
    accepted_ms: u32,
    last_ms: u32,
    resp_body_len: usize,
    resp_body_sent: usize,
    resp_headers_done: bool,
};

pub const Clip = struct {
    arena_buf: [ARENA_CAP]u8,
    arena: arena_mod.Arena,
    host_buf: [HOST_CAP]u8,
    host_len: usize,
    lan_ip_buf: [LAN_IP_CAP]u8,
    lan_ip_len: usize,
    state_path: [PATH_CAP]u8,
    state_len: usize,
    log_path: [PATH_CAP]u8,
    log_len: usize,
    port: u16,
    ttl_sec: u32,
    enabled: bool,
    token: [TOKEN_LEN]u8,
    token_len: usize,
    listener: net.Socket,
    has_listener: bool,
    hwnd: *void,
    text_buf: [cliplib.MAX_CLIP]u8,
    page_buf: [PAGE_CAP]u8,
    conns: [MAX_CONN]Conn,
};

// --- bytes/paths ------------------------------------------------------------


fn nullVoidPtr() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn copyTo(dst: []u8, src: []const u8) usize {
    var n: usize = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

fn joinPath(dir: []const u8, name: []const u8, out: []u8) ?[]const u8 {
    var sep = false;
    if (dir.len > 0) {
        const last = dir[dir.len - 1];
        if (last != '\\' and last != '/') sep = true;
    }
    var need = dir.len + name.len;
    if (sep) need += 1;
    if (need > out.len) return null;
    var at: usize = 0;
    var i: usize = 0;
    while (i < dir.len) : (i += 1) {
        out[at] = dir[i];
        at += 1;
    }
    if (sep) {
        out[at] = '\\';
        at += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        out[at] = name[i];
        at += 1;
    }
    return out[0..need];
}

fn appendStr(dst: []u8, at: *usize, s: []const u8) bool {
    if (at.* + s.len > dst.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) dst[at.* + i] = s[i];
    at.* += s.len;
    return true;
}

fn appendByte(dst: []u8, at: *usize, c: u8) bool {
    if (at.* >= dst.len) return false;
    dst[at.*] = c;
    at.* += 1;
    return true;
}

fn utoaStr(buf: []u8, v: u64) []const u8 {
    return parse.utoa64(buf, v);
}

// --- logging/state ----------------------------------------------------------

pub fn logLine(e: *Clip, msg: []const u8) void {
    if (e.log_len == 0) return;
    var ar_buf: [LOG_ARENA_CAP]u8 = undefined;
    var ar = arena_mod.init(ar_buf[0..]);
    var f = file_mod.open(&ar, e.log_path[0..e.log_len], file_mod.Mode.Append) catch return;
    _ = file_mod.write(&f, msg) catch {
        file_mod.close(&f);
        return;
    };
    _ = file_mod.write(&f, "\n") catch {};
    file_mod.flush(&f) catch {};
    file_mod.close(&f);
}

fn statusListen(e: *Clip) void {
    var buf: [64]u8 = undefined;
    var p: usize = 0;
    _ = appendStr(buf[0..], &p, "z98clip: listening on port ");
    var nb: [24]u8 = undefined;
    _ = appendStr(buf[0..], &p, utoaStr(nb[0..], @intCast(u64, e.port)));
    logLine(e, buf[0..p]);
}

fn writeState(e: *Clip) bool {
    return lan_http.writeTokenState(e.state_path[0..e.state_len], e.token[0..e.token_len]);
}


// --- config -----------------------------------------------------------------

fn truthy(value: []const u8) bool {
    if (std.str.eqIgnoreCase(value, "true")) return true;
    if (std.str.eqIgnoreCase(value, "yes")) return true;
    if (std.str.eqIgnoreCase(value, "on")) return true;
    return eq(value, "1");
}

fn setDefaults(e: *Clip) void {
    e.enabled = false;
    e.port = DEFAULT_PORT;
    e.ttl_sec = DEFAULT_TTL_SEC;
    e.host_len = 0;
    e.lan_ip_len = 0;
}

fn parseClipKey(e: *Clip, line: []const u8) void {
    const eq_at = std.str.findChar(line, '=') orelse return;
    const key = std.str.trim(line[0..eq_at]);
    const value = std.str.trim(line[eq_at + 1 ..]);
    if (eq(key, "clip_enabled")) {
        e.enabled = truthy(value);
        return;
    }
    if (eq(key, "clip_ttl")) {
        if (parse.parseUint(value)) |v| {
            var t = v;
            if (t == 0) t = DEFAULT_TTL_SEC;
            if (t > HARD_MAX_TTL_SEC) t = HARD_MAX_TTL_SEC;
            e.ttl_sec = @intCast(u32, t);
        }
        return;
    }
    if (eq(key, "host")) {
        e.host_len = copyTo(e.host_buf[0..], value);
        return;
    }
    if (eq(key, "port")) {
        if (parse.parseUint(value)) |v| {
            if (v >= 1 and v <= 65535) e.port = @intCast(u16, v);
        }
        return;
    }
}

fn parseResidentKey(e: *Clip, line: []const u8) void {
    const eq_at = std.str.findChar(line, '=') orelse return;
    const key = std.str.trim(line[0..eq_at]);
    const value = std.str.trim(line[eq_at + 1 ..]);
    if (eq(key, "lan_ip")) {
        e.lan_ip_len = copyTo(e.lan_ip_buf[0..], value);
        return;
    }
}

pub fn loadConfig(e: *Clip, base: []const u8) void {
    e.arena = arena_mod.init(e.arena_buf[0..]);
    setDefaults(e);

    var ini_buf: [PATH_CAP]u8 = undefined;
    const ini = joinPath(base, "resident.ini", ini_buf[0..]) orelse return;
    arena_mod.reset(&e.arena);
    const body = file_mod.readAll(&e.arena, ini) catch {
        arena_mod.reset(&e.arena);
        return;
    };

    var in_clip = false;
    var in_resident = false;
    var pos: usize = 0;
    while (pos <= body.len) {
        var end = pos;
        while (end < body.len and body[end] != '\n') : (end += 1) {}
        const line = std.str.trim(body[pos..end]);
        if (line.len > 0 and line[0] != '#' and line[0] != ';') {
            if (line[0] == '[') {
                const close = std.str.findChar(line, ']');
                if (close) |at| {
                    const name = std.str.trim(line[1..at]);
                    in_clip = eq(name, "clip");
                    in_resident = eq(name, "resident");
                } else {
                    in_clip = false;
                    in_resident = false;
                }
            } else if (in_clip) {
                parseClipKey(e, line);
            } else if (in_resident) {
                parseResidentKey(e, line);
            }
        }
        if (end == body.len) break;
        pos = end + 1;
    }
    arena_mod.reset(&e.arena);
}

pub fn enabledOf(e: *const Clip) bool {
    return e.enabled;
}

pub fn ttlSecondsOf(e: *const Clip) u32 {
    return e.ttl_sec;
}

pub fn hostSlice(e: *const Clip) []const u8 {
    return e.host_buf[0..e.host_len];
}

pub fn lanIpSlice(e: *const Clip) []const u8 {
    return e.lan_ip_buf[0..e.lan_ip_len];
}

pub fn portOf(e: *const Clip) u16 {
    return e.port;
}

pub fn tokenSlice(e: *const Clip) []const u8 {
    return e.token[0..e.token_len];
}



// --- connection lifecycle ---------------------------------------------------

fn resetW(c: *Conn) void {
    c.w = http1.connSocket(c.fd, c.resp_buf[0..]);
}

fn resetResponse(c: *Conn) void {
    c.resp_body_len = 0;
    c.resp_body_sent = 0;
    c.resp_headers_done = false;
}

fn closeConn(c: *Conn) void {
    if (c.active) net.close(c.fd);
    c.active = false;
    c.phase = Phase.idle;
    c.header_len = 0;
    c.body_used = 0;
    c.body_remaining = 0;
    resetResponse(c);
}

fn initConn(c: *Conn, fd: net.Socket) void {
    c.active = false;
    c.fd = fd;
    c.phase = Phase.read_headers;
    c.header_len = 0;
    c.body_used = 0;
    c.body_remaining = 0;
    resetW(c);
    resetResponse(c);
    c.accepted_ms = time.ticksMs();
    c.last_ms = c.accepted_ms;
}

fn countActive(e: *const Clip) u32 {
    var n: u32 = 0;
    var i: usize = 0;
    while (i < MAX_CONN) : (i += 1) {
        if (e.conns[i].active) n += 1;
    }
    return n;
}

fn findFreeIndex(e: *Clip) ?usize {
    var i: usize = 0;
    while (i < MAX_CONN) : (i += 1) {
        if (!e.conns[i].active) return i;
    }
    return null;
}

fn findConn(e: *Clip, fd: net.Socket) ?*Conn {
    var i: usize = 0;
    while (i < MAX_CONN) : (i += 1) {
        if (e.conns[i].active and e.conns[i].fd == fd) return &e.conns[i];
    }
    return null;
}

fn acceptLoop(e: *Clip) void {
    if (!e.has_listener) return;
    while (countActive(e) < HARD_MAX_CONN) {
        const opt = net.tcpAccept(&e.listener) catch return;
        if (opt) |fd| {
            const idx = findFreeIndex(e) orelse {
                net.close(fd);
                return;
            };
            const slot = &e.conns[idx];
            initConn(slot, fd);
            slot.active = true;
            if (e.hwnd != nullVoidPtr()) {
                wsa.bindToWindow(&slot.fd, e.hwnd, 0x0401, wsa.FD_READ | wsa.FD_WRITE | wsa.FD_CLOSE) catch {
                    closeConn(slot);
                    continue;
                };
            } else {
                net.setNonBlocking(&slot.fd) catch {
                    closeConn(slot);
                    continue;
                };
            }
        } else {
            return;
        }
    }
}

// --- response writer --------------------------------------------------------

fn drain(c: *Conn) bool {
    while (c.w.sent < c.w.used) {
        http1.flush(&c.w) catch |err| {
            if (err == error.WouldBlock) return false;
            closeConn(c);
            return false;
        };
    }
    return true;
}

fn pumpResponse(c: *Conn) void {
    if (!c.active) return;
    if (!c.resp_headers_done) {
        if (!drain(c)) return;
        c.resp_headers_done = true;
    }
    while (c.resp_body_sent < c.resp_body_len) {
        if (!drain(c)) return;
        var n = c.resp_body_len - c.resp_body_sent;
        if (n > c.w.out.len) n = c.w.out.len;
        http1.writeBody(&c.w, c.body_buf[c.resp_body_sent .. c.resp_body_sent + n]) catch |err| {
            if (err == error.WouldBlock) return;
            closeConn(c);
            return;
        };
        c.resp_body_sent += n;
    }
    if (!drain(c)) return;
    closeConn(c);
}

fn beginResponse(c: *Conn, code: u16, reason: []const u8, ctype: []const u8, length: u64, send_len: usize) void {
    resetW(c);
    resetResponse(c);
    c.resp_body_len = send_len;
    c.resp_body_sent = 0;
    c.phase = Phase.write_response;
    http1.writeStatus(&c.w, code, reason) catch {
        closeConn(c);
        return;
    };
    http1.writeHeader(&c.w, "Content-Type", ctype) catch {
        closeConn(c);
        return;
    };
    var nb: [24]u8 = undefined;
    http1.writeHeader(&c.w, "Content-Length", utoaStr(nb[0..], length)) catch {
        closeConn(c);
        return;
    };
    http1.writeHeader(&c.w, "Connection", "close") catch {
        closeConn(c);
        return;
    };
    http1.endHeaders(&c.w) catch {
        closeConn(c);
        return;
    };
    pumpResponse(c);
}

fn sendBodyResponse(c: *Conn, code: u16, reason: []const u8, ctype: []const u8, body: []const u8, head: bool) void {
    if (body.len > c.body_buf.len) {
        sendText(c, 500, "Internal Server Error", "response too large\n", head);
        return;
    }
    var i: usize = 0;
    while (i < body.len) : (i += 1) c.body_buf[i] = body[i];
    var send_len = body.len;
    if (head) send_len = 0;
    beginResponse(c, code, reason, ctype, @intCast(u64, body.len), send_len);
}

fn sendText(c: *Conn, code: u16, reason: []const u8, text: []const u8, head: bool) void {
    sendBodyResponse(c, code, reason, "text/plain", text, head);
}

fn sendError(c: *Conn, code: u16, reason: []const u8, head: bool) void {
    var body: [96]u8 = undefined;
    var p: usize = 0;
    _ = appendStr(body[0..], &p, reason);
    _ = appendByte(body[0..], &p, '\n');
    sendText(c, code, reason, body[0..p], head);
}

// --- page -------------------------------------------------------------------

fn appendEscaped(out: []u8, at: *usize, s: []const u8) bool {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c == '&') {
            if (!appendStr(out, at, "&amp;")) return false;
        } else if (c == '<') {
            if (!appendStr(out, at, "&lt;")) return false;
        } else if (c == '>') {
            if (!appendStr(out, at, "&gt;")) return false;
        } else if (c == '"') {
            if (!appendStr(out, at, "&quot;")) return false;
        } else {
            if (!appendByte(out, at, c)) return false;
        }
    }
    return true;
}

fn buildPage(e: *Clip, text: []const u8, busy: bool, out: []u8) ?usize {
    var p: usize = 0;
    if (!appendStr(out, &p, "<!doctype html><title>z98clip</title><h1>z98clip</h1>\n")) return null;
    if (busy) {
        if (!appendStr(out, &p, "<p>Clipboard busy. Try again shortly.</p>\n")) return null;
    } else {
        if (!appendStr(out, &p, "<p>Clipboard ready.</p>\n")) return null;
    }
    if (!appendStr(out, &p, "<form method=\"post\" action=\"/clip?t=")) return null;
    if (!appendStr(out, &p, tokenSlice(e))) return null;
    if (!appendStr(out, &p, "\" enctype=\"text/plain\">\n<textarea name=\"text\" rows=\"16\" cols=\"72\">")) return null;
    if (!appendEscaped(out, &p, text)) return null;
    if (!appendStr(out, &p, "</textarea><br><button>Set clipboard</button></form>\n")) return null;
    return p;
}

fn sendPage(e: *Clip, c: *Conn, text: []const u8, busy: bool, head: bool) void {
    const n = buildPage(e, text, busy, e.page_buf[0..]) orelse {
        sendError(c, 500, "Internal Server Error", head);
        return;
    };
    sendBodyResponse(c, 200, "OK", "text/html", e.page_buf[0..n], head);
}

// --- routes -----------------------------------------------------------------

fn handleGet(e: *Clip, c: *Conn, head: bool) void {
    if (!eq(c.req.path, "/clip")) {
        sendError(c, 404, "Not Found", head);
        return;
    }
    var busy = false;
    var n: usize = 0;
    arena_mod.reset(&e.arena);
    const raw_opt = shell_mod.clipboardGetText(&e.arena);
    if (raw_opt) |raw| {
        var dropped: usize = 0;
        n = cliplib.filterText(raw, e.text_buf[0..], &dropped);
    } else {
        busy = true;
        n = 0;
    }
    arena_mod.reset(&e.arena);
    sendPage(e, c, e.text_buf[0..n], busy, head);
}

fn finishPost(e: *Clip, c: *Conn) void {
    var src = c.body_buf[0..c.body_used];
    if (src.len >= 5 and std.str.startsWith(src, "text=")) src = src[5..];
    var dropped: usize = 0;
    const n = cliplib.filterText(src, e.text_buf[0..], &dropped);
    shell_mod.clipboardSetText(e.text_buf[0..n]) catch {
        sendError(c, 503, "Service Unavailable", false);
        return;
    };
    sendPage(e, c, e.text_buf[0..n], false, false);
}

fn driveBody(e: *Clip, c: *Conn) void {
    while (c.active and c.phase == Phase.read_body) {
        if (c.body_remaining <= 0) {
            finishPost(e, c);
            return;
        }
        if (c.body_used >= c.body_buf.len) {
            sendError(c, 413, "Payload Too Large", false);
            return;
        }
        var want: usize = c.body_buf.len - c.body_used;
        if (c.body_remaining < @intCast(i64, want)) want = @intCast(usize, c.body_remaining);
        const r = net.recvNonBlocking(&c.fd, c.body_buf[c.body_used .. c.body_used + want]) catch |err| {
            if (err == error.WouldBlock) return;
            closeConn(c);
            return;
        };
        if (r == 0) {
            closeConn(c);
            return;
        }
        c.last_ms = time.ticksMs();
        c.body_used += r;
        c.body_remaining -= @intCast(i64, r);
    }
}

fn startBody(e: *Clip, c: *Conn) void {
    c.phase = Phase.read_body;
    driveBody(e, c);
}

fn handleHeaders(e: *Clip, c: *Conn, used: usize) void {
    const head = eq(c.req.method, "HEAD");
    if (!lan_http.authorize(c.req.query, e.token[0..e.token_len])) {
        sendError(c, 403, "Forbidden", head);
        return;
    }

    if (eq(c.req.method, "POST")) {
        if (!eq(c.req.path, "/clip")) {
            sendError(c, 404, "Not Found", false);
            return;
        }
        if (c.req.content_length < 0) {
            sendError(c, 411, "Length Required", false);
            return;
        }
        if (c.req.content_length > @intCast(i64, BODY_CAP)) {
            sendError(c, 413, "Payload Too Large", false);
            return;
        }
        c.body_remaining = c.req.content_length;
        c.body_used = 0;
        var leftover = c.header_len - used;
        if (leftover > c.body_buf.len) {
            sendError(c, 413, "Payload Too Large", false);
            return;
        }
        if (leftover > @intCast(usize, c.body_remaining)) leftover = @intCast(usize, c.body_remaining);
        var i: usize = 0;
        while (i < leftover) : (i += 1) c.body_buf[i] = c.header_buf[used + i];
        c.body_used = leftover;
        c.body_remaining -= @intCast(i64, leftover);
        if (c.req.expect_continue and leftover == 0 and c.body_remaining > 0) {
            resetW(c);
            resetResponse(c);
            c.phase = Phase.send_continue;
            http1.writeStatus(&c.w, 100, "Continue") catch {
                closeConn(c);
                return;
            };
            http1.endHeaders(&c.w) catch {
                closeConn(c);
                return;
            };
            if (!drain(c)) return;
            resetResponse(c);
            startBody(e, c);
            return;
        }
        startBody(e, c);
        return;
    }

    if (eq(c.req.method, "GET") or head) {
        handleGet(e, c, head);
        return;
    }

    sendError(c, 405, "Method Not Allowed", false);
}


fn readAvailable(e: *Clip, c: *Conn) void {
    while (c.active) {
        if (c.phase == Phase.read_headers) {
            if (c.header_len >= HEADER_CAP) {
                sendError(c, 431, "Request Header Fields Too Large", false);
                return;
            }
            const want = HEADER_CAP - c.header_len;
            const r = net.recvNonBlocking(&c.fd, c.header_buf[c.header_len .. c.header_len + want]) catch |err| {
                if (err == error.WouldBlock) return;
                closeConn(c);
                return;
            };
            if (r == 0) {
                closeConn(c);
                return;
            }
            c.last_ms = time.ticksMs();
            c.header_len += r;
            const parsed = http1.parseRequest(c.header_buf[0..c.header_len], &c.req) catch |err| {
                const code = lan_http.statusForHttpError(err);
                sendError(c, code, lan_http.reasonForStatus(code), false);
                return;
            };
            if (parsed) |used| {
                handleHeaders(e, c, used);
                return;
            }
            continue;
        }
        if (c.phase == Phase.read_body) {
            driveBody(e, c);
            return;
        }
        return;
    }
}

fn handleWritable(e: *Clip, c: *Conn) void {
    if (c.phase == Phase.send_continue) {
        if (!drain(c)) return;
        resetResponse(c);
        startBody(e, c);
        return;
    }
    if (c.phase == Phase.write_response) pumpResponse(c);
}

// --- public lifecycle -------------------------------------------------------

pub fn start(e: *Clip, base: []const u8, hwnd: *void) ClipError!void {
    if (!e.enabled) return error.Disabled;
    e.hwnd = hwnd;
    e.listener = -1;
    e.has_listener = false;

    var sp: [PATH_CAP]u8 = undefined;
    const state_path = joinPath(base, STATE_NAME, sp[0..]) orelse return error.PathFailed;
    e.state_len = copyTo(e.state_path[0..], state_path);
    var lp: [PATH_CAP]u8 = undefined;
    const log_path = joinPath(base, LOG_NAME, lp[0..]) orelse return error.PathFailed;
    e.log_len = copyTo(e.log_path[0..], log_path);

    lan_http.makeToken(&e.token);
    e.token_len = lan_http.TOKEN_LEN;
    if (!writeState(e)) return error.StateFailed;

    var i: usize = 0;
    while (i < MAX_CONN) : (i += 1) initConn(&e.conns[i], -1);

    const wsa_rc = net.init();
    if (wsa_rc != 0) return error.WsaFailed;
    e.listener = net.tcpListen(e.port, @intCast(u32, HARD_MAX_CONN)) catch {
        logLine(e, "z98clip: bind failed");
        return error.BindFailed;
    };
    e.has_listener = true;
    if (hwnd != nullVoidPtr()) {
        wsa.bindToWindow(&e.listener, hwnd, 0x0401, wsa.FD_ACCEPT | wsa.FD_READ | wsa.FD_WRITE | wsa.FD_CLOSE) catch {
            logLine(e, "z98clip: WSAAsyncSelect failed");
            return error.WsaFailed;
        };
    } else {
        net.setNonBlocking(&e.listener) catch {
            logLine(e, "z98clip: setNonBlocking failed");
            return error.BindFailed;
        };
    }
    statusListen(e);
}

pub fn shutdown(e: *Clip) void {
    var i: usize = 0;
    while (i < MAX_CONN) : (i += 1) {
        if (e.conns[i].active) closeConn(&e.conns[i]);
    }
    if (e.has_listener) {
        net.close(e.listener);
        e.has_listener = false;
    }
    net.cleanup();
}

pub fn tick(e: *Clip) void {
    const now = time.ticksMs();
    var i: usize = 0;
    while (i < MAX_CONN) : (i += 1) {
        const c = &e.conns[i];
        if (!c.active) continue;
        const age = now -% c.accepted_ms;
        if (age > TOTAL_TIMEOUT_MS) {
            closeConn(c);
            continue;
        }
        if (c.phase == Phase.read_headers or c.phase == Phase.send_continue) {
            if (age > HEADER_TIMEOUT_MS) closeConn(c);
            continue;
        }
        if (c.phase == Phase.read_body) {
            if (now -% c.last_ms > BODY_TIMEOUT_MS) closeConn(c);
        }
    }
}

pub fn asyncEvent(e: *Clip, wparam: u32, lparam: i32) void {
    if (!e.has_listener) return;
    const fd: net.Socket = @intCast(net.Socket, wparam);
    const ev = wsa.event(lparam);
    const er = wsa.eventError(lparam);
    if (fd == e.listener) {
        if ((ev & wsa.FD_ACCEPT) != 0) acceptLoop(e);
        return;
    }
    const c = findConn(e, fd) orelse return;
    if (er != 0) {
        closeConn(c);
        return;
    }
    if ((ev & wsa.FD_READ) != 0) readAvailable(e, c);
    if (c.active and (ev & wsa.FD_WRITE) != 0) handleWritable(e, c);
    if (c.active and (ev & wsa.FD_CLOSE) != 0) {
        readAvailable(e, c);
        if (c.active) closeConn(c);
    }
}
