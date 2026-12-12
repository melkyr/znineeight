// stdlib_rootca_store_xmod — STDLIB std_rootca (M1 spec §8.5) GREEN fixture.
//
// Contract: bundle() is the shipped Z98CA100 trust-store byte array
// (examples/z98/demo/tls_demo/ca_store.bin, 55,710 bytes, 118 anchors);
// anchorCount() reports 118; loadStore() wraps std_x509.trustStoreLoad over
// that bundle into a caller-owned arena; timeGate is the inclusive
// 2026-01-01T00:00:00Z..2038-01-19T03:14:07Z window (1767225600..2147483647).
//
// The 512 KiB arena covers the 118 copied TrustAnchor records plus every
// copied subject/SPKI DER slice. Every shipped anchor must be valid at
// 1767225600. The fixture owns the timeGate boundaries; stdlib_x509_verify_xmod
// owns certificate not-before/not-after validity.
//
// GREEN (contract): deterministic byte-exact stdout (RUNRC=0):
// bundle 55710
// magic Z98CA100
// anchors 118
// store 118
// valid2026 118
// crc 8e6f85fc
// gate 1767225600 1
// gate 1767225599 0
// gate 2147483647 1
// gate 2147483648 0
// rootca ok
const std = @import("std");
const rootca = @import("std_rootca.zig");
const x509 = @import("std_x509.zig");
const crypto = @import("std_crypto.zig");
const arena_mod = @import("std_arena.zig");

const NOW_2026: i64 = 1767225600;
const CRC_WANT: u32 = 0x8e6f85fc;

var g_store_buf: [524288]u8 = undefined;
var g_store_arena = arena_mod.init(g_store_buf[0..]);
var g_store: x509.TrustStore = undefined;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn writeUnsigned(v: u64) void {
    if (v == 0) {
        std.io.writeByte('0');
        return;
    }
    var buf: [20]u8 = undefined;
    var n: usize = 0;
    var x = v;
    while (x > 0) {
        buf[n] = '0' + @intCast(u8, x % 10);
        n += 1;
        x = x / 10;
    }
    while (n > 0) {
        n -= 1;
        std.io.writeByte(buf[n]);
    }
}

fn writeHex32(v: u32) void {
    const digits: []const u8 = "0123456789abcdef";
    var shift: u32 = 32;
    while (shift > 0) {
        shift -= 4;
        const nib: u32 = (v >> @intCast(u5, shift)) & 0xf;
        std.io.writeByte(digits[@intCast(usize, nib)]);
    }
}

fn writeBit(v: bool) void {
    if (v) {
        std.io.writeByte('1');
    } else {
        std.io.writeByte('0');
    }
}

fn writeGate(unix: i64, want: bool) void {
    std.io.write("gate ");
    writeUnsigned(@intCast(u64, unix));
    std.io.writeByte(' ');
    const got = rootca.timeGate(unix);
    ck(got == want, "timeGate boundary");
    writeBit(got);
    std.io.writeByte('\n');
}

pub fn main() void {
    const b = rootca.bundle();
    ck(b.len == 55710, "bundle len");
    ck(b[0] == 'Z' and b[1] == '9' and b[2] == '8' and b[3] == 'C' and
        b[4] == 'A' and b[5] == '1' and b[6] == '0' and b[7] == '0', "bundle magic");
    ck(rootca.anchorCount() == 118, "anchorCount");

    rootca.loadStore(&g_store_arena, &g_store) catch @panic("loadStore");
    ck(g_store.anchors.len == 118, "store anchors");

    var valid: u32 = 0;
    var i: usize = 0;
    while (i < g_store.anchors.len) : (i += 1) {
        const a = g_store.anchors[i];
        if (a.not_before <= NOW_2026 and NOW_2026 < a.not_after) {
            valid += 1;
        }
    }
    ck(valid == 118, "all anchors valid at 2026");

    const crc = crypto.crc32(b);
    ck(crc == CRC_WANT, "bundle crc");

    std.io.write("bundle ");
    writeUnsigned(@intCast(u64, b.len));
    std.io.writeByte('\n');
    std.io.write("magic ");
    var j: usize = 0;
    while (j < 8) : (j += 1) {
        std.io.writeByte(b[j]);
    }
    std.io.writeByte('\n');
    std.io.write("anchors ");
    writeUnsigned(@intCast(u64, rootca.anchorCount()));
    std.io.writeByte('\n');
    std.io.write("store ");
    writeUnsigned(@intCast(u64, g_store.anchors.len));
    std.io.writeByte('\n');
    std.io.write("valid2026 ");
    writeUnsigned(@intCast(u64, valid));
    std.io.writeByte('\n');
    std.io.write("crc ");
    writeHex32(crc);
    std.io.writeByte('\n');

    writeGate(NOW_2026, true);
    writeGate(1767225599, false);
    writeGate(2147483647, true);
    writeGate(2147483648, false);

    std.io.write("rootca ok\n");
}
