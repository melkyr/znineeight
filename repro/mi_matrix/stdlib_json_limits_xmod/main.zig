// stdlib_json_limits_xmod — STDLIB std_json (M3 §7.12) caps and syntax GREEN
// fixture.
//
// Pins the fixed limits and the malformed-input contract:
//   - depth cap 64: 64 nested arrays parse; 65 nested arrays return TooDeep.
//   - node cap 100_000: a complete tree of exactly 100_000 value nodes parses;
//     a tree whose next value would be node 100_001 returns TooManyNodes.
//     A node is one JSON value (scalar or container opening); keys are not
//     counted.
//   - malformed / truncated / trailing input returns BadSyntax.
//
// The limit cases count events rather than printing them; the malformed cases
// print the JsonError name. GREEN: deterministic byte-exact stdout (RUNRC=0).
const std = @import("std");
const json = @import("std_json.zig");

var g_fail: u32 = 0;
var big: [200100]u8 = undefined;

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

fn bad(src: []const u8, ar: *std.arena.Arena, label: []const u8) void {
    std.io.write(label);
    std.io.write(": ");
    expectErr(src, ar, "BadSyntax", label);
}

fn buildArray(buf: []u8, n: usize) []const u8 {
    var i: usize = 0;
    buf[i] = '[';
    i += 1;
    var k: usize = 0;
    while (k < n) : (k += 1) {
        if (k != 0) {
            buf[i] = ',';
            i += 1;
        }
        buf[i] = '0';
        i += 1;
    }
    buf[i] = ']';
    i += 1;
    return buf[0..i];
}

fn buildDeep(buf: []u8, n: usize) []const u8 {
    var i: usize = 0;
    while (i < n) : (i += 1) {
        buf[i] = '[';
    }
    var j: usize = 0;
    while (j < n) : (j += 1) {
        buf[i + j] = ']';
    }
    return buf[0 .. i + n];
}

fn depthOk(src: []const u8, ar: *std.arena.Arena, n: usize) void {
    var p = json.init(src);
    var begins: u32 = 0;
    var ends: u32 = 0;
    while (true) {
        const ev = json.next(&p, ar) catch |e| {
            std.io.write("unexpected: ");
            std.io.write(errName(e));
            std.io.write("\n");
            ck(false, "depth accept");
            return;
        };
        switch (ev) {
            .array_begin => {
                begins += 1;
            },
            .array_end => {
                ends += 1;
            },
            .done => {
                ck(begins == @intCast(u32, n), "depth begins");
                ck(ends == @intCast(u32, n), "depth ends");
                std.io.write("depth-64: ok\n");
                return;
            },
            else => {},
        }
    }
}

fn nodeAccept(src: []const u8, ar: *std.arena.Arena) void {
    var p = json.init(src);
    var begins: u32 = 0;
    var ends: u32 = 0;
    var nums: u32 = 0;
    while (true) {
        const ev = json.next(&p, ar) catch |e| {
            std.io.write("unexpected: ");
            std.io.write(errName(e));
            std.io.write("\n");
            ck(false, "node accept");
            return;
        };
        switch (ev) {
            .array_begin => {
                begins += 1;
            },
            .array_end => {
                ends += 1;
            },
            .number => {
                nums += 1;
            },
            .done => {
                ck(begins == 1, "node begins");
                ck(ends == 1, "node ends");
                ck(nums == 99999, "node nums");
                var total: u32 = begins + nums;
                ck(total == 100000, "node total");
                std.io.write("node-100000: ok\n");
                return;
            },
            else => {},
        }
    }
}

pub fn main() void {
    var backing: [4096]u8 = undefined;
    var ar = std.arena.init(backing[0..]);

    var dbuf: [200]u8 = undefined;
    var d64 = buildDeep(dbuf[0..], 64);
    depthOk(d64, &ar, 64);

    var d65 = buildDeep(dbuf[0..], 65);
    std.io.write("depth-65: ");
    expectErr(d65, &ar, "TooDeep", "depth-65");

    var accept = buildArray(big[0..], 99999);
    nodeAccept(accept, &ar);

    var reject = buildArray(big[0..], 100000);
    std.io.write("node-100001: ");
    expectErr(reject, &ar, "TooManyNodes", "node-100001");

    var m1: []const u8 = "[1,]";
    bad(m1, &ar, "[1,]");
    var m2: []const u8 = "{\"a\" 1}";
    bad(m2, &ar, "{\"a\" 1}");
    var m3: []const u8 = "{\"a\":1 \"b\":2}";
    bad(m3, &ar, "{\"a\":1 \"b\":2}");
    var m4: []const u8 = "[1 2]";
    bad(m4, &ar, "[1 2]");
    var m5: []const u8 = "01";
    bad(m5, &ar, "01");
    var m6: []const u8 = "+1";
    bad(m6, &ar, "+1");
    var m7: []const u8 = "tru";
    bad(m7, &ar, "tru");
    var m8: []const u8 = "\"\\x\"";
    bad(m8, &ar, "\"\\x\"");
    var m9: []const u8 = "\"unterminated";
    bad(m9, &ar, "\"unterminated");
    var m10: []const u8 = "{\"a\":1,}";
    bad(m10, &ar, "{\"a\":1,}");
    var m11: []const u8 = "[}";
    bad(m11, &ar, "[}");
    var m12: []const u8 = "null x";
    bad(m12, &ar, "null x");
    var m13: []const u8 = "";
    bad(m13, &ar, "empty");

    if (g_fail == 0) {
        std.io.write("limits ok\n");
    } else {
        std.io.write("limits FAIL\n");
    }
}
