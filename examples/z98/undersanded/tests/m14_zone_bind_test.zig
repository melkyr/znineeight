// m14_zone_bind_test.zig — UNDERSANDED M14 zone→background binding driver.
//
// Decodes each expected background `.ZSP` directly with the one runtime
// decoder and compares its index-pixel FNV-1a checksum with the sprite that
// `assets.ensureBackgroundZone(zone)` returns. This pins dock/default→bg_a,
// Z1→bg_a, Z2→bg_b, Z3→bg_c, Z4..Z8→bg_z4..bg_z8 and boss(D)→bg_d, and walks
// the full ladder through the single resident background buffer.
//
// Build/run (repo root):
//   "$ZIG" -fsafe -W -osl --output-dir "$OUT" \
//       examples/z98/undersanded/tests/m14_zone_bind_test.zig
//   sh "$OUT/build_target.sh" linux "$OUT/m14_zone_bind_test"
//   "$OUT/m14_zone_bind_test"

const io = @import("std_io");
const os = @import("std_os");
const arena_mod = @import("std_arena");
const file_mod = @import("std_file");
const assets = @import("../assets.zig");
const paths = @import("../paths.zig");
const zsp = @import("../zsp.zig");

const ASSETS_DIR = "examples/z98/undersanded/assets";
const BG_OUT_DIR = "examples/z98/undersanded/assets/out";
const MAX_FILE: usize = 64 * 1024;
const MAX_PIX: usize = 640 * 300;

var fails: usize = 0;
var file_buf: [MAX_FILE]u8 = undefined;
var pix_buf: [MAX_PIX]u8 = undefined;
var lut_buf: [256]u16 = undefined;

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

fn fnv(data: []const u8) u32 {
    var h: u32 = 2166136261;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        h = (h ^ @intCast(u32, data[i])) *% 16777619;
    }
    return h;
}

fn buildFileName(name: []const u8, out: []u8) ?[]const u8 {
    if (name.len + 4 > out.len) return null;
    var i: usize = 0;
    while (i < name.len) : (i += 1) out[i] = name[i];
    out[name.len] = '.';
    out[name.len + 1] = 'z';
    out[name.len + 2] = 's';
    out[name.len + 3] = 'p';
    return out[0 .. name.len + 4];
}

fn expectedHash(name: []const u8) ?u32 {
    var name_buf: [24]u8 = undefined;
    const file_name = buildFileName(name, name_buf[0..]) orelse return null;
    var path_buf: [512]u8 = undefined;
    const path = paths.join(BG_OUT_DIR, file_name, path_buf[0..]) orelse return null;
    var arena = arena_mod.init(file_buf[0..]);
    const data = file_mod.readAll(&arena, path) catch return null;
    var sprite: zsp.Sprite = undefined;
    var pix_len: i32 = 0;
    if (!zsp.zspDecode(data, &sprite, &lut_buf, pix_buf[0..], &pix_len)) return null;
    const total32: u32 = sprite.w * sprite.h;
    if (pix_len != @intCast(i32, total32)) return null;
    return fnv(pix_buf[0..@intCast(usize, total32)]);
}

fn spriteHash(sprite: *const zsp.Sprite) u32 {
    const total: usize = @intCast(usize, sprite.w) * @intCast(usize, sprite.h);
    return fnv(sprite.idx[0..total]);
}

fn bindOne(label: []const u8, zone: i32, name: []const u8,
    resident: *[*]const u8) bool {
    const want = expectedHash(name) orelse {
        report(label, false);
        return false;
    };
    const got = assets.ensureBackgroundZone(zone) orelse {
        report(label, false);
        return false;
    };
    if (got.idx != resident.*) {
        report(label, false);
        return false;
    }
    const ok = spriteHash(got) == want;
    report(label, ok);
    return ok;
}

fn run() bool {
    if (!assets.load(ASSETS_DIR)) {
        report("assets_load_for_zone_bind", false);
        return false;
    }
    report("assets_load_for_zone_bind", true);

    const first = assets.ensureBackgroundZone(0) orelse {
        report("zone_bind_z1_bg_a", false);
        return false;
    };
    const first_hash = spriteHash(first);
    var resident: [*]const u8 = first.idx;

    var all = true;
    all = bindOne("zone_bind_dock_default_bg_a", 99, "bg_a", &resident) and all;
    all = bindOne("zone_bind_z1_bg_a", 0, "bg_a", &resident) and all;
    all = bindOne("zone_bind_z2_bg_b", 1, "bg_b", &resident) and all;
    all = bindOne("zone_bind_z3_bg_c", 2, "bg_c", &resident) and all;
    all = bindOne("zone_bind_z4_bg_z4", 3, "bg_z4", &resident) and all;
    all = bindOne("zone_bind_z5_bg_z5", 4, "bg_z5", &resident) and all;
    all = bindOne("zone_bind_z6_bg_z6", 5, "bg_z6", &resident) and all;
    all = bindOne("zone_bind_z7_bg_z7", 6, "bg_z7", &resident) and all;
    all = bindOne("zone_bind_z8_bg_z8", 7, "bg_z8", &resident) and all;
    all = bindOne("zone_bind_boss_bg_d", 8, "bg_d", &resident) and all;

    const back = assets.ensureBackgroundZone(0) orelse {
        report("zone_bind_one_resident_returns_z1", false);
        return false;
    };
    const back_ok = back.idx == resident and spriteHash(back) == first_hash;
    report("zone_bind_one_resident_returns_z1", back_ok);
    return all and back_ok;
}

pub fn main() void {
    if (!run() or fails != 0) os.exit(1);
    io.write("m14_zone_bind_test PASS\n");
}
