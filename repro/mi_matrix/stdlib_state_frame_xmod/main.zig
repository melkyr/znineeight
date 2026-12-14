// stdlib_state_frame_xmod — STDLIB std_state text/binary frame helper GREEN
// fixture.
//
// Contract: encodeTextFrame writes the exact `<body>[crc32]\nhash=0x<8 lowercase
// hex>\n` frame; parseTextFrame returns the body and preserves StateError
// taxonomy (ReadFailed for malformed/uppercase hex, CrcMismatch for bad CRC);
// sealBinaryFrame appends the 4-byte little-endian CRC-32 of the body;
// checkBinaryFrame verifies the body CRC at an explicit body length and ignores
// trailing bytes. The std_upload 18-byte state frame keeps its exact layout,
// rollback, and trailing-byte acceptance through the shared helpers.
//
// GREEN (contract): deterministic byte-exact stdout `state frame ok\n` (rc 0).
const state = @import("std_state.zig");
const endian = @import("std_endian.zig");
const up = @import("std_upload.zig");
const io = @import("std_io.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn copyN(dst: []u8, src: []const u8, n: usize) void {
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
}

fn parseReadFailed(bytes: []const u8, what: []const u8) void {
    var b: [64]u8 = undefined;
    copyN(b[0..], bytes, bytes.len);
    var saw = false;
    _ = state.parseTextFrame(b[0..bytes.len]) catch |e| {
        if (e == error.ReadFailed) saw = true;
    };
    ck(saw, what);
}

pub fn main() void {
    const body: []const u8 = "alpha";
    const want_text: []const u8 = "alpha[crc32]\nhash=0xd0e0396a\n";
    var out: [64]u8 = undefined;

    var n: usize = 0;
    if (state.encodeTextFrame(body, out[0..])) |v| {
        n = v;
    } else {
        @panic("encodeTextFrame");
    }
    ck(n == want_text.len, "text frame length");
    ck(eq(out[0..n], want_text), "text frame exact bytes");

    var small_n: usize = 0;
    if (state.encodeTextFrame(body, out[0 .. want_text.len - 1])) |v| {
        small_n = v;
    }
    ck(small_n == 0, "text frame small buffer null");

    const got = state.parseTextFrame(out[0..n]) catch @panic("parseTextFrame");
    ck(eq(got, body), "parse text frame body");

    var no_nl: usize = 0;
    if (state.encodeTextFrame(body, out[0..])) |v| {
        no_nl = v;
    }
    const got_no_nl = state.parseTextFrame(out[0 .. no_nl - 1]) catch @panic("parse no trailing newline");
    ck(eq(got_no_nl, body), "parse text frame no final newline");

    var bad: [64]u8 = undefined;
    copyN(bad[0..], want_text, want_text.len);
    bad[want_text.len - 2] = 'b';
    var crc_bad = false;
    _ = state.parseTextFrame(bad[0..want_text.len]) catch |e| {
        if (e == error.CrcMismatch) crc_bad = true;
    };
    ck(crc_bad, "parse text frame CRC mismatch");

    copyN(bad[0..], want_text, want_text.len);
    bad[body.len + 15] = 'D';
    parseReadFailed(bad[0..want_text.len], "parse text frame uppercase hex");

    copyN(bad[0..], want_text, want_text.len);
    bad[body.len + 7] = 'X';
    parseReadFailed(bad[0..want_text.len], "parse text frame marker");

    copyN(bad[0..], want_text, want_text.len);
    bad[body.len + 8] = 'X';
    parseReadFailed(bad[0..want_text.len], "parse text frame hash prefix");

    parseReadFailed("alpha[crc32]\nhash=0xd0e0396a\nX", "parse text frame trailing byte");
    parseReadFailed("alpha[crc32]\nhash=0xd0e0396", "parse text frame short hash");

    const want_bin = [_]u8{ 0x61, 0x6c, 0x70, 0x68, 0x61, 0x6a, 0x39, 0xe0, 0xd0 };
    var bin_n: usize = 0;
    if (state.sealBinaryFrame(body, out[0..])) |v| {
        bin_n = v;
    } else {
        @panic("sealBinaryFrame");
    }
    ck(bin_n == want_bin.len, "binary frame length");
    var bi: usize = 0;
    while (bi < want_bin.len) : (bi += 1) {
        ck(out[bi] == want_bin[bi], "binary frame bytes");
    }
    ck(state.checkBinaryFrame(out[0..bin_n], body.len), "binary frame check ok");
    ck(!state.checkBinaryFrame(out[0 .. bin_n - 1], body.len), "binary frame check short");
    out[bin_n - 1] = out[bin_n - 1] ^ 0x01;
    ck(!state.checkBinaryFrame(out[0..bin_n], body.len), "binary frame check corrupt");
    ck(!state.checkBinaryFrame(out[0..bin_n], body.len - 1), "binary frame check wrong body len");

    if (state.sealBinaryFrame(body, out[0..bin_n])) |v| {
        bin_n = v;
    } else {
        @panic("sealBinaryFrame exact");
    }
    var trail: [12]u8 = undefined;
    copyN(trail[0..], out[0..bin_n], bin_n);
    trail[bin_n] = 0xAA;
    trail[bin_n + 1] = 0xBB;
    trail[bin_n + 2] = 0xCC;
    ck(state.checkBinaryFrame(trail[0 .. bin_n + 3], body.len), "binary frame check ignores trailing");
    var small_bin: usize = 0;
    if (state.sealBinaryFrame(body, out[0 .. bin_n - 1])) |v| {
        small_bin = v;
    }
    ck(small_bin == 0, "binary frame small buffer null");

    var ust = up.UploadState{
        .version = 1,
        .offset_lo = @intCast(u32, 0x11223344),
        .offset_hi = @intCast(u32, 0x55667788),
        .attempts = 3,
        .next_delay_ms = @intCast(u32, 16017),
    };
    var ubuf: [32]u8 = undefined;
    var un: usize = 0;
    if (up.encodeState(&ust, ubuf[0..])) |v| {
        un = v;
    } else {
        @panic("upload encodeState");
    }
    ck(un == 18, "upload state length");
    ck(endian.getU32LE(ubuf[0..], 1) == @intCast(u32, 0x11223344), "upload offset lo layout");
    ck(endian.getU32LE(ubuf[0..], 5) == @intCast(u32, 0x55667788), "upload offset hi layout");
    ck(ubuf[9] == 3, "upload attempts layout");
    ck(endian.getU32LE(ubuf[0..], 10) == @intCast(u32, 16017), "upload delay layout");
    ck(state.checkBinaryFrame(ubuf[0..un], 14), "upload state CRC frame");

    var utrail: [24]u8 = undefined;
    copyN(utrail[0..], ubuf[0..un], un);
    utrail[18] = 0xAA;
    utrail[19] = 0xBB;
    utrail[20] = 0xCC;
    var dec = up.UploadState{ .version = 0, .offset_lo = 0, .offset_hi = 0, .attempts = 0, .next_delay_ms = 0 };
    up.decodeState(utrail[0 .. un + 3], &dec) catch @panic("upload trailing decode");
    ck(dec.version == 1 and dec.offset_lo == @intCast(u32, 0x11223344) and dec.offset_hi == @intCast(u32, 0x55667788), "upload trailing offsets");
    ck(dec.attempts == 3 and dec.next_delay_ms == @intCast(u32, 16017), "upload trailing fields");

    var short_bad = false;
    up.decodeState(ubuf[0 .. un - 1], &dec) catch |e| {
        if (e == error.BadState) short_bad = true;
    };
    ck(short_bad, "upload short state BadState");

    ubuf[2] = ubuf[2] ^ 0xFF;
    var rollback = up.UploadState{ .version = 1, .offset_lo = 7, .offset_hi = 8, .attempts = 9, .next_delay_ms = 10 };
    var crc_bad_state = false;
    up.decodeState(ubuf[0..un], &rollback) catch |e| {
        if (e == error.BadState) crc_bad_state = true;
    };
    ck(crc_bad_state, "upload state corrupt BadState");
    ck(rollback.offset_lo == 7 and rollback.offset_hi == 8 and rollback.attempts == 9 and rollback.next_delay_ms == 10, "upload state rollback");

    if (g_fail == 0) {
        io.write("state frame ok\n");
    } else {
        io.write("state frame FAIL\n");
    }
}
