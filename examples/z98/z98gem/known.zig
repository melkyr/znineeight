// known.zig — z98gem local Gemini TOFU pin store (design §7.2 / Task 16).
//
// KnownHost is exactly the design shape: host[256] NUL-terminated, port u16,
// SHA-256 fingerprint [32], first_seen i64, not_after i64. The on-disk form is
// plaintext text (one line per pin), matching the design's plaintext-at-rest
// statement for local Gemini pins. No allocation and no hidden heap.

const std = @import("std");
const parse = @import("std_parse.zig");

pub const HOST_MAX: usize = 256;
pub const MAX_HOSTS: usize = 64;

pub const KnownHost = struct {
    host: [HOST_MAX]u8,
    port: u16,
    sha256: [32]u8,
    first_seen: i64,
    not_after: i64,
};

pub const Store = struct {
    entries: [MAX_HOSTS]KnownHost,
    count: usize,
};

pub fn init(store: *Store) void {
    store.count = 0;
    var i: usize = 0;
    while (i < MAX_HOSTS) : (i += 1) {
        var j: usize = 0;
        while (j < HOST_MAX) : (j += 1) store.entries[i].host[j] = 0;
        store.entries[i].port = 0;
        var k: usize = 0;
        while (k < 32) : (k += 1) store.entries[i].sha256[k] = 0;
        store.entries[i].first_seen = 0;
        store.entries[i].not_after = 0;
    }
}

pub fn hostSlice(entry: *const KnownHost) []const u8 {
    var n: usize = 0;
    while (n < HOST_MAX and entry.host[n] != 0) : (n += 1) {}
    return entry.host[0..n];
}

fn setHost(entry: *KnownHost, host: []const u8) bool {
    if (host.len == 0 or host.len >= HOST_MAX) return false;
    var i: usize = 0;
    while (i < HOST_MAX) : (i += 1) entry.host[i] = 0;
    i = 0;
    while (i < host.len) : (i += 1) entry.host[i] = host[i];
    return true;
}

pub fn find(store: *const Store, host: []const u8, port: u16) ?usize {
    var i: usize = 0;
    while (i < store.count) : (i += 1) {
        if (store.entries[i].port != port) continue;
        const h = hostSlice(&store.entries[i]);
        if (std.str.eql(h, host)) return i;
    }
    return null;
}

pub fn shaEquals(entry: *const KnownHost, sha256: []const u8) bool {
    if (sha256.len < 32) return false;
    var i: usize = 0;
    while (i < 32) : (i += 1) {
        if (entry.sha256[i] != sha256[i]) return false;
    }
    return true;
}

pub fn add(store: *Store, host: []const u8, port: u16, sha256: []const u8,
    first_seen: i64, not_after: i64) bool
{
    if (store.count >= MAX_HOSTS) return false;
    const at = store.count;
    if (!setHost(&store.entries[at], host)) return false;
    store.entries[at].port = port;
    var i: usize = 0;
    while (i < 32) : (i += 1) store.entries[at].sha256[i] = sha256[i];
    store.entries[at].first_seen = first_seen;
    store.entries[at].not_after = not_after;
    store.count += 1;
    return true;
}

fn hexVal(c: u8) ?u8 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'f') return c - 'a' + 10;
    if (c >= 'A' and c <= 'F') return c - 'A' + 10;
    return null;
}

fn hexByte(c: u8) u8 {
    if (c < 10) return c + '0';
    return c - 10 + 'a';
}

fn parseHex32(s: []const u8, out: *[32]u8) bool {
    if (s.len != 64) return false;
    var i: usize = 0;
    while (i < 32) : (i += 1) {
        const hi = hexVal(s[i * 2]) orelse return false;
        const lo = hexVal(s[i * 2 + 1]) orelse return false;
        out[i] = (hi << 4) | lo;
    }
    return true;
}

fn fieldValue(tok: []const u8, key: []const u8) ?[]const u8 {
    if (!std.str.startsWith(tok, key)) return null;
    return tok[key.len..];
}

fn parseLine(line: []const u8, entry: *KnownHost) bool {
    var host_seen = false;
    var port_seen = false;
    var sha_seen = false;
    var first_seen = false;
    var not_after = false;
    var p: usize = 0;
    while (p < line.len) {
        while (p < line.len and (line[p] == ' ' or line[p] == '\t')) : (p += 1) {}
        const s = p;
        while (p < line.len and line[p] != ' ' and line[p] != '\t') : (p += 1) {}
        if (s == p) break;
        const tok = line[s..p];
        if (fieldValue(tok, "host=")) |v| {
            if (!setHost(entry, v)) return false;
            host_seen = true;
        } else if (fieldValue(tok, "port=")) |v| {
            const n = parse.parseUint(v) orelse return false;
            if (n == 0 or n > 65535) return false;
            entry.port = @intCast(u16, n);
            port_seen = true;
        } else if (fieldValue(tok, "sha256=")) |v| {
            if (!parseHex32(v, &entry.sha256)) return false;
            sha_seen = true;
        } else if (fieldValue(tok, "first_seen=")) |v| {
            entry.first_seen = parse.parseInt64(v) orelse return false;
            first_seen = true;
        } else if (fieldValue(tok, "not_after=")) |v| {
            entry.not_after = parse.parseInt64(v) orelse return false;
            not_after = true;
        }
    }
    return host_seen and port_seen and sha_seen and first_seen and not_after;
}

pub fn load(store: *Store, path: []const u8) void {
    init(store);
    var buf: [16384]u8 = undefined;
    const fd = std.io.fileOpen(path, false) orelse return;
    var n: usize = 0;
    while (n < buf.len) {
        const r = std.io.fileRead(fd, buf[n..]);
        if (r == 0) break;
        n += r;
    }
    std.io.fileClose(fd);
    var p: usize = 0;
    while (p < n) {
        const s = p;
        while (p < n and buf[p] != '\n') : (p += 1) {}
        var line = buf[s..p];
        if (p < n) p += 1;
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        var q: usize = 0;
        while (q < line.len and (line[q] == ' ' or line[q] == '\t')) : (q += 1) {}
        if (q >= line.len) continue;
        if (line[q] == '#') continue;
        var entry: KnownHost = undefined;
        if (parseLine(line, &entry)) {
            if (store.count < MAX_HOSTS) {
                store.entries[store.count] = entry;
                store.count += 1;
            }
        }
    }
}

fn appendInt(out: []u8, at: *usize, v: i64) void {
    var tmp: [24]u8 = undefined;
    const s = parse.itoa64(tmp[0..], v);
    var i: usize = 0;
    while (i < s.len and at.* < out.len) : (i += 1) {
        out[at.*] = s[i];
        at.* += 1;
    }
}

fn appendStr(out: []u8, at: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and at.* < out.len) : (i += 1) {
        out[at.*] = s[i];
        at.* += 1;
    }
}

fn appendHex(out: []u8, at: *usize, sha: []const u8) void {
    var i: usize = 0;
    while (i < 32) : (i += 1) {
        if (at.* + 2 > out.len) return;
        out[at.*] = hexByte(sha[i] >> 4);
        out[at.* + 1] = hexByte(sha[i] & 15);
        at.* += 2;
    }
}

pub fn save(store: *const Store, path: []const u8) bool {
    var buf: [16384]u8 = undefined;
    var at: usize = 0;
    appendStr(buf[0..], &at, "# z98gem known_hosts v1\n");
    var i: usize = 0;
    while (i < store.count) : (i += 1) {
        const e = &store.entries[i];
        appendStr(buf[0..], &at, "host=");
        appendStr(buf[0..], &at, hostSlice(e));
        appendStr(buf[0..], &at, " port=");
        var tmp: [8]u8 = undefined;
        const ps = parse.utoa(tmp[0..], e.port);
        appendStr(buf[0..], &at, ps);
        appendStr(buf[0..], &at, " sha256=");
        appendHex(buf[0..], &at, e.sha256[0..]);
        appendStr(buf[0..], &at, " first_seen=");
        appendInt(buf[0..], &at, e.first_seen);
        appendStr(buf[0..], &at, " not_after=");
        appendInt(buf[0..], &at, e.not_after);
        appendStr(buf[0..], &at, "\n");
    }
    const fd = std.io.fileOpen(path, true) orelse return false;
    std.io.fileWrite(fd, buf[0..at]);
    std.io.fileClose(fd);
    return true;
}
