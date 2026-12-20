// file_read.zig — shared fixed-buffer file reads for the Z98 examples.
//
// readWhole fills dst from the file and truncates at dst.len, returning the
// number of bytes read (0 on open failure). readExact does the same but probes
// one extra byte to distinguish an exact read from an oversized file: 0 =
// exact, 1 = open/read failure, 2 = file exceeds dst. `len` always receives the
// bytes read into dst. The bodies and error policy match the former local
// helpers in z98print; callers keep their own status/text policy.

const std = @import("std");

pub fn readWhole(path: []const u8, dst: []u8) usize {
    const fd = std.io.fileOpen(path, false) orelse return 0;
    var n: usize = 0;
    while (n < dst.len) {
        const r = std.io.fileRead(fd, dst[n..]);
        if (r == 0) break;
        n += r;
    }
    std.io.fileClose(fd);
    return n;
}

pub fn readExact(path: []const u8, dst: []u8, len: *usize) u8 {
    const fd = std.io.fileOpen(path, false) orelse return 1;
    var n: usize = 0;
    while (n < dst.len) {
        const r = std.io.fileRead(fd, dst[n..]);
        if (r == 0) break;
        n += r;
    }
    var extra: [1]u8 = undefined;
    const e = std.io.fileRead(fd, extra[0..]);
    std.io.fileClose(fd);
    len.* = n;
    if (e != 0) return 2;
    return 0;
}
