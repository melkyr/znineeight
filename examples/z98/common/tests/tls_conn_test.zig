// tls_conn_test.zig — native gate for shared raw TLS connector constants.
const std = @import("std");
const tls_conn = @import("../tls_conn.zig");

var g_fail: u32 = 0;

fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) {
        std.io.write(" 1\n");
    } else {
        std.io.write(" 0\n");
        g_fail += 1;
    }
}

fn run() void {
    ck("connect_timeout", tls_conn.CONNECT_TIMEOUT_MS == 15000);
    ck("io_timeout", tls_conn.IO_TIMEOUT_MS == 15000);
    ck("derive_seed", tls_conn.deriveSeed(0x1122334455667788, 0x0102030405060708, 9) == 0x1020304050607089);
    ck("derive_seed_zero", tls_conn.deriveSeed(0, 0, 0) == 0);
    if (g_fail != 0) {
        std.io.write("tls_conn_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("tls_conn_test ok\n");
}

pub fn main() void {
    run();
}
