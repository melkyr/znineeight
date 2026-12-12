// drop.zig -- shared LAN drop engine for z98drop (foreground) and z98res
// (resident tray hub), P5-M2 design §9.2.
//
// Routes: GET / (upload form), GET /shots (outbox BMP list), GET /shots/<name>
// (BMP download), POST /upload (multipart stream). Every route requires the
// persisted 22-character Base64url token in `t=TOKEN`. Responses always carry
// `Connection: close`; HEAD writes headers and Content-Length but no body.
//
// The foreground app drives the engine with std_net.select on a non-blocking
// listener (no tray, one std_resident task). The resident hub passes the
// hidden window to init; the engine then uses WSAAsyncSelect and receives
// FD_* events through asyncEvent() from WM_SOCKET.
//
// Security review note: token comparison is a single fixed-length loop over
// the 22 expected bytes with a mismatch accumulator; it never exits early on
// the first unequal byte. Equal vector: the token read from drop.state.
// Mismatch vectors: a token with one character flipped and an absent token.
//
// Z98 subset only; free functions, no generics, strict @intCast, switch else.

@cInclude("<std_os_prelude.h>");
@cInclude("<wincrypt.h>");

const std = @import("std");
const net = @import("std_net.zig");
const wsa = @import("std_wsa_async.zig");
const http1 = @import("std_http1.zig");
const mp = @import("std_multipart.zig");
const path83 = @import("std_path83.zig");
const state_mod = @import("std_state.zig");
const file_mod = @import("std_file.zig");
const arena_mod = @import("std_arena.zig");
const time = @import("std_time.zig");
const parse = @import("std_parse.zig");
const shell_mod = @import("std_shell.zig");
const win32_shell = @import("std_win32_shell.zig");
const qr_mod = @import("std_qr.zig");

pub const MAX_CONN: usize = 4;
pub const HARD_MAX_CONN: u32 = 4;
pub const HEADER_CAP: usize = 8192;
pub const BODY_CAP: usize = 16384;
pub const MP_CAP: usize = 8192;
pub const DEFAULT_PORT: u16 = 8080;
pub const DEFAULT_MAX_FILE_MB: u32 = 32;
pub const HARD_MAX_FILE_MB: u32 = 64;
pub const MAX_FILE_BYTES: u64 = 64 * 1024 * 1024;
pub const HEADER_TIMEOUT_MS: u32 = 10000;
pub const BODY_TIMEOUT_MS: u32 = 30000;
pub const TOTAL_TIMEOUT_MS: u32 = 600000;
pub const QR_MAX_URL: usize = qr_mod.MAX_URL;

pub const DEFAULT_INBOX: []const u8 = "C:\\INBOX";
pub const DEFAULT_OUTBOX: []const u8 = "C:\\OUTBOX";
pub const TOKEN_LEN: usize = 22;
pub const INTROOT_BASE: []const u8 = "resident.ini";
pub const STATE_NAME: []const u8 = "drop.state";
pub const LOG_NAME: []const u8 = "drop.log";

const PATH_CAP: usize = 300;
const NAME_CAP: usize = 16;
const ARENA_CAP: usize = 65536;
const LAN_IP_CAP: usize = 16;

const B64: []const u8 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";

const PROV_RSA_FULL: u32 = 1;
const CRYPT_VERIFYCONTEXT: u32 = @intCast(u32, 0xF0000000);

pub const DropError = error{
    PathFailed,
    BindFailed,
    StateFailed,
    WsaFailed,
    Io,
};

pub const DropConfig = struct {
    host: []const u8,
    port: u16,
    inbox: []const u8,
    outbox: []const u8,
    max_file_mb: u32,
    max_conn: u32,
};

// win32 structures used only for entropy seeding. MEMORYSTATUS is eight DWORD
// values on 32-bit Windows; Point is the two-LONG POINT layout.
const Point = struct { x: i32, y: i32 };
const MemoryStatus = struct {
    dwLength: u32,
    dwMemoryLoad: u32,
    dwTotalPhys: u32,
    dwAvailPhys: u32,
    dwTotalPageFile: u32,
    dwAvailPageFile: u32,
    dwTotalVirtual: u32,
    dwAvailVirtual: u32,
};

pub extern "stdcall" fn CryptAcquireContextA(phProv: *void, szContainer: [*]const u8, szProvider: [*]const u8, dwProvType: u32, dwFlags: u32) i32;
pub extern "stdcall" fn CryptGenRandom(hProv: u32, dwLen: u32, pbBuffer: [*]u8) i32;
pub extern "stdcall" fn CryptReleaseContext(hProv: u32, dwFlags: u32) i32;
pub extern "stdcall" fn GetCurrentProcessId() u32;

pub extern "stdcall" fn GlobalMemoryStatus(lpBuffer: *void) void;

const Phase = enum(u8) {
    idle = 0,
    read_headers = 1,
    send_continue = 2,
    read_body = 3,
    write_response = 4,
};

const RespKind = enum(u8) {
    none = 0,
    buffered = 1,
    file = 2,
};

const Conn = struct {
    active: bool,
    fd: net.Socket,
    phase: Phase,
    header_buf: [HEADER_CAP]u8,
    header_len: usize,
    body_buf: [BODY_CAP]u8,
    mp_buf: [MP_CAP]u8,
    resp_buf: [BODY_CAP]u8,
    w: http1.Conn,
    req: http1.Request,
    mp_state: mp.MpState,
    body_remaining: i64,
    body_off: usize,
    body_left_len: usize,
    accepted_ms: u32,
    last_ms: u32,
    temp_open: bool,
    temp_exists: bool,
    temp_file: file_mod.File,
    temp_path: [PATH_CAP]u8,
    temp_len: usize,
    final_base: [NAME_CAP]u8,
    final_len: usize,
    file_bytes: u64,
    transfer_start_ms: u32,
    transfer_total_bytes: u64,
    uploaded_any: bool,
    fail_code: u16,
    resp_kind: RespKind,
    resp_body_len: usize,
    resp_body_sent: usize,
    resp_headers_done: bool,
    resp_file_active: bool,
    resp_file: file_mod.File,
    resp_remaining: u64,
};

pub const Drop = struct {
    arena_buf: [ARENA_CAP]u8,
    arena: arena_mod.Arena,
    host_buf: [64]u8,
    host_len: usize,
    lan_ip_buf: [LAN_IP_CAP]u8,
    lan_ip_len: usize,
    inbox_buf: [PATH_CAP]u8,
    inbox_len: usize,
    outbox_buf: [PATH_CAP]u8,
    outbox_len: usize,
    state_path: [PATH_CAP]u8,
    state_len: usize,
    log_path: [PATH_CAP]u8,
    log_len: usize,
    port: u16,
    max_file_mb: u32,
    max_conn: u32,
    max_file_bytes: u64,
    token: [TOKEN_LEN]u8,
    token_len: usize,
    up: u32,
    down: u32,
    listener: net.Socket,
    has_listener: bool,
    hwnd: *void,
    console: bool,
    conns: [MAX_CONN]Conn,
};

// --- bytes/paths ------------------------------------------------------------

fn nullCstr() [*]const u8 {
    return @intToPtr([*]const u8, @intCast(usize, 0));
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

fn lowerByte(c: u8) u8 {
    if (c >= 'A' and c <= 'Z') return c + @intCast(u8, 32);
    return c;
}

fn endsWithIgnoreCase(s: []const u8, suffix: []const u8) bool {
    if (suffix.len > s.len) return false;
    const off = s.len - suffix.len;
    var i: usize = 0;
    while (i < suffix.len) : (i += 1) {
        if (lowerByte(s[off + i]) != lowerByte(suffix[i])) return false;
    }
    return true;
}

// Replace the final extension with `.bk` (8.3-safe) for the upload rollback
// backup. A name with no extension gets `.bk` appended.
fn backupPath(final: []const u8, out: []u8) ?[]const u8 {
    var dot = final.len;
    var i = final.len;
    while (i > 0) {
        i -= 1;
        const c = final[i];
        if (c == '/' or c == '\\') break;
        if (c == '.') dot = i;
    }
    if (dot + 3 > out.len) return null;
    var j: usize = 0;
    while (j < dot) : (j += 1) out[j] = final[j];
    out[dot] = '.';
    out[dot + 1] = 'b';
    out[dot + 2] = 'k';
    return out[0 .. dot + 3];
}

fn tempName(i: usize) []const u8 {
    if (i == 0) return "PART0.TMP";
    if (i == 1) return "PART1.TMP";
    if (i == 2) return "PART2.TMP";
    return "PART3.TMP";
}

// --- logging/state ----------------------------------------------------------

pub fn logLine(e: *Drop, msg: []const u8) void {
    if (e.log_len == 0) return;
    var f = file_mod.open(&e.arena, e.log_path[0..e.log_len], file_mod.Mode.Append) catch return;
    var n = file_mod.write(&f, msg) catch {
        file_mod.close(&f);
        return;
    };
    _ = n;
    n = file_mod.write(&f, "\n") catch {
        file_mod.close(&f);
        return;
    };
    _ = n;
    file_mod.flush(&f) catch {};
    file_mod.close(&f);
}

fn utoaStr(buf: []u8, v: u64) []const u8 {
    return parse.utoa64(buf, v);
}

fn statusLine(e: *Drop, msg: []const u8) void {
    if (e.console) {
        std.io.write(msg);
        std.io.write("\n");
    }
    logLine(e, msg);
}

fn statusListen(e: *Drop) void {
    var buf: [64]u8 = undefined;
    var p: usize = 0;
    _ = appendStr(buf[0..], &p, "z98drop: listening on port ");
    var nb: [24]u8 = undefined;
    _ = appendStr(buf[0..], &p, utoaStr(nb[0..], @intCast(u64, e.port)));
    statusLine(e, buf[0..p]);
}

fn statusAccept(e: *Drop) void {
    var buf: [80]u8 = undefined;
    var p: usize = 0;
    _ = appendStr(buf[0..], &p, "z98drop: connection accepted (");
    var nb: [24]u8 = undefined;
    _ = appendStr(buf[0..], &p, utoaStr(nb[0..], @intCast(u64, countActive(e))));
    _ = appendByte(buf[0..], &p, '/');
    _ = appendStr(buf[0..], &p, utoaStr(nb[0..], @intCast(u64, e.max_conn)));
    _ = appendByte(buf[0..], &p, ')');
    statusLine(e, buf[0..p]);
}

fn statusUploadRequest(e: *Drop, bytes: i64) void {
    var buf: [80]u8 = undefined;
    var p: usize = 0;
    _ = appendStr(buf[0..], &p, "z98drop: upload request (");
    var nb: [24]u8 = undefined;
    _ = appendStr(buf[0..], &p, utoaStr(nb[0..], @intCast(u64, bytes)));
    _ = appendStr(buf[0..], &p, " bytes)");
    statusLine(e, buf[0..p]);
}

fn statusReceiving(e: *Drop, name: []const u8) void {
    var buf: [96]u8 = undefined;
    var p: usize = 0;
    _ = appendStr(buf[0..], &p, "z98drop: receiving file \"");
    _ = appendStr(buf[0..], &p, name);
    _ = appendByte(buf[0..], &p, '"');
    statusLine(e, buf[0..p]);
}

fn statusSaved(e: *Drop, name: []const u8, bytes: u64, kbps: u64) void {
    var buf: [96]u8 = undefined;
    var p: usize = 0;
    _ = appendStr(buf[0..], &p, "z98drop: saved \"");
    _ = appendStr(buf[0..], &p, name);
    _ = appendStr(buf[0..], &p, "\" (");
    var nb: [24]u8 = undefined;
    _ = appendStr(buf[0..], &p, utoaStr(nb[0..], bytes));
    _ = appendStr(buf[0..], &p, " bytes), ");
    _ = appendStr(buf[0..], &p, utoaStr(nb[0..], kbps));
    _ = appendStr(buf[0..], &p, " KB/s");
    statusLine(e, buf[0..p]);
}


fn writeState(e: *Drop) bool {
    var body: [192]u8 = undefined;
    var p: usize = 0;
    if (!appendStr(body[0..], &p, "token=")) return false;
    if (!appendStr(body[0..], &p, e.token[0..e.token_len])) return false;
    if (!appendByte(body[0..], &p, '\n')) return false;
    if (!appendStr(body[0..], &p, "up=")) return false;
    var nb: [24]u8 = undefined;
    if (!appendStr(body[0..], &p, utoaStr(nb[0..], @intCast(u64, e.up)))) return false;
    if (!appendByte(body[0..], &p, '\n')) return false;
    if (!appendStr(body[0..], &p, "down=")) return false;
    if (!appendStr(body[0..], &p, utoaStr(nb[0..], @intCast(u64, e.down)))) return false;
    if (!appendByte(body[0..], &p, '\n')) return false;
    state_mod.writeTextState(e.state_path[0..e.state_len], body[0..p]) catch return false;
    return true;
}

fn validToken(s: []const u8) bool {
    if (s.len != TOKEN_LEN) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        var ok = false;
        if (c >= 'A' and c <= 'Z') ok = true;
        if (c >= 'a' and c <= 'z') ok = true;
        if (c >= '0' and c <= '9') ok = true;
        if (c == '-' or c == '_') ok = true;
        if (!ok) return false;
    }
    return true;
}

fn b64url16(in: []const u8, out: []u8) usize {
    var i: usize = 0;
    var o: usize = 0;
    while (i + 3 <= in.len) : (i += 3) {
        const b0 = in[i];
        const b1 = in[i + 1];
        const b2 = in[i + 2];
        out[o] = B64[b0 >> 2];
        out[o + 1] = B64[((b0 & 3) << 4) | (b1 >> 4)];
        out[o + 2] = B64[((b1 & 15) << 2) | (b2 >> 6)];
        out[o + 3] = B64[b2 & 63];
        o += 4;
    }
    if (i < in.len) {
        const b0 = in[i];
        var b1: u8 = 0;
        if (i + 1 < in.len) b1 = in[i + 1];
        out[o] = B64[b0 >> 2];
        out[o + 1] = B64[((b0 & 3) << 4) | (b1 >> 4)];
        o += 2;
    }
    return o;
}

fn xsNext(x: *u64) u64 {
    var v = x.*;
    v ^= v >> 12;
    v ^= v << 25;
    v ^= v >> 27;
    x.* = v;
    return v *% @intCast(u64, 2685821657736338717);
}

fn fallbackSeed() u64 {
    var s: u64 = time.highRes();
    s ^= @intCast(u64, time.ticksMs()) << 32;
    if (@isWindows()) {
        s ^= @intCast(u64, GetCurrentProcessId()) *% @intCast(u64, 0x9E3779B97F4A7C15);
        var pt = Point{ .x = 0, .y = 0 };
        if (win32_shell.GetCursorPos(@ptrCast(*void, &pt)) != 0) {
            s ^= @intCast(u64, @bitCast(u32, pt.x)) << 17;
            s ^= @intCast(u64, @bitCast(u32, pt.y)) << 41;
        }
        var ms: MemoryStatus = undefined;
        GlobalMemoryStatus(@ptrCast(*void, &ms));
        s ^= @intCast(u64, ms.dwTotalPhys) << 7;
        s ^= @intCast(u64, ms.dwAvailPhys) << 31;
    }
    if (s == 0) s = @intCast(u64, 0x9E3779B97F4A7C15);
    return s;
}

fn xorshiftFill(buf: []u8) void {
    var x = fallbackSeed();
    var i: usize = 0;
    while (i < buf.len) : (i += 1) {
        const v = xsNext(&x);
        buf[i] = @intCast(u8, v & @intCast(u64, 0xFF));
    }
}

fn fillRandom(buf: []u8) void {
    if (@isWindows()) {
        var prov: u32 = 0;
        if (CryptAcquireContextA(@ptrCast(*void, &prov), nullCstr(), nullCstr(), PROV_RSA_FULL, CRYPT_VERIFYCONTEXT) != 0) {
            const ok = CryptGenRandom(prov, @intCast(u32, buf.len), buf.ptr) != 0;
            _ = CryptReleaseContext(prov, 0);
            if (ok) return;
        }
    }
    xorshiftFill(buf);
}

fn makeToken(e: *Drop) void {
    var raw: [16]u8 = undefined;
    fillRandom(raw[0..]);
    e.token_len = b64url16(raw[0..], e.token[0..]);
    if (e.token_len != TOKEN_LEN) e.token_len = TOKEN_LEN;
}

fn loadState(e: *Drop) void {
    arena_mod.reset(&e.arena);
    const body = state_mod.readTextState(&e.arena, e.state_path[0..e.state_len]) catch {
        arena_mod.reset(&e.arena);
        makeToken(e);
        return;
    };
    var have = false;
    var start: usize = 0;
    while (start <= body.len) {
        var end = start;
        while (end < body.len and body[end] != '\n') : (end += 1) {}
        var line = std.str.trim(body[start..end]);
        if (line.len > 0) {
            const eq_at = std.str.findChar(line, '=');
            if (eq_at) |at| {
                const key = std.str.trim(line[0..at]);
                const val = std.str.trim(line[at + 1 ..]);
                if (eq(key, "token") and validToken(val)) {
                    _ = copyTo(e.token[0..], val);
                    e.token_len = TOKEN_LEN;
                    have = true;
                } else if (eq(key, "up")) {
                    if (parse.parseUint(val)) |v| e.up = v;
                } else if (eq(key, "down")) {
                    if (parse.parseUint(val)) |v| e.down = v;
                }
            }
        }
        if (end == body.len) break;
        start = end + 1;
    }
    arena_mod.reset(&e.arena);
    if (!have) makeToken(e);
}

fn parseDropKey(e: *Drop, line: []const u8) void {
    const eq_at = std.str.findChar(line, '=') orelse return;
    const key = std.str.trim(line[0..eq_at]);
    const value = std.str.trim(line[eq_at + 1 ..]);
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
    if (eq(key, "inbox")) {
        if (value.len > 0) e.inbox_len = copyTo(e.inbox_buf[0..], value);
        return;
    }
    if (eq(key, "outbox")) {
        if (value.len > 0) e.outbox_len = copyTo(e.outbox_buf[0..], value);
        return;
    }
    if (eq(key, "max_file_mb")) {
        if (parse.parseUint(value)) |v| {
            var m = v;
            if (m == 0) m = DEFAULT_MAX_FILE_MB;
            if (m > HARD_MAX_FILE_MB) m = HARD_MAX_FILE_MB;
            e.max_file_mb = m;
        }
        return;
    }
    if (eq(key, "max_conn")) {
        if (parse.parseUint(value)) |v| {
            var n = v;
            if (n == 0) n = HARD_MAX_CONN;
            if (n > HARD_MAX_CONN) n = HARD_MAX_CONN;
            e.max_conn = n;
        }
        return;
    }
}

fn parseResidentKey(e: *Drop, line: []const u8) void {
    const eq_at = std.str.findChar(line, '=') orelse return;
    const key = std.str.trim(line[0..eq_at]);
    const value = std.str.trim(line[eq_at + 1 ..]);
    if (eq(key, "lan_ip")) {
        e.lan_ip_len = copyTo(e.lan_ip_buf[0..], value);
        return;
    }
}

fn loadConfig(e: *Drop, ini_path: []const u8) void {
    arena_mod.reset(&e.arena);
    const body = file_mod.readAll(&e.arena, ini_path) catch {
        arena_mod.reset(&e.arena);
        return;
    };
    var in_drop = false;
    var in_resident = false;
    var start: usize = 0;
    while (start <= body.len) {
        var end = start;
        while (end < body.len and body[end] != '\n') : (end += 1) {}
        const line = std.str.trim(body[start..end]);
        if (line.len > 0 and line[0] != '#' and line[0] != ';') {
            if (line[0] == '[') {
                const close = std.str.findChar(line, ']');
                if (close) |at| {
                    const name = std.str.trim(line[1..at]);
                    in_drop = eq(name, "drop");
                    in_resident = eq(name, "resident");
                } else {
                    in_drop = false;
                    in_resident = false;
                }
            } else if (in_drop) {
                parseDropKey(e, line);
            } else if (in_resident) {
                parseResidentKey(e, line);
            }
        }
        if (end == body.len) break;
        start = end + 1;
    }
    arena_mod.reset(&e.arena);
}

// --- query/token helpers ----------------------------------------------------

fn queryToken(query: []const u8) []const u8 {
    var start: usize = 0;
    while (start <= query.len) {
        var end = start;
        while (end < query.len and query[end] != '&') : (end += 1) {}
        const pair = query[start..end];
        if (pair.len >= 2 and pair[0] == 't' and pair[1] == '=') {
            return pair[2..];
        }
        if (end == query.len) break;
        start = end + 1;
    }
    return query[0..0];
}

pub fn tokenEqual(expected: []const u8, got: []const u8) bool {
    var diff: u32 = 0;
    if (expected.len != got.len) diff = 1;
    var i: usize = 0;
    while (i < expected.len) : (i += 1) {
        var g: u8 = 0;
        if (i < got.len) g = got[i];
        diff |= @intCast(u32, expected[i] ^ g);
    }
    return diff == 0;
}

pub fn qrUrlFits(url: []const u8) bool {
    return url.len <= QR_MAX_URL;
}

pub fn tokenSlice(e: *const Drop) []const u8 {
    return e.token[0..e.token_len];
}

pub fn hostSlice(e: *const Drop) []const u8 {
    return e.host_buf[0..e.host_len];
}

pub fn lanIpSlice(e: *const Drop) []const u8 {
    return e.lan_ip_buf[0..e.lan_ip_len];
}

pub fn inboxSlice(e: *const Drop) []const u8 {
    return e.inbox_buf[0..e.inbox_len];
}

pub fn outboxSlice(e: *const Drop) []const u8 {
    return e.outbox_buf[0..e.outbox_len];
}

pub fn portOf(e: *const Drop) u16 {
    return e.port;
}

pub fn setConsole(e: *Drop, on: bool) void {
    e.console = on;
}

pub fn announceListen(e: *Drop) void {
    statusListen(e);
}


// --- connection lifecycle ---------------------------------------------------

fn resetW(c: *Conn) void {
    c.w = http1.connSocket(c.fd, c.resp_buf[0..]);
}

fn resetResponse(c: *Conn) void {
    c.resp_kind = RespKind.none;
    c.resp_body_len = 0;
    c.resp_body_sent = 0;
    c.resp_headers_done = false;
    c.resp_file_active = false;
    c.resp_remaining = 0;
}

fn closeConn(c: *Conn) void {
    if (c.temp_open) {
        file_mod.close(&c.temp_file);
        c.temp_open = false;
    }
    if (c.temp_exists) {
        file_mod.remove(c.temp_path[0..c.temp_len]) catch {};
        c.temp_exists = false;
    }
    if (c.resp_file_active) {
        file_mod.close(&c.resp_file);
        c.resp_file_active = false;
    }
    if (c.active) net.close(c.fd);
    c.active = false;
    c.phase = Phase.idle;
    c.header_len = 0;
    c.body_remaining = 0;
    c.body_left_len = 0;
    c.resp_remaining = 0;
    resetResponse(c);
}

fn initConn(e: *Drop, c: *Conn, i: usize, fd: net.Socket) void {
    c.active = false;
    c.fd = fd;
    c.phase = Phase.read_headers;
    c.header_len = 0;
    c.body_remaining = 0;
    c.body_off = 0;
    c.body_left_len = 0;
    c.temp_open = false;
    c.temp_exists = false;
    c.final_len = 0;
    c.file_bytes = 0;
    c.transfer_start_ms = 0;
    c.transfer_total_bytes = 0;
    c.uploaded_any = false;
    c.fail_code = 0;
    c.temp_len = 0;
    if (joinPath(e.inbox_buf[0..e.inbox_len], tempName(i), c.temp_path[0..])) |p| {
        c.temp_len = p.len;
    }
    resetW(c);
    resetResponse(c);
    c.accepted_ms = time.ticksMs();
    c.last_ms = c.accepted_ms;
}

fn countActive(e: *const Drop) u32 {
    var n: u32 = 0;
    var i: usize = 0;
    while (i < MAX_CONN) : (i += 1) {
        if (e.conns[i].active) n += 1;
    }
    return n;
}

fn findFreeIndex(e: *Drop) ?usize {
    var i: usize = 0;
    while (i < MAX_CONN) : (i += 1) {
        if (!e.conns[i].active) return i;
    }
    return null;
}

fn findConn(e: *Drop, fd: net.Socket) ?*Conn {
    var i: usize = 0;
    while (i < MAX_CONN) : (i += 1) {
        if (e.conns[i].active and e.conns[i].fd == fd) return &e.conns[i];
    }
    return null;
}

fn acceptLoop(e: *Drop) void {
    if (!e.has_listener) return;
    while (countActive(e) < e.max_conn) {
        const opt = net.tcpAccept(&e.listener) catch return;
        if (opt) |fd| {
            const idx = findFreeIndex(e) orelse {
                net.close(fd);
                return;
            };
            const slot = &e.conns[idx];
            initConn(e, slot, idx, fd);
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
            statusAccept(e);
        } else {
            return;
        }
    }
}

fn nullVoidPtr() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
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
    if (c.resp_kind == RespKind.buffered) {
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
        return;
    }
    if (c.resp_kind == RespKind.file) {
        while (c.resp_remaining > 0) {
            if (!drain(c)) return;
            var n: usize = c.w.out.len;
            if (c.resp_remaining < @intCast(u64, n)) n = @intCast(usize, c.resp_remaining);
            const r = file_mod.read(&c.resp_file, c.w.out[0..n]) catch {
                closeConn(c);
                return;
            };
            if (r == 0) {
                closeConn(c);
                return;
            }
            c.w.used = r;
            c.w.sent = 0;
            c.resp_remaining -= @intCast(u64, r);
        }
        if (!drain(c)) return;
        closeConn(c);
        return;
    }
    if (!drain(c)) return;
    closeConn(c);
}

fn beginResponse(c: *Conn, code: u16, reason: []const u8, ctype: []const u8, length: u64, kind: RespKind) void {
    const saved_file = c.resp_file;
    const saved_active = c.resp_file_active;
    const saved_remaining = c.resp_remaining;
    resetW(c);
    resetResponse(c);
    c.resp_kind = kind;
    if (kind == RespKind.buffered) {
        c.resp_body_len = @intCast(usize, length);
        c.resp_body_sent = 0;
    } else if (kind == RespKind.file) {
        c.resp_file = saved_file;
        c.resp_file_active = saved_active;
        c.resp_remaining = saved_remaining;
    }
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
    var kind = RespKind.buffered;
    if (head or body.len == 0) kind = RespKind.none;
    beginResponse(c, code, reason, ctype, @intCast(u64, body.len), kind);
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

// --- multipart/upload -------------------------------------------------------

pub fn maxFileBytes(e: *const Drop) u64 {
    return e.max_file_bytes;
}

fn onPartBegin(e: *Drop, c: *Conn) bool {
    const part = c.mp_state.part;
    if (part.filename_len == 0) return true;
    var nb: [NAME_CAP]u8 = undefined;
    const n = path83.sanitizeFilename(part.filename[0..part.filename_len], nb[0..]) catch return false;
    c.final_len = copyTo(c.final_base[0..], nb[0..n]);
    if (c.temp_open) {
        file_mod.close(&c.temp_file);
        c.temp_open = false;
    }
    if (c.temp_len == 0) return false;
    c.temp_file = file_mod.open(&e.arena, c.temp_path[0..c.temp_len], file_mod.Mode.Write) catch return false;
    c.temp_open = true;
    c.temp_exists = true;
    c.file_bytes = 0;
    statusReceiving(e, c.final_base[0..c.final_len]);
    return true;
}

fn writeAllFile(f: *file_mod.File, data: []const u8) bool {
    var off: usize = 0;
    while (off < data.len) {
        const w = file_mod.write(f, data[off..]) catch return false;
        if (w == 0) return false;
        off += w;
    }
    return true;
}

fn onPartData(e: *Drop, c: *Conn, data: []const u8) bool {
    if (!c.temp_open) return true;
    if (c.transfer_start_ms == 0 and data.len > 0) {
        c.transfer_start_ms = time.ticksMs();
    }
    const next = c.file_bytes + @intCast(u64, data.len);
    if (next > e.max_file_bytes) {
        c.fail_code = 413;
        return false;
    }
    if (!writeAllFile(&c.temp_file, data)) return false;
    c.file_bytes = next;
    return true;
}

fn finalizeUpload(e: *Drop, c: *Conn) bool {
    if (c.temp_len == 0 or c.final_len == 0) return false;
    if (c.temp_open) {
        file_mod.close(&c.temp_file);
        c.temp_open = false;
    }

    var final_buf: [PATH_CAP]u8 = undefined;
    const final = joinPath(e.inbox_buf[0..e.inbox_len], c.final_base[0..c.final_len], final_buf[0..]) orelse return false;

    var bk_buf: [PATH_CAP]u8 = undefined;
    const bk_opt = backupPath(final, bk_buf[0..]);

    var had_backup = false;
    if (file_mod.exists(final)) {
        if (bk_opt) |bk| {
            if (file_mod.exists(bk)) file_mod.remove(bk) catch {};
            file_mod.rename(final, bk) catch return false;
            had_backup = true;
        }
    }

    file_mod.rename(c.temp_path[0..c.temp_len], final) catch {
        if (had_backup) {
            if (bk_opt) |bk| {
                file_mod.rename(bk, final) catch {};
            }
        }
        return false;
    };
    c.temp_exists = false;
    c.uploaded_any = true;
    c.transfer_total_bytes = c.file_bytes;
    const now = time.ticksMs();
    var elapsed: u64 = 1;
    if (now > c.transfer_start_ms) elapsed = @intCast(u64, now - c.transfer_start_ms);
    const bps = (c.transfer_total_bytes * @intCast(u64, 1000)) / elapsed;
    const kbps = (bps + @intCast(u64, 512)) / @intCast(u64, 1024);
    statusSaved(e, c.final_base[0..c.final_len], c.file_bytes, kbps);
    return true;
}

fn abortUpload(e: *Drop, c: *Conn, code: u16) void {
    _ = e;
    if (c.temp_open) {
        file_mod.close(&c.temp_file);
        c.temp_open = false;
    }
    if (c.temp_exists) {
        file_mod.remove(c.temp_path[0..c.temp_len]) catch {};
        c.temp_exists = false;
    }
    if (code == 0) {
        closeConn(c);
        return;
    }
    if (code == 413) {
        sendError(c, 413, "Payload Too Large", false);
    } else if (code == 500) {
        sendError(c, 500, "Internal Server Error", false);
    } else {
        sendError(c, 400, "Bad Request", false);
    }
}

fn processMultipart(e: *Drop, c: *Conn, chunk: []const u8) u8 {
    var ev = mp.feed(&c.mp_state, chunk);
    while (true) {
        if (ev == mp.MpEvent.part_begin) {
            if (!onPartBegin(e, c)) {
                c.fail_code = 400;
                return 2;
            }
        } else if (ev == mp.MpEvent.part_data) {
            const data = c.mp_state.data;
            if (!onPartData(e, c, data)) {
                if (c.fail_code == 0) c.fail_code = 400;
                return 2;
            }
        } else if (ev == mp.MpEvent.part_end) {
            if (c.temp_open) {
                file_mod.close(&c.temp_file);
                c.temp_open = false;
                if (!finalizeUpload(e, c)) {
                    if (c.temp_exists) {
                        file_mod.remove(c.temp_path[0..c.temp_len]) catch {};
                        c.temp_exists = false;
                    }
                    c.fail_code = 500;
                    return 2;
                }
            }
        } else if (ev == mp.MpEvent.done) {
            return 1;
        } else if (ev == mp.MpEvent.malformed) {
            c.fail_code = 400;
            return 2;
        } else {
            return 0;
        }
        ev = mp.next(&c.mp_state);
    }
    return 0;
}

fn finishUpload(e: *Drop, c: *Conn) void {
    c.body_remaining = 0;
    if (!c.uploaded_any) {
        abortUpload(e, c, 400);
        return;
    }
    e.up += 1;
    _ = writeState(e);
    sendText(c, 200, "OK", "OK\n", false);
}

fn driveBody(e: *Drop, c: *Conn) void {
    while (c.active and c.phase == Phase.read_body) {
        if (c.body_left_len > 0) {
            const off = c.body_off;
            const n = c.body_left_len;
            c.body_left_len = 0;
            if (c.body_remaining >= @intCast(i64, n)) {
                c.body_remaining -= @intCast(i64, n);
            } else {
                c.body_remaining = 0;
            }
            const st = processMultipart(e, c, c.header_buf[off .. off + n]);
            if (st == 1) {
                finishUpload(e, c);
                return;
            }
            if (st == 2) {
                abortUpload(e, c, c.fail_code);
                return;
            }
            if (c.phase != Phase.read_body) return;
        }
        if (c.body_remaining <= 0) {
            abortUpload(e, c, 400);
            return;
        }
        var want: usize = c.body_buf.len;
        if (c.body_remaining < @intCast(i64, want)) want = @intCast(usize, c.body_remaining);
        const r = net.recvNonBlocking(&c.fd, c.body_buf[0..want]) catch |err| {
            if (err == error.WouldBlock) return;
            abortUpload(e, c, 0);
            return;
        };
        if (r == 0) {
            abortUpload(e, c, 0);
            return;
        }
        c.last_ms = time.ticksMs();
        c.body_remaining -= @intCast(i64, r);
        const st = processMultipart(e, c, c.body_buf[0..r]);
        if (st == 1) {
            finishUpload(e, c);
            return;
        }
        if (st == 2) {
            abortUpload(e, c, c.fail_code);
            return;
        }
        if (c.phase != Phase.read_body) return;
    }
}

fn startBody(e: *Drop, c: *Conn) void {
    c.phase = Phase.read_body;
    driveBody(e, c);
}

// --- routes -----------------------------------------------------------------

fn contentTypeForFile(path: []const u8) []const u8 {
    if (endsWithIgnoreCase(path, ".bmp")) return "image/bmp";
    return "application/octet-stream";
}

fn outboxNameByte(c: u8) bool {
    if (c >= 'A' and c <= 'Z') return true;
    if (c >= 'a' and c <= 'z') return true;
    if (c >= '0' and c <= '9') return true;
    if (c == '.' or c == '_' or c == '-' or c == '~') return true;
    return false;
}

fn upperByte(c: u8) u8 {
    if (c >= 'a' and c <= 'z') return c - @intCast(u8, 32);
    return c;
}

fn outboxStemEq(s: []const u8, lit: []const u8) bool {
    if (s.len != lit.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (upperByte(s[i]) != lit[i]) return false;
    }
    return true;
}

fn outboxReservedStem(stem: []const u8) bool {
    if (outboxStemEq(stem, "CON")) return true;
    if (outboxStemEq(stem, "PRN")) return true;
    if (outboxStemEq(stem, "AUX")) return true;
    if (outboxStemEq(stem, "NUL")) return true;
    if (stem.len != 4) return false;
    const d = stem[3];
    if (d < '1' or d > '9') return false;
    if (upperByte(stem[0]) == 'C' and upperByte(stem[1]) == 'O' and upperByte(stem[2]) == 'M') return true;
    if (upperByte(stem[0]) == 'L' and upperByte(stem[1]) == 'P' and upperByte(stem[2]) == 'T') return true;
    return false;
}

// Validate an outbox BMP entry as a safe 8.3 name and copy it unchanged.
// Collision names from std_path83.reserveUnique contain `~`; sanitizeFilename
// would rewrite that byte to `_`, so this path validates and preserves the
// on-disk name instead. Traversal, reserved devices, and non-BMP/non-8.3
// names are still rejected.
fn outboxBmpName(raw: []const u8, out: []u8) ?usize {
    if (raw.len == 0 or raw.len > 12) return null;
    var dots: usize = 0;
    var dot: usize = raw.len;
    var i: usize = 0;
    while (i < raw.len) : (i += 1) {
        if (!outboxNameByte(raw[i])) return null;
        if (raw[i] == '.') {
            dots += 1;
            dot = i;
        }
    }
    if (dots != 1 or dot == 0 or dot + 1 >= raw.len) return null;
    const stem = raw[0..dot];
    const ext = raw[dot + 1 .. raw.len];
    if (stem.len > 8 or ext.len > 3) return null;
    if (!endsWithIgnoreCase(ext, "bmp")) return null;
    if (outboxReservedStem(stem)) return null;
    if (raw.len > out.len) return null;
    var o: usize = 0;
    i = 0;
    while (i < raw.len) : (i += 1) {
        out[o] = raw[i];
        o += 1;
    }
    return o;
}

fn buildForm(c: *Conn, e: *const Drop, out: []u8) ?usize {
    _ = c;
    var p: usize = 0;
    if (!appendStr(out, &p, "<!doctype html><title>z98drop</title><h1>z98drop</h1>\n<form method=\"post\" action=\"/upload?t=")) return null;
    if (!appendStr(out, &p, tokenSlice(e))) return null;
    if (!appendStr(out, &p, "\" enctype=\"multipart/form-data\">\n<input type=\"file\" name=\"file\"> <button>Upload</button></form>\n<p><a href=\"/shots?t=")) return null;
    if (!appendStr(out, &p, tokenSlice(e))) return null;
    if (!appendStr(out, &p, "\">Shots</a></p>\n")) return null;
    return p;
}

fn buildList(e: *Drop, c: *Conn, out: []u8) ?usize {
    _ = c;
    arena_mod.reset(&e.arena);
    var p: usize = 0;
    if (!appendStr(out, &p, "<!doctype html><title>z98drop shots</title><h1>Shots</h1><ul>\n")) {
        arena_mod.reset(&e.arena);
        return null;
    }
    var d = file_mod.openDir(&e.arena, e.outbox_buf[0..e.outbox_len]) catch {
        arena_mod.reset(&e.arena);
        return p;
    };
    while (true) {
        const ent_opt = file_mod.readDir(&e.arena, &d) catch break;
        if (ent_opt) |ent| {
            if (!ent.is_dir) {
                var nb: [NAME_CAP]u8 = undefined;
                if (outboxBmpName(ent.name, nb[0..])) |n| {
                    const safe = nb[0..n];
                    if (!appendStr(out, &p, "<li><a href=\"/shots/")) break;
                    if (!appendStr(out, &p, safe)) break;
                    if (!appendStr(out, &p, "?t=")) break;
                    if (!appendStr(out, &p, tokenSlice(e))) break;
                    if (!appendStr(out, &p, "\">")) break;
                    if (!appendStr(out, &p, safe)) break;
                    if (!appendStr(out, &p, "</a></li>\n")) break;
                }
            }
        } else {
            break;
        }
    }
    file_mod.closeDir(&d);
    arena_mod.reset(&e.arena);
    _ = appendStr(out, &p, "</ul>\n");
    return p;
}

fn serveFile(c: *Conn, e: *Drop, raw_name: []const u8, head: bool) void {
    var nb: [NAME_CAP]u8 = undefined;
    const n = outboxBmpName(raw_name, nb[0..]) orelse {
        sendError(c, 404, "Not Found", head);
        return;
    };
    var pb: [PATH_CAP]u8 = undefined;
    const path = joinPath(e.outbox_buf[0..e.outbox_len], nb[0..n], pb[0..]) orelse {
        sendError(c, 404, "Not Found", head);
        return;
    };
    var f = file_mod.open(&e.arena, path, file_mod.Mode.Read) catch {
        sendError(c, 404, "Not Found", head);
        return;
    };
    const sz = file_mod.size(&f) catch {
        file_mod.close(&f);
        sendError(c, 404, "Not Found", head);
        return;
    };
    if (sz < 0) {
        file_mod.close(&f);
        sendError(c, 404, "Not Found", head);
        return;
    }
    e.down += 1;
    _ = writeState(e);
    if (head) {
        file_mod.close(&f);
        beginResponse(c, 200, "OK", contentTypeForFile(nb[0..n]), @intCast(u64, sz), RespKind.none);
        return;
    }
    c.resp_file = f;
    c.resp_file_active = true;
    c.resp_remaining = @intCast(u64, sz);
    beginResponse(c, 200, "OK", contentTypeForFile(nb[0..n]), @intCast(u64, sz), RespKind.file);
}

// The upload form and shots listing can each fill a 16 KiB body. Build them
// from a short-lived GPA mapping instead of a stack local; sendBodyResponse
// copies the page into the connection's response buffer before the free.
fn sendBuiltPage(e: *Drop, c: *Conn, is_list: bool, head: bool) void {
    var cfg = std.gpa.gpaConfigTarget64();
    var g = std.gpa.gpaInit(cfg) catch {
        sendError(c, 500, "Internal Server Error", head);
        return;
    };
    const mem = std.gpa.gpaAlloc(&g, BODY_CAP, 8) orelse {
        std.gpa.gpaDeinit(&g);
        sendError(c, 500, "Internal Server Error", head);
        return;
    };
    var n: usize = 0;
    if (is_list) {
        n = buildList(e, c, mem[0..BODY_CAP]) orelse {
            std.gpa.gpaDeinit(&g);
            sendError(c, 500, "Internal Server Error", head);
            return;
        };
    } else {
        n = buildForm(c, e, mem[0..BODY_CAP]) orelse {
            std.gpa.gpaDeinit(&g);
            sendError(c, 500, "Internal Server Error", head);
            return;
        };
    }
    sendBodyResponse(c, 200, "OK", "text/html", mem[0..n], head);
    std.gpa.gpaDeinit(&g);
}

fn handleHeaders(e: *Drop, c: *Conn, used: usize) void {
    const head = eq(c.req.method, "HEAD");
    const got = queryToken(c.req.query);
    if (!tokenEqual(e.token[0..e.token_len], got)) {
        sendError(c, 403, "Forbidden", head);
        return;
    }

    if (eq(c.req.method, "POST")) {
        if (!eq(c.req.path, "/upload")) {
            sendError(c, 404, "Not Found", false);
            return;
        }
        if (c.req.boundary.len == 0) {
            sendError(c, 400, "Bad Request", false);
            return;
        }
        if (c.req.content_length <= 0) {
            sendError(c, 411, "Length Required", false);
            return;
        }
        if (c.req.content_length > @intCast(i64, MAX_FILE_BYTES + @intCast(u64, 65536))) {
            sendError(c, 413, "Payload Too Large", false);
            return;
        }
        statusUploadRequest(e, c.req.content_length);
        c.mp_state = mp.init(c.mp_buf[0..], c.req.boundary);
        c.body_remaining = c.req.content_length;
        c.body_off = used;
        c.body_left_len = c.header_len - used;
        c.uploaded_any = false;
        c.fail_code = 0;
        if (c.req.expect_continue) {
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
        if (eq(c.req.path, "/")) {
            sendBuiltPage(e, c, false, head);
            return;
        }
        if (eq(c.req.path, "/shots")) {
            sendBuiltPage(e, c, true, head);
            return;
        }
        const prefix = "/shots/";
        if (c.req.path.len > prefix.len and std.str.startsWith(c.req.path, prefix)) {
            serveFile(c, e, c.req.path[prefix.len..], head);
            return;
        }
        sendError(c, 404, "Not Found", head);
        return;
    }

    sendError(c, 405, "Method Not Allowed", false);
}

fn statusForHttpError(err: http1.HttpError) u16 {
    if (err == error.HeaderTooLarge) return 431;
    if (err == error.UnsupportedMethod) return 405;
    if (err == error.UnsupportedVersion) return 505;
    if (err == error.LengthRequired) return 411;
    if (err == error.UnsupportedTransferEncoding) return 501;
    if (err == error.ExpectationFailed) return 417;
    return 400;
}

fn reasonForStatus(code: u16) []const u8 {
    if (code == 431) return "Request Header Fields Too Large";
    if (code == 405) return "Method Not Allowed";
    if (code == 505) return "HTTP Version Not Supported";
    if (code == 411) return "Length Required";
    if (code == 501) return "Not Implemented";
    if (code == 417) return "Expectation Failed";
    return "Bad Request";
}

fn readAvailable(e: *Drop, c: *Conn) void {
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
                const code = statusForHttpError(err);
                sendError(c, code, reasonForStatus(code), false);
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

fn handleWritable(e: *Drop, c: *Conn) void {
    if (c.phase == Phase.send_continue) {
        if (!drain(c)) return;
        resetResponse(c);
        startBody(e, c);
        return;
    }
    if (c.phase == Phase.write_response) pumpResponse(c);
}

// --- public lifecycle -------------------------------------------------------

pub fn defaultConfig() DropConfig {
    return DropConfig{
        .host = "",
        .port = DEFAULT_PORT,
        .inbox = DEFAULT_INBOX,
        .outbox = DEFAULT_OUTBOX,
        .max_file_mb = DEFAULT_MAX_FILE_MB,
        .max_conn = HARD_MAX_CONN,
    };
}

pub fn init(e: *Drop, base: []const u8, hwnd: *void) DropError!void {
    e.arena = arena_mod.init(e.arena_buf[0..]);
    e.console = false;
    e.port = DEFAULT_PORT;
    e.max_file_mb = DEFAULT_MAX_FILE_MB;
    e.max_conn = HARD_MAX_CONN;
    e.host_len = 0;
    e.lan_ip_len = 0;
    e.inbox_len = copyTo(e.inbox_buf[0..], DEFAULT_INBOX);
    e.outbox_len = copyTo(e.outbox_buf[0..], DEFAULT_OUTBOX);
    e.token_len = 0;
    e.up = 0;
    e.down = 0;
    e.listener = -1;
    e.has_listener = false;
    e.hwnd = hwnd;

    var ini_buf: [PATH_CAP]u8 = undefined;
    if (joinPath(base, INTROOT_BASE, ini_buf[0..])) |ini| {
        loadConfig(e, ini);
    }
    e.max_file_bytes = @intCast(u64, e.max_file_mb) * @intCast(u64, 1024) * @intCast(u64, 1024);

    var sp: [PATH_CAP]u8 = undefined;
    const state_path = joinPath(base, STATE_NAME, sp[0..]) orelse return error.PathFailed;
    e.state_len = state_path.len;
    var i: usize = 0;
    while (i < state_path.len) : (i += 1) e.state_path[i] = state_path[i];
    var lp: [PATH_CAP]u8 = undefined;
    const log_path = joinPath(base, LOG_NAME, lp[0..]) orelse return error.PathFailed;
    e.log_len = log_path.len;
    i = 0;
    while (i < log_path.len) : (i += 1) e.log_path[i] = log_path[i];

    loadState(e);
    if (!writeState(e)) return error.StateFailed;


    shell_mod.ensureDir(e.inbox_buf[0..e.inbox_len]) catch return error.PathFailed;
    shell_mod.ensureDir(e.outbox_buf[0..e.outbox_len]) catch return error.PathFailed;

    i = 0;
    while (i < MAX_CONN) : (i += 1) initConn(e, &e.conns[i], i, -1);

    const wsa_rc = net.init();
    if (wsa_rc != 0) return error.WsaFailed;
    e.listener = net.tcpListen(e.port, @intCast(u32, e.max_conn)) catch {
        logLine(e, "bind failed");
        return error.BindFailed;
    };
    e.has_listener = true;
    if (hwnd != nullVoidPtr()) {
        wsa.bindToWindow(&e.listener, hwnd, 0x0401, wsa.FD_ACCEPT | wsa.FD_READ | wsa.FD_WRITE | wsa.FD_CLOSE) catch {
            logLine(e, "WSAAsyncSelect failed");
            return error.WsaFailed;
        };
    } else {
        net.setNonBlocking(&e.listener) catch {
            logLine(e, "setNonBlocking failed");
            return error.BindFailed;
        };
    }
    logLine(e, "listen");
}

pub fn shutdown(e: *Drop) void {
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

pub fn tick(e: *Drop) void {
    const now = time.ticksMs();
    var i: usize = 0;
    while (i < MAX_CONN) : (i += 1) {
        const c = &e.conns[i];
        if (!c.active) continue;
        const age = now -% c.accepted_ms;
        if (age > TOTAL_TIMEOUT_MS) {
            abortUpload(e, c, 0);
            continue;
        }
        if (c.phase == Phase.read_headers or c.phase == Phase.send_continue) {
            if (age > HEADER_TIMEOUT_MS) closeConn(c);
            continue;
        }
        if (c.phase == Phase.read_body) {
            if (now -% c.last_ms > BODY_TIMEOUT_MS) abortUpload(e, c, 0);
        }
    }
}

pub fn poll(e: *Drop, timeout_ms: i32) void {
    if (!e.has_listener) return;
    var rf: net.fd_set = undefined;
    var wf: net.fd_set = undefined;
    net.fdZero(@ptrCast(*u8, &rf));
    net.fdZero(@ptrCast(*u8, &wf));
    net.fdSet(e.listener, @ptrCast(*u8, &rf));
    var maxfd: i32 = e.listener;
    var i: usize = 0;
    while (i < MAX_CONN) : (i += 1) {
        const c = &e.conns[i];
        if (!c.active) continue;
        net.fdSet(c.fd, @ptrCast(*u8, &rf));
        if (c.phase == Phase.write_response or c.phase == Phase.send_continue) {
            net.fdSet(c.fd, @ptrCast(*u8, &wf));
        }
        if (c.fd > maxfd) maxfd = c.fd;
    }
    const rc = net.select(maxfd + 1, @ptrCast(*u8, &rf), @ptrCast(*u8, &wf), null, timeout_ms);
    if (rc <= 0) return;
    if (net.fdIsset(e.listener, @ptrCast(*u8, &rf))) acceptLoop(e);
    i = 0;
    while (i < MAX_CONN) : (i += 1) {
        const c = &e.conns[i];
        if (!c.active) continue;
        if (net.fdIsset(c.fd, @ptrCast(*u8, &rf))) readAvailable(e, c);
        if (c.active and net.fdIsset(c.fd, @ptrCast(*u8, &wf))) handleWritable(e, c);
    }
}

pub fn asyncEvent(e: *Drop, wparam: u32, lparam: i32) void {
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
