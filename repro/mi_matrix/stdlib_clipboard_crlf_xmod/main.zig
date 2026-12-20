// stdlib_clipboard_crlf_xmod — STDLIB clipboard LF->CRLF GREEN fixture.
//
// Covers std_shell_clip.expandLfToCrlf: empty, plain, leading lone LF,
// embedded LF, consecutive LF, existing CRLF preserved, lone CR preserved,
// mixed input, exact-size output, and one-byte-short null.
//
// GREEN (contract): deterministic byte-exact stdout (RUNRC=0), ending
// `clipboard crlf ok`.
const std = @import("std");
const clip = @import("std_shell_clip.zig");

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn check(label: []const u8, src: []const u8, want: []const u8) void {
    var buf: [128]u8 = undefined;
    var i: usize = 0;
    while (i < buf.len) : (i += 1) buf[i] = 0xAA;

    const got = clip.expandLfToCrlf(src, buf[0..]);
    var n: usize = 0;
    if (got) |v| {
        n = v;
    } else {
        @panic("unexpected null");
    }
    ck(n == want.len, "expanded length");
    ck(eq(buf[0..n], want), "expanded bytes");

    var exact: [128]u8 = undefined;
    i = 0;
    while (i < exact.len) : (i += 1) exact[i] = 0xAA;
    const ex = clip.expandLfToCrlf(src, exact[0..want.len]);
    ck(ex != null, "exact-size null");
    if (ex) |ev| {
        ck(ev == want.len, "exact-size length");
    }
    ck(eq(exact[0..want.len], want), "exact-size bytes");

    if (want.len > 0) {
        var short: [128]u8 = undefined;
        i = 0;
        while (i < short.len) : (i += 1) short[i] = 0xAA;
        const sh = clip.expandLfToCrlf(src, short[0..want.len - 1]);
        ck(sh == null, "one-byte-short not null");
    }

    std.io.write("expand ");
    std.io.write(label);
    std.io.write(" ok\n");
}

pub fn main() void {
    check("empty", "", "");
    check("plain", "abc", "abc");
    check("leading_lf", "\nabc", "\r\nabc");
    check("lone_lf", "a\nb", "a\r\nb");
    check("consecutive_lf", "a\n\nb", "a\r\n\r\nb");
    check("existing_crlf", "a\r\nb", "a\r\nb");
    check("lone_cr", "a\rb", "a\rb");
    check("mixed", "A\nB\r\nC\n\nD\rE\n", "A\r\nB\r\nC\r\n\r\nD\rE\r\n");
    std.io.write("expand exact_size ok\n");
    std.io.write("expand one_byte_short null\n");
    std.io.write("clipboard crlf ok\n");
}
