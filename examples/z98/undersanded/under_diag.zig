// under_diag.zig — diagnostic-only under_boot.txt marker writer.

const os = @import("std_os.zig");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");

const MARKER_ARENA_BYTES: usize = 256;

var g_marker_arena_buf: [MARKER_ARENA_BYTES]u8 = undefined;

pub fn enabled() bool {
    if (os.env("Z98_UNDER_DIAG")) |v| {
        return v.len == 1 and v[0] == 49;
    }
    return false;
}

pub fn marker(label: []const u8) void {
    if (!enabled()) return;
    var marker_arena = arena_mod.init(g_marker_arena_buf[0..]);
    var f = file_mod.open(&marker_arena, "under_boot.txt", file_mod.Mode.Append) catch return;
    file_mod.write(&f, label) catch {};
    file_mod.write(&f, "\n") catch {};
    file_mod.flush(&f) catch {};
    file_mod.close(&f);
}
