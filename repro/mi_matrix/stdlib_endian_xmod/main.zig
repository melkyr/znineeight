// stdlib_endian_xmod — STDLIB std_endian shared byte-order/hex helper GREEN
// fixture.
//
// Contract: getU{16,32,64}{LE,BE} and putU{16,32,64}{LE,BE} read/write exact
// little/big-endian byte order at a caller-validated offset; eqBytes compares
// exact byte equality; hex8 writes 8 lowercase hex digits; parseHex8 accepts
// only exactly 8 lowercase [0-9a-f] digits and rejects uppercase/malformed or
// wrong-length input.
//
// GREEN (contract): deterministic byte-exact stdout `endian ok\n` (RUNRC=0).
const endian = @import("std_endian.zig");
const io = @import("std_io.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn expectHex(s: []const u8, want: u32) void {
    if (endian.parseHex8(s)) |v| {
        ck(v == want, "parseHex8 value");
    } else {
        @panic("parseHex8 expected ok");
    }
}

fn expectHexBad(s: []const u8) void {
    if (endian.parseHex8(s)) |v| {
        ck(v == v, "parseHex8 rejected");
        @panic("parseHex8 expected null");
    }
}

pub fn main() void {
    var buf: [32]u8 = undefined;

    endian.putU16LE(buf[0..], 1, @intCast(u16, 0x1234));
    ck(buf[1] == 0x34 and buf[2] == 0x12, "u16 LE bytes");
    ck(endian.getU16LE(buf[0..], 1) == @intCast(u16, 0x1234), "u16 LE read");

    endian.putU16BE(buf[0..], 3, @intCast(u16, 0x1234));
    ck(buf[3] == 0x12 and buf[4] == 0x34, "u16 BE bytes");
    ck(endian.getU16BE(buf[0..], 3) == @intCast(u16, 0x1234), "u16 BE read");

    endian.putU32LE(buf[0..], 5, @intCast(u32, 0x12345678));
    ck(buf[5] == 0x78 and buf[6] == 0x56 and buf[7] == 0x34 and buf[8] == 0x12, "u32 LE bytes");
    ck(endian.getU32LE(buf[0..], 5) == @intCast(u32, 0x12345678), "u32 LE read");

    endian.putU32BE(buf[0..], 9, @intCast(u32, 0x12345678));
    ck(buf[9] == 0x12 and buf[10] == 0x34 and buf[11] == 0x56 and buf[12] == 0x78, "u32 BE bytes");
    ck(endian.getU32BE(buf[0..], 9) == @intCast(u32, 0x12345678), "u32 BE read");

    endian.putU64LE(buf[0..], 13, @intCast(u64, 0x0102030405060708));
    ck(buf[13] == 0x08 and buf[14] == 0x07 and buf[15] == 0x06 and buf[16] == 0x05 and
        buf[17] == 0x04 and buf[18] == 0x03 and buf[19] == 0x02 and buf[20] == 0x01, "u64 LE bytes");
    ck(endian.getU64LE(buf[0..], 13) == @intCast(u64, 0x0102030405060708), "u64 LE read");

    endian.putU64BE(buf[0..], 21, @intCast(u64, 0x0102030405060708));
    ck(buf[21] == 0x01 and buf[22] == 0x02 and buf[23] == 0x03 and buf[24] == 0x04 and
        buf[25] == 0x05 and buf[26] == 0x06 and buf[27] == 0x07 and buf[28] == 0x08, "u64 BE bytes");
    ck(endian.getU64BE(buf[0..], 21) == @intCast(u64, 0x0102030405060708), "u64 BE read");

    ck(endian.eqBytes("abc", "abc"), "eqBytes equal");
    ck(!endian.eqBytes("abc", "abd"), "eqBytes differ byte");
    ck(!endian.eqBytes("abc", "ab"), "eqBytes differ len");

    var h: [8]u8 = undefined;
    endian.hex8(h[0..], @intCast(u32, 0x0a1b2c3d));
    ck(endian.eqBytes(h[0..], "0a1b2c3d"), "hex8 lowercase");
    endian.hex8(h[0..], @intCast(u32, 0xffffffff));
    ck(endian.eqBytes(h[0..], "ffffffff"), "hex8 max");
    endian.hex8(h[0..], @intCast(u32, 0));
    ck(endian.eqBytes(h[0..], "00000000"), "hex8 zero");

    expectHex("0a1b2c3d", @intCast(u32, 0x0a1b2c3d));
    expectHex("ffffffff", @intCast(u32, 0xffffffff));
    expectHex("00000000", @intCast(u32, 0));
    expectHexBad("D0E0396A");
    expectHexBad("d0e0396A");
    expectHexBad("g0000000");
    expectHexBad("1234567");
    expectHexBad("123456789");
    expectHexBad("");

    if (g_fail == 0) {
        io.write("endian ok\n");
    } else {
        io.write("endian FAIL\n");
    }
}
