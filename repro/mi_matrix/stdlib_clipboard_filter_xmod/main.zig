// stdlib_clipboard_filter_xmod — pure clipboard ANSI filter/cap GREEN fixture.
//
// Covers std_shell_clip.filterText and std_shell_clip.MAX_CLIP:
//   - bytes 32-126 pass through unchanged;
//   - TAB (9), LF (10), CR (13) are retained;
//   - every other byte is dropped and counted through `dropped`;
//   - output is capped at MAX_CLIP (32768) bytes;
//   - empty input yields zero output and zero dropped.
//
// std_shell_clip is target-neutral (no Windows/PAL imports), so this fixture
// runs on Linux. The Windows/Wine getter fixture is win_m4c_clipboard_xmod.

const std = @import("std");
const clip = @import("std_shell_clip.zig");
const io = @import("std_io.zig");

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

pub fn main() void {
    ck(clip.MAX_CLIP == 32768, "MAX_CLIP must be 32768");

    // ANSI printable pass-through.
    const ansi = "Hello, world! ~!@#$%^&*()_+[]{};:'\",.<>/?\\|";
    var out1: [256]u8 = undefined;
    var dropped1: usize = 0;
    const n1 = clip.filterText(ansi, out1[0..], &dropped1);
    ck(n1 == ansi.len, "ansi length");
    ck(dropped1 == 0, "ansi dropped");
    ck(eqBytes(out1[0..n1], ansi), "ansi bytes");
    io.write("ansi pass-through ok\n");

    // CR/LF/TAB retained alongside printable bytes.
    var crlf: [6]u8 = undefined;
    crlf[0] = 'a';
    crlf[1] = 9;
    crlf[2] = 'b';
    crlf[3] = 13;
    crlf[4] = 10;
    crlf[5] = 'c';
    var want_crlf: [6]u8 = undefined;
    want_crlf[0] = 'a';
    want_crlf[1] = 9;
    want_crlf[2] = 'b';
    want_crlf[3] = 13;
    want_crlf[4] = 10;
    want_crlf[5] = 'c';
    var out2: [16]u8 = undefined;
    var dropped2: usize = 0;
    const n2 = clip.filterText(crlf[0..], out2[0..], &dropped2);
    ck(n2 == 6, "crlf tab length");
    ck(dropped2 == 0, "crlf tab dropped");
    ck(eqBytes(out2[0..n2], want_crlf[0..]), "crlf tab bytes");
    io.write("crlf tab retained ok\n");

    // Control and non-ANSI bytes are dropped and counted.
    var ctrl: [19]u8 = undefined;
    ctrl[0] = 'A';
    ctrl[1] = 0;
    ctrl[2] = 'B';
    ctrl[3] = 1;
    ctrl[4] = 'C';
    ctrl[5] = 7;
    ctrl[6] = 'D';
    ctrl[7] = 11;
    ctrl[8] = 'E';
    ctrl[9] = 12;
    ctrl[10] = 'F';
    ctrl[11] = 31;
    ctrl[12] = 'G';
    ctrl[13] = 127;
    ctrl[14] = 'H';
    ctrl[15] = 128;
    ctrl[16] = 'I';
    ctrl[17] = 255;
    ctrl[18] = 'J';
    const want_ctrl = "ABCDEFGHIJ";
    var out3: [32]u8 = undefined;
    var dropped3: usize = 0;
    const n3 = clip.filterText(ctrl[0..], out3[0..], &dropped3);
    ck(n3 == 10, "control length");
    ck(dropped3 == 9, "control dropped count");
    ck(eqBytes(out3[0..n3], want_ctrl), "control bytes");
    io.write("control dropped ok\n");

    // Output is capped at MAX_CLIP even with a larger source and buffer.
    var big_src: [40000]u8 = undefined;
    var bi: usize = 0;
    while (bi < big_src.len) : (bi += 1) big_src[bi] = 'A';
    var big_out: [40000]u8 = undefined;
    bi = 0;
    while (bi < big_out.len) : (bi += 1) big_out[bi] = 'z';
    var dropped4: usize = 0;
    const n4 = clip.filterText(big_src[0..], big_out[0..], &dropped4);
    ck(n4 == 32768, "cap length");
    ck(dropped4 == 0, "cap dropped");
    ck(big_out[0] == 'A', "cap first");
    ck(big_out[32767] == 'A', "cap last");
    ck(big_out[32768] == 'z', "cap did not write past MAX_CLIP");
    io.write("cap ok\n");

    // Empty input.
    var empty: [1]u8 = undefined;
    var out5: [8]u8 = undefined;
    var dropped5: usize = 0;
    const n5 = clip.filterText(empty[0..0], out5[0..], &dropped5);
    ck(n5 == 0, "empty length");
    ck(dropped5 == 0, "empty dropped");
    io.write("empty ok\n");

    io.write("clipboard filter ok\n");
}
