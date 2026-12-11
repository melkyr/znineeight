// std_gemini.zig — Z98 std lib L5: pure Gemini (gemini://) response codec.
//
// Contract (P5-M4D design §6.6): pure codec, caller-provided output buffers,
// fixed arrays, no allocation, no TLS, no sockets, no app state. `sf/src/std.zig`
// is NOT modified (L5 modules are imported by path, not re-exported).
//
//   geminiHeader(src, meta, consumed) ?u16
//       parse `2-digit status + ' ' + meta (<=1024) + CRLF`; the returned status
//       is 10..69 (classes 1x..6x), `meta` receives the meta bytes, and
//       `consumed` is the first body byte. Meta length is `consumed - 5`; the
//       body is `src[consumed..]` and its EOF/truncation is the app's job.
//   geminiLines(src, out) ?usize
//       split a text/gemini body into typed lines (link, preformat, heading,
//       list, quote, text); returns the line count or null when `out` is full.
//   geminiResolveUri(base, ref, out) ?[]const u8
//       resolve `ref` against an absolute `base`, normalize dot segments,
//       percent-encode the path/query, and return the URI in `out`. ASCII hosts
//       only; a raw non-ASCII (IDN) host is rejected in v1.
//   geminiRedirect(status, meta, current, next) ?[]const u8
//       resolve a `3x` redirect target (`meta`) against `current`. The app owns
//       the 5-hop cap and visited-set loop detection.
//
// Every returned slice aliases `out` (or `src` for line text/link slices). No
// function allocates; a too-small output buffer yields null.

pub const GeminiLineKind = enum(u8) { link, preformat, heading, list, quote, text };

pub const GeminiLine = struct {
    kind: GeminiLineKind,
    text: []const u8,
    link: []const u8,
};

const MAX_META: usize = 1024;

fn isDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

fn isAlpha(c: u8) bool {
    if (c >= 'A' and c <= 'Z') return true;
    if (c >= 'a' and c <= 'z') return true;
    return false;
}

fn isHex(c: u8) bool {
    if (c >= '0' and c <= '9') return true;
    if (c >= 'a' and c <= 'f') return true;
    if (c >= 'A' and c <= 'F') return true;
    return false;
}

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn startsWith(s: []const u8, prefix: []const u8) bool {
    if (prefix.len > s.len) return false;
    var i: usize = 0;
    while (i < prefix.len) : (i += 1) {
        if (s[i] != prefix[i]) return false;
    }
    return true;
}

fn findByte(s: []const u8, c: u8) usize {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == c) return i;
    }
    return s.len;
}

fn findSub(s: []const u8, sub: []const u8) usize {
    if (sub.len == 0) return 0;
    if (sub.len > s.len) return s.len;
    var i: usize = 0;
    while (i + sub.len <= s.len) : (i += 1) {
        if (eqBytes(s[i .. i + sub.len], sub)) return i;
    }
    return s.len;
}

// --- response header --------------------------------------------------------

pub fn geminiHeader(src: []const u8, meta: []u8, consumed: *usize) ?u16 {
    consumed.* = 0;
    if (src.len < 5) return null;
    if (!isDigit(src[0]) or !isDigit(src[1])) return null;
    if (src[2] != ' ') return null;
    const cls: u16 = @intCast(u16, src[0] - 48);
    if (cls < 1 or cls > 6) return null;
    const status: u16 = cls * 10 + @intCast(u16, src[1] - 48);

    var i: usize = 3;
    var end: usize = 0;
    var found: bool = false;
    while (i + 1 < src.len) : (i += 1) {
        if (src[i] == '\r' and src[i + 1] == '\n') {
            end = i;
            found = true;
            break;
        }
        if (i - 3 >= MAX_META) return null;
    }
    if (!found) return null;
    const mlen = end - 3;
    if (mlen > MAX_META) return null;
    if (meta.len < mlen) return null;
    var k: usize = 0;
    while (k < mlen) : (k += 1) meta[k] = src[3 + k];
    consumed.* = end + 2;
    return status;
}

// --- URI syntax and percent-encoding ---------------------------------------

const Uri = struct {
    scheme: []const u8,
    authority: []const u8,
    path: []const u8,
    query: []const u8,
    has_query: bool,
};

const Ref = struct {
    has_scheme: bool,
    scheme: []const u8,
    has_authority: bool,
    authority: []const u8,
    path: []const u8,
    has_query: bool,
    query: []const u8,
};

fn validScheme(s: []const u8) bool {
    if (s.len == 0) return false;
    if (!isAlpha(s[0])) return false;
    var i: usize = 1;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (!(isAlpha(c) or isDigit(c) or c == '+' or c == '-' or c == '.')) return false;
    }
    return true;
}

fn parseAbsolute(s: []const u8) ?Uri {
    const sep = findSub(s, "://");
    if (sep >= s.len) return null;
    const scheme = s[0..sep];
    if (!validScheme(scheme)) return null;
    const rest = sep + 3;
    var auth_end = rest;
    while (auth_end < s.len and s[auth_end] != '/' and s[auth_end] != '?' and s[auth_end] != '#') : (auth_end += 1) {}
    if (auth_end == rest) return null;
    const authority = s[rest..auth_end];
    var path_end = auth_end;
    if (path_end < s.len and s[path_end] == '/') {
        while (path_end < s.len and s[path_end] != '?' and s[path_end] != '#') : (path_end += 1) {}
    }
    var path: []const u8 = "/";
    if (auth_end < s.len and s[auth_end] == '/') path = s[auth_end..path_end];
    var has_query: bool = false;
    var query: []const u8 = "";
    if (path_end < s.len and s[path_end] == '?') {
        has_query = true;
        var qe = path_end + 1;
        while (qe < s.len and s[qe] != '#') : (qe += 1) {}
        query = s[path_end + 1 .. qe];
    }
    return Uri{ .scheme = scheme, .authority = authority, .path = path, .query = query, .has_query = has_query };
}

fn parseRef(ref: []const u8) Ref {
    var s = ref;
    const hash = findByte(s, '#');
    if (hash < s.len) s = s[0..hash];

    var has_scheme: bool = false;
    var scheme: []const u8 = "";
    var rest: usize = 0;
    if (s.len > 0 and isAlpha(s[0])) {
        var i: usize = 1;
        while (i < s.len and (isAlpha(s[i]) or isDigit(s[i]) or s[i] == '+' or s[i] == '-' or s[i] == '.')) : (i += 1) {}
        if (i < s.len and s[i] == ':') {
            has_scheme = true;
            scheme = s[0..i];
            rest = i + 1;
        }
    }

    var has_authority: bool = false;
    var authority: []const u8 = "";
    var r = rest;
    if (r + 1 < s.len and s[r] == '/' and s[r + 1] == '/') {
        has_authority = true;
        const a0 = r + 2;
        var a1 = a0;
        while (a1 < s.len and s[a1] != '/' and s[a1] != '?') : (a1 += 1) {}
        authority = s[a0..a1];
        r = a1;
    }

    var q = r;
    while (q < s.len and s[q] != '?') : (q += 1) {}
    const path = s[r..q];
    var has_query: bool = false;
    var query: []const u8 = "";
    if (q < s.len and s[q] == '?') {
        has_query = true;
        query = s[q + 1 ..];
    }
    return Ref{
        .has_scheme = has_scheme,
        .scheme = scheme,
        .has_authority = has_authority,
        .authority = authority,
        .path = path,
        .has_query = has_query,
        .query = query,
    };
}

fn authorityHost(auth: []const u8) []const u8 {
    var start: usize = 0;
    var i: usize = 0;
    while (i < auth.len) : (i += 1) {
        if (auth[i] == '@') start = i + 1;
    }
    if (start < auth.len and auth[start] == '[') {
        var j = start + 1;
        while (j < auth.len and auth[j] != ']') : (j += 1) {}
        if (j < auth.len) j += 1;
        return auth[start..j];
    }
    var end = auth.len;
    i = start;
    while (i < auth.len) : (i += 1) {
        if (auth[i] == ':') {
            end = i;
            break;
        }
    }
    return auth[start..end];
}

fn hostAscii(auth: []const u8) bool {
    const host = authorityHost(auth);
    if (host.len == 0) return false;
    var i: usize = 0;
    while (i < host.len) : (i += 1) {
        if (host[i] >= 128) return false;
    }
    return true;
}

fn isUnreserved(c: u8) bool {
    if (isAlpha(c) or isDigit(c)) return true;
    if (c == '-' or c == '.' or c == '_' or c == '~') return true;
    return false;
}

fn isSubDelim(c: u8) bool {
    if (c == '!' or c == '$' or c == '&' or c == '\'' or c == '(' or c == ')') return true;
    if (c == '*' or c == '+' or c == ',' or c == ';' or c == '=') return true;
    return false;
}

fn isPathByte(c: u8) bool {
    if (isUnreserved(c) or isSubDelim(c)) return true;
    if (c == ':' or c == '@' or c == '/') return true;
    return false;
}

fn isQueryByte(c: u8) bool {
    if (isUnreserved(c) or isSubDelim(c)) return true;
    if (c == ':' or c == '@' or c == '/' or c == '?') return true;
    return false;
}

fn hexUpper(v: u8) u8 {
    if (v < 10) return v + 48;
    return v - 10 + 65;
}

fn writeByte(out: []u8, pos: *usize, c: u8) bool {
    if (pos.* >= out.len) return false;
    out[pos.*] = c;
    pos.* += 1;
    return true;
}

fn writeSub(out: []u8, pos: *usize, s: []const u8) bool {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (!writeByte(out, pos, s[i])) return false;
    }
    return true;
}

fn writeEncoded(out: []u8, pos: *usize, s: []const u8, query: bool) bool {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        var allowed: bool = false;
        if (query) {
            allowed = isQueryByte(c);
        } else {
            allowed = isPathByte(c);
        }
        if (c == '%' and i + 2 < s.len and isHex(s[i + 1]) and isHex(s[i + 2])) {
            if (pos.* + 3 > out.len) return false;
            out[pos.*] = '%';
            out[pos.* + 1] = s[i + 1];
            out[pos.* + 2] = s[i + 2];
            pos.* += 3;
            i += 2;
        } else if (allowed) {
            if (!writeByte(out, pos, c)) return false;
        } else {
            if (pos.* + 3 > out.len) return false;
            out[pos.*] = '%';
            out[pos.* + 1] = hexUpper(c >> 4);
            out[pos.* + 2] = hexUpper(c & 15);
            pos.* += 3;
        }
    }
    return true;
}

fn appendSegment(out: []u8, pos: *usize, start: usize, seg: []const u8) bool {
    if (seg.len == 0 or eqBytes(seg, ".")) return true;
    if (eqBytes(seg, "..")) {
        if (pos.* > start + 1) {
            var k = pos.* - 1;
            while (k > start + 1 and out[k - 1] != '/') : (k -= 1) {}
            pos.* = k;
        }
        return true;
    }
    if (pos.* > start + 1 and out[pos.* - 1] != '/') {
        if (!writeByte(out, pos, '/')) return false;
    }
    return writeEncoded(out, pos, seg, false);
}

fn processSegments(out: []u8, pos: *usize, start: usize, s: []const u8) bool {
    var i: usize = 0;
    while (i < s.len) {
        while (i < s.len and s[i] == '/') : (i += 1) {}
        if (i >= s.len) break;
        var j = i;
        while (j < s.len and s[j] != '/') : (j += 1) {}
        if (!appendSegment(out, pos, start, s[i..j])) return false;
        i = j;
    }
    return true;
}

fn dirOf(p: []const u8) []const u8 {
    var i = p.len;
    while (i > 0) : (i -= 1) {
        if (p[i - 1] == '/') return p[0..i];
    }
    return p[0..0];
}

fn trailingSlash(p: []const u8) bool {
    if (p.len == 0) return false;
    if (p[p.len - 1] == '/') return true;
    var i = p.len;
    while (i > 0 and p[i - 1] != '/') : (i -= 1) {}
    const seg = p[i..];
    if (eqBytes(seg, ".") or eqBytes(seg, "..")) return true;
    return false;
}

fn writePath(out: []u8, pos: *usize, base_dir: []const u8, rel: []const u8) bool {
    const start = pos.*;
    if (!writeByte(out, pos, '/')) return false;
    if (!processSegments(out, pos, start, base_dir)) return false;
    if (!processSegments(out, pos, start, rel)) return false;
    if (trailingSlash(rel) and pos.* > start and out[pos.* - 1] != '/') {
        if (!writeByte(out, pos, '/')) return false;
    }
    return true;
}

pub fn geminiResolveUri(base: []const u8, ref: []const u8, out: []u8) ?[]const u8 {
    const b = parseAbsolute(base) orelse return null;
    if (!hostAscii(b.authority)) return null;

    const r = parseRef(ref);
    var scheme: []const u8 = b.scheme;
    var authority: []const u8 = b.authority;
    var use_base_dir: bool = false;
    var path: []const u8 = "";
    var has_query: bool = false;
    var query: []const u8 = "";

    if (r.has_scheme) {
        if (!r.has_authority) return null;
        scheme = r.scheme;
        authority = r.authority;
        path = r.path;
        has_query = r.has_query;
        query = r.query;
    } else if (r.has_authority) {
        authority = r.authority;
        path = r.path;
        has_query = r.has_query;
        query = r.query;
    } else if (r.path.len == 0) {
        path = b.path;
        if (r.has_query) {
            has_query = true;
            query = r.query;
        } else {
            has_query = b.has_query;
            query = b.query;
        }
    } else {
        if (r.path[0] == '/') {
            path = r.path;
        } else {
            use_base_dir = true;
        }
        has_query = r.has_query;
        query = r.query;
    }

    if (!hostAscii(authority)) return null;

    var pos: usize = 0;
    if (!writeSub(out, &pos, scheme)) return null;
    if (!writeSub(out, &pos, "://")) return null;
    if (!writeSub(out, &pos, authority)) return null;
    if (use_base_dir) {
        if (!writePath(out, &pos, dirOf(b.path), r.path)) return null;
    } else {
        if (!writePath(out, &pos, "", path)) return null;
    }
    if (has_query and query.len > 0) {
        if (!writeByte(out, &pos, '?')) return null;
        if (!writeEncoded(out, &pos, query, true)) return null;
    }
    return out[0..pos];
}

pub fn geminiRedirect(status: u16, meta: []const u8, current: []const u8, next: []u8) ?[]const u8 {
    if (status < 30 or status > 39) return null;
    if (meta.len == 0) return null;
    return geminiResolveUri(current, meta, next);
}

// --- text/gemini line codec -------------------------------------------------

fn trimTrailingSpace(s: []const u8) []const u8 {
    var e = s.len;
    while (e > 0 and (s[e - 1] == ' ' or s[e - 1] == '\t')) : (e -= 1) {}
    return s[0..e];
}

fn isPreformatToggle(line: []const u8) bool {
    return startsWith(line, "```");
}

fn classifyLine(line: []const u8) GeminiLine {
    if (startsWith(line, "=>")) {
        var i: usize = 2;
        while (i < line.len and (line[i] == ' ' or line[i] == '\t')) : (i += 1) {}
        var j = i;
        while (j < line.len and line[j] != ' ' and line[j] != '\t') : (j += 1) {}
        const uri = line[i..j];
        var k = j;
        while (k < line.len and (line[k] == ' ' or line[k] == '\t')) : (k += 1) {}
        const label = trimTrailingSpace(line[k..]);
        return GeminiLine{ .kind = .link, .text = label, .link = uri };
    }
    if (line.len > 0 and line[0] == '*') {
        if (line.len == 1) {
            return GeminiLine{ .kind = .list, .text = "", .link = "" };
        }
        if (line[1] == ' ') {
            return GeminiLine{ .kind = .list, .text = line[2..], .link = "" };
        }
    }
    if (line.len > 0 and line[0] == '>') {
        if (line.len > 1 and line[1] == ' ') {
            return GeminiLine{ .kind = .quote, .text = line[2..], .link = "" };
        }
        if (line.len > 1) {
            return GeminiLine{ .kind = .quote, .text = line[1..], .link = "" };
        }
        return GeminiLine{ .kind = .quote, .text = "", .link = "" };
    }
    if (line.len > 0 and line[0] == '#') {
        var i: usize = 0;
        while (i < line.len and line[i] == '#') : (i += 1) {}
        if (i < line.len and line[i] == ' ') i += 1;
        return GeminiLine{ .kind = .heading, .text = line[i..], .link = "" };
    }
    return GeminiLine{ .kind = .text, .text = line, .link = "" };
}

pub fn geminiLines(src: []const u8, out: []GeminiLine) ?usize {
    var n: usize = 0;
    var pre: bool = false;
    var pos: usize = 0;
    while (pos < src.len) {
        var end = pos;
        while (end < src.len and src[end] != '\n') : (end += 1) {}
        var line = src[pos..end];
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        if (isPreformatToggle(line)) {
            pre = !pre;
        } else if (pre) {
            if (n >= out.len) return null;
            out[n] = GeminiLine{ .kind = .preformat, .text = line, .link = "" };
            n += 1;
        } else {
            if (n >= out.len) return null;
            out[n] = classifyLine(line);
            n += 1;
        }
        if (end >= src.len) break;
        pos = end + 1;
    }
    return n;
}
