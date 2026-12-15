// httpgit.zig -- z9git smart HTTP (v0) clone with streaming pack download.
//
// Flow: GET <repo>/info/refs?service=git-upload-pack (ref discovery +
// capabilities), POST <repo>/git-upload-pack with one `want <sha>` per
// advertised ref plus `done`, stream the de-chunked response through
// std_http.httpPostStreamOver, split the leading ACK/NAK pkt-lines from the
// raw PACK body, hash/write the pack on the flow, verify its 20-byte trailer,
// synthesize the .idx with pack.idxSynthesize, install refs/HEAD, and check
// the HEAD tree out into the worktree.
//
// Transport: http:// is std_net TCP; https:// is std_net TCP + std_tls with a
// std_x509.TrustStore. The TLS glue is local to this app (same recipe as
// examples/z98/demo/tls_demo). The trust store defaults to ca_store.bin in the
// CWD, then next to the executable, then the repo tree path
// examples/z98/demo/tls_demo/ca_store.bin. There is deliberately no --ca flag.
//
// Pacing: --max-down is KB/s in the CLI; main converts it to bytes/s here.
// The sink sleeps when the bytes downloaded so far are ahead of
// bytes/rate (z9torr-style). 0 disables pacing.
//
// No sideband, no multi_ack, no thin packs. Z98 subset only; direct imports.

const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const http = @import("std_http.zig");
const time = @import("std_time.zig");
const pkt = @import("pkt.zig");
const pack_mod = @import("pack.zig");
const packhash = @import("packhash.zig");
const repo = @import("repo.zig");
const state_mod = @import("state.zig");
const checkout_mod = @import("checkout.zig");
const transport = @import("transport.zig");

const CONNECT_TIMEOUT_MS: u32 = 15000;
const IO_TIMEOUT_MS: u32 = 15000;

const KIND_IO: u8 = 1;
const KIND_PROTOCOL: u8 = 2;
const KIND_DISK_FULL: u8 = 3;

const DISK_GUARD_BYTES: u64 = 4 * 1024 * 1024;
const MAX_ATTEMPTS: usize = 4;

pub const OpenError = error{ Transport, OutOfMemory };

pub const TransportFactory = http.TransportFactory;

const Scheme = enum { http, https };

const UrlParts = struct {
    scheme: Scheme,
    host: []const u8,
    port: u16,
    base_url: []const u8,
};

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn startsWith(s: []const u8, prefix: []const u8) bool {
    if (s.len < prefix.len) return false;
    var i: usize = 0;
    while (i < prefix.len) : (i += 1) {
        if (s[i] != prefix[i]) return false;
    }
    return true;
}

fn endsWith(s: []const u8, suffix: []const u8) bool {
    if (s.len < suffix.len) return false;
    var i: usize = 0;
    while (i < suffix.len) : (i += 1) {
        if (s[s.len - suffix.len + i] != suffix[i]) return false;
    }
    return true;
}

fn findFrom(hay: []const u8, needle: []const u8, from: usize) usize {
    if (needle.len == 0) return from;
    if (from > hay.len) return hay.len;
    var i: usize = from;
    while (i + needle.len <= hay.len) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len) : (j += 1) {
            if (hay[i + j] != needle[j]) break;
        }
        if (j == needle.len) return i;
    }
    return hay.len;
}

fn findByte(hay: []const u8, needle: u8, from: usize) usize {
    if (from > hay.len) return hay.len;
    var i: usize = from;
    while (i < hay.len) : (i += 1) {
        if (hay[i] == needle) return i;
    }
    return hay.len;
}

fn hexVal(c: u8) i32 {
    if (c >= '0' and c <= '9') return @intCast(i32, c - '0');
    if (c >= 'a' and c <= 'f') return @intCast(i32, c - 'a') + 10;
    if (c >= 'A' and c <= 'F') return @intCast(i32, c - 'A') + 10;
    return -1;
}

fn hexOut(out: []u8, v: u8) void {
    const hi = v >> 4;
    const lo = v & 0x0f;
    out[0] = if (hi < 10) '0' + hi else 'a' + (hi - 10);
    out[1] = if (lo < 10) '0' + lo else 'a' + (lo - 10);
}

fn hexId(id: [20]u8, out: []u8) void {
    var i: usize = 0;
    while (i < 20) : (i += 1) {
        hexOut(out[i * 2 .. i * 2 + 2], id[i]);
    }
}

fn parseId(s: []const u8, out: *[20]u8) bool {
    if (s.len != 40) return false;
    var id: [20]u8 = undefined;
    var i: usize = 0;
    while (i < 20) : (i += 1) {
        const hi = hexVal(s[i * 2]);
        const lo = hexVal(s[i * 2 + 1]);
        if (hi < 0 or lo < 0) return false;
        id[i] = @intCast(u8, hi * 16 + lo);
    }
    i = 0;
    while (i < 20) : (i += 1) out[i] = id[i];
    return true;
}

fn idEql(a: [20]u8, b: [20]u8) bool {
    var i: usize = 0;
    while (i < 20) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn parsePort(s: []const u8) ?u16 {
    if (s.len == 0) return null;
    var v: u32 = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c < '0' or c > '9') return null;
        v = v * 10 + @intCast(u32, c - '0');
        if (v > 65535) return null;
    }
    if (v == 0) return null;
    return @intCast(u16, v);
}

fn parseUrl(url: []const u8) OpenError!UrlParts {
    const sep = findFrom(url, "://", 0);
    if (sep >= url.len) return error.Transport;
    const scheme_s = url[0..sep];
    var scheme: Scheme = .http;
    var default_port: u16 = 80;
    if (eq(scheme_s, "http")) {
        scheme = .http;
        default_port = 80;
    } else if (eq(scheme_s, "https")) {
        scheme = .https;
        default_port = 443;
    } else {
        return error.Transport;
    }
    const auth_start = sep + 3;
    var auth_end = auth_start;
    while (auth_end < url.len and url[auth_end] != '/' and url[auth_end] != '?') : (auth_end += 1) {}
    if (auth_end == auth_start) return error.Transport;
    const authority = url[auth_start..auth_end];
    var host = authority;
    var port = default_port;
    const colon = findByte(authority, ':', 0);
    if (colon < authority.len) {
        host = authority[0..colon];
        port = parsePort(authority[colon + 1 ..]) orelse return error.Transport;
    }
    if (host.len == 0) return error.Transport;

    var path_end = url.len;
    const qs = findByte(url, '?', auth_end);
    if (qs < path_end) path_end = qs;
    var base_end = path_end;
    while (base_end > auth_start and url[base_end - 1] == '/') base_end -= 1;
    return UrlParts{ .scheme = scheme, .host = host, .port = port, .base_url = url[0..base_end] };
}

fn joinUrl(arena: *arena_mod.Arena, a: []const u8, b: []const u8) OpenError![]u8 {
    const n = a.len + b.len;
    const raw = arena_mod.alloc(arena, n) catch return error.OutOfMemory;
    var i: usize = 0;
    while (i < a.len) : (i += 1) raw[i] = a[i];
    i = 0;
    while (i < b.len) : (i += 1) raw[a.len + i] = b[i];
    return raw[0..n];
}



// --- streaming pack sink ----------------------------------------------------

const Phase = enum { len, payload, pack };

const PackSink = struct {
    file: file_mod.File,
    hash: packhash.PackHash,
    phase: Phase,
    len_buf: [4]u8,
    len_pos: usize,
    pkt_remain: usize,
    pkt_total: usize,
    pkt_head: [64]u8,
    pkt_head_len: usize,
    pack_started: bool,
    pack_bytes: u64,
    max_down_bps: u32,
    pace_start: u64,
    fail_kind: u8,
    head: *http.Response,
    dest_git: []const u8,
    preflight_done: bool,
    have_cl: u64,
    pack_count: u64,
    guard_next: u64,
    pack_hdr: [12]u8,
    pack_hdr_len: usize,
    arena: *arena_mod.Arena,
    shallow_raw: []u8,
    shallow_count: usize,
    shallow_cap: usize,
    shallow_complete: bool,

};


fn sinkFail(s: *PackSink, kind: u8) http.HttpError {
    s.fail_kind = kind;
    return error.BadResponse;
}

fn writeFileAll(f: *file_mod.File, data: []const u8) bool {
    var off: usize = 0;
    while (off < data.len) {
        const n = file_mod.write(f, data[off..]) catch return false;
        if (n == 0) return false;
        off += n;
    }
    return true;
}

fn guardDownloadSpace(s: *PackSink) http.HttpError!void {
    if (s.guard_next == 0 or s.pack_bytes < s.guard_next) return;
    const est = if (s.have_cl > 0) s.have_cl else s.pack_bytes;
    repo.diskPreflightEstimate(s.dest_git, est, s.pack_count) catch return sinkFail(s, KIND_DISK_FULL);
    if (s.pack_bytes > 0xFFFFFFFFFFFFFFFF - DISK_GUARD_BYTES) {
        s.guard_next = 0xFFFFFFFFFFFFFFFF;
    } else {
        s.guard_next = s.pack_bytes + DISK_GUARD_BYTES;
    }
}

fn packWriteBytes(s: *PackSink, data: []const u8) http.HttpError!void {
    if (!writeFileAll(&s.file, data)) return sinkFail(s, KIND_IO);
    packhash.packHashFeed(&s.hash, data);
    s.pack_started = true;
    s.pack_bytes += @intCast(u64, data.len);
    try guardDownloadSpace(s);
    if (s.max_down_bps != 0) {
        if (s.pace_start == 0) s.pace_start = time.highRes();
        const target_ms: u64 = s.pack_bytes * 1000 / @intCast(u64, s.max_down_bps);
        const now = time.highRes();
        const freq = time.highResFreq();
        var elapsed_ms: u64 = 0;
        if (freq != 0) elapsed_ms = (now - s.pace_start) * 1000 / freq;
        if (elapsed_ms < target_ms) {
            var diff = target_ms - elapsed_ms;
            if (diff > 600000) diff = 600000;
            time.sleepMs(@intCast(u32, diff));
        }
    }
}


fn packDecorate(s: *PackSink, data: []const u8) http.HttpError!void {
    if (!s.preflight_done) {
        if (s.have_cl == 0) s.have_cl = headerU64(s.head, "Content-Length");
        // Always read the 12-byte PACK header first so the preflight gets the
        // object count even when Content-Length is present; it selects the
        // idx/temp/worktree estimate. Nothing is written before this check.
        const need = 12 - s.pack_hdr_len;
        var take = data.len;
        if (take > need) take = need;
        var i: usize = 0;
        while (i < take) : (i += 1) s.pack_hdr[s.pack_hdr_len + i] = data[i];
        s.pack_hdr_len += take;
        if (s.pack_hdr_len < 12) return;
        const count = packCount(s.pack_hdr[0..]);
        repo.diskPreflightEstimate(s.dest_git, s.have_cl, count) catch return sinkFail(s, KIND_DISK_FULL);
        s.pack_count = count;
        s.guard_next = s.pack_bytes + DISK_GUARD_BYTES;
        s.preflight_done = true;
        try packWriteBytes(s, s.pack_hdr[0..12]);
        if (take < data.len) try packWriteBytes(s, data[take..]);
        return;
    }
    try packWriteBytes(s, data);
}

fn shallowAdd(s: *PackSink, id: [20]u8) http.HttpError!void {
    var i: usize = 0;
    while (i < s.shallow_count) : (i += 1) {
        var same = true;
        var k: usize = 0;
        while (k < 20) : (k += 1) {
            if (s.shallow_raw[i * 20 + k] != id[k]) {
                same = false;
                break;
            }
        }
        if (same) return;
    }
    if (s.shallow_count == s.shallow_cap) {
        var ncap = s.shallow_cap * 2;
        if (ncap == 0) ncap = 64;
        const raw = arena_mod.alloc(s.arena, ncap * 20) catch return error.OutOfMemory;
        var j: usize = 0;
        while (j < s.shallow_count * 20) : (j += 1) raw[j] = s.shallow_raw[j];
        s.shallow_raw = raw[0 .. ncap * 20];
        s.shallow_cap = ncap;
    }
    var k: usize = 0;
    while (k < 20) : (k += 1) s.shallow_raw[s.shallow_count * 20 + k] = id[k];
    s.shallow_count += 1;
}


fn shallowRemove(s: *PackSink, id: [20]u8) void {
    var i: usize = 0;
    while (i < s.shallow_count) : (i += 1) {
        var same = true;
        var k: usize = 0;
        while (k < 20) : (k += 1) {
            if (s.shallow_raw[i * 20 + k] != id[k]) {
                same = false;
                break;
            }
        }
        if (same) {
            var j: usize = i;
            while (j + 1 < s.shallow_count) : (j += 1) {
                var m: usize = 0;
                while (m < 20) : (m += 1) {
                    s.shallow_raw[j * 20 + m] = s.shallow_raw[(j + 1) * 20 + m];
                }
            }
            s.shallow_count -= 1;
            return;
        }
    }
}

fn pktPayloadDone(s: *PackSink) http.HttpError!void {
    const plen = s.pkt_total - 4;
    const hlen = s.pkt_head_len;
    var is_nak = false;
    var is_ack = false;
    var is_err = false;
    if (plen == 4 and hlen == 4) {
        if (s.pkt_head[0] == 'N' and s.pkt_head[1] == 'A' and s.pkt_head[2] == 'K' and s.pkt_head[3] == '\n') is_nak = true;
    }
    if (hlen >= 4) {
        if (s.pkt_head[0] == 'A' and s.pkt_head[1] == 'C' and s.pkt_head[2] == 'K' and s.pkt_head[3] == ' ') is_ack = true;
        if (s.pkt_head[0] == 'E' and s.pkt_head[1] == 'R' and s.pkt_head[2] == 'R' and s.pkt_head[3] == ' ') is_err = true;
    }
    if (is_err) return sinkFail(s, KIND_PROTOCOL);
    if (hlen >= 48 and startsWith(s.pkt_head[0..hlen], "shallow ")) {
        var id: [20]u8 = undefined;
        if (parseId(s.pkt_head[8..48], &id)) try shallowAdd(s, id);

        s.phase = .len;
        return;
    }
    if (hlen >= 50 and startsWith(s.pkt_head[0..hlen], "unshallow ")) {
        var id: [20]u8 = undefined;
        if (parseId(s.pkt_head[10..50], &id)) shallowRemove(s, id);
        s.phase = .len;
        return;
    }

    if (is_nak or is_ack) {
        s.shallow_complete = true;
        s.phase = .pack;
        return;
    }
    return sinkFail(s, KIND_PROTOCOL);
}

fn packSinkWrite(state: *void, data: []const u8) http.HttpError!void {
    var s: *PackSink = @ptrCast(*PackSink, state);
    if (s.head.status >= 300 and s.head.status <= 399) return;
    var off: usize = 0;

    while (off < data.len) {
        switch (s.phase) {
            .pack => {
                try packDecorate(s, data[off..]);
                return;
            },
            .len => {
                const want = 4 - s.len_pos;
                var take = data.len - off;
                if (take > want) take = want;
                var i: usize = 0;
                while (i < take) : (i += 1) s.len_buf[s.len_pos + i] = data[off + i];
                s.len_pos += take;
                off += take;
                if (s.len_pos == 4) {
                    s.len_pos = 0;
                    const v = pkt.parseLen(s.len_buf[0..4]) catch return sinkFail(s, KIND_PROTOCOL);
                    if (v == 0 or v == 1 or v == 2) {
                        continue;
                    }
                    if (v < 4) return sinkFail(s, KIND_PROTOCOL);
                    s.pkt_total = @intCast(usize, v);
                    s.pkt_remain = s.pkt_total - 4;
                    s.pkt_head_len = 0;
                    s.phase = .payload;
                }
            },
            .payload => {
                var take = data.len - off;
                if (take > s.pkt_remain) take = s.pkt_remain;
                var i: usize = 0;
                while (i < take) : (i += 1) {
                    if (s.pkt_head_len < s.pkt_head.len) {
                        s.pkt_head[s.pkt_head_len] = data[off + i];
                        s.pkt_head_len += 1;
                    }
                }
                s.pkt_remain -= take;
                off += take;
                if (s.pkt_remain == 0) {
                    try pktPayloadDone(s);
                }
            },
            else => return sinkFail(s, KIND_PROTOCOL),
        }
    }
}

fn trailerOrder(s: *PackSink, out: *[20]u8) void {
    var i: usize = 0;
    while (i < 20) : (i += 1) out[i] = s.hash.tail[(s.hash.tail_pos + i) % 20];
}

fn removeIfExists(path: []const u8) void {
    file_mod.remove(path) catch {};
}

fn openTransport(factory: *const TransportFactory, url: []const u8) repo.GitError!http.HttpTransport {
    const t = factory.open_fn(factory.state, url) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.Transport;
    };
    return t;
}

fn headerNameEq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        var ca = a[i];
        var cb = b[i];
        if (ca >= 'A' and ca <= 'Z') ca = ca + 32;
        if (cb >= 'A' and cb <= 'Z') cb = cb + 32;
        if (ca != cb) return false;
    }
    return true;
}

fn headerU64(head: *http.Response, name: []const u8) u64 {
    var i: usize = 0;
    while (i < head.headers.len) : (i += 1) {
        if (headerNameEq(head.headers[i].name, name)) {
            const v = head.headers[i].value;
            var n: u64 = 0;
            var any = false;
            var k: usize = 0;
            while (k < v.len) : (k += 1) {
                const c = v[k];
                if (c == ' ' or c == '\t') continue;
                if (c < '0' or c > '9') return 0;
                const d: u64 = @intCast(u64, c - '0');
                if (n > (0xFFFFFFFFFFFFFFFF - d) / 10) return 0;
                n = n * 10 + d;
                any = true;
            }
            if (any) return n;
            return 0;
        }
    }
    return 0;
}

fn packCount(hdr: []const u8) u64 {
    var c: u64 = @intCast(u64, hdr[8]);
    c = (c << 8) | @intCast(u64, hdr[9]);
    c = (c << 8) | @intCast(u64, hdr[10]);
    c = (c << 8) | @intCast(u64, hdr[11]);
    return c;
}


fn headerString(head: *http.Response, name: []const u8) []const u8 {
    var i: usize = 0;
    while (i < head.headers.len) : (i += 1) {
        if (headerNameEq(head.headers[i].name, name)) return head.headers[i].value;
    }
    return "";
}

fn resolveLocation(arena: *arena_mod.Arena, base: []const u8, loc: []const u8) ![]u8 {
    if (startsWith(loc, "http://") or startsWith(loc, "https://")) {
        return joinUrl(arena, loc, "") catch return error.OutOfMemory;
    }
    const sep = findFrom(base, "://", 0);
    if (sep >= base.len) return error.Transport;
    var auth_end = sep + 3;
    while (auth_end < base.len and base[auth_end] != '/' and base[auth_end] != '?') : (auth_end += 1) {}
    const origin = base[0..auth_end];
    if (loc.len > 0 and loc[0] == '/') {
        return joinUrl(arena, origin, loc) catch return error.OutOfMemory;
    }
    var cut = base.len;
    while (cut > auth_end and base[cut - 1] != '/') cut -= 1;

    var prefix: []const u8 = base[0..cut];
    if (cut == base.len) {
        prefix = joinUrl(arena, base, "/") catch return error.OutOfMemory;
    }
    return joinUrl(arena, prefix, loc) catch return error.OutOfMemory;
}

fn normalizeUrl(arena: *arena_mod.Arena, url: []const u8) repo.GitError![]const u8 {
    const parts = parseUrl(url) catch return error.Transport;
    var base = parts.base_url;
    const is_code_host = eq(parts.host, "github.com") or eq(parts.host, "gitlab.com");
    if (is_code_host and !endsWith(base, ".git")) {
        return joinUrl(arena, base, ".git") catch return error.OutOfMemory;
    }
    return base;
}

fn httpGetFollow(arena: *arena_mod.Arena, factory: *const TransportFactory, url0: []const u8, out: *http.Response) repo.GitError!void {
    var url = url0;
    var tries: usize = 0;
    while (tries < 6) : (tries += 1) {
        var t = try openTransport(factory, url);
        http.httpGetOver(arena, &t, url, out) catch |e| {
            if (e == error.OutOfMemory) return error.OutOfMemory;
            if (e == error.BadResponse) return error.Protocol;
            if (e == error.BadHeader) return error.Protocol;
            if (e == error.TooLarge) return error.Protocol;
            return error.Transport;
        };
        if (out.status == 301 or out.status == 302 or out.status == 303 or out.status == 307) {
            const loc = headerString(out, "location");
            if (loc.len == 0) return error.Protocol;
            url = resolveLocation(arena, url, loc) catch return error.OutOfMemory;
            continue;
        }
        return;
    }
    return error.Transport;
}

fn installPack(arena: *arena_mod.Arena, dest_git: []const u8, tmp_pack: []const u8, tmp_idx: []const u8, id: [20]u8) repo.GitError!void {
    pack_mod.setTempDir(dest_git);
    pack_mod.idxSynthesize(arena, tmp_pack, tmp_idx) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        if (e == error.WriteFailed) return error.DiskFull;
        if (e == error.OpenFailed) return error.Io;
        if (e == error.ReadFailed) return error.Io;
        return error.ObjectStore;
    };
    var hexbuf: [40]u8 = undefined;
    hexId(id, hexbuf[0..40]);
    const pack_dir = joinUrl(arena, dest_git, "/objects/pack/pack-") catch return error.OutOfMemory;
    const stem = joinUrl(arena, pack_dir, hexbuf[0..40]) catch return error.OutOfMemory;
    const final_pack = joinUrl(arena, stem, ".pack") catch return error.OutOfMemory;
    const final_idx = joinUrl(arena, stem, ".idx") catch return error.OutOfMemory;
    if (file_mod.exists(final_pack)) file_mod.remove(final_pack) catch return error.Io;
    if (file_mod.exists(final_idx)) file_mod.remove(final_idx) catch return error.Io;
    file_mod.rename(tmp_pack, final_pack) catch {
        removeIfExists(final_idx);
        return error.Io;
    };
    file_mod.rename(tmp_idx, final_idx) catch {
        removeIfExists(final_pack);
        removeIfExists(final_idx);
        return error.Io;
    };
}


const Attempt = struct {
    complete: bool,
    id: [20]u8,
    pack_bytes: u64,
    shallow_raw: []u8,
    shallow_count: usize,
    shallow_complete: bool,
    status: u16,
    fail_kind: u8,
    transport: bool,
    redirect: []const u8,
};

fn postPack(arena: *arena_mod.Arena, factory: *const TransportFactory, post_url: []const u8, req_body: []const u8, max_down_bps: u32, dest_git: []const u8, tmp_path: []const u8, tmp_idx: []const u8, out: *Attempt) repo.GitError!void {
    out.complete = false;
    out.pack_bytes = 0;
    out.status = 0;
    out.fail_kind = 0;
    out.transport = false;
    out.redirect = "";
    out.shallow_count = 0;
    out.shallow_complete = false;
    const empty_shallow = arena_mod.alloc(arena, 0) catch return error.OutOfMemory;
    out.shallow_raw = empty_shallow[0..0];

    var i: usize = 0;
    while (i < 20) : (i += 1) out.id[i] = 0;
    removeIfExists(tmp_path);
    removeIfExists(tmp_idx);
    const pack_file = file_mod.open(arena, tmp_path, file_mod.Mode.Write) catch return error.Io;

    var no_headers: [1]http.Header = undefined;
    var no_body: [1]u8 = undefined;
    var head = http.Response{ .status = 0, .headers = no_headers[0..0], .body = no_body[0..0] };
    var ps: PackSink = undefined;
    ps.file = pack_file;
    ps.hash = packhash.packHashInit();
    ps.phase = .len;
    ps.len_pos = 0;
    ps.pkt_remain = 0;
    ps.pkt_total = 0;
    ps.pkt_head_len = 0;
    ps.pack_started = false;
    ps.pack_bytes = 0;
    ps.max_down_bps = max_down_bps;
    ps.pace_start = 0;
    ps.fail_kind = 0;
    ps.head = &head;
    ps.dest_git = dest_git;
    ps.preflight_done = false;
    ps.have_cl = 0;
    ps.pack_hdr_len = 0;
    ps.pack_count = 0;
    ps.guard_next = 0;
    ps.arena = arena;
    ps.shallow_raw = empty_shallow[0..0];
    ps.shallow_count = 0;
    ps.shallow_cap = 0;
    ps.shallow_complete = false;
    var sink = http.ResponseSink{
        .state = @ptrCast(*void, &ps),
        .write_fn = packSinkWrite,
    };
    var post_t = openTransport(factory, post_url) catch {
        file_mod.close(&ps.file);
        out.transport = true;
        return;
    };
    http.httpPostStreamOver(arena, &post_t, post_url, req_body, "application/x-git-upload-pack-request", "application/x-git-upload-pack-result", &sink, &head) catch |e| {
        if (e == error.OutOfMemory) {
            file_mod.close(&ps.file);
            return error.OutOfMemory;
        }
        out.fail_kind = ps.fail_kind;
        if (ps.fail_kind == 0) out.transport = true;
    };
    file_mod.close(&ps.file);

    out.status = head.status;
    out.pack_bytes = ps.pack_bytes;
    out.fail_kind = ps.fail_kind;
    out.shallow_complete = ps.shallow_complete;
    const sc = ps.shallow_count;
    const sraw = arena_mod.alloc(arena, if (sc == 0) 0 else sc * 20) catch return error.OutOfMemory;
    i = 0;
    while (i < sc * 20) : (i += 1) sraw[i] = ps.shallow_raw[i];
    out.shallow_raw = sraw[0 .. sc * 20];
    out.shallow_count = sc;

    if (head.status == 301 or head.status == 302 or head.status == 303 or head.status == 307) {
        out.redirect = headerString(&head, "location");
        return;
    }
    if (head.status != 200) return;
    if (!ps.pack_started) return;

    var digest: [20]u8 = undefined;
    if (!packhash.packHashFinal(&ps.hash, &digest)) return;
    var trailer: [20]u8 = undefined;
    trailerOrder(&ps, &trailer);
    if (!idEql(digest, trailer)) return;
    out.complete = true;
    i = 0;
    while (i < 20) : (i += 1) out.id[i] = trailer[i];
}

fn tryPrefix(arena: *arena_mod.Arena, dest_git: []const u8, tmp_path: []const u8, s: *state_mod.State) bool {
    const tmp_pack = joinUrl(arena, dest_git, "/objects/pack/tmp_prefix.pack") catch return false;
    const tmp_idx = joinUrl(arena, dest_git, "/objects/pack/tmp_prefix.idx") catch return false;
    removeIfExists(tmp_pack);
    removeIfExists(tmp_idx);
    pack_mod.setTempDir(dest_git);
    var info: pack_mod.PrefixInfo = undefined;
    pack_mod.prefixFinalize(arena, tmp_path, tmp_pack, tmp_idx, &info) catch {

        removeIfExists(tmp_pack);
        removeIfExists(tmp_idx);
        removeIfExists(tmp_path);
        return false;
    };

    installPack(arena, dest_git, tmp_pack, tmp_idx, info.id) catch {
        removeIfExists(tmp_pack);
        removeIfExists(tmp_idx);
        removeIfExists(tmp_path);
        return false;
    };
    removeIfExists(tmp_pack);
    removeIfExists(tmp_idx);
    removeIfExists(tmp_path);
    state_mod.stateAddPack(s, info.id);
    s.has_prefix = true;
    s.prefix_recorded = true;

    var pk: usize = 0;
    while (pk < 20) : (pk += 1) s.prefix_id[pk] = info.id[pk];

    s.prefix_bytes = info.body_bytes;
    s.prefix_entries = info.entries;
    return true;
}

const WantOpts = struct {
    post_url: []const u8,
    dest_git: []const u8,
    max_down_bps: u32,
    depth: u32,
    deepen_relative: bool,
    partial: bool,
    shallow_raw: []const u8,
    shallow_count: usize,
};

const DownloadResult = struct {
    shallow_raw: []u8,
    shallow_count: usize,
};

fn downloadWanted(arena: *arena_mod.Arena, factory: *const TransportFactory, disc: *const state_mod.Discovery, opts: *WantOpts, s: *state_mod.State) repo.GitError!DownloadResult {
    var want_raw: []u8 = undefined;
    var want_count: usize = 0;
    try state_mod.collectWanted(arena, disc.refs, &want_raw, &want_count);
    const tmp_path = joinUrl(arena, opts.dest_git, "/objects/pack/tmp_http_pack.pack") catch return error.OutOfMemory;
    const tmp_idx = joinUrl(arena, opts.dest_git, "/objects/pack/tmp_http_pack.idx") catch return error.OutOfMemory;
    var attempts: usize = 0;
    while (attempts < MAX_ATTEMPTS) : (attempts += 1) {
        const req = try state_mod.buildRequestEx(arena, want_raw, want_count, s.have_raw, s.have_count, opts.depth, opts.deepen_relative, opts.shallow_raw, opts.shallow_count, opts.partial);
        var at: Attempt = undefined;
        try postPack(arena, factory, opts.post_url, req, opts.max_down_bps, opts.dest_git, tmp_path, tmp_idx, &at);


        if (at.redirect.len != 0) {
            opts.post_url = resolveLocation(arena, opts.post_url, at.redirect) catch return error.OutOfMemory;
            removeIfExists(tmp_path);
            removeIfExists(tmp_idx);
            continue;
        }
        if (at.complete) {
            try installPack(arena, opts.dest_git, tmp_path, tmp_idx, at.id);
            state_mod.stateAddCompletePack(s, at.id);
            if (at.shallow_complete) {
                try state_mod.writeShallow(arena, opts.dest_git, at.shallow_raw, at.shallow_count);
                opts.shallow_raw = at.shallow_raw;
                opts.shallow_count = at.shallow_count;
            }
            try state_mod.stateSave(arena, opts.dest_git, s, disc);
            var r: DownloadResult = undefined;
            r.shallow_raw = at.shallow_raw;
            r.shallow_count = at.shallow_count;
            return r;
        }

        if (at.status != 0 and at.status != 200 and at.pack_bytes <= 12) {
            removeIfExists(tmp_path);
            removeIfExists(tmp_idx);
            if (at.status >= 400) return error.Transport;
            return error.Protocol;
        }
        const pref_ok = tryPrefix(arena, opts.dest_git, tmp_path, s);

        if (pref_ok) {
            // Only a response that reached NAK/ACK has a complete shallow
            // section. An interrupted prefix leaves the existing .git/shallow
            // untouched (the boundary list is never guessed).
            if (at.shallow_complete) {
                try state_mod.writeShallow(arena, opts.dest_git, at.shallow_raw, at.shallow_count);
                opts.shallow_raw = at.shallow_raw;
                opts.shallow_count = at.shallow_count;
            }
            state_mod.addCompleteHaves(arena, opts.dest_git, disc, opts.shallow_raw, opts.shallow_count, opts.partial, s);

            try state_mod.stateSave(arena, opts.dest_git, s, disc);
            continue;
        }


        removeIfExists(tmp_path);
        removeIfExists(tmp_idx);
        if (at.fail_kind == KIND_DISK_FULL) return error.DiskFull;
        if (at.fail_kind == KIND_IO) return error.Io;
        if (at.fail_kind == KIND_PROTOCOL) return error.Protocol;
        return error.Transport;
    }
    removeIfExists(tmp_path);
    removeIfExists(tmp_idx);
    return error.Transport;
}


fn downloadBlobIds(arena: *arena_mod.Arena, factory: *const TransportFactory, post_url0: []const u8, dest_git: []const u8, max_down_bps: u32, want_raw: []const u8, want_count: usize) repo.GitError!void {
    const tmp_path = joinUrl(arena, dest_git, "/objects/pack/tmp_http_blob.pack") catch return error.OutOfMemory;
    const tmp_idx = joinUrl(arena, dest_git, "/objects/pack/tmp_http_blob.idx") catch return error.OutOfMemory;
    // Blob packs are per-directory and this state is never persisted; avoid a
    // stateLoad (and its fixed id arrays) on every directory.
    var bstate = state_mod.stateEmpty(arena);
    var post_url = post_url0;
    var attempts: usize = 0;
    while (attempts < MAX_ATTEMPTS) : (attempts += 1) {
        const req = try state_mod.buildRequestEx(arena, want_raw, want_count, want_raw, 0, 0, false, want_raw, 0, false);
        var at: Attempt = undefined;
        try postPack(arena, factory, post_url, req, max_down_bps, dest_git, tmp_path, tmp_idx, &at);
        if (at.redirect.len != 0) {
            post_url = resolveLocation(arena, post_url, at.redirect) catch return error.OutOfMemory;
            removeIfExists(tmp_path);
            removeIfExists(tmp_idx);
            continue;
        }
        if (at.complete) {
            try installPack(arena, dest_git, tmp_path, tmp_idx, at.id);
            state_mod.stateAddCompletePack(&bstate, at.id);
            return;
        }
        if (tryPrefix(arena, dest_git, tmp_path, &bstate)) {
            continue;
        }
        removeIfExists(tmp_path);
        removeIfExists(tmp_idx);
        if (at.status != 0 and at.status != 200) return error.Transport;
        if (at.fail_kind == KIND_DISK_FULL) return error.DiskFull;
        if (at.fail_kind == KIND_IO) return error.Io;
        if (at.fail_kind == KIND_PROTOCOL) return error.Protocol;
    }
    removeIfExists(tmp_path);
    removeIfExists(tmp_idx);
    return error.Transport;
}

fn worktreeOf(git_dir: []const u8) []const u8 {
    if (endsWith(git_dir, "/.git")) return git_dir[0 .. git_dir.len - 5];

    if (eq(git_dir, ".git")) return ".";
    return git_dir;
}

const BlobFetchCtx = struct {
    arena: *arena_mod.Arena,
    factory: *const TransportFactory,
    post_url: []const u8,
    dest_git: []const u8,
    max_down_bps: u32,
};

fn blobFetchCb(state: *void, raw: []const u8, count: usize) repo.GitError!void {
    var ctx: *BlobFetchCtx = @ptrCast(*BlobFetchCtx, state);
    try downloadBlobIds(ctx.arena, ctx.factory, ctx.post_url, ctx.dest_git, ctx.max_down_bps, raw, count);
}


pub fn httpCloneOverOpts(arena: *arena_mod.Arena, url: []const u8, dest_dir: []const u8, max_down_bps: u32, depth0: u32, partial0: bool, factory: *const TransportFactory) repo.GitError!void {
    const norm = try normalizeUrl(arena, url);

    const parts = parseUrl(norm) catch return error.Transport;
    const info_url = joinUrl(arena, norm, "/info/refs?service=git-upload-pack") catch return error.OutOfMemory;
    var post_url: []const u8 = joinUrl(arena, norm, "/git-upload-pack") catch return error.OutOfMemory;
    _ = parts;

    var info_resp: http.Response = undefined;
    try httpGetFollow(arena, factory, info_url, &info_resp);
    if (info_resp.status != 200) return error.Transport;
    const disc = try state_mod.parseDiscovery(arena, info_resp.body);

    const dest_git = try repo.prepareCloneDirs(arena, dest_dir);
    var st: state_mod.State = undefined;
    const had_state = state_mod.stateLoad(arena, dest_git, &st);
    _ = had_state;
    var depth = depth0;
    var partial = partial0;
    if (depth == 0 and st.depth > 0) depth = st.depth;
    if (st.partial) partial = true;
    st.url = norm;

    var sh_raw: []u8 = undefined;
    var sh_count: usize = 0;
    try state_mod.readShallow(arena, dest_git, &sh_raw, &sh_count);
    var opts = WantOpts{
        .post_url = post_url,
        .dest_git = dest_git,
        .max_down_bps = max_down_bps,
        .depth = depth,
        .deepen_relative = false,
        .partial = partial,
        .shallow_raw = sh_raw,
        .shallow_count = sh_count,
    };

    const res = try downloadWanted(arena, factory, &disc, &opts, &st);
    post_url = opts.post_url;
    st.url = norm;
    st.depth = depth;
    st.partial = partial;
    const all_entries = try state_mod.discEntries(arena, &disc);
    const entries = try state_mod.filterRefsForInstall(arena, dest_git, all_entries, res.shallow_raw, res.shallow_count, partial, st.complete_raw, st.complete_count);
    var head_target: []const u8 = "";
    var head_id: [20]u8 = undefined;
    var has_head = false;
    state_mod.chooseHead(&disc, entries, &head_target, &head_id, &has_head);
    if (!has_head) return error.Protocol;
    try repo.installRefs(arena, dest_dir, entries, head_target, head_id, has_head);
    const local2 = try state_mod.localRefs(arena, dest_git);
    var h2: []u8 = undefined;
    var h2c: usize = 0;
    try state_mod.collectHaves(arena, dest_git, local2, res.shallow_raw, res.shallow_count, partial, st.complete_raw, st.complete_count, &h2, &h2c);
    st.have_raw = h2;
    st.have_count = h2c;
    try state_mod.stateSave(arena, dest_git, &st, &disc);

    var ctx = BlobFetchCtx{
        .arena = arena,
        .factory = factory,
        .post_url = post_url,
        .dest_git = dest_git,
        .max_down_bps = max_down_bps,
    };
    var bf = repo.BlobFetcher{
        .state = @ptrCast(*void, &ctx),
        .fetch_fn = blobFetchCb,
    };
    var bf_opt: ?*repo.BlobFetcher = null;
    if (partial) bf_opt = &bf;
    try checkout_mod.checkoutHeadWith(arena, dest_dir, bf_opt);
}


pub fn httpFetchOver(arena: *arena_mod.Arena, git_dir: []const u8, deepen: u32, max_down_bps: u32, factory: *const TransportFactory) repo.GitError!void {
    var st: state_mod.State = undefined;
    if (!state_mod.stateLoad(arena, git_dir, &st)) return error.Usage;
    if (st.url.len == 0 or st.depth == 0 or deepen == 0) return error.Usage;
    var new_depth: u64 = @intCast(u64, st.depth) + @intCast(u64, deepen);
    if (new_depth > 4294967295) return error.Usage;
    const norm = try normalizeUrl(arena, st.url);
    const info_url = joinUrl(arena, norm, "/info/refs?service=git-upload-pack") catch return error.OutOfMemory;

    var info_resp: http.Response = undefined;
    try httpGetFollow(arena, factory, info_url, &info_resp);

    if (info_resp.status != 200) return error.Transport;
    const disc = try state_mod.parseDiscovery(arena, info_resp.body);

    var sh_raw: []u8 = undefined;
    var sh_count: usize = 0;
    try state_mod.readShallow(arena, git_dir, &sh_raw, &sh_count);
    var haves_raw: []u8 = undefined;
    var haves_count: usize = 0;
    const local = try state_mod.localRefs(arena, git_dir);
    if (local.len > 0) {
        try state_mod.collectHaves(arena, git_dir, local, sh_raw, sh_count, st.partial, st.complete_raw, st.complete_count, &haves_raw, &haves_count);
    } else {
        try state_mod.verifyHaves(arena, git_dir, st.have_raw, st.have_count, sh_raw, sh_count, st.partial, st.complete_raw, st.complete_count, &haves_raw, &haves_count);
    }
    st.have_raw = haves_raw;
    st.have_count = haves_count;

    var opts = WantOpts{
        .post_url = joinUrl(arena, norm, "/git-upload-pack") catch return error.OutOfMemory,
        .dest_git = git_dir,
        .max_down_bps = max_down_bps,
        .depth = deepen,
        .deepen_relative = true,
        .partial = st.partial,
        .shallow_raw = sh_raw,
        .shallow_count = sh_count,
    };
    const res = try downloadWanted(arena, factory, &disc, &opts, &st);

    st.url = norm;
    st.depth = @intCast(u32, new_depth);

    const all_entries = try state_mod.discEntries(arena, &disc);
    const entries = try state_mod.filterRefsForInstall(arena, git_dir, all_entries, res.shallow_raw, res.shallow_count, st.partial, st.complete_raw, st.complete_count);
    const wt = worktreeOf(git_dir);
    try state_mod.installFetchHeadRefs(arena, git_dir, wt, entries);

    const new_local = try state_mod.localRefs(arena, git_dir);
    var new_haves: []u8 = undefined;
    var new_have_count: usize = 0;
    try state_mod.collectHaves(arena, git_dir, new_local, res.shallow_raw, res.shallow_count, st.partial, st.complete_raw, st.complete_count, &new_haves, &new_have_count);
    st.have_raw = new_haves;
    st.have_count = new_have_count;
    try state_mod.stateSave(arena, git_dir, &st, &disc);
}


fn defaultFactory(arena: *arena_mod.Arena, ts: *transport.TransportState) TransportFactory {
    const timeout_ms: u32 = if (CONNECT_TIMEOUT_MS >= IO_TIMEOUT_MS) CONNECT_TIMEOUT_MS else IO_TIMEOUT_MS;
    transport.init(ts, arena, timeout_ms);
    return transport.factory(ts);
}

pub fn httpFetch(arena: *arena_mod.Arena, git_dir: []const u8, deepen: u32, max_down_bps: u32) repo.GitError!void {
    var st: state_mod.State = undefined;
    if (!state_mod.stateLoad(arena, git_dir, &st)) return error.Usage;
    var ts: transport.TransportState = undefined;
    const factory = defaultFactory(arena, &ts);
    try httpFetchOver(arena, git_dir, deepen, max_down_bps, &factory);
}

pub fn httpCheckoutRef(arena: *arena_mod.Arena, git_dir: []const u8, ref_name: []const u8, max_down_bps: u32) repo.GitError!void {
    var st: state_mod.State = undefined;
    if (!state_mod.stateLoad(arena, git_dir, &st) or !st.partial or st.url.len == 0) {
        try repo.checkoutRef(arena, git_dir, ref_name);
        return;
    }
    const norm = try normalizeUrl(arena, st.url);
    var ts: transport.TransportState = undefined;
    const factory = defaultFactory(arena, &ts);
    const post_url = joinUrl(arena, norm, "/git-upload-pack") catch return error.OutOfMemory;
    var ctx = BlobFetchCtx{
        .arena = arena,
        .factory = &factory,
        .post_url = post_url,
        .dest_git = git_dir,
        .max_down_bps = max_down_bps,
    };
    var bf = repo.BlobFetcher{
        .state = @ptrCast(*void, &ctx),
        .fetch_fn = blobFetchCb,
    };
    try checkout_mod.checkoutRefWith(arena, git_dir, ref_name, &bf);
}

pub fn httpCloneWithOpts(arena: *arena_mod.Arena, url: []const u8, dest_dir: []const u8, max_down_bps: u32, depth: u32, partial: bool) repo.GitError!void {
    _ = try normalizeUrl(arena, url);
    var ts: transport.TransportState = undefined;
    const factory = defaultFactory(arena, &ts);
    try httpCloneOverOpts(arena, url, dest_dir, max_down_bps, depth, partial, &factory);
}

pub fn httpCloneOver(arena: *arena_mod.Arena, url: []const u8, dest_dir: []const u8, max_down_bps: u32, factory: *const TransportFactory) repo.GitError!void {
    try httpCloneOverOpts(arena, url, dest_dir, max_down_bps, 0, false, factory);
}

pub fn httpClone(arena: *arena_mod.Arena, url: []const u8, dest_dir: []const u8, max_down_bps: u32) repo.GitError!void {
    var ts: transport.TransportState = undefined;
    const factory = defaultFactory(arena, &ts);
    try httpCloneOver(arena, url, dest_dir, max_down_bps, &factory);
}
