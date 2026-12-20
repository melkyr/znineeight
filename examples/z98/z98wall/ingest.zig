// ingest.zig — shared helpers for z98wall photo ingest (P5-M4C Task 14).
//
// `z98wall --ingest <file>` is spawned by the z98res 5 s inbox poll. This module
// holds the small, testable pieces: CRC dedupe against COLLECT\MANIFEST.INI,
// the 8.3 slot extension for a sniffed format, a CRC-derived slot id, and the
// optional ntfy POST over the shared M4B TLS transport helper.
//
// The ntfy hook is opt-in (`wall.ini` `ntfy_topic=`) and always uses
// `https://ntfy.sh/`; there is no plaintext HTTP path. Topic validation follows
// the service rule `[-_A-Za-z0-9]`, <=64 bytes.
//
// Z98 subset only; direct imports (no std barrel except std).

const arena_mod = @import("std_arena.zig");
const http = @import("std_http.zig");
const std_image = @import("std_image.zig");
const cache = @import("cache.zig");

pub const MAX_TOPIC: usize = 64;
pub const NTFY_BASE: []const u8 = "https://ntfy.sh/";
pub const NTFY_CONTENT_TYPE: []const u8 = "text/plain";

pub const NtfyError = error{ BadTopic, Http, OutOfMemory };

fn isTopicChar(c: u8) bool {
    if (c >= 'A' and c <= 'Z') return true;
    if (c >= 'a' and c <= 'z') return true;
    if (c >= '0' and c <= '9') return true;
    if (c == '-' or c == '_') return true;
    return false;
}

pub fn validTopic(topic: []const u8) bool {
    if (topic.len == 0 or topic.len > MAX_TOPIC) return false;
    var i: usize = 0;
    while (i < topic.len) : (i += 1) {
        if (!isTopicChar(topic[i])) return false;
    }
    return true;
}

pub fn ntfyUrl(topic: []const u8, out: []u8) ?[]const u8 {
    if (!validTopic(topic)) return null;
    const need = NTFY_BASE.len + topic.len;
    if (need > out.len) return null;
    var i: usize = 0;
    while (i < NTFY_BASE.len) : (i += 1) out[i] = NTFY_BASE[i];
    var j: usize = 0;
    while (j < topic.len) : (j += 1) out[NTFY_BASE.len + j] = topic[j];
    return out[0..need];
}

fn hexNibble(v: u32) u8 {
    if (v < 10) return @intCast(u8, '0' + v);
    return @intCast(u8, 'A' + (v - 10));
}

pub fn crcHex(crc: u32, out: []u8) ?[]const u8 {
    if (out.len < 8) return null;
    var shift: u32 = 28;
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        out[i] = hexNibble((crc >> shift) & 0xF);
        if (i < 7) shift -= 4;
    }
    return out[0..8];
}

pub fn ingestId(crc: u32, out: []u8) ?[]const u8 {
    if (out.len < 12) return null;
    out[0] = 'i';
    out[1] = 'n';
    out[2] = 'g';
    out[3] = '-';
    const hex = crcHex(crc, out[4..]) orelse return null;
    if (hex.len != 8) return null;
    return out[0..12];
}

pub fn extForFormat(fmt: std_image.SniffFormat) []const u8 {
    switch (fmt) {
        .png => return "PNG",
        .jpeg => return "JPG",
        .gif => return "GIF",
        .bmp => return "BMP",
        .tga => return "TGA",
        .pnm => return "PNM",
        else => return "",
    }
}

pub fn findCrc(m: *const cache.Manifest, crc: u32) ?u32 {
    const limit: usize = @intCast(usize, m.keep);
    var i: usize = 0;
    while (i < limit) : (i += 1) {
        if (cache.slotUsed(m, @intCast(u32, i)) and cache.slotCrc(m, @intCast(u32, i)) == crc) {
            return @intCast(u32, i);
        }
    }
    return null;
}

// POST the message body to https://ntfy.sh/<topic>. The caller supplies the
// shared TLS factory; the transport is opened with the pinned https URL, so a
// non-TLS factory would still be handed an https URL and fail before any
// plaintext request. A 2xx response is success.
pub fn sendNtfy(factory: *http.TransportFactory, topic: []const u8,
    message: []const u8, arena: *arena_mod.Arena) NtfyError!u16 {
    if (!validTopic(topic)) return error.BadTopic;
    var url_buf: [128]u8 = undefined;
    const url = ntfyUrl(topic, url_buf[0..]) orelse return error.BadTopic;
    const trans = factory.open_fn(factory.state, url) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.Http;
    };
    var resp: http.Response = undefined;
    http.httpPostOver(arena, &trans, url, message, NTFY_CONTENT_TYPE, "", &resp) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.Http;
    };
    if (resp.status < 200 or resp.status > 299) return error.Http;
    return resp.status;
}
