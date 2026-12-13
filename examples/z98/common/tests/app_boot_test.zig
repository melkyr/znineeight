// app_boot_test.zig — native gate for the shared boot/path helpers.
const std = @import("std");
const boot = @import("../app_boot.zig");
var g_fail: u32 = 0;
fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) { std.io.write(" 1\n"); } else { std.io.write(" 0\n"); g_fail += 1; }
}
fn eq(a: []const u8, b: []const u8) bool { return a.len == b.len and std.str.eql(a, b); }
fn endsWith(a: []const u8, suffix: []const u8) bool {
    if (suffix.len > a.len) return false;
    return eq(a[a.len - suffix.len ..], suffix);
}
fn run() void {
    var dst: [4]u8 = undefined;
    ck("copy_clamp", boot.copyTo(dst[0..], "abcdef") == 4 and eq(dst[0..], "abcd"));
    ck("copy_short", boot.copyTo(dst[0..], "ab") == 2 and eq(dst[0..2], "ab"));

    var p: [32]u8 = undefined;
    const joined = boot.joinPath("dir", "name", p[0..]) orelse "";
    if (@isWindows()) { ck("join_win", eq(joined, "dir\\name")); } else { ck("join_posix", eq(joined, "dir/name")); }
    const trailing = boot.joinPath("dir/", "name", p[0..]) orelse "";
    if (@isWindows()) { ck("join_trail_win", eq(trailing, "dir/name")); } else { ck("join_trail_posix", eq(trailing, "dir/name")); }
    const empty_dir = boot.joinPath("", "name", p[0..]);
    ck("join_empty_dir", empty_dir != null and eq(empty_dir orelse "", "name"));
    ck("join_overflow", boot.joinPath("longer-dir", "name", p[0..4]) == null);

    ck("dir_none", eq(boot.dirOf("abc"), ""));
    ck("dir_slash", eq(boot.dirOf("/a/b"), "/a"));
    ck("dir_trail", eq(boot.dirOf("a/"), "a"));

    var base: [32]u8 = undefined;
    var scratch: [512]u8 = undefined;
    const mb = boot.moduleBase(base[0..], scratch[0..]);
    if (!@isWindows()) { ck("module_base_posix", eq(mb, ".")); } else { ck("module_base_win", mb.len > 0); }

    var dmp: [32]u8 = undefined; var logb: [32]u8 = undefined;
    var dmp_len: usize = 0; var log_len: usize = 0;
    boot.setCrashPaths(".", dmp[0..], &dmp_len, logb[0..], &log_len);
    ck("crash_dmp", dmp_len > 0);
    ck("crash_log", log_len > 0);
    if (@isWindows()) { ck("crash_dmp_suffix", endsWith(dmp[0..dmp_len], "crash.dmp")); ck("crash_log_suffix", endsWith(logb[0..log_len], "crash.log")); }
    else { ck("crash_dmp_suffix", endsWith(dmp[0..dmp_len], "crash.dmp")); ck("crash_log_suffix", endsWith(logb[0..log_len], "crash.log")); }
    var dmp2: [4]u8 = undefined; var log2: [4]u8 = undefined;
    var dl2: usize = 7; var ll2: usize = 9;
    boot.setCrashPaths("./a-long-directory", dmp2[0..], &dl2, log2[0..], &ll2);
    ck("crash_overflow_keep", dl2 == 7 and ll2 == 9);

    if (g_fail != 0) { std.io.write("app_boot_test FAIL\n"); std.os.exit(1); }
    std.io.write("app_boot_test ok\n");
}
pub fn main() void { run(); }
