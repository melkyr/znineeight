// tofu_pins_test.zig — native gate for the shared TOFU pin store helper.
const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const tofu = @import("../tofu_pins.zig");

const PATH_A: []const u8 = "/tmp/tofu_pins_test_a.ini";
const PATH_B: []const u8 = "/tmp/tofu_pins_test_b.ini";
const BANNER: []const u8 = "# test known_hosts v1\n";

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

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn readRaw(path: []const u8, out: []u8) usize {
    var store: [8192]u8 = undefined;
    var ar = arena_mod.init(store[0..]);
    const bytes = file_mod.readAll(&ar, path) catch return 0;
    if (bytes.len > out.len) return 0;
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) out[i] = bytes[i];
    return bytes.len;
}

fn run() void {
    file_mod.remove(PATH_A) catch {};
    file_mod.remove(PATH_B) catch {};

    var sha: [32]u8 = undefined;
    var i: usize = 0;
    while (i < 32) : (i += 1) sha[i] = @intCast(u8, i);

    var s: tofu.Store = undefined;
    tofu.init(&s);
    ck("init_count", s.count == 0);
    ck("add_first", tofu.add(&s, "pq.test", 1965, sha[0..], 1800000000, 1900000000));
    var find0 = false;
    if (tofu.find(&s, "pq.test", 1965)) |idx| find0 = idx == 0;
    ck("find_first", find0);
    if (tofu.find(&s, "pq.test", 1965)) |idx| {
        const k = &s.entries[idx];
        ck("host_slice", eq(tofu.hostSlice(k), "pq.test"));
        ck("sha_equal", tofu.shaEquals(k, sha[0..]));
        ck("sha_equal_short", !tofu.shaEquals(k, sha[0..31]));
        var wrong: [32]u8 = undefined;
        var j: usize = 0;
        while (j < 32) : (j += 1) wrong[j] = sha[j];
        wrong[17] = 99;
        ck("sha_equal_wrong", !tofu.shaEquals(k, wrong[0..]));
    } else {
        ck("host_slice", false);
        ck("sha_equal", false);
        ck("sha_equal_short", false);
        ck("sha_equal_wrong", false);
    }

    var r: tofu.Store = undefined;
    tofu.init(&r);
    ck("reject_empty_host", !tofu.add(&r, "", 1965, sha[0..], 1, 2));
    var long_host: [256]u8 = undefined;
    var h: usize = 0;
    while (h < 256) : (h += 1) long_host[h] = 'a';
    ck("reject_256_host", !tofu.add(&r, long_host[0..], 1965, sha[0..], 1, 2));
    ck("reject_count", r.count == 0);

    var c: tofu.Store = undefined;
    tofu.init(&c);
    var ok64 = true;
    var n: usize = 0;
    while (n < 64) : (n += 1) {
        if (!tofu.add(&c, "cap.test", @intCast(u16, n + 1), sha[0..], 1, 2)) ok64 = false;
    }
    ck("add_64", ok64 and c.count == 64);
    ck("add_65_reject", !tofu.add(&c, "cap.test", 100, sha[0..], 1, 2));

    ck("save", tofu.save(&s, PATH_A, BANNER));
    var raw: [512]u8 = undefined;
    const rn = readRaw(PATH_A, raw[0..]);
    const want = "# test known_hosts v1\nhost=pq.test port=1965 sha256=000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f first_seen=1800000000 not_after=1900000000\n";
    ck("save_raw", eq(raw[0..rn], want));

    var l: tofu.Store = undefined;
    tofu.load(&l, PATH_A);
    ck("load_count", l.count == 1);
    var load_find0 = false;
    if (tofu.find(&l, "pq.test", 1965)) |idx| load_find0 = idx == 0;
    ck("load_find", load_find0);
    if (tofu.find(&l, "pq.test", 1965)) |idx| {
        const k = &l.entries[idx];
        ck("load_port", k.port == 1965);
        ck("load_sha", tofu.shaEquals(k, sha[0..]));
        ck("load_first_seen", k.first_seen == 1800000000);
        ck("load_not_after", k.not_after == 1900000000);
    } else {
        ck("load_port", false);
        ck("load_sha", false);
        ck("load_first_seen", false);
        ck("load_not_after", false);
    }

    file_mod.writeAll(PATH_B, "host=x port=0 sha256=000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f first_seen=1 not_after=2\n") catch {
        ck("write_malformed", false);
    };
    var m: tofu.Store = undefined;
    tofu.load(&m, PATH_B);
    ck("load_malformed", m.count == 0);

    file_mod.remove(PATH_A) catch {};
    file_mod.remove(PATH_B) catch {};

    if (g_fail != 0) {
        std.io.write("tofu_pins_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("tofu_pins_test ok\n");
}

pub fn main() void {
    run();
}
