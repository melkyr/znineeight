const io = @import("std_io.zig");
const p = @import("std_path83.zig");

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn ck(cond: bool, label: []const u8) void {
    if (!cond) @panic(label);
}

fn expectName(label: []const u8, raw: []const u8, want: []const u8) void {
    var out: [260]u8 = undefined;
    const n = p.sanitizeFilename(raw, out[0..]) catch |e| {
        _ = e;
        @panic(label);
    };
    ck(eq(out[0..n], want), label);
    io.write(label);
    io.write("=");
    io.write(out[0..n]);
    io.write("\n");
}

fn expectInvalid(label: []const u8, raw: []const u8) void {
    var out: [260]u8 = undefined;
    _ = p.sanitizeFilename(raw, out[0..]) catch |e| {
        if (e == error.InvalidName) {
            io.write(label);
            io.write("=err:InvalidName\n");
            return;
        }
        @panic(label);
    };
    @panic(label);
}

fn expectTooLong(label: []const u8, raw: []const u8, cap: usize) void {
    var out: [260]u8 = undefined;
    _ = p.sanitizeFilename(raw, out[0..cap]) catch |e| {
        if (e == error.NameTooLong) {
            io.write(label);
            io.write("=err:NameTooLong\n");
            return;
        }
        @panic(label);
    };
    @panic(label);
}

pub fn main() void {
    expectName("plain", "plain.txt", "PLAIN.TXT");
    expectName("slash", "dir/trav.txt", "TRAV.TXT");
    expectName("backslash", "dir\\trav.txt", "TRAV.TXT");
    expectName("drive", "C:\\Windows\\FILE.TXT", "FILE.TXT");
    expectName("drive_rel", "C:FILE.TXT", "FILE.TXT");
    expectName("unc", "\\\\server\\share\\UNC.TXT", "UNC.TXT");
    expectName("mixed_sep", "a/b\\c:D.TXT", "D.TXT");
    expectName("mixed_case", "MiXeD-Case_1.Dat", "MIXED-CA.DAT");
    expectName("long_stem", "longfilename.text", "LONGFILE.TEX");
    expectName("long_ext", "longfilename.extension", "LONGFILE.EXT");
    expectName("dot_stem", "report-2026.final.txt", "REPORT-2.TXT");
    expectName("map_chars", "weird*name?.bin", "WEIRD_NA.BIN");
    expectName("no_ext", "noext", "NOEXT");
    expectName("stem12", "abcdefghijkl.txt", "ABCDEFGH.TXT");
    expectName("ext4", "abcdefgh.1234", "ABCDEFGH.123");
    expectName("stem9", "abcdefghi.123", "ABCDEFGH.123");
    expectName("last_dot", "a.b.c", "A.B.C");
    expectName("multi_accept", "file.tar.gz", "FILE.TAR.GZ");
    expectName("com_multi_accept", "COM10.x.y", "COM10.X.Y");
    expectName("com0", "com0.txt", "COM0.TXT");
    expectName("console", "console.txt", "CONSOLE.TXT");
    expectName("underscore", "_foo-.txt", "_FOO-.TXT");
    expectName("stars", "***.txt", "___.TXT");

    expectInvalid("empty", "");
    expectInvalid("dot", ".");
    expectInvalid("dotdot", "..");
    expectInvalid("traverse", "../..");
    expectInvalid("drive_only", "C:");
    expectInvalid("dir_only", "dir/");
    expectInvalid("res_con", "CON");
    expectInvalid("res_con_ext", "con.txt");
    expectInvalid("res_prn", "PRN.LOG");
    expectInvalid("res_aux", "AUX");
    expectInvalid("res_nul", "NUL.dat");
    expectInvalid("res_com1", "COM1.txt");
    expectInvalid("res_lpt9", "LPT9.foo");
    expectInvalid("res_multi", "NUL.tar.gz");
    expectInvalid("res_trailing", "CON..");
    expectInvalid("res_trailing_space", "CON .txt");
    expectInvalid("res_com_multi", "COM1.x.y");
    expectInvalid("all_dots", "...");

    expectTooLong("too_long", "plain.txt", 8);
    expectTooLong("tiny", "noext", 4);
}
