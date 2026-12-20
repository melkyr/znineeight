const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const state_mod = @import("std_state.zig");
const parse_mod = @import("std_parse.zig");
const xml = @import("std_xml.zig");
const store_big = @import("../common/store_big.zig");

pub const MAX_FEEDS: usize = 64;
pub const MAX_ITEMS_PER_FEED: usize = 200;
pub const CACHE_BUDGET_BYTES: usize = 512 * 1024;
pub const MAX_STATUS: usize = 16;
pub const PATH_BUF: usize = 512;
const STATE_BODY_MAX: usize = 4096;
const SIBLING_BUF: usize = 512;
const CACHE_RAW_MAX: usize = store_big.MAX_BIG_BYTES + 64;
pub const FeedError = error{
    OutOfMemory,
    TooLarge,
    ReadFailed,
    WriteFailed,
    CrcMismatch,
    RenameFailed,
    Malformed,
    BadUtf8,
    BadValue,
    DuplicateUrl,
    TooManyFeeds,
    BadIndex,
    NotFound,
};

pub const FeedMeta = struct {
    id: []const u8,
    url: []const u8,
    title: []const u8,
};

pub const FeedList = struct {
    feeds: [MAX_FEEDS]FeedMeta,
    len: usize,
};

pub const Item = struct {
    id: []const u8,
    published_unix: i64,
    flags: u32,
    title: []const u8,
    link: []const u8,
    summary: []const u8,
};

pub const NewItem = struct {
    id: []const u8,
    published_unix: i64,
    title: []const u8,
    link: []const u8,
    summary: []const u8,
};

pub const FeedStatus = struct {
    status: [MAX_STATUS]u8,
    status_len: usize,
    failures: u32,
};

pub const RefreshState = struct {
    version: u32,
    last_attempt_unix: i64,
    last_success_unix: i64,
    feeds: [MAX_FEEDS]FeedStatus,
    count: usize,
};

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn startsWith(s: []const u8, p: []const u8) bool {
    if (p.len > s.len) return false;
    return eq(s[0..p.len], p);
}

fn endsWith(s: []const u8, p: []const u8) bool {
    if (p.len > s.len) return false;
    return eq(s[s.len - p.len ..], p);
}

fn findSub(hay: []const u8, needle: []const u8, from: usize) usize {
    if (needle.len == 0) return from;
    if (from + needle.len > hay.len) return hay.len;
    var i = from;
    while (i + needle.len <= hay.len) : (i += 1) {
        if (eq(hay[i .. i + needle.len], needle)) return i;
    }
    return hay.len;
}

fn joinPath(dir: []const u8, name: []const u8, out: []u8) ?[]const u8 {
    var sep = false;
    if (dir.len > 0) {
        const last = dir[dir.len - 1];
        if (last != '/' and last != '\\') sep = true;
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
        out[at] = '/';
        if (@isWindows()) out[at] = '\\';
        at += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        out[at] = name[i];
        at += 1;
    }
    return out[0..need];
}

fn feedsName() []const u8 {
    return "feeds.ini";
}

fn cacheName(index: u32, out: []u8) ?[]const u8 {
    if (out.len < 12) return null;
    out[0] = 'f';
    out[1] = 'e';
    out[2] = 'e';
    out[3] = 'd';
    out[4] = @intCast(u8, '0' + (index / 100) % 10);
    out[5] = @intCast(u8, '0' + (index / 10) % 10);
    out[6] = @intCast(u8, '0' + index % 10);
    out[7] = '.';
    out[8] = 'd';
    out[9] = 'a';
    out[10] = 't';
    return out[0..11];
}

fn stateName() []const u8 {
    return "refresh.state";
}

fn feedsPath(base: []const u8, out: []u8) FeedError![]const u8 {
    return joinPath(base, feedsName(), out) orelse return error.BadValue;
}

fn cachePath(base: []const u8, index: u32, out: []u8) FeedError![]const u8 {
    var name: [16]u8 = undefined;
    const nm = cacheName(index, name[0..]) orelse return error.BadValue;
    return joinPath(base, nm, out) orelse return error.BadValue;
}

fn statePath(base: []const u8, out: []u8) FeedError![]const u8 {
    return joinPath(base, stateName(), out) orelse return error.BadValue;
}

fn sibling(path: []const u8, ext: []const u8, out: []u8) ?[]const u8 {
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

fn mapBig(e: store_big.StoreError) FeedError {
    if (e == error.OutOfMemory) return error.OutOfMemory;
    if (e == error.TooLarge) return error.TooLarge;
    if (e == error.ReadFailed) return error.ReadFailed;
    if (e == error.WriteFailed) return error.WriteFailed;
    if (e == error.CrcMismatch) return error.CrcMismatch;
    return error.RenameFailed;
}

fn mapState(e: state_mod.StateError) FeedError {
    if (e == error.OutOfMemory) return error.OutOfMemory;
    if (e == error.ReadFailed) return error.ReadFailed;
    if (e == error.WriteFailed) return error.WriteFailed;
    if (e == error.CrcMismatch) return error.CrcMismatch;
    return error.RenameFailed;
}

fn allocAligned(arena: *arena_mod.Arena, size: usize, alignment: usize) ?[*]u8 {
    const extra = alignment - 1;
    const raw = arena_mod.alloc(arena, size + extra) catch return null;
    const addr = @ptrToInt(raw);
    const rem = addr % alignment;
    if (rem == 0) return raw;
    return @intToPtr([*]u8, addr + (alignment - rem));
}

fn validText(s: []const u8) bool {
    if (!xml.validateUtf8(s)) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == '\n' or s[i] == '\r') return false;
    }
    return true;
}

fn u32Digits(v0: u32) usize {
    var v = v0;
    var n: usize = 1;
    while (v >= 10) : (v /= 10) n += 1;
    return n;
}

fn appendStr(dst: []u8, at: *usize, s: []const u8) bool {
    if (at.* + s.len > dst.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) dst[at.* + i] = s[i];
    at.* += s.len;
    return true;
}

fn appendU32(dst: []u8, at: *usize, v: u32) bool {
    var tmp: [12]u8 = undefined;
    const s = parse_mod.utoa(tmp[0..], v);
    return appendStr(dst, at, s);
}

fn appendI64(dst: []u8, at: *usize, v: i64) bool {
    var tmp: [24]u8 = undefined;
    const s = parse_mod.itoa64(tmp[0..], v);
    return appendStr(dst, at, s);
}

fn appendByte(dst: []u8, at: *usize, c: u8) bool {
    if (at.* >= dst.len) return false;
    dst[at.*] = c;
    at.* += 1;
    return true;
}

fn i64Digits(v: i64) usize {
    var tmp: [24]u8 = undefined;
    const s = parse_mod.itoa64(tmp[0..], v);
    return s.len;
}

fn cacheBodyLen(items: []const Item) usize {
    var total: usize = 0;
    var k: usize = 0;
    while (k < items.len) : (k += 1) {
        const it = &items[k];
        total += encodedFieldLen(it.id);
        total += 1;
        total += i64Digits(it.published_unix);
        total += 1;
        total += u32Digits(it.flags);
        total += 1;
        total += encodedFieldLen(it.title);
        total += 1;
        total += encodedFieldLen(it.link);
        total += 1;
        total += encodedFieldLen(it.summary);
        total += 1;
    }
    return total;
}

fn encodedFieldLen(field: []const u8) usize {
    var n: usize = 0;
    var i: usize = 0;
    while (i < field.len) : (i += 1) {
        const c = field[i];
        if (c == '\\' or c == '\t' or c == '\n' or c == '\r') {
            n += 2;
        } else if (c < 0x20 or c == 0x7F) {
            n += 4;
        } else {
            n += 1;
        }
    }
    return n;
}

fn hexByte(c: u8) u8 {
    if (c < 10) return c + '0';
    return c - 10 + 'a';
}

fn encodeField(field: []const u8, dst: []u8, at: *usize) void {
    var i: usize = 0;
    while (i < field.len) : (i += 1) {
        const c = field[i];
        if (c == '\\') {
            dst[at.*] = '\\';
            dst[at.* + 1] = '\\';
            at.* += 2;
        } else if (c == '\t') {
            dst[at.*] = '\\';
            dst[at.* + 1] = 't';
            at.* += 2;
        } else if (c == '\n') {
            dst[at.*] = '\\';
            dst[at.* + 1] = 'n';
            at.* += 2;
        } else if (c == '\r') {
            dst[at.*] = '\\';
            dst[at.* + 1] = 'r';
            at.* += 2;
        } else if (c < 0x20 or c == 0x7F) {
            dst[at.*] = '\\';
            dst[at.* + 1] = 'x';
            dst[at.* + 2] = hexByte(c >> 4);
            dst[at.* + 3] = hexByte(c & 15);
            at.* += 4;
        } else {
            dst[at.*] = c;
            at.* += 1;
        }
    }
}

fn encodeCacheBody(arena: *arena_mod.Arena, items: []const Item) FeedError![]u8 {
    const need = cacheBodyLen(items);
    const raw = arena_mod.alloc(arena, need + 1) catch return error.OutOfMemory;
    const out = raw[0 .. need + 1];
    var at: usize = 0;
    var k: usize = 0;
    while (k < items.len) : (k += 1) {
        const it = &items[k];
        encodeField(it.id, out, &at);
        out[at] = '\t';
        at += 1;
        var nbuf: [24]u8 = undefined;
        const ps = parse_mod.itoa64(nbuf[0..], it.published_unix);
        var j: usize = 0;
        while (j < ps.len) : (j += 1) {
            out[at] = ps[j];
            at += 1;
        }
        out[at] = '\t';
        at += 1;
        var fbuf: [12]u8 = undefined;
        const fs = parse_mod.utoa(fbuf[0..], it.flags);
        j = 0;
        while (j < fs.len) : (j += 1) {
            out[at] = fs[j];
            at += 1;
        }
        out[at] = '\t';
        at += 1;
        encodeField(it.title, out, &at);
        out[at] = '\t';
        at += 1;
        encodeField(it.link, out, &at);
        out[at] = '\t';
        at += 1;
        encodeField(it.summary, out, &at);
        out[at] = '\n';
        at += 1;
    }
    return out[0..at];
}

fn hexVal(c: u8) ?u8 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'f') return c - 'a' + 10;
    if (c >= 'A' and c <= 'F') return c - 'A' + 10;
    return null;
}

fn decodeField(seg: []u8, out_len: *usize) bool {
    var r: usize = 0;
    var w: usize = 0;
    while (r < seg.len) {
        const c = seg[r];
        if (c == '\\') {
            r += 1;
            if (r >= seg.len) return false;
            const e = seg[r];
            if (e == '\\') {
                seg[w] = '\\';
                w += 1;
                r += 1;
            } else if (e == 't') {
                seg[w] = '\t';
                w += 1;
                r += 1;
            } else if (e == 'n') {
                seg[w] = '\n';
                w += 1;
                r += 1;
            } else if (e == 'r') {
                seg[w] = '\r';
                w += 1;
                r += 1;
            } else if (e == 'x') {
                if (r + 2 >= seg.len) return false;
                const hi = hexVal(seg[r + 1]) orelse return false;
                const lo = hexVal(seg[r + 2]) orelse return false;
                seg[w] = (hi << 4) | lo;
                w += 1;
                r += 3;
            } else {
                return false;
            }
        } else {
            if (c < 0x20 or c == 0x7F) return false;
            seg[w] = c;
            w += 1;
            r += 1;
        }
    }
    out_len.* = w;
    return true;
}

fn parseCacheBody(arena: *arena_mod.Arena, body: []u8, out_items: *[]Item) FeedError!void {
    var count: usize = 0;
    if (body.len > 0) {
        if (body[body.len - 1] != '\n') return error.Malformed;
        var i: usize = 0;
        while (i < body.len) : (i += 1) {
            if (body[i] == '\n') count += 1;
        }
    }
    if (count > MAX_ITEMS_PER_FEED) return error.TooLarge;
    const raw = allocAligned(arena, count * @sizeOf(Item), 8) orelse return error.OutOfMemory;
    const items = @ptrCast([*]Item, raw)[0..count];
    if (count == 0) {
        out_items.* = items;
        return;
    }
    var pos: usize = 0;
    var idx: usize = 0;
    while (idx < count) : (idx += 1) {
        var end = pos;
        while (end < body.len and body[end] != '\n') : (end += 1) {}
        const line = body[pos..end];
        pos = end + 1;
        var starts: [6]usize = undefined;
        var lens: [6]usize = undefined;
        var fpos: usize = 0;
        var fi: usize = 0;
        while (fi < 6) : (fi += 1) {
            var fend = fpos;
            while (fend < line.len and line[fend] != '\t') : (fend += 1) {}
            if (fi < 5) {
                if (fend >= line.len) return error.Malformed;
            } else {
                if (fend != line.len) return error.Malformed;
            }
            var seg = line[fpos..fend];
            var dlen: usize = 0;
            if (!decodeField(seg, &dlen)) return error.Malformed;
            starts[fi] = fpos;
            lens[fi] = dlen;
            fpos = fend + 1;
        }
        const id = line[starts[0] .. starts[0] + lens[0]];
        const pub_s = line[starts[1] .. starts[1] + lens[1]];
        const flags_s = line[starts[2] .. starts[2] + lens[2]];
        const title = line[starts[3] .. starts[3] + lens[3]];
        const link = line[starts[4] .. starts[4] + lens[4]];
        const summary = line[starts[5] .. starts[5] + lens[5]];
        if (id.len == 0) return error.Malformed;
        if (!xml.validateUtf8(id) or !xml.validateUtf8(title) or !xml.validateUtf8(link) or !xml.validateUtf8(summary)) return error.BadUtf8;
        const pubv = parse_mod.parseInt64(pub_s) orelse return error.Malformed;
        const flagv = parse_mod.parseUint(flags_s) orelse return error.Malformed;
        items[idx] = Item{
            .id = id,
            .published_unix = pubv,
            .flags = flagv,
            .title = title,
            .link = link,
            .summary = summary,
        };
    }
    out_items.* = items;
}

pub fn loadCache(arena: *arena_mod.Arena, base: []const u8, index: u32, out_items: *[]Item) FeedError!void {
    var pbuf: [PATH_BUF]u8 = undefined;
    const path = try cachePath(base, index, pbuf[0..]);
    if (!file_mod.exists(path)) {
        const raw = allocAligned(arena, 0, 8) orelse return error.OutOfMemory;
        out_items.* = @ptrCast([*]Item, raw)[0..0];
        return;
    }
    const body = store_big.readBig(arena, path) catch |e| return mapBig(e);
    return parseCacheBody(arena, body, out_items);
}

fn victimIndex(items: []const Item, count: usize) usize {
    var i: usize = 0;
    while (i < count) : (i += 1) {
        if ((items[i].flags & 1) != 0) return i;
    }
    i = 0;
    while (i < count) : (i += 1) {
        if ((items[i].flags & 1) == 0) return i;
    }
    return 0;
}

fn removeAt(items: []Item, count: *usize, idx: usize) void {
    var i = idx;
    while (i + 1 < count.*) : (i += 1) {
        items[i] = items[i + 1];
    }
    count.* -= 1;
}

pub fn saveCache(arena: *arena_mod.Arena, base: []const u8, index: u32, items: []const Item) FeedError!void {
    var pbuf: [PATH_BUF]u8 = undefined;
    const path = try cachePath(base, index, pbuf[0..]);
    const body = try encodeCacheBody(arena, items);
    store_big.writeBig(path, body) catch |e| return mapBig(e);
}

pub fn saveCacheFitted(arena: *arena_mod.Arena, base: []const u8, index: u32, items: []Item) FeedError!usize {
    var count = items.len;
    while (count > MAX_ITEMS_PER_FEED or (count > 0 and cacheBodyLen(items[0..count]) > store_big.MAX_BIG_BYTES)) {
        const v = victimIndex(items[0..count], count);
        removeAt(items, &count, v);
        if (count == 0) break;
    }
    var pbuf: [PATH_BUF]u8 = undefined;
    const path = try cachePath(base, index, pbuf[0..]);
    const body = try encodeCacheBody(arena, items[0..count]);
    store_big.writeBig(path, body) catch |e| return mapBig(e);
    return count;
}

pub fn mergeItems(arena: *arena_mod.Arena, old: []const Item, incoming: []const NewItem) FeedError![]Item {
    const cap = old.len + incoming.len;
    if (cap == 0) {
        const raw = allocAligned(arena, 0, 8) orelse return error.OutOfMemory;
        return @ptrCast([*]Item, raw)[0..0];
    }
    const raw = allocAligned(arena, cap * @sizeOf(Item), 8) orelse return error.OutOfMemory;
    const items = @ptrCast([*]Item, raw)[0..cap];
    var count: usize = 0;
    var i: usize = 0;
    while (i < old.len) : (i += 1) {
        items[count] = old[i];
        count += 1;
    }
    i = 0;
    while (i < incoming.len) : (i += 1) {
        const inc = &incoming[i];
        var found: i32 = -1;
        var j: usize = 0;
        while (j < count) : (j += 1) {
            if (eq(items[j].id, inc.id)) {
                found = @intCast(i32, j);
                break;
            }
        }
        if (found >= 0) {
            const at: usize = @intCast(usize, found);
            items[at].published_unix = inc.published_unix;
            items[at].title = inc.title;
            items[at].link = inc.link;
            items[at].summary = inc.summary;
        } else {
            items[count] = Item{
                .id = inc.id,
                .published_unix = inc.published_unix,
                .flags = 0,
                .title = inc.title,
                .link = inc.link,
                .summary = inc.summary,
            };
            count += 1;
        }
    }
    while (count > MAX_ITEMS_PER_FEED) {
        const v = victimIndex(items[0..count], count);
        removeAt(items, &count, v);
    }
    return items[0..count];
}

pub fn markRead(arena: *arena_mod.Arena, base: []const u8, feed_index: u32, line_index: u32, read: bool) FeedError!void {
    var items: []Item = undefined;
    try loadCache(arena, base, feed_index, &items);
    const at: usize = @intCast(usize, line_index);
    if (at >= items.len) return error.BadIndex;
    if (read) {
        items[at].flags = items[at].flags | 1;
    } else {
        items[at].flags = items[at].flags & 4294967294;
    }
    return saveCache(arena, base, feed_index, items);
}

pub fn markAllRead(arena: *arena_mod.Arena, base: []const u8, feed_index: u32) FeedError!void {
    var items: []Item = undefined;
    try loadCache(arena, base, feed_index, &items);
    var i: usize = 0;
    while (i < items.len) : (i += 1) {
        items[i].flags = items[i].flags | 1;
    }
    return saveCache(arena, base, feed_index, items);
}

pub fn unreadCount(items: []const Item) u32 {
    var c: u32 = 0;
    var i: usize = 0;
    while (i < items.len) : (i += 1) {
        if ((items[i].flags & 1) == 0) c += 1;
    }
    return c;
}

fn fnvHex16(s1: []const u8, s2: []const u8, out: *[16]u8) void {
    var h: u64 = 14695981039346656037;
    var i: usize = 0;
    while (i < s1.len) : (i += 1) {
        h = (h ^ @intCast(u64, s1[i])) *% 1099511628211;
    }
    h = (h ^ @intCast(u64, 0)) *% 1099511628211;
    i = 0;
    while (i < s2.len) : (i += 1) {
        h = (h ^ @intCast(u64, s2[i])) *% 1099511628211;
    }
    var j: usize = 0;
    while (j < 16) : (j += 1) {
        const shift: u6 = @intCast(u6, (15 - j) * 4);
        const nib: u8 = @intCast(u8, (h >> shift) & 15);
        out[j] = hexByte(nib);
    }
}

pub fn computeItemId(arena: *arena_mod.Arena, title: []const u8, link: []const u8, guid: []const u8, published_raw: []const u8) FeedError![]const u8 {
    if (guid.len > 0) return guid;
    if (link.len > 0) return link;
    const raw = arena_mod.alloc(arena, 16) catch return error.OutOfMemory;
    var buf: [16]u8 = undefined;
    fnvHex16(title, published_raw, &buf);
    var i: usize = 0;
    while (i < 16) : (i += 1) raw[i] = buf[i];
    return raw[0..16];
}

fn fnvHex16Single(s: []const u8, out: *[16]u8) void {
    var h: u64 = 14695981039346656037;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        h = (h ^ @intCast(u64, s[i])) *% 1099511628211;
    }
    var j: usize = 0;
    while (j < 16) : (j += 1) {
        const shift: u6 = @intCast(u6, (15 - j) * 4);
        const nib: u8 = @intCast(u8, (h >> shift) & 15);
        out[j] = hexByte(nib);
    }
}

fn feedIdForUrl(arena: *arena_mod.Arena, url: []const u8) FeedError![]const u8 {
    const raw = arena_mod.alloc(arena, 16) catch return error.OutOfMemory;
    var buf: [16]u8 = undefined;
    fnvHex16Single(url, &buf);
    var i: usize = 0;
    while (i < 16) : (i += 1) raw[i] = buf[i];
    return raw[0..16];
}

fn parseFeedsBody(body: []const u8, out: *FeedList) FeedError!void {
    out.len = 0;
    var pos: usize = 0;
    var have_section = false;
    var flags: u8 = 0;
    var cur: usize = 0;
    while (pos < body.len) {
        var end = pos;
        while (end < body.len and body[end] != '\n') : (end += 1) {}
        const line = body[pos..end];
        if (end < body.len) pos = end + 1 else pos = end;
        if (line.len == 0) continue;
        var ci: usize = 0;
        while (ci < line.len) : (ci += 1) {
            if (line[ci] == '\r') return error.Malformed;
        }
        if (line[0] == '[') {
            if (have_section and (flags & 7) != 7) return error.Malformed;
            if (line[line.len - 1] != ']') return error.Malformed;
            const inner = line[1 .. line.len - 1];
            if (!startsWith(inner, "feed.")) return error.Malformed;
            const digits = inner[5..];
            if (digits.len == 0) return error.Malformed;
            const v = parse_mod.parseUint(digits) orelse return error.Malformed;
            if (v != @intCast(u32, out.len)) return error.Malformed;
            if (out.len >= MAX_FEEDS) return error.TooManyFeeds;
            const idx = out.len;
            out.feeds[idx] = FeedMeta{ .id = "", .url = "", .title = "" };
            out.len += 1;
            cur = idx;
            flags = 0;
            have_section = true;
        } else {
            if (!have_section) return error.Malformed;
            const eq_at = findSub(line, "=", 0);
            if (eq_at >= line.len) return error.Malformed;
            const key = line[0..eq_at];
            const val = line[eq_at + 1 ..];
            if (!validText(val)) {
                if (!xml.validateUtf8(val)) return error.BadUtf8;
                return error.BadValue;
            }
            if (eq(key, "id")) {
                if ((flags & 1) != 0 or val.len == 0) return error.Malformed;
                out.feeds[cur].id = val;
                flags = flags | 1;
            } else if (eq(key, "url")) {
                if ((flags & 2) != 0 or val.len == 0) return error.Malformed;
                out.feeds[cur].url = val;
                flags = flags | 2;
            } else if (eq(key, "title")) {
                if ((flags & 4) != 0) return error.Malformed;
                out.feeds[cur].title = val;
                flags = flags | 4;
            } else {
                return error.Malformed;
            }
        }
    }
    if (have_section and (flags & 7) != 7) return error.Malformed;
    var i: usize = 0;
    while (i < out.len) : (i += 1) {
        var j = i + 1;
        while (j < out.len) : (j += 1) {
            if (eq(out.feeds[i].url, out.feeds[j].url)) return error.DuplicateUrl;
        }
    }
}

pub fn loadFeeds(arena: *arena_mod.Arena, base: []const u8, out: *FeedList) FeedError!void {
    out.len = 0;
    var pbuf: [PATH_BUF]u8 = undefined;
    const path = try feedsPath(base, pbuf[0..]);
    if (!file_mod.exists(path)) return;
    const body = store_big.readBig(arena, path) catch |e| return mapBig(e);
    return parseFeedsBody(body, out);
}

fn saveFeedsWith(arena: *arena_mod.Arena, base: []const u8, list: *const FeedList, io: *const store_big.StoreIo) FeedError!void {
    if (list.len > MAX_FEEDS) return error.TooManyFeeds;
    var need: usize = 0;
    var i: usize = 0;
    while (i < list.len) : (i += 1) {
        const f = &list.feeds[i];
        if (!xml.validateUtf8(f.id) or !xml.validateUtf8(f.url) or !xml.validateUtf8(f.title)) return error.BadUtf8;
        if (!validText(f.id) or !validText(f.url) or !validText(f.title)) return error.BadValue;
        if (f.id.len == 0 or f.url.len == 0) return error.BadValue;
        need += 8 + u32Digits(@intCast(u32, i));
        need += 3 + f.id.len + 1;
        need += 4 + f.url.len + 1;
        need += 6 + f.title.len + 1;
        if (need > store_big.MAX_BIG_BYTES) return error.TooLarge;
    }
    const raw = arena_mod.alloc(arena, need + 1) catch return error.OutOfMemory;
    const out = raw[0 .. need + 1];
    var at: usize = 0;
    i = 0;
    while (i < list.len) : (i += 1) {
        const f = &list.feeds[i];
        if (!appendStr(out, &at, "[feed.")) return error.TooLarge;
        if (!appendU32(out, &at, @intCast(u32, i))) return error.TooLarge;
        if (!appendStr(out, &at, "]\nid=")) return error.TooLarge;
        if (!appendStr(out, &at, f.id)) return error.TooLarge;
        if (!appendStr(out, &at, "\nurl=")) return error.TooLarge;
        if (!appendStr(out, &at, f.url)) return error.TooLarge;
        if (!appendStr(out, &at, "\ntitle=")) return error.TooLarge;
        if (!appendStr(out, &at, f.title)) return error.TooLarge;
        if (!appendByte(out, &at, '\n')) return error.TooLarge;
    }
    var pbuf: [PATH_BUF]u8 = undefined;
    const path = try feedsPath(base, pbuf[0..]);
    store_big.writeBigWith(io, path, out[0..at]) catch |e| return mapBig(e);
}

pub fn saveFeeds(arena: *arena_mod.Arena, base: []const u8, list: *const FeedList) FeedError!void {
    var io = store_big.storeIoDefault();
    return saveFeedsWith(arena, base, list, &io);
}

fn removeCacheAll(base: []const u8, index: u32) void {
    var pbuf: [PATH_BUF]u8 = undefined;
    const path = cachePath(base, index, pbuf[0..]) catch return;
    file_mod.remove(path) catch {};
    var sbuf: [SIBLING_BUF]u8 = undefined;
    if (sibling(path, ".tp", sbuf[0..])) |p| file_mod.remove(p) catch {};
    if (sibling(path, ".bk", sbuf[0..])) |p| file_mod.remove(p) catch {};
}

pub fn addFeed(arena: *arena_mod.Arena, base: []const u8, url: []const u8, title: []const u8) FeedError!usize {
    if (!xml.validateUtf8(url) or !xml.validateUtf8(title)) return error.BadUtf8;
    if (!validText(url) or !validText(title)) return error.BadValue;
    if (url.len == 0) return error.BadValue;
    var list: FeedList = undefined;
    try loadFeeds(arena, base, &list);
    if (list.len >= MAX_FEEDS) return error.TooManyFeeds;
    var i: usize = 0;
    while (i < list.len) : (i += 1) {
        if (eq(list.feeds[i].url, url)) return error.DuplicateUrl;
    }
    const id = try feedIdForUrl(arena, url);
    const idx = list.len;
    list.feeds[idx] = FeedMeta{ .id = id, .url = url, .title = title };
    list.len += 1;
    try saveFeeds(arena, base, &list);
    removeCacheAll(base, @intCast(u32, idx));
    var stpath: [PATH_BUF]u8 = undefined;
    const sp = try statePath(base, stpath[0..]);
    if (file_mod.exists(sp)) {
        var st: RefreshState = undefined;
        loadRefreshState(arena, base, &st) catch {
            stateInit(&st, 0);
        };
        stateEnsureCount(&st, list.len);
        saveRefreshState(arena, base, &st) catch |e| return e;
    }
    return idx;
}

const CacheBackup = struct {
    main_exists: bool,
    main: []const u8,
    tp_exists: bool,
    tp: []const u8,
    bk_exists: bool,
    bk: []const u8,
};

fn readRawBounded(arena: *arena_mod.Arena, path: []const u8, max_len: usize) FeedError![]const u8 {
    var tiny: [1]u8 = undefined;
    var ta = arena_mod.init(tiny[0..]);
    var f = file_mod.open(&ta, path, file_mod.Mode.Read) catch return error.ReadFailed;
    const sz = file_mod.size(&f) catch {
        file_mod.close(&f);
        return error.ReadFailed;
    };
    if (sz < 0) {
        file_mod.close(&f);
        return error.ReadFailed;
    }
    if (sz > @intCast(i64, max_len)) {
        file_mod.close(&f);
        return error.TooLarge;
    }
    const n: usize = @intCast(usize, sz);
    const raw = arena_mod.alloc(arena, n) catch {
        file_mod.close(&f);
        return error.OutOfMemory;
    };
    var got: usize = 0;
    while (got < n) {
        const r = file_mod.read(&f, raw[got..n]) catch {
            file_mod.close(&f);
            return error.ReadFailed;
        };
        if (r == 0) break;
        got += r;
    }
    file_mod.close(&f);
    if (got != n) return error.ReadFailed;
    return raw[0..n];
}

fn backupCaches(arena: *arena_mod.Arena, base: []const u8, start: usize, total: usize, out_backups: *[MAX_FEEDS]CacheBackup) FeedError!void {
    var i: usize = 0;
    while (i < MAX_FEEDS) : (i += 1) {
        out_backups[i] = CacheBackup{
            .main_exists = false,
            .main = "",
            .tp_exists = false,
            .tp = "",
            .bk_exists = false,
            .bk = "",
        };
    }
    i = start;
    while (i < total) : (i += 1) {
        var b = CacheBackup{
            .main_exists = false,
            .main = "",
            .tp_exists = false,
            .tp = "",
            .bk_exists = false,
            .bk = "",
        };
        var pbuf: [PATH_BUF]u8 = undefined;
        const path = try cachePath(base, @intCast(u32, i), pbuf[0..]);
        if (file_mod.exists(path)) {
            b.main_exists = true;
            b.main = store_big.readBig(arena, path) catch |e| return mapBig(e);
        }
        var sbuf: [SIBLING_BUF]u8 = undefined;
        if (sibling(path, ".tp", sbuf[0..])) |p| {
            if (file_mod.exists(p)) {
                b.tp_exists = true;
                b.tp = try readRawBounded(arena, p, CACHE_RAW_MAX);
            }
        }
        if (sibling(path, ".bk", sbuf[0..])) |p| {
            if (file_mod.exists(p)) {
                b.bk_exists = true;
                b.bk = try readRawBounded(arena, p, CACHE_RAW_MAX);
            }
        }
        out_backups[i] = b;
    }
}

fn restoreCachesWithIo(base: []const u8, start: usize, total: usize, backups: *const [MAX_FEEDS]CacheBackup, io: *const store_big.StoreIo) FeedError!void {
    var i = start;
    while (i < total) : (i += 1) {
        var pbuf: [PATH_BUF]u8 = undefined;
        const path = try cachePath(base, @intCast(u32, i), pbuf[0..]);
        const b = &backups[i];
        if (b.main_exists) {
            store_big.writeBigWith(io, path, b.main) catch |e| return mapBig(e);
        } else if (file_mod.exists(path)) {
            io.remove_fn(path) catch return error.WriteFailed;
        }
        var sbuf: [SIBLING_BUF]u8 = undefined;
        if (sibling(path, ".tp", sbuf[0..])) |p| {
            if (b.tp_exists) {
                io.write_fn(p, b.tp) catch return error.WriteFailed;
            } else if (file_mod.exists(p)) {
                io.remove_fn(p) catch return error.WriteFailed;
            }
        }
        if (sibling(path, ".bk", sbuf[0..])) |p| {
            if (b.bk_exists) {
                io.write_fn(p, b.bk) catch return error.WriteFailed;
            } else if (file_mod.exists(p)) {
                io.remove_fn(p) catch return error.WriteFailed;
            }
        }
    }
}

fn removeFileIfExists(io: *const store_big.StoreIo, path: []const u8) FeedError!void {
    if (file_mod.exists(path)) io.remove_fn(path) catch return error.WriteFailed;
}

fn moveCacheFile(io: *const store_big.StoreIo, src: []const u8, dst: []const u8) FeedError!void {
    if (file_mod.exists(src)) {
        if (file_mod.exists(dst)) io.remove_fn(dst) catch return error.RenameFailed;
        io.rename_fn(src, dst) catch return error.RenameFailed;
    } else if (file_mod.exists(dst)) {
        io.remove_fn(dst) catch return error.RenameFailed;
    }
}

fn moveCacheSlot(base: []const u8, src_idx: u32, dst_idx: u32, io: *const store_big.StoreIo) FeedError!void {
    var spbuf: [PATH_BUF]u8 = undefined;
    var dpbuf: [PATH_BUF]u8 = undefined;
    const sp = try cachePath(base, src_idx, spbuf[0..]);
    const dp = try cachePath(base, dst_idx, dpbuf[0..]);
    try moveCacheFile(io, sp, dp);
    var ssbuf: [SIBLING_BUF]u8 = undefined;
    var dsbuf: [SIBLING_BUF]u8 = undefined;
    const stp = sibling(sp, ".tp", ssbuf[0..]) orelse return error.BadValue;
    const dtp = sibling(dp, ".tp", dsbuf[0..]) orelse return error.BadValue;
    try moveCacheFile(io, stp, dtp);
    const sbk = sibling(sp, ".bk", ssbuf[0..]) orelse return error.BadValue;
    const dbk = sibling(dp, ".bk", dsbuf[0..]) orelse return error.BadValue;
    try moveCacheFile(io, sbk, dbk);
}

fn removeCacheSet(base: []const u8, index: u32, io: *const store_big.StoreIo) FeedError!void {
    var pbuf: [PATH_BUF]u8 = undefined;
    const path = try cachePath(base, index, pbuf[0..]);
    try removeFileIfExists(io, path);
    var sbuf: [SIBLING_BUF]u8 = undefined;
    if (sibling(path, ".tp", sbuf[0..])) |p| try removeFileIfExists(io, p);
    if (sibling(path, ".bk", sbuf[0..])) |p| try removeFileIfExists(io, p);
}

pub fn removeFeed(arena: *arena_mod.Arena, base: []const u8, index: usize) FeedError!void {
    var io = store_big.storeIoDefault();
    return removeFeedWithIo(arena, base, index, &io);
}

pub fn removeFeedWithIo(arena: *arena_mod.Arena, base: []const u8, index: usize, io: *const store_big.StoreIo) FeedError!void {
    var list: FeedList = undefined;
    try loadFeeds(arena, base, &list);
    if (index >= list.len) return error.BadIndex;

    var backups: [MAX_FEEDS]CacheBackup = undefined;
    try backupCaches(arena, base, index, list.len, &backups);

    var old_state: RefreshState = undefined;
    var new_state: RefreshState = undefined;
    var stpath: [PATH_BUF]u8 = undefined;
    const sp = try statePath(base, stpath[0..]);
    const had_state = file_mod.exists(sp);
    if (had_state) {
        loadRefreshState(arena, base, &old_state) catch {
            stateInit(&old_state, 0);
        };
        stateEnsureCount(&old_state, list.len);
        new_state = old_state;
        new_state.count = list.len - 1;
        var j = index;
        while (j + 1 < list.len) : (j += 1) {
            new_state.feeds[j] = old_state.feeds[j + 1];
        }
        if (new_state.count < MAX_FEEDS) {
            new_state.feeds[new_state.count] = FeedStatus{ .status = undefined, .status_len = 0, .failures = 0 };
        }
    }

    var i = index;
    while (i + 1 < list.len) : (i += 1) {
        moveCacheSlot(base, @intCast(u32, i + 1), @intCast(u32, i), io) catch |e| {
            restoreCachesWithIo(base, index, list.len, &backups, io) catch |re| return re;
            return e;
        };
    }
    removeCacheSet(base, @intCast(u32, list.len - 1), io) catch |e| {
        restoreCachesWithIo(base, index, list.len, &backups, io) catch |re| return re;
        return e;
    };

    var new_list: FeedList = undefined;
    new_list.len = 0;
    i = 0;
    while (i < list.len) : (i += 1) {
        if (i == index) continue;
        new_list.feeds[new_list.len] = list.feeds[i];
        new_list.len += 1;
    }
    saveFeedsWith(arena, base, &new_list, io) catch |e| {
        restoreCachesWithIo(base, index, list.len, &backups, io) catch |re| return re;
        return e;
    };
    if (had_state) {
        saveRefreshStateWith(arena, base, &new_state, io) catch |e| {
            saveFeedsWith(arena, base, &list, io) catch |se| {
                restoreCachesWithIo(base, index, list.len, &backups, io) catch |re| return re;
                return se;
            };
            restoreCachesWithIo(base, index, list.len, &backups, io) catch |re| return re;
            return e;
        };
    }
}

fn cacheFileSize(base: []const u8, index: u32) usize {
    var pbuf: [PATH_BUF]u8 = undefined;
    const path = cachePath(base, index, pbuf[0..]) catch return 0;
    if (!file_mod.exists(path)) return 0;
    var tiny: [1]u8 = undefined;
    var ta = arena_mod.init(tiny[0..]);
    var f = file_mod.open(&ta, path, file_mod.Mode.Read) catch return 0;
    const sz = file_mod.size(&f) catch {
        file_mod.close(&f);
        return 0;
    };
    file_mod.close(&f);
    if (sz <= 0) return 0;
    return @intCast(usize, sz);
}

pub fn enforceGlobalBudget(arena: *arena_mod.Arena, base: []const u8, feed_count: usize) FeedError!void {
    var total: usize = 0;
    var i: usize = 0;
    while (i < feed_count) : (i += 1) {
        total += cacheFileSize(base, @intCast(u32, i));
    }
    if (total <= CACHE_BUDGET_BYTES) return;

    var pass: u8 = 0;
    while (pass < 2) : (pass += 1) {
        i = 0;
        while (i < feed_count) : (i += 1) {
            var pbuf: [PATH_BUF]u8 = undefined;
            const path = cachePath(base, @intCast(u32, i), pbuf[0..]) catch continue;
            if (!file_mod.exists(path)) continue;
            const old_frame = cacheFileSize(base, @intCast(u32, i));
            arena_mod.reset(arena);
            var items: []Item = undefined;
            loadCache(arena, base, @intCast(u32, i), &items) catch return error.ReadFailed;
            var count = items.len;
            var changed = false;
            var cur_frame = old_frame;
            var idx: usize = 0;
            while (idx < count and total > CACHE_BUDGET_BYTES) {
                const is_read = (items[idx].flags & 1) != 0;
                var eligible = false;
                if (pass == 0) {
                    eligible = is_read;
                } else {
                    eligible = !is_read;
                }
                if (!eligible) {
                    idx += 1;
                    continue;
                }
                removeAt(items, &count, idx);
                changed = true;
                const new_frame = cacheBodyLen(items[0..count]) + store_big.FRAME_OVERHEAD;
                total = total - cur_frame + new_frame;
                cur_frame = new_frame;
            }
            if (changed) {
                const body = try encodeCacheBody(arena, items[0..count]);
                store_big.writeBig(path, body) catch |e| return mapBig(e);
            }
            if (total <= CACHE_BUDGET_BYTES) return;
        }
    }
    if (total > CACHE_BUDGET_BYTES) return error.TooLarge;
}

pub fn stateInit(out: *RefreshState, count: usize) void {
    out.version = 1;
    out.last_attempt_unix = 0;
    out.last_success_unix = 0;
    out.count = 0;
    var i: usize = 0;
    while (i < MAX_FEEDS) : (i += 1) {
        out.feeds[i].status_len = 0;
        out.feeds[i].failures = 0;
        var j: usize = 0;
        while (j < MAX_STATUS) : (j += 1) out.feeds[i].status[j] = 0;
    }
    out.count = count;
    if (out.count > MAX_FEEDS) out.count = MAX_FEEDS;
}

pub fn stateEnsureCount(st: *RefreshState, count: usize) void {
    var want = count;
    if (want > MAX_FEEDS) want = MAX_FEEDS;
    if (want > st.count) {
        var i = st.count;
        while (i < want) : (i += 1) {
            st.feeds[i].status_len = 0;
            st.feeds[i].failures = 0;
            var j: usize = 0;
            while (j < MAX_STATUS) : (j += 1) st.feeds[i].status[j] = 0;
        }
    }
    st.count = want;
}

pub fn setFeedStatus(st: *RefreshState, index: usize, status: []const u8, failures: u32) FeedError!void {
    if (index >= MAX_FEEDS) return error.BadIndex;
    if (status.len > MAX_STATUS) return error.BadValue;
    if (!validText(status)) return error.BadValue;
    var i: usize = 0;
    while (i < status.len) : (i += 1) st.feeds[index].status[i] = status[i];
    st.feeds[index].status_len = status.len;
    st.feeds[index].failures = failures;
    if (index >= st.count) st.count = index + 1;
}

pub fn encodeRefreshState(st: *const RefreshState, out: []u8) ?usize {
    var at: usize = 0;
    if (!appendStr(out, &at, "version=1\n")) return null;
    if (!appendStr(out, &at, "last_attempt_unix=")) return null;
    if (!appendI64(out, &at, st.last_attempt_unix)) return null;
    if (!appendByte(out, &at, '\n')) return null;
    if (!appendStr(out, &at, "last_success_unix=")) return null;
    if (!appendI64(out, &at, st.last_success_unix)) return null;
    if (!appendByte(out, &at, '\n')) return null;
    var i: usize = 0;
    while (i < st.count) : (i += 1) {
        if (!appendStr(out, &at, "feed.")) return null;
        if (!appendU32(out, &at, @intCast(u32, i))) return null;
        if (!appendStr(out, &at, ".last_status=")) return null;
        if (!appendStr(out, &at, st.feeds[i].status[0..st.feeds[i].status_len])) return null;
        if (!appendByte(out, &at, '\n')) return null;
        if (!appendStr(out, &at, "feed.")) return null;
        if (!appendU32(out, &at, @intCast(u32, i))) return null;
        if (!appendStr(out, &at, ".failures=")) return null;
        if (!appendU32(out, &at, st.feeds[i].failures)) return null;
        if (!appendByte(out, &at, '\n')) return null;
    }
    return at;
}

fn parseStateKeyIndex(line: []const u8, suffix: []const u8, out_idx: *u32) bool {
    if (!startsWith(line, "feed.")) return false;
    const mark = findSub(line, suffix, 5);
    if (mark >= line.len) return false;
    if (mark <= 5) return false;
    const digits = line[5..mark];
    const v = parse_mod.parseUint(digits) orelse return false;
    out_idx.* = v;
    return true;
}

fn parseStateBody(body: []const u8, out: *RefreshState) FeedError!void {
    var tmp: RefreshState = undefined;
    stateInit(&tmp, 0);
    var stage: u8 = 0;
    var pos: usize = 0;
    while (pos < body.len) {
        var end = pos;
        while (end < body.len and body[end] != '\n') : (end += 1) {}
        if (end >= body.len) return error.Malformed;
        const line = body[pos..end];
        pos = end + 1;
        if (stage == 0) {
            if (!eq(line, "version=1")) return error.Malformed;
            stage = 1;
        } else if (stage == 1) {
            if (!startsWith(line, "last_attempt_unix=")) return error.Malformed;
            tmp.last_attempt_unix = parse_mod.parseInt64(line[18..]) orelse return error.Malformed;
            stage = 2;
        } else if (stage == 2) {
            if (!startsWith(line, "last_success_unix=")) return error.Malformed;
            tmp.last_success_unix = parse_mod.parseInt64(line[18..]) orelse return error.Malformed;
            stage = 3;
        } else if (stage == 3) {
            var idx: u32 = 0;
            if (!parseStateKeyIndex(line, ".last_status=", &idx)) return error.Malformed;
            if (idx != @intCast(u32, tmp.count)) return error.Malformed;
            if (tmp.count >= MAX_FEEDS) return error.TooManyFeeds;
            const mark = findSub(line, ".last_status=", 0);
            const status = line[mark + 13 ..];
            if (status.len > MAX_STATUS) return error.Malformed;
            if (!validText(status)) return error.BadValue;
            var j: usize = 0;
            while (j < status.len) : (j += 1) tmp.feeds[tmp.count].status[j] = status[j];
            tmp.feeds[tmp.count].status_len = status.len;
            stage = 4;
        } else {
            var idx: u32 = 0;
            if (!parseStateKeyIndex(line, ".failures=", &idx)) return error.Malformed;
            if (idx != @intCast(u32, tmp.count)) return error.Malformed;
            const mark = findSub(line, ".failures=", 0);
            tmp.feeds[tmp.count].failures = parse_mod.parseUint(line[mark + 10 ..]) orelse return error.Malformed;
            tmp.count += 1;
            stage = 3;
        }
    }
    if (stage != 3 and stage != 0) return error.Malformed;
    out.* = tmp;
}

pub fn loadRefreshState(arena: *arena_mod.Arena, base: []const u8, out: *RefreshState) FeedError!void {
    var pbuf: [PATH_BUF]u8 = undefined;
    const path = try statePath(base, pbuf[0..]);
    if (!file_mod.exists(path)) {
        stateInit(out, 0);
        return;
    }
    const body = state_mod.readTextState(arena, path) catch |e| return mapState(e);
    return parseStateBody(body, out);
}

fn saveRefreshStateWith(arena: *arena_mod.Arena, base: []const u8, st: *const RefreshState, io: *const store_big.StoreIo) FeedError!void {
    _ = arena;
    var body: [STATE_BODY_MAX]u8 = undefined;
    const n = encodeRefreshState(st, body[0..]) orelse return error.TooLarge;
    var pbuf: [PATH_BUF]u8 = undefined;
    const path = try statePath(base, pbuf[0..]);
    state_mod.writeTextStateWith(io, path, body[0..n]) catch |e| return mapState(e);
}

pub fn saveRefreshState(arena: *arena_mod.Arena, base: []const u8, st: *const RefreshState) FeedError!void {
    var io = store_big.storeIoDefault();
    return saveRefreshStateWith(arena, base, st, &io);
}
