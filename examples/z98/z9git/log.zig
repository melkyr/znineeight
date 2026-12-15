// log.zig -- z9git commit log formatting and DAG walk.

const arena_mod = @import("std_arena.zig");
const objects = @import("objects.zig");
const repo = @import("repo.zig");

const ObjectId = repo.ObjectId;
const GitError = repo.GitError;

fn parseAuthor(s: []const u8, name: *[]const u8, ts: *i64, tz: *i64) void {
    name.* = s;
    ts.* = 0;
    tz.* = 0;
    const sp = repo.findSlice(s, 0, " <");
    if (sp < 0) return;
    const si: usize = @intCast(usize, sp);
    if (si != 0) name.* = s[0..si];
    const gt = repo.findSlice(s, si, "> ");
    if (gt < 0) return;
    var p: usize = @intCast(usize, gt) + 2;
    var neg = false;
    if (p < s.len and s[p] == '-') {
        neg = true;
        p += 1;
    }
    var v: i64 = 0;
    while (p < s.len) : (p += 1) {
        const c = s[p];
        if (c < '0' or c > '9') break;
        v = v * 10 + @intCast(i64, c - '0');
    }
    if (neg) v = -v;
    ts.* = v;
    while (p < s.len and s[p] == ' ') : (p += 1) {}
    if (p >= s.len) return;
    var sign: i64 = 1;
    if (s[p] == '-') {
        sign = -1;
        p += 1;
    } else if (s[p] == '+') {
        p += 1;
    }
    var hour: i64 = 0;
    var minute: i64 = 0;
    var digits: usize = 0;
    while (p < s.len and digits < 2) : (digits += 1) {
        const c = s[p];
        if (c < '0' or c > '9') return;
        hour = hour * 10 + @intCast(i64, c - '0');
        p += 1;
    }
    digits = 0;
    while (p < s.len and digits < 2) : (digits += 1) {
        const c = s[p];
        if (c < '0' or c > '9') return;
        minute = minute * 10 + @intCast(i64, c - '0');
        p += 1;
    }
    tz.* = sign * (hour * 3600 + minute * 60);
}

fn append(out: []u8, n: *usize, s: []const u8) void {
    if (n.* + s.len > out.len) return;
    var i: usize = 0;
    while (i < s.len) : (i += 1) out[n.* + i] = s[i];
    n.* += s.len;
}

fn appendChar(out: []u8, n: *usize, c: u8) void {
    if (n.* >= out.len) return;
    out[n.*] = c;
    n.* += 1;
}

fn appendDec(out: []u8, n: *usize, value: i64, width: usize) void {
    var tmp: [32]u8 = undefined;
    var count: usize = 0;
    var v = value;
    if (v == 0) {
        tmp[0] = '0';
        count = 1;
    } else {
        while (v > 0) : (v = v / 10) {
            tmp[count] = @intCast(u8, v % 10) + '0';
            count += 1;
        }
    }
    while (count < width) : (count += 1) tmp[count] = '0';
    var i: usize = count;
    while (i > 0) : (i -= 1) appendChar(out, n, tmp[i - 1]);
}

fn floorDiv(a: i64, b: i64) i64 {
    var q = a / b;
    const r = a % b;
    if (r != 0 and ((r < 0) != (b < 0))) q -= 1;
    return q;
}

fn formatDate(out: []u8, secs: i64, tz_seconds: i64) usize {
    const local = secs + tz_seconds;
    const days = floorDiv(local, 86400);
    const sod = local - days * 86400;
    var z = days + 719468;
    const era = if (z >= 0) z / 146097 else (z - 146096) / 146097;
    const doe = z - era * 146097;
    const yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    var y = yoe + era * 400;
    const doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    const mp = (5 * doy + 2) / 153;
    const d = doy - (153 * mp + 2) / 5 + 1;
    const m = mp + (if (mp < 10) @as(i64, 3) else @as(i64, -9));
    if (m <= 2) y += 1;

    var n: usize = 0;
    appendDec(out, &n, y, 4);
    appendChar(out, &n, '-');
    appendDec(out, &n, m, 2);
    appendChar(out, &n, '-');
    appendDec(out, &n, d, 2);
    appendChar(out, &n, 'T');
    appendDec(out, &n, sod / 3600, 2);
    appendChar(out, &n, ':');
    appendDec(out, &n, (sod % 3600) / 60, 2);
    appendChar(out, &n, ':');
    appendDec(out, &n, sod % 60, 2);
    if (tz_seconds < 0) {
        appendChar(out, &n, '-');
    } else {
        appendChar(out, &n, '+');
    }
    const atz = if (tz_seconds < 0) -tz_seconds else tz_seconds;
    appendDec(out, &n, atz / 3600, 2);
    appendDec(out, &n, (atz % 3600) / 60, 2);
    return n;
}

fn writeOut(s: []const u8) void {
    if (s.len != 0) @stdoutWrite(s.ptr, s.len);
}

fn printCommit(id: ObjectId, data: []const u8) GitError!void {
    var author: []const u8 = "";
    var ts: i64 = 0;
    var tz: i64 = 0;
    var subject: []const u8 = "";
    var pos: usize = 0;
    while (pos < data.len) {
        const eol = repo.findByte(data, pos, '\n');
        const end: usize = if (eol < 0) data.len else @intCast(usize, eol);
        if (end == pos) {
            const mstart = if (eol < 0) data.len else end + 1;
            const meol = repo.findByte(data, mstart, '\n');
            const mend: usize = if (meol < 0) data.len else @intCast(usize, meol);
            subject = repo.trimSpace(data[mstart..mend]);
            break;
        }
        const line = data[pos..end];
        if (repo.startsWith(line, "author ")) {
            parseAuthor(line[7..], &author, &ts, &tz);
        }
        if (eol < 0) break;
        pos = end + 1;
    }
    var buf: [1024]u8 = undefined;
    var n: usize = 0;
    var hex: [40]u8 = undefined;
    repo.hexId(id, hex[0..]);
    append(buf[0..], &n, hex[0..7]);
    appendChar(buf[0..], &n, ' ');
    append(buf[0..], &n, author);
    appendChar(buf[0..], &n, ' ');
    var date: [32]u8 = undefined;
    const dn = formatDate(date[0..], ts, tz);
    const needed: usize = 7 + 1 + author.len + 1 + dn + 1 + subject.len + 1;
    if (needed > buf.len) return error.Protocol;
    append(buf[0..], &n, date[0..dn]);
    appendChar(buf[0..], &n, ' ');
    append(buf[0..], &n, subject);
    appendChar(buf[0..], &n, '\n');
    writeOut(buf[0..n]);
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

pub fn logRef(arena: *arena_mod.Arena, git_dir: []const u8, ref_name: []const u8) GitError!void {
    var store: objects.Store = undefined;
    try repo.openStore(arena, git_dir, &store);
    defer objects.storeClose(&store);

    const start_ref = try repo.resolveUserRef(arena, git_dir, ref_name);
    var start: ObjectId = undefined;
    try repo.peelToCommit(arena, &store, start_ref.id, &start);
    var shallow_raw: []u8 = undefined;
    var shallow_count: usize = 0;
    try repo.readShallow(arena, git_dir, &shallow_raw, &shallow_count);

    const cap: usize = 65536;
    const stack = arena_mod.alloc(arena, cap * 20) catch return error.OutOfMemory;
    const seen = arena_mod.alloc(arena, cap * 20) catch return error.OutOfMemory;
    var sp: usize = 0;
    var seen_count: usize = 0;
    repo.idToBytes(stack[0 .. cap * 20], sp * 20, start);
    sp += 1;
    while (sp > 0) {
        sp -= 1;
        var id: ObjectId = undefined;
        repo.idFromBytes(stack[0 .. cap * 20], sp * 20, &id);
        if (repo.visitedHas(seen[0 .. cap * 20], seen_count, id)) continue;
        if (seen_count >= cap) return error.Protocol;
        repo.idToBytes(seen[0 .. cap * 20], seen_count * 20, id);
        seen_count += 1;
        var obj: objects.TypedObject = undefined;
        try repo.readTyped(arena, &store, id, &obj);
        defer objects.freeTyped(&obj);
        if (obj.ty != objects.ObjType.commit) return error.Protocol;
        try printCommit(id, obj.data);
        if (repo.idInRaw(shallow_raw, shallow_count, id)) continue;
        var parents: [32 * 20]u8 = undefined;
        const pc = parseParents(obj.data, parents[0..]) catch return error.Protocol;
        var j: usize = pc;
        while (j > 0) {
            j -= 1;
            if (sp >= cap) return error.Protocol;
            var parent_id: ObjectId = undefined;
            repo.idFromBytes(parents[0..], j * 20, &parent_id);
            repo.idToBytes(stack[0 .. cap * 20], sp * 20, parent_id);
            sp += 1;
        }
    }
}
