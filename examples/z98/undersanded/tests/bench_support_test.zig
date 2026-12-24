// bench_support_test.zig — native source gate for PRESENT_HARDWARE benchmark
// env lifetime: benchParse must copy the env slice into stable bounded
// storage instead of retaining the shared PAL env buffer pointer.

const io = @import("std_io");
const os = @import("std_os");
const arena_mod = @import("std_arena");
const file_mod = @import("std_file");

var arena_buf: [64 * 1024]u8 = undefined;
var arena: arena_mod.Arena = undefined;
var fails: usize = 0;

fn report(name: []const u8, ok: bool) void {
    if (ok) {
        io.write("ok - ");
    } else {
        io.write("FAIL - ");
        fails += 1;
    }
    io.write(name);
    io.write("\n");
}

fn eqSlice(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn contains(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > hay.len) return false;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        if (eqSlice(hay[i .. i + needle.len], needle)) return true;
    }
    return false;
}

fn readSrc(path: []const u8) ?[]const u8 {
    arena = arena_mod.init(arena_buf[0..]);
    const data = file_mod.readAll(&arena, path) catch return null;
    return data;
}

pub fn main() void {
    const src = readSrc("examples/z98/undersanded/bench_support.zig") orelse {
        report("bench_support_source_read", false);
        io.write("bench_support_test FAIL\n");
        os.exit(1);
        return;
    };

    report("hardware_bound_defined",
        contains(src, "pub const BENCH_HW_MAX: usize = 128;"));
    report("hardware_stable_buffer",
        contains(src, "var bench_hw_buf: [BENCH_HW_MAX]u8 = undefined;"));
    report("hardware_copy_clamped",
        contains(src, "if (hn > bench_hw_buf.len) hn = bench_hw_buf.len;"));
    report("hardware_copy_to_stable_buffer",
        contains(src, "bench_hw_buf[hi] = v[hi];"));
    report("hardware_slice_uses_stable_buffer",
        contains(src, "opt.hardware = bench_hw_buf[0..hn];"));
    report("hardware_not_env_alias",
        !contains(src, "opt.hardware = v;"));
    report("hardware_default_unspecified",
        contains(src, ".hardware = \"unspecified\","));

    if (fails != 0) {
        io.write("bench_support_test FAIL\n");
        os.exit(1);
        return;
    }
    io.write("bench_support_test PASS\n");
}
