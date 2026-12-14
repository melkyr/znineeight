// file_read_test.zig — native gate for the shared fixed-buffer file reader.
const std = @import("std");
const file_mod = @import("std_file.zig");
const fr = @import("../file_read.zig");

const FIVE_PATH: []const u8 = "/tmp/file_read_a.txt";
const THREE_PATH: []const u8 = "/tmp/file_read_b.txt";
const MISSING_PATH: []const u8 = "/tmp/file_read_missing_29b.txt";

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
    file_mod.writeAll(FIVE_PATH, "abcde") catch {
        std.io.write("file_read_test FAIL create\n");
        std.os.exit(1);
    };
    file_mod.writeAll(THREE_PATH, "xyz") catch {
        std.io.write("file_read_test FAIL create\n");
        std.os.exit(1);
    };

    var four: [4]u8 = undefined;
    const whole = fr.readWhole(FIVE_PATH, four[0..]);
    ck("read_whole_trunc", whole == 4);
    ck("read_whole_bytes", four[0] == 'a' and four[1] == 'b' and four[2] == 'c' and four[3] == 'd');

    var eight: [8]u8 = undefined;
    var exact_len: usize = 999;
    const exact_code = fr.readExact(THREE_PATH, eight[0..], &exact_len);
    ck("read_exact_code", exact_code == 0);
    ck("read_exact_len", exact_len == 3);
    ck("read_exact_bytes", eight[0] == 'x' and eight[1] == 'y' and eight[2] == 'z');

    var four2: [4]u8 = undefined;
    var over_len: usize = 0;
    const over_code = fr.readExact(FIVE_PATH, four2[0..], &over_len);
    ck("read_exact_over_code", over_code == 2);
    ck("read_exact_over_len", over_len == 4);
    ck("read_exact_over_bytes", four2[0] == 'a' and four2[1] == 'b' and four2[2] == 'c' and four2[3] == 'd');

    var miss_buf: [8]u8 = undefined;
    var miss_len: usize = 0;
    const miss_code = fr.readExact(MISSING_PATH, miss_buf[0..], &miss_len);
    ck("read_exact_missing", miss_code == 1);

    if (g_fail != 0) {
        std.io.write("file_read_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("file_read_test ok\n");
}

pub fn main() void {
    run();
}
