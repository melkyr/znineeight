// arena_test.zig — json_parser explicit-arena independence test.
//
// Both file.readFile and json.parseJson take the caller's Arena explicitly.
// This test drives two distinct caller arenas and proves each call allocates
// only from the arena it is handed: parseJson(&a) must leave b untouched,
// parseJson(&b) must leave a untouched, the returned roots must live inside
// their own backing buffers, and readFile(&a) must grow only a.
//
// A module-local arena (the deleted arena.zig / g_arena default) would leave
// both caller arenas at used == 0, so the first check fails on that code.
const std = @import("std");
const std_arena = @import("std_arena.zig");
const json = @import("../json.zig");
const file = @import("../file.zig");

var g_buf_a: [65536]u8 = undefined;
var g_buf_b: [65536]u8 = undefined;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

pub fn main() void {
    var a = std_arena.init(g_buf_a[0..]);
    var b = std_arena.init(g_buf_b[0..]);
    const src = "{\"name\":\"Z98\",\"items\":[1,2,3],\"meta\":{\"ok\":true}}";

    const va = json.parseJson(&a, src) catch @panic("parse a");
    const used_a1 = a.used;
    ck(used_a1 > 0, "parse a allocated from arena a");
    ck(b.used == 0, "parse a left arena b untouched");

    const vb = json.parseJson(&b, src) catch @panic("parse b");
    const used_b1 = b.used;
    ck(used_b1 > 0, "parse b allocated from arena b");
    ck(a.used == used_a1, "parse b left arena a untouched");

    const before_a = a.used;
    _ = json.parseJson(&b, src) catch @panic("parse b again");
    ck(b.used > used_b1, "second parse b allocated from arena b");
    ck(a.used == before_a, "second parse b left arena a untouched");

    const base_a = @ptrToInt(&g_buf_a[0]);
    const base_b = @ptrToInt(&g_buf_b[0]);
    ck(@ptrToInt(va) >= base_a, "value a starts inside arena a");
    ck(@ptrToInt(va) < base_a + g_buf_a.len, "value a ends inside arena a");
    ck(@ptrToInt(vb) >= base_b, "value b starts inside arena b");
    ck(@ptrToInt(vb) < base_b + g_buf_b.len, "value b ends inside arena b");

    const before_b_file = b.used;
    const bytes = file.readFile(&a, "test.json") catch @panic("readFile");
    ck(bytes.len > 0, "readFile returned bytes");
    ck(a.used == before_a + bytes.len, "readFile allocated only in arena a");
    ck(b.used == before_b_file, "readFile left arena b untouched");

    std.io.write("arena independent ok\n");
}
