// fetch.zig — z98wall HTTPS fetch adapters (P5-M3 Task 15, spec §8.3).
//
// Static/custom JSON, NASA APOD, and Wikimedia featured-feed adapters share one
// `Item` schema. A caller-supplied TransportFactory yields one fresh
// `std_http.HttpTransport` per request so tests can script responses with no
// live network. The real factory uses std_tls_io over std_net with trust from
// std_rootca and the wall clock from std_time_sync. Manifest GETs carry
// User-Agent `Z98Wall/1.0` and, when known, If-Modified-Since; 304 means keep
// the last wallpaper. Image downloads stream through a caller buffer capped at
// 10,000,000 B and their CRC is stored in COLLECT\MANIFEST.INI. Any failure
// returns STATUS_KEEP so main.zig logs a generic reason and leaves the desktop
// untouched. Backoff (1h/3h/6h/12h) is in memory only, for Task 16.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const http = @import("std_http.zig");
const json = @import("std_json.zig");
const state_mod = @import("std_state.zig");
const net = @import("std_net.zig");
const tls = @import("std_tls.zig");
const tls_io = @import("std_tls_io.zig");
const x509 = @import("std_x509.zig");
const rootca = @import("std_rootca.zig");
const rand = @import("std_rand.zig");
const time = @import("std_time.zig");
const time_sync = @import("std_time_sync.zig");
const cache = @import("cache.zig");

pub const USER_AGENT: []const u8 = "Z98Wall/1.0";
pub const MAX_DOWNLOAD: usize = 10000000;
pub const MAX_ITEMS: usize = 64;
pub const DEFAULT_API_KEY: []const u8 = "DEMO_KEY";
pub const NASA_ENDPOINT: []const u8 = "https://api.nasa.gov/planetary/apod";
pub const WIKIMEDIA_BASE: []const u8 = "https://api.wikimedia.org/feed/v1/wikipedia/en/featured/";

pub const STATUS_SET: u8 = 0;
pub const STATUS_KEEP: u8 = 1;

const CONNECT_TIMEOUT_MS: u32 = 15000;
const IO_TIMEOUT_MS: u32 = 15000;
const TIME_FLOOR: i64 = 1767225600;
const TIME_SLACK: i64 = 86400;
const TIME_TIMEOUT_MS: u32 = 1500;

pub const OpenError = error{ Transport, OutOfMemory };

pub const TransportFactory = struct {
    state: *void,
    open_fn: fn (*void, []const u8) OpenError!http.HttpTransport,
};

pub const ParseError = error{
    BadSyntax,
    BadSchema,
    MissingField,
    TooManyItems,
    TooDeep,
    TooManyNodes,
    Unsupported,
    OutOfMemory,
    OutputFull,
};

pub const FetchError = error{
    Transport,
    OutOfMemory,
    BadUrl,
    Unsupported,
    HttpStatus,
    DownloadTooLarge,
    BadSyntax,
    BadSchema,
    MissingField,
    TooManyItems,
    TooDeep,
    TooManyNodes,
    OutputFull,
};

pub const Item = struct {
    id: []const u8,
    url: []const u8,
    title: []const u8,
    credit: []const u8,
};

pub const List = struct {
    items: [MAX_ITEMS]Item,
    len: usize,
};

pub const Backoff = struct {
    failures: u32,
};

pub const FetchState = struct {
    last_modified: [96]u8,
    last_modified_len: usize,
    backoff: Backoff,
};

pub const Outcome = struct {
    status: u8,
    slot: u32,
    duplicate: bool,
};

pub const ManifestFetch = enum(u8) { fetched, not_modified };

fn eq(a: []const u8, b: []const u8) bool {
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

fn startsWith(s: []const u8, prefix: []const u8) bool {
    if (s.len < prefix.len) return false;
    var i: usize = 0;
    while (i < prefix.len) : (i += 1) {
        if (s[i] != prefix[i]) return false;
    }
    return true;
}

fn copyInto(dst: []u8, src: []const u8) usize {
    var n: usize = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

pub fn initState(s: *FetchState) void {
    s.last_modified_len = 0;
    s.backoff.failures = 0;
}

// 0 -> 0 (not backing off); then exactly 1h, 3h, 6h, 12h, capped at 12h.
pub fn backoffDelay(failures: u32) u32 {
    if (failures == 0) return 0;
    if (failures == 1) return 3600;
    if (failures == 2) return 10800;
    if (failures == 3) return 21600;
    return 43200;
}

pub fn recordFailure(b: *Backoff) u32 {
    if (b.failures < 4) b.failures += 1;
    return backoffDelay(b.failures);
}

pub fn recordSuccess(b: *Backoff) void {
    b.failures = 0;
}

// --- JSON helpers -----------------------------------------------------------

fn setOptString(ev: json.JsonEvent, out: *[]const u8) ParseError!void {
    switch (ev) {
        .string => |s| out.* = s,
        .null_value => out.* = "",
        else => return error.BadSchema,
    }
}

fn setReqString(ev: json.JsonEvent, out: *[]const u8) ParseError!void {
    switch (ev) {
        .string => |s| out.* = s,
        .null_value => out.* = "",
        else => return error.BadSchema,
    }
}

fn skipValue(p: *json.Parser, arena: *arena_mod.Arena, first: json.JsonEvent) ParseError!void {
    var depth: usize = 0;
    var ev = first;
    while (true) {
        switch (ev) {
            .object_begin => depth += 1,
            .array_begin => depth += 1,
            .object_end => {
                if (depth > 0) depth -= 1;
            },
            .array_end => {
                if (depth > 0) depth -= 1;
            },
            else => {},
        }
        if (depth == 0) return;
        ev = try json.next(p, arena);
    }
}

fn expectDone(p: *json.Parser, arena: *arena_mod.Arena) ParseError!void {
    const ev = try json.next(p, arena);
    switch (ev) {
        .done => {},
        else => return error.BadSchema,
    }
}

// --- static/custom schema ---------------------------------------------------

fn parseStaticItem(p: *json.Parser, arena: *arena_mod.Arena, it: *Item) ParseError!void {
    while (true) {
        const ev = try json.next(p, arena);
        switch (ev) {
            .object_end => return,
            .key => |k| {
                const v = try json.next(p, arena);
                if (eq(k, "id")) {
                    try setReqString(v, &it.id);
                } else if (eq(k, "url")) {
                    try setReqString(v, &it.url);
                } else if (eq(k, "title")) {
                    try setOptString(v, &it.title);
                } else if (eq(k, "credit")) {
                    try setOptString(v, &it.credit);
                } else {
                    try skipValue(p, arena, v);
                }
            },
            else => return error.BadSchema,
        }
    }
}

fn parseStaticImages(p: *json.Parser, arena: *arena_mod.Arena, out: *List) ParseError!void {
    while (true) {
        const ev = try json.next(p, arena);
        switch (ev) {
            .array_end => return,
            .object_begin => {
                var it = Item{ .id = "", .url = "", .title = "", .credit = "" };
                try parseStaticItem(p, arena, &it);
                if (it.id.len == 0 or it.url.len == 0) return error.MissingField;
                if (out.len >= MAX_ITEMS) return error.TooManyItems;
                out.items[out.len] = it;
                out.len += 1;
            },
            else => return error.BadSchema,
        }
    }
}

pub fn parseStatic(arena: *arena_mod.Arena, body: []const u8, out: *List) ParseError!void {
    out.len = 0;
    var p = json.init(body);
    const first = try json.next(&p, arena);
    switch (first) {
        .object_begin => {},
        else => return error.BadSchema,
    }
    while (true) {
        const ev = try json.next(&p, arena);
        switch (ev) {
            .object_end => break,
            .key => |k| {
                const v = try json.next(&p, arena);
                if (eq(k, "images")) {
                    switch (v) {
                        .array_begin => {},
                        else => return error.BadSchema,
                    }
                    try parseStaticImages(&p, arena, out);
                } else {
                    try skipValue(&p, arena, v);
                }
            },
            else => return error.BadSchema,
        }
    }
    try expectDone(&p, arena);
}

// --- NASA APOD --------------------------------------------------------------

pub fn parseNasa(arena: *arena_mod.Arena, body: []const u8, out: *List) ParseError!void {
    out.len = 0;
    var p = json.init(body);
    const first = try json.next(&p, arena);
    switch (first) {
        .object_begin => {},
        else => return error.BadSchema,
    }
    var date: []const u8 = "";
    var std_url: []const u8 = "";
    var hd_url: []const u8 = "";
    var title: []const u8 = "";
    var copyright: []const u8 = "";
    var media_type: []const u8 = "";
    while (true) {
        const ev = try json.next(&p, arena);
        switch (ev) {
            .object_end => break,
            .key => |k| {
                const v = try json.next(&p, arena);
                if (eq(k, "date")) {
                    try setReqString(v, &date);
                } else if (eq(k, "url")) {
                    try setReqString(v, &std_url);
                } else if (eq(k, "hdurl")) {
                    try setReqString(v, &hd_url);
                } else if (eq(k, "title")) {
                    try setReqString(v, &title);
                } else if (eq(k, "copyright")) {
                    try setOptString(v, &copyright);
                } else if (eq(k, "media_type")) {
                    try setReqString(v, &media_type);
                } else {
                    try skipValue(&p, arena, v);
                }
            },
            else => return error.BadSchema,
        }
    }
    try expectDone(&p, arena);
    if (!eq(media_type, "image")) return;
    const url: []const u8 = if (hd_url.len > 0) hd_url else std_url;
    if (date.len == 0 or url.len == 0) return error.MissingField;
    out.items[0] = Item{ .id = date, .url = url, .title = title, .credit = copyright };
    out.len = 1;
}

// --- Wikimedia featured feed ------------------------------------------------

fn parseSourceObject(p: *json.Parser, arena: *arena_mod.Arena) ParseError![]const u8 {
    var source: []const u8 = "";
    while (true) {
        const ev = try json.next(p, arena);
        switch (ev) {
            .object_end => return source,
            .key => |k| {
                const v = try json.next(p, arena);
                if (eq(k, "source")) {
                    try setOptString(v, &source);
                } else {
                    try skipValue(p, arena, v);
                }
            },
            else => return error.BadSchema,
        }
    }
    return error.BadSyntax;
}

fn parseTextObject(p: *json.Parser, arena: *arena_mod.Arena) ParseError![]const u8 {
    var text: []const u8 = "";
    while (true) {
        const ev = try json.next(p, arena);
        switch (ev) {
            .object_end => return text,
            .key => |k| {
                const v = try json.next(p, arena);
                if (eq(k, "text")) {
                    try setOptString(v, &text);
                } else {
                    try skipValue(p, arena, v);
                }
            },
            else => return error.BadSchema,
        }
    }
    return error.BadSyntax;
}

const Wikimedia = struct {
    full: []const u8,
    thumb: []const u8,
    title: []const u8,
    credit: []const u8,
    artist: []const u8,
};

fn parseWikimediaImage(p: *json.Parser, arena: *arena_mod.Arena, wm: *Wikimedia) ParseError!void {
    while (true) {
        const ev = try json.next(p, arena);
        switch (ev) {
            .object_end => return,
            .key => |k| {
                const v = try json.next(p, arena);
                if (eq(k, "image")) {
                    switch (v) {
                        .object_begin => wm.full = try parseSourceObject(p, arena),
                        .null_value => {},
                        else => return error.BadSchema,
                    }
                } else if (eq(k, "thumbnail")) {
                    switch (v) {
                        .object_begin => wm.thumb = try parseSourceObject(p, arena),
                        .null_value => {},
                        else => return error.BadSchema,
                    }
                } else if (eq(k, "title")) {
                    try setOptString(v, &wm.title);
                } else if (eq(k, "credit")) {
                    switch (v) {
                        .object_begin => wm.credit = try parseTextObject(p, arena),
                        .string => |s| wm.credit = s,
                        .null_value => {},
                        else => return error.BadSchema,
                    }
                } else if (eq(k, "artist")) {
                    switch (v) {
                        .object_begin => wm.artist = try parseTextObject(p, arena),
                        .string => |s| wm.artist = s,
                        .null_value => {},
                        else => return error.BadSchema,
                    }
                } else {
                    try skipValue(p, arena, v);
                }
            },
            else => return error.BadSchema,
        }
    }
}

pub fn parseWikimedia(arena: *arena_mod.Arena, body: []const u8, out: *List) ParseError!void {
    out.len = 0;
    var p = json.init(body);
    const first = try json.next(&p, arena);
    switch (first) {
        .object_begin => {},
        else => return error.BadSchema,
    }
    while (true) {
        const ev = try json.next(&p, arena);
        switch (ev) {
            .object_end => break,
            .key => |k| {
                const v = try json.next(&p, arena);
                if (eq(k, "image")) {
                    switch (v) {
                        .object_begin => {
                            var wm = Wikimedia{ .full = "", .thumb = "", .title = "", .credit = "", .artist = "" };
                            try parseWikimediaImage(&p, arena, &wm);
                            const url: []const u8 = if (wm.full.len > 0) wm.full else wm.thumb;
                            if (url.len == 0 and wm.title.len == 0) continue;
                            if (url.len == 0) return error.MissingField;
                            const id: []const u8 = if (wm.title.len > 0) wm.title else url;
                            const credit: []const u8 = if (wm.credit.len > 0) wm.credit else wm.artist;
                            if (out.len >= MAX_ITEMS) return error.TooManyItems;
                            out.items[out.len] = Item{ .id = id, .url = url, .title = wm.title, .credit = credit };
                            out.len += 1;
                        },
                        .null_value => {},
                        else => return error.BadSchema,
                    }
                } else {
                    try skipValue(&p, arena, v);
                }
            },
            else => return error.BadSchema,
        }
    }
    try expectDone(&p, arena);
}

pub fn parseManifest(arena: *arena_mod.Arena, source: cache.Source, body: []const u8, out: *List) ParseError!void {
    switch (source) {
        .static => try parseStatic(arena, body, out),
        .custom => try parseStatic(arena, body, out),
        .nasa => try parseNasa(arena, body, out),
        .wikimedia => try parseWikimedia(arena, body, out),
        else => return error.Unsupported,
    }
}

// --- request URLs -----------------------------------------------------------

fn appendPadded(b: *std.buf.Buf, value: u32, width: usize) FetchError!void {
    var tmp: [10]u8 = undefined;
    var n: usize = 0;
    var v = value;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (v > 0) : (v = v / 10) {
            tmp[n] = @intCast(u8, (v % 10) + 48);
            n += 1;
        }
    }
    var pad: usize = n;
    while (pad < width) : (pad += 1) {
        try std.buf.appendByte(b, '0');
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        try std.buf.appendByte(b, tmp[n - 1 - i]);
    }
}

pub fn buildUrl(arena: *arena_mod.Arena, cfg: *const cache.Config, now_unix: i64) FetchError![]const u8 {
    const override = cache.manifestUrlSlice(cfg);
    if (override.len > 0) return override;
    switch (cache.sourceValue(cfg)) {
        .static => return error.Unsupported,
        .custom => return error.Unsupported,
        .nasa => {
            var b = std.buf.init(arena);
            try std.buf.append(&b, NASA_ENDPOINT);
            try std.buf.append(&b, "?api_key=");
            const key = cache.apiKeySlice(cfg);
            const use: []const u8 = if (key.len > 0) key else DEFAULT_API_KEY;
            const enc = http.percentEncode(arena, use) catch |e| {
                if (e == error.OutOfMemory) return error.OutOfMemory;
                return error.BadUrl;
            };
            try std.buf.append(&b, enc);
            return std.buf.slice(&b);
        },
        .wikimedia => {
            const st = time.unixToSystemTime(now_unix) catch return error.BadUrl;
            var b = std.buf.init(arena);
            try std.buf.append(&b, WIKIMEDIA_BASE);
            try appendPadded(&b, @intCast(u32, st.year), 4);
            try std.buf.appendByte(&b, '/');
            try appendPadded(&b, @intCast(u32, st.month), 2);
            try std.buf.appendByte(&b, '/');
            try appendPadded(&b, @intCast(u32, st.day), 2);
            return std.buf.slice(&b);
        },
        else => return error.Unsupported,
    }
}

pub fn supported(cfg: *const cache.Config, now_unix: i64) bool {
    const override = cache.manifestUrlSlice(cfg);
    if (override.len > 0) return startsWith(override, "https://");
    switch (cache.sourceValue(cfg)) {
        .static => return false,
        .custom => return false,
        .nasa => return true,
        .wikimedia => return now_unix > 0,
        else => return false,
    }
}

fn findHeader(resp: *const http.Response, name: []const u8) []const u8 {
    var i: usize = 0;
    while (i < resp.headers.len) : (i += 1) {
        if (eqIgnoreCase(resp.headers[i].name, name)) return resp.headers[i].value;
    }
    return "";
}

// --- HTTP fetch -------------------------------------------------------------

pub fn fetchManifest(arena: *arena_mod.Arena, factory: *const TransportFactory,
    cfg: *const cache.Config, st: *FetchState, now_unix: i64, out_body: *[]const u8) FetchError!ManifestFetch {
    const url = try buildUrl(arena, cfg, now_unix);
    var headers: [2]http.Header = undefined;
    headers[0] = .{ .name = "User-Agent", .value = USER_AGENT };
    var n: usize = 1;
    if (st.last_modified_len > 0) {
        headers[1] = .{ .name = "If-Modified-Since", .value = st.last_modified[0..st.last_modified_len] };
        n = 2;
    }
    const t = factory.open_fn(factory.state, url) catch {
        return error.Transport;
    };
    var resp: http.Response = undefined;
    http.httpGetHeadersOver(arena, &t, url, headers[0..n], &resp) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.Transport;
    };
    if (resp.status == 304) return ManifestFetch.not_modified;
    if (resp.status < 200 or resp.status > 299) return error.HttpStatus;
    const lm = findHeader(&resp, "last-modified");
    if (lm.len > 0 and lm.len <= st.last_modified.len) {
        _ = copyInto(st.last_modified[0..], lm);
        st.last_modified_len = lm.len;
    }
    out_body.* = resp.body;
    return ManifestFetch.fetched;
}

const SinkState = struct {
    buf: []u8,
    len: usize,
    overflow: bool,
};

fn sinkWrite(state: *void, data: []const u8) http.HttpError!void {
    const s: *SinkState = @ptrCast(*SinkState, state);
    if (s.len + data.len > s.buf.len) {
        s.overflow = true;
        return error.TooLarge;
    }
    var i: usize = 0;
    while (i < data.len) : (i += 1) s.buf[s.len + i] = data[i];
    s.len += data.len;
}

pub fn downloadOver(arena: *arena_mod.Arena, factory: *const TransportFactory,
    url: []const u8, buf: []u8, out_len: *usize) FetchError!void {
    const t = factory.open_fn(factory.state, url) catch {
        return error.Transport;
    };
    var headers: [1]http.Header = undefined;
    headers[0] = .{ .name = "User-Agent", .value = USER_AGENT };
    var sink = SinkState{ .buf = buf, .len = 0, .overflow = false };
    const rs = http.ResponseSink{ .state = @ptrCast(*void, &sink), .write_fn = sinkWrite };
    var head: http.Response = undefined;
    http.httpGetStreamOver(arena, &t, url, headers[0..], &rs, &head) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        if (e == error.TooLarge) return error.DownloadTooLarge;
        return error.Transport;
    };
    if (sink.overflow) return error.DownloadTooLarge;
    if (head.status < 200 or head.status > 299) return error.HttpStatus;
    out_len.* = sink.len;
}

// --- selection and cache update ---------------------------------------------

pub const Choice = struct {
    index: usize,
    duplicate: bool,
};

pub fn selectItem(m: *const cache.Manifest, list: *const List) ?Choice {
    if (list.len == 0) return null;
    var i: usize = 0;
    while (i < list.len) : (i += 1) {
        if (cache.findId(m, list.items[i].id) == null) {
            return Choice{ .index = i, .duplicate = false };
        }
    }
    return Choice{ .index = 0, .duplicate = true };
}

fn targetSlot(m: *const cache.Manifest) u32 {
    const k: usize = @intCast(usize, m.keep);
    var i: usize = 0;
    while (i < k) : (i += 1) {
        if (!m.slots[i].used) return @intCast(u32, i);
    }
    var best: usize = 0;
    i = 1;
    while (i < k) : (i += 1) {
        if (m.slots[i].fetched < m.slots[best].fetched) best = i;
    }
    return @intCast(u32, best);
}

fn setSlot(m: *cache.Manifest, idx: u32, item: *const Item, file: []const u8, crc: u32) void {
    const s = &m.slots[@intCast(usize, idx)];
    s.used = true;
    s.id_len = copyInto(s.id[0..], item.id);
    s.file_len = copyInto(s.file[0..], file);
    s.crc = crc;
    s.fetched = cache.nextFetched(m);
    s.title_len = copyInto(s.title[0..], item.title);
    s.credit_len = copyInto(s.credit[0..], item.credit);
}

fn extForUrl(url: []const u8, out: []u8) []const u8 {
    var end: usize = url.len;
    var i: usize = 0;
    while (i < url.len) : (i += 1) {
        if (url[i] == '?' or url[i] == '#') {
            end = i;
            break;
        }
    }
    var dot: usize = 0;
    var have_dot = false;
    i = 0;
    while (i < end) : (i += 1) {
        if (url[i] == '.') {
            dot = i;
            have_dot = true;
        } else if (url[i] == '/') {
            have_dot = false;
        }
    }
    if (!have_dot) return "";
    var n: usize = end - dot - 1;
    if (n == 0) return "";
    if (n > 3) n = 3;
    var j: usize = 0;
    while (j < n) : (j += 1) {
        var c = url[dot + 1 + j];
        if (c >= 'a' and c <= 'z') c = c - 32;
        if (!((c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9'))) return "";
        out[j] = c;
    }
    return out[0..n];
}

fn markFailure(st: *FetchState) void {
    _ = recordFailure(&st.backoff);
}

pub fn fetchOnce(arena: *arena_mod.Arena, factory: *const TransportFactory,
    cfg: *const cache.Config, dir: []const u8, st: *FetchState, now_unix: i64,
    download_buf: []u8) Outcome {
    const keep = Outcome{ .status = STATUS_KEEP, .slot = 0, .duplicate = false };

    var body: []const u8 = "";
    const mf = fetchManifest(arena, factory, cfg, st, now_unix, &body) catch {
        markFailure(st);
        return keep;
    };
    if (mf == .not_modified) {
        recordSuccess(&st.backoff);
        return keep;
    }

    var list: List = undefined;
    parseManifest(arena, cache.sourceValue(cfg), body, &list) catch {
        markFailure(st);
        return keep;
    };
    if (list.len == 0) {
        recordSuccess(&st.backoff);
        return keep;
    }

    var m: cache.Manifest = undefined;
    if (!cache.loadManifest(dir, cfg.keep, &m)) cache.emptyManifest(cfg.keep, &m);
    const choice = selectItem(&m, &list) orelse {
        recordSuccess(&st.backoff);
        return keep;
    };
    const item = &list.items[choice.index];

    var idx: u32 = 0;
    var duplicate = false;
    if (cache.findId(&m, item.id)) |existing| {
        duplicate = true;
        idx = existing;
        var pbuf: [cache.MAX_PATH]u8 = undefined;
        var path: []const u8 = "";
        if (cache.slotPath(dir, cache.slotFile(&m, existing), pbuf[0..])) |p| path = p;
        var ar2 = arena_mod.init(download_buf);
        const old = file_mod.readAll(&ar2, path) catch "";
        if (old.len > 0 and cache.crcMatches(old, cache.slotCrc(&m, existing))) {
            recordSuccess(&st.backoff);
            return Outcome{ .status = STATUS_SET, .slot = existing, .duplicate = true };
        }
    } else {
        idx = targetSlot(&m);
    }

    if (download_buf.len == 0) {
        markFailure(st);
        return keep;
    }
    var dlen: usize = 0;
    downloadOver(arena, factory, item.url, download_buf, &dlen) catch {
        markFailure(st);
        return keep;
    };
    if (dlen == 0) {
        markFailure(st);
        return keep;
    }
    const bytes = download_buf[0..dlen];
    const crc = state_mod.crc32(bytes);

    var extbuf: [8]u8 = undefined;
    const ext = extForUrl(item.url, extbuf[0..]);
    var fnamebuf: [16]u8 = undefined;
    const fn_len = cache.slotFileName(idx, ext, fnamebuf[0..]) orelse {
        markFailure(st);
        return keep;
    };
    const fname = fnamebuf[0..fn_len];
    var pbuf2: [cache.MAX_PATH]u8 = undefined;
    var path2: []const u8 = "";
    if (cache.slotPath(dir, fname, pbuf2[0..])) |p| path2 = p;
    if (path2.len == 0) {
        markFailure(st);
        return keep;
    }
    file_mod.writeAll(path2, bytes) catch {
        markFailure(st);
        return keep;
    };
    setSlot(&m, idx, item, fname, crc);
    if (!cache.saveManifest(dir, &m)) {
        markFailure(st);
        return keep;
    }
    recordSuccess(&st.backoff);
    return Outcome{ .status = STATUS_SET, .slot = idx, .duplicate = duplicate };
}

// --- real HTTPS transport ---------------------------------------------------

pub const RealFactory = struct {
    factory: TransportFactory,
    arena: *arena_mod.Arena,
    store_loaded: bool,
    store: x509.TrustStore,
    net_inited: bool,
};

const RealConn = struct {
    io: tls_io.TlsIo,
    closed: bool,
};

var g_tls_session: tls.TlsSession = undefined;
var g_tls_rng: rand.Xoshiro256 = undefined;

fn indexOfColon(s: []const u8) ?usize {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == ':') return i;
    }
    return null;
}

const HostPort = struct {
    host: []const u8,
    port: u16,
};

fn parseHostPort(url: []const u8) FetchError!HostPort {
    if (!startsWith(url, "https://")) return error.Unsupported;
    const start: usize = 8;
    var end: usize = start;
    while (end < url.len and url[end] != '/' and url[end] != '?') : (end += 1) {}
    if (end == start) return error.BadUrl;
    const authority = url[start..end];
    const colon = indexOfColon(authority);
    if (colon) |c| {
        const host = authority[0..c];
        if (host.len == 0) return error.BadUrl;
        const port_s = authority[c + 1 ..];
        if (port_s.len == 0) return error.BadUrl;
        var v: u32 = 0;
        var i: usize = 0;
        while (i < port_s.len) : (i += 1) {
            const ch = port_s[i];
            if (ch < '0' or ch > '9') return error.BadUrl;
            v = v * 10 + @intCast(u32, ch - 48);
            if (v > 65535) return error.BadUrl;
        }
        return HostPort{ .host = host, .port = @intCast(u16, v) };
    }
    return HostPort{ .host = authority, .port = 443 };
}

pub fn currentUnix() i64 {
    const now = time.wallClockUnix();
    if (now > 0 and rootca.timeGate(now)) return now;
    var buf: [4096]u8 = undefined;
    var ar = arena_mod.init(buf[0..]);
    var servers: [2][]const u8 = undefined;
    servers[0] = "pool.ntp.org";
    servers[1] = "time.windows.com";
    const cfg = time_sync.TimeSyncConfig{
        .floor_unix = TIME_FLOOR,
        .regress_slack_sec = TIME_SLACK,
        .state_path = "",
        .servers = servers[0..],
        .timeout_ms = TIME_TIMEOUT_MS,
        .allow_approximate = false,
    };
    const st = time_sync.timeEnsure(&ar, cfg) catch return time.wallClockUnix();
    if (st == .invalid) return time.wallClockUnix();
    return time.wallClockUnix();
}

fn waitIo(io: *tls_io.TlsIo) OpenError!void {
    var r: net.fd_set = undefined;
    var w: net.fd_set = undefined;
    net.fdZero(@ptrCast(*u8, &r));
    net.fdZero(@ptrCast(*u8, &w));
    if (tls_io.tlsIoPending(io)) {
        net.fdSet(io.sock, @ptrCast(*u8, &w));
    } else {
        net.fdSet(io.sock, @ptrCast(*u8, &r));
    }
    const sr = net.select(io.sock + 1, @ptrCast(*u8, &r), @ptrCast(*u8, &w), null, @intCast(i32, IO_TIMEOUT_MS));
    if (sr <= 0) return error.Transport;
}

fn realRead(state: *void, buf: []u8) !usize {
    const c: *RealConn = @ptrCast(*RealConn, state);
    while (true) {
        const n = tls_io.tlsIoReadPump(&c.io, buf) catch |e| {
            if (e == error.WouldBlock) {
                waitIo(&c.io) catch return error.ConnectFailed;
                continue;
            }
            return error.ConnectFailed;
        };
        return n;
    }
}

fn realWrite(state: *void, data: []const u8) !usize {
    const c: *RealConn = @ptrCast(*RealConn, state);
    var off: usize = 0;
    while (off < data.len) {
        const n = tls_io.tlsIoWritePump(&c.io, data[off..]) catch |e| {
            if (e == error.WouldBlock) {
                waitIo(&c.io) catch return error.ConnectFailed;
                continue;
            }
            return error.ConnectFailed;
        };
        if (n == 0) return error.ConnectFailed;
        off += n;
    }
    return data.len;
}

fn realClose(state: *void) void {
    const c: *RealConn = @ptrCast(*RealConn, state);
    if (!c.closed) {
        tls_io.tlsIoCloseForce(&c.io);
        c.closed = true;
    }
}

fn openReal(state: *void, url: []const u8) OpenError!http.HttpTransport {
    const rf: *RealFactory = @ptrCast(*RealFactory, state);
    const hp = parseHostPort(url) catch return error.Transport;
    if (!rf.net_inited) {
        if (net.init() != 0) return error.Transport;
        rf.net_inited = true;
    }
    const ip = net.resolve(hp.host) catch return error.Transport;
    const sock = net.tcpSocket() catch return error.Transport;
    net.connectToIp(sock, ip, hp.port, CONNECT_TIMEOUT_MS) catch {
        net.close(sock);
        return error.Transport;
    };
    net.setNonBlocking(&sock) catch {
        net.close(sock);
        return error.Transport;
    };
    if (!rf.store_loaded) {
        rootca.loadStore(rf.arena, &rf.store) catch |e| {
            net.close(sock);
            if (e == error.OutOfMemory) return error.OutOfMemory;
            return error.Transport;
        };
        rf.store_loaded = true;
    }
    var now = currentUnix();
    if (now <= 0) now = 1;
    const seed: u64 = @intCast(u64, now) ^ time.highRes() ^ @intCast(u64, sock);
    g_tls_rng = rand.xoshiroInit(seed);
    var cfg = tls.TlsConfig{
        .hostname = hp.host,
        .store = &rf.store,
        .rng = &g_tls_rng,
        .now_unix = now,
        .min_version = tls.TLS_VERSION_12,
        .max_version = tls.TLS_VERSION_13,
        .alpn_h2 = false,
        .prefer_chacha20 = false,
    };
    tls.tlsInit(&g_tls_session, &cfg);
    const raw = arena_mod.alloc(rf.arena, @sizeOf(RealConn)) catch {
        net.close(sock);
        return error.OutOfMemory;
    };
    const c: *RealConn = @ptrCast(*RealConn, raw);
    c.closed = false;
    tls_io.tlsIoInit(&c.io, &g_tls_session, sock);
    while (true) {
        const ok = tls_io.tlsIoHandshakePump(&c.io) catch |e| {
            if (e == error.WouldBlock) {
                waitIo(&c.io) catch {
                    net.close(sock);
                    return error.Transport;
                };
                continue;
            }
            net.close(sock);
            return error.Transport;
        };
        if (ok) break;
    }
    return http.HttpTransport{
        .state = @ptrCast(*void, c),
        .read_fn = realRead,
        .write_fn = realWrite,
        .close_fn = realClose,
    };
}

pub fn realFactoryInit(rf: *RealFactory, arena: *arena_mod.Arena) void {
    rf.arena = arena;
    rf.store_loaded = false;
    rf.net_inited = false;
    rf.factory.state = @ptrCast(*void, rf);
    rf.factory.open_fn = openReal;
}
