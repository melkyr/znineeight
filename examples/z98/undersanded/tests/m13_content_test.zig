// m13_content_test.zig — native Linux pins for the M13 T2-T4 roster (spec
// §21, §25.2/§25.6/§25.10) against the binding authoring ledger.
//
// Build/run (repo root):
//   "$ZIG" -fsafe -W -osl --output-dir "$OUT" \
//       examples/z98/undersanded/tests/m13_content_test.zig
//   sh "$OUT/build_target.sh" linux "$OUT/m13_content_test"
//   "$OUT/m13_content_test"
// Prints `ok - <case>` / `FAIL - <case>`; non-zero exit on any failure.

const io = @import("std_io");
const os = @import("std_os");
const arena_mod = @import("std_arena");
const def = @import("../def.zig");
const behavior = @import("../behavior.zig");
const creatures = @import("../creatures_t1.zig");
const data = @import("../data.zig");

const DATA_PATH = "examples/z98/undersanded/data.z98";

var fails: usize = 0;
var arena_buf: [256 * 1024]u8 = undefined;

fn bytesEq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn textFind(t: *const def.Tables, key: []const u8) ?[]const u8 {
    var i: usize = 0;
    while (i < @intCast(usize, t.text_count)) : (i += 1) {
        if (bytesEq(t.text_key[i], key)) return t.text_val[i];
    }
    return null;
}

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

const D = def.DropLine;

fn dl(part: i32, count: i32) D {
    return D{ .part = part, .count = count };
}

const Z = D{ .part = 0, .count = 0 };

const FIRST_NEW: i32 = 19;
const NEW_COUNT: i32 = 33;
const TOTAL_DEFS: i32 = 52;
const TOTAL_RULES: i32 = 52;
const SHIPPED_RULES: i32 = 7;
const AUTHORED_RULES: i32 = 45;

const Row = struct {
    id: i32,
    name: []const u8,
    family: i32,
    role: i32,
    zone: u32,
    phase: u32,
    hp: i32,
    res: i32,
    spd: i32,
    atk: i32,
    sub: i32,
    sale: i32,
    rs: i32,
    rk: i32,
    ro: i32,
    ctr: i32,
    rstart: i32,
    rcount: i32,
    thrash: i32,
    despair: i32,
    armor: i32,
    flags: u32,
    resist: i32,
    blind: i32,
    dis_stat: i32,
    dis_th: i32,
    dis_dmg: i32,
    armor_below_th: i32,
    armor_below_pct: i32,
    grudge_family: i32,
    grudge_kind: i32,
    grudge_value: i32,
    subd: [3]D,
    killd: [3]D,
    overd: [3]D,
};

const ROWS = [33]Row{
    .{ .id = 20, .name = "Chitin Wrasse", .family = 12, .role = 1, .zone = 8, .phase = 3, .hp = 110, .res = 80, .spd = 8, .atk = 7, .sub = 95, .sale = 25, .rs = 3, .rk = 9, .ro = 15, .ctr = 1, .rstart = 7, .rcount = 1, .thrash = 0, .despair = 8, .armor = 100, .flags = 0, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(1, 3), dl(5, 1), Z }, .killd = [3]D{ dl(1, 2), Z, Z }, .overd = [3]D{ dl(1, 1), Z, Z } },
    .{ .id = 21, .name = "Kelp Jelly", .family = 4, .role = 1, .zone = 8, .phase = 2, .hp = 100, .res = 105, .spd = 9, .atk = 6, .sub = 95, .sale = 25, .rs = 3, .rk = 9, .ro = 15, .ctr = 3, .rstart = 8, .rcount = 1, .thrash = 0, .despair = 10, .armor = 100, .flags = 0, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(4, 3), dl(1, 1), Z }, .killd = [3]D{ dl(4, 1), dl(1, 1), Z }, .overd = [3]D{ dl(4, 1), Z, Z } },
    .{ .id = 22, .name = "Sunken Barnacle", .family = 5, .role = 1, .zone = 8, .phase = 3, .hp = 140, .res = 70, .spd = 3, .atk = 6, .sub = 95, .sale = 20, .rs = 3, .rk = 9, .ro = 15, .ctr = 1, .rstart = 9, .rcount = 1, .thrash = 0, .despair = 0, .armor = 100, .flags = 2, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(1, 4), dl(5, 1), Z }, .killd = [3]D{ dl(1, 2), Z, Z }, .overd = [3]D{ dl(1, 1), Z, Z } },
    .{ .id = 23, .name = "Coral Perch", .family = 11, .role = 1, .zone = 8, .phase = 3, .hp = 120, .res = 85, .spd = 11, .atk = 8, .sub = 95, .sale = 30, .rs = 3, .rk = 9, .ro = 15, .ctr = 5, .rstart = 10, .rcount = 1, .thrash = 6, .despair = 0, .armor = 100, .flags = 0, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(4, 2), dl(2, 1), Z }, .killd = [3]D{ dl(4, 1), dl(2, 1), Z }, .overd = [3]D{ dl(4, 1), Z, Z } },
    .{ .id = 24, .name = "Rust Ray", .family = 7, .role = 1, .zone = 8, .phase = 2, .hp = 105, .res = 90, .spd = 14, .atk = 7, .sub = 95, .sale = 30, .rs = 3, .rk = 9, .ro = 15, .ctr = 5, .rstart = 11, .rcount = 1, .thrash = 8, .despair = 0, .armor = 100, .flags = 0, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(2, 2), dl(1, 2), Z }, .killd = [3]D{ dl(1, 2), Z, Z }, .overd = [3]D{ dl(1, 1), Z, Z } },
    .{ .id = 25, .name = "Hollowmaw", .family = 9, .role = 2, .zone = 8, .phase = 1, .hp = 150, .res = 110, .spd = 8, .atk = 9, .sub = 80, .sale = 50, .rs = 4, .rk = 12, .ro = 20, .ctr = 4, .rstart = 12, .rcount = 2, .thrash = 0, .despair = 10, .armor = 100, .flags = 16, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 9, .grudge_kind = 1, .grudge_value = 30, .subd = [3]D{ dl(3, 4), dl(1, 2), dl(10, 1) }, .killd = [3]D{ dl(3, 2), dl(1, 1), Z }, .overd = [3]D{ dl(3, 1), Z, Z } },
    .{ .id = 26, .name = "Abyssal Kelp-Crab", .family = 6, .role = 3, .zone = 24, .phase = 3, .hp = 160, .res = 105, .spd = 5, .atk = 10, .sub = 60, .sale = 60, .rs = 6, .rk = 18, .ro = 30, .ctr = 2, .rstart = 14, .rcount = 1, .thrash = 12, .despair = 0, .armor = 100, .flags = 4, .resist = 50, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(7, 3), dl(5, 2), Z }, .killd = [3]D{ dl(7, 1), dl(5, 1), Z }, .overd = [3]D{ dl(5, 1), Z, Z } },
    .{ .id = 27, .name = "Neon Veil-Jelly", .family = 4, .role = 3, .zone = 24, .phase = 2, .hp = 130, .res = 115, .spd = 11, .atk = 9, .sub = 60, .sale = 60, .rs = 6, .rk = 18, .ro = 30, .ctr = 7, .rstart = 15, .rcount = 2, .thrash = 0, .despair = 12, .armor = 100, .flags = 0, .resist = 100, .blind = 0, .dis_stat = 1, .dis_th = 65, .dis_dmg = 8, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(6, 3), dl(4, 2), Z }, .killd = [3]D{ dl(6, 1), dl(4, 1), Z }, .overd = [3]D{ dl(4, 1), Z, Z } },
    .{ .id = 28, .name = "Glass Fang", .family = 9, .role = 3, .zone = 24, .phase = 3, .hp = 140, .res = 100, .spd = 9, .atk = 11, .sub = 60, .sale = 65, .rs = 6, .rk = 18, .ro = 30, .ctr = 4, .rstart = 17, .rcount = 2, .thrash = 8, .despair = 0, .armor = 100, .flags = 16, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(2, 3), dl(3, 2), Z }, .killd = [3]D{ dl(2, 2), dl(3, 1), Z }, .overd = [3]D{ dl(2, 1), Z, Z } },
    .{ .id = 29, .name = "Trench Wrasse", .family = 12, .role = 3, .zone = 24, .phase = 1, .hp = 150, .res = 110, .spd = 8, .atk = 11, .sub = 60, .sale = 70, .rs = 6, .rk = 18, .ro = 30, .ctr = 1, .rstart = 19, .rcount = 1, .thrash = 0, .despair = 0, .armor = 100, .flags = 0, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 30, .armor_below_pct = 50, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(5, 3), dl(2, 2), dl(7, 1) }, .killd = [3]D{ dl(5, 1), dl(2, 1), Z }, .overd = [3]D{ dl(2, 1), Z, Z } },
    .{ .id = 30, .name = "Sunken Ghost-Ray", .family = 7, .role = 3, .zone = 24, .phase = 2, .hp = 135, .res = 110, .spd = 16, .atk = 10, .sub = 60, .sale = 65, .rs = 6, .rk = 18, .ro = 30, .ctr = 6, .rstart = 20, .rcount = 1, .thrash = 0, .despair = 10, .armor = 100, .flags = 8, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(6, 3), dl(4, 2), Z }, .killd = [3]D{ dl(6, 1), dl(4, 1), Z }, .overd = [3]D{ dl(4, 1), Z, Z } },
    .{ .id = 31, .name = "Trench Eel", .family = 1, .role = 1, .zone = 32, .phase = 3, .hp = 150, .res = 100, .spd = 10, .atk = 7, .sub = 95, .sale = 35, .rs = 3, .rk = 9, .ro = 15, .ctr = 3, .rstart = 21, .rcount = 1, .thrash = 8, .despair = 0, .armor = 100, .flags = 0, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(3, 3), dl(1, 1), Z }, .killd = [3]D{ dl(3, 1), dl(1, 1), Z }, .overd = [3]D{ dl(3, 1), Z, Z } },
    .{ .id = 32, .name = "Abyssal Tuna", .family = 2, .role = 1, .zone = 32, .phase = 3, .hp = 175, .res = 90, .spd = 7, .atk = 9, .sub = 95, .sale = 40, .rs = 3, .rk = 9, .ro = 15, .ctr = 1, .rstart = 22, .rcount = 1, .thrash = 0, .despair = 0, .armor = 70, .flags = 0, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(2, 3), dl(1, 1), Z }, .killd = [3]D{ dl(2, 2), Z, Z }, .overd = [3]D{ dl(2, 1), Z, Z } },
    .{ .id = 33, .name = "Sunken Crab", .family = 3, .role = 1, .zone = 32, .phase = 3, .hp = 160, .res = 110, .spd = 5, .atk = 8, .sub = 95, .sale = 40, .rs = 3, .rk = 9, .ro = 15, .ctr = 2, .rstart = 23, .rcount = 1, .thrash = 10, .despair = 0, .armor = 100, .flags = 4, .resist = 50, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(5, 3), dl(1, 2), Z }, .killd = [3]D{ dl(5, 1), dl(1, 1), Z }, .overd = [3]D{ dl(1, 1), Z, Z } },
    .{ .id = 34, .name = "Hollow Jelly", .family = 4, .role = 1, .zone = 32, .phase = 2, .hp = 145, .res = 130, .spd = 10, .atk = 7, .sub = 95, .sale = 35, .rs = 3, .rk = 9, .ro = 15, .ctr = 4, .rstart = 24, .rcount = 1, .thrash = 0, .despair = 12, .armor = 100, .flags = 0, .resist = 100, .blind = 45, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(4, 3), dl(1, 1), Z }, .killd = [3]D{ dl(4, 1), dl(1, 1), Z }, .overd = [3]D{ dl(4, 1), Z, Z } },
    .{ .id = 35, .name = "Pale Squid", .family = 8, .role = 1, .zone = 32, .phase = 2, .hp = 155, .res = 120, .spd = 12, .atk = 8, .sub = 95, .sale = 45, .rs = 3, .rk = 9, .ro = 15, .ctr = 6, .rstart = 25, .rcount = 2, .thrash = 0, .despair = 8, .armor = 100, .flags = 32, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(4, 2), dl(2, 2), Z }, .killd = [3]D{ dl(4, 1), dl(2, 1), Z }, .overd = [3]D{ dl(4, 1), Z, Z } },
    .{ .id = 36, .name = "Gloomspine", .family = 12, .role = 2, .zone = 32, .phase = 1, .hp = 185, .res = 125, .spd = 8, .atk = 9, .sub = 80, .sale = 60, .rs = 4, .rk = 12, .ro = 20, .ctr = 7, .rstart = 27, .rcount = 2, .thrash = 0, .despair = 10, .armor = 100, .flags = 0, .resist = 100, .blind = 0, .dis_stat = 1, .dis_th = 74, .dis_dmg = 10, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 12, .grudge_kind = 2, .grudge_value = 30, .subd = [3]D{ dl(3, 4), dl(5, 2), dl(11, 1) }, .killd = [3]D{ dl(3, 2), dl(5, 1), Z }, .overd = [3]D{ dl(3, 1), Z, Z } },
    .{ .id = 37, .name = "Void Ray", .family = 7, .role = 3, .zone = 96, .phase = 2, .hp = 170, .res = 130, .spd = 16, .atk = 10, .sub = 60, .sale = 75, .rs = 6, .rk = 18, .ro = 30, .ctr = 6, .rstart = 29, .rcount = 1, .thrash = 0, .despair = 10, .armor = 100, .flags = 8, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(6, 3), dl(4, 2), Z }, .killd = [3]D{ dl(6, 1), dl(4, 1), Z }, .overd = [3]D{ dl(4, 1), Z, Z } },
    .{ .id = 38, .name = "Ember Angler", .family = 9, .role = 3, .zone = 96, .phase = 3, .hp = 180, .res = 120, .spd = 9, .atk = 11, .sub = 60, .sale = 80, .rs = 6, .rk = 18, .ro = 30, .ctr = 4, .rstart = 30, .rcount = 2, .thrash = 8, .despair = 0, .armor = 100, .flags = 16, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(3, 3), dl(2, 2), Z }, .killd = [3]D{ dl(3, 1), dl(2, 1), Z }, .overd = [3]D{ dl(3, 1), Z, Z } },
    .{ .id = 39, .name = "Mirror Squid", .family = 8, .role = 3, .zone = 96, .phase = 2, .hp = 165, .res = 130, .spd = 14, .atk = 10, .sub = 60, .sale = 80, .rs = 6, .rk = 18, .ro = 30, .ctr = 6, .rstart = 32, .rcount = 2, .thrash = 0, .despair = 8, .armor = 100, .flags = 32, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(7, 3), dl(4, 2), Z }, .killd = [3]D{ dl(7, 1), dl(4, 1), Z }, .overd = [3]D{ dl(4, 1), Z, Z } },
    .{ .id = 40, .name = "Bone Barnacle", .family = 5, .role = 3, .zone = 96, .phase = 3, .hp = 200, .res = 110, .spd = 4, .atk = 9, .sub = 60, .sale = 70, .rs = 6, .rk = 18, .ro = 30, .ctr = 1, .rstart = 34, .rcount = 1, .thrash = 0, .despair = 0, .armor = 100, .flags = 2, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(1, 4), dl(5, 2), Z }, .killd = [3]D{ dl(1, 2), dl(5, 1), Z }, .overd = [3]D{ dl(1, 1), Z, Z } },
    .{ .id = 41, .name = "Drowned Kelp", .family = 6, .role = 3, .zone = 96, .phase = 3, .hp = 185, .res = 125, .spd = 6, .atk = 10, .sub = 60, .sale = 75, .rs = 6, .rk = 18, .ro = 30, .ctr = 2, .rstart = 35, .rcount = 1, .thrash = 0, .despair = 0, .armor = 100, .flags = 4, .resist = 50, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(6, 3), dl(5, 2), Z }, .killd = [3]D{ dl(6, 1), dl(5, 1), Z }, .overd = [3]D{ dl(5, 1), Z, Z } },
    .{ .id = 42, .name = "Hadal Eel", .family = 1, .role = 1, .zone = 128, .phase = 3, .hp = 190, .res = 110, .spd = 11, .atk = 8, .sub = 95, .sale = 50, .rs = 3, .rk = 9, .ro = 15, .ctr = 5, .rstart = 36, .rcount = 1, .thrash = 0, .despair = 12, .armor = 100, .flags = 0, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(3, 4), dl(1, 2), Z }, .killd = [3]D{ dl(3, 2), dl(1, 1), Z }, .overd = [3]D{ dl(3, 1), Z, Z } },
    .{ .id = 43, .name = "Trench Tuna", .family = 2, .role = 1, .zone = 128, .phase = 3, .hp = 210, .res = 100, .spd = 7, .atk = 9, .sub = 95, .sale = 55, .rs = 3, .rk = 9, .ro = 15, .ctr = 1, .rstart = 37, .rcount = 1, .thrash = 0, .despair = 0, .armor = 60, .flags = 0, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(2, 3), dl(1, 2), Z }, .killd = [3]D{ dl(2, 2), Z, Z }, .overd = [3]D{ dl(2, 1), Z, Z } },
    .{ .id = 44, .name = "Hollow Crab", .family = 3, .role = 1, .zone = 128, .phase = 3, .hp = 200, .res = 120, .spd = 5, .atk = 8, .sub = 95, .sale = 55, .rs = 3, .rk = 9, .ro = 15, .ctr = 2, .rstart = 38, .rcount = 1, .thrash = 12, .despair = 0, .armor = 100, .flags = 4, .resist = 50, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(5, 4), dl(1, 2), Z }, .killd = [3]D{ dl(5, 2), dl(1, 1), Z }, .overd = [3]D{ dl(1, 1), Z, Z } },
    .{ .id = 45, .name = "Deep Jelly", .family = 4, .role = 1, .zone = 128, .phase = 2, .hp = 185, .res = 140, .spd = 10, .atk = 7, .sub = 95, .sale = 50, .rs = 3, .rk = 9, .ro = 15, .ctr = 4, .rstart = 39, .rcount = 2, .thrash = 0, .despair = 12, .armor = 100, .flags = 0, .resist = 100, .blind = 45, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(4, 3), dl(3, 1), Z }, .killd = [3]D{ dl(4, 1), dl(3, 1), Z }, .overd = [3]D{ dl(4, 1), Z, Z } },
    .{ .id = 46, .name = "Pressure Perch", .family = 11, .role = 1, .zone = 128, .phase = 3, .hp = 195, .res = 125, .spd = 13, .atk = 9, .sub = 95, .sale = 60, .rs = 3, .rk = 9, .ro = 15, .ctr = 5, .rstart = 41, .rcount = 2, .thrash = 8, .despair = 0, .armor = 100, .flags = 0, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(4, 2), dl(2, 2), Z }, .killd = [3]D{ dl(4, 1), dl(2, 1), Z }, .overd = [3]D{ dl(4, 1), Z, Z } },
    .{ .id = 47, .name = "Duskcrown", .family = 6, .role = 2, .zone = 128, .phase = 1, .hp = 215, .res = 130, .spd = 8, .atk = 10, .sub = 80, .sale = 80, .rs = 4, .rk = 12, .ro = 20, .ctr = 4, .rstart = 43, .rcount = 2, .thrash = 0, .despair = 10, .armor = 100, .flags = 16, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 6, .grudge_kind = 1, .grudge_value = 30, .subd = [3]D{ dl(5, 4), dl(3, 2), dl(12, 1) }, .killd = [3]D{ dl(5, 2), dl(3, 1), Z }, .overd = [3]D{ dl(3, 1), Z, Z } },
    .{ .id = 48, .name = "Starfall Ray", .family = 7, .role = 3, .zone = 128, .phase = 2, .hp = 200, .res = 135, .spd = 17, .atk = 11, .sub = 60, .sale = 95, .rs = 6, .rk = 18, .ro = 30, .ctr = 6, .rstart = 45, .rcount = 1, .thrash = 0, .despair = 10, .armor = 100, .flags = 8, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(6, 4), dl(4, 2), Z }, .killd = [3]D{ dl(6, 1), dl(4, 1), Z }, .overd = [3]D{ dl(4, 1), Z, Z } },
    .{ .id = 49, .name = "Voidglass Squid", .family = 8, .role = 3, .zone = 128, .phase = 3, .hp = 195, .res = 135, .spd = 14, .atk = 11, .sub = 60, .sale = 95, .rs = 6, .rk = 18, .ro = 30, .ctr = 6, .rstart = 46, .rcount = 2, .thrash = 0, .despair = 8, .armor = 100, .flags = 32, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(7, 4), dl(4, 2), Z }, .killd = [3]D{ dl(7, 1), dl(4, 1), Z }, .overd = [3]D{ dl(4, 1), Z, Z } },
    .{ .id = 50, .name = "Sunless Angler", .family = 9, .role = 3, .zone = 128, .phase = 3, .hp = 210, .res = 130, .spd = 9, .atk = 12, .sub = 60, .sale = 90, .rs = 6, .rk = 18, .ro = 30, .ctr = 4, .rstart = 48, .rcount = 2, .thrash = 8, .despair = 0, .armor = 100, .flags = 16, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(6, 2), dl(3, 3), Z }, .killd = [3]D{ dl(6, 1), dl(3, 1), Z }, .overd = [3]D{ dl(3, 1), Z, Z } },
    .{ .id = 51, .name = "Obsidian Barnacle", .family = 5, .role = 3, .zone = 128, .phase = 3, .hp = 220, .res = 110, .spd = 4, .atk = 9, .sub = 60, .sale = 85, .rs = 6, .rk = 18, .ro = 30, .ctr = 1, .rstart = 50, .rcount = 1, .thrash = 0, .despair = 0, .armor = 100, .flags = 2, .resist = 100, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(1, 4), dl(5, 2), dl(2, 2) }, .killd = [3]D{ dl(1, 2), dl(2, 1), Z }, .overd = [3]D{ dl(1, 1), Z, Z } },
    .{ .id = 52, .name = "Trenchcrown", .family = 6, .role = 3, .zone = 128, .phase = 3, .hp = 200, .res = 130, .spd = 6, .atk = 10, .sub = 60, .sale = 100, .rs = 6, .rk = 18, .ro = 30, .ctr = 2, .rstart = 51, .rcount = 1, .thrash = 0, .despair = 0, .armor = 100, .flags = 4, .resist = 50, .blind = 0, .dis_stat = 0, .dis_th = 0, .dis_dmg = 0, .armor_below_th = 0, .armor_below_pct = 0, .grudge_family = 0, .grudge_kind = 0, .grudge_value = 0, .subd = [3]D{ dl(5, 3), dl(6, 2), dl(7, 2) }, .killd = [3]D{ dl(5, 1), dl(6, 1), Z }, .overd = [3]D{ dl(5, 1), Z, Z } },
};

const RULE_ROWS = [45]def.Rule{
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 44, .cond_b = 0, .effect_op = behavior.MULT_ATK, .effect_a = 120, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.RES_BELOW, .cond_a = 53, .cond_b = 0, .effect_op = behavior.REGEN_HP, .effect_a = 5, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 70, .cond_b = 0, .effect_op = behavior.SET_ARMOR, .effect_a = 70, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 36, .cond_b = 0, .effect_op = behavior.ADD_SPEED, .effect_a = 4, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 32, .cond_b = 0, .effect_op = behavior.SET_FLEE, .effect_a = 1, .effect_b = 0, .timing = behavior.TIMING_ONESHOT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 75, .cond_b = 0, .effect_op = behavior.MULT_ATK, .effect_a = 120, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.FIRST_ROUND, .cond_a = 0, .cond_b = 0, .effect_op = behavior.MISS_STRIKE, .effect_a = 0, .effect_b = 0, .timing = behavior.TIMING_ONESHOT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 64, .cond_b = 0, .effect_op = behavior.SET_ARMOR, .effect_a = 60, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.RES_BELOW, .cond_a = 58, .cond_b = 0, .effect_op = behavior.REGEN_HP, .effect_a = 6, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 65, .cond_b = 0, .effect_op = behavior.HULL_DMG, .effect_a = 8, .effect_b = 0, .timing = behavior.TIMING_ONESHOT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 56, .cond_b = 0, .effect_op = behavior.MULT_ATK, .effect_a = 120, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.FIRST_ROUND, .cond_a = 0, .cond_b = 0, .effect_op = behavior.MISS_STRIKE, .effect_a = 0, .effect_b = 0, .timing = behavior.TIMING_ONESHOT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 45, .cond_b = 0, .effect_op = behavior.ADD_SPEED, .effect_a = 4, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.RES_BELOW, .cond_a = 55, .cond_b = 0, .effect_op = behavior.REGEN_HP, .effect_a = 5, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 45, .cond_b = 0, .effect_op = behavior.ADD_SPEED, .effect_a = 4, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 53, .cond_b = 0, .effect_op = behavior.ADD_SPEED, .effect_a = 5, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 80, .cond_b = 0, .effect_op = behavior.SET_ARMOR, .effect_a = 70, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.RES_BELOW, .cond_a = 65, .cond_b = 0, .effect_op = behavior.SET_BLIND, .effect_a = 0, .effect_b = 45, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 78, .cond_b = 0, .effect_op = behavior.REGEN_HP, .effect_a = 5, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.ROUND_MOD, .cond_a = 3, .cond_b = 0, .effect_op = behavior.SET_INK, .effect_a = 0, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 93, .cond_b = 0, .effect_op = behavior.MULT_ATK, .effect_a = 120, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 74, .cond_b = 0, .effect_op = behavior.HULL_DMG, .effect_a = 10, .effect_b = 0, .timing = behavior.TIMING_ONESHOT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 85, .cond_b = 0, .effect_op = behavior.REGEN_HP, .effect_a = 5, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 72, .cond_b = 0, .effect_op = behavior.MULT_ATK, .effect_a = 120, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.FIRST_ROUND, .cond_a = 0, .cond_b = 0, .effect_op = behavior.MISS_STRIKE, .effect_a = 0, .effect_b = 0, .timing = behavior.TIMING_ONESHOT },
    .{ .cond_op = behavior.RES_BELOW, .cond_a = 65, .cond_b = 0, .effect_op = behavior.REGEN_HP, .effect_a = 5, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.ROUND_MOD, .cond_a = 3, .cond_b = 0, .effect_op = behavior.SET_INK, .effect_a = 0, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 100, .cond_b = 0, .effect_op = behavior.SET_ARMOR, .effect_a = 70, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.RES_BELOW, .cond_a = 63, .cond_b = 0, .effect_op = behavior.REGEN_HP, .effect_a = 5, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 76, .cond_b = 0, .effect_op = behavior.ADD_SPEED, .effect_a = 4, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 63, .cond_b = 0, .effect_op = behavior.ADD_SPEED, .effect_a = 5, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 100, .cond_b = 0, .effect_op = behavior.SET_ARMOR, .effect_a = 70, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 93, .cond_b = 0, .effect_op = behavior.REGEN_HP, .effect_a = 5, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.RES_BELOW, .cond_a = 70, .cond_b = 0, .effect_op = behavior.SET_BLIND, .effect_a = 0, .effect_b = 45, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 59, .cond_b = 0, .effect_op = behavior.ADD_SPEED, .effect_a = 4, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 59, .cond_b = 0, .effect_op = behavior.SET_FLEE, .effect_a = 1, .effect_b = 0, .timing = behavior.TIMING_ONESHOT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 108, .cond_b = 0, .effect_op = behavior.MULT_ATK, .effect_a = 120, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.FIRST_ROUND, .cond_a = 0, .cond_b = 0, .effect_op = behavior.MISS_STRIKE, .effect_a = 0, .effect_b = 0, .timing = behavior.TIMING_ONESHOT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 80, .cond_b = 0, .effect_op = behavior.ADD_SPEED, .effect_a = 4, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.RES_BELOW, .cond_a = 68, .cond_b = 0, .effect_op = behavior.REGEN_HP, .effect_a = 5, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.ROUND_MOD, .cond_a = 3, .cond_b = 0, .effect_op = behavior.SET_INK, .effect_a = 0, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 84, .cond_b = 0, .effect_op = behavior.MULT_ATK, .effect_a = 120, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.FIRST_ROUND, .cond_a = 0, .cond_b = 0, .effect_op = behavior.MISS_STRIKE, .effect_a = 0, .effect_b = 0, .timing = behavior.TIMING_ONESHOT },
    .{ .cond_op = behavior.HP_BELOW, .cond_a = 110, .cond_b = 0, .effect_op = behavior.SET_ARMOR, .effect_a = 70, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
    .{ .cond_op = behavior.RES_BELOW, .cond_a = 65, .cond_b = 0, .effect_op = behavior.REGEN_HP, .effect_a = 5, .effect_b = 0, .timing = behavior.TIMING_PERSISTENT },
};

fn nameIs(d: *const def.CreatureDef, want: []const u8) bool {
    if (d.name_len != @intCast(i32, want.len)) return false;
    var i: usize = 0;
    while (i < want.len) : (i += 1) {
        if (d.name[i] != want[i]) return false;
    }
    return true;
}

fn namesEqual(a: *const def.CreatureDef, b: *const def.CreatureDef) bool {
    if (a.name_len != b.name_len) return false;
    var i: usize = 0;
    while (i < @intCast(usize, a.name_len)) : (i += 1) {
        if (a.name[i] != b.name[i]) return false;
    }
    return true;
}

fn dropsMatch(actual: []const D, expected: []const D) bool {
    var i: usize = 0;
    while (i < def.MAX_DROP_LINES) : (i += 1) {
        var want_part: i32 = 0;
        var want_count: i32 = 0;
        if (i < expected.len) {
            want_part = expected[i].part;
            want_count = expected[i].count;
        }
        if (actual[i].part != want_part) return false;
        if (actual[i].count != want_count) return false;
    }
    return true;
}

fn ruleEq(a: def.Rule, b: def.Rule) bool {
    if (a.cond_op != b.cond_op or a.cond_a != b.cond_a or a.cond_b != b.cond_b) return false;
    if (a.effect_op != b.effect_op or a.effect_a != b.effect_a) return false;
    if (a.effect_b != b.effect_b or a.timing != b.timing) return false;
    return true;
}

fn tRosterShape() bool {
    if (creatures.defCount() != TOTAL_DEFS) return false;
    if (creatures.DEFS.len != @intCast(usize, TOTAL_DEFS)) return false;
    if (creatures.RULES.len != @intCast(usize, TOTAL_RULES)) return false;
    if (creatures.defAt(18).id != 17) return false;

    var i: i32 = 0;
    while (i < NEW_COUNT) : (i += 1) {
        const idx: i32 = FIRST_NEW + i;
        const r = ROWS[@intCast(usize, i)];
        if (r.id != idx + 1) return false;
        if (r.rstart + r.rcount > TOTAL_RULES) return false;
    }

    var base: i32 = FIRST_NEW;
    while (base <= 41) : (base += 11) {
        var n: i32 = 0;
        var common: i32 = 0;
        var named: i32 = 0;
        var rare: i32 = 0;
        while (n < 11) : (n += 1) {
            const role = creatures.defAt(base + n).role;
            if (role == creatures.ROLE_COMMON) common += 1;
            if (role == creatures.ROLE_NAMED) named += 1;
            if (role == creatures.ROLE_RARE) rare += 1;
        }
        if (common != 5 or named != 1 or rare != 5) return false;
    }
    return true;
}

fn tRowsMatchLedger() bool {
    var i: usize = 0;
    while (i < ROWS.len) : (i += 1) {
        const idx: i32 = FIRST_NEW + @intCast(i32, i);
        const d = creatures.defAt(idx);
        const r = ROWS[i];
        if (d.id != r.id) return false;
        if (!nameIs(&d, r.name)) return false;
        if (d.family != r.family) return false;
        if (d.role != r.role) return false;
        if (d.zone_mask != r.zone) return false;
        if (d.phase_mask != r.phase) return false;
        if (d.hp != r.hp) return false;
        if (d.resolve != r.res) return false;
        if (d.speed != r.spd) return false;
        if (d.attack != r.atk) return false;
        if (d.subdue_chance != r.sub) return false;
        if (d.sale != r.sale) return false;
        if (d.respawn[0] != r.rs) return false;
        if (d.respawn[1] != r.rk) return false;
        if (d.respawn[2] != r.ro) return false;
        if (d.counter_tool != r.ctr) return false;
        if (d.rule_start != r.rstart) return false;
        if (d.rule_count != r.rcount) return false;
        if (d.thrash_regen != r.thrash) return false;
        if (d.despair_regen != r.despair) return false;
        if (d.armor_pct != r.armor) return false;
        if (d.flags != r.flags) return false;
        if (d.resist_restrain_pct != r.resist) return false;
        if (d.blind_chance != r.blind) return false;
        if (d.discharge_stat != r.dis_stat) return false;
        if (d.discharge_th != r.dis_th) return false;
        if (d.discharge_dmg != r.dis_dmg) return false;
        if (d.armor_below_th != r.armor_below_th) return false;
        if (d.armor_below_pct != r.armor_below_pct) return false;
        if (d.speed_below_stat != 0 or d.speed_below_th != 0 or d.speed_below_add != 0) return false;
        if (d.atk_below_th != 0 or d.atk_below_pct != 0) return false;
        if (d.flee_kind != 0 or d.flee_th != 0) return false;
        if (d.grudge_family != r.grudge_family) return false;
        if (d.grudge_kind != r.grudge_kind) return false;
        if (d.grudge_value != r.grudge_value) return false;
        if (!dropsMatch(d.sub[0..], r.subd[0..])) return false;
        if (!dropsMatch(d.kill[0..], r.killd[0..])) return false;
        if (!dropsMatch(d.over[0..], r.overd[0..])) return false;
    }
    return true;
}

fn tRulesMatchLedger() bool {
    if (creatures.RULES.len != @intCast(usize, TOTAL_RULES)) return false;
    if (RULE_ROWS.len != @intCast(usize, AUTHORED_RULES)) return false;
    var i: usize = 0;
    while (i < RULE_ROWS.len) : (i += 1) {
        const got = creatures.RULES[@intCast(usize, SHIPPED_RULES) + i];
        if (!ruleEq(got, RULE_ROWS[i])) return false;
    }
    // One-shot rows beyond the old 32-bit mask boundary must be present.
    var beyond: i32 = 0;
    i = 0;
    while (i < RULE_ROWS.len) : (i += 1) {
        const global = SHIPPED_RULES + @intCast(i32, i);
        if (global > 31 and RULE_ROWS[i].timing == behavior.TIMING_ONESHOT) beyond += 1;
    }
    return beyond > 0;
}

fn tRuleBudget() bool {
    if (TOTAL_RULES > @intCast(i32, def.MAX_RULES)) return false;
    if (creatures.defAt(FIRST_NEW).rule_start != SHIPPED_RULES) return false;
    var authored: i32 = 0;
    var i: usize = 0;
    while (i < ROWS.len) : (i += 1) {
        authored += ROWS[i].rcount;
    }
    if (authored != AUTHORED_RULES) return false;
    var total: i32 = 0;
    i = 0;
    while (i < @intCast(usize, creatures.defCount())) : (i += 1) {
        total += creatures.defAt(@intCast(i32, i)).rule_count;
    }
    if (total != TOTAL_RULES) return false;
    return creatures.defAt(51).rule_start + creatures.defAt(51).rule_count == TOTAL_RULES;
}

fn countPartInDef(d: def.CreatureDef, part: i32) i32 {
    var n: i32 = 0;
    var k: usize = 0;
    while (k < def.MAX_DROP_LINES) : (k += 1) {
        if (d.sub[k].part == part) n += d.sub[k].count;
        if (d.kill[k].part == part) n += d.kill[k].count;
        if (d.over[k].part == part) n += d.over[k].count;
    }
    return n;
}

fn tKeystones() bool {
    // Keystones 10-12 are drop-only on the three Named rows, one each.
    if (countPartInDef(creatures.defAt(24), 10) != 1) return false;
    if (countPartInDef(creatures.defAt(35), 11) != 1) return false;
    if (countPartInDef(creatures.defAt(46), 12) != 1) return false;
    if (creatures.defAt(24).role != creatures.ROLE_NAMED) return false;
    if (creatures.defAt(35).role != creatures.ROLE_NAMED) return false;
    if (creatures.defAt(46).role != creatures.ROLE_NAMED) return false;

    var i: i32 = 0;
    while (i < creatures.defCount()) : (i += 1) {
        var part: i32 = 10;
        while (part <= 12) : (part += 1) {
            const n = countPartInDef(creatures.defAt(i), part);
            if (i == 24 and part == 10) {
                if (n != 1) return false;
            } else if (i == 35 and part == 11) {
                if (n != 1) return false;
            } else if (i == 46 and part == 12) {
                if (n != 1) return false;
            } else if (n != 0) {
                return false;
            }
        }
    }
    return true;
}

fn tGrudges() bool {
    const hollow = creatures.defAt(24);
    if (hollow.grudge_family != 9 or hollow.grudge_kind != creatures.GRUDGE_RES) return false;
    if (hollow.grudge_value != 30) return false;
    const gloom = creatures.defAt(35);
    if (gloom.grudge_family != 12 or gloom.grudge_kind != creatures.GRUDGE_ARMOR) return false;
    if (gloom.grudge_value != 30) return false;
    const dusk = creatures.defAt(46);
    if (dusk.grudge_family != 6 or dusk.grudge_kind != creatures.GRUDGE_RES) return false;
    if (dusk.grudge_value != 30) return false;

    var i: i32 = 0;
    while (i < NEW_COUNT) : (i += 1) {
        const idx = FIRST_NEW + i;
        const d = creatures.defAt(idx);
        var want_family: i32 = 0;
        var want_kind: i32 = 0;
        var want_value: i32 = 0;
        if (idx == 24) {
            want_family = 9;
            want_kind = creatures.GRUDGE_RES;
            want_value = 30;
        } else if (idx == 35) {
            want_family = 12;
            want_kind = creatures.GRUDGE_ARMOR;
            want_value = 30;
        } else if (idx == 46) {
            want_family = 6;
            want_kind = creatures.GRUDGE_RES;
            want_value = 30;
        }
        if (d.grudge_family != want_family) return false;
        if (d.grudge_kind != want_kind) return false;
        if (d.grudge_value != want_value) return false;
    }
    return true;
}

fn signatureCount(d: def.CreatureDef) i32 {
    var n: i32 = 0;
    if ((d.flags & def.F_SHELL) != 0) n += 1;
    if ((d.flags & def.F_PHASING) != 0) n += 1;
    if ((d.flags & def.F_DECOY) != 0) n += 1;
    if ((d.flags & def.F_INK) != 0) n += 1;
    if (d.discharge_dmg != 0) n += 1;
    return n;
}

fn tBehaviorBudget() bool {
    var i: i32 = 0;
    while (i < NEW_COUNT) : (i += 1) {
        const d = creatures.defAt(FIRST_NEW + i);
        if (d.rule_count <= 0) return false;
        if (d.thrash_regen == 0 and d.despair_regen == 0 and d.rule_count == 0) return false;
        if (signatureCount(d) > 1) return false;
    }
    return true;
}

fn tUniqueRares() bool {
    var base: i32 = FIRST_NEW;
    while (base <= 41) : (base += 11) {
        var i: i32 = 0;
        while (i < 11) : (i += 1) {
            const a = creatures.defAt(base + i);
            if (a.role != creatures.ROLE_RARE) continue;
            var j: i32 = i + 1;
            while (j < 11) : (j += 1) {
                const b = creatures.defAt(base + j);
                if (b.role != creatures.ROLE_RARE) continue;
                if (namesEqual(&a, &b)) return false;
            }
        }
    }
    return true;
}

fn tNamesUniqueAscii() bool {
    var i: i32 = 0;
    while (i < creatures.defCount()) : (i += 1) {
        const d = creatures.defAt(i);
        if (d.name_len <= 0 or d.name_len > @intCast(i32, def.MAX_NAME_LEN)) return false;
        var k: usize = 0;
        while (k < @intCast(usize, d.name_len)) : (k += 1) {
            if (d.name[k] < 0x20 or d.name[k] > 0x7e) return false;
        }
        var j: i32 = i + 1;
        while (j < creatures.defCount()) : (j += 1) {
            const other = creatures.defAt(j);
            if (namesEqual(&d, &other)) return false;
        }
    }
    return true;
}

fn tEncounterTables(t: *const def.Tables) bool {
    var zone: i32 = 3;
    while (zone <= 7) : (zone += 1) {
        var phase: i32 = 0;
        while (phase < 2) : (phase += 1) {
            const ci: usize = @intCast(usize, zone) * 2 + @intCast(usize, phase);
            const base: usize = @intCast(usize, zone) * 2 * def.MAX_ENCOUNTER +
                @intCast(usize, phase) * def.MAX_ENCOUNTER;
            const n: usize = @intCast(usize, t.enc_count[ci]);
            if (n <= 0 or n > def.MAX_ENCOUNTER) return false;
            const zone_bit = @intCast(u32, 1) << @intCast(u32, zone);
            const phase_bit = @intCast(u32, 1) << @intCast(u32, phase);
            var sum: i32 = 0;
            var rare_sum: i32 = 0;
            var named_count: i32 = 0;
            var j: usize = 0;
            while (j < n) : (j += 1) {
                const er = t.encounters[base + j];
                if (er.weight <= 0) return false;
                if (er.def_index < 0 or er.def_index >= t.def_count) return false;
                const d = creatures.defAt(er.def_index);
                if ((d.zone_mask & zone_bit) == 0) return false;
                if ((d.phase_mask & phase_bit) == 0) return false;
                if (d.role == creatures.ROLE_NAMED) { if (phase != 0) return false; named_count += 1; }
                if (d.role == creatures.ROLE_RARE) rare_sum += er.weight;
                if ((zone == 4 or zone == 6) and d.role != creatures.ROLE_RARE) return false;
                sum += er.weight;
            }
            if (sum != 100) return false;
            if ((zone == 3 or zone == 5 or zone == 7) and phase == 0 and named_count == 0) return false;
            if ((zone == 3 or zone == 5 or zone == 7) and rare_sum > 10) return false;
        }
    }
    return true;
}

fn tTextKeys92(t: *const def.Tables) bool {
    if (t.text_count != 92) return false;
    var n: i32 = 20;
    while (n <= 52) : (n += 1) {
        var key: [16]u8 = undefined;
        var at: usize = 0;
        const prefix: []const u8 = "journal.";
        var i: usize = 0;
        while (i < prefix.len) : (i += 1) {
            key[at] = prefix[i];
            at += 1;
        }
        var x = n;
        var tmp: [8]u8 = undefined;
        var len: usize = 0;
        while (x > 0) : (x = x / 10) {
            tmp[len] = @intCast(u8, '0' + @intCast(i32, x % 10));
            len += 1;
        }
        while (len > 0) {
            len -= 1;
            key[at] = tmp[len];
            at += 1;
        }
        const v = textFind(t, key[0..at]) orelse return false;
        if (v.len == 0) return false;
    }
    n = 3;
    while (n <= 5) : (n += 1) {
        var key: [16]u8 = undefined;
        var at: usize = 0;
        const prefix: []const u8 = "legend.";
        var i: usize = 0;
        while (i < prefix.len) : (i += 1) {
            key[at] = prefix[i];
            at += 1;
        }
        key[at] = @intCast(u8, '0' + n);
        at += 1;
        const v = textFind(t, key[0..at]) orelse return false;
        if (v.len == 0) return false;
    }
    n = 4;
    while (n <= 8) : (n += 1) {
        var key: [16]u8 = undefined;
        var at: usize = 0;
        const prefix: []const u8 = "zone.";
        var i: usize = 0;
        while (i < prefix.len) : (i += 1) {
            key[at] = prefix[i];
            at += 1;
        }
        key[at] = @intCast(u8, '0' + n);
        at += 1;
        const v = textFind(t, key[0..at]) orelse return false;
        if (v.len == 0) return false;
    }
    var ti: usize = 0;
    while (ti < @intCast(usize, t.text_count)) : (ti += 1) {
        if (t.text_key[ti].len >= 6 and bytesEq(t.text_key[ti][0..6], "error.")) return false;
    }
    return true;
}

pub fn main() void {
    report("roster_52_ids_20_52_load_order", tRosterShape());
    report("rows_match_ledger_scalars", tRowsMatchLedger());
    report("rules_match_ledger", tRulesMatchLedger());
    report("rule_budget_52_with_oneshots_beyond_31", tRuleBudget());
    report("keystones_10_12_named_drop_only", tKeystones());
    report("grudge_fields_match_ledger", tGrudges());
    report("unique_rares_each_t2_t3_t4_band", tUniqueRares());
    report("behavior_budget_one_signature_pressure", tBehaviorBudget());
    report("names_unique_ascii_max24", tNamesUniqueAscii());

    var arena = arena_mod.init(arena_buf[0..]);
    var tables: def.Tables = undefined;
    var loaded = true;
    data.loadFile(&arena, DATA_PATH, &tables) catch {
        loaded = false;
    };
    report("z4_z8_encounter_tables", loaded and tEncounterTables(&tables));
    report("text_keys_92", loaded and tTextKeys92(&tables));

    if (fails != 0) os.exit(1);
    io.write("m13_content_test PASS\n");
}
