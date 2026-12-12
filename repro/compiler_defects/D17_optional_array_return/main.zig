const std = @import("std");

fn splitOnce(s: []const u8, sep: u8) ?[2][]const u8 {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == sep) {
            var parts: [2][]const u8 = undefined;
            parts[0] = s[0..i];
            parts[1] = s[i + 1 .. s.len];
            return parts;
        }
    }
    return null;
}

pub fn main() void {
    const result = splitOnce("left=right", '=');
    if (result) |parts| {
        std.io.write(parts[0]);
        std.io.write(" ");
        std.io.write(parts[1]);
        std.io.write("\n");
    }
}
