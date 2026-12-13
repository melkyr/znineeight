// cli_test.zig — native gate for the shared CLI primitives.
const std = @import("std");
const cli = @import("../cli.zig");
var g_fail: u32 = 0;
fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) { std.io.write(" 1\n"); } else { std.io.write(" 0\n"); g_fail += 1; }
}
fn u32Is(s: []const u8, want: u32) bool {
    if (cli.parseU32(s)) |v| return v == want;
    return false;
}
fn run(argv: [*][*]u8) void {
    ck("eq_same", cli.eq("abc", "abc"));
    ck("eq_diff", !cli.eq("abc", "abd"));
    ck("eq_len", !cli.eq("abc", "ab"));
    ck("arg1", cli.eq(cli.argAt(argv, 1), "alpha"));
    ck("arg2", cli.eq(cli.argAt(argv, 2), "beta"));
    ck("u32_zero", u32Is("0", 0));
    ck("u32_max", u32Is("4294967295", 4294967295));
    ck("u32_over", cli.parseU32("4294967296") == null);
    ck("u32_plus", cli.parseU32("+1") == null);
    ck("u32_space", cli.parseU32(" 1") == null);
    ck("u32_empty", cli.parseU32("") == null);
    if (g_fail != 0) { std.io.write("cli_test FAIL\n"); std.os.exit(1); }
    std.io.write("cli_test ok\n");
}
pub fn main(argc: i32, argv: [*][*]u8) void { _ = argc; run(argv); }
