// simfull_fixtures.zig — shared M15 full-run simulator fixtures/helpers and
// the fixture-driven cases. Imported by simfull_test.zig, which runs every
// case so the main driver still covers the full simulator surface.

const io = @import("std_io");
const arena_mod = @import("std_arena");
const def = @import("../def.zig");
const world = @import("../world.zig");
const data = @import("../data.zig");
const game = @import("../game.zig");
const creatures = @import("../creatures_t1.zig");
const tables = @import("../tables_t1.zig");
const simfull = @import("../simfull.zig");

const DATA_PATH = "examples/z98/undersanded/data.z98";
pub const QUIET_INDEX: i32 = 0;
const RARE_INDEX: i32 = 26; // Abyssal Kelp-Crab (role 3) in the shipped roster.

pub var fails: usize = 0;
var arena_buf: [256 * 1024]u8 = undefined;
var arena: arena_mod.Arena = undefined;
pub var base_tables: def.Tables = undefined;
var loaded: bool = false;

pub fn report(name: []const u8, ok: bool) void {
    if (ok) {
        io.write("ok - ");
    } else {
        io.write("FAIL - ");
        fails += 1;
    }
    io.write(name);
    io.write("\n");
}

pub fn loadBase() bool {
    if (loaded) return true;
    arena = arena_mod.init(arena_buf[0..]);
    data.loadFile(&arena, DATA_PATH, &base_tables) catch return false;
    loaded = true;
    return true;
}

fn encBase(zone: i32, phase: i32) usize {
    return @intCast(usize, zone) * 2 * def.MAX_ENCOUNTER
        + @intCast(usize, phase) * def.MAX_ENCOUNTER;
}

pub fn slot(zone: i32, phase: i32) usize {
    return @intCast(usize, zone) * 2 + @intCast(usize, phase);
}

pub fn clearEncounters(t: *def.Tables) void {
    var i: usize = 0;
    while (i < def.MAX_ZONES * 2) : (i += 1) t.enc_count[i] = 0;
}

pub fn setPool(t: *def.Tables, zone: i32, phase: i32, def_index: i32, weight: i32) void {
    const ci = @intCast(usize, zone) * 2 + @intCast(usize, phase);
    t.enc_count[ci] = 1;
    t.encounters[encBase(zone, phase)] = def.EncounterRow{
        .def_index = def_index,
        .weight = weight,
    };
}

pub fn setZoneCosts(t: *def.Tables, z0: i32, z1: i32) void {
    var i: usize = 0;
    while (i < def.MAX_ZONES) : (i += 1) {
        t.zone_cost[i] = 0;
        t.zone_boss[i] = 0;
    }
    t.zone_cost[0] = z0;
    t.zone_cost[1] = z1;
}

// Deterministic quiet creature: one Restrain breaks Resolve 1 for a 100%
// subdue, never damages the Hull, and yields a known sale.
pub fn quietDef(src: *const def.CreatureDef, drops: bool) def.CreatureDef {
    var d = src.*;
    d.role = creatures.ROLE_COMMON;
    d.hp = 100;
    d.resolve = 1;
    d.speed = 1;
    d.attack = 0;
    d.thrash_regen = 0;
    d.despair_regen = 0;
    d.armor_pct = 100;
    d.flags = 0;
    d.resist_restrain_pct = 100;
    d.blind_chance = 0;
    d.subdue_chance = 100;
    d.discharge_stat = 0;
    d.discharge_th = 0;
    d.discharge_dmg = 0;
    d.armor_below_th = 0;
    d.armor_below_pct = 0;
    d.speed_below_stat = 0;
    d.speed_below_th = 0;
    d.speed_below_add = 0;
    d.atk_below_th = 0;
    d.atk_below_pct = 0;
    d.flee_kind = 0;
    d.flee_th = 0;
    d.grudge_family = 0;
    d.grudge_kind = 0;
    d.grudge_value = 0;
    d.sale = 25;
    var i: usize = 0;
    while (i < 3) : (i += 1) d.respawn[i] = 0;
    d.respawn[0] = 3;
    d.respawn[1] = 9;
    d.respawn[2] = 15;
    d.counter_tool = 0;
    d.rule_start = 0;
    d.rule_count = 0;
    i = 0;
    while (i < def.MAX_DROP_LINES) : (i += 1) {
        d.sub[i] = def.DropLine{ .part = 0, .count = 0 };
        d.kill[i] = def.DropLine{ .part = 0, .count = 0 };
        d.over[i] = def.DropLine{ .part = 0, .count = 0 };
    }
    if (drops) {
        d.sub[0] = def.DropLine{ .part = 1, .count = 1 };
    }
    return d;
}

pub fn makeQuietFixture(t: *def.Tables, drops: bool) void {
    const q = quietDef(&t.defs[0], drops);
    t.defs[0] = q;
    t.def_count = 1;
    t.rule_count = 0;
    t.tool_count = 0;
    t.upgrade_count = 0;
    t.cosmetic_count = 0;
    clearEncounters(t);
    setPool(t, 0, world.PHASE_DAY, QUIET_INDEX, 100);
    setPool(t, 0, world.PHASE_NIGHT, QUIET_INDEX, 100);
    setZoneCosts(t, 1, 0);
}

pub fn ledgerSum(r: *const simfull.FullReport) i32 {
    return r.ledger_dock + r.ledger_travel + r.ledger_fight + r.ledger_rest +
        r.ledger_refine + r.ledger_upgrade + r.ledger_craft + r.ledger_buy;
}

// 30-day hand trace on one known zone/one quiet creature. Each expedition is
// one subdue/sale; at full Hull the CASUAL dock pass rests only when damaged,
// so after the first visit a loop costs depart(2) + surface(1) phases.
pub fn tHandTrace30() bool {
    if (!loadBase()) return false;
    var t = base_tables;
    makeQuietFixture(&t, false);
    def.content_override = &t;

    var r: simfull.FullReport = undefined;
    simfull.simFull(30, 1, simfull.POLICY_CASUAL, &r);
    def.content_override = null;

    if (r.completed != 0) return false;
    if (r.cap_hit != 1) return false;
    if (r.days != r.cycles) return false;
    if (r.days <= 30) return false;
    if (r.hunts <= 0) return false;
    if (r.sales != r.hunts) return false;
    if (r.rare_releases != 0) return false;
    // Eight subdue/sale expeditions fit before the cycle cap is observed; the
    // Z1 subdue respawn triple (3/9/15) leaves 5 dead phases between hunts.
    if (r.hunts != 8) return false;
    if (r.sales != 8) return false;
    if (r.field_phases != 62) return false;
    if (r.days != 31) return false;
    if (r.dead_days != 46) return false;
    if (r.max_gap_phases != 5) return false;
    if (r.startup_dead_exempt != 1) return false;
    // Every hunt is at Day (the depart travel lands on Day), zone 1 only.
    if (r.encounters[slot(0, world.PHASE_DAY)] != 8) return false;
    if (r.encounters[slot(0, world.PHASE_NIGHT)] != 0) return false;
    if (r.common[slot(0, world.PHASE_DAY)] != 8) return false;
    if (r.named[slot(0, world.PHASE_DAY)] != 0) return false;
    if (r.rare[slot(0, world.PHASE_DAY)] != 0) return false;
    // No drops and no upgrade rows: no material/part income or spend.
    var i: usize = 1;
    while (i < def.MAX_PARTS) : (i += 1) {
        if (r.part_income[i] != 0) return false;
    }
    i = 1;
    while (i < def.MAX_MATERIALS) : (i += 1) {
        if (r.material_income[i] != 0) return false;
        if (r.material_spent[i] != 0) return false;
    }
    if (ledgerSum(&r) != r.field_phases) return false;
    if (r.days_boat_max != 0 or r.days_cosmetics != 0 or r.days_100 != 0) return false;
    return true;
}

// Two reachable zones: Z1 (cost 1) and Z2 (cost 2). AGGRESSIVE takes the
// higher-cost zone, CASUAL the lower-cost one.
pub fn tCostOrdering() bool {
    if (!loadBase()) return false;
    var t = base_tables;
    makeQuietFixture(&t, false);
    setPool(&t, 1, world.PHASE_DAY, QUIET_INDEX, 100);
    setPool(&t, 1, world.PHASE_NIGHT, QUIET_INDEX, 100);
    setZoneCosts(&t, 1, 2);
    var qd = t.defs[0];
    qd.respawn[0] = -1;
    qd.respawn[1] = -1;
    qd.respawn[2] = -1;
    t.defs[0] = qd;
    def.content_override = &t;

    var a: simfull.FullReport = undefined;
    simfull.simFull(12, 2, simfull.POLICY_AGGRESSIVE, &a);
    var c: simfull.FullReport = undefined;
    simfull.simFull(12, 2, simfull.POLICY_CASUAL, &c);
    def.content_override = null;

    if (a.hunts <= 0 or c.hunts <= 0) return false;
    const hi = a.encounters[slot(1, world.PHASE_NIGHT)] + a.encounters[slot(1, world.PHASE_DAY)];
    const hi_low = a.encounters[slot(0, world.PHASE_NIGHT)] + a.encounters[slot(0, world.PHASE_DAY)];
    if (hi != a.hunts) return false;
    if (hi_low != 0) return false;
    const lo = c.encounters[slot(0, world.PHASE_NIGHT)] + c.encounters[slot(0, world.PHASE_DAY)];
    const lo_hi = c.encounters[slot(1, world.PHASE_NIGHT)] + c.encounters[slot(1, world.PHASE_DAY)];
    if (lo != c.hunts) return false;
    if (lo_hi != 0) return false;
    return true;
}

// No Hunt ever starts: pre-Hunt phases are exempt from dead-day accounting and
// only set startup_dead_exempt.
pub fn tEmptyZoneDeadDay() bool {
    if (!loadBase()) return false;
    var t = base_tables;
    makeQuietFixture(&t, false);
    clearEncounters(&t);
    def.content_override = &t;

    var r: simfull.FullReport = undefined;
    simfull.simFull(5, 3, simfull.POLICY_CASUAL, &r);
    def.content_override = null;

    if (r.cap_hit != 1) return false;
    if (r.completed != 0) return false;
    if (r.hunts != 0) return false;
    if (r.dead_days != 0) return false;
    if (r.max_gap_phases != 0) return false;
    if (r.startup_dead_exempt != 1) return false;
    if (r.field_phases <= 0) return false;
    var z: i32 = 0;
    while (z < 8) : (z += 1) {
        var p: i32 = 0;
        while (p < 2) : (p += 1) {
            if (r.encounters[slot(z, p)] != 0) return false;
            if (r.empty_pool_phases[slot(z, p)] != 0) return false;
        }
    }
    return true;
}

// After a first Hunt, a zone left empty by a long respawn still produces
// post-Hunt dead phases.
pub fn tPostHuntDeadDay() bool {
    if (!loadBase()) return false;
    var t = base_tables;
    makeQuietFixture(&t, false);
    var qd = t.defs[0];
    qd.respawn[0] = 1000;
    qd.respawn[1] = 1000;
    qd.respawn[2] = 1000;
    t.defs[0] = qd;
    def.content_override = &t;

    var r: simfull.FullReport = undefined;
    simfull.simFull(5, 8, simfull.POLICY_CASUAL, &r);
    def.content_override = null;

    if (r.hunts < 1) return false;
    if (r.dead_days <= 0) return false;
    if (r.max_gap_phases <= 0) return false;
    return true;
}

// Legends are an explicit no-cost read action, independent of any fight or of
// the non-boss journal being complete.
pub fn tLegendsRead() bool {
    if (!loadBase()) return false;
    var t = base_tables;
    makeQuietFixture(&t, false);
    clearEncounters(&t);
    def.content_override = &t;

    var r: simfull.FullReport = undefined;
    simfull.simFull(2, 7, simfull.POLICY_CASUAL, &r);
    def.content_override = null;

    if (r.legends_viewed != 5) return false;
    if (r.hunts != 0) return false;
    return true;
}

// A rare-only Z1 pool has no base rare chance (apportion rows, zero total
// weight). A normal Z2 supplies the first Hunt, after which the locked rare
// row is sampled for telemetry.
pub fn tLockedRare() bool {
    if (!loadBase()) return false;
    var t = base_tables;
    makeQuietFixture(&t, false);
    t.def_count = 27;
    clearEncounters(&t);
    setPool(&t, 0, world.PHASE_DAY, RARE_INDEX, 100);
    setPool(&t, 0, world.PHASE_NIGHT, RARE_INDEX, 100);
    setPool(&t, 1, world.PHASE_DAY, QUIET_INDEX, 100);
    setPool(&t, 1, world.PHASE_NIGHT, QUIET_INDEX, 100);
    setZoneCosts(&t, 1, 1);
    def.content_override = &t;

    var g: def.GameState = undefined;
    game.newGame(&g);
    if (simfull.zoneOpportunity(&g, 0)) {
        def.content_override = null;
        return false;
    }

    var r: simfull.FullReport = undefined;
    simfull.simFull(5, 4, simfull.POLICY_AGGRESSIVE, &r);
    def.content_override = null;

    if (r.hunts < 1) return false;
    if (r.rare_reachable_locked[slot(0, world.PHASE_DAY)] <= 0 and
        r.rare_reachable_locked[slot(0, world.PHASE_NIGHT)] <= 0) return false;
    return true;
}

// An upgrade that needs a material the fixture never drops is refused without
// spending a phase or material; part income still appears from the fights.
pub fn tMaterialShortage() bool {
    if (!loadBase()) return false;
    var t = base_tables;
    makeQuietFixture(&t, true);
    t.upgrade_count = 1;
    t.upgrades[0] = def.UpgradeRow{
        .axis = 0,
        .tier = 1,
        .cost = [3]def.CostSlot{
            def.CostSlot{ .kind = 7, .amt = 99 },
            def.CostSlot{ .kind = 0, .amt = 0 },
            def.CostSlot{ .kind = 0, .amt = 0 },
        },
    };
    def.content_override = &t;

    var r: simfull.FullReport = undefined;
    simfull.simFull(12, 5, simfull.POLICY_CASUAL, &r);
    def.content_override = null;

    if (r.material_income[1] <= 0) return false;
    if (r.part_income[1] <= 0) return false;
    if (r.material_spent[7] != 0) return false;
    if (r.ledger_upgrade != 0) return false;
    if (r.boat_t3 != 0) return false;
    if (r.days_boat_max != 0) return false;
    if (r.completed != 0) return false;
    return true;
}

// A cap hit is incomplete, never a completed/short run.
pub fn tCapHit() bool {
    if (!loadBase()) return false;
    var t = base_tables;
    makeQuietFixture(&t, false);
    def.content_override = &t;

    var r: simfull.FullReport = undefined;
    simfull.simFull(1, 6, simfull.POLICY_CASUAL, &r);
    def.content_override = null;

    if (r.cap_hit != 1) return false;
    if (r.completed != 0) return false;
    if (r.days_100 != 0) return false;
    if (r.days <= 1) return false;
    return true;
}

// Boss gate fields are always populated with per-mille rates in range, for the
// Armor variant at Hull 150/200 and the four report-only variants.
pub fn tBossRates() bool {
    if (!loadBase()) return false;
    def.content_override = null;

    var r: simfull.FullReport = undefined;
    simfull.simFull(0, 0, simfull.POLICY_CASUAL, &r);

    if (r.boss_kill_pm_150 < 0 or r.boss_kill_pm_150 > 1000) return false;
    if (r.boss_kill_pm_200 < 0 or r.boss_kill_pm_200 > 1000) return false;
    var v: usize = 0;
    while (v < 5) : (v += 1) {
        if (r.boss_variant_kill_pm[v] < 0 or r.boss_variant_kill_pm[v] > 1000) return false;
    }
    return true;
}
