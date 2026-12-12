// win_m4c_file64_xmod — Windows-only high-word evidence for std_file's
// 64-bit offsets (Task 2, M4C). Not part of the native fixture gate.
//
// The existing stdlib_file_seek64_xmod already pins the POSIX _llseek path
// with a sparse >2 GiB file. This fixture pins the Windows default (Win9x,
// ZIG_WIN_NT unset) pal_file_seek64/pal_file_size high-word handling WITHOUT
// creating a >2 GiB file:
//
//   * A high-word-denominated SEEK_SET by 4 GiB + 1 KiB (distance high DWORD
//     = 1) returns that exact i64, exercising the `distance >> 32` split and
//     the `((i64)high << 32) | low` recombination. Seeks beyond EOF do not
//     grow the file, so GetFileSize still reports the small size and the
//     read at 4 GiB + 1 KiB returns 0 (EOF) instead of extending storage.
//   * A negative high-word SEEK_CUR (-(4 GiB + 1 KiB), high DWORD
//     0xFFFFFFFF) returns to 0.
//   * A high-word SEEK_END returns size + (4 GiB + 1 KiB).
//   * pal_file_size's GetFileSize(handle, &hi) path runs on the small file
//     (high DWORD 0) and must not move the current position; the same
//     `((i64)hi << 32) | lo` merge is what the high-word seeks above cover
//     with a nonzero high word.
//
// The fixture file is tiny ("Z98!"), so the run never needs >2 GiB of storage
// or a >2 GiB file. The ZIG_WIN_NT build selects the GetFileSizeEx /
// SetFilePointerEx branch with the same assertions. GREEN (contract): the
// pinned stdout in expected.txt, rc 0.
const f = @import("std_file.zig");
const io = @import("std_io.zig");
const arena_mod = @import("std_arena.zig");

var g_storage: [65536]u8 = undefined;
var g_arena = arena_mod.init(g_storage[0..]);

const PATH: []const u8 = "p5m4c_file64.bin";
// 4 GiB + 1 KiB: bit 32 is set, so the SetFilePointer distance high DWORD is 1.
const HI: i64 = 4294968320;
const SMALL: i64 = 4;
const END_HI: i64 = 4294968324;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

pub fn main() void {
    f.remove(PATH) catch {};

    var w = f.open(&g_arena, PATH, f.Mode.Write) catch @panic("open w");
    var seed: [4]u8 = undefined;
    seed[0] = 'Z';
    seed[1] = '9';
    seed[2] = '8';
    seed[3] = '!';
    var n = f.write(&w, seed[0..]) catch @panic("write");
    ck(n == 4, "write 4");
    f.close(&w);

    var r = f.open(&g_arena, PATH, f.Mode.Read) catch @panic("open r");

    // pal_file_size: GetFileSize low/high merge; GetFileSize must not seek.
    var sz = f.size(&r) catch @panic("size");
    ck(sz == SMALL, "size small");
    var cur = f.seek(&r, @intCast(i64, 0), f.SeekWhence.Cur) catch @panic("seek cur0");
    ck(cur == 0, "size kept pos");

    // High-word-denominated absolute seek beyond EOF; no write, no growth.
    var hi_seek = f.seek(&r, HI, f.SeekWhence.Set) catch @panic("seek hi set");
    ck(hi_seek == HI, "hi set ret");
    var b: [1]u8 = undefined;
    n = f.read(&r, b[0..]) catch @panic("read eof");
    ck(n == 0, "read eof");
    sz = f.size(&r) catch @panic("size after hi");
    ck(sz == SMALL, "size after hi seek");
    cur = f.seek(&r, @intCast(i64, 0), f.SeekWhence.Cur) catch @panic("seek cur hi");
    ck(cur == HI, "hi seek kept pos");

    // Negative high-word relative seek: high DWORD 0xFFFFFFFF.
    var hi_cur = f.seek(&r, -HI, f.SeekWhence.Cur) catch @panic("seek hi cur");
    ck(hi_cur == 0, "hi cur ret");

    // High-word SEEK_END: size + HI.
    var hi_end = f.seek(&r, HI, f.SeekWhence.End) catch @panic("seek hi end");
    ck(hi_end == END_HI, "hi end ret");

    // Back to the start through a normal seek; marker must be intact.
    var base = f.seek(&r, @intCast(i64, 0), f.SeekWhence.Set) catch @panic("seek 0");
    ck(base == 0, "seek 0 ret");
    var got: [4]u8 = undefined;
    n = f.read(&r, got[0..]) catch @panic("read 4");
    ck(n == 4, "read marker");
    ck(got[0] == 'Z' and got[1] == '9' and got[2] == '8' and got[3] == '!', "marker bytes");
    f.close(&r);
    f.remove(PATH) catch {};

    io.print("size = {}\n", .{sz});
    io.print("hi seek = {}\n", .{hi_seek});
    io.print("hi cur = {}\n", .{hi_cur});
    io.print("hi end = {}\n", .{hi_end});
    io.write("marker = Z98!\n");
    io.write("file64 ok\n");
}
