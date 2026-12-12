// cache.zig — z98wall wall.ini config and COLLECT\MANIFEST.INI collection cache.
//
// P5-M3 Task 14 (spec §8.2). INI only; std_json and HTTPS fetch are Task 15.
//
// wall.ini (flat INI, defaults when missing, unknown keys ignored):
//   mode=folder|collection|fetch   (default folder)
//   folder=C:\PICS
//   collection=COLLECT
//   keep=5                          (clamped 1..50)
//   manifest_url=
//   source=static|custom|nasa|wikimedia  (default static)
//   api_key=DEMO_KEY
//   http_contact=                   (required for wikimedia; default empty)
//   credit=                         (optional calendar line; default empty)
//   ntfy_topic=                     (optional ingest notification topic)
//
// COLLECT\MANIFEST.INI (body; std_state appends a [crc32] guard when it fits):
//   version=1
//   next=0
//   keep=5
//   [0]
//   id=...
//   file=IMG000.JPG
//   crc=DEADBEEF
//   fetched=1
//   title=...
//   credit=...
//   width=0
//   height=0
//   bytes=0
//   mime=0                         (fetch Mime code; 0=unknown)
//
// `fetched` is the Task 14 monotonic counter: a new slot gets
// `max(existing fetched)+1`; eviction removes the smallest fetched value and
// breaks a tie at the lowest slot. Task 15 may replace it with YYYYMMDDHHMMSS.
// A CRC mismatch, missing slot file, or unreadable slot is skipped; a
// corrupt/truncated manifest is rejected so the caller keeps the last
// wallpaper. Slot files are encoded originals IMG000.*.. (std_path83-nameable).
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const parse_mod = @import("std_parse.zig");
const path83 = @import("std_path83.zig");
const state_mod = @import("std_state.zig");

pub const MAX_KEEP: u32 = 50;
const SLOT_COUNT: usize = 50;

pub const MAX_PATH: usize = 260;
pub const MAX_ID: usize = 64;
pub const MAX_FILE: usize = 16;
pub const MAX_TITLE: usize = 96;
pub const MAX_CREDIT: usize = 96;
pub const MAX_URL: usize = 260;
pub const MAX_API_KEY: usize = 128;
pub const MAX_HTTP_CONTACT: usize = 128;
pub const MAX_MANIFEST_BYTES: usize = 20480;
pub const CONFIG_MAX: usize = 4096;

pub const CONFIG_NAME: []const u8 = "wall.ini";
pub const MANIFEST_NAME: []const u8 = "MANIFEST.INI";

pub const Mode = enum(u8) { folder, collection, fetch };
pub const Source = enum(u8) { static, custom, nasa, wikimedia };

pub const Config = struct {
    mode: Mode,
    folder: [MAX_PATH]u8,
    folder_len: usize,
    collection: [MAX_PATH]u8,
    collection_len: usize,
    keep: u32,
    manifest_url: [MAX_URL]u8,
    manifest_url_len: usize,
    source: Source,
    api_key: [MAX_API_KEY]u8,
    api_key_len: usize,
    http_contact: [MAX_HTTP_CONTACT]u8,
    http_contact_len: usize,
    credit: [MAX_CREDIT]u8,
    credit_len: usize,
    ntfy_topic: [MAX_CREDIT]u8,
    ntfy_topic_len: usize,
};

pub const Slot = struct {
    used: bool,
    id: [MAX_ID]u8,
    id_len: usize,
    file: [MAX_FILE]u8,
    file_len: usize,
    crc: u32,
    fetched: u64,
    title: [MAX_TITLE]u8,
    title_len: usize,
    credit: [MAX_CREDIT]u8,
    credit_len: usize,
    width: i32,
    height: i32,
    bytes: u32,
    mime: u8,
};

pub const Manifest = struct {
    version: u32,
    next: u32,
    keep: u32,
    slots: [SLOT_COUNT]Slot,
};

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn copyStr(dst: []u8, src: []const u8) usize {
    var n: usize = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

pub fn clampKeep(v: u32) u32 {
    if (v < 1) return 1;
    if (v > MAX_KEEP) return MAX_KEEP;
    return v;
}

// --- wall.ini ---------------------------------------------------------------

pub fn defaultConfig(cfg: *Config) void {
    cfg.mode = Mode.folder;
    cfg.keep = 5;
    cfg.folder_len = copyStr(cfg.folder[0..], "C:\\PICS");
    cfg.collection_len = copyStr(cfg.collection[0..], "COLLECT");
    cfg.manifest_url_len = 0;
    cfg.source = Source.static;
    cfg.api_key_len = copyStr(cfg.api_key[0..], "DEMO_KEY");
    cfg.http_contact_len = 0;
    cfg.credit_len = 0;
    cfg.ntfy_topic_len = 0;
}

pub fn folderSlice(cfg: *const Config) []const u8 {
    return cfg.folder[0..cfg.folder_len];
}

pub fn collectionSlice(cfg: *const Config) []const u8 {
    return cfg.collection[0..cfg.collection_len];
}

pub fn manifestUrlSlice(cfg: *const Config) []const u8 {
    return cfg.manifest_url[0..cfg.manifest_url_len];
}

pub fn sourceValue(cfg: *const Config) Source {
    return cfg.source;
}

pub fn apiKeySlice(cfg: *const Config) []const u8 {
    return cfg.api_key[0..cfg.api_key_len];
}

pub fn httpContactSlice(cfg: *const Config) []const u8 {
    return cfg.http_contact[0..cfg.http_contact_len];
}

pub fn creditSlice(cfg: *const Config) []const u8 {
    return cfg.credit[0..cfg.credit_len];
}

pub fn ntfyTopicSlice(cfg: *const Config) []const u8 {
    return cfg.ntfy_topic[0..cfg.ntfy_topic_len];
}

pub fn setFolder(cfg: *Config, path: []const u8) void {
    cfg.folder_len = copyStr(cfg.folder[0..], path);
}

pub fn setCollection(cfg: *Config, name: []const u8) void {
    cfg.collection_len = copyStr(cfg.collection[0..], name);
}

fn parseConfigKey(key: []const u8, val: []const u8, cfg: *Config) void {
    if (eq(key, "mode")) {
        if (eq(val, "folder")) {
            cfg.mode = Mode.folder;
        } else if (eq(val, "collection")) {
            cfg.mode = Mode.collection;
        } else if (eq(val, "fetch")) {
            cfg.mode = Mode.fetch;
        }
        return;
    }
    if (eq(key, "folder")) {
        cfg.folder_len = copyStr(cfg.folder[0..], val);
        return;
    }
    if (eq(key, "collection")) {
        cfg.collection_len = copyStr(cfg.collection[0..], val);
        return;
    }
    if (eq(key, "keep")) {
        if (parse_mod.parseUint(val)) |v| cfg.keep = clampKeep(v);
        return;
    }
    if (eq(key, "manifest_url")) {
        cfg.manifest_url_len = copyStr(cfg.manifest_url[0..], val);
        return;
    }
    if (eq(key, "source")) {
        if (eq(val, "static")) {
            cfg.source = Source.static;
        } else if (eq(val, "custom")) {
            cfg.source = Source.custom;
        } else if (eq(val, "nasa")) {
            cfg.source = Source.nasa;
        } else if (eq(val, "wikimedia")) {
            cfg.source = Source.wikimedia;
        }
        return;
    }
    if (eq(key, "api_key")) {
        cfg.api_key_len = copyStr(cfg.api_key[0..], val);
        return;
    }
    if (eq(key, "http_contact")) {
        cfg.http_contact_len = copyStr(cfg.http_contact[0..], val);
        return;
    }
    if (eq(key, "credit")) {
        cfg.credit_len = copyStr(cfg.credit[0..], val);
        return;
    }
    if (eq(key, "ntfy_topic")) {
        cfg.ntfy_topic_len = copyStr(cfg.ntfy_topic[0..], val);
        return;
    }
}

pub fn parseConfig(body: []const u8, cfg: *Config) void {
    var start: usize = 0;
    while (start <= body.len) {
        var end: usize = start;
        while (end < body.len and body[end] != '\n') : (end += 1) {}
        var line = body[start..end];
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        line = std.str.trim(line);
        if (line.len > 0 and line[0] != '#' and line[0] != ';') {
            if (std.str.findChar(line, '=')) |eq_at| {
                const key = std.str.trim(line[0..eq_at]);
                const val = std.str.trim(line[eq_at + 1 ..]);
                parseConfigKey(key, val, cfg);
            }
        }
        if (end == body.len) break;
        start = end + 1;
    }
}

pub fn loadConfig(path: []const u8, cfg: *Config) void {
    var store: [CONFIG_MAX]u8 = undefined;
    var ar = arena_mod.init(store[0..]);
    const body = file_mod.readAll(&ar, path) catch return;
    parseConfig(body, cfg);
}

// --- MANIFEST.INI -----------------------------------------------------------

pub fn emptyManifest(keep: u32, m: *Manifest) void {
    m.version = 1;
    m.next = 0;
    m.keep = clampKeep(keep);
    var i: usize = 0;
    while (i < SLOT_COUNT) : (i += 1) {
        m.slots[i].used = false;
        m.slots[i].id_len = 0;
        m.slots[i].file_len = 0;
        m.slots[i].crc = 0;
        m.slots[i].fetched = 0;
        m.slots[i].title_len = 0;
        m.slots[i].credit_len = 0;
        m.slots[i].width = 0;
        m.slots[i].height = 0;
        m.slots[i].bytes = 0;
        m.slots[i].mime = 0;
    }
}

fn parseHex32(s: []const u8) ?u32 {
    var p: usize = 0;
    if (s.len >= 2 and s[0] == '0' and (s[1] == 'x' or s[1] == 'X')) p = 2;
    if (p >= s.len) return null;
    var v: u32 = 0;
    while (p < s.len) : (p += 1) {
        const c = s[p];
        var d: u32 = 0;
        if (c >= '0' and c <= '9') {
            d = @intCast(u32, c - '0');
        } else if (c >= 'a' and c <= 'f') {
            d = @intCast(u32, c - 'a') + 10;
        } else if (c >= 'A' and c <= 'F') {
            d = @intCast(u32, c - 'A') + 10;
        } else {
            return null;
        }
        v = (v << 4) | d;
    }
    return v;
}

fn parseSection(line: []const u8, in_slot: *bool, cur: *usize) bool {
    const close = std.str.findChar(line, ']') orelse return false;
    if (close <= 1) return false;
    var i: usize = 1;
    var v: u32 = 0;
    var any = false;
    while (i < close) : (i += 1) {
        const c = line[i];
        if (c < '0' or c > '9') {
            in_slot.* = false;
            return true;
        }
        v = v * 10 + @intCast(u32, c - '0');
        any = true;
    }
    if (!any) return false;
    if (v >= MAX_KEEP) return false;
    in_slot.* = true;
    cur.* = @intCast(usize, v);
    return true;
}

fn parseSlotKey(s: *Slot, key: []const u8, val: []const u8) bool {
    if (eq(key, "id")) {
        s.id_len = copyStr(s.id[0..], val);
        return true;
    }
    if (eq(key, "file")) {
        s.file_len = copyStr(s.file[0..], val);
        return true;
    }
    if (eq(key, "crc")) {
        if (parseHex32(val)) |v| {
            s.crc = v;
            return true;
        }
        return false;
    }
    if (eq(key, "fetched")) {
        if (parse_mod.parseUint64(val)) |v| {
            s.fetched = v;
            return true;
        }
        return false;
    }
    if (eq(key, "title")) {
        s.title_len = copyStr(s.title[0..], val);
        return true;
    }
    if (eq(key, "credit")) {
        s.credit_len = copyStr(s.credit[0..], val);
        return true;
    }
    if (eq(key, "width")) {
        if (parse_mod.parseInt(val)) |v| {
            if (v < 0) return false;
            s.width = v;
            return true;
        }
        return false;
    }
    if (eq(key, "height")) {
        if (parse_mod.parseInt(val)) |v| {
            if (v < 0) return false;
            s.height = v;
            return true;
        }
        return false;
    }
    if (eq(key, "bytes")) {
        if (parse_mod.parseUint(val)) |v| {
            s.bytes = v;
            return true;
        }
        return false;
    }
    if (eq(key, "mime")) {
        if (parse_mod.parseUint(val)) |v| {
            if (v > 7) return false;
            s.mime = @intCast(u8, v);
            return true;
        }
        return false;
    }
    return true;
}

pub fn parseManifest(body: []const u8, keep_hint: u32, m: *Manifest) bool {
    emptyManifest(keep_hint, m);
    var have_v = false;
    var have_n = false;
    var have_k = false;
    var version: u32 = 0;
    var next: u32 = 0;
    var body_keep: u32 = 0;
    var in_slot = false;
    var cur: usize = 0;
    var start: usize = 0;
    while (start <= body.len) {
        var end: usize = start;
        while (end < body.len and body[end] != '\n') : (end += 1) {}
        var line = body[start..end];
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        line = std.str.trim(line);
        if (line.len > 0 and line[0] != '#' and line[0] != ';') {
            if (line[0] == '[') {
                if (!parseSection(line, &in_slot, &cur)) return false;
                if (in_slot) {
                    const slot = &m.slots[cur];
                    slot.used = true;
                    slot.id_len = 0;
                    slot.file_len = 0;
                    slot.crc = 0;
                    slot.fetched = 0;
                    slot.title_len = 0;
                    slot.credit_len = 0;
                    slot.width = 0;
                    slot.height = 0;
                    slot.bytes = 0;
                    slot.mime = 0;
                }
            } else if (std.str.findChar(line, '=')) |eq_at| {
                const key = std.str.trim(line[0..eq_at]);
                const val = std.str.trim(line[eq_at + 1 ..]);
                if (in_slot) {
                    if (!parseSlotKey(&m.slots[cur], key, val)) return false;
                } else {
                    if (eq(key, "version")) {
                        if (parse_mod.parseUint(val)) |v| {
                            version = v;
                            have_v = true;
                        } else {
                            return false;
                        }
                    } else if (eq(key, "next")) {
                        if (parse_mod.parseUint(val)) |v| {
                            next = v;
                            have_n = true;
                        } else {
                            return false;
                        }
                    } else if (eq(key, "keep")) {
                        if (parse_mod.parseUint(val)) |v| {
                            body_keep = v;
                            have_k = true;
                        } else {
                            return false;
                        }
                    }
                }
            }
        }
        if (end == body.len) break;
        start = end + 1;
    }
    if (!have_v or !have_n or !have_k) return false;
    if (version != 1) return false;
    if (body_keep < 1 or body_keep > MAX_KEEP) return false;
    m.version = version;
    m.keep = clampKeep(keep_hint);
    m.next = next % m.keep;
    return true;
}

fn put(out: []u8, pos: *usize, s: []const u8) bool {
    if (pos.* + s.len > out.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) out[pos.* + i] = s[i];
    pos.* += s.len;
    return true;
}

fn putU32(out: []u8, pos: *usize, v: u32) bool {
    var buf: [16]u8 = undefined;
    const s = parse_mod.utoa(buf[0..], v);
    return put(out, pos, s);
}

fn putI32(out: []u8, pos: *usize, v: i32) bool {
    if (v < 0) {
        if (!put(out, pos, "-")) return false;
        return putU32(out, pos, @intCast(u32, -v));
    }
    return putU32(out, pos, @intCast(u32, v));
}

fn putU64(out: []u8, pos: *usize, v: u64) bool {
    var buf: [24]u8 = undefined;
    const s = parse_mod.utoa64(buf[0..], v);
    return put(out, pos, s);
}

fn putHex32(out: []u8, pos: *usize, v: u32) bool {
    var buf: [8]u8 = undefined;
    var shift: u32 = 28;
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        const nib: u32 = (v >> shift) & 0xF;
        if (nib < 10) {
            buf[i] = @intCast(u8, '0' + nib);
        } else {
            buf[i] = @intCast(u8, 'A' + (nib - 10));
        }
        if (i < 7) shift -= 4;
    }
    return put(out, pos, buf[0..]);
}

pub fn formatManifest(m: *const Manifest, out: []u8) ?usize {
    var pos: usize = 0;
    if (!put(out, &pos, "version=")) return null;
    if (!putU32(out, &pos, m.version)) return null;
    if (!put(out, &pos, "\nnext=")) return null;
    if (!putU32(out, &pos, m.next)) return null;
    if (!put(out, &pos, "\nkeep=")) return null;
    if (!putU32(out, &pos, m.keep)) return null;
    if (!put(out, &pos, "\n")) return null;
    const limit: usize = @intCast(usize, m.keep);
    var i: usize = 0;
    while (i < limit) : (i += 1) {
        const s = &m.slots[i];
        if (!s.used) continue;
        if (!put(out, &pos, "[")) return null;
        if (!putU32(out, &pos, @intCast(u32, i))) return null;
        if (!put(out, &pos, "]\nid=")) return null;
        if (!put(out, &pos, s.id[0..s.id_len])) return null;
        if (!put(out, &pos, "\nfile=")) return null;
        if (!put(out, &pos, s.file[0..s.file_len])) return null;
        if (!put(out, &pos, "\ncrc=")) return null;
        if (!putHex32(out, &pos, s.crc)) return null;
        if (!put(out, &pos, "\nfetched=")) return null;
        if (!putU64(out, &pos, s.fetched)) return null;
        if (!put(out, &pos, "\ntitle=")) return null;
        if (!put(out, &pos, s.title[0..s.title_len])) return null;
        if (!put(out, &pos, "\ncredit=")) return null;
        if (!put(out, &pos, s.credit[0..s.credit_len])) return null;
        if (!put(out, &pos, "\nwidth=")) return null;
        if (!putI32(out, &pos, s.width)) return null;
        if (!put(out, &pos, "\nheight=")) return null;
        if (!putI32(out, &pos, s.height)) return null;
        if (!put(out, &pos, "\nbytes=")) return null;
        if (!putU32(out, &pos, s.bytes)) return null;
        if (!put(out, &pos, "\nmime=")) return null;
        if (!putU32(out, &pos, @intCast(u32, s.mime))) return null;
        if (!put(out, &pos, "\n")) return null;
    }
    return pos;
}

// --- path helpers -----------------------------------------------------------

pub fn join(dir: []const u8, name: []const u8, out: []u8) ?[]const u8 {
    var sep: u8 = '\\';
    if (!@isWindows()) sep = '/';
    var add_sep = false;
    if (dir.len > 0) {
        const last = dir[dir.len - 1];
        if (last != '\\' and last != '/') add_sep = true;
    }
    var need: usize = dir.len + name.len;
    if (add_sep) need += 1;
    if (need > out.len) return null;
    var at: usize = 0;
    var i: usize = 0;
    while (i < dir.len) : (i += 1) {
        out[at] = dir[i];
        at += 1;
    }
    if (add_sep) {
        out[at] = sep;
        at += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        out[at] = name[i];
        at += 1;
    }
    return out[0..need];
}

pub fn manifestPath(dir: []const u8, out: []u8) ?[]const u8 {
    return join(dir, MANIFEST_NAME, out);
}

pub fn slotPath(dir: []const u8, file: []const u8, out: []u8) ?[]const u8 {
    return join(dir, file, out);
}

pub fn isDotName(name: []const u8) bool {
    if (name.len == 1 and name[0] == '.') return true;
    if (name.len == 2 and name[0] == '.' and name[1] == '.') return true;
    return false;
}

// Build an 8.3 slot name (IMG000.PNG..IMG049.JPG) via std_path83.
pub fn slotFileName(index: u32, ext: []const u8, out: []u8) ?usize {
    var raw: [16]u8 = undefined;
    var p: usize = 0;
    raw[p] = 'I';
    p += 1;
    raw[p] = 'M';
    p += 1;
    raw[p] = 'G';
    p += 1;
    raw[p] = @intCast(u8, '0' + ((index / 100) % 10));
    p += 1;
    raw[p] = @intCast(u8, '0' + ((index / 10) % 10));
    p += 1;
    raw[p] = @intCast(u8, '0' + (index % 10));
    p += 1;
    if (ext.len > 0) {
        raw[p] = '.';
        p += 1;
        var i: usize = 0;
        while (i < ext.len and p < raw.len) : (i += 1) {
            raw[p] = ext[i];
            p += 1;
        }
    }
    return path83.sanitizeFilename(raw[0..p], out) catch null;
}

// --- manifest persistence ---------------------------------------------------

fn putGuard(data: []u8, pos: *usize, body: []const u8) bool {
    if (!put(data, pos, "[crc32]\nhash=0x")) return false;
    var hash: [8]u8 = undefined;
    const h = state_mod.crc32(body);
    var shift: u32 = 28;
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        const nib: u32 = (h >> shift) & 0xF;
        if (nib < 10) {
            hash[i] = @intCast(u8, '0' + nib);
        } else {
            hash[i] = @intCast(u8, 'a' + (nib - 10));
        }
        if (i < 7) shift -= 4;
    }
    if (!put(data, pos, hash[0..])) return false;
    if (!put(data, pos, "\n")) return false;
    return true;
}

// Large manifests cannot use std_state (4096 B cap), so keep the same
// [crc32]/hash trailer by hand: the CRC guard, not structural parsing, is what
// rejects a truncated body. Rollback (.tp/.bk) is not used above the cap.
// `data` is a caller buffer of at least MAX_MANIFEST_BYTES + 64 bytes: the body
// (from `body`) plus the [crc32] trailer are assembled there.
fn writeGuarded(path: []const u8, body: []const u8, data: []u8) bool {
    var pos: usize = 0;
    if (!put(data, &pos, body)) return false;
    if (!putGuard(data, &pos, body)) return false;
    file_mod.writeAll(path, data[0..pos]) catch return false;
    return true;
}

// Manifest bodies are 20 KiB+, so the working buffers come from a short-lived
// GPA instead of a >4 KB stack local. Explicit cleanup (no defer: this compiler
// runs a function-top defer before the tail expression) releases every mapping.
fn manifestFail(g: *std.gpa.Gpa) bool {
    std.gpa.gpaDeinit(g);
    return false;
}

pub fn saveManifest(dir: []const u8, m: *const Manifest) bool {
    var cfg = std.gpa.gpaConfigTarget64();
    var g = std.gpa.gpaInit(cfg) catch return false;
    const mem = std.gpa.gpaAlloc(&g, MAX_MANIFEST_BYTES + 64, 8) orelse return manifestFail(&g);
    const data = mem[0 .. MAX_MANIFEST_BYTES + 64];
    var pathbuf: [MAX_PATH]u8 = undefined;
    const path = manifestPath(dir, pathbuf[0..]) orelse return manifestFail(&g);
    const n = formatManifest(m, data[0..MAX_MANIFEST_BYTES]) orelse return manifestFail(&g);
    if (n + 64 <= 4096) {
        state_mod.writeTextState(path, data[0..n]) catch return manifestFail(&g);
    } else {
        if (!writeGuarded(path, data[0..n], data)) return manifestFail(&g);
    }
    std.gpa.gpaDeinit(&g);
    return true;
}

pub fn loadManifest(dir: []const u8, keep_hint: u32, m: *Manifest) bool {
    var pathbuf: [MAX_PATH]u8 = undefined;
    const path = manifestPath(dir, pathbuf[0..]) orelse return false;
    var cfg = std.gpa.gpaConfigTarget64();
    var g = std.gpa.gpaInit(cfg) catch return false;
    const span = MAX_MANIFEST_BYTES + 64;
    const mem = std.gpa.gpaAlloc(&g, 2 * span, 8) orelse return manifestFail(&g);
    var a1 = arena_mod.init(mem[0..span]);
    const raw = file_mod.readAll(&a1, path) catch return manifestFail(&g);
    // Every manifest this app writes carries the [crc32] trailer. A missing
    // trailer means a truncated/foreign file: reject rather than parse a
    // partial body structurally.
    if (std.str.indexOf(raw, "[crc32]") == null) return manifestFail(&g);
    var a2 = arena_mod.init(mem[span .. 2 * span]);
    const body = state_mod.readTextState(&a2, path) catch return manifestFail(&g);
    const ok = parseManifest(body, keep_hint, m);
    std.gpa.gpaDeinit(&g);
    return ok;
}

// --- slot operations --------------------------------------------------------

pub fn slotUsed(m: *const Manifest, idx: u32) bool {
    return m.slots[@intCast(usize, idx)].used;
}

fn slotUsable(m: *const Manifest, idx: u32) bool {
    const s = &m.slots[@intCast(usize, idx)];
    return s.used and s.id_len > 0 and s.file_len > 0;
}

pub fn findId(m: *const Manifest, id: []const u8) ?u32 {
    const limit: usize = @intCast(usize, m.keep);
    var i: usize = 0;
    while (i < limit) : (i += 1) {
        const s = &m.slots[i];
        if (s.used and eq(s.id[0..s.id_len], id)) return @intCast(u32, i);
    }
    return null;
}

fn freeSlot(m: *const Manifest) ?u32 {
    const limit: usize = @intCast(usize, m.keep);
    var i: usize = 0;
    while (i < limit) : (i += 1) {
        if (!m.slots[i].used) return @intCast(u32, i);
    }
    return null;
}

fn maxFetched(m: *const Manifest) u64 {
    const limit: usize = @intCast(usize, m.keep);
    var mx: u64 = 0;
    var i: usize = 0;
    while (i < limit) : (i += 1) {
        const s = &m.slots[i];
        if (s.used and s.fetched > mx) mx = s.fetched;
    }
    return mx;
}

pub fn nextFetched(m: *const Manifest) u64 {
    const mx = maxFetched(m);
    if (mx == 0xFFFFFFFFFFFFFFFF) return mx;
    return mx + 1;
}

fn evictSlot(m: *const Manifest) u32 {
    const limit: usize = @intCast(usize, m.keep);
    var best: usize = 0;
    var i: usize = 1;
    while (i < limit) : (i += 1) {
        if (m.slots[i].fetched < m.slots[best].fetched) best = i;
    }
    return @intCast(u32, best);
}

pub fn addSlot(m: *Manifest, id: []const u8, file: []const u8,
    crc: u32, title: []const u8, credit: []const u8) ?u32 {
    return addSlotMeta(m, id, file, crc, title, credit, 0, 0, 0, 0);
}

pub fn addSlotMeta(m: *Manifest, id: []const u8, file: []const u8,
    crc: u32, title: []const u8, credit: []const u8,
    width: i32, height: i32, bytes: u32, mime: u8) ?u32 {
    if (id.len == 0 or file.len == 0) return null;
    if (findId(m, id) != null) return null;
    const fetched = nextFetched(m);
    var idx: u32 = 0;
    if (freeSlot(m)) |f| {
        idx = f;
    } else {
        idx = evictSlot(m);
    }
    const s = &m.slots[@intCast(usize, idx)];
    s.used = true;
    s.id_len = copyStr(s.id[0..], id);
    s.file_len = copyStr(s.file[0..], file);
    s.crc = crc;
    s.fetched = fetched;
    s.title_len = copyStr(s.title[0..], title);
    s.credit_len = copyStr(s.credit[0..], credit);
    s.width = width;
    s.height = height;
    s.bytes = bytes;
    s.mime = mime;
    return idx;
}

pub fn selectNext(m: *Manifest) ?u32 {
    if (m.keep == 0) return null;
    const k: u32 = m.keep;
    var i: u32 = m.next % k;
    var n: u32 = 0;
    while (n < k) : (n += 1) {
        if (slotUsable(m, i)) {
            m.next = (i + 1) % k;
            return i;
        }
        i = (i + 1) % k;
    }
    return null;
}

pub fn slotId(m: *const Manifest, idx: u32) []const u8 {
    const s = &m.slots[@intCast(usize, idx)];
    return s.id[0..s.id_len];
}

pub fn slotFile(m: *const Manifest, idx: u32) []const u8 {
    const s = &m.slots[@intCast(usize, idx)];
    return s.file[0..s.file_len];
}

pub fn slotCrc(m: *const Manifest, idx: u32) u32 {
    return m.slots[@intCast(usize, idx)].crc;
}

pub fn slotFetched(m: *const Manifest, idx: u32) u64 {
    return m.slots[@intCast(usize, idx)].fetched;
}

pub fn nextFreeSlot(m: *const Manifest) ?u32 {
    return freeSlot(m);
}

pub fn nextFetchSlot(m: *const Manifest) ?u32 {
    if (m.keep == 0) return null;
    if (freeSlot(m)) |f| return f;
    return evictSlot(m);
}

pub fn slotWidth(m: *const Manifest, idx: u32) i32 {
    return m.slots[@intCast(usize, idx)].width;
}

pub fn slotHeight(m: *const Manifest, idx: u32) i32 {
    return m.slots[@intCast(usize, idx)].height;
}

pub fn slotBytes(m: *const Manifest, idx: u32) u32 {
    return m.slots[@intCast(usize, idx)].bytes;
}

pub fn slotMime(m: *const Manifest, idx: u32) u8 {
    return m.slots[@intCast(usize, idx)].mime;
}

pub fn slotTitle(m: *const Manifest, idx: u32) []const u8 {
    const s = &m.slots[@intCast(usize, idx)];
    return s.title[0..s.title_len];
}

pub fn slotCredit(m: *const Manifest, idx: u32) []const u8 {
    const s = &m.slots[@intCast(usize, idx)];
    return s.credit[0..s.credit_len];
}

pub fn crcMatches(src: []const u8, want: u32) bool {
    return state_mod.crc32(src) == want;
}
