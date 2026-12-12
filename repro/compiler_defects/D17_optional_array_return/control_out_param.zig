const std = @import("std");

const SplitOnce = struct {
    first: []const u8,
    second: []const u8,
};

fn splitOnce(s: []const u8, sep: u8, out: *SplitOnce) bool {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == sep) {
            out.first = s[0..i];
            out.second = s[i + 1 .. s.len];
            return true;
        }
    }
    return false;
}

pub fn main() void {
    var out: SplitOnce = undefined;
    if (splitOnce("left=right", '=', &out)) {
        std.io.write(out.first);
        std.io.write(" ");
        std.io.write(out.second);
        std.io.write("\n");
    }
}
