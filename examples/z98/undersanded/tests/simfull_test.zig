// simfull_test.zig — native Linux tests for the M15 full-run simulator
// (spec §17, §36, P36).
//
// Build/run (repo root):
//   "$ZIG" -fsafe -W -osl --output-dir "$OUT" \
//       examples/z98/undersanded/tests/simfull_test.zig
//   sh "$OUT/build_target.sh" linux "$OUT/simfull_test"
//   "$OUT/simfull_test"
// Prints `ok - <case>` / `FAIL - <case>`; non-zero exit on any failure.

const io = @import("std_io");
const os = @import("std_os");
const arena_mod = @import("std_arena");
const def = @import("../def.zig");
const world = @import("../world.zig");
const data = @import("../data.zig");
const game = @import("../game.zig");
const journal = @import("../journal.zig");
const creatures = @import("../creatures_t1.zig");
const tables = @import("../tables_t1.zig");
const simfull = @import("../simfull.zig");
const fight = @import("../fight.zig");

const DATA_PATH = "examples/z98/undersanded/data.z98";
const QUIET_INDEX: i32 = 0;
const RARE_INDEX: i32 = 26; // Abyssal Kelp-Crab (role 3) in the shipped roster.

var fails: usize = 0;
var arena_buf: [256 * 1024]u8 = undefined;
var arena: arena_mod.Arena = undefined;
var base_tables: def.Tables = undefined;
var loaded: bool = false;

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

fn loadBase() bool {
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

fn slot(zone: i32, phase: i32) usize {
    return @intCast(usize, zone) * 2 + @intCast(usize, phase);
}

fn clearEncounters(t: *def.Tables) void {
    var i: usize = 0;
    while (i < def.MAX_ZONES * 2) : (i += 1) t.enc_count[i] = 0;
}

fn setPool(t: *def.Tables, zone: i32, phase: i32, def_index: i32, weight: i32) void {
    const ci = @intCast(usize, zone) * 2 + @intCast(usize, phase);
    t.enc_count[ci] = 1;
    t.encounters[encBase(zone, phase)] = def.EncounterRow{
        .def_index = def_index,
        .weight = weight,
    };
}

fn setZoneCosts(t: *def.Tables, z0: i32, z1: i32) void {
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
fn quietDef(src: *const def.CreatureDef, drops: bool) def.CreatureDef {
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

fn makeQuietFixture(t: *def.Tables, drops: bool) void {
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

fn ledgerSum(r: *const simfull.FullReport) i32 {
    return r.ledger_dock + r.ledger_travel + r.ledger_fight + r.ledger_rest +
        r.ledger_refine + r.ledger_upgrade + r.ledger_craft + r.ledger_buy;
}

// 30-day hand trace on one known zone/one quiet creature. Each expedition is
// one subdue/sale; at full Hull the CASUAL dock pass rests only when damaged,
// so after the first visit a loop costs depart(2) + surface(1) phases.
fn tHandTrace30() bool {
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
fn tCostOrdering() bool {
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
fn tEmptyZoneDeadDay() bool {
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
fn tPostHuntDeadDay() bool {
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
fn tLegendsRead() bool {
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
fn tLockedRare() bool {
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
fn tMaterialShortage() bool {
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
fn tCapHit() bool {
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
fn tBossRates() bool {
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

// P38 zone safety band: Z1-Z3=1, Z4-Z5=2, Z6-Z7=3, Z8=4; eligible only when
// band <= min(Hull tier + 1, 4).
fn tGearBand() bool {
    var g: def.GameState = undefined;
    game.newGame(&g);
    def.content_override = null;

    const w = &g.world;
    w.boat[world.BOAT_HULL] = 0;
    if (!simfull.zoneEligible(&g, 0) or !simfull.zoneEligible(&g, 2)) return false;
    if (simfull.zoneEligible(&g, 3)) return false;

    w.boat[world.BOAT_HULL] = 1;
    if (!simfull.zoneEligible(&g, 3) or !simfull.zoneEligible(&g, 4)) return false;
    if (simfull.zoneEligible(&g, 5)) return false;

    w.boat[world.BOAT_HULL] = 2;
    if (!simfull.zoneEligible(&g, 5) or !simfull.zoneEligible(&g, 6)) return false;
    if (simfull.zoneEligible(&g, 7)) return false;

    w.boat[world.BOAT_HULL] = 3;
    if (!simfull.zoneEligible(&g, 7)) return false;
    return true;
}

// P38 boss readiness: gate open, boss undefeated, Hull capacity >=150, every
// non-boss journal entry unlocked, and all five axes at T3.
fn tBossReadiness() bool {
    if (!loadBase()) return false;
    def.content_override = null;
    var g: def.GameState = undefined;
    game.newGame(&g);

    var d: i32 = 0;
    while (d < creatures.defCount()) : (d += 1) {
        if (creatures.defAt(d).role == creatures.ROLE_BOSS) continue;
        world.markSeen(&g.world, d);
    }
    var last: i32 = -1;
    d = creatures.defCount() - 1;
    while (d >= 0) : (d -= 1) {
        if (creatures.defAt(d).role == creatures.ROLE_BOSS) continue;
        last = d;
        break;
    }
    if (last < 0) return false;
    d = 0;
    while (d < creatures.defCount()) : (d += 1) {
        if (d == last) continue;
        if (creatures.defAt(d).role == creatures.ROLE_BOSS) continue;
        journal.journalOnFightEnd(&g.world, d);
    }
    const w = &g.world;
    var i: usize = 0;
    while (i < 5) : (i += 1) w.boat[i] = 3;
    w.hull = 10;

    if (simfull.bossReady(&g)) return false;
    journal.journalOnFightEnd(&g.world, last);
    w.hull = 149;
    if (simfull.bossReady(&g)) return false;
    w.hull = 150;
    if (!simfull.bossReady(&g)) return false;

    w.boat[world.BOAT_PRECISION] = 2;
    if (simfull.bossReady(&g)) return false;
    w.boat[world.BOAT_PRECISION] = 3;

    g.world.boss_kills = 1;
    if (simfull.bossReady(&g)) return false;
    g.world.boss_kills = 0;
    return true;
}

// Prepared target preference: unseen beats cost, then a needed drop beats cost.
fn tTargetPreference() bool {
    if (!loadBase()) return false;
    var t = base_tables;
    makeQuietFixture(&t, true);
    var d1 = quietDef(&t.defs[1], false);
    t.defs[1] = d1;
    t.def_count = 2;
    setPool(&t, 1, world.PHASE_DAY, 1, 100);
    setPool(&t, 1, world.PHASE_NIGHT, 1, 100);
    setZoneCosts(&t, 1, 2);
    t.upgrade_count = 1;
    t.upgrades[0] = def.UpgradeRow{
        .axis = 0,
        .tier = 1,
        .cost = [3]def.CostSlot{
            def.CostSlot{ .kind = 1, .amt = 1 },
            def.CostSlot{ .kind = 0, .amt = 0 },
            def.CostSlot{ .kind = 0, .amt = 0 },
        },
    };
    def.content_override = &t;

    var g: def.GameState = undefined;
    game.newGame(&g);
    g.world.boat[world.BOAT_HULL] = 0;
    var out: simfull.FullReport = undefined;
    simfull.initReportForTest(&out);

    // Def 0 journal recorded, def 1 missing: both policies take the zone with
    // the missing journal def (cost-2) under P41 rotation.
    journal.journalOnFightEnd(&g.world, 0);
    world.markSeen(&g.world, 0);
    if (simfull.chooseZone(&g, &out, simfull.POLICY_AGGRESSIVE) != 1) { def.content_override = null; return false; }
    if (simfull.chooseZone(&g, &out, simfull.POLICY_CASUAL) != 1) { def.content_override = null; return false; }

    // Both journal entries recorded: only zone 0 drops the needed part, so both
    // choose it even though AGGRESSIVE would otherwise take zone 1 on cost.
    journal.journalOnFightEnd(&g.world, 1);
    world.markSeen(&g.world, 1);
    if (simfull.chooseZone(&g, &out, simfull.POLICY_AGGRESSIVE) != 0) { def.content_override = null; return false; }
    if (simfull.chooseZone(&g, &out, simfull.POLICY_CASUAL) != 0) { def.content_override = null; return false; }

    // Counter tool comes from the first available target in the chosen zone.
    var cdef = creatures.defAt(1);
    cdef.counter_tool = def.TOOL_SONAR;
    t.defs[1] = cdef;
    if (simfull.plannedTool(&g, 1) != def.TOOL_SONAR) { def.content_override = null; return false; }
    def.content_override = null;
    return true;
}

// CASUAL dock rest loops +40 until hullMax, not a single +40.
fn tCasualRestToFull() bool {
    def.content_override = null;
    var g: def.GameState = undefined;
    game.newGame(&g);
    var r: simfull.FullReport = undefined;
    simfull.initReportForTest(&r);
    g.world.hull = 10;
    simfull.dockRest(&g, simfull.POLICY_CASUAL, &r);
    if (g.world.hull != world.hullMax(&g.world)) return false;
    if (r.ledger_rest != 3) return false;
    if (g.world.field_phases != 3) return false;

    var a: def.GameState = undefined;
    game.newGame(&a);
    var ar: simfull.FullReport = undefined;
    simfull.initReportForTest(&ar);
    a.world.hull = 10;
    simfull.dockRest(&a, simfull.POLICY_AGGRESSIVE, &ar);
    if (a.world.hull != world.hullMax(&a.world)) return false;
    if (ar.ledger_rest != 3) return false;
    simfull.dockRest(&a, simfull.POLICY_AGGRESSIVE, &ar);
    if (ar.ledger_rest != 3) return false;

    var b: def.GameState = undefined;
    game.newGame(&b);
    const bw = &b.world;
    bw.boat[world.BOAT_HULL] = 3;
    bw.hull = 10;
    var br: simfull.FullReport = undefined;
    simfull.initReportForTest(&br);
    simfull.dockRest(&b, simfull.POLICY_AGGRESSIVE, &br);
    if (b.world.hull < 150) return false;
    if (b.world.hull > world.hullMax(&b.world)) return false;
    simfull.dockRest(&b, simfull.POLICY_AGGRESSIVE, &br);
    if (br.ledger_rest != 4) return false;
    return true;
}

// P39 dock order: Craft runs before Refine, so a tool recipe's parts are spent
// on the tool instead of being refined away.
fn tCraftBeforeRefine() bool {
    def.content_override = null;
    var g: def.GameState = undefined;
    game.newGame(&g);
    const ep = &g.exp;
    ep.hold[2] = 3; // Steel Plate tool needs 3 plate scraps.
    var r: simfull.FullReport = undefined;
    simfull.initReportForTest(&r);
    var gap: i32 = 0;
    simfull.dockEconomyForTest(&g, &r, &gap);

    if (r.ledger_craft != 1) return false;
    const bit: u32 = @intCast(u32, 1) << @intCast(u32, def.TOOL_PLATE);
    if ((g.world.tools_owned & bit) == 0) return false;
    if (r.material_income[2] != 0) return false;
    return true;
}

fn findSubPart9() i32 {
    var d: i32 = 0;
    while (d < creatures.defCount()) : (d += 1) {
        const c = creatures.defAt(d);
        var i: usize = 0;
        while (i < def.MAX_DROP_LINES) : (i += 1) {
            if (c.sub[i].part == 9 and c.sub[i].count > 0) return d;
        }
    }
    return -1;
}

// Tunisteel drops Steel Fins on Subdue; when Speed T3 still needs them, the
// prepared action must use the Subdue split even below 50% HP.
fn tSteelFinsSubdue() bool {
    if (!loadBase()) return false;
    def.content_override = null;
    var g: def.GameState = undefined;
    game.newGame(&g);
    const w = &g.world;
    w.boat[world.BOAT_SPEED] = 2;

    const idx = findSubPart9();
    if (idx < 0) return false;
    var cdef = creatures.defAt(idx);
    var only9 = def.DropLine{ .part = 0, .count = 0 };
    var i: usize = 0;
    while (i < def.MAX_DROP_LINES) : (i += 1) {
        if (cdef.sub[i].part == 9) only9 = cdef.sub[i];
        cdef.sub[i] = def.DropLine{ .part = 0, .count = 0 };
    }
    cdef.sub[0] = only9;
    if (!simfull.preferSubdue(&g, &cdef)) return false;

    fight.startFightDef(&g, idx, &cdef, creatures.rules());
    g.fight.hp = 10;
    g.fight.max_hp = 100;
    g.fight.max_res = 100;
    g.fight.res = 100;
    g.fight.tool = 0;
    if (simfull.fightAction(&g, &cdef) != def.ACT_RESTRAIN) return false;

    const ep = &g.exp;
    ep.hold[9] = 2; // Steel Fins stock now covers the T3 recipe.
    if (simfull.preferSubdue(&g, &cdef)) return false;
    return true;
}

// Negative dead-day fixture: the current zone is empty but another eligible
// zone has a positive-weight opportunity, so the phase is NOT dead.
fn tCurrentZoneEmptyNotDead() bool {
    if (!loadBase()) return false;
    var t = base_tables;
    makeQuietFixture(&t, false);
    setPool(&t, 1, world.PHASE_DAY, QUIET_INDEX, 100);
    setPool(&t, 1, world.PHASE_NIGHT, QUIET_INDEX, 100);
    setZoneCosts(&t, 1, 1);
    def.content_override = &t;

    var g: def.GameState = undefined;
    game.newGame(&g);
    const w = &g.world;
    var i: usize = 0;
    while (i < def.MAX_CREATURES) : (i += 1) w.ready[i] = w.cycle + 1000;

    var r: simfull.FullReport = undefined;
    simfull.initReportForTest(&r);
    r.hunts = 1; // accounting has started
    var gap: i32 = 0;
    const any = simfull.samplePhaseForTest(w, &r, &gap);
    def.content_override = null;

    if (!any) return false;
    if (r.dead_days != 0) return false;
    if (r.max_gap_phases != 0) return false;
    if (r.empty_pool_phases[slot(0, w.phase)] <= 0) return false;
    if (r.empty_pool_phases[slot(1, w.phase)] != 0) return false;
    return true;
}

// Diagnostic fields are populated from state and computing them mutates no
// gameplay field (report-only).
fn tDiagnosticsReportOnly() bool {
    if (!loadBase()) return false;
    def.content_override = null;
    var g: def.GameState = undefined;
    game.newGame(&g);
    const w = &g.world;

    const cycle0 = w.cycle;
    const phase0 = w.phase;
    const hull0 = w.hull;
    const money0 = w.money;
    const field0 = w.field_phases;
    const boss0 = w.boss_kills;
    const cos0 = w.cosmetics_owned;
    const seen0 = w.seen_mask[0];
    const seen1 = w.seen_mask[1];
    const j0 = w.journal_mask[0];
    const j1 = w.journal_mask[1];
    const b0 = w.boat[0];
    const b1 = w.boat[1];
    const b2 = w.boat[2];
    const b3 = w.boat[3];
    const b4 = w.boat[4];
    const m0 = w.materials[1];
    const hold0 = g.exp.hold[9];

    var r: simfull.FullReport = undefined;
    simfull.initReportForTest(&r);
    simfull.diagnosticsForTest(&g, &r);

    if (r.diag_first_unmet != 1) return false; // boat axes are the first gap
    if (r.boat_tiers[0] != b0 or r.boat_tiers[1] != b1 or r.boat_tiers[2] != b2 or
        r.boat_tiers[3] != b3 or r.boat_tiers[4] != b4) return false;
    if (r.missing_journal_count != creatures.defCount()) return false;
    if (r.missing_journal_ids[0] != 0) return false;
    if (r.unowned_tool_count != @intCast(i32, tables.tools().len)) return false;
    if (r.unowned_tool_count <= 0) return false;
    if (r.short_part_count <= 0) return false;
    if (r.short_upgrade[0] <= 0) return false;

    // No gameplay field moved.
    if (w.cycle != cycle0 or w.phase != phase0 or w.hull != hull0) return false;
    if (w.money != money0 or w.field_phases != field0 or w.boss_kills != boss0) return false;
    if (w.cosmetics_owned != cos0) return false;
    if (w.seen_mask[0] != seen0 or w.seen_mask[1] != seen1) return false;
    if (w.journal_mask[0] != j0 or w.journal_mask[1] != j1) return false;
    if (w.boat[0] != b0 or w.boat[1] != b1 or w.boat[2] != b2 or
        w.boat[3] != b3 or w.boat[4] != b4) return false;
    if (w.materials[1] != m0 or g.exp.hold[9] != hold0) return false;
    return true;
}

// P41 rotation: missing-journal zones are chosen by fewest current-phase
// encounters, not by cost, so a high-encounter Z8 does not get camped.
fn tMissingJournalRotation() bool {
    if (!loadBase()) return false;
    var t = base_tables;
    makeQuietFixture(&t, false);
    var d1 = quietDef(&t.defs[1], false);
    t.defs[1] = d1;
    t.def_count = 2;
    setPool(&t, 7, world.PHASE_DAY, 1, 100);
    setPool(&t, 7, world.PHASE_NIGHT, 1, 100);
    t.zone_cost[7] = 5;
    def.content_override = &t;

    var g: def.GameState = undefined;
    game.newGame(&g);
    const w = &g.world;
    w.boat[world.BOAT_HULL] = 3;
    var out: simfull.FullReport = undefined;
    simfull.initReportForTest(&out);

    out.encounters[slot(7, world.PHASE_DAY)] = 10;
    if (simfull.chooseZone(&g, &out, simfull.POLICY_AGGRESSIVE) != 0) {
        def.content_override = null;
        return false;
    }
    out.encounters[slot(0, world.PHASE_DAY)] = 20;
    out.encounters[slot(7, world.PHASE_DAY)] = 10;
    const z = simfull.chooseZone(&g, &out, simfull.POLICY_AGGRESSIVE);
    def.content_override = null;
    return z == 7;
}

// P41: when only Tunisteel (def 5, Z2) is missing, rotate to Z2 even though
// Z8 has a higher travel cost and a camped encounter count.
fn tTunisteelTargeting() bool {
    if (!loadBase()) return false;
    var t = base_tables;
    clearEncounters(&t);
    setPool(&t, 1, world.PHASE_DAY, 5, 100);
    setPool(&t, 7, world.PHASE_DAY, QUIET_INDEX, 100);
    setPool(&t, 7, world.PHASE_NIGHT, QUIET_INDEX, 100);
    def.content_override = &t;

    var g: def.GameState = undefined;
    game.newGame(&g);
    const w = &g.world;
    w.boat[world.BOAT_HULL] = 3;
    var d: i32 = 0;
    while (d < creatures.defCount()) : (d += 1) {
        if (d == 5) continue;
        journal.journalOnFightEnd(&w, d);
    }
    var out: simfull.FullReport = undefined;
    simfull.initReportForTest(&out);
    out.encounters[slot(7, world.PHASE_DAY)] = 10;

    const z = simfull.chooseZone(&g, &out, simfull.POLICY_AGGRESSIVE);
    def.content_override = null;
    return z == 1;
}

// P41 fallback: a missing Z8 def blocked by the safety band makes the
// simulator target Hull-upgrade drops (which raise the band) before an
// otherwise-preferred tool drop.
fn tMissingDefBlockedByBand() bool {
    if (!loadBase()) return false;
    var t = base_tables;
    makeQuietFixture(&t, true); // def 0 drops part 1 (Hull T1 material)
    var d1 = quietDef(&t.defs[1], false);
    t.defs[1] = d1;
    var d2 = quietDef(&t.defs[2], false);
    d2.sub[0] = def.DropLine{ .part = 5, .count = 1 };
    t.defs[2] = d2;
    t.def_count = 3;
    setPool(&t, 1, world.PHASE_DAY, 2, 100);
    setPool(&t, 1, world.PHASE_NIGHT, 2, 100);
    setPool(&t, 7, world.PHASE_DAY, 1, 100);
    setPool(&t, 7, world.PHASE_NIGHT, 1, 100);
    setZoneCosts(&t, 1, 1);
    t.zone_cost[7] = 5;
    t.upgrade_count = 1;
    t.upgrades[0] = def.UpgradeRow{
        .axis = world.BOAT_HULL,
        .tier = 1,
        .cost = [3]def.CostSlot{
            def.CostSlot{ .kind = 1, .amt = 1 },
            def.CostSlot{ .kind = 0, .amt = 0 },
            def.CostSlot{ .kind = 0, .amt = 0 },
        },
    };
    t.tool_count = 1;
    t.tools[0] = def.ToolRow{
        .id = 1,
        .kind = def.TOOL_KIND_RIGGED,
        .cost = [3]def.CostSlot{
            def.CostSlot{ .kind = 5, .amt = 1 },
            def.CostSlot{ .kind = 0, .amt = 0 },
            def.CostSlot{ .kind = 0, .amt = 0 },
        },
    };
    def.content_override = &t;

    var g: def.GameState = undefined;
    game.newGame(&g);
    journal.journalOnFightEnd(&g.world, 0);
    journal.journalOnFightEnd(&g.world, 2);
    var out: simfull.FullReport = undefined;
    simfull.initReportForTest(&out);

    const z = simfull.chooseZone(&g, &out, simfull.POLICY_AGGRESSIVE);
    def.content_override = null;
    return z == 0; // Hull-drop zone, not the tool-drop zone 1 (nor blocked Z8)
}

// P41 correction: a mixed zone (heavy one phase, light the other) must rotate
// on the CURRENT phase count. A night-only missing def picks its light night;
// a day-only missing def picks its light day, even when the other phase is
// heavily camped.
fn tPerPhaseRotation() bool {
    if (!loadBase()) return false;
    var t = base_tables;
    makeQuietFixture(&t, false);
    var d1 = quietDef(&t.defs[1], false);
    t.defs[1] = d1;
    t.def_count = 2;
    setZoneCosts(&t, 1, 1);
    def.content_override = &t;

    var g: def.GameState = undefined;
    game.newGame(&g);
    const w = &g.world;
    w.boat[world.BOAT_HULL] = 3;
    w.cycle = 1; // make cycle-0 defs available at Night too
    var out: simfull.FullReport = undefined;
    simfull.initReportForTest(&out);

    // Night-only missing defs. Zone 0: heavy day, light night. Zone 1: light
    // day, heavy night. Under a zone-total key zone 1 would win; per-phase
    // night picks zone 0.
    clearEncounters(&t);
    setPool(&t, 0, world.PHASE_NIGHT, QUIET_INDEX, 100);
    setPool(&t, 1, world.PHASE_NIGHT, 1, 100);
    w.phase = world.PHASE_NIGHT;
    out.encounters[slot(0, world.PHASE_DAY)] = 100;
    out.encounters[slot(0, world.PHASE_NIGHT)] = 0;
    out.encounters[slot(1, world.PHASE_DAY)] = 10;
    out.encounters[slot(1, world.PHASE_NIGHT)] = 50;
    const z0 = simfull.chooseZone(&g, &out, simfull.POLICY_AGGRESSIVE);
    if (z0 != 0) {
        def.content_override = null;
        return false;
    }

    // Day-only missing defs. Same mixed counts inverted: per-phase day picks
    // zone 0 (0 day encounters) while a zone-total key would pick zone 1.
    clearEncounters(&t);
    setPool(&t, 0, world.PHASE_DAY, QUIET_INDEX, 100);
    setPool(&t, 1, world.PHASE_DAY, 1, 100);
    w.phase = world.PHASE_DAY;
    out.encounters[slot(0, world.PHASE_DAY)] = 0;
    out.encounters[slot(0, world.PHASE_NIGHT)] = 100;
    out.encounters[slot(1, world.PHASE_DAY)] = 50;
    out.encounters[slot(1, world.PHASE_NIGHT)] = 10;
    const z = simfull.chooseZone(&g, &out, simfull.POLICY_AGGRESSIVE);
    def.content_override = null;
    return z == 0;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    _ = argv;

    report("boss_rates_populated", tBossRates());
    report("hand_trace_30_day", tHandTrace30());
    report("cost_ordering", tCostOrdering());
    report("gear_band", tGearBand());
    report("boss_readiness", tBossReadiness());
    report("target_preference", tTargetPreference());
    report("missing_journal_rotation", tMissingJournalRotation());
    report("per_phase_rotation", tPerPhaseRotation());
    report("tunisteel_targeting", tTunisteelTargeting());
    report("missing_def_blocked_by_band", tMissingDefBlockedByBand());
    report("casual_rest_to_full", tCasualRestToFull());
    report("empty_zone_startup_exempt", tEmptyZoneDeadDay());
    report("post_hunt_dead_day", tPostHuntDeadDay());
    report("current_zone_empty_not_dead", tCurrentZoneEmptyNotDead());
    report("locked_rare", tLockedRare());
    report("legends_explicit_read", tLegendsRead());
    report("craft_before_refine", tCraftBeforeRefine());
    report("steel_fins_subdue", tSteelFinsSubdue());
    report("material_shortage", tMaterialShortage());
    report("cap_hit_incomplete", tCapHit());
    report("diagnostics_report_only", tDiagnosticsReportOnly());

    if (fails != 0) {
        io.write("simfull_test FAIL\n");
        os.exit(1);
    }
    io.write("simfull_test PASS\n");
}
