// fetch.zig — z98wall HTTPS fetch adapters (P5-M4A Task 9, spec §8.3).
//
// Metadata-first fetch. A caller-supplied TransportFactory yields one fresh
// std_http.HttpTransport per request so tests script responses with no live
// network. Static/custom metadata, NASA APOD arrays (url-only, never hdurl),
// and Wikimedia featured+imageinfo all map to one fixed-size FetchItem whose
// width/height/bytes/mime sentinels are zero/unknown. mime, pixel, and byte
// metadata are checked before any image GET. The image itself streams through
// a caller-supplied 16 KiB buffer to a temp file; a known Content-Length over
// 10,000,000 B and the running byte cap are rejected before the body is kept.
// Every run fills up to min(keep,5) free slots and skips duplicate ids; a 304
// keeps the last wallpaper. User-Agent is `Z98Wall/1.0 (<http_contact>)` and
// image requests send `Accept: image/jpeg,image/png`. Backoff (1h/3h/6h/12h)
// stays in memory. Manifest locals are arena-backed, never large stack arrays.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const http = @import("std_http.zig");
const json = @import("std_json.zig");
const parse_mod = @import("std_parse.zig");
const crypto = @import("std_crypto.zig");
const net = @import("std_net.zig");
const tls = @import("std_tls.zig");
const tls_io = @import("std_tls_io.zig");
const x509 = @import("std_x509.zig");
const rootca = @import("std_rootca.zig");
const rand = @import("std_rand.zig");
const time = @import("std_time.zig");
const time_sync = @import("std_time_sync.zig");
const cache = @import("cache.zig");

pub const USER_AGENT_BASE: []const u8 = "Z98Wall/1.0";
pub const IMAGE_ACCEPT: []const u8 = "image/jpeg,image/png";
pub const MAX_DOWNLOAD: usize = 10000000;
pub const DOWNLOAD_BUF_BYTES: usize = 16 * 1024;
pub const MAX_ITEMS: usize = 64;
pub const MAX_PIXELS: i32 = 2000000;
pub const DEFAULT_API_KEY: []const u8 = "DEMO_KEY";
pub const NASA_ENDPOINT: []const u8 = "https://api.nasa.gov/planetary/apod";
pub const WIKIMEDIA_BASE: []const u8 = "https://api.wikimedia.org/feed/v1/wikipedia/en/featured/";
pub const WIKIMEDIA_API: []const u8 = "https://commons.wikimedia.org/w/api.php";
pub const WIKI_TARGET_WIDTH: i32 = 1024;
pub const WIKI_BUCKETS = [_]i32{320,640,800,1024,1280,2560};

const CONNECT_TIMEOUT_MS: u32 = 15000;
const IO_TIMEOUT_MS: u32 = 15000;
const TIME_FLOOR: i64 = 1767225600;
const TIME_SLACK: i64 = 86400;
const TIME_TIMEOUT_MS: u32 = 1500;

pub const KEEP_SLOT: usize = 0xFFFFFFFF;

pub const Mime = enum(u8) {
    unknown = 0,
    jpeg = 1,
    png = 2,
    gif = 3,
    bmp = 4,
    tga = 5,
    pnm = 6,
    unsupported = 7,
};

pub const FetchStatus = enum(u8) {
    keep = 0,
    updated = 1,
    not_modified = 2,
    err = 3,
};

pub const FetchItem = struct {
    id: [64]u8,
    id_len: usize,
    url: [512]u8,
    url_len: usize,
    title: [128]u8,
    title_len: usize,
    credit: [128]u8,
    credit_len: usize,
    width: i32,
    height: i32,
    bytes: u32,
    mime: Mime,
    source: cache.Source,
};

pub const FetchList = struct {
    items: [*]FetchItem,
    len: usize,
    cap: usize,
};

pub const FetchOutcome = struct {
    status: FetchStatus,
    filled: usize,
    slot: usize,
};

pub const Backoff = struct {
    failures: u32,
};

pub const FetchState = struct {
    last_modified: [96]u8,
    last_modified_len: usize,
    backoff: Backoff,
};

pub const ManifestFetch = enum(u8) { fetched, not_modified };

pub const OpenError = error{ Transport, OutOfMemory };

pub const TransportFactory = struct {
    state: *void,
    open_fn: fn (*void, []const u8) OpenError!http.HttpTransport,
};

pub const Client = struct {
    arena: *arena_mod.Arena,
    factory: *const TransportFactory,
    contact: []const u8,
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
    Io,
};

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

fn allocAligned(arena: *arena_mod.Arena, size: usize, alignment: usize) ?[*]u8 {
    const extra = alignment - 1;
    const raw = arena_mod.alloc(arena, size + extra) catch return null;
    const addr = @ptrToInt(raw);
    const rem = addr % alignment;
    if (rem == 0) return raw;
    return @intToPtr([*]u8, addr + (alignment - rem));
}

pub fn initList(arena: *arena_mod.Arena, cap: usize) FetchError!FetchList {
    if (cap == 0) {
        return FetchList{ .items = @intToPtr([*]FetchItem, 0), .len = 0, .cap = 0 };
    }
    const bytes = cap * @sizeOf(FetchItem);
    const raw = allocAligned(arena, bytes, 8) orelse return error.OutOfMemory;
    return FetchList{ .items = @ptrCast([*]FetchItem, raw), .len = 0, .cap = cap };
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

pub fn snapBucket(need: i32) i32 {
    var i: usize = 0;
    while (i < WIKI_BUCKETS.len) : (i += 1) {
        if (need <= WIKI_BUCKETS[i]) return WIKI_BUCKETS[i];
    }
    return WIKI_BUCKETS[WIKI_BUCKETS.len - 1];
}

// --- mime helpers -----------------------------------------------------------

fn mimeFromText(s: []const u8) Mime {
    if (s.len == 0) return .unknown;
    if (eqIgnoreCase(s, "image/jpeg") or eqIgnoreCase(s, "image/jpg") or
        eqIgnoreCase(s, "jpeg") or eqIgnoreCase(s, "jpg")) return .jpeg;
    if (eqIgnoreCase(s, "image/png") or eqIgnoreCase(s, "png")) return .png;
    if (eqIgnoreCase(s, "image/gif") or eqIgnoreCase(s, "gif")) return .gif;
    if (eqIgnoreCase(s, "image/bmp") or eqIgnoreCase(s, "image/x-bmp") or
        eqIgnoreCase(s, "bmp")) return .bmp;
    if (eqIgnoreCase(s, "image/x-tga") or eqIgnoreCase(s, "image/tga") or
        eqIgnoreCase(s, "tga")) return .tga;
    if (eqIgnoreCase(s, "image/x-portable-anymap") or eqIgnoreCase(s, "image/x-portable-pixmap") or
        eqIgnoreCase(s, "pnm") or eqIgnoreCase(s, "ppm")) return .pnm;
    return .unsupported;
}

fn extOfUrl(url: []const u8, out: []u8) []const u8 {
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

fn mimeFromUrl(url: []const u8) Mime {
    var ext_buf: [8]u8 = undefined;
    const ext = extOfUrl(url, ext_buf[0..]);
    if (ext.len == 0) return .unknown;
    if (eq(ext, "JPG") or eq(ext, "JPE")) return .jpeg;
    if (eq(ext, "PNG")) return .png;
    if (eq(ext, "GIF")) return .gif;
    if (eq(ext, "BMP")) return .bmp;
    if (eq(ext, "TGA")) return .tga;
    if (eq(ext, "PNM") or eq(ext, "PPM") or eq(ext, "PGM") or eq(ext, "PBM")) return .pnm;
    return .unsupported;
}

fn mimeExt(m: Mime) []const u8 {
    switch (m) {
        .jpeg => return "JPG",
        .png => return "PNG",
        .gif => return "GIF",
        .bmp => return "BMP",
        .tga => return "TGA",
        .pnm => return "PNM",
        else => return "",
    }
}

// --- JSON helpers -----------------------------------------------------------

fn setStr(dst: []u8, len: *usize, s: []const u8) void {
    len.* = copyInto(dst, s);
}

fn setOptString(ev: json.JsonEvent, dst: []u8, len: *usize) ParseError!void {
    switch (ev) {
        .string => |s| len.* = copyInto(dst, s),
        .null_value => len.* = 0,
        else => return error.BadSchema,
    }
}

fn setReqString(ev: json.JsonEvent, dst: []u8, len: *usize) ParseError!void {
    switch (ev) {
        .string => |s| len.* = copyInto(dst, s),
        .null_value => len.* = 0,
        else => return error.BadSchema,
    }
}

fn setI32Event(ev: json.JsonEvent, out: *i32) ParseError!void {
    switch (ev) {
        .number => |s| out.* = parse_mod.parseInt(s) orelse return error.BadSchema,
        .string => |s| out.* = parse_mod.parseInt(s) orelse return error.BadSchema,
        .null_value => out.* = 0,
        else => return error.BadSchema,
    }
}

fn setU32Event(ev: json.JsonEvent, out: *u32) ParseError!void {
    switch (ev) {
        .number => |s| out.* = parse_mod.parseUint(s) orelse return error.BadSchema,
        .string => |s| out.* = parse_mod.parseUint(s) orelse return error.BadSchema,
        .null_value => out.* = 0,
        else => return error.BadSchema,
    }
}

fn setMimeEvent(ev: json.JsonEvent, out: *Mime) ParseError!void {
    switch (ev) {
        .string => |s| out.* = mimeFromText(s),
        .null_value => out.* = .unknown,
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

fn initItem(it: *FetchItem, src: cache.Source) void {
    it.id_len = 0;
    it.url_len = 0;
    it.title_len = 0;
    it.credit_len = 0;
    it.width = 0;
    it.height = 0;
    it.bytes = 0;
    it.mime = .unknown;
    it.source = src;
}

fn pushItem(out: *FetchList, it: FetchItem) ParseError!void {
    if (out.len >= out.cap) return error.TooManyItems;
    out.items[out.len] = it;
    out.len += 1;
}

// --- static/custom schema ---------------------------------------------------

fn parseStaticItem(p: *json.Parser, arena: *arena_mod.Arena, it: *FetchItem) ParseError!void {
    while (true) {
        const ev = try json.next(p, arena);
        switch (ev) {
            .object_end => return,
            .key => |k| {
                const v = try json.next(p, arena);
                if (eq(k, "id")) {
                    try setReqString(v, it.id[0..], &it.id_len);
                } else if (eq(k, "url")) {
                    try setReqString(v, it.url[0..], &it.url_len);
                } else if (eq(k, "title")) {
                    try setOptString(v, it.title[0..], &it.title_len);
                } else if (eq(k, "credit")) {
                    try setOptString(v, it.credit[0..], &it.credit_len);
                } else if (eq(k, "width")) {
                    try setI32Event(v, &it.width);
                } else if (eq(k, "height")) {
                    try setI32Event(v, &it.height);
                } else if (eq(k, "bytes")) {
                    try setU32Event(v, &it.bytes);
                } else if (eq(k, "mime")) {
                    try setMimeEvent(v, &it.mime);
                } else {
                    try skipValue(p, arena, v);
                }
            },
            else => return error.BadSchema,
        }
    }
}

fn parseStaticImages(p: *json.Parser, arena: *arena_mod.Arena, src: cache.Source, out: *FetchList) ParseError!void {
    while (true) {
        const ev = try json.next(p, arena);
        switch (ev) {
            .array_end => return,
            .object_begin => {
                var it: FetchItem = undefined;
                initItem(&it, src);
                try parseStaticItem(p, arena, &it);
                if (it.id_len == 0 or it.url_len == 0) return error.MissingField;
                try pushItem(out, it);
            },
            else => return error.BadSchema,
        }
    }
}

fn parseStaticSource(arena: *arena_mod.Arena, body: []const u8, src: cache.Source, out: *FetchList) ParseError!void {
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
                    try parseStaticImages(&p, arena, src, out);
                } else {
                    try skipValue(&p, arena, v);
                }
            },
            else => return error.BadSchema,
        }
    }
    try expectDone(&p, arena);
}

pub fn parseStatic(arena: *arena_mod.Arena, body: []const u8, out: *FetchList) ParseError!void {
    return parseStaticSource(arena, body, .static, out);
}

// --- NASA APOD --------------------------------------------------------------
// NASA exposes media_type/URL extension and (at download) Content-Length only;
// width/height/bytes stay sentinels. Selection is always the `url` field and
// never `hdurl`; count=5&thumbs=true is in the request URL.

fn parseNasaObject(p: *json.Parser, arena: *arena_mod.Arena, out: *FetchList) ParseError!void {
    var date: []const u8 = "";
    var std_url: []const u8 = "";
    var title: []const u8 = "";
    var copyright: []const u8 = "";
    var media_type: []const u8 = "";
    while (true) {
        const ev = try json.next(p, arena);
        switch (ev) {
            .object_end => break,
            .key => |k| {
                const v = try json.next(p, arena);
                if (eq(k, "date")) {
                    try setReqStringSlice(v, &date);
                } else if (eq(k, "url")) {
                    try setReqStringSlice(v, &std_url);
                } else if (eq(k, "title")) {
                    try setReqStringSlice(v, &title);
                } else if (eq(k, "copyright")) {
                    try setOptStringSlice(v, &copyright);
                } else if (eq(k, "media_type")) {
                    try setReqStringSlice(v, &media_type);
                } else {
                    try skipValue(p, arena, v);
                }
            },
            else => return error.BadSchema,
        }
    }
    if (!eq(media_type, "image")) return;
    if (date.len == 0 or std_url.len == 0) return error.MissingField;
    var it: FetchItem = undefined;
    initItem(&it, .nasa);
    setStr(it.id[0..], &it.id_len, date);
    setStr(it.url[0..], &it.url_len, std_url);
    setStr(it.title[0..], &it.title_len, title);
    setStr(it.credit[0..], &it.credit_len, copyright);
    it.mime = mimeFromUrl(std_url);
    try pushItem(out, it);
}

fn setReqStringSlice(ev: json.JsonEvent, out: *[]const u8) ParseError!void {
    switch (ev) {
        .string => |s| out.* = s,
        .null_value => out.* = "",
        else => return error.BadSchema,
    }
}

fn setOptStringSlice(ev: json.JsonEvent, out: *[]const u8) ParseError!void {
    switch (ev) {
        .string => |s| out.* = s,
        .null_value => out.* = "",
        else => return error.BadSchema,
    }
}

pub fn parseNasa(arena: *arena_mod.Arena, body: []const u8, out: *FetchList) ParseError!void {
    out.len = 0;
    var p = json.init(body);
    const first = try json.next(&p, arena);
    switch (first) {
        .array_begin => {
            while (true) {
                const ev = try json.next(&p, arena);
                switch (ev) {
                    .array_end => break,
                    .object_begin => try parseNasaObject(&p, arena, out),
                    else => return error.BadSchema,
                }
            }
            try expectDone(&p, arena);
        },
        .object_begin => {
            try parseNasaObject(&p, arena, out);
            try expectDone(&p, arena);
        },
        else => return error.BadSchema,
    }
}

// --- Wikimedia featured + imageinfo -----------------------------------------

fn parseFeaturedImage(p: *json.Parser, arena: *arena_mod.Arena, out: *[]const u8) ParseError!void {
    while (true) {
        const ev = try json.next(p, arena);
        switch (ev) {
            .object_end => return,
            .key => |k| {
                const v = try json.next(p, arena);
                if (eq(k, "title")) {
                    try setOptStringSlice(v, out);
                } else {
                    try skipValue(p, arena, v);
                }
            },
            else => return error.BadSchema,
        }
    }
}

fn parseFeaturedTitle(arena: *arena_mod.Arena, body: []const u8, out: *[]const u8) ParseError!void {
    out.* = "";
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
                        .object_begin => try parseFeaturedImage(&p, arena, out),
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

const InfoFields = struct {
    url: []const u8,
    thumb: []const u8,
    width: i32,
    height: i32,
    thumb_width: i32,
    thumb_height: i32,
    bytes: u32,
    mime: Mime,
};

fn parseImageInfoObject(p: *json.Parser, arena: *arena_mod.Arena, inf: *InfoFields) ParseError!void {
    while (true) {
        const ev = try json.next(p, arena);
        switch (ev) {
            .object_end => return,
            .key => |k| {
                const v = try json.next(p, arena);
                if (eq(k, "url")) {
                    try setReqStringSlice(v, &inf.url);
                } else if (eq(k, "thumburl")) {
                    try setReqStringSlice(v, &inf.thumb);
                } else if (eq(k, "width")) {
                    try setI32Event(v, &inf.width);
                } else if (eq(k, "height")) {
                    try setI32Event(v, &inf.height);
                } else if (eq(k, "thumbwidth")) {
                    try setI32Event(v, &inf.thumb_width);
                } else if (eq(k, "thumbheight")) {
                    try setI32Event(v, &inf.thumb_height);
                } else if (eq(k, "size")) {
                    try setU32Event(v, &inf.bytes);
                } else if (eq(k, "mime")) {
                    try setMimeEvent(v, &inf.mime);
                } else {
                    try skipValue(p, arena, v);
                }
            },
            else => return error.BadSchema,
        }
    }
}

fn parseImageInfoArray(p: *json.Parser, arena: *arena_mod.Arena, inf: *InfoFields) ParseError!void {
    while (true) {
        const ev = try json.next(p, arena);
        switch (ev) {
            .array_end => return,
            .object_begin => try parseImageInfoObject(p, arena, inf),
            else => return error.BadSchema,
        }
    }
}

fn parseImageInfoPage(p: *json.Parser, arena: *arena_mod.Arena, inf: *InfoFields) ParseError!void {
    while (true) {
        const ev = try json.next(p, arena);
        switch (ev) {
            .object_end => return,
            .key => |k| {
                const v = try json.next(p, arena);
                if (eq(k, "imageinfo")) {
                    switch (v) {
                        .array_begin => try parseImageInfoArray(p, arena, inf),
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

fn parseImageInfoPages(p: *json.Parser, arena: *arena_mod.Arena, inf: *InfoFields) ParseError!void {
    while (true) {
        const ev = try json.next(p, arena);
        switch (ev) {
            .object_end => return,
            .key => |_| {
                const v = try json.next(p, arena);
                switch (v) {
                    .object_begin => try parseImageInfoPage(p, arena, inf),
                    else => try skipValue(p, arena, v),
                }
            },
            else => return error.BadSchema,
        }
    }
}

fn parseImageInfoQuery(p: *json.Parser, arena: *arena_mod.Arena, inf: *InfoFields) ParseError!void {
    while (true) {
        const ev = try json.next(p, arena);
        switch (ev) {
            .object_end => return,
            .key => |k| {
                const v = try json.next(p, arena);
                if (eq(k, "pages")) {
                    switch (v) {
                        .object_begin => try parseImageInfoPages(p, arena, inf),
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

fn parseImageInfoBody(arena: *arena_mod.Arena, body: []const u8, inf: *InfoFields) ParseError!void {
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
                if (eq(k, "query")) {
                    switch (v) {
                        .object_begin => try parseImageInfoQuery(&p, arena, inf),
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

// --- request URLs -----------------------------------------------------------

fn appendDec(b: *std.buf.Buf, value: usize) FetchError!void {
    var tmp: [20]u8 = undefined;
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
    var i: usize = 0;
    while (i < n) : (i += 1) {
        try std.buf.appendByte(b, tmp[n - 1 - i]);
    }
}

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
            try std.buf.append(&b, "&count=5&thumbs=true");
            return std.buf.slice(&b);
        },
        .wikimedia => {
            if (cache.httpContactSlice(cfg).len == 0) return error.Unsupported;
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
        .wikimedia => return now_unix > 0 and cache.httpContactSlice(cfg).len > 0,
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

fn userAgent(arena: *arena_mod.Arena, contact: []const u8) FetchError![]const u8 {
    var b = std.buf.init(arena);
    try std.buf.append(&b, USER_AGENT_BASE);
    if (contact.len > 0) {
        try std.buf.append(&b, " (");
        try std.buf.append(&b, contact);
        try std.buf.appendByte(&b, ')');
    }
    return std.buf.slice(&b);
}

fn requestHeaders(t: *const Client, accept: bool, storage: *[2]http.Header) FetchError![]http.Header {
    storage[0] = .{ .name = "User-Agent", .value = try userAgent(t.arena, t.contact) };
    var n: usize = 1;
    if (accept) {
        storage[1] = .{ .name = "Accept", .value = IMAGE_ACCEPT };
        n = 2;
    }
    return storage[0..n];
}

// --- HTTP fetch -------------------------------------------------------------

pub fn wikimediaFeatured(t: *const Client, cfg: *const cache.Config, st: *FetchState, now_unix: i64) FetchError![]u8 {
    if (cache.httpContactSlice(cfg).len == 0) return error.Unsupported;
    const url = try buildUrl(t.arena, cfg, now_unix);
    var hs: [2]http.Header = undefined;
    var n: usize = 1;
    hs[0] = .{ .name = "User-Agent", .value = try userAgent(t.arena, t.contact) };
    if (st.last_modified_len > 0) {
        hs[1] = .{ .name = "If-Modified-Since", .value = st.last_modified[0..st.last_modified_len] };
        n = 2;
    }
    const trans = t.factory.open_fn(t.factory.state, url) catch {
        return error.Transport;
    };
    var resp: http.Response = undefined;
    http.httpGetHeadersOver(t.arena, &trans, url, hs[0..n], &resp) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.Transport;
    };
    if (resp.status == 304) {
        const empty = arena_mod.alloc(t.arena, 0) catch return error.OutOfMemory;
        return empty[0..0];
    }
    if (resp.status < 200 or resp.status > 299) return error.HttpStatus;
    const lm = findHeader(&resp, "last-modified");
    if (lm.len > 0 and lm.len <= st.last_modified.len) {
        _ = copyInto(st.last_modified[0..], lm);
        st.last_modified_len = lm.len;
    }
    return resp.body;
}

pub fn fetchManifest(t: *const Client, cfg: *const cache.Config, st: *FetchState,
    now_unix: i64, out_body: *[]const u8) FetchError!ManifestFetch {
    if (cache.sourceValue(cfg) == .wikimedia) {
        const body = try wikimediaFeatured(t, cfg, st, now_unix);
        if (body.len == 0) return ManifestFetch.not_modified;
        out_body.* = body;
        return ManifestFetch.fetched;
    }
    const url = try buildUrl(t.arena, cfg, now_unix);
    var hs: [2]http.Header = undefined;
    var n: usize = 1;
    hs[0] = .{ .name = "User-Agent", .value = try userAgent(t.arena, t.contact) };
    if (st.last_modified_len > 0) {
        hs[1] = .{ .name = "If-Modified-Since", .value = st.last_modified[0..st.last_modified_len] };
        n = 2;
    }
    const trans = t.factory.open_fn(t.factory.state, url) catch {
        return error.Transport;
    };
    var resp: http.Response = undefined;
    http.httpGetHeadersOver(t.arena, &trans, url, hs[0..n], &resp) catch |e| {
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

pub fn wikimediaImageInfo(t: *const Client, cfg: *const cache.Config, title: []const u8, need_width: i32) FetchError!FetchItem {
    if (cache.httpContactSlice(cfg).len == 0) return error.Unsupported;
    const bucket = snapBucket(need_width);
    var b = std.buf.init(t.arena);
    try std.buf.append(&b, WIKIMEDIA_API);
    try std.buf.append(&b, "?action=query&format=json&prop=imageinfo&iiprop=url|size|mime&iiurlwidth=");
    try appendDec(&b, @intCast(usize, bucket));
    try std.buf.append(&b, "&titles=");
    const enc = http.percentEncode(t.arena, title) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.BadUrl;
    };
    try std.buf.append(&b, enc);
    const url = std.buf.slice(&b);

    var hs: [2]http.Header = undefined;
    const hdrs = try requestHeaders(t, false, &hs);
    const trans = t.factory.open_fn(t.factory.state, url) catch {
        return error.Transport;
    };
    var resp: http.Response = undefined;
    http.httpGetHeadersOver(t.arena, &trans, url, hdrs, &resp) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.Transport;
    };
    if (resp.status < 200 or resp.status > 299) return error.HttpStatus;

    var inf = InfoFields{
        .url = "",
        .thumb = "",
        .width = 0,
        .height = 0,
        .thumb_width = 0,
        .thumb_height = 0,
        .bytes = 0,
        .mime = .unknown,
    };
    parseImageInfoBody(t.arena, resp.body, &inf) catch |e| {
        return parseToFetch(e);
    };

    var it: FetchItem = undefined;
    initItem(&it, .wikimedia);
    const use_thumb = inf.thumb.len > 0;
    const chosen_url: []const u8 = if (use_thumb) inf.thumb else inf.url;
    if (chosen_url.len == 0) return error.MissingField;
    setStr(it.id[0..], &it.id_len, title);
    setStr(it.title[0..], &it.title_len, title);
    setStr(it.url[0..], &it.url_len, chosen_url);
    if (use_thumb and inf.thumb_width > 0) {
        it.width = inf.thumb_width;
        it.height = inf.thumb_height;
    } else {
        it.width = inf.width;
        it.height = inf.height;
    }
    it.bytes = if (use_thumb) 0 else inf.bytes;
    it.mime = inf.mime;
    if (it.mime == .unknown) it.mime = mimeFromUrl(chosen_url);
    return it;
}

fn parseToFetch(e: ParseError) FetchError {
    switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.OutputFull => return error.OutputFull,
        error.TooManyItems => return error.TooManyItems,
        error.TooDeep => return error.TooDeep,
        error.TooManyNodes => return error.TooManyNodes,
        error.Unsupported => return error.Unsupported,
        error.MissingField => return error.MissingField,
        error.BadSchema => return error.BadSchema,
        error.BadSyntax => return error.BadSyntax,
        else => return error.BadSyntax,
    }
}

const DlSink = struct {
    file: *file_mod.File,
    buf: []u8,
    written: usize,
    checked: bool,
    over: bool,
    io_fail: bool,
    head: *http.Response,
};

fn dlWrite(state: *void, data: []const u8) http.HttpError!void {
    const s: *DlSink = @ptrCast(*DlSink, state);
    if (!s.checked) {
        s.checked = true;
        const cl = findHeader(s.head, "content-length");
        if (cl.len > 0) {
            if (parse_mod.parseUint64(cl)) |v| {
                if (v > MAX_DOWNLOAD) {
                    s.over = true;
                    return error.TooLarge;
                }
            }
        }
    }
    if (s.written + data.len > MAX_DOWNLOAD) {
        s.over = true;
        return error.TooLarge;
    }
    var off: usize = 0;
    while (off < data.len) {
        var take: usize = data.len - off;
        if (take > s.buf.len) take = s.buf.len;
        var i: usize = 0;
        while (i < take) : (i += 1) s.buf[i] = data[off + i];
        var wrote: usize = 0;
        while (wrote < take) {
            const n = file_mod.write(s.file, s.buf[wrote..take]) catch {
                s.io_fail = true;
                return error.BadResponse;
            };
            if (n == 0) {
                s.io_fail = true;
                return error.BadResponse;
            }
            wrote += n;
        }
        off += take;
        s.written += take;
    }
}

pub fn downloadToFile(t: *const Client, url: []const u8, path: []const u8,
    buf: []u8, out_bytes: *u32, out_mime: *Mime) FetchError!void {
    if (buf.len != DOWNLOAD_BUF_BYTES) return error.OutputFull;
    var hs: [2]http.Header = undefined;
    const hdrs = try requestHeaders(t, true, &hs);
    var f = file_mod.open(t.arena, path, file_mod.Mode.Write) catch return error.Io;
    const trans = t.factory.open_fn(t.factory.state, url) catch {
        file_mod.close(&f);
        file_mod.remove(path) catch {};
        return error.Transport;
    };
    var head: http.Response = undefined;
    var sink = DlSink{
        .file = &f,
        .buf = buf,
        .written = 0,
        .checked = false,
        .over = false,
        .io_fail = false,
        .head = &head,
    };
    const rs = http.ResponseSink{ .state = @ptrCast(*void, &sink), .write_fn = dlWrite };
    http.httpGetStreamOver(t.arena, &trans, url, hdrs, &rs, &head) catch |e| {
        file_mod.close(&f);
        file_mod.remove(path) catch {};
        if (e == error.OutOfMemory) return error.OutOfMemory;
        if (sink.over or e == error.TooLarge) return error.DownloadTooLarge;
        if (sink.io_fail) return error.Io;
        return error.Transport;
    };
    file_mod.close(&f);
    if (sink.io_fail) {
        file_mod.remove(path) catch {};
        return error.Io;
    }
    if (sink.over) {
        file_mod.remove(path) catch {};
        return error.DownloadTooLarge;
    }
    if (head.status < 200 or head.status > 299) {
        file_mod.remove(path) catch {};
        return error.HttpStatus;
    }
    out_bytes.* = @intCast(u32, sink.written);
    const ct = findHeader(&head, "content-type");
    var m = mimeFromText(ct);
    if (m == .unknown) m = mimeFromUrl(url);
    out_mime.* = m;
}

fn fileCrc(arena: *arena_mod.Arena, path: []const u8, buf: []u8) FetchError!u32 {
    var f = file_mod.open(arena, path, file_mod.Mode.Read) catch return error.Io;
    var crc = crypto.crc32Init();
    var total: usize = 0;
    while (true) {
        const n = file_mod.read(&f, buf) catch {
            file_mod.close(&f);
            return error.Io;
        };
        if (n == 0) break;
        total += n;
        if (total > MAX_DOWNLOAD) {
            file_mod.close(&f);
            return error.DownloadTooLarge;
        }
        crc = crypto.crc32Update(crc, buf[0..n]);
    }
    file_mod.close(&f);
    return crypto.crc32Final(crc);
}

// --- selection and cache update ---------------------------------------------

fn metadataOk(it: *const FetchItem) bool {
    if (it.mime == .unsupported) return false;
    if (it.width < 0 or it.height < 0) return false;
    if (it.width > 0 and it.height > 0) {
        const px: i64 = @intCast(i64, it.width) * @intCast(i64, it.height);
        if (px > @intCast(i64, MAX_PIXELS)) return false;
    }
    if (@intCast(usize, it.bytes) > MAX_DOWNLOAD) return false;
    return true;
}

fn setSlot(m: *cache.Manifest, idx: u32, item: *const FetchItem, file: []const u8,
    crc: u32, out_bytes: u32, out_mime: Mime) void {
    const s = &m.slots[@intCast(usize, idx)];
    s.used = true;
    s.id_len = copyInto(s.id[0..], item.id[0..item.id_len]);
    s.file_len = copyInto(s.file[0..], file);
    s.crc = crc;
    s.fetched = cache.nextFetched(m);
    s.title_len = copyInto(s.title[0..], item.title[0..item.title_len]);
    s.credit_len = copyInto(s.credit[0..], item.credit[0..item.credit_len]);
    s.width = item.width;
    s.height = item.height;
    s.bytes = if (item.bytes > 0) item.bytes else out_bytes;
    s.mime = if (item.mime != .unknown) @intCast(u8, item.mime) else @intCast(u8, out_mime);
}

fn markFailure(st: *FetchState) void {
    _ = recordFailure(&st.backoff);
}

fn errOutcome() FetchOutcome {
    return FetchOutcome{ .status = .err, .filled = 0, .slot = KEEP_SLOT };
}

fn keepOutcome(status: FetchStatus) FetchOutcome {
    return FetchOutcome{ .status = status, .filled = 0, .slot = KEEP_SLOT };
}

pub fn fetchOnce(arena: *arena_mod.Arena, factory: *const TransportFactory,
    cfg: *const cache.Config, dir: []const u8, st: *FetchState, now_unix: i64,
    download_buf: []u8, list: *FetchList) FetchOutcome {
    var client = Client{ .arena = arena, .factory = factory, .contact = cache.httpContactSlice(cfg) };
    list.len = 0;

    var body: []const u8 = "";
    const mf = fetchManifest(&client, cfg, st, now_unix, &body) catch {
        markFailure(st);
        return errOutcome();
    };
    if (mf == .not_modified) {
        recordSuccess(&st.backoff);
        return keepOutcome(.not_modified);
    }

    switch (cache.sourceValue(cfg)) {
        .static, .custom, .nasa => {
            parseManifest(arena, cache.sourceValue(cfg), body, list) catch {
                markFailure(st);
                return errOutcome();
            };
        },
        .wikimedia => {
            var title: []const u8 = "";
            parseFeaturedTitle(arena, body, &title) catch {
                markFailure(st);
                return errOutcome();
            };
            if (title.len == 0) {
                recordSuccess(&st.backoff);
                return keepOutcome(.keep);
            }
            const item = wikimediaImageInfo(&client, cfg, title, WIKI_TARGET_WIDTH) catch {
                markFailure(st);
                return errOutcome();
            };
            if (list.cap == 0) {
                recordSuccess(&st.backoff);
                return keepOutcome(.keep);
            }
            list.items[0] = item;
            list.len = 1;
        },
        else => {
            recordSuccess(&st.backoff);
            return keepOutcome(.keep);
        },
    }

    if (list.len == 0) {
        recordSuccess(&st.backoff);
        return keepOutcome(.keep);
    }

    const m_mem = allocAligned(arena, @sizeOf(cache.Manifest), 8) orelse {
        markFailure(st);
        return errOutcome();
    };
    const m: *cache.Manifest = @ptrCast(*cache.Manifest, m_mem);
    if (!cache.loadManifest(dir, cfg.keep, m)) cache.emptyManifest(cfg.keep, m);

    var max_fill: usize = @intCast(usize, cfg.keep);
    if (max_fill > 5) max_fill = 5;
    if (max_fill == 0) {
        recordSuccess(&st.backoff);
        return keepOutcome(.keep);
    }

    var filled: usize = 0;
    var last_slot: usize = KEEP_SLOT;
    var had_candidate = false;
    var failed = false;

    var tmp_name_buf: [24]u8 = undefined;
    var tmp_path_buf: [cache.MAX_PATH]u8 = undefined;
    var fn_buf: [24]u8 = undefined;
    var fpath_buf: [cache.MAX_PATH]u8 = undefined;
    var old_path_buf: [cache.MAX_PATH]u8 = undefined;
    var old_file_buf: [cache.MAX_FILE]u8 = undefined;
    var bak_name_buf: [24]u8 = undefined;
    var bak_path_buf: [cache.MAX_PATH]u8 = undefined;
    var ext_buf: [8]u8 = undefined;

    var i: usize = 0;
    while (i < list.len and filled < max_fill) : (i += 1) {
        const item = &list.items[i];
        if (cache.findId(m, item.id[0..item.id_len]) != null) continue;
        if (!metadataOk(item)) continue;
        const slot = cache.nextFetchSlot(m) orelse break;
        had_candidate = true;
        const slot_u: u32 = @intCast(u32, slot);

        const tn_len = cache.slotFileName(slot_u, "TMP", tmp_name_buf[0..]) orelse {
            failed = true;
            continue;
        };
        const tmp_name = tmp_name_buf[0..tn_len];
        const tmp_path = cache.slotPath(dir, tmp_name, tmp_path_buf[0..]) orelse {
            failed = true;
            continue;
        };

        var out_bytes: u32 = 0;
        var out_mime: Mime = .unknown;
        downloadToFile(&client, item.url[0..item.url_len], tmp_path, download_buf, &out_bytes, &out_mime) catch {
            file_mod.remove(tmp_path) catch {};
            failed = true;
            continue;
        };
        if (out_bytes == 0) {
            file_mod.remove(tmp_path) catch {};
            failed = true;
            continue;
        }
        const crc = fileCrc(arena, tmp_path, download_buf) catch {
            file_mod.remove(tmp_path) catch {};
            failed = true;
            continue;
        };

        var ext: []const u8 = mimeExt(item.mime);
        if (ext.len == 0) ext = mimeExt(out_mime);
        if (ext.len == 0) ext = extOfUrl(item.url[0..item.url_len], ext_buf[0..]);
        const fn_len = cache.slotFileName(slot_u, ext, fn_buf[0..]) orelse {
            file_mod.remove(tmp_path) catch {};
            failed = true;
            continue;
        };
        const fname = fn_buf[0..fn_len];
        const final_path = cache.slotPath(dir, fname, fpath_buf[0..]) orelse {
            file_mod.remove(tmp_path) catch {};
            failed = true;
            continue;
        };
        const old_file = cache.slotFile(m, slot_u);
        const old_file_len = copyInto(old_file_buf[0..], old_file);
        const same_name = old_file_len > 0 and eq(old_file_buf[0..old_file_len], fname);
        var backup_path: []const u8 = "";
        var have_backup = false;
        if (same_name) {
            const bn_len = cache.slotFileName(slot_u, "BAK", bak_name_buf[0..]) orelse {
                file_mod.remove(tmp_path) catch {};
                failed = true;
                continue;
            };
            const bn = bak_name_buf[0..bn_len];
            backup_path = cache.slotPath(dir, bn, bak_path_buf[0..]) orelse {
                file_mod.remove(tmp_path) catch {};
                failed = true;
                continue;
            };
            file_mod.remove(backup_path) catch {};
        }
        if (same_name and file_mod.exists(final_path)) {
            file_mod.rename(final_path, backup_path) catch {
                file_mod.remove(tmp_path) catch {};
                failed = true;
                continue;
            };
            have_backup = true;
        } else {
            file_mod.remove(final_path) catch {};
        }
        file_mod.rename(tmp_path, final_path) catch {
            file_mod.remove(tmp_path) catch {};
            if (have_backup) file_mod.rename(backup_path, final_path) catch {};
            failed = true;
            continue;
        };
        setSlot(m, slot_u, item, fname, crc, out_bytes, out_mime);
        if (!cache.saveManifest(dir, m)) {
            file_mod.remove(final_path) catch {};
            if (have_backup) file_mod.rename(backup_path, final_path) catch {};
            markFailure(st);
            return errOutcome();
        }
        if (have_backup) {
            file_mod.remove(backup_path) catch {};
        } else if (!same_name and old_file_len > 0) {
            if (cache.slotPath(dir, old_file_buf[0..old_file_len], old_path_buf[0..])) |old_path| {
                file_mod.remove(old_path) catch {};
            }
        }
        filled += 1;
        last_slot = @intCast(usize, slot);
    }

    if (filled == 0) {
        if (failed and had_candidate) {
            markFailure(st);
            return errOutcome();
        }
        recordSuccess(&st.backoff);
        return keepOutcome(.keep);
    }
    recordSuccess(&st.backoff);
    return FetchOutcome{ .status = .updated, .filled = filled, .slot = last_slot };
}

pub fn parseManifest(arena: *arena_mod.Arena, source: cache.Source, body: []const u8, out: *FetchList) ParseError!void {
    switch (source) {
        .static => try parseStaticSource(arena, body, .static, out),
        .custom => try parseStaticSource(arena, body, .custom, out),
        .nasa => try parseNasa(arena, body, out),
        else => return error.Unsupported,
    }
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
        .offer_aes256 = false,
        .offer_pq = false,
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
