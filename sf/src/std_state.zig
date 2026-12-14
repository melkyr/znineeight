// std_state.zig — Z98 std lib: CRC-guarded, rollback-safe text state (M1 spec
// §8.3).
//
// Format: `<body>[crc32]\nhash=0x<8 lowercase hex>\n`, where hash is the
// CRC-32 of every byte before the `[crc32]` marker. The writer follows the
// seven-step sequence: write the `.tp` sibling, re-read and verify it, remove a
// stale `.bk` sibling, rename `path` -> `.bk`, rename `.tp` -> `path`, and on
// commit failure rename `.bk` back to `path`. This is rollback-safe, not
// atomic; the rollback step is mandatory on Win9x.
//
// StateIo is the explicit seam for the focused fault-injection fixture; the
// default wrapper uses std_file directly. No second file layer is added here.
const arena_mod = @import("std_arena.zig");
const file = @import("std_file.zig");
const crypto = @import("std_crypto.zig");

pub const StateError = error{
    ReadFailed,
    WriteFailed,
    CrcMismatch,
    RenameFailed,
    OutOfMemory,
};

pub const StateIo = struct {
    write_fn: fn([]const u8, []const u8) file.FileError!void,
    remove_fn: fn([]const u8) file.FileError!void,
    rename_fn: fn([]const u8, []const u8) file.FileError!void,
};

pub fn stateIoDefault() StateIo {
    return StateIo{
        .write_fn = file.writeAll,
        .remove_fn = file.remove,
        .rename_fn = file.rename,
    };
}

const MARKER: []const u8 = "[crc32]";
const HASH_PREFIX: []const u8 = "hash=0x";
const HASH_HEX_LEN: usize = 8;
const TAIL_LEN: usize = MARKER.len + 1 + HASH_PREFIX.len + HASH_HEX_LEN + 1;
const MAX_STATE_BYTES: usize = 4096;
const SIBLING_BUF: usize = 512;

pub fn crc32(bytes: []const u8) u32 {
    return crypto.crc32(bytes);
}

fn eql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn eqlAt(bytes: []const u8, at: usize, s: []const u8) bool {
    if (at + s.len > bytes.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (bytes[at + i] != s[i]) return false;
    }
    return true;
}

fn hexVal(c: u8) ?u8 {
    if (c >= '0' and c <= '9') return c - '0';
    if (c >= 'a' and c <= 'f') return c - 'a' + 10;
    return null;
}

fn hex8(out: []u8, v: u32) void {
    var shift: u32 = 28;
    var i: usize = 0;
    while (i < 8) : (i += 1) {
        var nib: u32 = (v >> shift) & 0xF;
        if (nib < 10) {
            out[i] = @intCast(u8, '0' + nib);
        } else {
            out[i] = @intCast(u8, 'a' + (nib - 10));
        }
        if (i < 7) shift -= 4;
    }
}

// Replace the final extension with `ext` (`.tp`/`.bk`), yielding an 8.3-safe
// sibling. A path with no final extension gets `ext` appended.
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

fn parse(bytes: []u8) StateError![]u8 {
    if (bytes.len < MARKER.len) return error.ReadFailed;
    var last: usize = bytes.len - MARKER.len;
    var marker_at: usize = 0;
    var found = false;
    while (true) {
        if (eqlAt(bytes, last, MARKER)) {
            marker_at = last;
            found = true;
            break;
        }
        if (last == 0) break;
        last -= 1;
    }
    if (!found) return error.ReadFailed;

    var p = marker_at + MARKER.len;
    if (p >= bytes.len or bytes[p] != '\n') return error.ReadFailed;
    p += 1;
    if (!eqlAt(bytes, p, HASH_PREFIX)) return error.ReadFailed;
    p += HASH_PREFIX.len;
    if (p + HASH_HEX_LEN > bytes.len) return error.ReadFailed;
    var want: u32 = 0;
    var k: usize = 0;
    while (k < HASH_HEX_LEN) : (k += 1) {
        const hv = hexVal(bytes[p + k]) orelse return error.ReadFailed;
        want = (want << 4) | @intCast(u32, hv);
    }
    p += HASH_HEX_LEN;
    if (p < bytes.len) {
        if (bytes[p] != '\n') return error.ReadFailed;
        p += 1;
        if (p != bytes.len) return error.ReadFailed;
    }
    const body = bytes[0..marker_at];
    if (crc32(body) != want) return error.CrcMismatch;
    return body;
}

pub fn writeTextState(path: []const u8, body: []const u8) StateError!void {
    var io = stateIoDefault();
    return writeTextStateWith(&io, path, body);
}

pub fn writeTextStateWith(io: *const StateIo, path: []const u8, body: []const u8) StateError!void {
    var tp_buf: [SIBLING_BUF]u8 = undefined;
    var bk_buf: [SIBLING_BUF]u8 = undefined;
    const tp = sibling(path, ".tp", tp_buf[0..]) orelse return error.WriteFailed;
    const bk = sibling(path, ".bk", bk_buf[0..]) orelse return error.WriteFailed;

    if (body.len + TAIL_LEN > MAX_STATE_BYTES) return error.OutOfMemory;
    const total = body.len + TAIL_LEN;

    var store: [MAX_STATE_BYTES]u8 = undefined;
    var ar = arena_mod.init(store[0..]);
    const raw = arena_mod.alloc(&ar, total) catch return error.OutOfMemory;
    var data = raw[0..total];

    var p: usize = 0;
    var i: usize = 0;
    while (i < body.len) : (i += 1) {
        data[p] = body[i];
        p += 1;
    }
    i = 0;
    while (i < MARKER.len) : (i += 1) {
        data[p] = MARKER[i];
        p += 1;
    }
    data[p] = '\n';
    p += 1;
    i = 0;
    while (i < HASH_PREFIX.len) : (i += 1) {
        data[p] = HASH_PREFIX[i];
        p += 1;
    }
    hex8(data[p .. p + HASH_HEX_LEN], crc32(body));
    p += HASH_HEX_LEN;
    data[p] = '\n';
    p += 1;

    io.write_fn(tp, data) catch return error.WriteFailed;

    var read_store: [MAX_STATE_BYTES]u8 = undefined;
    var rar = arena_mod.init(read_store[0..]);
    const back = file.readAll(&rar, tp) catch return error.WriteFailed;
    _ = parse(back) catch return error.WriteFailed;

    if (file.exists(bk)) {
        io.remove_fn(bk) catch return error.WriteFailed;
    }

    var had_backup = false;
    if (file.exists(path)) {
        io.rename_fn(path, bk) catch return error.RenameFailed;
        had_backup = true;
    }

    io.rename_fn(tp, path) catch {
        if (had_backup) {
            io.rename_fn(bk, path) catch {};
        }
        return error.RenameFailed;
    };
}

pub fn readTextState(arena: *arena_mod.Arena, path: []const u8) StateError![]u8 {
    const bytes = file.readAll(arena, path) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.ReadFailed;
    };
    return parse(bytes);
}
