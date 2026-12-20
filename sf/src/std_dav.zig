// std_dav.zig — Z98 std lib L5: pure WebDAV/HTTP protocol client library.
//
// Consumes std_xml (streaming multistatus pull parser), std_http
// (TransportFactory/TransportFactory.open_fn, httpRequestOver, ResponseSink,
// RequestSource, Header, Response, RedirectPolicy), std.arena, std_buf.
// The protocol module never opens sockets, resolves DNS, terminates TLS, or
// writes local files: callers inject a TransportFactory and own all storage.
//
// Security invariant: the credential (Client.auth_value) is attached only to
// requests issued to the original base host, and only on a scheme at least as
// strong as every scheme already used in the redirect chain. Cross-host
// redirects and https->http downgrades (including after an upgrade latch) are
// refused before any request is issued; std_http forwards nothing on our
// behalf and httpRequestRedirectOver is never called.
//
// Entry slices (href/name/modified/etag) point into fixed parser-owned buffers
// and are valid only during the EntrySink.emit_fn callback. The multistatus
// state machine is streaming (fixed parser buffers, no per-entry allocation).
// Local filenames are an app concern: Entry.name is display text, not a path;
// apps sanitize through std_path83 before any local write.

const std = @import("std");
const std_buf = @import("std_buf.zig");
const std_xml = @import("std_xml.zig");
const std_http = @import("std_http.zig");

pub const DavError = error{
    OutOfMemory,
    HttpFailed,
    BadResponse,
    RedirectDenied,
    TooManyEntries,
    EntryTooLarge,
    InvalidPath,
    Conflict,
    AuthRequired,
};

pub const MAX_ENTRIES: usize = 4096;
pub const MAX_HREF: usize = 2048;

pub const DAV_REDIRECT: std_http.RedirectPolicy = std_http.RedirectPolicy{
    .max_hops = 5,
    .https_only = false,
    .allow_host_suffix = "",
    .forward_sensitive_headers = false,
};

pub const NO_FOLLOW: std_http.RedirectPolicy = std_http.RedirectPolicy{
    .max_hops = 0,
    .https_only = false,
    .allow_host_suffix = "",
    .forward_sensitive_headers = false,
};

pub const Entry = struct {
    href: []const u8,
    name: []const u8,
    is_dir: bool,
    size: u64,
    modified: []const u8,
    etag: []const u8,
};

pub const EntrySink = struct {
    ctx: *void,
    emit_fn: fn (*void, *const Entry) DavError!void,
};

pub const Client = struct {
    arena: *std.arena.Arena,
    base_url: []const u8,
    auth_value: []const u8,
    factory: *std_http.TransportFactory,
};

const MAX_USIZE: usize = ~@intCast(usize, 0);
const MAX_U64: u64 = ~@intCast(u64, 0);

const HREF_CAP: usize = 2048;
const NAME_CAP: usize = 2048;
const DISPLAY_CAP: usize = 512;
const MODIFIED_CAP: usize = 128;
const ETAG_CAP: usize = 256;
const CAP_BUF: usize = 2048;
const URL_TMP_CAP: usize = 4096;

// Fail-closed XML event-loop guard: 1,000,000 event steps prevents a
// non-advancing pull parser from looping forever while allowing markup far
// above the entry cap (4096) within the parser's own element/attribute caps.
const MAX_XML_EVENTS: u32 = 1000000;

// --- byte helpers -----------------------------------------------------------

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn lowerByte(c: u8) u8 {
    if (c >= 'A' and c <= 'Z') return c + @intCast(u8, 32);
    return c;
}

fn eqIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (lowerByte(a[i]) != lowerByte(b[i])) return false;
    }
    return true;
}

fn startsWithIgnoreCase(hay: []const u8, needle: []const u8) bool {
    if (needle.len > hay.len) return false;
    return eqIgnoreCase(hay[0..needle.len], needle);
}

fn isAlpha(c: u8) bool {
    return (c >= 'A' and c <= 'Z') or (c >= 'a' and c <= 'z');
}

fn isDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

fn findFrom(hay: []const u8, needle: []const u8, from: usize) usize {
    if (needle.len == 0) return from;
    if (from >= hay.len) return hay.len;
    var i = from;
    while (i + needle.len <= hay.len) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len) : (j += 1) {
            if (hay[i + j] != needle[j]) break;
        }
        if (j == needle.len) return i;
    }
    return hay.len;
}

fn trimWs(s: []const u8) []const u8 {
    var a: usize = 0;
    while (a < s.len and (s[a] == ' ' or s[a] == '\t' or s[a] == '\r' or s[a] == '\n')) : (a += 1) {}
    var b: usize = s.len;
    while (b > a and (s[b - 1] == ' ' or s[b - 1] == '\t' or s[b - 1] == '\r' or s[b - 1] == '\n')) : (b -= 1) {}
    return s[a..b];
}

fn isUnreserved(c: u8) bool {
    if (c >= 'A' and c <= 'Z') return true;
    if (c >= 'a' and c <= 'z') return true;
    if (c >= '0' and c <= '9') return true;
    return c == '.' or c == '_' or c == '~' or c == '-';
}

fn hexUpper(nib: u8) u8 {
    if (nib < 10) return nib + @intCast(u8, 48);
    return nib - @intCast(u8, 10) + @intCast(u8, 65);
}

fn hexVal(c: u8) i32 {
    if (c >= '0' and c <= '9') return @intCast(i32, c - '0');
    if (c >= 'a' and c <= 'f') return @intCast(i32, c - 'a') + 10;
    if (c >= 'A' and c <= 'F') return @intCast(i32, c - 'A') + 10;
    return -1;
}

fn copyBytes(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[i] = src[i];
}

// --- URL parsing / request URL building --------------------------------------

const ParsedUrl = struct {
    ok: bool,
    https: bool,
    host: []const u8,
    port: u16,
    port_present: bool,
    path: []const u8,
    query: []const u8,
};

fn parsePort(s: []const u8, out_port: *u16) bool {
    if (s.len == 0) return false;
    var v: u32 = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (!isDigit(s[i])) return false;
        v = v * 10 + @intCast(u32, s[i] - '0');
        if (v > 65535) return false;
    }
    out_port.* = @intCast(u16, v);
    return true;
}

fn parseHttpUrl(u: []const u8) ParsedUrl {
    var fail = ParsedUrl{
        .ok = false,
        .https = false,
        .host = "",
        .port = 0,
        .port_present = false,
        .path = "",
        .query = "",
    };
    const sep = findFrom(u, "://", 0);
    if (sep >= u.len) return fail;
    const sch = u[0..sep];
    var https = false;
    if (eqIgnoreCase(sch, "http")) {
        https = false;
    } else if (eqIgnoreCase(sch, "https")) {
        https = true;
    } else {
        return fail;
    }
    const auth_start = sep + 3;
    var auth_end = auth_start;
    while (auth_end < u.len and u[auth_end] != '/' and u[auth_end] != '?' and u[auth_end] != '#') : (auth_end += 1) {}
    if (auth_end == auth_start) return fail;
    const authority = u[auth_start..auth_end];
    var host: []const u8 = authority;
    var port: u16 = 80;
    if (https) port = 443;
    var port_present = false;
    const colon = findFrom(authority, ":", 0);
    if (colon < authority.len) {
        host = authority[0..colon];
        var pv: u16 = 0;
        if (!parsePort(authority[colon + 1 ..], &pv)) return fail;
        port = pv;
        port_present = true;
    }
    if (host.len == 0) return fail;

    var path: []const u8 = "/";
    var query: []const u8 = "";
    if (auth_end < u.len and u[auth_end] == '/') {
        var end = u.len;
        var k = auth_end;
        while (k < u.len) : (k += 1) {
            if (u[k] == '?' or u[k] == '#') {
                end = k;
                break;
            }
        }
        path = u[auth_end..end];
        if (end < u.len and u[end] == '?') {
            var qend = u.len;
            k = end;
            while (k < u.len) : (k += 1) {
                if (u[k] == '#') {
                    qend = k;
                    break;
                }
            }
            query = u[end + 1 .. qend];
        }
    } else if (auth_end < u.len and u[auth_end] == '?') {
        var qend = u.len;
        var k = auth_end;
        while (k < u.len) : (k += 1) {
            if (u[k] == '#') {
                qend = k;
                break;
            }
        }
        query = u[auth_end + 1 .. qend];
    }
    return ParsedUrl{
        .ok = true,
        .https = https,
        .host = host,
        .port = port,
        .port_present = port_present,
        .path = path,
        .query = query,
    };
}

fn appendU16Dec(b: *std_buf.Buf, v: u16) DavError!void {
    var tmp: [5]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (x > 0) : (x /= 10) {
            tmp[n] = '0' + @intCast(u8, x % 10);
            n += 1;
        }
    }
    while (n > 0) {
        n -= 1;
        std_buf.appendByte(b, tmp[n]) catch return error.OutOfMemory;
    }
}

fn appendOrigin(b: *std_buf.Buf, u: ParsedUrl) DavError!void {
    if (u.https) {
        std_buf.append(b, "https") catch return error.OutOfMemory;
    } else {
        std_buf.append(b, "http") catch return error.OutOfMemory;
    }
    std_buf.append(b, "://") catch return error.OutOfMemory;
    std_buf.append(b, u.host) catch return error.OutOfMemory;
    if (u.port_present) {
        std_buf.appendByte(b, ':') catch return error.OutOfMemory;
        try appendU16Dec(b, u.port);
    }
}

fn validRemotePath(path: []const u8) bool {
    if (path.len == 0) return true;
    // Remote params are relative paths under base_url; absolute local paths
    // (leading '/', drive/UNC prefixes), backslashes, traversal and control
    // bytes are rejected rather than sanitized.
    if (path[0] == '/') return false;
    if (path.len >= 2 and path[0] == '.' and path[1] == '.') return false;
    var i: usize = 0;
    while (i < path.len) : (i += 1) {
        const c = path[i];
        if (c == '\\') return false;
        if (c < 0x20 or c == 0x7F) return false;
        if (c == ':' and i + 2 < path.len and path[i + 1] == '/' and path[i + 2] == '/') return false;
    }
    var start: usize = 0;
    i = 0;
    while (i <= path.len) : (i += 1) {
        if (i == path.len or path[i] == '/') {
            const seg = path[start..i];
            if (seg.len == 2 and seg[0] == '.' and seg[1] == '.') return false;
            if (seg.len >= 2 and isAlpha(seg[0]) and seg[1] == ':') return false;
            start = i + 1;
        }
    }
    return true;
}

fn appendEncodedPath(b: *std_buf.Buf, path: []const u8) DavError!void {
    var i: usize = 0;
    while (i < path.len) : (i += 1) {
        const c = path[i];
        if (c == '/' or isUnreserved(c)) {
            std_buf.appendByte(b, c) catch return error.OutOfMemory;
        } else {
            std_buf.appendByte(b, '%') catch return error.OutOfMemory;
            std_buf.appendByte(b, hexUpper(@intCast(u8, c >> 4))) catch return error.OutOfMemory;
            std_buf.appendByte(b, hexUpper(c & @intCast(u8, 15))) catch return error.OutOfMemory;
        }
    }
}

fn buildRequestUrl(ar: *std.arena.Arena, base_url: []const u8, path: []const u8) DavError![]u8 {
    if (!validRemotePath(path)) return error.InvalidPath;
    const bp = parseHttpUrl(base_url);
    if (!bp.ok) return error.InvalidPath;
    var b = std_buf.init(ar);
    try appendOrigin(&b, bp);
    if (path.len == 0) {
        if (bp.path.len == 0) {
            std_buf.append(&b, "/") catch return error.OutOfMemory;
        } else {
            std_buf.append(&b, bp.path) catch return error.OutOfMemory;
        }
    } else {
        var cut = bp.path.len;
        while (cut > 0 and bp.path[cut - 1] == '/') : (cut -= 1) {}
        if (cut > 0) {
            std_buf.append(&b, bp.path[0..cut]) catch return error.OutOfMemory;
        }
        std_buf.append(&b, "/") catch return error.OutOfMemory;
        try appendEncodedPath(&b, path);
    }
    return std_buf.slice(&b);
}

pub fn clientInit(arena: *std.arena.Arena, base_url: []const u8, auth_value: []const u8, factory: *std_http.TransportFactory) DavError!Client {
    const bp = parseHttpUrl(base_url);
    if (!bp.ok) return error.InvalidPath;
    return Client{
        .arena = arena,
        .base_url = base_url,
        .auth_value = auth_value,
        .factory = factory,
    };
}

// --- path normalization / href resolution -----------------------------------

fn normalizePathTo(src: []const u8, out: []u8) usize {
    if (out.len == 0) return 0;
    out[0] = '/';
    var o: usize = 1;
    var trailing = false;
    if (src.len > 0 and src[src.len - 1] == '/') trailing = true;
    var i: usize = 0;
    while (i < src.len) {
        while (i < src.len and src[i] == '/') : (i += 1) {}
        if (i >= src.len) break;
        const start = i;
        while (i < src.len and src[i] != '/') : (i += 1) {}
        const seg = src[start..i];
        if (seg.len == 1 and seg[0] == '.') {
            if (i >= src.len) trailing = true;
            continue;
        }
        if (seg.len == 2 and seg[0] == '.' and seg[1] == '.') {
            if (o > 1) {
                var k = o;
                while (k > 1 and out[k - 1] != '/') : (k -= 1) {}
                if (k > 1) {
                    o = k - 1;
                } else {
                    o = 1;
                }
            }
            if (i >= src.len) trailing = true;
            continue;
        }
        if (o > 1) {
            if (o >= out.len) return 0;
            out[o] = '/';
            o += 1;
        }
        var j: usize = 0;
        while (j < seg.len) : (j += 1) {
            if (o >= out.len) return 0;
            out[o] = seg[j];
            o += 1;
        }
    }
    if (trailing and o > 1 and out[o - 1] != '/') {
        if (o >= out.len) return 0;
        out[o] = '/';
        o += 1;
    }
    return o;
}

fn percentDecodeTo(src: []const u8, out: []u8) usize {
    var n: usize = 0;
    var i: usize = 0;
    while (i < src.len) {
        if (src[i] == '%' and i + 2 < src.len) {
            const hi = hexVal(src[i + 1]);
            const lo = hexVal(src[i + 2]);
            if (hi >= 0 and lo >= 0) {
                if (n < out.len) {
                    out[n] = @intCast(u8, hi * 16 + lo);
                    n += 1;
                }
                i += 3;
                continue;
            }
        }
        if (n < out.len) {
            out[n] = src[i];
            n += 1;
        }
        i += 1;
    }
    return n;
}

const UrlHolder = struct {
    url: []const u8,
};

fn resolveAndCheckHref(raw: []const u8, base_host: []const u8, resolve_base: []const u8, out: []u8) DavError!usize {
    const s = trimWs(raw);
    if (s.len == 0) return 0;
    var tmp: [URL_TMP_CAP]u8 = undefined;
    var tlen: usize = 0;

    if (startsWithIgnoreCase(s, "http://") or startsWithIgnoreCase(s, "https://")) {
        const pu = parseHttpUrl(s);
        if (!pu.ok) return error.BadResponse;
        if (!eqIgnoreCase(pu.host, base_host)) return error.BadResponse;
        const n = normalizePathTo(pu.path, out);
        if (n == 0) return error.EntryTooLarge;
        return n;
    }
    if (s.len >= 2 and s[0] == '/' and s[1] == '/') {
        if (s.len + 5 > URL_TMP_CAP) return error.BadResponse;
        tmp[0] = 'h';
        tmp[1] = 't';
        tmp[2] = 't';
        tmp[3] = 'p';
        tmp[4] = ':';
        tlen = 5;
        copyBytes(tmp[tlen .. tlen + s.len], s);
        tlen += s.len;
        const pu = parseHttpUrl(tmp[0..tlen]);
        if (!pu.ok) return error.BadResponse;
        if (!eqIgnoreCase(pu.host, base_host)) return error.BadResponse;
        const n = normalizePathTo(pu.path, out);
        if (n == 0) return error.EntryTooLarge;
        return n;
    }
    if (s[0] == '/') {
        var end = s.len;
        var k: usize = 0;
        while (k < s.len) : (k += 1) {
            if (s[k] == '?' or s[k] == '#') {
                end = k;
                break;
            }
        }
        const n = normalizePathTo(s[0..end], out);
        if (n == 0) return error.EntryTooLarge;
        return n;
    }
    if (s[0] == '?' or s[0] == '#') {
        const bu = parseHttpUrl(resolve_base);
        if (!bu.ok) return error.BadResponse;
        const n = normalizePathTo(bu.path, out);
        if (n == 0) return error.EntryTooLarge;
        return n;
    }
    const bu = parseHttpUrl(resolve_base);
    if (!bu.ok) return error.BadResponse;
    var dir_end: usize = 0;
    var k: usize = bu.path.len;
    while (k > 0) {
        k -= 1;
        if (bu.path[k] == '/') {
            dir_end = k + 1;
            break;
        }
    }
    var rel_end = s.len;
    k = 0;
    while (k < s.len) : (k += 1) {
        if (s[k] == '?' or s[k] == '#') {
            rel_end = k;
            break;
        }
    }
    const rel = s[0..rel_end];
    if (dir_end == 0) {
        if (tlen >= URL_TMP_CAP) return error.BadResponse;
        tmp[tlen] = '/';
        tlen += 1;
    } else {
        if (bu.path.len > URL_TMP_CAP) return error.BadResponse;
        copyBytes(tmp[0..dir_end], bu.path[0..dir_end]);
        tlen = dir_end;
    }
    if (tlen + rel.len > URL_TMP_CAP) return error.BadResponse;
    copyBytes(tmp[tlen .. tlen + rel.len], rel);
    tlen += rel.len;
    const n = normalizePathTo(tmp[0..tlen], out);
    if (n == 0) return error.EntryTooLarge;
    return n;
}

fn appendNormalizedPath(b: *std_buf.Buf, src: []const u8) DavError!void {
    var tmp: [URL_TMP_CAP]u8 = undefined;
    const n = normalizePathTo(src, tmp[0..]);
    if (n == 0) return error.BadResponse;
    std_buf.append(b, tmp[0..n]) catch return error.OutOfMemory;
}

fn resolveLocation(ar: *std.arena.Arena, base_url: []const u8, loc_in: []const u8) DavError![]u8 {
    const loc = trimWs(loc_in);
    if (loc.len == 0) return error.BadResponse;
    var i: usize = 0;
    while (i < loc.len) : (i += 1) {
        if (loc[i] < 0x20 or loc[i] == 0x7F) return error.BadResponse;
    }
    var loc_end = loc.len;
    i = 0;
    while (i < loc.len) : (i += 1) {
        if (loc[i] == '#') {
            loc_end = i;
            break;
        }
    }
    const loc2 = loc[0..loc_end];
    if (loc2.len == 0) return error.BadResponse;

    const bu = parseHttpUrl(base_url);
    if (!bu.ok) return error.BadResponse;
    var b = std_buf.init(ar);

    if (startsWithIgnoreCase(loc2, "http://") or startsWithIgnoreCase(loc2, "https://")) {
        const pu = parseHttpUrl(loc2);
        if (!pu.ok) return error.BadResponse;
        try appendOrigin(&b, pu);
        try appendNormalizedPath(&b, pu.path);
        if (pu.query.len > 0) {
            std_buf.appendByte(&b, '?') catch return error.OutOfMemory;
            std_buf.append(&b, pu.query) catch return error.OutOfMemory;
        }
        return std_buf.slice(&b);
    }
    if (loc2.len >= 2 and loc2[0] == '/' and loc2[1] == '/') {
        if (loc2.len + 5 > URL_TMP_CAP) return error.BadResponse;
        var tmp: [URL_TMP_CAP]u8 = undefined;
        tmp[0] = 'h';
        tmp[1] = 't';
        tmp[2] = 't';
        tmp[3] = 'p';
        tmp[4] = ':';
        copyBytes(tmp[5 .. 5 + loc2.len], loc2);
        const pu = parseHttpUrl(tmp[0 .. 5 + loc2.len]);
        if (!pu.ok) return error.BadResponse;
        var origin = pu;
        origin.https = bu.https;
        if (bu.https and !pu.port_present) origin.port = 443;
        if (!bu.https and !pu.port_present) origin.port = 80;
        try appendOrigin(&b, origin);
        try appendNormalizedPath(&b, pu.path);
        if (pu.query.len > 0) {
            std_buf.appendByte(&b, '?') catch return error.OutOfMemory;
            std_buf.append(&b, pu.query) catch return error.OutOfMemory;
        }
        return std_buf.slice(&b);
    }
    if (loc2[0] == '/') {
        var qpos = loc2.len;
        i = 0;
        while (i < loc2.len) : (i += 1) {
            if (loc2[i] == '?') {
                qpos = i;
                break;
            }
        }
        try appendOrigin(&b, bu);
        try appendNormalizedPath(&b, loc2[0..qpos]);
        if (qpos < loc2.len) {
            std_buf.append(&b, loc2[qpos..]) catch return error.OutOfMemory;
        }
        return std_buf.slice(&b);
    }
    if (loc2[0] == '?') {
        try appendOrigin(&b, bu);
        std_buf.append(&b, bu.path) catch return error.OutOfMemory;
        std_buf.append(&b, loc2) catch return error.OutOfMemory;
        return std_buf.slice(&b);
    }

    // Relative reference resolved against the current URL directory.
    var qpos = loc2.len;
    i = 0;
    while (i < loc2.len) : (i += 1) {
        if (loc2[i] == '?') {
            qpos = i;
            break;
        }
    }
    const relpath = loc2[0..qpos];
    const query = loc2[qpos..];
    var dir_end: usize = 0;
    var k: usize = bu.path.len;
    while (k > 0) {
        k -= 1;
        if (bu.path[k] == '/') {
            dir_end = k + 1;
            break;
        }
    }
    var tmp: [URL_TMP_CAP]u8 = undefined;
    var tlen: usize = 0;
    if (dir_end == 0) {
        tmp[0] = '/';
        tlen = 1;
    } else {
        if (dir_end > URL_TMP_CAP) return error.BadResponse;
        copyBytes(tmp[0..dir_end], bu.path[0..dir_end]);
        tlen = dir_end;
    }
    if (tlen + relpath.len > URL_TMP_CAP) return error.BadResponse;
    copyBytes(tmp[tlen .. tlen + relpath.len], relpath);
    tlen += relpath.len;
    try appendOrigin(&b, bu);
    try appendNormalizedPath(&b, tmp[0..tlen]);
    if (query.len > 0) {
        std_buf.append(&b, query) catch return error.OutOfMemory;
    }
    return std_buf.slice(&b);
}

// --- request headers / redirect loop ----------------------------------------

fn buildHeaders(ar: *std.arena.Arena, extra: []const std_http.Header, auth_value: []const u8) DavError![]std_http.Header {
    var count: usize = 0;
    var i: usize = 0;
    while (i < extra.len) : (i += 1) {
        if (!eqIgnoreCase(trimWs(extra[i].name), "authorization")) count += 1;
    }
    var total = count;
    if (auth_value.len > 0) total += 1;
    const raw = std.arena.alloc(ar, total * @sizeOf(std_http.Header)) catch return error.OutOfMemory;
    const out = @ptrCast([*]std_http.Header, raw)[0..total];
    var n: usize = 0;
    i = 0;
    while (i < extra.len) : (i += 1) {
        if (!eqIgnoreCase(trimWs(extra[i].name), "authorization")) {
            out[n] = extra[i];
            n += 1;
        }
    }
    if (auth_value.len > 0) {
        out[n] = std_http.Header{ .name = "Authorization", .value = auth_value };
        n += 1;
    }
    return out[0..n];
}

fn headerValue(headers: []const std_http.Header, name: []const u8) []const u8 {
    var i: usize = 0;
    while (i < headers.len) : (i += 1) {
        if (eqIgnoreCase(trimWs(headers[i].name), name)) return headers[i].value;
    }
    return "";
}

fn isRedirectStatus(st: u16) bool {
    return st == 301 or st == 302 or st == 303 or st == 307 or st == 308;
}

fn isFollowableMethod(method: []const u8) bool {
    return eqBytes(method, "GET") or eqBytes(method, "HEAD") or eqBytes(method, "PROPFIND");
}

fn checkSuccessOrMap(status: u16) DavError!void {
    if (status == 401) return error.AuthRequired;
    if (status == 409 or status == 412) return error.Conflict;
    if (status >= 200 and status <= 299) return;
    return error.BadResponse;
}

fn performRequest(
    c: *Client,
    method_in: []const u8,
    url_in: []const u8,
    extra_headers: []const std_http.Header,
    body_len_in: usize,
    content_type_in: []const u8,
    accept_in: []const u8,
    body: *std_http.RequestSource,
    sink: *std_http.ResponseSink,
    out_head: *std_http.Response,
    holder: *UrlHolder,
) DavError!void {
    const bp = parseHttpUrl(c.base_url);
    if (!bp.ok) return error.InvalidPath;
    var current_url: []const u8 = url_in;
    var current_method: []const u8 = method_in;
    var current_body_len: usize = body_len_in;
    var current_content_type: []const u8 = content_type_in;
    var current_accept: []const u8 = accept_in;
    var hops: u8 = 0;
    var https_latched = bp.https;
    const init_u = parseHttpUrl(current_url);
    if (init_u.ok and init_u.https) https_latched = true;

    while (true) {
        holder.url = current_url;
        const headers = try buildHeaders(c.arena, extra_headers, c.auth_value);
        var t = c.factory.open_fn(c.factory.state, current_url) catch |e| {
            if (e == error.OutOfMemory) return error.OutOfMemory;
            if (e == error.RedirectDenied) return error.RedirectDenied;
            return error.HttpFailed;
        };
        std_http.httpRequestOver(c.arena, &t, current_method, current_url, headers, current_body_len, current_content_type, current_accept, body, sink, out_head) catch |e| {
            if (e == error.OutOfMemory) return error.OutOfMemory;
            if (e == error.RedirectDenied) return error.RedirectDenied;
            return error.HttpFailed;
        };
        const st = out_head.status;
        if (!isRedirectStatus(st)) return;
        if (!isFollowableMethod(current_method)) return error.RedirectDenied;
        hops += 1;
        if (hops > DAV_REDIRECT.max_hops) return error.RedirectDenied;
        const loc = headerValue(out_head.headers, "location");
        if (loc.len == 0) return error.BadResponse;
        const next_url = resolveLocation(c.arena, current_url, loc) catch |e| {
            if (e == error.OutOfMemory) return error.OutOfMemory;
            return error.BadResponse;
        };
        const nu = parseHttpUrl(next_url);
        if (!nu.ok) return error.BadResponse;
        if (!eqIgnoreCase(nu.host, bp.host)) return error.RedirectDenied;
        if (https_latched and !nu.https) return error.RedirectDenied;
        if (nu.https) https_latched = true;
        if (st == 303) {
            current_method = "GET";
            current_body_len = 0;
            current_content_type = "";
            current_accept = "";
        }
        current_url = next_url;
    }
}

// --- multistatus streaming parser -------------------------------------------

fn parseContentLength(s: []const u8) u64 {
    if (s.len == 0) return 0;
    var v: u64 = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (!isDigit(s[i])) return 0;
        const d: u64 = @intCast(u64, s[i] - '0');
        if (v > (MAX_U64 - d) / 10) return 0;
        v = v * 10 + d;
    }
    return v;
}

fn parseStatusText(s: []const u8) u16 {
    var t = trimWs(s);
    if (t.len == 0) return 0;
    if (t.len >= 5 and t[4] == '/' and (eqIgnoreCase(t[0..4], "HTTP"))) {
        var i: usize = 0;
        while (i < t.len and t[i] != ' ') : (i += 1) {}
        while (i < t.len and (t[i] == ' ' or t[i] == '\t')) : (i += 1) {}
        t = t[i..];
    }
    if (t.len < 3) return 0;
    if (!isDigit(t[0]) or !isDigit(t[1]) or !isDigit(t[2])) return 0;
    if (t.len > 3 and t[3] != ' ' and t[3] != '\t' and t[3] != '\r' and t[3] != '\n') return 0;
    const v: u32 = @intCast(u32, t[0] - '0') * 100 + @intCast(u32, t[1] - '0') * 10 + @intCast(u32, t[2] - '0');
    return @intCast(u16, v);
}

const K_CAP_NONE: u8 = 0;
const K_CAP_HREF: u8 = 1;
const K_CAP_DISPLAY: u8 = 2;
const K_CAP_LEN: u8 = 3;
const K_CAP_MODIFIED: u8 = 4;
const K_CAP_ETAG: u8 = 5;
const K_CAP_STATUS: u8 = 6;
const K_CAP_RT: u8 = 8;

const MsParser = struct {
    x: std_xml.Parser,
    root_checked: bool,
    root_ok: bool,
    response_depth: i32,
    propstat_depth: i32,
    prop_depth: i32,
    rt_depth: i32,
    capture_kind: u8,
    capture_depth: i32,
    capture_status_is_propstat: bool,
    cap_buf: [CAP_BUF]u8,
    cap_len: usize,
    has_href: bool,
    raw_href: [HREF_CAP]u8,
    raw_href_len: usize,
    entry_is_dir: bool,
    entry_size: u64,
    entry_has_display: bool,
    entry_display: [DISPLAY_CAP]u8,
    entry_display_len: usize,
    entry_has_modified: bool,
    entry_modified: [MODIFIED_CAP]u8,
    entry_modified_len: usize,
    entry_has_etag: bool,
    entry_etag: [ETAG_CAP]u8,
    entry_etag_len: usize,
    stage_size: u64,
    stage_has_size: bool,
    stage_is_dir: bool,
    stage_has_rt: bool,
    stage_display: [DISPLAY_CAP]u8,
    stage_display_len: usize,
    stage_has_display: bool,
    stage_modified: [MODIFIED_CAP]u8,
    stage_modified_len: usize,
    stage_has_modified: bool,
    stage_etag: [ETAG_CAP]u8,
    stage_etag_len: usize,
    stage_has_etag: bool,
    stage_status: u16,
    skip_response: bool,
    entry_count: u32,
    base_host: []const u8,
    holder: *UrlHolder,
    sink: *EntrySink,
    href_out: [HREF_CAP]u8,
    name_out: [NAME_CAP]u8,
};

fn msResetStage(p: *MsParser) void {
    p.stage_size = 0;
    p.stage_has_size = false;
    p.stage_is_dir = false;
    p.stage_has_rt = false;
    p.stage_display_len = 0;
    p.stage_has_display = false;
    p.stage_modified_len = 0;
    p.stage_has_modified = false;
    p.stage_etag_len = 0;
    p.stage_has_etag = false;
    p.stage_status = 0;
}

fn msResetResponse(p: *MsParser) void {
    p.propstat_depth = -1;
    p.prop_depth = -1;
    p.rt_depth = -1;
    p.capture_kind = K_CAP_NONE;
    p.capture_depth = -1;
    p.capture_status_is_propstat = false;
    p.cap_len = 0;
    p.has_href = false;
    p.raw_href_len = 0;
    p.entry_is_dir = false;
    p.entry_size = 0;
    p.entry_has_display = false;
    p.entry_display_len = 0;
    p.entry_has_modified = false;
    p.entry_modified_len = 0;
    p.entry_has_etag = false;
    p.entry_etag_len = 0;
    p.skip_response = false;
    msResetStage(p);
}

fn msInit(p: *MsParser, sink: *EntrySink, base_host: []const u8, holder: *UrlHolder) void {
    p.x = std_xml.parserInit(.utf8);
    p.root_checked = false;
    p.root_ok = false;
    p.response_depth = -1;
    p.propstat_depth = -1;
    p.prop_depth = -1;
    p.rt_depth = -1;
    p.capture_kind = K_CAP_NONE;
    p.capture_depth = -1;
    p.capture_status_is_propstat = false;
    p.cap_len = 0;
    p.has_href = false;
    p.raw_href_len = 0;
    p.entry_is_dir = false;
    p.entry_size = 0;
    p.entry_has_display = false;
    p.entry_display_len = 0;
    p.entry_has_modified = false;
    p.entry_modified_len = 0;
    p.entry_has_etag = false;
    p.entry_etag_len = 0;
    p.stage_size = 0;
    p.stage_has_size = false;
    p.stage_is_dir = false;
    p.stage_has_rt = false;
    p.stage_display_len = 0;
    p.stage_has_display = false;
    p.stage_modified_len = 0;
    p.stage_has_modified = false;
    p.stage_etag_len = 0;
    p.stage_has_etag = false;
    p.stage_status = 0;
    p.skip_response = false;
    p.entry_count = 0;
    p.base_host = base_host;
    p.holder = holder;
    p.sink = sink;
}

fn capStart(p: *MsParser, kind: u8, depth: i32, is_propstat_status: bool) void {
    p.capture_kind = kind;
    p.capture_depth = depth;
    p.capture_status_is_propstat = is_propstat_status;
    p.cap_len = 0;
}

fn isDav(out: *const std_xml.Node) bool {
    return eqBytes(out.ns, "DAV:");
}

fn msStart(p: *MsParser, out: *const std_xml.Node) DavError!void {
    const d: i32 = @intCast(i32, out.depth);
    if (p.response_depth < 0) {
        if (d == 0 and !p.root_checked) {
            p.root_checked = true;
            if (isDav(out) and eqBytes(out.local, "multistatus")) {
                p.root_ok = true;
                return;
            }
            return error.BadResponse;
        }
        if (d == 1 and isDav(out) and eqBytes(out.local, "response")) {
            p.response_depth = d;
            msResetResponse(p);
        }
        return;
    }

    if (!isDav(out)) return;
    if (d == p.response_depth + 1) {
        if (eqBytes(out.local, "href")) {
            capStart(p, K_CAP_HREF, d, false);
        } else if (eqBytes(out.local, "status")) {
            capStart(p, K_CAP_STATUS, d, false);
        } else if (eqBytes(out.local, "propstat")) {
            p.propstat_depth = d;
            p.prop_depth = -1;
            p.rt_depth = -1;
            msResetStage(p);
        }
        return;
    }
    if (p.propstat_depth >= 0 and d == p.propstat_depth + 1) {
        if (eqBytes(out.local, "prop")) {
            p.prop_depth = d;
        } else if (eqBytes(out.local, "status")) {
            capStart(p, K_CAP_STATUS, d, true);
        }
        return;
    }
    if (p.prop_depth >= 0 and d == p.prop_depth + 1) {
        if (eqBytes(out.local, "displayname")) {
            capStart(p, K_CAP_DISPLAY, d, false);
        } else if (eqBytes(out.local, "getcontentlength")) {
            capStart(p, K_CAP_LEN, d, false);
        } else if (eqBytes(out.local, "getlastmodified")) {
            capStart(p, K_CAP_MODIFIED, d, false);
        } else if (eqBytes(out.local, "getetag")) {
            capStart(p, K_CAP_ETAG, d, false);
        } else if (eqBytes(out.local, "resourcetype")) {
            p.rt_depth = d;
            p.stage_has_rt = true;
            p.stage_is_dir = false;
            capStart(p, K_CAP_RT, d, false);
        }
        return;
    }
    if (p.rt_depth >= 0 and d == p.rt_depth + 1 and eqBytes(out.local, "collection")) {
        p.stage_has_rt = true;
        p.stage_is_dir = true;
        return;
    }
}

fn msText(p: *MsParser, out: *const std_xml.Node) DavError!void {
    if (p.capture_kind == K_CAP_NONE) return;
    if (@intCast(i32, out.depth) != p.capture_depth) return;
    const t = out.text;
    if (p.capture_kind == K_CAP_HREF) {
        if (t.len > HREF_CAP - p.cap_len) return error.EntryTooLarge;
    }
    var i: usize = 0;
    while (i < t.len) : (i += 1) {
        if (p.cap_len < CAP_BUF) {
            p.cap_buf[p.cap_len] = t[i];
            p.cap_len += 1;
        }
    }
}

fn msFinalizeCapture(p: *MsParser) DavError!void {
    const kind = p.capture_kind;
    p.capture_kind = K_CAP_NONE;
    const text = p.cap_buf[0..p.cap_len];
    if (kind == K_CAP_HREF) {
        const t = trimWs(text);
        if (t.len > HREF_CAP) return error.EntryTooLarge;
        p.has_href = t.len > 0;
        p.raw_href_len = t.len;
        if (t.len > 0) copyBytes(p.raw_href[0..t.len], t);
        return;
    }
    if (kind == K_CAP_DISPLAY) {
        if (p.propstat_depth >= 0) {
            const t = trimWs(text);
            var n = t.len;
            if (n > DISPLAY_CAP) n = DISPLAY_CAP;
            if (n > 0) copyBytes(p.stage_display[0..n], t[0..n]);
            p.stage_display_len = n;
            p.stage_has_display = n > 0;
        }
        return;
    }
    if (kind == K_CAP_LEN) {
        if (p.propstat_depth >= 0) {
            p.stage_size = parseContentLength(trimWs(text));
            p.stage_has_size = true;
        }
        return;
    }
    if (kind == K_CAP_MODIFIED) {
        if (p.propstat_depth >= 0) {
            const t = trimWs(text);
            var n = t.len;
            if (n > MODIFIED_CAP) n = MODIFIED_CAP;
            if (n > 0) copyBytes(p.stage_modified[0..n], t[0..n]);
            p.stage_modified_len = n;
            p.stage_has_modified = n > 0;
        }
        return;
    }
    if (kind == K_CAP_ETAG) {
        if (p.propstat_depth >= 0) {
            const t = trimWs(text);
            var n = t.len;
            if (n > ETAG_CAP) n = ETAG_CAP;
            if (n > 0) copyBytes(p.stage_etag[0..n], t[0..n]);
            p.stage_etag_len = n;
            p.stage_has_etag = n > 0;
        }
        return;
    }
    if (kind == K_CAP_STATUS) {
        const st = parseStatusText(text);
        if (p.capture_status_is_propstat) {
            p.stage_status = st;
        } else {
            p.skip_response = !(st >= 200 and st <= 299);
        }
        return;
    }
    // K_CAP_RT: no text handling
}

fn msFinishPropstat(p: *MsParser) void {
    if (p.stage_status < 200 or p.stage_status > 299) return;
    if (p.stage_has_display) {
        if (p.stage_display_len > 0) copyBytes(p.entry_display[0..p.stage_display_len], p.stage_display[0..p.stage_display_len]);
        p.entry_display_len = p.stage_display_len;
        p.entry_has_display = true;
    }
    if (p.stage_has_size) p.entry_size = p.stage_size;
    if (p.stage_has_modified) {
        if (p.stage_modified_len > 0) copyBytes(p.entry_modified[0..p.stage_modified_len], p.stage_modified[0..p.stage_modified_len]);
        p.entry_modified_len = p.stage_modified_len;
        p.entry_has_modified = true;
    }
    if (p.stage_has_etag) {
        if (p.stage_etag_len > 0) copyBytes(p.entry_etag[0..p.stage_etag_len], p.stage_etag[0..p.stage_etag_len]);
        p.entry_etag_len = p.stage_etag_len;
        p.entry_has_etag = true;
    }
    if (p.stage_has_rt) p.entry_is_dir = p.stage_is_dir;
}

fn msFinishResponse(p: *MsParser) DavError!void {
    if (p.skip_response or !p.has_href or p.raw_href_len == 0) return;
    if (p.entry_count >= @intCast(u32, MAX_ENTRIES)) return error.TooManyEntries;
    const hlen = try resolveAndCheckHref(p.raw_href[0..p.raw_href_len], p.base_host, p.holder.url, p.href_out[0..]);
    var flen = hlen;
    if (p.entry_is_dir and (flen == 0 or p.href_out[flen - 1] != '/')) {
        if (flen >= HREF_CAP) return error.EntryTooLarge;
        p.href_out[flen] = '/';
        flen += 1;
    }
    if (flen > MAX_HREF) return error.EntryTooLarge;
    var nlen: usize = 0;
    if (p.entry_has_display) {
        nlen = percentDecodeTo(p.entry_display[0..p.entry_display_len], p.name_out[0..]);
    } else {
        var end = flen;
        if (end > 1 and p.href_out[end - 1] == '/') end -= 1;
        var last: usize = 0;
        var found = false;
        var k: usize = 0;
        while (k < end) : (k += 1) {
            if (p.href_out[k] == '/') {
                last = k + 1;
                found = true;
            }
        }
        var base_slice: []const u8 = p.href_out[0..end];
        if (found) base_slice = p.href_out[last..end];
        nlen = percentDecodeTo(base_slice, p.name_out[0..]);
    }
    const ent = Entry{
        .href = p.href_out[0..flen],
        .name = p.name_out[0..nlen],
        .is_dir = p.entry_is_dir,
        .size = p.entry_size,
        .modified = p.entry_modified[0..p.entry_modified_len],
        .etag = p.entry_etag[0..p.entry_etag_len],
    };
    p.entry_count += 1;
    try p.sink.emit_fn(p.sink.ctx, &ent);
}

fn msEnd(p: *MsParser, out: *const std_xml.Node) DavError!void {
    const d: i32 = @intCast(i32, out.depth);
    if (p.capture_kind != K_CAP_NONE and d == p.capture_depth) {
        try msFinalizeCapture(p);
    }
    if (p.propstat_depth >= 0 and d == p.propstat_depth) {
        msFinishPropstat(p);
        p.propstat_depth = -1;
        p.prop_depth = -1;
    }
    if (p.prop_depth >= 0 and d == p.prop_depth) p.prop_depth = -1;
    if (p.rt_depth >= 0 and d == p.rt_depth) p.rt_depth = -1;
    if (p.response_depth >= 0 and d == p.response_depth and isDav(out) and eqBytes(out.local, "response")) {
        try msFinishResponse(p);
        p.response_depth = -1;
    }
}

fn msEvent(p: *MsParser, ev: std_xml.EventKind, out: *const std_xml.Node) DavError!void {
    if (ev == .start_elem) {
        try msStart(p, out);
        if (out.self_close) try msEnd(p, out);
        return;
    }
    if (ev == .end_elem) {
        try msEnd(p, out);
        return;
    }
    if (ev == .text or ev == .cdata) {
        try msText(p, out);
        return;
    }
}

fn mapXmlErr(e: std_xml.XmlError) DavError {
    if (e == error.OutOfMemory) return error.OutOfMemory;
    return error.BadResponse;
}

fn msFeedBytes(p: *MsParser, data: []const u8) DavError!void {
    var node: std_xml.Node = undefined;
    node.kind = 0;
    var first = true;
    var guard: u32 = 0;
    while (guard < MAX_XML_EVENTS) : (guard += 1) {
        var chunk: []const u8 = "";
        if (first) {
            chunk = data;
            first = false;
        }
        const ev = std_xml.feed(&p.x, chunk, &node);
        if (ev == .need_more) return;
        if (ev == .malformed) return mapXmlErr(std_xml.errorCode(&p.x));
        if (ev == .none) return;
        try msEvent(p, ev, &node);
    }
    return error.BadResponse;
}

fn msFinish(p: *MsParser) DavError!void {
    var node: std_xml.Node = undefined;
    node.kind = 0;
    var ev = std_xml.finish(&p.x, &node);
    var guard: u32 = 0;
    while (guard < MAX_XML_EVENTS) : (guard += 1) {
        if (ev == .eof) {
            if (!p.root_ok) return error.BadResponse;
            return;
        }
        if (ev == .malformed) return mapXmlErr(std_xml.errorCode(&p.x));
        if (ev == .need_more) {
            ev = std_xml.finish(&p.x, &node);
            continue;
        }
        if (ev != .none) try msEvent(p, ev, &node);
        ev = std_xml.feed(&p.x, "", &node);
        if (ev == .need_more) {
            ev = std_xml.finish(&p.x, &node);
        }
    }
    return error.BadResponse;
}

// --- response sink wrappers -------------------------------------------------

fn discardWrite(state: *void, data: []const u8) std_http.HttpError!void {
    _ = state;
    _ = data;
    return;
}

fn zeroRead(state: *void, dst: []u8) std_http.HttpError!usize {
    _ = state;
    _ = dst;
    return 0;
}

const ZeroSource = struct {
    dummy: u8,
};

const PropfindSink = struct {
    head: *std_http.Response,
    ms: MsParser,
    has_err: bool,
    err: DavError,
};

fn propfindWrite(state: *void, data: []const u8) std_http.HttpError!void {
    var ps: *PropfindSink = @ptrCast(*PropfindSink, state);
    if (ps.head.status != 207) return;
    msFeedBytes(&ps.ms, data) catch |e| {
        ps.has_err = true;
        ps.err = e;
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.BadResponse;
    };
    return;
}

const GetSink = struct {
    head: *std_http.Response,
    dst: *std_http.ResponseSink,
};

fn getWrite(state: *void, data: []const u8) std_http.HttpError!void {
    var gs: *GetSink = @ptrCast(*GetSink, state);
    const st = gs.head.status;
    if (st < 200 or st > 299) return;
    return gs.dst.write_fn(gs.dst.state, data);
}

// --- public operations ------------------------------------------------------

pub fn propfindDepth1(c: *Client, path: []const u8, sink: *EntrySink) DavError!void {
    const url = try buildRequestUrl(c.arena, c.base_url, path);
    const bp = parseHttpUrl(c.base_url);
    if (!bp.ok) return error.InvalidPath;
    var holder = UrlHolder{ .url = url };
    var extra = [1]std_http.Header{.{ .name = "Depth", .value = "1" }};
    var zero = ZeroSource{ .dummy = 0 };
    var body = std_http.RequestSource{ .state = @ptrCast(*void, &zero), .read_fn = zeroRead };
    var head: std_http.Response = undefined;
    var ps: PropfindSink = undefined;
    ps.head = &head;
    ps.has_err = false;
    ps.err = error.BadResponse;
    msInit(&ps.ms, sink, bp.host, &holder);
    ps.head = &head;
    var rs = std_http.ResponseSink{ .state = @ptrCast(*void, &ps), .write_fn = propfindWrite };
    performRequest(c, "PROPFIND", url, extra[0..], 0, "", "", &body, &rs, &head, &holder) catch |e| {
        if (ps.has_err) return ps.err;
        return e;
    };
    if (ps.has_err) return ps.err;
    try checkSuccessOrMap(head.status);
    if (head.status == 207) {
        msFinish(&ps.ms) catch |e| {
            if (ps.has_err) return ps.err;
            return e;
        };
    }
}

pub fn getToSink(c: *Client, path: []const u8, headers: []const std_http.Header, sink: *std_http.ResponseSink, out_head: *std_http.Response) DavError!void {
    const url = try buildRequestUrl(c.arena, c.base_url, path);
    var holder = UrlHolder{ .url = url };
    var zero = ZeroSource{ .dummy = 0 };
    var body = std_http.RequestSource{ .state = @ptrCast(*void, &zero), .read_fn = zeroRead };
    var gs = GetSink{ .head = out_head, .dst = sink };
    var rs = std_http.ResponseSink{ .state = @ptrCast(*void, &gs), .write_fn = getWrite };
    try performRequest(c, "GET", url, headers, 0, "", "", &body, &rs, out_head, &holder);
    try checkSuccessOrMap(out_head.status);
}

pub fn putFromSource(c: *Client, path: []const u8, src: *std_http.RequestSource, len: u64, content_type: []const u8, etag: []const u8, out: *std_http.Response) DavError!void {
    const url = try buildRequestUrl(c.arena, c.base_url, path);
    if (len > @intCast(u64, MAX_USIZE)) return error.BadResponse;
    const blen: usize = @intCast(usize, len);
    var extra: [1]std_http.Header = undefined;
    var nextra: usize = 0;
    if (etag.len > 0) {
        extra[0] = std_http.Header{ .name = "If-Match", .value = etag };
        nextra = 1;
    }
    var dummy: [1]u8 = undefined;
    var rs = std_http.ResponseSink{ .state = @ptrCast(*void, &dummy), .write_fn = discardWrite };
    var holder = UrlHolder{ .url = url };
    try performRequest(c, "PUT", url, extra[0..nextra], blen, content_type, "", src, &rs, out, &holder);
    try checkSuccessOrMap(out.status);
}

fn simpleOp(c: *Client, method: []const u8, path: []const u8, extra_headers: []const std_http.Header) DavError!void {
    const url = try buildRequestUrl(c.arena, c.base_url, path);
    var holder = UrlHolder{ .url = url };
    var zero = ZeroSource{ .dummy = 0 };
    var body = std_http.RequestSource{ .state = @ptrCast(*void, &zero), .read_fn = zeroRead };
    var dummy: [1]u8 = undefined;
    var rs = std_http.ResponseSink{ .state = @ptrCast(*void, &dummy), .write_fn = discardWrite };
    var head: std_http.Response = undefined;
    try performRequest(c, method, url, extra_headers, 0, "", "", &body, &rs, &head, &holder);
    try checkSuccessOrMap(head.status);
}

pub fn mkcol(c: *Client, path: []const u8) DavError!void {
    var empty: [1]std_http.Header = undefined;
    return simpleOp(c, "MKCOL", path, empty[0..0]);
}

pub fn delete(c: *Client, path: []const u8, if_match: []const u8) DavError!void {
    var extra: [1]std_http.Header = undefined;
    var nextra: usize = 0;
    if (if_match.len > 0) {
        extra[0] = std_http.Header{ .name = "If-Match", .value = if_match };
        nextra = 1;
    }
    return simpleOp(c, "DELETE", path, extra[0..nextra]);
}

fn copyOrMove(c: *Client, method: []const u8, src_path: []const u8, dst_path: []const u8, overwrite: bool) DavError!void {
    const src_url = try buildRequestUrl(c.arena, c.base_url, src_path);
    const dst_url = try buildRequestUrl(c.arena, c.base_url, dst_path);
    var extra: [2]std_http.Header = undefined;
    extra[0] = std_http.Header{ .name = "Destination", .value = dst_url };
    if (overwrite) {
        extra[1] = std_http.Header{ .name = "Overwrite", .value = "T" };
    } else {
        extra[1] = std_http.Header{ .name = "Overwrite", .value = "F" };
    }
    var holder = UrlHolder{ .url = src_url };
    var zero = ZeroSource{ .dummy = 0 };
    var body = std_http.RequestSource{ .state = @ptrCast(*void, &zero), .read_fn = zeroRead };
    var dummy: [1]u8 = undefined;
    var rs = std_http.ResponseSink{ .state = @ptrCast(*void, &dummy), .write_fn = discardWrite };
    var head: std_http.Response = undefined;
    try performRequest(c, method, src_url, extra[0..2], 0, "", "", &body, &rs, &head, &holder);
    try checkSuccessOrMap(head.status);
}

pub fn move(c: *Client, src_path: []const u8, dst_path: []const u8, overwrite: bool) DavError!void {
    return copyOrMove(c, "MOVE", src_path, dst_path, overwrite);
}

pub fn copy(c: *Client, src_path: []const u8, dst_path: []const u8, overwrite: bool) DavError!void {
    return copyOrMove(c, "COPY", src_path, dst_path, overwrite);
}
