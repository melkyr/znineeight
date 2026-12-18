// std_rss.zig — Z98 std lib L5: streaming RSS 2.0 / Atom feed parser.
//
// Consumes std_xml (pull parser), std_time date parsers, and std_arena. Flat
// arena-owned results: Feed { title, link, description, format, items } and
// FeedItem { title, link, guid, description, published_raw, published_unix }.
// The parser materializes fields incrementally into the caller arena during
// feed(); finish() seals meta.items/meta.format with no allocation or
// conversion pass. Parser errors are sticky-terminal; feed after successful
// finish is Malformed.
//
// Description/markup boundary: std_rss does not strip tags or build layout.
// RSS description/summary text is XML-entity-decoded once and retained as
// decoded text/markup; Atom content type="xhtml" is canonically re-serialized
// from std_xml events to local-name markup (prefixes and xmlns dropped,
// namespace-qualified attrs dropped, unprefixed attrs double-quoted in source
// order, text entities decoded once then escaped for markup, whitespace and
// nesting preserved). Apps pass the retained markup to std_html/std_flow.
//
// Caps: 512 items, 1024-byte title/link, 8192-byte description/summary/other
// fields; oversized fields fail the whole feed (never skipped). Supported
// roots: local "rss" (RSS 2.0) or Atom-namespace local "feed"; anything else
// is UnsupportedRoot.

const std = @import("std");
const std_xml = @import("std_xml.zig");
const std_time = @import("std_time.zig");

pub const FeedFormat = enum(u8) { rss2, atom };

pub const FeedItem = struct {
    title: []const u8,
    link: []const u8,
    guid: []const u8,
    description: []const u8,
    published_raw: []const u8,
    published_unix: i64,
};

pub const Feed = struct {
    title: []const u8,
    link: []const u8,
    description: []const u8,
    format: FeedFormat,
    items: []const FeedItem,
};

pub const RssError = error{
    OutOfMemory,
    Malformed,
    BadUtf8,
    TooManyItems,
    FieldTooLong,
    UnsupportedRoot,
};

pub const MAX_ITEMS: usize = 512;
pub const MAX_TITLE: u32 = 1024;
pub const MAX_LINK: u32 = 1024;
pub const MAX_DESC: u32 = 8192;
pub const MAX_FIELD: u32 = 8192;
pub const ATOM_NS: []const u8 = "http://www.w3.org/2005/Atom";

pub const FeedParser = struct {
    arena: *std.arena.Arena,
    xml: std_xml.Parser,
    items: []FeedItem,
    count: u32,
    cur: FeedItem,
    meta: Feed,
    scratch: [8192]u8,
    slen: u32,
    state: u8,
    kind: u8,
    depth: u16,
    err: ?RssError,
    finished: bool,
};

// state bits: low 3 target, bit3 item scope, bit4 atom content seen,
// bit5 saw non-whitespace input, bit6 inside item/entry, bit7 discard capture.
const TGT_NONE: u8 = 0;
const TGT_TITLE: u8 = 1;
const TGT_LINK: u8 = 2;
const TGT_DESC_RAW: u8 = 3;
const TGT_DESC_XHTML: u8 = 4;
const TGT_GUID: u8 = 5;
const TGT_PUBDATE: u8 = 6;
const TGT_MASK: u8 = 7;
const ST_SCOPE_ITEM: u8 = 8;
const ST_HAS_CONTENT: u8 = 16;
const ST_SAW_NONWS: u8 = 32;
const ST_IN_ITEM: u8 = 64;
const ST_DISCARD: u8 = 128;

// depth low 12 bits = XML element depth; high nibble packs link selection
// tiers (feed bits 12..13, current item bits 14..15).
const DEPTH_MASK: u16 = 0x0FFF;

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

fn trimWs(s: []const u8) []const u8 {
    var a: usize = 0;
    while (a < s.len and (s[a] == ' ' or s[a] == '\t' or s[a] == '\r' or s[a] == '\n')) : (a += 1) {}
    var b: usize = s.len;
    while (b > a and (s[b - 1] == ' ' or s[b - 1] == '\t' or s[b - 1] == '\r' or s[b - 1] == '\n')) : (b -= 1) {}
    return s[a..b];
}

fn isHtmlType(src: []const u8) bool {
    const s = trimWs(src);
    if (s.len < 9) return false;
    if (!eqIgnoreCase(s[0..9], "text/html")) return false;
    if (s.len == 9) return true;
    const c = s[9];
    return c == ';' or c == ' ' or c == '\t';
}

fn getTarget(p: *const FeedParser) u8 {
    return p.state & TGT_MASK;
}

fn inItem(p: *const FeedParser) bool {
    return (p.state & ST_IN_ITEM) != 0;
}

fn itemScope(p: *const FeedParser) bool {
    return (p.state & ST_SCOPE_ITEM) != 0;
}

fn startCapture(p: *FeedParser, tgt: u8, item_scope: bool, discard: bool) void {
    var high: u8 = p.state & @intCast(u8, 0xF0);
    if (discard) {
        high = high | ST_DISCARD;
    } else {
        high = high & @intCast(u8, 0x7F);
    }
    var low: u8 = tgt;
    if (item_scope) low = low | ST_SCOPE_ITEM;
    p.state = high | low;
    p.slen = 0;
}

fn clearTarget(p: *FeedParser) void {
    p.state = p.state & @intCast(u8, 0x70);
}

fn getDepth(p: *const FeedParser) u16 {
    return p.depth & DEPTH_MASK;
}

fn setDepth(p: *FeedParser, d: u16) void {
    p.depth = (p.depth & @intCast(u16, 0xF000)) | (d & DEPTH_MASK);
}

fn getFeedTier(p: *const FeedParser) u8 {
    return @intCast(u8, (p.depth >> 12) & 3);
}

fn setFeedTier(p: *FeedParser, t: u8) void {
    p.depth = (p.depth & @intCast(u16, 0xCFFF)) | ((@intCast(u16, t & 3)) << 12);
}

fn getItemTier(p: *const FeedParser) u8 {
    return @intCast(u8, (p.depth >> 14) & 3);
}

fn setItemTier(p: *FeedParser, t: u8) void {
    p.depth = (p.depth & @intCast(u16, 0x3FFF)) | ((@intCast(u16, t & 3)) << 14);
}

fn capForTarget(tgt: u8) u32 {
    if (tgt == TGT_TITLE) return MAX_TITLE;
    if (tgt == TGT_LINK) return MAX_LINK;
    if (tgt == TGT_DESC_RAW or tgt == TGT_DESC_XHTML) return MAX_DESC;
    return MAX_FIELD;
}

fn appendByte(p: *FeedParser, b: u8, cap: u32) RssError!void {
    if (p.slen >= cap) return error.FieldTooLong;
    const idx: usize = @intCast(usize, p.slen);
    if (idx >= p.scratch.len) return error.FieldTooLong;
    p.scratch[idx] = b;
    p.slen = @intCast(u32, idx + 1);
    return;
}

fn appendSlice(p: *FeedParser, s: []const u8, cap: u32) RssError!void {
    if (s.len > @intCast(usize, cap - p.slen)) return error.FieldTooLong;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const idx: usize = @intCast(usize, p.slen);
        p.scratch[idx] = s[i];
        p.slen = @intCast(u32, idx + 1);
    }
    return;
}

fn appendEscapedText(p: *FeedParser, s: []const u8, cap: u32) RssError!void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c == '&') {
            try appendSlice(p, "&amp;", cap);
        } else if (c == '<') {
            try appendSlice(p, "&lt;", cap);
        } else if (c == '>') {
            try appendSlice(p, "&gt;", cap);
        } else {
            try appendByte(p, c, cap);
        }
    }
    return;
}

fn appendEscapedAttr(p: *FeedParser, s: []const u8, cap: u32) RssError!void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c == '&') {
            try appendSlice(p, "&amp;", cap);
        } else if (c == '<') {
            try appendSlice(p, "&lt;", cap);
        } else if (c == '>') {
            try appendSlice(p, "&gt;", cap);
        } else if (c == '"') {
            try appendSlice(p, "&quot;", cap);
        } else if (c == '\t') {
            try appendSlice(p, "&#9;", cap);
        } else if (c == '\n') {
            try appendSlice(p, "&#10;", cap);
        } else if (c == '\r') {
            try appendSlice(p, "&#13;", cap);
        } else {
            try appendByte(p, c, cap);
        }
    }
    return;
}

fn copyToArena(p: *FeedParser, s: []const u8) RssError![]const u8 {
    if (s.len == 0) return "";
    const raw = std.arena.alloc(p.arena, s.len) catch return error.OutOfMemory;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        raw[i] = s[i];
    }
    return raw[0..s.len];
}

fn copyReplace(p: *FeedParser, old: []const u8, s: []const u8) RssError![]const u8 {
    if (s.len == 0) return "";
    if (old.len >= s.len) {
        var dst: [*]u8 = @ptrCast([*]u8, old.ptr);
        var i: usize = 0;
        while (i < s.len) : (i += 1) dst[i] = s[i];
        return old[0..s.len];
    }
    if (old.len > 0) {
        const base_addr: usize = @ptrToInt(p.arena.data);
        const old_addr: usize = @ptrToInt(old.ptr);
        if (old_addr >= base_addr) {
            const off: usize = old_addr - base_addr;
            if (off <= p.arena.used and p.arena.used - off == old.len) {
                const extra: usize = s.len - old.len;
                if (p.arena.used <= p.arena.capacity and extra <= p.arena.capacity - p.arena.used) {
                    p.arena.used += extra;
                    var dst: [*]u8 = @ptrCast([*]u8, old.ptr);
                    var i: usize = 0;
                    while (i < s.len) : (i += 1) dst[i] = s[i];
                    return dst[0..s.len];
                }
            }
        }
    }
    return copyToArena(p, s);
}

fn fieldBaseDepth(p: *const FeedParser) u16 {
    const item = itemScope(p);
    if (p.kind == 1) {
        if (item) return 3;
        return 2;
    }
    if (item) return 2;
    return 1;
}

fn parseDate(kind: u8, s: []const u8) i64 {
    if (kind == 1) {
        if (std_time.parseRfc1123HttpDate(s)) |v| return v;
    } else {
        if (std_time.parseRfc3339(s)) |v| return v;
    }
    return -1;
}

fn mapXmlError(p: *FeedParser) RssError {
    const xe = std_xml.errorCode(&p.xml);
    if (xe == error.OutOfMemory) return error.OutOfMemory;
    if (xe == error.BadUtf8) return error.BadUtf8;
    if (xe == error.Malformed) return error.Malformed;
    if (xe == error.UnsupportedEncoding) return error.Malformed;
    if (xe == error.NameTooLong) return error.FieldTooLong;
    if (xe == error.TextTooLong) return error.FieldTooLong;
    if (xe == error.TooDeep) return error.TooManyItems;
    if (xe == error.TooManyAttrs) return error.TooManyItems;
    if (xe == error.TooManyNs) return error.TooManyItems;
    return error.Malformed;
}

fn resetItem(p: *FeedParser) void {
    p.cur.title = "";
    p.cur.link = "";
    p.cur.guid = "";
    p.cur.description = "";
    p.cur.published_raw = "";
    p.cur.published_unix = -1;
}

fn beginItem(p: *FeedParser) RssError!void {
    if (p.count >= @intCast(u32, MAX_ITEMS)) return error.TooManyItems;
    p.state = (p.state & ST_SAW_NONWS) | ST_IN_ITEM;
    resetItem(p);
    setItemTier(p, 0);
    p.slen = 0;
    return;
}

fn finalizeItem(p: *FeedParser) RssError!void {
    const idx: usize = @intCast(usize, p.count);
    if (idx >= p.items.len) return error.TooManyItems;
    p.items[idx] = p.cur;
    p.count = @intCast(u32, idx + 1);
    p.state = p.state & ST_SAW_NONWS;
    setItemTier(p, 0);
    return;
}

fn finishCapture(p: *FeedParser) RssError!void {
    const tgt = getTarget(p);
    const item = itemScope(p);
    const discard = (p.state & ST_DISCARD) != 0;
    const bytes = p.scratch[0..@intCast(usize, p.slen)];
    if (!discard) {
        if (tgt == TGT_TITLE) {
            if (item) {
                p.cur.title = try copyReplace(p, p.cur.title, bytes);
            } else {
                p.meta.title = try copyReplace(p, p.meta.title, bytes);
            }
        } else if (tgt == TGT_LINK) {
            if (item) {
                if (p.cur.link.len == 0) p.cur.link = try copyReplace(p, p.cur.link, bytes);
            } else {
                if (p.meta.link.len == 0) p.meta.link = try copyReplace(p, p.meta.link, bytes);
            }
        } else if (tgt == TGT_DESC_RAW or tgt == TGT_DESC_XHTML) {
            if (item) {
                p.cur.description = try copyReplace(p, p.cur.description, bytes);
            } else {
                p.meta.description = try copyReplace(p, p.meta.description, bytes);
            }
        } else if (tgt == TGT_GUID) {
            p.cur.guid = try copyReplace(p, p.cur.guid, bytes);
        } else if (tgt == TGT_PUBDATE) {
            p.cur.published_raw = try copyReplace(p, p.cur.published_raw, bytes);
            p.cur.published_unix = parseDate(p.kind, p.cur.published_raw);
        }
    }
    p.slen = 0;
    clearTarget(p);
    return;
}

fn appendStartTag(p: *FeedParser, node: *const std_xml.Node) RssError!void {
    const cap = capForTarget(getTarget(p));
    try appendByte(p, '<', cap);
    try appendSlice(p, node.local, cap);
    const at = std_xml.attrs(&p.xml);
    var i: usize = 0;
    while (i < at.len) : (i += 1) {
        if (at[i].ns.len != 0) continue;
        try appendByte(p, ' ', cap);
        try appendSlice(p, at[i].local, cap);
        try appendSlice(p, "=\"", cap);
        try appendEscapedAttr(p, at[i].value, cap);
        try appendByte(p, '"', cap);
    }
    if (node.self_close) {
        try appendSlice(p, "/>", cap);
    } else {
        try appendByte(p, '>', cap);
    }
    return;
}

fn appendEndTag(p: *FeedParser, node: *const std_xml.Node) RssError!void {
    const cap = capForTarget(getTarget(p));
    try appendSlice(p, "</", cap);
    try appendSlice(p, node.local, cap);
    try appendByte(p, '>', cap);
    return;
}

fn atomContentIsXhtml(p: *FeedParser) bool {
    const at = std_xml.attrs(&p.xml);
    var i: usize = 0;
    while (i < at.len) : (i += 1) {
        if (at[i].ns.len != 0) continue;
        if (!eqBytes(at[i].local, "type")) continue;
        const s = trimWs(at[i].value);
        if (eqIgnoreCase(s, "xhtml")) return true;
        if (eqIgnoreCase(s, "application/xhtml+xml")) return true;
        return false;
    }
    return false;
}

fn atomLink(p: *FeedParser, item_scope: bool, node: *const std_xml.Node) RssError!void {
    _ = node;
    var href: []const u8 = "";
    var rel: []const u8 = "";
    var rel_present = false;
    var typ: []const u8 = "";
    const at = std_xml.attrs(&p.xml);
    var i: usize = 0;
    while (i < at.len) : (i += 1) {
        if (at[i].ns.len != 0) continue;
        if (eqBytes(at[i].local, "href")) {
            href = at[i].value;
        } else if (eqBytes(at[i].local, "rel")) {
            rel = at[i].value;
            rel_present = true;
        } else if (eqBytes(at[i].local, "type")) {
            typ = at[i].value;
        }
    }
    if (href.len == 0) return;
    if (href.len > @intCast(usize, MAX_LINK)) return error.FieldTooLong;
    var is_alt = true;
    if (rel_present and rel.len > 0 and !eqIgnoreCase(rel, "alternate")) is_alt = false;
    var tier: u8 = 1;
    if (is_alt) {
        tier = 2;
        if (isHtmlType(typ)) tier = 3;
    }
    var cur_tier: u8 = 0;
    if (item_scope) {
        cur_tier = getItemTier(p);
    } else {
        cur_tier = getFeedTier(p);
    }
    if (tier > cur_tier) {
        if (item_scope) {
            const mem = try copyReplace(p, p.cur.link, href);
            p.cur.link = mem;
            setItemTier(p, tier);
        } else {
            const mem = try copyReplace(p, p.meta.link, href);
            p.meta.link = mem;
            setFeedTier(p, tier);
        }
    }
    return;
}

fn beginField(p: *FeedParser, tgt: u8, item_scope: bool, node: *const std_xml.Node) RssError!void {
    startCapture(p, tgt, item_scope, false);
    if (node.self_close) try finishCapture(p);
    return;
}

fn handleStart(p: *FeedParser, node: *const std_xml.Node) RssError!void {
    const d = getDepth(p);
    const tgt = getTarget(p);
    if (d == 0 and p.kind == 0) {
        if (eqBytes(node.local, "rss")) {
            p.kind = 1;
            return;
        }
        if (eqBytes(node.local, "feed") and eqBytes(node.ns, ATOM_NS)) {
            p.kind = 2;
            return;
        }
        return error.UnsupportedRoot;
    }
    if (tgt != TGT_NONE) {
        if (tgt == TGT_DESC_RAW or tgt == TGT_DESC_XHTML) {
            try appendStartTag(p, node);
        }
        return;
    }
    if (p.kind == 1) {
        if (d == 2 and !inItem(p)) {
            if (eqBytes(node.local, "item")) {
                try beginItem(p);
                if (node.self_close) try finalizeItem(p);
            } else if (eqBytes(node.local, "title")) {
                try beginField(p, TGT_TITLE, false, node);
            } else if (eqBytes(node.local, "link")) {
                try beginField(p, TGT_LINK, false, node);
            } else if (eqBytes(node.local, "description")) {
                try beginField(p, TGT_DESC_RAW, false, node);
            }
        } else if (d == 3 and inItem(p)) {
            if (eqBytes(node.local, "title")) {
                try beginField(p, TGT_TITLE, true, node);
            } else if (eqBytes(node.local, "link")) {
                try beginField(p, TGT_LINK, true, node);
            } else if (eqBytes(node.local, "description")) {
                try beginField(p, TGT_DESC_RAW, true, node);
            } else if (eqBytes(node.local, "guid")) {
                try beginField(p, TGT_GUID, true, node);
            } else if (eqBytes(node.local, "pubDate")) {
                try beginField(p, TGT_PUBDATE, true, node);
            }
        }
    } else if (p.kind == 2) {
        if (d == 1 and !inItem(p)) {
            if (eqBytes(node.local, "entry")) {
                try beginItem(p);
                if (node.self_close) try finalizeItem(p);
            } else if (eqBytes(node.local, "title")) {
                try beginField(p, TGT_TITLE, false, node);
            } else if (eqBytes(node.local, "subtitle")) {
                if (atomContentIsXhtml(p)) {
                    try beginField(p, TGT_DESC_XHTML, false, node);
                } else {
                    try beginField(p, TGT_DESC_RAW, false, node);
                }
            } else if (eqBytes(node.local, "link")) {
                try atomLink(p, false, node);
            }
        } else if (d == 2 and inItem(p)) {
            if (eqBytes(node.local, "title")) {
                try beginField(p, TGT_TITLE, true, node);
            } else if (eqBytes(node.local, "link")) {
                try atomLink(p, true, node);
            } else if (eqBytes(node.local, "id")) {
                try beginField(p, TGT_GUID, true, node);
            } else if (eqBytes(node.local, "updated")) {
                try beginField(p, TGT_PUBDATE, true, node);
            } else if (eqBytes(node.local, "summary")) {
                const xt = atomContentIsXhtml(p);
                const discard = (p.state & ST_HAS_CONTENT) != 0;
                var stgt: u8 = TGT_DESC_RAW;
                if (xt) stgt = TGT_DESC_XHTML;
                startCapture(p, stgt, true, discard);
                if (node.self_close) try finishCapture(p);
            } else if (eqBytes(node.local, "content")) {
                p.state = p.state | ST_HAS_CONTENT;
                const xt = atomContentIsXhtml(p);
                var ctgt: u8 = TGT_DESC_RAW;
                if (xt) ctgt = TGT_DESC_XHTML;
                startCapture(p, ctgt, true, false);
                if (node.self_close) try finishCapture(p);
            }
        }
    }
    return;
}

fn handleEnd(p: *FeedParser, node: *const std_xml.Node) RssError!void {
    const tgt = getTarget(p);
    if (tgt != TGT_NONE) {
        const base = fieldBaseDepth(p);
        if (node.depth == base) {
            try finishCapture(p);
        } else if (node.depth > base) {
            if (tgt == TGT_DESC_RAW or tgt == TGT_DESC_XHTML) {
                try appendEndTag(p, node);
            }
        }
        return;
    }
    if (p.kind == 1 and inItem(p) and node.depth == 2 and eqBytes(node.local, "item")) {
        try finalizeItem(p);
        return;
    }
    if (p.kind == 2 and inItem(p) and node.depth == 1 and eqBytes(node.local, "entry")) {
        try finalizeItem(p);
        return;
    }
    return;
}

fn handleText(p: *FeedParser, node: *const std_xml.Node) RssError!void {
    const tgt = getTarget(p);
    if (tgt == TGT_NONE) return;
    const cap = capForTarget(tgt);
    if (tgt == TGT_TITLE or tgt == TGT_LINK or tgt == TGT_GUID or tgt == TGT_PUBDATE) {
        try appendSlice(p, node.text, cap);
    } else if (tgt == TGT_DESC_RAW) {
        const base = fieldBaseDepth(p);
        if (node.depth == base) {
            try appendSlice(p, node.text, cap);
        } else {
            try appendEscapedText(p, node.text, cap);
        }
    } else if (tgt == TGT_DESC_XHTML) {
        try appendEscapedText(p, node.text, cap);
    }
    return;
}

fn processEvent(p: *FeedParser, ev: std_xml.EventKind, node: *const std_xml.Node) RssError!void {
    if (ev == .start_elem) {
        const d = getDepth(p);
        try handleStart(p, node);
        if (!node.self_close) setDepth(p, d + 1);
    } else if (ev == .end_elem) {
        try handleEnd(p, node);
        const d = getDepth(p);
        if (d > 0) setDepth(p, d - 1);
    } else if (ev == .text or ev == .cdata) {
        try handleText(p, node);
    }
    return;
}

fn markSawNonWs(p: *FeedParser, bytes: []const u8) void {
    if ((p.state & ST_SAW_NONWS) != 0) return;
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) {
        const b = bytes[i];
        if (b != ' ' and b != '\t' and b != '\r' and b != '\n') {
            p.state = p.state | ST_SAW_NONWS;
            return;
        }
    }
    return;
}

fn feedCore(p: *FeedParser, bytes: []const u8) RssError!void {
    var node: std_xml.Node = undefined;
    node.kind = 0;
    var ev = std_xml.feed(&p.xml, bytes, &node);
    while (true) {
        if (ev == .malformed) return mapXmlError(p);
        if (ev == .eof) return;
        if (ev == .need_more) return;
        if (ev != .none) try processEvent(p, ev, &node);
        ev = std_xml.feed(&p.xml, "", &node);
    }
    return;
}

fn getErr(p: *const FeedParser) RssError {
    if (p.err) |e| return e;
    return error.Malformed;
}

pub fn init(arena: *std.arena.Arena) RssError!FeedParser {
    const addr: usize = @ptrToInt(arena.data) + arena.used;
    const mod = addr % 8;
    var pad: usize = 0;
    if (mod != 0) pad = 8 - mod;
    const bytes: usize = MAX_ITEMS * @sizeOf(FeedItem);
    if (arena.used > arena.capacity) return error.OutOfMemory;
    const avail = arena.capacity - arena.used;
    if (pad > avail or bytes > avail - pad) return error.OutOfMemory;
    arena.used += pad;
    const raw = std.arena.alloc(arena, bytes) catch return error.OutOfMemory;
    const items = @ptrCast([*]FeedItem, raw)[0..MAX_ITEMS];

    var p = FeedParser{
        .arena = arena,
        .xml = std_xml.parserInit(.utf8),
        .items = items,
        .count = 0,
        .cur = FeedItem{
            .title = "",
            .link = "",
            .guid = "",
            .description = "",
            .published_raw = "",
            .published_unix = -1,
        },
        .meta = Feed{
            .title = "",
            .link = "",
            .description = "",
            .format = .rss2,
            .items = items[0..0],
        },
        .scratch = undefined,
        .slen = 0,
        .state = 0,
        .kind = 0,
        .depth = 0,
        .err = null,
        .finished = false,
    };
    return p;
}

pub fn feed(p: *FeedParser, bytes: []const u8) RssError!void {
    if (p.err) |e| return e;
    if (p.finished) {
        p.err = error.Malformed;
        return error.Malformed;
    }
    markSawNonWs(p, bytes);
    feedCore(p, bytes) catch |e| {
        if (p.err == null) p.err = e;
        return getErr(p);
    };
    return;
}

fn finishCore(p: *FeedParser) RssError!void {
    var node: std_xml.Node = undefined;
    node.kind = 0;
    var ev = std_xml.finish(&p.xml, &node);
    while (true) {
        if (ev == .eof) break;
        if (ev == .malformed) {
            if (p.kind == 0 and (p.state & ST_SAW_NONWS) == 0) return error.UnsupportedRoot;
            return mapXmlError(p);
        }
        if (ev == .need_more) {
            ev = std_xml.finish(&p.xml, &node);
            continue;
        }
        if (ev != .none) try processEvent(p, ev, &node);
        ev = std_xml.feed(&p.xml, "", &node);
        if (ev == .need_more) ev = std_xml.finish(&p.xml, &node);
    }
    if (p.kind == 0) return error.UnsupportedRoot;
    if (p.kind == 1) {
        p.meta.format = .rss2;
    } else if (p.kind == 2) {
        p.meta.format = .atom;
    } else {
        return error.UnsupportedRoot;
    }
    p.meta.items = p.items[0..@intCast(usize, p.count)];
    p.finished = true;
    p.depth = getDepth(p);
    return;
}

pub fn finish(p: *FeedParser) RssError!Feed {
    if (p.err) |e| return e;
    if (p.finished) return p.meta;
    finishCore(p) catch |e| {
        if (p.err == null) p.err = e;
        return getErr(p);
    };
    return p.meta;
}

pub fn parse(arena: *std.arena.Arena, bytes: []const u8) RssError!Feed {
    var p = try init(arena);
    try feed(&p, bytes);
    return try finish(&p);
}
