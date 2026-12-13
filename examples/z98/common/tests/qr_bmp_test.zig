// qr_bmp_test.zig — native gate for the shared QR/BMP writer.
const std = @import("std");
const qr_bmp = @import("../qr_bmp.zig");
const qr = @import("std_qr.zig");
const file_mod = @import("std_file.zig");
const arena_mod = @import("std_arena.zig");

var g_buf: [262144]u8 = undefined;
var g_fail: u32 = 0;
fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) { std.io.write(" 1\n"); } else { std.io.write(" 0\n"); g_fail += 1; }
}
fn rd(a: *arena_mod.Arena, path: []const u8) []const u8 { return file_mod.readAll(a, path) catch return ""; }
fn u16le(b: []const u8, o: usize) usize { return @intCast(usize, b[o]) | (@intCast(usize, b[o + 1]) << @intCast(u6, 8)); }
fn u32le(b: []const u8, o: usize) usize { return u16le(b, o) | (u16le(b, o + 2) << @intCast(u6, 16)); }
fn bit(b: []const u8, off: usize, x: usize, y: usize, stride: usize) bool {
    const mask: u32 = @intCast(u32, 1) << @intCast(u32, 7 - (x & 7));
    return (b[off + (y * stride) + (x >> 3)] & @intCast(u8, mask)) != 0;
}

fn run() void {
    var a = arena_mod.init(g_buf[0..]);
    var q: qr.QrCode = undefined;
    qr.encodeBytes("HELLO", &q) catch { ck("hello_encode", false); return; };
    ck("write_qr", qr_bmp.writeQr(&a, "/tmp/qr_bmp_hello.bmp", &q));
    const kb = rd(&a, "/tmp/qr_bmp_hello.bmp");
    ck("qr_len", kb.len >= 62);
    ck("qr_magic", kb[0] == 'B' and kb[1] == 'M');
    ck("qr_size", u32le(kb, 2) == kb.len);
    ck("qr_off", u32le(kb, 10) == 62);
    const w = u32le(kb, 18); const h = u32le(kb, 22);
    ck("qr_square", w == h and w == (@intCast(usize, q.size) + 8) * 4);
    ck("qr_hdr", u32le(kb, 14) == 40 and u16le(kb, 26) == 1 and u16le(kb, 28) == 1 and u32le(kb, 30) == 0);
    const stride = ((w + 31) / 32) * 4;
    ck("qr_image", u32le(kb, 34) == stride * h and kb.len == 62 + stride * h);
    ck("qr_palette", kb[54] == 0 and kb[55] == 0 and kb[56] == 0 and kb[57] == 0 and kb[58] == 255 and kb[59] == 255 and kb[60] == 255 and kb[61] == 0);
    ck("qr_quiet", bit(kb, 62, 0, 0, stride) and bit(kb, 62, w - 1, h - 1, stride));
    ck("qr_first_dark", !bit(kb, 62, 16, h - 1 - 16, stride)); // first QR module at top-down (16,16); bit() rows are bottom-up
    if (qr_bmp.writeQrSized(&a, "/tmp/qr_bmp_sized.bmp", &q)) |n| {
        ck("qr_sized", n == @intCast(i64, kb.len));
    } else {
        ck("qr_sized", false);
    }

    const url = "https://example.com/z98";
    ck("write_url", qr_bmp.writeUrl(&a, "/tmp/qr_bmp_url.bmp", url, 256));
    const ub = rd(&a, "/tmp/qr_bmp_url.bmp");
    const uw = 8 * url.len + 8; const uh = 16; const ustride = ((uw + 31) / 32) * 4;
    ck("url_size", ub.len == 62 + ustride * uh and u32le(ub, 18) == uw and u32le(ub, 22) == uh);
    ck("url_margins", bit(ub, 62, 0, 0, ustride) and bit(ub, 62, uw - 1, uh - 1, ustride));
    ck("url_empty", !qr_bmp.writeUrl(&a, "/tmp/qr_bmp_empty.bmp", "", 256));

    var long: [300]u8 = undefined;
    var i: usize = 0;
    while (i < long.len) : (i += 1) { long[i] = 'a'; }
    ck("url_cap_reject", !qr_bmp.writeUrl(&a, "/tmp/qr_bmp_cap.bmp", long[0..], 256));
    ck("url_cap_512", qr_bmp.writeUrl(&a, "/tmp/qr_bmp_cap.bmp", long[0..], 512));
    ck("qr_or_url_short", qr_bmp.writeQrOrUrl(&a, "/tmp/qr_bmp_oru.bmp", "HELLO", 256));
    const ob = rd(&a, "/tmp/qr_bmp_oru.bmp");
    ck("oru_qr_shape", u32le(ob, 18) == u32le(ob, 22));
    ck("qr_or_url_long", qr_bmp.writeQrOrUrl(&a, "/tmp/qr_bmp_orl.bmp", long[0..], 512));
    const lb = rd(&a, "/tmp/qr_bmp_orl.bmp");
    ck("orl_text_shape", u32le(lb, 22) == 16);

    if (g_fail != 0) { std.io.write("qr_bmp_test FAIL\n"); std.os.exit(1); }
    std.io.write("qr_bmp_test ok\n");
}
pub fn main() void { run(); }
