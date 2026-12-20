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
const def = @import("../def.zig");
const world = @import("../world.zig");
const game = @import("../game.zig");
const journal = @import("../journal.zig");
const creatures = @import("../creatures_t1.zig");
const tables = @import("../tables_t1.zig");
const simfull = @import("../simfull.zig");
const fight = @import("../fight.zig");
const fixtures = @import("simfull_fixtures.zig");

const QUIET_INDEX = fixtures.QUIET_INDEX;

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
    if (!fixtures.loadBase()) return false;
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
    if (!fixtures.loadBase()) return false;
    var t = fixtures.base_tables;
    fixtures.makeQuietFixture(&t, true);
    var d1 = fixtures.quietDef(&t.defs[1], false);
    t.defs[1] = d1;
    t.def_count = 2;
    fixtures.setPool(&t, 1, world.PHASE_DAY, 1, 100);
    fixtures.setPool(&t, 1, world.PHASE_NIGHT, 1, 100);
    fixtures.setZoneCosts(&t, 1, 2);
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
    if (!fixtures.loadBase()) return false;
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
    if (!fixtures.loadBase()) return false;
    var t = fixtures.base_tables;
    fixtures.makeQuietFixture(&t, false);
    fixtures.setPool(&t, 1, world.PHASE_DAY, QUIET_INDEX, 100);
    fixtures.setPool(&t, 1, world.PHASE_NIGHT, QUIET_INDEX, 100);
    fixtures.setZoneCosts(&t, 1, 1);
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
    if (r.empty_pool_phases[fixtures.slot(0, w.phase)] <= 0) return false;
    if (r.empty_pool_phases[fixtures.slot(1, w.phase)] != 0) return false;
    return true;
}

// Diagnostic fields are populated from state and computing them mutates no
// gameplay field (fixtures.report-only).
fn tDiagnosticsReportOnly() bool {
    if (!fixtures.loadBase()) return false;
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
    if (!fixtures.loadBase()) return false;
    var t = fixtures.base_tables;
    fixtures.makeQuietFixture(&t, false);
    var d1 = fixtures.quietDef(&t.defs[1], false);
    t.defs[1] = d1;
    t.def_count = 2;
    fixtures.setPool(&t, 7, world.PHASE_DAY, 1, 100);
    fixtures.setPool(&t, 7, world.PHASE_NIGHT, 1, 100);
    t.zone_cost[7] = 5;
    def.content_override = &t;

    var g: def.GameState = undefined;
    game.newGame(&g);
    const w = &g.world;
    w.boat[world.BOAT_HULL] = 3;
    var out: simfull.FullReport = undefined;
    simfull.initReportForTest(&out);

    out.encounters[fixtures.slot(7, world.PHASE_DAY)] = 10;
    if (simfull.chooseZone(&g, &out, simfull.POLICY_AGGRESSIVE) != 0) {
        def.content_override = null;
        return false;
    }
    out.encounters[fixtures.slot(0, world.PHASE_DAY)] = 20;
    out.encounters[fixtures.slot(7, world.PHASE_DAY)] = 10;
    const z = simfull.chooseZone(&g, &out, simfull.POLICY_AGGRESSIVE);
    def.content_override = null;
    return z == 7;
}

// P41: when only Tunisteel (def 5, Z2) is missing, rotate to Z2 even though
// Z8 has a higher travel cost and a camped encounter count.
fn tTunisteelTargeting() bool {
    if (!fixtures.loadBase()) return false;
    var t = fixtures.base_tables;
    fixtures.clearEncounters(&t);
    fixtures.setPool(&t, 1, world.PHASE_DAY, 5, 100);
    fixtures.setPool(&t, 7, world.PHASE_DAY, QUIET_INDEX, 100);
    fixtures.setPool(&t, 7, world.PHASE_NIGHT, QUIET_INDEX, 100);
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
    out.encounters[fixtures.slot(7, world.PHASE_DAY)] = 10;

    const z = simfull.chooseZone(&g, &out, simfull.POLICY_AGGRESSIVE);
    def.content_override = null;
    return z == 1;
}

// P41 fallback: a missing Z8 def blocked by the safety band makes the
// simulator target Hull-upgrade drops (which raise the band) before an
// otherwise-preferred tool drop.
fn tMissingDefBlockedByBand() bool {
    if (!fixtures.loadBase()) return false;
    var t = fixtures.base_tables;
    fixtures.makeQuietFixture(&t, true); // def 0 drops part 1 (Hull T1 material)
    var d1 = fixtures.quietDef(&t.defs[1], false);
    t.defs[1] = d1;
    var d2 = fixtures.quietDef(&t.defs[2], false);
    d2.sub[0] = def.DropLine{ .part = 5, .count = 1 };
    t.defs[2] = d2;
    t.def_count = 3;
    fixtures.setPool(&t, 1, world.PHASE_DAY, 2, 100);
    fixtures.setPool(&t, 1, world.PHASE_NIGHT, 2, 100);
    fixtures.setPool(&t, 7, world.PHASE_DAY, 1, 100);
    fixtures.setPool(&t, 7, world.PHASE_NIGHT, 1, 100);
    fixtures.setZoneCosts(&t, 1, 1);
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
    if (!fixtures.loadBase()) return false;
    var t = fixtures.base_tables;
    fixtures.makeQuietFixture(&t, false);
    var d1 = fixtures.quietDef(&t.defs[1], false);
    t.defs[1] = d1;
    t.def_count = 2;
    fixtures.setZoneCosts(&t, 1, 1);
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
    fixtures.clearEncounters(&t);
    fixtures.setPool(&t, 0, world.PHASE_NIGHT, QUIET_INDEX, 100);
    fixtures.setPool(&t, 1, world.PHASE_NIGHT, 1, 100);
    w.phase = world.PHASE_NIGHT;
    out.encounters[fixtures.slot(0, world.PHASE_DAY)] = 100;
    out.encounters[fixtures.slot(0, world.PHASE_NIGHT)] = 0;
    out.encounters[fixtures.slot(1, world.PHASE_DAY)] = 10;
    out.encounters[fixtures.slot(1, world.PHASE_NIGHT)] = 50;
    const z0 = simfull.chooseZone(&g, &out, simfull.POLICY_AGGRESSIVE);
    if (z0 != 0) {
        def.content_override = null;
        return false;
    }

    // Day-only missing defs. Same mixed counts inverted: per-phase day picks
    // zone 0 (0 day encounters) while a zone-total key would pick zone 1.
    fixtures.clearEncounters(&t);
    fixtures.setPool(&t, 0, world.PHASE_DAY, QUIET_INDEX, 100);
    fixtures.setPool(&t, 1, world.PHASE_DAY, 1, 100);
    w.phase = world.PHASE_DAY;
    out.encounters[fixtures.slot(0, world.PHASE_DAY)] = 0;
    out.encounters[fixtures.slot(0, world.PHASE_NIGHT)] = 100;
    out.encounters[fixtures.slot(1, world.PHASE_DAY)] = 50;
    out.encounters[fixtures.slot(1, world.PHASE_NIGHT)] = 10;
    const z = simfull.chooseZone(&g, &out, simfull.POLICY_AGGRESSIVE);
    def.content_override = null;
    return z == 0;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    _ = argv;

    fixtures.report("boss_rates_populated", fixtures.tBossRates());
    fixtures.report("hand_trace_30_day", fixtures.tHandTrace30());
    fixtures.report("cost_ordering", fixtures.tCostOrdering());
    fixtures.report("gear_band", tGearBand());
    fixtures.report("boss_readiness", tBossReadiness());
    fixtures.report("target_preference", tTargetPreference());
    fixtures.report("missing_journal_rotation", tMissingJournalRotation());
    fixtures.report("per_phase_rotation", tPerPhaseRotation());
    fixtures.report("tunisteel_targeting", tTunisteelTargeting());
    fixtures.report("missing_def_blocked_by_band", tMissingDefBlockedByBand());
    fixtures.report("casual_rest_to_full", tCasualRestToFull());
    fixtures.report("empty_zone_startup_exempt", fixtures.tEmptyZoneDeadDay());
    fixtures.report("post_hunt_dead_day", fixtures.tPostHuntDeadDay());
    fixtures.report("current_zone_empty_not_dead", tCurrentZoneEmptyNotDead());
    fixtures.report("locked_rare", fixtures.tLockedRare());
    fixtures.report("legends_explicit_read", fixtures.tLegendsRead());
    fixtures.report("craft_before_refine", tCraftBeforeRefine());
    fixtures.report("steel_fins_subdue", tSteelFinsSubdue());
    fixtures.report("material_shortage", fixtures.tMaterialShortage());
    fixtures.report("cap_hit_incomplete", fixtures.tCapHit());
    fixtures.report("diagnostics_report_only", tDiagnosticsReportOnly());

    if (fixtures.fails != 0) {
        io.write("simfull_test FAIL\n");
        os.exit(1);
    }
    io.write("simfull_test PASS\n");
}
