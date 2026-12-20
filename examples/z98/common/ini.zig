// ini.zig — shared INI line and key/value helpers for the Z98 examples.
//
// Callers keep their own section dispatch, value coercion, caps, and path
// policy. nextLine reproduces the apps' byte scanners: it processes the final
// line (then returns null), handles CRLF via trim, and skips blank/comment
// lines. splitKeyValue splits on the first '='; sectionName requires leading
// '[' and a ']'.

const std = @import("std");

pub const KeyValue = struct { key: []const u8, value: []const u8 };

pub fn nextLine(body: []const u8, pos: *usize) ?[]const u8 {
    while (pos.* <= body.len) {
        var end: usize = pos.*;
        while (end < body.len and body[end] != '\n') : (end += 1) {}
        const line = std.str.trim(body[pos.*..end]);
        if (end == body.len) {
            pos.* = body.len + 1;
        } else {
            pos.* = end + 1;
        }
        if (line.len > 0 and line[0] != '#' and line[0] != ';') return line;
    }
    return null;
}

pub fn splitKeyValue(line: []const u8) ?KeyValue {
    const eq_at = std.str.findChar(line, '=') orelse return null;
    return KeyValue{
        .key = std.str.trim(line[0..eq_at]),
        .value = std.str.trim(line[eq_at + 1 ..]),
    };
}

pub fn sectionName(line: []const u8) ?[]const u8 {
    if (line.len == 0 or line[0] != '[') return null;
    const close = std.str.findChar(line, ']') orelse return null;
    return std.str.trim(line[1..close]);
}
