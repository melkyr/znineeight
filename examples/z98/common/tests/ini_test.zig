// ini_test.zig — native gate for the shared INI line/key helpers.
const std = @import("std");
const ini = @import("../ini.zig");
var g_fail: u32 = 0;
fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) { std.io.write(" 1\n"); } else { std.io.write(" 0\n"); g_fail += 1; }
}
fn eq(a: []const u8, b: []const u8) bool { return a.len == b.len and std.str.eql(a, b); }
fn nextIs(body: []const u8, pos: *usize, want: []const u8) bool {
    if (ini.nextLine(body, pos)) |l| return eq(l, want);
    return false;
}
fn run() void {
    const body = " \r\n# c\n[time]\r\n k = v \n;x\nlast=1";
    var pos: usize = 0;
    ck("line_section", nextIs(body, &pos, "[time]"));
    ck("line_kv", nextIs(body, &pos, "k = v"));
    ck("line_last", nextIs(body, &pos, "last=1"));
    ck("line_end", ini.nextLine(body, &pos) == null);

    if (ini.splitKeyValue(" k = v ")) |kv| {
        ck("kv_key", eq(kv.key, "k"));
        ck("kv_val", eq(kv.value, "v"));
    } else { ck("kv_key", false); ck("kv_val", false); }
    if (ini.splitKeyValue("=v")) |kv| { ck("kv_empty_key", eq(kv.key, "")); ck("kv_empty_val", eq(kv.value, "v")); }
    else { ck("kv_empty_key", false); ck("kv_empty_val", false); }
    if (ini.splitKeyValue("k=")) |kv| { ck("kv_blank_val", eq(kv.value, "")); }
    else { ck("kv_blank_val", false); }
    ck("kv_none", ini.splitKeyValue("noeq") == null);

    if (ini.sectionName("[time]")) |s| { ck("section_name", eq(s, "time")); } else { ck("section_name", false); }
    ck("section_missing", ini.sectionName("[time") == null);
    ck("section_plain", ini.sectionName("time]") == null);

    if (g_fail != 0) { std.io.write("ini_test FAIL\n"); std.os.exit(1); }
    std.io.write("ini_test ok\n");
}
pub fn main() void { run(); }
