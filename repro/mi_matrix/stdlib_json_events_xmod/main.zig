// stdlib_json_events_xmod — STDLIB std_json (M3 §7.12) event-stream GREEN
// fixture.
//
// Drives the iterative JsonEvent stream over one document that exercises every
// event kind, an escaped string (\/, \u00e9), a UTF-16 surrogate pair
// (\ud83d\ude00), a pass-through raw UTF-8 string, and quote/backslash escapes.
// It then asserts a truncated object and an unterminated string both report
// BadSyntax, and that an unescaped UTF-8 string is returned as the exact input
// bytes.
//
// GREEN: deterministic byte-exact stdout (RUNRC=0); every event is printed on
// its own line by writeEvent and the stream ends with `done` + `events ok`.
const std = @import("std");
const json = @import("std_json.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn writeEvent(ev: json.JsonEvent) void {
    switch (ev) {
        .object_begin => {
            std.io.write("object_begin\n");
        },
        .object_end => {
            std.io.write("object_end\n");
        },
        .array_begin => {
            std.io.write("array_begin\n");
        },
        .array_end => {
            std.io.write("array_end\n");
        },
        .key => |s| {
            std.io.write("key:");
            std.io.write(s);
            std.io.write("\n");
        },
        .string => |s| {
            std.io.write("string:");
            std.io.write(s);
            std.io.write("\n");
        },
        .number => |s| {
            std.io.write("number:");
            std.io.write(s);
            std.io.write("\n");
        },
        .boolean => |b| {
            if (b) {
                std.io.write("boolean:true\n");
            } else {
                std.io.write("boolean:false\n");
            }
        },
        .null_value => {
            std.io.write("null\n");
        },
        .done => {
            std.io.write("done\n");
        },
        else => {
            ck(false, "unknown event");
        },
    }
}

fn errName(e: json.JsonError) []const u8 {
    if (e == error.BadSyntax) {
        var v: []const u8 = "BadSyntax";
        return v;
    }
    if (e == error.TooDeep) {
        var v: []const u8 = "TooDeep";
        return v;
    }
    if (e == error.TooManyNodes) {
        var v: []const u8 = "TooManyNodes";
        return v;
    }
    if (e == error.Unsupported) {
        var v: []const u8 = "Unsupported";
        return v;
    }
    if (e == error.OutOfMemory) {
        var v: []const u8 = "OutOfMemory";
        return v;
    }
    if (e == error.OutputFull) {
        var v: []const u8 = "OutputFull";
        return v;
    }
    var u: []const u8 = "Unknown";
    return u;
}

fn drain(src: []const u8, ar: *std.arena.Arena) void {
    var p = json.init(src);
    while (true) {
        const ev = json.next(&p, ar) catch |e| {
            std.io.write("error:");
            std.io.write(errName(e));
            std.io.write("\n");
            return;
        };
        writeEvent(ev);
        switch (ev) {
            .done => return,
            else => {},
        }
    }
}

fn expectErr(src: []const u8, ar: *std.arena.Arena, want: []const u8, what: []const u8) void {
    var p = json.init(src);
    while (true) {
        const ev = json.next(&p, ar) catch |e| {
            const got = errName(e);
            ck(eqBytes(got, want), what);
            std.io.write(got);
            std.io.write("\n");
            return;
        };
        switch (ev) {
            .done => {
                ck(false, what);
                return;
            },
            else => {},
        }
    }
}

pub fn main() void {
    var backing: [4096]u8 = undefined;
    var ar = std.arena.init(backing[0..]);

    // {"name":"z98","nums":[1,-2.5,0.0,3e10],"ok":true,"no":false,
    //  "nil":null,"esc":"caf\u00e9 \/ok","emoji":"\ud83d\ude00",
    //  "raw":"<C3 A9>","q":"a\"b\\c"}
    var src: []const u8 = "{\"name\":\"z98\",\"nums\":[1,-2.5,0.0,3e10],\"ok\":true,\"no\":false,\"nil\":null,\"esc\":\"caf\\u00e9 \\/ok\",\"emoji\":\"\\ud83d\\ude00\",\"raw\":\"\xC3\xA9\",\"q\":\"a\\\"b\\\\c\"}";
    drain(src, &ar);

    var trunc: []const u8 = "{\"a\":";
    std.io.write("truncated: ");
    expectErr(trunc, &ar, "BadSyntax", "truncated");

    var unterm: []const u8 = "\"abc";
    std.io.write("unterminated: ");
    expectErr(unterm, &ar, "BadSyntax", "unterminated");

    var u8src: []const u8 = "\"\xC3\xA9\"";
    var up = json.init(u8src);
    const ue = json.next(&up, &ar) catch @panic("utf8 next");
    switch (ue) {
        .string => |s| {
            ck(s.len == 2, "utf8 len");
            ck(s[0] == 0xC3, "utf8 b0");
            ck(s[1] == 0xA9, "utf8 b1");
            std.io.write("utf8: ");
            std.io.write(s);
            std.io.write("\n");
        },
        else => {
            ck(false, "utf8 type");
        },
    }

    if (g_fail == 0) {
        std.io.write("events ok\n");
    } else {
        std.io.write("events FAIL\n");
    }
}
