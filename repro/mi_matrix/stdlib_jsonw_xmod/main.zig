// stdlib_jsonw_xmod — STDLIB std_jsonw (Phase1 M4C) writer fixture.
//
// std_jsonw.zig is a fixed-caller-buffer JSON writer: no allocation, no
// imports beyond the pure UTF-8 iterator, deterministic byte output. This
// fixture pins:
//   - escaping of `"`, `\`, and control bytes (short escapes + \u00XX)
//   - valid UTF-8 passes through byte-for-byte; invalid UTF-8 => BadString
//   - object/array nesting, commas, keys, empty string
//   - integer values including 0, negative, i64 min/max
//   - boolean/null/raw values
//   - depth cap 32 accepted, 33rd container => BadState
//   - buffer-full => OutputFull; exact-fit buffer and finish() length
//   - structural misuse => BadState
//
// GREEN (contract): deterministic byte-exact stdout `jsonw ok\n` (RUNRC=0).
// Any mismatch calls @panic.
const std = @import("std");
const jsonw = @import("std_jsonw.zig");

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

fn testEscapes() void {
    var buf: [64]u8 = undefined;
    var w = jsonw.init(buf[0..]);
    const input = "A\"B\\C\n\t\r\x08\x0c\x01\x1f/";
    const want = "\"A\\\"B\\\\C\\n\\t\\r\\b\\f\\u0001\\u001f/\"";
    jsonw.str(&w, input) catch @panic("escape str");
    const got = jsonw.finish(&w) catch @panic("escape finish");
    ck(eqBytes(got, want), "escape bytes");
    ck(got.len == want.len, "escape len");

    var ebuf: [2]u8 = undefined;
    var ew = jsonw.init(ebuf[0..]);
    jsonw.str(&ew, "") catch @panic("empty str");
    const egot = jsonw.finish(&ew) catch @panic("empty finish");
    ck(eqBytes(egot, "\"\""), "empty bytes");
    ck(egot.len == 2, "empty len");

    var ubuf: [8]u8 = undefined;
    var uw = jsonw.init(ubuf[0..]);
    jsonw.str(&uw, "\xC3\xA9") catch @panic("utf8 str");
    const ugot = jsonw.finish(&uw) catch @panic("utf8 finish");
    ck(eqBytes(ugot, "\"\xC3\xA9\""), "utf8 passthrough");
}

fn testScalars() void {
    var buf: [128]u8 = undefined;
    var w = jsonw.init(buf[0..]);
    const min_i64: i64 = -9223372036854775807 - 1;
    const max_i64: i64 = 9223372036854775807;
    jsonw.arrayBegin(&w) catch @panic("scalars begin");
    jsonw.int(&w, 0) catch @panic("int 0");
    jsonw.int(&w, -42) catch @panic("int -42");
    jsonw.int(&w, max_i64) catch @panic("int max");
    jsonw.int(&w, min_i64) catch @panic("int min");
    jsonw.boolValue(&w, true) catch @panic("bool true");
    jsonw.boolValue(&w, false) catch @panic("bool false");
    jsonw.nullValue(&w) catch @panic("null");
    jsonw.raw(&w, "1.5e3") catch @panic("raw");
    jsonw.arrayEnd(&w) catch @panic("scalars end");
    const want = "[0,-42,9223372036854775807,-9223372036854775808,true,false,null,1.5e3]";
    const got = jsonw.finish(&w) catch @panic("scalars finish");
    ck(eqBytes(got, want), "scalars bytes");
}

fn testNested() void {
    var buf: [256]u8 = undefined;
    var w = jsonw.init(buf[0..]);
    jsonw.objBegin(&w) catch @panic("nest obj begin");
    jsonw.objKey(&w, "name") catch @panic("key name");
    jsonw.str(&w, "z98") catch @panic("value name");
    jsonw.objKey(&w, "n") catch @panic("key n");
    jsonw.int(&w, -7) catch @panic("value n");
    jsonw.objKey(&w, "ok") catch @panic("key ok");
    jsonw.boolValue(&w, true) catch @panic("value ok");
    jsonw.objKey(&w, "nil") catch @panic("key nil");
    jsonw.nullValue(&w) catch @panic("value nil");
    jsonw.objKey(&w, "list") catch @panic("key list");
    jsonw.arrayBegin(&w) catch @panic("list begin");
    jsonw.int(&w, 1) catch @panic("list 1");
    jsonw.int(&w, 2) catch @panic("list 2");
    jsonw.arrayBegin(&w) catch @panic("list inner array");
    jsonw.int(&w, 3) catch @panic("list 3");
    jsonw.str(&w, "") catch @panic("list empty");
    jsonw.arrayEnd(&w) catch @panic("list inner end");
    jsonw.objBegin(&w) catch @panic("list inner obj");
    jsonw.objKey(&w, "k") catch @panic("list key k");
    jsonw.str(&w, "v") catch @panic("list value v");
    jsonw.objEnd(&w) catch @panic("list inner obj end");
    jsonw.arrayEnd(&w) catch @panic("list end");
    jsonw.objKey(&w, "raw") catch @panic("key raw");
    jsonw.raw(&w, "[1,2,3]") catch @panic("value raw");
    jsonw.objEnd(&w) catch @panic("nest obj end");
    const want = "{\"name\":\"z98\",\"n\":-7,\"ok\":true,\"nil\":null,\"list\":[1,2,[3,\"\"],{\"k\":\"v\"}],\"raw\":[1,2,3]}";
    const got = jsonw.finish(&w) catch @panic("nest finish");
    ck(eqBytes(got, want), "nest bytes");
}

fn testDepth() void {
    var b32: [80]u8 = undefined;
    var w32 = jsonw.init(b32[0..]);
    var i: usize = 0;
    while (i < 32) : (i += 1) {
        jsonw.arrayBegin(&w32) catch @panic("depth 32 begin");
    }
    jsonw.int(&w32, 0) catch @panic("depth 32 value");
    i = 0;
    while (i < 32) : (i += 1) {
        jsonw.arrayEnd(&w32) catch @panic("depth 32 end");
    }
    const got = jsonw.finish(&w32) catch @panic("depth 32 finish");
    ck(got.len == 65, "depth 32 len");
    ck(got[0] == '[' and got[32] == '0' and got[64] == ']', "depth 32 bytes");

    var b33: [80]u8 = undefined;
    var w33 = jsonw.init(b33[0..]);
    i = 0;
    while (i < 32) : (i += 1) {
        jsonw.arrayBegin(&w33) catch @panic("depth 33 pre");
    }
    var hit = false;
    jsonw.arrayBegin(&w33) catch |e| {
        hit = true;
        ck(e == error.BadState, "depth 33 error");
    };
    ck(hit, "depth 33 hit");
}

fn testBufferFull() void {
    var buf: [4]u8 = undefined;
    var w = jsonw.init(buf[0..]);
    var hit = false;
    jsonw.str(&w, "abcdefgh") catch |e| {
        hit = true;
        ck(e == error.OutputFull, "buffer full error");
    };
    ck(hit, "buffer full hit");

    var exact: [5]u8 = undefined;
    var ew = jsonw.init(exact[0..]);
    jsonw.str(&ew, "abc") catch @panic("exact str");
    const got = jsonw.finish(&ew) catch @panic("exact finish");
    ck(got.len == 5, "exact len");
    ck(eqBytes(got, "\"abc\""), "exact bytes");
}

fn testBadState() void {
    var b0: [16]u8 = undefined;
    var w0 = jsonw.init(b0[0..]);
    var hit = false;
    jsonw.finish(&w0) catch |e| {
        hit = true;
        ck(e == error.BadState, "finish empty error");
    };
    ck(hit, "finish empty hit");

    var b1: [16]u8 = undefined;
    var w1 = jsonw.init(b1[0..]);
    hit = false;
    jsonw.objEnd(&w1) catch |e| {
        hit = true;
        ck(e == error.BadState, "objEnd root error");
    };
    ck(hit, "objEnd root hit");

    var b2: [16]u8 = undefined;
    var w2 = jsonw.init(b2[0..]);
    hit = false;
    jsonw.objKey(&w2, "k") catch |e| {
        hit = true;
        ck(e == error.BadState, "objKey root error");
    };
    ck(hit, "objKey root hit");

    var b3: [16]u8 = undefined;
    var w3 = jsonw.init(b3[0..]);
    jsonw.arrayBegin(&w3) catch @panic("array begin");
    hit = false;
    jsonw.objEnd(&w3) catch |e| {
        hit = true;
        ck(e == error.BadState, "objEnd in array error");
    };
    ck(hit, "objEnd in array hit");
}

fn testBadString() void {
    var buf: [16]u8 = undefined;
    var w = jsonw.init(buf[0..]);
    var hit = false;
    jsonw.str(&w, "\xff") catch |e| {
        hit = true;
        ck(e == error.BadString, "bad utf8 error");
    };
    ck(hit, "bad utf8 hit");
}

pub fn main() void {
    testEscapes();
    testScalars();
    testNested();
    testDepth();
    testBufferFull();
    testBadState();
    testBadString();
    if (g_fail == 0) {
        std.io.write("jsonw ok\n");
    } else {
        std.io.write("jsonw FAIL\n");
    }
}
