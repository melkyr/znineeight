// data_content_test.zig — native Linux assertions for the shipped M6/M8/M13
// data.z98 content: table counts, Z1-Z8 encounter sums, the 12-zone cost/boss
// ladder, the Derelict row, text count 92, manual.1, and full-game material
// source coverage from the landed rows/drops (P24/P26/P33, §17/§21.5).
//
// Build/run (repo root):
//   "$ZIG" -fsafe -W -osl --output-dir "$OUT" \
//       examples/z98/undersanded/tests/data_content_test.zig
//   sh "$OUT/build_target.sh" linux "$OUT/data_content_test"
//   "$OUT/data_content_test"
// Prints `ok - <case>` / `FAIL - <case>`; non-zero exit on any failure.

const io = @import("std_io");
const os = @import("std_os");
const arena_mod = @import("std_arena");
const def = @import("../def.zig");
const data = @import("../data.zig");
const validate = @import("../validate.zig");

const DATA_PATH = "examples/z98/undersanded/data.z98";

const ZONE_COST: [def.MAX_ZONES]i32 = .{ 1, 2, 3, 3, 4, 4, 5, 5, 5, 0, 0, 0 };

// M13 band boundaries by creature id (load-order 19-51). The coverage checks
// read the loaded data.z98 defs/drops, never this fixture's prose.
const ID_T1_LAST: i32 = 19;
const ID_T2_FIRST: i32 = 20;
const ID_T2_LAST: i32 = 30;
const ID_T3_FIRST: i32 = 31;
const ID_T3_LAST: i32 = 41;
const ID_T4_FIRST: i32 = 42;
const ID_T4_LAST: i32 = 52;
const MATERIAL_MAX: i32 = 7;
const ROLE_RARE: i32 = 3;

var fails: usize = 0;
var arena_buf: [256 * 1024]u8 = undefined;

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

fn encSum(t: *const def.Tables, zone: i32, phase: i32) i32 {
    const ci: usize = @intCast(usize, zone) * 2 + @intCast(usize, phase);
    const base: usize = @intCast(usize, zone) * 2 * def.MAX_ENCOUNTER +
        @intCast(usize, phase) * def.MAX_ENCOUNTER;
    const n: usize = @intCast(usize, t.enc_count[ci]);
    var sum: i32 = 0;
    var j: usize = 0;
    while (j < n) : (j += 1) {
        sum += t.encounters[base + j].weight;
    }
    return sum;
}

fn zones4to8Sums(t: *const def.Tables) bool {
    var z: i32 = 3;
    while (z <= 7) : (z += 1) {
        var ph: i32 = 0;
        while (ph < 2) : (ph += 1) {
            const ci: usize = @intCast(usize, z) * 2 + @intCast(usize, ph);
            if (t.enc_count[ci] <= 0) return false;
            if (encSum(t, z, ph) != 100) return false;
        }
    }
    return true;
}

fn zoneCostLadder(t: *const def.Tables) bool {
    if (def.MAX_ZONES != 12) return false;
    var i: usize = 0;
    while (i < def.MAX_ZONES) : (i += 1) {
        if (t.zone_cost[i] != ZONE_COST[i]) return false;
    }
    return true;
}

fn zone8BossOnly(t: *const def.Tables) bool {
    var i: usize = 0;
    while (i < def.MAX_ZONES) : (i += 1) {
        const want: i32 = if (i == 8) 1 else 0;
        if (t.zone_boss[i] != want) return false;
    }
    return true;
}

fn manualPresentNonEmpty(t: *const def.Tables) bool {
    const v = textFind(t, "manual.1") orelse return false;
    return v.len > 0;
}

fn bossRowFields(t: *const def.Tables) bool {
    if (t.def_count != 52) return false;
    const d = t.defs[18];
    if (d.id != 17) return false;
    if (d.family != 13 or d.role != 4) return false;
    if (d.zone_mask != 256 or d.phase_mask != 3) return false;
    if (d.hp != 300 or d.resolve != 0) return false;
    if (d.speed != 7 or d.attack != 10) return false;
    if (d.subdue_chance != -1 or d.flags != def.F_BOSS) return false;
    if (d.sale != 0) return false;
    if (d.respawn[0] != 20 or d.respawn[1] != 20 or d.respawn[2] != 40) return false;
    if (d.counter_tool != 1) return false;
    if (d.kill[0].part != 2 or d.kill[0].count != 5) return false;
    if (d.kill[1].part != 3 or d.kill[1].count != 3) return false;
    if (d.kill[2].part != 6 or d.kill[2].count != 3) return false;
    if (d.kill[3].part != 7 or d.kill[3].count != 2) return false;
    if (d.kill[4].part != 5 or d.kill[4].count != 2) return false;
    if (d.over[0].part != 2 or d.over[0].count != 2) return false;
    if (d.over[1].part != 3 or d.over[1].count != 1) return false;
    return true;
}

fn defDropsPart(d: def.CreatureDef, part: i32) bool {
    var k: usize = 0;
    while (k < def.MAX_DROP_LINES) : (k += 1) {
        if (d.sub[k].part == part and d.sub[k].count > 0) return true;
        if (d.kill[k].part == part and d.kill[k].count > 0) return true;
        if (d.over[k].part == part and d.over[k].count > 0) return true;
    }
    return false;
}

fn bandHasRareSource(t: *const def.Tables, first: i32, last: i32, part: i32) bool {
    var i: i32 = 0;
    while (i < t.def_count) : (i += 1) {
        const d = t.defs[@intCast(usize, i)];
        if (d.id < first or d.id > last) continue;
        if (d.role != ROLE_RARE) continue;
        if (defDropsPart(d, part)) return true;
    }
    return false;
}

// §17/§21.5: every material 1-7 is obtainable in T1 and in T2-T4, and the two
// deep materials keep at least one rare source in every T2/T3/T4 band. Derived
// from the loaded defs' real sub/kill/over drop lines.
fn materialSourceCoverage(t: *const def.Tables) bool {
    if (t.def_count != 52) return false;

    var part: i32 = 1;
    while (part <= MATERIAL_MAX) : (part += 1) {
        var t1 = false;
        var t234 = false;
        var i: i32 = 0;
        while (i < t.def_count) : (i += 1) {
            const d = t.defs[@intCast(usize, i)];
            if (!defDropsPart(d, part)) continue;
            if (d.id <= ID_T1_LAST) t1 = true;
            if (d.id >= ID_T2_FIRST and d.id <= ID_T4_LAST) t234 = true;
        }
        if (!t1 or !t234) return false;
    }

    part = 6;
    while (part <= 7) : (part += 1) {
        if (!bandHasRareSource(t, ID_T2_FIRST, ID_T2_LAST, part)) return false;
        if (!bandHasRareSource(t, ID_T3_FIRST, ID_T3_LAST, part)) return false;
        if (!bandHasRareSource(t, ID_T4_FIRST, ID_T4_LAST, part)) return false;
    }
    return true;
}

pub fn main() void {
    var arena = arena_mod.init(arena_buf[0..]);
    var t: def.Tables = undefined;
    var loaded = true;
    data.loadFile(&arena, DATA_PATH, &t) catch {
        loaded = false;
    };
    report("shipped_data_loads", loaded);

    var valid = false;
    if (loaded) {
        valid = true;
        validate.validateAll(&t) catch {
            valid = false;
        };
    }
    report("shipped_data_validates_clean", valid);

    report("defs_52", loaded and t.def_count == 52);
    report("rules_52", loaded and t.rule_count == 52);
    report("tools_7", loaded and t.tool_count == 7);
    report("upgrades_15", loaded and t.upgrade_count == 15);
    report("cosmetics_12", loaded and t.cosmetic_count == 12);

    report("encounters_z1_day_sum_100", loaded and encSum(&t, 0, 0) == 100);
    report("encounters_z1_night_sum_100", loaded and encSum(&t, 0, 1) == 100);
    report("encounters_z2_day_sum_100", loaded and encSum(&t, 1, 0) == 100);
    report("encounters_z2_night_sum_100", loaded and encSum(&t, 1, 1) == 100);
    report("encounters_z3_day_sum_100", loaded and encSum(&t, 2, 0) == 100);
    report("encounters_z3_night_sum_100", loaded and encSum(&t, 2, 1) == 100);
    report("encounters_z4_day_sum_100", loaded and encSum(&t, 3, 0) == 100);
    report("encounters_z4_night_sum_100", loaded and encSum(&t, 3, 1) == 100);
    report("encounters_z5_day_sum_100", loaded and encSum(&t, 4, 0) == 100);
    report("encounters_z5_night_sum_100", loaded and encSum(&t, 4, 1) == 100);
    report("encounters_z6_day_sum_100", loaded and encSum(&t, 5, 0) == 100);
    report("encounters_z6_night_sum_100", loaded and encSum(&t, 5, 1) == 100);
    report("encounters_z7_day_sum_100", loaded and encSum(&t, 6, 0) == 100);
    report("encounters_z7_night_sum_100", loaded and encSum(&t, 6, 1) == 100);
    report("encounters_z8_day_sum_100", loaded and encSum(&t, 7, 0) == 100);
    report("encounters_z8_night_sum_100", loaded and encSum(&t, 7, 1) == 100);
    report("encounters_z4_z8_phases_populated", loaded and zones4to8Sums(&t));
    report("text_count_92", loaded and t.text_count == 92);

    report("zones_12_cost_ladder", loaded and zoneCostLadder(&t));
    report("zone8_boss_only", loaded and zone8BossOnly(&t));
    report("boss_row_fields", loaded and bossRowFields(&t));
    report("material_sources_t2_t4_deep_rare_each_band", loaded and materialSourceCoverage(&t));
    report("manual_1_present_nonempty", loaded and manualPresentNonEmpty(&t));

    if (fails != 0) os.exit(1);
    io.write("data_content_test PASS\n");
}
