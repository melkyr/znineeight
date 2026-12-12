const arena_mod = @import("std_arena.zig");
const io = @import("std_io.zig");
const shell = @import("std_shell.zig");

pub fn main() void {
    var buf: [16384]u8 = undefined;
    var arena = arena_mod.init(buf[0..]);

    const exe = shell.exeDir(&arena) catch @panic("exeDir");
    const writable = shell.writableDir(&arena) catch @panic("writableDir");
    if (exe.len == 0) @panic("empty exeDir");
    if (writable.len == 0) @panic("empty writableDir");

    io.write("exe=");
    io.write(exe);
    io.write("\n");
    io.write("writable=");
    io.write(writable);
    io.write("\n");
}
