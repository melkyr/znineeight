// stdlib_state_rollback_xmod — STDLIB std_state (M1 spec §8.3) GREEN fixture.
//
// Contract: writeTextState(path, body) StateError!void writes
//   <body>[crc32]\nhash=0x<8 lowercase hex>\n
// where hash is CRC-32 of every byte before the `[crc32]` marker, then
// re-reads the `.tp` sibling and verifies it before any rename. The write
// sequence is: `.tp` write, re-read/CRC check, stale `.bk` remove,
// `path` -> `.bk`, `.tp` -> `path`, and `.bk` -> `path` rollback on commit
// failure. readTextState(arena, path) StateError![]u8 returns the body and
// reports CrcMismatch on a bad hash or ReadFailed for a missing file.
//
// The fault-injection seam is the explicit StateIo passed to
// writeTextStateWith; the fixture fails only the commit rename (`.tp` -> path)
// so the `.bk` rollback rename can still succeed.
//
// GREEN (contract): deterministic byte-exact stdout (rc 0):
//   state roundtrip ok
//   state crc CrcMismatch
//   state rollback RenameFailed preserved
//   state missing ReadFailed
const state = @import("std_state.zig");
const f = @import("std_file.zig");
const io = @import("std_io.zig");
const arena_mod = @import("std_arena.zig");

@cInclude("<sys/stat.h>");
@cInclude("<unistd.h>");
extern "c" fn mkdir(path: [*]const u8, mode: i32) i32;
extern "c" fn rmdir(path: [*]const u8) i32;

const DIR: []const u8 = "t_state_rollback";
const PATH: []const u8 = "t_state_rollback/state.st";
const TP: []const u8 = "t_state_rollback/state.tp";
const BK: []const u8 = "t_state_rollback/state.bk";
const MISSING: []const u8 = "t_state_rollback/missing.st";

var g_storage: [65536]u8 = undefined;
var g_arena = arena_mod.init(g_storage[0..]);

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn cstr(path: []const u8, out: []u8) bool {
    if (path.len >= out.len) return false;
    var i: usize = 0;
    while (i < path.len) : (i += 1) {
        out[i] = path[i];
    }
    out[path.len] = 0;
    return true;
}

fn mkdirP(path: []const u8) void {
    var b: [256]u8 = undefined;
    if (!cstr(path, b[0..])) @panic("mkdir path");
    if (mkdir(@ptrCast([*]const u8, &b[0]), 511) != 0) @panic("mkdir");
}

fn rmdirBest(path: []const u8) void {
    var b: [256]u8 = undefined;
    if (!cstr(path, b[0..])) return;
    _ = rmdir(@ptrCast([*]const u8, &b[0]));
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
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

fn resetDir() void {
    f.remove(PATH) catch {};
    f.remove(TP) catch {};
    f.remove(BK) catch {};
    f.remove(MISSING) catch {};
    rmdirBest(DIR);
    mkdirP(DIR);
}

fn cleanupDir() void {
    f.remove(PATH) catch {};
    f.remove(TP) catch {};
    f.remove(BK) catch {};
    f.remove(MISSING) catch {};
    rmdirBest(DIR);
}

// Fail ONLY the commit rename (the `.tp` sibling -> path). The `.bk` rollback
// rename (`.bk` -> path) still goes through std_file.rename.
fn failCommitRename(old_path: []const u8, new_path: []const u8) f.FileError!void {
    if (endsWith(old_path, ".tp")) return error.RenameFailed;
    return f.rename(old_path, new_path);
}

fn crcMismatch(path: []const u8) bool {
    _ = state.readTextState(&g_arena, path) catch |e| {
        return e == error.CrcMismatch;
    };
    return false;
}

fn readFailed(path: []const u8) bool {
    _ = state.readTextState(&g_arena, path) catch |e| {
        return e == error.ReadFailed;
    };
    return false;
}

fn commitRenameFailed(body: []const u8) bool {
    var sio = state.stateIoDefault();
    sio.rename_fn = failCommitRename;
    state.writeTextStateWith(&sio, PATH, body) catch |e| {
        return e == error.RenameFailed;
    };
    return false;
}

pub fn main() void {
    resetDir();

    var old_body: []const u8 = "version=1\nlast_good=1760000000\nsource=sntp\nuncertainty_ms=1500\n";
    state.writeTextState(PATH, old_body) catch @panic("write roundtrip");
    var got = state.readTextState(&g_arena, PATH) catch @panic("read roundtrip");
    ck(eq(got, old_body), "roundtrip bytes");

    // Pin the on-disk CRC text format: body + marker + lowercase 8-hex hash.
    var raw = f.readAll(&g_arena, PATH) catch @panic("read raw");
    ck(raw.len == old_body.len + 24, "state file length");
    var i: usize = 0;
    while (i < old_body.len) : (i += 1) {
        ck(raw[i] == old_body[i], "state body prefix");
    }
    ck(eq(raw[old_body.len .. old_body.len + 7], "[crc32]"), "crc marker");
    ck(raw[old_body.len + 7] == '\n', "crc marker newline");
    ck(eq(raw[old_body.len + 8 .. old_body.len + 15], "hash=0x"), "hash prefix");
    var want_hex: [8]u8 = undefined;
    hex8(want_hex[0..], state.crc32(old_body));
    ck(eq(raw[old_body.len + 15 .. old_body.len + 23], want_hex[0..]), "hash hex");
    ck(raw[old_body.len + 23] == '\n', "hash newline");
    io.write("state roundtrip ok\n");

    // Corrupt one hash digit in place; CRC verification must reject it.
    var hpos: usize = old_body.len + 22;
    if (raw[hpos] == '0') {
        raw[hpos] = '1';
    } else {
        raw[hpos] = '0';
    }
    f.writeAll(PATH, raw[0..]) catch @panic("corrupt write");
    ck(crcMismatch(PATH), "crc mismatch");
    io.write("state crc CrcMismatch\n");

    // Commit-rename failure must restore the old body through the `.bk` sibling.
    var committed_body: []const u8 = "version=1\nlast_good=1700000000\nsource=manual\nuncertainty_ms=0\n";
    state.writeTextState(PATH, committed_body) catch @panic("write committed");
    var new_body: []const u8 = "version=1\nlast_good=1767225600\nsource=sntp\nuncertainty_ms=1500\n";
    ck(commitRenameFailed(new_body), "injected commit rename");
    var after = state.readTextState(&g_arena, PATH) catch @panic("read after rollback");
    ck(eq(after, committed_body), "rollback preserved old body");
    ck(f.exists(PATH), "path restored");
    io.write("state rollback RenameFailed preserved\n");

    ck(readFailed(MISSING), "missing ReadFailed");
    io.write("state missing ReadFailed\n");

    cleanupDir();
}
