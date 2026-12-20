// state.zig -- z9git resume state, discovery, ref lists and request building.

const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const objects = @import("objects.zig");
const pack_mod = @import("pack.zig");
const pkt = @import("pkt.zig");
const checkout = @import("checkout.zig");
const repo = @import("repo.zig");

const ObjectId = repo.ObjectId;
const GitError = repo.GitError;
pub const RefEntry = repo.RefEntry;

const STATE_ID_CAP: usize = 4096;
const MODE_GITLINK: u32 = 57344; // 160000

var g_empty_byte: [1]u8 = undefined;

fn joinUrl(arena: *arena_mod.Arena, a: []const u8, b: []const u8) ![]u8 {
    const n = a.len + b.len;
    const raw = arena_mod.alloc(arena, n) catch return error.OutOfMemory;
    var i: usize = 0;
    while (i < a.len) : (i += 1) raw[i] = a[i];
    i = 0;
    while (i < b.len) : (i += 1) raw[a.len + i] = b[i];
    return raw[0..n];
}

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

// --- ref discovery and request building --------------------------------------

pub const Ref = struct { name: []const u8, id: [20]u8 };

const RefList = struct {
    items: []Ref,
    len: usize,
    cap: usize,
};

fn refAppend(arena: *arena_mod.Arena, list: *RefList, name: []const u8, id: [20]u8) GitError!void {
    if (list.len == list.cap) {
        var ncap: usize = 16;
        if (list.cap != 0) ncap = list.cap * 2;
        const raw = arena_mod.alloc(arena, ncap * @sizeOf(Ref)) catch return error.OutOfMemory;
        const next = @ptrCast([*]Ref, raw)[0..ncap];
        var i: usize = 0;
        while (i < list.len) : (i += 1) next[i] = list.items[i];
        list.items = next;
        list.cap = ncap;
    }
    list.items[list.len].name = name;
    var i: usize = 0;
    while (i < 20) : (i += 1) list.items[list.len].id[i] = id[i];
    list.len += 1;
}

pub const Discovery = struct {
    refs: []Ref,
    head_id: [20]u8,
    has_head: bool,
    head_target: []const u8,
};

fn trimEol(s: []const u8) []const u8 {
    var end = s.len;
    while (end > 0 and (s[end - 1] == '\n' or s[end - 1] == '\r')) end -= 1;
    return s[0..end];
}

fn findSymref(caps: []const u8) []const u8 {
    var i: usize = 0;
    while (i < caps.len) {
        while (i < caps.len and (caps[i] == ' ' or caps[i] == '\t')) : (i += 1) {}
        var j = i;
        while (j < caps.len and caps[j] != ' ' and caps[j] != '\t') : (j += 1) {}
        const tok = caps[i..j];
        if (startsWith(tok, "symref=HEAD:")) return tok[12..];
        i = j;
    }
    return "";
}

pub fn parseDiscovery(arena: *arena_mod.Arena, body: []const u8) GitError!Discovery {
    const raw0 = arena_mod.alloc(arena, 16 * @sizeOf(Ref)) catch return error.OutOfMemory;
    var list = RefList{
        .items = @ptrCast([*]Ref, raw0)[0..16],
        .len = 0,
        .cap = 16,
    };
    var saw_service = false;
    var caps_done = false;
    var head_id: [20]u8 = undefined;
    var hz: usize = 0;
    while (hz < 20) : (hz += 1) head_id[hz] = 0;
    var has_head = false;
    var head_target: []const u8 = "";
    var pos: usize = 0;
    while (true) {
        const maybe = pkt.decodeAt(body, pos) catch return error.Protocol;
        const p = maybe orelse break;
        pos += p.total_len;
        if (!saw_service) {
            if (p.kind != .data) return error.Protocol;
            const line = trimEol(p.payload);
            if (!eq(line, "# service=git-upload-pack")) return error.Protocol;
            saw_service = true;
            continue;
        }
        if (p.kind != .data) continue;
        var line = trimEol(p.payload);
        if (line.len == 0) continue;

        var caps: []const u8 = "";
        const nul = findByte(line, 0, 0);
        if (nul < line.len) {
            caps = line[nul + 1 ..];
            line = line[0..nul];
        }
        if (!caps_done and caps.len != 0) {
            head_target = findSymref(caps);
            caps_done = true;
        }
        if (line.len < 41 or line[40] != ' ') return error.Protocol;
        var id: [20]u8 = undefined;
        if (!parseId(line[0..40], &id)) return error.Protocol;
        const name = line[41..];
        if (name.len == 0) return error.Protocol;
        if (eq(name, "HEAD")) {
            var hk: usize = 0;
            while (hk < 20) : (hk += 1) head_id[hk] = id[hk];
            has_head = true;
            continue;
        }
        if (endsWith(name, "^{}")) continue;
        if (startsWith(name, "refs/pull/")) continue;
        try refAppend(arena, &list, name, id);
    }
    if (!saw_service or list.len == 0) return error.Protocol;
    var d: Discovery = undefined;
    d.refs = list.items[0..list.len];
    var k: usize = 0;
    while (k < 20) : (k += 1) d.head_id[k] = head_id[k];
    d.has_head = has_head;
    d.head_target = head_target;
    return d;
}

fn copyAt(dst: []u8, pos: *usize, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) {
        dst[pos.* + i] = src[i];
    }
    pos.* += src.len;
}

fn appendDecAt(dst: []u8, pos: *usize, v0: u64) void {
    var tmp: [24]u8 = undefined;
    var n: usize = 0;
    var v = v0;
    if (v == 0) {
        dst[pos.*] = '0';
        pos.* += 1;
        return;
    }
    while (v != 0) : (v = v / 10) {
        tmp[n] = @intCast(u8, v % 10) + '0';
        n += 1;
    }
    var i: usize = n;
    while (i > 0) : (i -= 1) {
        dst[pos.*] = tmp[i - 1];
        pos.* += 1;
    }
}

pub fn collectWanted(arena: *arena_mod.Arena, refs: []const Ref, out_raw: *[]u8, out_count: *usize) GitError!void {
    const ids_raw = arena_mod.alloc(arena, refs.len * 20) catch return error.OutOfMemory;
    var count: usize = 0;
    var i: usize = 0;
    while (i < refs.len) : (i += 1) {
        var dup = false;
        var j: usize = 0;
        while (j < count) : (j += 1) {
            var same = true;
            var k: usize = 0;
            while (k < 20) : (k += 1) {
                if (ids_raw[j * 20 + k] != refs[i].id[k]) {
                    same = false;
                    break;
                }
            }
            if (same) {
                dup = true;
                break;
            }
        }
        if (dup) continue;
        var k: usize = 0;
        while (k < 20) : (k += 1) ids_raw[count * 20 + k] = refs[i].id[k];
        count += 1;
    }
    if (count == 0) return error.Protocol;
    out_raw.* = ids_raw[0 .. count * 20];
    out_count.* = count;
}

pub fn buildRequestEx(arena: *arena_mod.Arena, want_raw: []const u8, want_count: usize, have_raw: []const u8, have_count: usize, depth: u32, deepen_relative: bool, shallow_raw: []const u8, shallow_count: usize, partial: bool) GitError![]u8 {
    var caps_buf: [64]u8 = undefined;
    var caps_len: usize = 0;
    const base_caps: []const u8 = " ofs-delta";

    var bi: usize = 0;
    while (bi < base_caps.len) : (bi += 1) {
        caps_buf[caps_len] = base_caps[bi];
        caps_len += 1;
    }
    if (deepen_relative) {
        const s: []const u8 = " deepen-relative";
        bi = 0;
        while (bi < s.len) : (bi += 1) {
            caps_buf[caps_len] = s[bi];
            caps_len += 1;
        }
    }
    if (partial) {
        const s: []const u8 = " filter";
        bi = 0;
        while (bi < s.len) : (bi += 1) {
            caps_buf[caps_len] = s[bi];
            caps_len += 1;
        }
    }
    const per_want = 4 + 46 + caps_len;
    const total = want_count * per_want + shallow_count * 53 + 64 + have_count * 50 + 13;
    const raw = arena_mod.alloc(arena, total) catch return error.OutOfMemory;
    const body = raw[0..total];
    var pos: usize = 0;
    var i: usize = 0;
    while (i < want_count) : (i += 1) {
        var payload: [128]u8 = undefined;
        payload[0] = 'w';
        payload[1] = 'a';
        payload[2] = 'n';
        payload[3] = 't';
        payload[4] = ' ';
        var id: [20]u8 = undefined;
        var k: usize = 0;
        while (k < 20) : (k += 1) id[k] = want_raw[i * 20 + k];
        hexId(id, payload[5..45]);
        var plen: usize = 45;
        if (i == 0) {
            var c: usize = 0;
            while (c < caps_len) : (c += 1) {
                payload[plen] = caps_buf[c];
                plen += 1;
            }
        }
        payload[plen] = '\n';
        plen += 1;
        pos += pkt.encode(body[pos..], payload[0..plen]) catch return error.Protocol;
    }
    i = 0;
    while (i < shallow_count) : (i += 1) {
        var payload: [64]u8 = undefined;
        const prefix: []const u8 = "shallow ";
        var p: usize = 0;
        while (p < prefix.len) : (p += 1) payload[p] = prefix[p];
        var id: [20]u8 = undefined;
        var k: usize = 0;
        while (k < 20) : (k += 1) id[k] = shallow_raw[i * 20 + k];
        hexId(id, payload[8..48]);
        payload[48] = '\n';
        pos += pkt.encode(body[pos..], payload[0..49]) catch return error.Protocol;
    }
    if (depth > 0) {
        var payload: [32]u8 = undefined;
        var p: usize = 0;
        const prefix: []const u8 = "deepen ";
        copyAt(payload[0..], &p, prefix);
        appendDecAt(payload[0..], &p, @intCast(u64, depth));
        payload[p] = '\n';
        p += 1;
        pos += pkt.encode(body[pos..], payload[0..p]) catch return error.Protocol;
    }
    if (partial) {
        pos += pkt.encode(body[pos..], "filter blob:none\n") catch return error.Protocol;
    }
    pos += pkt.encodeFlush(body[pos..]) catch return error.Protocol;
    i = 0;
    while (i < have_count) : (i += 1) {
        var payload: [64]u8 = undefined;
        const prefix: []const u8 = "have ";
        var p: usize = 0;
        while (p < prefix.len) : (p += 1) payload[p] = prefix[p];
        var id: [20]u8 = undefined;
        var k: usize = 0;
        while (k < 20) : (k += 1) id[k] = have_raw[i * 20 + k];
        hexId(id, payload[5..45]);
        payload[45] = '\n';
        pos += pkt.encode(body[pos..], payload[0..46]) catch return error.Protocol;
    }
    pos += pkt.encode(body[pos..], "done\n") catch return error.Protocol;
    return body[0..pos];
}

pub fn buildRequest(arena: *arena_mod.Arena, refs: []const Ref) GitError![]u8 {
    var want_raw: []u8 = undefined;
    var want_count: usize = 0;
    try collectWanted(arena, refs, &want_raw, &want_count);
    return buildRequestEx(arena, want_raw, want_count, want_raw, 0, 0, false, want_raw, 0, false);
}

// --- resume state ------------------------------------------------------------

pub const State = struct {
    url: []const u8,
    depth: u32,
    partial: bool,
    have_raw: []u8,
    have_count: usize,
    pack_raw: []u8,
    pack_count: usize,
    complete_raw: []u8,
    complete_count: usize,
    has_prefix: bool,
    prefix_recorded: bool,
    prefix_id: [20]u8,
    prefix_bytes: u64,
    prefix_entries: u64,
};

pub fn stateEmpty(arena: *arena_mod.Arena) State {
    _ = arena;
    var s: State = undefined;
    s.url = "";
    s.depth = 0;
    s.partial = false;
    s.have_raw = g_empty_byte[0..0];
    s.pack_raw = g_empty_byte[0..0];
    s.complete_raw = g_empty_byte[0..0];
    s.have_count = 0;
    s.pack_count = 0;
    s.complete_count = 0;
    s.has_prefix = false;
    s.prefix_recorded = false;
    var i: usize = 0;
    while (i < 20) : (i += 1) s.prefix_id[i] = 0;
    s.prefix_bytes = 0;
    s.prefix_entries = 0;
    return s;
}

fn parseDecSlice(s: []const u8) u64 {
    var v: u64 = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c < '0' or c > '9') break;
        v = v * 10 + @intCast(u64, c - '0');
    }
    return v;
}

fn stateInitArrays(arena: *arena_mod.Arena, data_len: usize, s: *State) bool {
    var cap: usize = data_len / 40 + 8;
    if (cap < STATE_ID_CAP) cap = STATE_ID_CAP;
    const b = arena_mod.alloc(arena, cap * 20) catch return false;
    const c = arena_mod.alloc(arena, cap * 20) catch return false;
    const d = arena_mod.alloc(arena, cap * 20) catch return false;
    s.have_raw = b[0 .. cap * 20];
    s.pack_raw = c[0 .. cap * 20];
    s.complete_raw = d[0 .. cap * 20];
    return true;
}

fn rawHas(raw: []const u8, count: usize, id: [20]u8) bool {
    var i: usize = 0;
    while (i < count) : (i += 1) {
        var same = true;
        var k: usize = 0;
        while (k < 20) : (k += 1) {
            if (raw[i * 20 + k] != id[k]) {
                same = false;
                break;
            }
        }
        if (same) return true;
    }
    return false;
}

fn rawAdd(raw: []u8, count: *usize, cap: usize, id: [20]u8) void {
    if (rawHas(raw[0 .. cap * 20], count.*, id)) return;
    if (count.* >= cap) return;
    var k: usize = 0;
    while (k < 20) : (k += 1) raw[count.* * 20 + k] = id[k];
    count.* += 1;
}

fn parseStateLineId(line: []const u8, out: *[20]u8) bool {
    if (line.len < 40) return false;
    return parseId(line[0..40], out);
}

fn validStateUrl(url: []const u8) bool {
    if (!startsWith(url, "http://") and !startsWith(url, "https://")) return false;
    if (url.len < 8 or url.len > 2048) return false;
    var i: usize = 0;
    while (i < url.len) : (i += 1) {
        const c = url[i];
        if (c <= 32 or c == 127) return false;
    }
    return true;
}

pub fn stateLoad(arena: *arena_mod.Arena, git_dir: []const u8, s: *State) bool {
    s.* = stateEmpty(arena);
    if (!stateInitArrays(arena, 0, s)) return false;
    const path = joinUrl(arena, git_dir, "/z9git-state") catch return false;
    if (!file_mod.exists(path)) return false;
    const data = file_mod.readAll(arena, path) catch return false;
    if (!stateInitArrays(arena, data.len, s)) return false;

    var pos: usize = 0;
    var saw_header = false;
    while (pos < data.len) {
        var end = pos;
        while (end < data.len and data[end] != '\n') : (end += 1) {}
        var line = data[pos..end];
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        pos = end + 1;
        if (!saw_header) {
            if (eq(line, "z9git-state 1")) saw_header = true;
            continue;
        }
        if (startsWith(line, "url ")) {
            s.url = line[4..];
        } else if (startsWith(line, "depth ")) {
            const v = parseDecSlice(line[6..]);
            if (v <= 4294967295) s.depth = @intCast(u32, v);
        } else if (startsWith(line, "partial ")) {
            s.partial = line.len >= 9 and line[8] == '1';
        } else if (startsWith(line, "shallow ")) {
        } else if (startsWith(line, "have ")) {
            var id: [20]u8 = undefined;
            if (parseStateLineId(line[5..], &id)) {
                const cap = s.have_raw.len / 20;
                rawAdd(s.have_raw, &s.have_count, cap, id);
            }
        } else if (startsWith(line, "pack ")) {
            var id: [20]u8 = undefined;
            if (parseStateLineId(line[5..], &id)) {
                const cap = s.pack_raw.len / 20;
                rawAdd(s.pack_raw, &s.pack_count, cap, id);
            }
        } else if (startsWith(line, "complete-pack ")) {
            var id: [20]u8 = undefined;
            if (parseStateLineId(line[14..], &id)) {
                const cap = s.complete_raw.len / 20;
                rawAdd(s.complete_raw, &s.complete_count, cap, id);
            }
        } else if (startsWith(line, "prefix ")) {
            var rest = line[7..];
            var id: [20]u8 = undefined;
            if (parseStateLineId(rest, &id)) {
                s.has_prefix = true;
                s.prefix_recorded = true;
                var k: usize = 0;
                while (k < 20) : (k += 1) s.prefix_id[k] = id[k];
                rest = rest[40..];
                while (rest.len > 0 and rest[0] == ' ') rest = rest[1..];
                var sp = 0;
                while (sp < rest.len and rest[sp] != ' ') : (sp += 1) {}
                s.prefix_bytes = parseDecSlice(rest[0..sp]);
                if (sp < rest.len) {
                    rest = rest[sp + 1..];
                    s.prefix_entries = parseDecSlice(rest);
                }
            }
        }
    }
    if (!saw_header) return false;
    if (!validStateUrl(s.url)) return false;
    return true;
}

fn textAppend(dst: []u8, pos: *usize, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[pos.* + i] = src[i];
    pos.* += src.len;
}

fn textAppendId(dst: []u8, pos: *usize, id: [20]u8) void {
    hexId(id, dst[pos.* .. pos.* + 40]);
    pos.* += 40;
}

fn discHead(disc: *const Discovery, head_target: *[]const u8, head_id: *[20]u8, has_head: *bool) void {
    head_target.* = disc.head_target;
    var hk: usize = 0;
    while (hk < 20) : (hk += 1) head_id.*[hk] = disc.head_id[hk];
    has_head.* = disc.has_head;
    if (head_target.*.len != 0 and !has_head.*) {
        var i: usize = 0;
        while (i < disc.refs.len) : (i += 1) {
            if (eq(disc.refs[i].name, head_target.*)) {
                var k: usize = 0;
                while (k < 20) : (k += 1) head_id.*[k] = disc.refs[i].id[k];
                has_head.* = true;
                break;
            }
        }
    }
    if (!has_head.*) {
        var i: usize = 0;
        while (i < disc.refs.len) : (i += 1) {
            if (startsWith(disc.refs[i].name, "refs/heads/")) {
                head_target.* = disc.refs[i].name;
                var k: usize = 0;
                while (k < 20) : (k += 1) head_id.*[k] = disc.refs[i].id[k];
                has_head.* = true;
                break;
            }
        }
    }
}

pub fn discEntries(arena: *arena_mod.Arena, disc: *const Discovery) GitError![]RefEntry {
    const raw = arena_mod.alloc(arena, disc.refs.len * @sizeOf(RefEntry)) catch return error.OutOfMemory;
    const entries = @ptrCast([*]RefEntry, raw)[0..disc.refs.len];
    var i: usize = 0;
    while (i < disc.refs.len) : (i += 1) {
        entries[i].name = disc.refs[i].name;
        var k: usize = 0;
        while (k < 20) : (k += 1) entries[i].id[k] = disc.refs[i].id[k];
    }
    return entries;
}

fn findRefByName(refs: []const RefEntry, name: []const u8) ?usize {
    var i: usize = 0;
    while (i < refs.len) : (i += 1) {
        if (eq(refs[i].name, name)) return i;
    }
    return null;
}

fn findRefById(refs: []const RefEntry, id: [20]u8) ?usize {
    var i: usize = 0;
    while (i < refs.len) : (i += 1) {
        var same = true;
        var k: usize = 0;
        while (k < 20) : (k += 1) {
            if (refs[i].id[k] != id[k]) {
                same = false;
                break;
            }
        }
        if (same) return i;
    }
    return null;
}

pub fn chooseHead(disc: *const Discovery, refs: []const RefEntry, head_target: *[]const u8, head_id: *[20]u8, has_head: *bool) void {
    var target: []const u8 = "";
    var id: [20]u8 = undefined;
    var has = false;
    discHead(disc, &target, &id, &has);
    if (startsWith(target, "refs/")) {
        if (findRefByName(refs, target)) |idx| {
            head_target.* = refs[idx].name;
            var k: usize = 0;
            while (k < 20) : (k += 1) head_id.*[k] = refs[idx].id[k];
            has_head.* = true;
            return;
        }
    } else if (has) {
        if (findRefById(refs, id)) |idx| {
            head_target.* = refs[idx].name;
            var k: usize = 0;
            while (k < 20) : (k += 1) head_id.*[k] = refs[idx].id[k];
            has_head.* = true;
            return;
        }
    }
    var i: usize = 0;
    while (i < refs.len) : (i += 1) {
        if (startsWith(refs[i].name, "refs/heads/")) {
            head_target.* = refs[i].name;
            var k: usize = 0;
            while (k < 20) : (k += 1) head_id.*[k] = refs[i].id[k];
            has_head.* = true;
            return;
        }
    }
    has_head.* = false;
}

fn trimWs(s: []const u8) []const u8 {
    var start: usize = 0;
    var end = s.len;
    while (start < end and (s[start] == ' ' or s[start] == '\t' or s[start] == '\r' or s[start] == '\n')) : (start += 1) {}
    while (end > start and (s[end - 1] == ' ' or s[end - 1] == '\t' or s[end - 1] == '\r' or s[end - 1] == '\n')) end -= 1;
    return s[start..end];
}

pub fn installFetchHeadRefs(arena: *arena_mod.Arena, git_dir: []const u8, dest_dir: []const u8, refs: []const RefEntry) GitError!void {
    const head_path = joinUrl(arena, git_dir, "/HEAD") catch return error.OutOfMemory;
    var target: []const u8 = "";
    var target_idx: usize = 0;
    var has_target = false;
    if (file_mod.exists(head_path)) {
        const raw = file_mod.readAll(arena, head_path) catch return error.Io;
        const s = trimWs(raw);
        if (startsWith(s, "ref: ")) {
            const name = trimWs(s[5..]);
            if (findRefByName(refs, name)) |idx| {
                target = refs[idx].name;
                target_idx = idx;
                has_target = true;
            }
        }
    }
    if (has_target) {
        try repo.installRefs(arena, dest_dir, refs, target, refs[target_idx].id, true);
    } else {
        try repo.installRefsOnly(arena, dest_dir, refs);
    }
}

fn removeIfExists(path: []const u8) void {
    file_mod.remove(path) catch {};
}

pub fn stateSave(arena: *arena_mod.Arena, git_dir: []const u8, s: *const State, disc: *const Discovery) GitError!void {
    var sh_raw: []u8 = undefined;
    var sh_count: usize = 0;
    try readShallow(arena, git_dir, &sh_raw, &sh_count);
    var ref_names: usize = 0;
    var ri: usize = 0;
    while (ri < disc.refs.len) : (ri += 1) ref_names += disc.refs[ri].name.len + 56;
    const total = 4096 + s.url.len + ref_names + (sh_count + s.have_count + s.pack_count + s.complete_count) * 60;

    const raw = arena_mod.alloc(arena, total) catch return error.OutOfMemory;
    const out = raw[0..total];
    var pos: usize = 0;
    textAppend(out, &pos, "z9git-state 1\n");
    textAppend(out, &pos, "url ");
    textAppend(out, &pos, s.url);
    textAppend(out, &pos, "\n");
    textAppend(out, &pos, "depth ");
    appendDecAt(out, &pos, @intCast(u64, s.depth));
    textAppend(out, &pos, "\n");
    textAppend(out, &pos, if (s.partial) "partial 1\n" else "partial 0\n");
    var i: usize = 0;
    while (i < sh_count) : (i += 1) {
        var id: [20]u8 = undefined;
        var k: usize = 0;
        while (k < 20) : (k += 1) id[k] = sh_raw[i * 20 + k];
        textAppend(out, &pos, "shallow ");
        textAppendId(out, &pos, id);
        textAppend(out, &pos, "\n");
    }
    i = 0;
    while (i < s.have_count) : (i += 1) {
        var id: [20]u8 = undefined;
        var k: usize = 0;
        while (k < 20) : (k += 1) id[k] = s.have_raw[i * 20 + k];
        textAppend(out, &pos, "have ");
        textAppendId(out, &pos, id);
        textAppend(out, &pos, "\n");
    }
    i = 0;
    while (i < s.pack_count) : (i += 1) {
        var id: [20]u8 = undefined;
        var k: usize = 0;
        while (k < 20) : (k += 1) id[k] = s.pack_raw[i * 20 + k];
        textAppend(out, &pos, "pack ");
        textAppendId(out, &pos, id);
        textAppend(out, &pos, "\n");
    }
    i = 0;
    while (i < s.complete_count) : (i += 1) {
        var id: [20]u8 = undefined;
        var k: usize = 0;
        while (k < 20) : (k += 1) id[k] = s.complete_raw[i * 20 + k];
        textAppend(out, &pos, "complete-pack ");
        textAppendId(out, &pos, id);
        textAppend(out, &pos, "\n");
    }
    if (s.prefix_recorded) {
        textAppend(out, &pos, "prefix ");
        textAppendId(out, &pos, s.prefix_id);
        textAppend(out, &pos, " ");
        appendDecAt(out, &pos, s.prefix_bytes);
        textAppend(out, &pos, " ");
        appendDecAt(out, &pos, s.prefix_entries);
        textAppend(out, &pos, "\n");
    }
    i = 0;
    while (i < disc.refs.len) : (i += 1) {
        textAppend(out, &pos, "ref ");
        textAppendId(out, &pos, disc.refs[i].id);
        textAppend(out, &pos, " ");
        textAppend(out, &pos, disc.refs[i].name);
        textAppend(out, &pos, "\n");
    }
    var head_target: []const u8 = "";
    var head_id: [20]u8 = undefined;
    var has_head = false;
    discHead(disc, &head_target, &head_id, &has_head);
    if (startsWith(head_target, "refs/")) {
        textAppend(out, &pos, "head ");
        textAppend(out, &pos, head_target);
        textAppend(out, &pos, "\n");
    } else if (has_head) {
        textAppend(out, &pos, "head-id ");
        textAppendId(out, &pos, head_id);
        textAppend(out, &pos, "\n");
    }
    const path = joinUrl(arena, git_dir, "/z9git-state") catch return error.OutOfMemory;
    const tmp_path = joinUrl(arena, git_dir, "/z9git-state.tmp") catch return error.OutOfMemory;
    removeIfExists(tmp_path);
    file_mod.writeAll(tmp_path, out[0..pos]) catch {
        removeIfExists(tmp_path);
        return error.Io;
    };
    if (@isWindows() and file_mod.exists(path)) {
        file_mod.remove(path) catch {
            removeIfExists(tmp_path);
            return error.Io;
        };
    }
    file_mod.rename(tmp_path, path) catch {
        removeIfExists(tmp_path);
        return error.Io;
    };
}

pub fn stateAddPack(s: *State, id: [20]u8) void {
    const cap = s.pack_raw.len / 20;
    rawAdd(s.pack_raw, &s.pack_count, cap, id);
}

pub fn stateAddCompletePack(s: *State, id: [20]u8) void {
    stateAddPack(s, id);
    const cap = s.complete_raw.len / 20;
    rawAdd(s.complete_raw, &s.complete_count, cap, id);
}

pub fn stateAddHave(s: *State, id: [20]u8) void {
    const cap = s.have_raw.len / 20;
    rawAdd(s.have_raw, &s.have_count, cap, id);
}

pub fn addCompleteHaves(arena: *arena_mod.Arena, dest_git: []const u8, disc: *const Discovery, shallow_raw: []const u8, shallow_count: usize, partial: bool, s: *State) void {
    var i: usize = 0;
    while (i < disc.refs.len) : (i += 1) {
        if (startsWith(disc.refs[i].name, "refs/pull/")) continue;
        if (rawHas(s.have_raw, s.have_count, disc.refs[i].id)) continue;
        const ok = closureComplete(arena, dest_git, disc.refs[i].id, shallow_raw, shallow_count, partial, s.complete_raw, s.complete_count) catch false;
        if (ok) stateAddHave(s, disc.refs[i].id);
    }
}

// --- shallow, refs, have/complete lists --------------------------------------

pub fn readShallow(arena: *arena_mod.Arena, git_dir: []const u8, out_raw: *[]u8, out_count: *usize) GitError!void {
    out_count.* = 0;
    const zero = arena_mod.alloc(arena, 0) catch return error.OutOfMemory;
    out_raw.* = zero[0..0];
    const path = try repo.join2(arena, git_dir, "/shallow");
    if (!file_mod.exists(path)) return;

    const data = file_mod.readAll(arena, path) catch return error.Io;
    var cap: usize = data.len / 41 + 1;
    if (cap == 0) cap = 1;
    const raw = arena_mod.alloc(arena, cap * 20) catch return error.OutOfMemory;
    var pos: usize = 0;
    var count: usize = 0;
    while (pos < data.len) {
        var end = pos;
        while (end < data.len and data[end] != '\n' and data[end] != '\r') : (end += 1) {}
        if (end - pos >= 40) {
            var id: ObjectId = undefined;
            if (repo.parseId(data[pos .. pos + 40], &id)) {
                repo.idToBytes(raw[0 .. cap * 20], count * 20, id);
                count += 1;
            }
        }
        pos = end;
        while (pos < data.len and (data[pos] == '\n' or data[pos] == '\r')) : (pos += 1) {}
    }
    out_raw.* = raw[0 .. cap * 20];
    out_count.* = count;
}

fn removeQuiet(path: []const u8) void {
    file_mod.remove(path) catch {};
}

pub fn writeShallow(arena: *arena_mod.Arena, git_dir: []const u8, raw: []const u8, count: usize) GitError!void {
    const path = try repo.join2(arena, git_dir, "/shallow");
    const tmp_path = try repo.join2(arena, git_dir, "/shallow.tmp");
    const bak_path = try repo.join2(arena, git_dir, "/shallow.bak");
    removeQuiet(tmp_path);
    if (count == 0) {
        removeQuiet(bak_path);
        file_mod.remove(path) catch {};
        return;
    }
    const text = arena_mod.alloc(arena, count * 41) catch return error.OutOfMemory;
    var pos: usize = 0;
    var i: usize = 0;
    while (i < count) : (i += 1) {
        var id: ObjectId = undefined;
        repo.idFromBytes(raw, i * 20, &id);
        repo.hexId(id, text[pos .. pos + 40]);
        text[pos + 40] = '\n';
        pos += 41;
    }
    file_mod.writeAll(tmp_path, text[0..pos]) catch {
        removeQuiet(tmp_path);
        return error.Io;
    };
    if (@isWindows()) {
        if (file_mod.exists(path)) {
            removeQuiet(bak_path);
            file_mod.rename(path, bak_path) catch {
                removeQuiet(tmp_path);
                return error.Io;
            };
            file_mod.rename(tmp_path, path) catch {
                file_mod.rename(bak_path, path) catch {};
                removeQuiet(tmp_path);
                return error.Io;
            };
            removeQuiet(bak_path);
            return;
        }
    }
    file_mod.rename(tmp_path, path) catch {
        removeQuiet(tmp_path);
        return error.Io;
    };
}

const LocalRefList = struct {
    items: []RefEntry,
    len: usize,
    cap: usize,
};

fn localRefFind(list: *const LocalRefList, name: []const u8) bool {
    var i: usize = 0;
    while (i < list.len) : (i += 1) {
        if (repo.eq(list.items[i].name, name)) return true;
    }
    return false;
}

fn localRefAdd(arena: *arena_mod.Arena, list: *LocalRefList, name: []const u8, id: ObjectId) GitError!void {
    if (localRefFind(list, name)) return;
    if (list.len == list.cap) {
        var ncap = list.cap * 2;
        if (ncap == 0) ncap = 16;
        const raw = arena_mod.alloc(arena, ncap * @sizeOf(RefEntry)) catch return error.OutOfMemory;
        const next = @ptrCast([*]RefEntry, raw)[0..ncap];
        var i: usize = 0;
        while (i < list.len) : (i += 1) next[i] = list.items[i];
        list.items = next;
        list.cap = ncap;
    }
    list.items[list.len].name = name;
    var k: usize = 0;
    while (k < 20) : (k += 1) list.items[list.len].id[k] = id[k];
    list.len += 1;
}

fn collectRefsDir(arena: *arena_mod.Arena, git_dir: []const u8, rel: []const u8, list: *LocalRefList) GitError!void {
    const path = try repo.join3(arena, git_dir, "/", rel);
    var d = file_mod.openDir(arena, path) catch return;
    while (true) {
        const maybe = file_mod.readDir(arena, &d) catch break;
        const e = maybe orelse break;
        if (eq(e.name, ".") or eq(e.name, "..")) continue;
        const child_rel = try repo.join3(arena, rel, "/", e.name);
        const child_path = try repo.join3(arena, git_dir, "/", child_rel);
        if (e.is_dir) {
            try collectRefsDir(arena, git_dir, child_rel, list);
            continue;
        }
        const data = file_mod.readAll(arena, child_path) catch continue;
        const line = repo.trimSpace(data);
        if (line.len < 40) continue;
        var id: ObjectId = undefined;
        if (!repo.parseId(line[0..40], &id)) continue;
        try localRefAdd(arena, list, child_rel, id);
    }
    file_mod.closeDir(&d);
}

fn collectPackedRefs(arena: *arena_mod.Arena, git_dir: []const u8, list: *LocalRefList) GitError!void {
    const path = try repo.join2(arena, git_dir, "/packed-refs");
    if (!file_mod.exists(path)) return;
    const data = file_mod.readAll(arena, path) catch return;
    var pos: usize = 0;
    while (pos < data.len) {
        var end = pos;
        while (end < data.len and data[end] != '\n') : (end += 1) {}
        const line = data[pos..end];
        pos = end + 1;
        if (line.len < 42) continue;
        if (line[0] == '#' or line[0] == '^') continue;
        if (line[40] != ' ') continue;
        var id: ObjectId = undefined;
        if (!repo.parseId(line[0..40], &id)) continue;
        const name = line[41..];
        if (!startsWith(name, "refs/")) continue;
        try localRefAdd(arena, list, name, id);
    }
}

pub fn localRefs(arena: *arena_mod.Arena, git_dir: []const u8) GitError![]RefEntry {
    const raw0 = arena_mod.alloc(arena, 16 * @sizeOf(RefEntry)) catch return error.OutOfMemory;
    var list = LocalRefList{
        .items = @ptrCast([*]RefEntry, raw0)[0..16],
        .len = 0,
        .cap = 16,
    };
    try collectRefsDir(arena, git_dir, "refs", &list);
    try collectPackedRefs(arena, git_dir, &list);
    var i: usize = 0;
    var out_len: usize = 0;
    while (i < list.len) : (i += 1) {
        if (startsWith(list.items[i].name, "refs/pull/")) continue;
        list.items[out_len] = list.items[i];
        out_len += 1;
    }
    return list.items[0..out_len];
}

fn shallowHas(raw: []const u8, count: usize, id: ObjectId) bool {
    return repo.idInRaw(raw, count, id);
}

fn packIdFor(s: *objects.Store, id: ObjectId, out: *ObjectId) bool {
    var i: usize = 0;
    while (i < s.packs.len) : (i += 1) {
        const off = pack_mod.idxFind(&s.packs[i].idx, id) catch null;
        if (off != null) {
            var k: usize = 0;
            while (k < 20) : (k += 1) out.*[k] = s.packs[i].idx.pack_id[k];
            return true;
        }
    }
    return false;
}

fn parseParents(data: []const u8, out: []u8) !usize {
    var count: usize = 0;
    var pos: usize = 0;
    while (pos < data.len) {
        const eol = repo.findByte(data, pos, '\n');
        const end: usize = if (eol < 0) data.len else @intCast(usize, eol);
        if (end == pos) break;
        if (end - pos >= 7 and repo.startsWith(data[pos..end], "parent ")) {
            var id: ObjectId = undefined;
            if (repo.parseId(data[pos + 7 .. end], &id)) {
                if (count >= out.len / 20) return error.Protocol;
                repo.idToBytes(out, count * 20, id);
                count += 1;
            }
        }
        if (eol < 0) break;
        pos = end + 1;
    }
    return count;
}

fn parseTagTarget(data: []const u8, out: *ObjectId) bool {
    if (!repo.startsWith(data, "object ")) return false;
    if (data.len < 47) return false;
    return repo.parseId(data[7..47], out);
}

pub fn closureComplete(arena: *arena_mod.Arena, git_dir: []const u8, tip: ObjectId, shallow_raw: []const u8, shallow_count: usize, ignore_blobs: bool, complete_raw: []const u8, complete_count: usize) GitError!bool {
    const sraw = pack_mod.dynAlloc(16 * 1024 * 1024) orelse return error.OutOfMemory;
    defer pack_mod.dynFree(sraw);
    var sarena = arena_mod.init(sraw[0 .. 16 * 1024 * 1024]);
    var store: objects.Store = undefined;
    try repo.openStore(&sarena, git_dir, &store);
    defer objects.storeClose(&store);

    if (complete_count > 0) {
        var pid: ObjectId = undefined;
        if (packIdFor(&store, tip, &pid)) {
            if (repo.idInRaw(complete_raw, complete_count, pid)) return true;
        }
    }

    const wraw = pack_mod.dynAlloc(8 * 1024 * 1024) orelse return error.OutOfMemory;
    defer pack_mod.dynFree(wraw);
    var work = arena_mod.init(wraw[0 .. 8 * 1024 * 1024]);

    const cap: usize = 65536;
    const stack_raw = pack_mod.dynAlloc(cap * 20) orelse return error.OutOfMemory;
    defer pack_mod.dynFree(stack_raw);
    const seen_raw = pack_mod.dynAlloc(cap * 20) orelse return error.OutOfMemory;
    defer pack_mod.dynFree(seen_raw);
    const stack = stack_raw[0 .. cap * 20];
    const seen = seen_raw[0 .. cap * 20];

    var sp: usize = 0;
    var seen_count: usize = 0;
    repo.idToBytes(stack[0 .. cap * 20], sp * 20, tip);
    sp += 1;
    while (sp > 0) {
        sp -= 1;
        var id: ObjectId = undefined;
        repo.idFromBytes(stack[0 .. cap * 20], sp * 20, &id);
        if (repo.visitedHas(seen[0 .. cap * 20], seen_count, id)) continue;
        if (seen_count >= cap) return false;
        repo.idToBytes(seen[0 .. cap * 20], seen_count * 20, id);
        seen_count += 1;

        arena_mod.reset(&work);
        var obj: objects.TypedObject = undefined;
        repo.readTyped(&work, &store, id, &obj) catch return false;

        if (obj.ty == objects.ObjType.blob) {
            objects.freeTyped(&obj);
            continue;
        }
        if (obj.ty == objects.ObjType.commit) {
            var tree: ObjectId = undefined;
            repo.commitTree(&work, &store, id, &tree) catch {
                objects.freeTyped(&obj);
                return false;
            };
            var parents: [32 * 20]u8 = undefined;
            const pc = parseParents(obj.data, parents[0..]) catch {
                objects.freeTyped(&obj);
                return false;
            };
            if (!shallowHas(shallow_raw, shallow_count, id)) {
                if (sp + pc + 1 > cap) {
                    objects.freeTyped(&obj);
                    return false;
                }
                var j: usize = 0;
                while (j < pc) : (j += 1) {
                    var pid: ObjectId = undefined;
                    repo.idFromBytes(parents[0..], j * 20, &pid);
                    repo.idToBytes(stack[0 .. cap * 20], sp * 20, pid);
                    sp += 1;
                }
            }
            if (sp + 1 > cap) {
                objects.freeTyped(&obj);
                return false;
            }
            repo.idToBytes(stack[0 .. cap * 20], sp * 20, tree);
            sp += 1;
        } else if (obj.ty == objects.ObjType.tree) {
            const entries = checkout.parseTree(&work, obj.data) catch {
                objects.freeTyped(&obj);
                return false;
            };
            var j: usize = 0;
            while (j < entries.len) : (j += 1) {
                if (entries[j].mode == MODE_GITLINK) continue;
                if (entries[j].is_dir) {
                    if (sp + 1 > cap) {
                        objects.freeTyped(&obj);
                        return false;
                    }
                    repo.idToBytes(stack[0 .. cap * 20], sp * 20, entries[j].id);
                    sp += 1;
                } else if (!ignore_blobs) {
                    if (!repo.storeHas(&work, &store, entries[j].id)) {
                        objects.freeTyped(&obj);
                        return false;
                    }
                }
            }
        } else {
            var target: ObjectId = undefined;
            if (!parseTagTarget(obj.data, &target)) {
                objects.freeTyped(&obj);
                return false;
            }
            if (sp + 1 > cap) {
                objects.freeTyped(&obj);
                return false;
            }
            repo.idToBytes(stack[0 .. cap * 20], sp * 20, target);
            sp += 1;
        }
        objects.freeTyped(&obj);
    }
    return true;
}

fn idsAppend(arena: *arena_mod.Arena, buf: *[]u8, len: *usize, cap: *usize, id: ObjectId) GitError!void {
    if (len.* == cap.*) {
        var ncap = cap.* * 2;
        if (ncap == 0) ncap = 256;
        const raw = arena_mod.alloc(arena, ncap * 20) catch return error.OutOfMemory;
        var i: usize = 0;
        while (i < len.* * 20) : (i += 1) raw[i] = buf.*[i];
        buf.* = raw[0 .. ncap * 20];
        cap.* = ncap;
    }
    repo.idToBytes(buf.*, len.* * 20, id);
    len.* += 1;
}

fn appendHave(arena: *arena_mod.Arena, out_raw: *[]u8, out_len: *usize, out_cap: *usize, id: ObjectId) GitError!void {
    if (repo.idInRaw(out_raw.*, out_len.*, id)) return;
    try idsAppend(arena, out_raw, out_len, out_cap, id);
}

pub fn collectHaves(arena: *arena_mod.Arena, git_dir: []const u8, refs: []const RefEntry, shallow_raw: []const u8, shallow_count: usize, partial: bool, complete_raw: []const u8, complete_count: usize, out_raw: *[]u8, out_count: *usize) GitError!void {
    var out_len: usize = 0;
    var out_cap: usize = 0;
    const zero = arena_mod.alloc(arena, 0) catch return error.OutOfMemory;
    out_raw.* = zero[0..0];
    var i: usize = 0;
    while (i < refs.len) : (i += 1) {
        if (!(try closureComplete(arena, git_dir, refs[i].id, shallow_raw, shallow_count, partial, complete_raw, complete_count))) continue;
        try appendHave(arena, out_raw, &out_len, &out_cap, refs[i].id);
    }
    out_count.* = out_len;
}

pub fn verifyHaves(arena: *arena_mod.Arena, git_dir: []const u8, candidate_raw: []const u8, candidate_count: usize, shallow_raw: []const u8, shallow_count: usize, partial: bool, complete_raw: []const u8, complete_count: usize, out_raw: *[]u8, out_count: *usize) GitError!void {
    var out_len: usize = 0;
    var out_cap: usize = 0;
    const zero = arena_mod.alloc(arena, 0) catch return error.OutOfMemory;
    out_raw.* = zero[0..0];
    var i: usize = 0;
    while (i < candidate_count) : (i += 1) {
        var id: ObjectId = undefined;
        repo.idFromBytes(candidate_raw, i * 20, &id);
        if (!(try closureComplete(arena, git_dir, id, shallow_raw, shallow_count, partial, complete_raw, complete_count))) continue;
        try appendHave(arena, out_raw, &out_len, &out_cap, id);
    }
    out_count.* = out_len;
}

pub fn filterRefsForInstall(arena: *arena_mod.Arena, git_dir: []const u8, refs: []const RefEntry, shallow_raw: []const u8, shallow_count: usize, partial: bool, complete_raw: []const u8, complete_count: usize) GitError![]RefEntry {
    const raw = arena_mod.alloc(arena, refs.len * @sizeOf(RefEntry)) catch return error.OutOfMemory;
    const out = @ptrCast([*]RefEntry, raw)[0..refs.len];
    var n: usize = 0;
    var i: usize = 0;
    while (i < refs.len) : (i += 1) {
        if (!(try closureComplete(arena, git_dir, refs[i].id, shallow_raw, shallow_count, partial, complete_raw, complete_count))) continue;
        out[n] = refs[i];
        n += 1;
    }
    return out[0..n];
}
