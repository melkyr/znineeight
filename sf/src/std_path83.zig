const file = @import("std_file.zig");

pub const PathError = error{
    InvalidName,
    NameTooLong,
    PathTooLong,
    NoUniqueName,
    OpenDirFailed,
    OutOfMemory,
};

const MAX_PATH: usize = 260;
const MAX_NAME: usize = 12;

fn isSep(c: u8) bool {
    return c == '/' or c == '\\' or c == ':';
}

fn isAllowed(c: u8) bool {
    if (c >= 'A' and c <= 'Z') return true;
    if (c >= 'a' and c <= 'z') return true;
    if (c >= '0' and c <= '9') return true;
    return c == '.' or c == '_' or c == '-';
}

fn mapUpper(c: u8) u8 {
    if (!isAllowed(c)) return '_';
    if (c >= 'a' and c <= 'z') return c - 32;
    return c;
}

fn isDot(s: []const u8) bool {
    return s.len == 1 and s[0] == '.';
}

fn isDotDot(s: []const u8) bool {
    return s.len == 2 and s[0] == '.' and s[1] == '.';
}

fn mappedEq(src: []const u8, lit: []const u8) bool {
    if (src.len != lit.len) return false;
    var i: usize = 0;
    while (i < src.len) : (i += 1) {
        if (mapUpper(src[i]) != lit[i]) return false;
    }
    return true;
}

fn reservedStem(stem: []const u8) bool {
    if (mappedEq(stem, "CON")) return true;
    if (mappedEq(stem, "PRN")) return true;
    if (mappedEq(stem, "AUX")) return true;
    if (mappedEq(stem, "NUL")) return true;
    if (stem.len != 4) return false;
    const d = stem[3];
    if (d < '1' or d > '9') return false;
    if (mapUpper(stem[0]) == 'C' and mapUpper(stem[1]) == 'O' and mapUpper(stem[2]) == 'M') return true;
    if (mapUpper(stem[0]) == 'L' and mapUpper(stem[1]) == 'P' and mapUpper(stem[2]) == 'T') return true;
    return false;
}

fn reservedName(comp: []const u8) bool {
    var end: usize = 0;
    while (end < comp.len and comp[end] != '.') : (end += 1) {}
    var e = end;
    while (e > 0 and (comp[e - 1] == '.' or comp[e - 1] == ' ')) : (e -= 1) {}
    return reservedStem(comp[0..e]);
}

pub fn sanitizeFilename(raw: []const u8, out: []u8) PathError!usize {
    var start: usize = 0;
    var i: usize = 0;
    while (i < raw.len) : (i += 1) {
        if (isSep(raw[i])) start = i + 1;
    }
    const comp = raw[start..raw.len];
    if (comp.len == 0) return error.InvalidName;
    if (isDot(comp) or isDotDot(comp)) return error.InvalidName;

    var dot: usize = comp.len;
    i = 0;
    while (i < comp.len) : (i += 1) {
        if (comp[i] == '.') dot = i;
    }

    const stem_src = comp[0..dot];
    var ext_src = comp[comp.len..comp.len];
    if (dot < comp.len) ext_src = comp[dot + 1 .. comp.len];

    if (reservedName(comp)) return error.InvalidName;

    var stem_len = stem_src.len;
    if (stem_len > 8) stem_len = 8;
    var ext_len = ext_src.len;
    if (ext_len > 3) ext_len = 3;

    var need = stem_len;
    if (ext_len > 0) need += 1 + ext_len;
    if (need == 0) return error.InvalidName;
    if (need > out.len) return error.NameTooLong;

    var o: usize = 0;
    i = 0;
    while (i < stem_len) : (i += 1) {
        out[o] = mapUpper(stem_src[i]);
        o += 1;
    }
    if (ext_len > 0) {
        out[o] = '.';
        o += 1;
        i = 0;
        while (i < ext_len) : (i += 1) {
            out[o] = mapUpper(ext_src[i]);
            o += 1;
        }
    }
    if (isDot(out[0..o]) or isDotDot(out[0..o])) return error.InvalidName;
    return o;
}

fn dirHasTraversal(dir: []const u8) bool {
    var start: usize = 0;
    var i: usize = 0;
    while (i <= dir.len) : (i += 1) {
        if (i == dir.len or isSep(dir[i])) {
            const comp = dir[start..i];
            if (isDot(comp) or isDotDot(comp)) return true;
            start = i + 1;
        }
    }
    return false;
}

fn buildPath(dir: []const u8, name: []const u8, out: []u8) PathError!usize {
    if (dirHasTraversal(dir)) return error.InvalidName;
    const need = dir.len + 1 + name.len;
    if (need >= MAX_PATH) return error.PathTooLong;
    if (need > out.len) return error.PathTooLong;
    var i: usize = 0;
    while (i < dir.len) : (i += 1) out[i] = dir[i];
    out[dir.len] = '\\';
    i = 0;
    while (i < name.len) : (i += 1) out[dir.len + 1 + i] = name[i];
    return need;
}

fn buildCandidate(stem: []const u8, ext: []const u8, has_ext: bool, n: usize, out: []u8) usize {
    var suffix: [5]u8 = undefined;
    var dn: usize = 0;
    var v = n;
    while (v > 0) : (v /= 10) {
        suffix[dn] = '0' + @intCast(u8, v % 10);
        dn += 1;
    }
    const slen = 1 + dn;
    var take = stem.len;
    if (take > 8 - slen) take = 8 - slen;
    if (take > 8) take = 8;

    var o: usize = 0;
    var i: usize = 0;
    while (i < take) : (i += 1) {
        out[o] = stem[i];
        o += 1;
    }
    out[o] = '~';
    o += 1;
    i = dn;
    while (i > 0) {
        i -= 1;
        out[o] = suffix[i];
        o += 1;
    }
    if (has_ext) {
        out[o] = '.';
        o += 1;
        i = 0;
        while (i < ext.len) : (i += 1) {
            out[o] = ext[i];
            o += 1;
        }
    }
    return o;
}

pub fn reserveUnique(dir: []const u8, base: []const u8, out: []u8) PathError!void {
    var name_buf: [MAX_NAME]u8 = undefined;
    const name_len = try sanitizeFilename(base, name_buf[0..]);

    var dot: usize = name_len;
    var i: usize = 0;
    while (i < name_len) : (i += 1) {
        if (name_buf[i] == '.') dot = i;
    }
    const stem = name_buf[0..dot];
    var has_ext = false;
    var ext = name_buf[name_len..name_len];
    if (dot < name_len) {
        has_ext = true;
        ext = name_buf[dot + 1 .. name_len];
    }

    const need = try buildPath(dir, name_buf[0..name_len], out);
    if (!file.exists(out[0..need])) return;

    var n: usize = 1;
    while (n <= 9999) : (n += 1) {
        var cand: [MAX_NAME]u8 = undefined;
        const cand_len = buildCandidate(stem, ext, has_ext, n, cand[0..]);
        const cneed = try buildPath(dir, cand[0..cand_len], out);
        if (!file.exists(out[0..cneed])) return;
    }
    return error.NoUniqueName;
}
