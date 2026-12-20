// state.zig — z98up resumable-session and credential state (P5-M4C Task 12).
//
// Two separate durable stores:
//   - z98up.state  (std_state CRC + .tp/.bk rollback) holds the resumable
//     session URI (2 KB), confirmed bytes lo/hi, and file identity (size +
//     CRC-32). It never contains an access token or refresh token.
//   - z98up.cred   (CredentialSlot) holds the refresh token.
//   - z98up.client (CredentialSlot) holds the BYO <id>:<secret> pair.
// The CredentialSlot files are CRC-guarded/rolled back by common/cred.zig and
// their bytes are registered for crash redaction; access tokens stay
// memory-only.
//
// 64-bit sizes/offsets are kept as lo/hi u32 pairs on disk and combined into
// i64 only in locals. `--forget` clears all three files.
//
// Z98 subset only; direct imports.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const parse_mod = @import("std_parse.zig");
const state_mod = @import("std_state.zig");
const cred = @import("../common/cred.zig");

pub const CRED_FILE: []const u8 = "z98up.cred";
pub const CLIENT_FILE: []const u8 = "z98up.client";
pub const STATE_FILE: []const u8 = "z98up.state";

pub const SESSION_CAP: usize = 2048;
pub const STATE_CAP: usize = 4096;
const PATH_BUF: usize = 512;

pub const Identity = struct {
    size_lo: u32,
    size_hi: u32,
    crc: u32,
};

pub const Persisted = struct {
    session: [SESSION_CAP]u8,
    session_len: usize,
    confirmed_lo: u32,
    confirmed_hi: u32,
    size_lo: u32,
    size_hi: u32,
    crc: u32,
};

pub const StateError = error{
    BadState,
    ReadFailed,
    WriteFailed,
    CrcMismatch,
    RenameFailed,
    OutOfMemory,
};

fn mapState(e: state_mod.StateError) StateError {
    if (e == error.ReadFailed) return error.ReadFailed;
    if (e == error.WriteFailed) return error.WriteFailed;
    if (e == error.CrcMismatch) return error.CrcMismatch;
    if (e == error.RenameFailed) return error.RenameFailed;
    return error.OutOfMemory;
}

fn startsWith(s: []const u8, prefix: []const u8) bool {
    if (s.len < prefix.len) return false;
    var i: usize = 0;
    while (i < prefix.len) : (i += 1) {
        if (s[i] != prefix[i]) return false;
    }
    return true;
}

fn copyTo(dst: []u8, src: []const u8) usize {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

fn appendStr(dst: []u8, at: *usize, s: []const u8) bool {
    if (at.* + s.len > dst.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) dst[at.* + i] = s[i];
    at.* += s.len;
    return true;
}

fn appendU32(dst: []u8, at: *usize, value: u32) bool {
    var tmp: [10]u8 = undefined;
    var n: usize = 0;
    var v: u32 = value;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    }
    while (v > 0) : (v = v / 10) {
        if (n >= tmp.len) return false;
        tmp[n] = @intCast(u8, v % 10 + 48);
        n += 1;
    }
    if (at.* + n > dst.len) return false;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[at.* + i] = tmp[n - 1 - i];
    at.* += n;
    return true;
}

fn appendLineU32(dst: []u8, at: *usize, key: []const u8, value: u32) bool {
    if (!appendStr(dst, at, key)) return false;
    if (!appendU32(dst, at, value)) return false;
    return appendStr(dst, at, "\n");
}

pub fn empty() Persisted {
    return Persisted{
        .session = undefined,
        .session_len = 0,
        .confirmed_lo = 0,
        .confirmed_hi = 0,
        .size_lo = 0,
        .size_hi = 0,
        .crc = 0,
    };
}

pub fn setSession(p: *Persisted, s: []const u8) void {
    p.session_len = copyTo(p.session[0..], s);
}

pub fn clearSession(p: *Persisted) void {
    p.session_len = 0;
    p.confirmed_lo = 0;
    p.confirmed_hi = 0;
}

pub fn identitySize(id: *const Identity) i64 {
    return (@intCast(i64, id.size_hi) << 32) | @intCast(i64, id.size_lo);
}

pub fn confirmedSize(p: *const Persisted) i64 {
    return (@intCast(i64, p.confirmed_hi) << 32) | @intCast(i64, p.confirmed_lo);
}

pub fn setConfirmed(p: *Persisted, value: i64) void {
    p.confirmed_lo = @intCast(u32, value & 4294967295);
    p.confirmed_hi = @intCast(u32, (value >> 32) & 4294967295);
}

pub fn setIdentity(p: *Persisted, id: *const Identity) void {
    p.size_lo = id.size_lo;
    p.size_hi = id.size_hi;
    p.crc = id.crc;
}

pub fn matches(p: *const Persisted, id: *const Identity) bool {
    return p.size_lo == id.size_lo and p.size_hi == id.size_hi and p.crc == id.crc;
}

pub fn encode(p: *const Persisted, out: []u8) ?usize {
    var at: usize = 0;
    if (!appendStr(out, &at, "version=1\n")) return null;
    if (!appendStr(out, &at, "session=")) return null;
    if (!appendStr(out, &at, p.session[0..p.session_len])) return null;
    if (!appendStr(out, &at, "\n")) return null;
    if (!appendLineU32(out, &at, "confirmed_lo=", p.confirmed_lo)) return null;
    if (!appendLineU32(out, &at, "confirmed_hi=", p.confirmed_hi)) return null;
    if (!appendLineU32(out, &at, "size_lo=", p.size_lo)) return null;
    if (!appendLineU32(out, &at, "size_hi=", p.size_hi)) return null;
    if (!appendLineU32(out, &at, "crc=", p.crc)) return null;
    return at;
}

pub fn decode(body: []const u8, out: *Persisted) StateError!void {
    var tmp = empty();
    var saw_version = false;
    var i: usize = 0;
    while (i < body.len) {
        var e = i;
        while (e < body.len and body[e] != '\n') : (e += 1) {}
        const line = body[i..e];
        if (startsWith(line, "version=")) {
            const v = parse_mod.parseUint(line[8..]) orelse return error.BadState;
            if (v != 1) return error.BadState;
            saw_version = true;
        } else if (startsWith(line, "session=")) {
            const s = line[8..];
            if (s.len > SESSION_CAP) return error.BadState;
            tmp.session_len = copyTo(tmp.session[0..], s);
        } else if (startsWith(line, "confirmed_lo=")) {
            tmp.confirmed_lo = parse_mod.parseUint(line[13..]) orelse return error.BadState;
        } else if (startsWith(line, "confirmed_hi=")) {
            tmp.confirmed_hi = parse_mod.parseUint(line[13..]) orelse return error.BadState;
        } else if (startsWith(line, "size_lo=")) {
            tmp.size_lo = parse_mod.parseUint(line[8..]) orelse return error.BadState;
        } else if (startsWith(line, "size_hi=")) {
            tmp.size_hi = parse_mod.parseUint(line[8..]) orelse return error.BadState;
        } else if (startsWith(line, "crc=")) {
            tmp.crc = parse_mod.parseUint(line[4..]) orelse return error.BadState;
        }
        if (e < body.len) i = e + 1 else i = e;
    }
    if (!saw_version) return error.BadState;
    out.* = tmp;
}

pub fn save(p: *const Persisted, path: []const u8) StateError!void {
    var body: [STATE_CAP]u8 = undefined;
    const n = encode(p, body[0..]) orelse return error.BadState;
    state_mod.writeTextState(path, body[0..n]) catch |e| return mapState(e);
}

pub fn load(arena: *arena_mod.Arena, path: []const u8, out: *Persisted) StateError!void {
    const body = state_mod.readTextState(arena, path) catch |e| return mapState(e);
    try decode(body, out);
}

fn siblingPath(path: []const u8, ext: []const u8, out: []u8) ?[]const u8 {
    var dot: usize = path.len;
    var i: usize = path.len;
    while (i > 0) {
        i -= 1;
        const c = path[i];
        if (c == '/' or c == '\\') break;
        if (c == '.') dot = i;
    }
    if (dot + ext.len > out.len) return null;
    var j: usize = 0;
    while (j < dot) : (j += 1) out[j] = path[j];
    j = 0;
    while (j < ext.len) : (j += 1) out[dot + j] = ext[j];
    return out[0 .. dot + ext.len];
}

pub fn clear(path: []const u8) void {
    file_mod.remove(path) catch {};
    var buf: [PATH_BUF]u8 = undefined;
    if (siblingPath(path, ".bk", buf[0..])) |p| file_mod.remove(p) catch {};
    if (siblingPath(path, ".tp", buf[0..])) |p| file_mod.remove(p) catch {};
}

pub fn saveRefreshToken(slot: *cred.CredentialSlot, path: []const u8, token: []const u8) cred.CredError!void {
    if (token.len > cred.SLOT_BYTES) return error.TooLarge;
    slot.len = copyTo(slot.bytes[0..], token);
    return cred.save(slot, path);
}

pub fn loadRefreshToken(slot: *cred.CredentialSlot, path: []const u8) cred.CredError!void {
    return cred.load(slot, path);
}

pub fn saveClient(slot: *cred.CredentialSlot, path: []const u8, value: []const u8) cred.CredError!void {
    if (value.len > cred.SLOT_BYTES) return error.TooLarge;
    slot.len = copyTo(slot.bytes[0..], value);
    return cred.save(slot, path);
}

pub fn loadClient(slot: *cred.CredentialSlot, path: []const u8) cred.CredError!void {
    return cred.load(slot, path);
}
