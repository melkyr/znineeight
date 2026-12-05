const f = @import("std_file.zig");
const p = @import("std_path83.zig");
const io = @import("std_io.zig");

@cInclude("<std_os_prelude.h>");

pub extern "stdcall" fn CreateDirectoryA(lpPathName: [*]const u8, lpSecurityAttributes: *void) i32;
pub extern "stdcall" fn RemoveDirectoryA(lpPathName: [*]const u8) i32;

const DIR = "p5m2_path83_tmp";
const SHOT = "p5m2_path83_tmp\\SHOT.BMP";
const SHOT1 = "p5m2_path83_tmp\\SHOT~1.BMP";
const SHOT2 = "p5m2_path83_tmp\\SHOT~2.BMP";
const LONG = "p5m2_path83_tmp\\LONGFILE.TXT";
const LONG1 = "p5m2_path83_tmp\\LONGFI~1.TXT";
const MULTI = "p5m2_path83_tmp\\FILE.TAR.GZ";

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn ck(cond: bool, label: []const u8) void {
    if (!cond) @panic(label);
}

fn cstr(s: []const u8, out: []u8) bool {
    if (s.len >= out.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) out[i] = s[i];
    out[s.len] = 0;
    return true;
}

fn mkdirP(path: []const u8) void {
    var b: [260]u8 = undefined;
    if (!cstr(path, b[0..])) @panic("mkdir path");
    _ = CreateDirectoryA(@ptrCast([*]const u8, &b[0]), nullVoid());
}

fn rmdirP(path: []const u8) void {
    var b: [260]u8 = undefined;
    if (!cstr(path, b[0..])) @panic("rmdir path");
    _ = RemoveDirectoryA(@ptrCast([*]const u8, &b[0]));
}

fn fill(out: []u8, v: u8) void {
    var i: usize = 0;
    while (i < out.len) : (i += 1) out[i] = v;
}

fn expectPath(label: []const u8, out: []const u8, want: []const u8) void {
    ck(out.len > want.len, label);
    ck(eq(out[0..want.len], want), label);
    ck(out[want.len] == 0xAA, label);
}

fn expectInvalid(label: []const u8, dir: []const u8, base: []const u8) void {
    var out: [260]u8 = undefined;
    _ = p.reserveUnique(dir, base, out[0..]) catch |e| {
        if (e == error.InvalidName) return;
        @panic(label);
    };
    @panic(label);
}

fn expectTooLong(label: []const u8, dir: []const u8, base: []const u8) void {
    var out: [260]u8 = undefined;
    _ = p.reserveUnique(dir, base, out[0..]) catch |e| {
        if (e == error.PathTooLong) return;
        @panic(label);
    };
    @panic(label);
}

pub fn main() void {
    f.remove(SHOT) catch {};
    f.remove(SHOT1) catch {};
    f.remove(SHOT2) catch {};
    f.remove(LONG) catch {};
    f.remove(LONG1) catch {};
    rmdirP(DIR);
    mkdirP(DIR);

    var out: [260]u8 = undefined;
    var longdir: [258]u8 = undefined;
    fill(longdir[0..], 'a');

    fill(out[0..], 0xAA);
    p.reserveUnique(DIR, "shot.bmp", out[0..]) catch @panic("join base");
    expectPath("join base", out[0..], SHOT);
    f.writeAll(SHOT, "x") catch @panic("write base");

    fill(out[0..], 0xAA);
    p.reserveUnique(DIR, "shot.bmp", out[0..]) catch @panic("join 1");
    expectPath("join 1", out[0..], SHOT1);
    f.writeAll(SHOT1, "x") catch @panic("write 1");

    fill(out[0..], 0xAA);
    p.reserveUnique(DIR, "shot.bmp", out[0..]) catch @panic("join 2");
    expectPath("join 2", out[0..], SHOT2);

    f.writeAll(LONG, "x") catch @panic("write long");
    fill(out[0..], 0xAA);
    p.reserveUnique(DIR, "longfilename.txt", out[0..]) catch @panic("join long");
    expectPath("join long", out[0..], LONG1);

    fill(out[0..], 0xAA);
    p.reserveUnique(DIR, "file.tar.gz", out[0..]) catch @panic("join multi");
    expectPath("join multi", out[0..], MULTI);

    expectInvalid("dir dotdot", "..", "x");
    expectInvalid("dir embedded", "C:\\..\\OUTBOX", "x");
    expectInvalid("res multi", DIR, "NUL.tar.gz");
    expectInvalid("res trailing", DIR, "CON..");
    expectInvalid("res trailing space", DIR, "CON .txt");
    expectInvalid("res com multi", DIR, "COM1.x.y");
    expectTooLong("path too long", longdir[0..], "x");

    f.remove(SHOT) catch {};
    f.remove(SHOT1) catch {};
    f.remove(LONG) catch {};
    f.remove(LONG1) catch {};
    rmdirP(DIR);

    io.write("join ok\n");
}
