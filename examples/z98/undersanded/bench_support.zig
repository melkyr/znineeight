// bench_support.zig - shared helper/parser/hash support for UNDERSANDED's
// production-main windowed --present-bench entry.

const gfx_px = @import("std_gfx_px.zig");
const io = @import("std_io.zig");
const os = @import("std_os.zig");

pub const UNDER_BENCH_HASH_FULL: u32 = 2002445704;
pub const UNDER_BENCH_HASH_TYPING: u32 = 2458497378;
pub const UNDER_BENCH_HASH_CELL_TYPING: u32 = 3727539936;
pub const UNDER_BENCH_HASH_CELL_FULL: u32 = 2197608437;
pub const BENCH_HW_MAX: usize = 128;

var bench_hw_buf: [BENCH_HW_MAX]u8 = undefined;

pub const BenchOpts = struct {
    mode: []const u8,
    scenario: []const u8,
    frames: u32,
    windowed: bool,
    verify: bool,
    presenter: []const u8,
    hardware: []const u8,
};

pub fn benchDie(msg: []const u8) noreturn {
    @stderrWrite(msg.ptr, msg.len);
    @stderrWrite("\n", 1);
    os.exit(2);
    while (true) {}
}

pub fn eqSlice(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

pub fn benchPresenterValid(s: []const u8) bool {
    return eqSlice(s, "auto") or eqSlice(s, "gdi") or eqSlice(s, "glyph") or
        eqSlice(s, "memory") or eqSlice(s, "d3d7");
}

pub fn benchWriteHash(v: u32) void {
    if (v == 0) {
        io.write("0");
        return;
    }
    var tmp: [12]u8 = undefined;
    var n: usize = 0;
    var x: u32 = v;
    while (x > 0) : (x = x / 10) {
        tmp[n] = @intCast(u8, 48 + (x % 10));
        n += 1;
    }
    var out_b: [12]u8 = undefined;
    var i: usize = 0;
    while (i < n) : (i += 1) out_b[i] = tmp[n - 1 - i];
    io.write(out_b[0..n]);
}

pub fn benchNotice(buf: []u8, v: u32) []const u8 {
    buf[0] = 'f';
    buf[1] = '=';
    var tmp: [12]u8 = undefined;
    var n: usize = 0;
    var x: u32 = v;
    if (x == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (x > 0) : (x = x / 10) {
            tmp[n] = @intCast(u8, 48 + (x % 10));
            n += 1;
        }
    }
    var p: usize = 2;
    var i: usize = n;
    while (i > 0) : (i -= 1) {
        buf[p] = tmp[i - 1];
        p += 1;
    }
    return buf[0..p];
}

pub fn benchNoticeDiff(a: []const u8, b: []const u8, cells: *u32, runs: *u32) void {
    var len = a.len;
    if (b.len > len) len = b.len;
    var in_run = false;
    var i: usize = 0;
    while (i < len) : (i += 1) {
        var ca: u8 = ' ';
        var cb: u8 = ' ';
        if (i < a.len) ca = a[i];
        if (i < b.len) cb = b[i];
        if (ca != cb) {
            cells.* += 1;
            if (!in_run) {
                runs.* += 1;
                in_run = true;
            }
        } else {
            in_run = false;
        }
    }
}

pub fn benchSurfaceHash(p: *gfx_px.Gfx) u32 {
    const sf = gfx_px.gfxPxLock(p) catch return 0;
    if (sf.pitch <= 0) {
        gfx_px.gfxPxUnlock(p);
        return 0;
    }
    var h: u32 = 2166136261;
    const row_bytes: usize = @intCast(usize, sf.w) * 2;
    var y: u32 = 0;
    while (y < sf.h) : (y += 1) {
        const base: usize = @intCast(usize, y) * @intCast(usize, sf.pitch);
        var x: usize = 0;
        while (x < row_bytes) : (x += 1) {
            h = (h ^ @intCast(u32, sf.pixels[base + x])) *% 16777619;
        }
    }
    gfx_px.gfxPxUnlock(p);
    return h;
}

pub fn benchParse(argc: i32, argv: [*][*]u8) BenchOpts {
    var opt = BenchOpts{
        .mode = "legacy",
        .scenario = "all",
        .frames = 30,
        .windowed = true,
        .verify = false,
        .presenter = "auto",
        .hardware = "unspecified",
    };
    var headless = false;
    var windowed = false;
    var i: usize = 1;
    while (i < @intCast(usize, argc)) : (i += 1) {
        const a = os.argv(i);
        if (eqSlice(a, "--present-bench")) {
        } else if (eqSlice(a, "--mode")) {
            i += 1;
            if (i >= @intCast(usize, argc)) benchDie("undersanded: --mode requires a value");
            opt.mode = os.argv(i);
        } else if (eqSlice(a, "--scenario")) {
            i += 1;
            if (i >= @intCast(usize, argc)) benchDie("undersanded: --scenario requires a value");
            opt.scenario = os.argv(i);
        } else if (eqSlice(a, "--frames")) {
            i += 1;
            if (i >= @intCast(usize, argc)) benchDie("undersanded: --frames requires a value");
            const pv = parseI32(os.argv(i));
            if (pv <= 0) benchDie("undersanded: --frames must be a positive integer");
            opt.frames = @intCast(u32, pv);
        } else if (eqSlice(a, "--headless")) {
            headless = true;
        } else if (eqSlice(a, "--windowed")) {
            windowed = true;
        } else if (eqSlice(a, "--verify")) {
            opt.verify = true;
        } else if (eqSlice(a, "--presenter")) {
            i += 1;
            if (i >= @intCast(usize, argc)) benchDie("undersanded: --presenter requires a value");
            opt.presenter = os.argv(i);
        } else {
            benchDie("undersanded: unknown bench argument");
        }
    }
    if (headless and windowed) benchDie("undersanded: choose only one of --headless or --windowed");
    if (headless) benchDie("undersanded: --present-bench is windowed-only");
    opt.windowed = true;
    if (os.env("PRESENT_HARDWARE")) |v| {
        if (v.len != 0) {
            var hn: usize = v.len;
            if (hn > bench_hw_buf.len) hn = bench_hw_buf.len;
            var hi: usize = 0;
            while (hi < hn) : (hi += 1) bench_hw_buf[hi] = v[hi];
            opt.hardware = bench_hw_buf[0..hn];
        }
    }
    return opt;
}

fn parseI32(s: []const u8) i32 {
    if (s.len == 0) return -1;
    var v: i64 = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] < '0' or s[i] > '9') return -1;
        v = v * 10 + @intCast(i64, s[i] - '0');
        if (v > 1000000) return -1;
    }
    return @intCast(i32, v);
}
