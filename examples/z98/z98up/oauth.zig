// oauth.zig — Google OAuth 2.0 device flow and refresh for z98up (Task 12).
//
//   POST https://oauth2.googleapis.com/device/code  (client_id, scope)
//     -> {device_code,user_code,verification_url,expires_in,interval}
//   POST https://oauth2.googleapis.com/token  (client_id, client_secret,
//        device_code, grant_type=urn:ietf:params:oauth:grant-type:device_code)
//   POST https://oauth2.googleapis.com/token  (grant_type=refresh_token,
//        refresh_token, client_id, client_secret)
//
// Poll errors: authorization_pending (retry at the current interval),
// slow_down (interval +5 s), access_denied, expired_token, invalid_client,
// invalid_grant. The poll sleep seam is replaceable so the recorded tier can
// assert the exact +5 s without wall-clock waits.
//
// The user_code is printed as prominent boxed text because the QR encodes only
// the verification URL. Tokens are never printed or formatted into an error.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const time = @import("std_time.zig");
const json = @import("std_json.zig");
const parse_mod = @import("std_parse.zig");
const http = @import("std_http.zig");

pub const DEVICE_CODE_URL: []const u8 = "https://oauth2.googleapis.com/device/code";
pub const TOKEN_URL: []const u8 = "https://oauth2.googleapis.com/token";
pub const SCOPE: []const u8 = "https://www.googleapis.com/auth/youtube";
pub const DEVICE_GRANT: []const u8 = "urn:ietf:params:oauth:grant-type:device_code";

pub const DEVICE_CAP: usize = 2048;
pub const USER_CODE_CAP: usize = 64;
pub const VERIFY_CAP: usize = 256;
pub const TOKEN_CAP: usize = 2048;
pub const SCOPE_CAP: usize = 128;
pub const TYPE_CAP: usize = 32;
pub const RESP_CAP: usize = 65536;
pub const ERROR_CAP: usize = 64;

pub const DEFAULT_INTERVAL: u32 = 5;
pub const SLOW_DOWN_ADD: u32 = 5;
pub const MAX_POLLS: u32 = 600;

pub var sleep_fn: fn (u32) void = time.sleepMs;

pub const OAuthError = error{
    BadClient,
    BadResponse,
    HttpFailed,
    OutOfMemory,
    AccessDenied,
    ExpiredToken,
    InvalidClient,
    InvalidGrant,
    AuthFailed,
    RefreshFailed,
};

pub const DeviceCode = struct {
    device_code: [DEVICE_CAP]u8,
    device_code_len: usize,
    user_code: [USER_CODE_CAP]u8,
    user_code_len: usize,
    verification_url: [VERIFY_CAP]u8,
    verification_url_len: usize,
    expires_in: u32,
    interval: u32,
};

pub const Token = struct {
    access_token: [TOKEN_CAP]u8,
    access_len: usize,
    refresh_token: [TOKEN_CAP]u8,
    refresh_len: usize,
    expires_in: u32,
    scope: [SCOPE_CAP]u8,
    scope_len: usize,
    token_type: [TYPE_CAP]u8,
    token_type_len: usize,
};

const SliceSource = struct {
    data: []const u8,
    pos: usize,
};

const BufSink = struct {
    buf: []u8,
    len: usize,
};

const Reply = struct {
    status: u16,
    body: []u8,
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

fn copyInto(dst: []u8, src: []const u8) usize {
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

fn appendByte(dst: []u8, at: *usize, c: u8) bool {
    if (at.* >= dst.len) return false;
    dst[at.*] = c;
    at.* += 1;
    return true;
}

fn sliceSourceRead(ctx: *void, dst: []u8) http.HttpError!usize {
    const s: *SliceSource = @ptrCast(*SliceSource, ctx);
    if (s.pos >= s.data.len) return 0;
    var n = s.data.len - s.pos;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = s.data[s.pos + i];
    s.pos += n;
    return n;
}

fn sinkWrite(ctx: *void, data: []const u8) http.HttpError!void {
    const s: *BufSink = @ptrCast(*BufSink, ctx);
    if (s.len + data.len > s.buf.len) return error.TooLarge;
    var i: usize = 0;
    while (i < data.len) : (i += 1) s.buf[s.len + i] = data[i];
    s.len += data.len;
}

fn appendField(arena: *arena_mod.Arena, b: *std.buf.Buf, first: *bool,
    key: []const u8, value: []const u8) OAuthError!void {
    if (!first.*) std.buf.appendByte(b, '&') catch return error.OutOfMemory;
    std.buf.append(b, key) catch return error.OutOfMemory;
    std.buf.appendByte(b, '=') catch return error.OutOfMemory;
    const enc = http.percentEncode(arena, value) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.BadClient;
    };
    std.buf.append(b, enc) catch return error.OutOfMemory;
    first.* = false;
}

fn postForm(factory: *http.TransportFactory, url: []const u8, body: []const u8,
    scratch: *arena_mod.Arena, resp_buf: []u8) OAuthError!Reply {
    arena_mod.reset(scratch);
    var t = factory.open_fn(factory.state, url) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.HttpFailed;
    };

    var no_headers: [1]http.Header = undefined;
    var sink = BufSink{ .buf = resp_buf, .len = 0 };
    var src = SliceSource{ .data = body, .pos = 0 };
    var rsrc = http.RequestSource{ .state = @ptrCast(*void, &src), .read_fn = sliceSourceRead };
    var rsink = http.ResponseSink{ .state = @ptrCast(*void, &sink), .write_fn = sinkWrite };
    var head: http.Response = undefined;
    http.httpRequestBodyOver(scratch, &t, "POST", url, no_headers[0..0], body.len,
        "application/x-www-form-urlencoded", "", &rsrc, &rsink, &head) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.HttpFailed;
    };
    return Reply{ .status = head.status, .body = resp_buf[0..sink.len] };
}

fn skipValue(p: *json.Parser, arena: *arena_mod.Arena, first: json.JsonEvent) OAuthError!void {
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
        ev = json.next(p, arena) catch return error.BadResponse;
    }
}

fn setString(dst: []u8, len: *usize, s: []const u8) OAuthError!void {
    if (s.len > dst.len) return error.BadResponse;
    len.* = copyInto(dst, s);
}

fn parseDeviceCode(body: []const u8, arena: *arena_mod.Arena, out: *DeviceCode) OAuthError!void {
    out.device_code_len = 0;
    out.user_code_len = 0;
    out.verification_url_len = 0;
    out.expires_in = 0;
    out.interval = DEFAULT_INTERVAL;
    var p = json.init(body);
    const first = json.next(&p, arena) catch return error.BadResponse;
    switch (first) {
        .object_begin => {},
        else => return error.BadResponse,
    }
    while (true) {
        const ev = json.next(&p, arena) catch return error.BadResponse;
        switch (ev) {
            .object_end => break,
            .key => |k| {
                const v = json.next(&p, arena) catch return error.BadResponse;
                if (eq(k, "device_code")) {
                    switch (v) {
                        .string => |s| try setString(out.device_code[0..], &out.device_code_len, s),
                        else => return error.BadResponse,
                    }
                } else if (eq(k, "user_code")) {
                    switch (v) {
                        .string => |s| try setString(out.user_code[0..], &out.user_code_len, s),
                        else => return error.BadResponse,
                    }
                } else if (eq(k, "verification_url")) {
                    switch (v) {
                        .string => |s| try setString(out.verification_url[0..], &out.verification_url_len, s),
                        else => return error.BadResponse,
                    }
                } else if (eq(k, "expires_in")) {
                    switch (v) {
                        .number => |s| out.expires_in = parse_mod.parseUint(s) orelse return error.BadResponse,
                        else => return error.BadResponse,
                    }
                } else if (eq(k, "interval")) {
                    switch (v) {
                        .number => |s| out.interval = parse_mod.parseUint(s) orelse return error.BadResponse,
                        else => return error.BadResponse,
                    }
                } else {
                    try skipValue(&p, arena, v);
                }
            },
            else => return error.BadResponse,
        }
    }
    if (out.device_code_len == 0 or out.user_code_len == 0 or out.verification_url_len == 0) {
        return error.BadResponse;
    }
    if (out.interval == 0) out.interval = DEFAULT_INTERVAL;
}

fn parseToken(body: []const u8, arena: *arena_mod.Arena, out: *Token) OAuthError!void {
    out.access_len = 0;
    out.refresh_len = 0;
    out.expires_in = 0;
    out.scope_len = 0;
    out.token_type_len = 0;
    var p = json.init(body);
    const first = json.next(&p, arena) catch return error.BadResponse;
    switch (first) {
        .object_begin => {},
        else => return error.BadResponse,
    }
    while (true) {
        const ev = json.next(&p, arena) catch return error.BadResponse;
        switch (ev) {
            .object_end => break,
            .key => |k| {
                const v = json.next(&p, arena) catch return error.BadResponse;
                if (eq(k, "access_token")) {
                    switch (v) {
                        .string => |s| try setString(out.access_token[0..], &out.access_len, s),
                        else => return error.BadResponse,
                    }
                } else if (eq(k, "refresh_token")) {
                    switch (v) {
                        .string => |s| try setString(out.refresh_token[0..], &out.refresh_len, s),
                        else => return error.BadResponse,
                    }
                } else if (eq(k, "expires_in")) {
                    switch (v) {
                        .number => |s| out.expires_in = parse_mod.parseUint(s) orelse return error.BadResponse,
                        else => return error.BadResponse,
                    }
                } else if (eq(k, "scope")) {
                    switch (v) {
                        .string => |s| try setString(out.scope[0..], &out.scope_len, s),
                        else => return error.BadResponse,
                    }
                } else if (eq(k, "token_type")) {
                    switch (v) {
                        .string => |s| try setString(out.token_type[0..], &out.token_type_len, s),
                        else => return error.BadResponse,
                    }
                } else {
                    try skipValue(&p, arena, v);
                }
            },
            else => return error.BadResponse,
        }
    }
    if (out.access_len == 0) return error.BadResponse;
}

fn errorString(body: []const u8, arena: *arena_mod.Arena, out: []u8) []const u8 {
    var p = json.init(body);
    const first = json.next(&p, arena) catch return "";
    switch (first) {
        .object_begin => {},
        else => return "",
    }
    while (true) {
        const ev = json.next(&p, arena) catch return "";
        switch (ev) {
            .object_end => return "",
            .key => |k| {
                const v = json.next(&p, arena) catch return "";
                if (eq(k, "error")) {
                    switch (v) {
                        .string => |s| {
                            const n = copyInto(out, s);
                            return out[0..n];
                        },
                        else => return "",
                    }
                }
                skipValue(&p, arena, v) catch return "";
            },
            else => return "",
        }
    }
    return "";
}

pub fn requestDeviceCode(factory: *http.TransportFactory, client_id: []const u8,
    scratch: *arena_mod.Arena, arena: *arena_mod.Arena, out: *DeviceCode) OAuthError!void {
    if (client_id.len == 0) return error.BadClient;
    var b = std.buf.init(arena);
    var first = true;
    try appendField(arena, &b, &first, "client_id", client_id);
    try appendField(arena, &b, &first, "scope", SCOPE);
    const body = std.buf.slice(&b);
    const resp = arena_mod.alloc(arena, RESP_CAP) catch return error.OutOfMemory;
    const r = try postForm(factory, DEVICE_CODE_URL, body, scratch, resp[0..RESP_CAP]);
    if (r.status != 200) return error.AuthFailed;
    try parseDeviceCode(r.body, scratch, out);
}

pub fn pollDeviceToken(factory: *http.TransportFactory, client_id: []const u8,
    client_secret: []const u8, device_code: []const u8, base_interval: u32,
    expires_in: u32, scratch: *arena_mod.Arena, arena: *arena_mod.Arena,
    out: *Token) OAuthError!void {
    if (client_id.len == 0 or device_code.len == 0) return error.BadClient;
    var interval = base_interval;
    if (interval == 0) interval = DEFAULT_INTERVAL;

    var b = std.buf.init(arena);
    var first = true;
    try appendField(arena, &b, &first, "client_id", client_id);
    if (client_secret.len > 0) {
        try appendField(arena, &b, &first, "client_secret", client_secret);
    }
    try appendField(arena, &b, &first, "device_code", device_code);
    try appendField(arena, &b, &first, "grant_type", DEVICE_GRANT);
    const body = std.buf.slice(&b);

    const resp = arena_mod.alloc(arena, RESP_CAP) catch return error.OutOfMemory;
    var maxp: u32 = MAX_POLLS;
    if (expires_in > 0) {
        maxp = expires_in / interval + 1;
        if (maxp > MAX_POLLS) maxp = MAX_POLLS;
        if (maxp == 0) maxp = 1;
    }

    var poll: u32 = 0;
    while (poll < maxp) : (poll += 1) {
        const r = try postForm(factory, TOKEN_URL, body, scratch, resp[0..RESP_CAP]);
        if (r.status == 200) {
            parseToken(r.body, scratch, out) catch return error.AuthFailed;
            return;
        }
        var errbuf: [ERROR_CAP]u8 = undefined;
        const err = errorString(r.body, scratch, errbuf[0..]);
        if (eq(err, "authorization_pending")) {
            sleep_fn(interval * 1000);
            continue;
        }
        if (eq(err, "slow_down")) {
            interval += SLOW_DOWN_ADD;
            sleep_fn(interval * 1000);
            continue;
        }
        if (eq(err, "access_denied")) return error.AccessDenied;
        if (eq(err, "expired_token")) return error.ExpiredToken;
        if (eq(err, "invalid_client")) return error.InvalidClient;
        if (eq(err, "invalid_grant")) return error.InvalidGrant;
        return error.AuthFailed;
    }
    return error.ExpiredToken;
}

pub fn refreshSession(factory: *http.TransportFactory, client_id: []const u8,
    client_secret: []const u8, refresh_token: []const u8,
    scratch: *arena_mod.Arena, arena: *arena_mod.Arena, out: *Token) OAuthError!void {
    if (client_id.len == 0 or refresh_token.len == 0) return error.RefreshFailed;
    var b = std.buf.init(arena);
    var first = true;
    try appendField(arena, &b, &first, "client_id", client_id);
    if (client_secret.len > 0) {
        try appendField(arena, &b, &first, "client_secret", client_secret);
    }
    try appendField(arena, &b, &first, "grant_type", "refresh_token");
    try appendField(arena, &b, &first, "refresh_token", refresh_token);
    const body = std.buf.slice(&b);
    const resp = arena_mod.alloc(arena, RESP_CAP) catch return error.OutOfMemory;
    const r = try postForm(factory, TOKEN_URL, body, scratch, resp[0..RESP_CAP]);
    if (r.status != 200) {
        var errbuf: [ERROR_CAP]u8 = undefined;
        const err = errorString(r.body, scratch, errbuf[0..]);
        if (eq(err, "invalid_grant")) return error.InvalidGrant;
        if (eq(err, "invalid_client")) return error.InvalidClient;
        return error.RefreshFailed;
    }
    parseToken(r.body, scratch, out) catch return error.RefreshFailed;
    if (out.refresh_len == 0) {
        out.refresh_len = copyInto(out.refresh_token[0..], refresh_token);
    }
}

// Prominent user_code text: the raw code plus a boxed, spaced rendering. The
// QR is of the verification URL only, so the code must be readable as text.
pub fn bannerUserCode(code: []const u8, out: []u8) ?[]const u8 {
    if (code.len == 0) return null;
    var at: usize = 0;
    if (!appendStr(out, &at, "user_code: ")) return null;
    if (!appendStr(out, &at, code)) return null;
    if (!appendStr(out, &at, "\n")) return null;

    const spaced: usize = code.len * 2 - 1;
    const width: usize = spaced + 4;
    if (!appendByte(out, &at, '+')) return null;
    var i: usize = 0;
    while (i < width) : (i += 1) {
        if (!appendByte(out, &at, '-')) return null;
    }
    if (!appendStr(out, &at, "+\n|  ")) return null;
    i = 0;
    while (i < code.len) : (i += 1) {
        if (i > 0) {
            if (!appendByte(out, &at, ' ')) return null;
        }
        if (!appendByte(out, &at, code[i])) return null;
    }
    if (!appendStr(out, &at, "  |\n+")) return null;
    i = 0;
    while (i < width) : (i += 1) {
        if (!appendByte(out, &at, '-')) return null;
    }
    if (!appendStr(out, &at, "+\n")) return null;
    return out[0..at];
}
