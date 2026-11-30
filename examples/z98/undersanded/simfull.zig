// simfull.zig — UNDERSANDED M15 full-run policy simulator (spec §17, §36, P36).
//
// Pure: no I/O, no rendering, no content edits. Drives the real `expedition`,
// `dock`, `world`, `encounter` and `fight` paths from `game.newGame` under one
// of two prepared player policies and records the M15 telemetry.
//
// The simulator never resolves a fight itself: field actions go through
// `expedition.expeditionStep` and fight verbs through the same entry, while the
// action choice is `sim_policy.choose` (Strike-only for the Derelict, which has
// no Resolve to break). Dock actions go through `dock.*` exactly once per visit
// in the binding order Refine -> Upgrade -> Craft -> Buy -> Select tool -> Rest.
//
// Telemetry is derived from `encounter.apportion` + `world.available`, never a
// second approximation. All arithmetic is i32; no arrays are returned (D25).
// Flat report arrays use an explicit zone*2+phase slot (D18).

const def = @import("def.zig");
const world = @import("world.zig");
const game = @import("game.zig");
const expedition = @import("expedition.zig");
const dock = @import("dock.zig");
const encounter = @import("encounter.zig");
const tables = @import("tables_t1.zig");
const creatures = @import("creatures_t1.zig");
const items = @import("items.zig");
const economy = @import("economy.zig");
const journal = @import("journal.zig");
const sim = @import("sim.zig");
const sim_policy = @import("sim_policy.zig");
const report = @import("simfull_report.zig");

pub const POLICY_AGGRESSIVE = report.POLICY_AGGRESSIVE;
pub const POLICY_CASUAL = report.POLICY_CASUAL;

pub const ZONE_SLOTS: usize = 9; // Z1-Z8 (0..7) + boss route (8)
pub const PHASE_SLOTS: usize = 2;
pub const BOSS_ZONE = report.BOSS_ZONE;

pub const MAX_FIGHT_ACTIONS: i32 = 1000;
pub const MAX_HUNTS_PER_RUN: i32 = 64;
pub const BOSS_FIGHTS_PER_SEED: i32 = 200;
pub const BOSS_HULL_MIN: i32 = 150;
pub const BOSS_HULL_MAX: i32 = 200;

pub const TELEMETRY_SLOTS = report.TELEMETRY_SLOTS;
pub const TIER_SLOTS = report.TIER_SLOTS;
pub const DIAG_MAX_IDS = report.DIAG_MAX_IDS;
pub const FullReport = report.FullReport;

// ---- Small helpers -------------------------------------------------------
pub fn initReportForTest(out: *FullReport) void { report.initReportForTest(out); }
pub fn zoneOpportunity(g: *def.GameState, zone: i32) bool { return report.zoneOpportunity(g, zone); }
pub fn bossReady(g: *const def.GameState) bool { return report.bossReady(g); }
pub fn samplePhaseForTest(w: *def.World, out: *FullReport, gap: *i32) bool { return report.samplePhaseForTest(w, out, gap); }
pub fn readLegends(g: *def.GameState, out: *FullReport) void { report.readLegends(g, out); }
pub fn diagnosticsForTest(g: *const def.GameState, out: *FullReport) void { report.diagnosticsForTest(g, out); }
pub fn preferSubdue(g: *def.GameState, cdef: *const def.CreatureDef) bool { return sim_policy.preferSubdue(g, cdef); }
pub fn fightAction(g: *def.GameState, cdef: *const def.CreatureDef) i32 { return sim_policy.fightAction(g, cdef); }



// ---- Material/part need analysis ----------------------------------------


// ---- Route choice (P38 prepared policy) ---------------------------------

fn zoneCost(g: *def.GameState, zone: i32) i32 {
    return expedition.travelCostForZone(g, zone);
}

pub fn zoneBand(zone: i32) i32 {
    if (zone < 0) return 1;
    if (zone <= 2) return 1;
    if (zone <= 4) return 2;
    if (zone <= 6) return 3;
    return 4;
}

pub fn zoneEligible(g: *const def.GameState, zone: i32) bool {
    var allowed = g.world.boat[world.BOAT_HULL] + 1;
    if (allowed > 4) allowed = 4;
    return zoneBand(zone) <= allowed;
}

fn hullNeedMask(g: *const def.GameState, mask: *[def.MAX_PARTS]i32) void {
    var i: usize = 0;
    while (i < def.MAX_PARTS) : (i += 1) mask[i] = 0;
    var tier = g.world.boat[world.BOAT_HULL] + 1;
    while (tier <= 3) : (tier += 1) {
        var cost: [3]economy.MaterialAmt = undefined;
        economy.upgradeCost(world.BOAT_HULL, tier, &cost);
        var c: usize = 0;
        while (c < cost.len) : (c += 1) {
            const kind = cost[c].kind;
            if (kind > 0 and kind < def.MAX_PARTS) {
                mask[@intCast(usize, kind)] += cost[c].amt;
            }
        }
    }
    var k: i32 = 1;
    while (k < def.MAX_PARTS) : (k += 1) {
        const u: usize = @intCast(usize, k);
        if (mask[u] <= report.stockFor(g, k)) {
            mask[u] = 0;
        } else {
            mask[u] = 1;
        }
    }
}

fn betterZone(policy: i32, z: i32, cost: i32, best: i32, best_cost: i32) bool {
    if (best < 0) return true;
    if (policy == POLICY_AGGRESSIVE) {
        if (cost > best_cost) return true;
        if (cost == best_cost and z > best) return true;
    } else {
        if (cost < best_cost) return true;
        if (cost == best_cost and z < best) return true;
    }
    return false;
}

// Prepared target choice (P38/P39/P41): eligible Z1-Z8 only. If any missing
// journal def is available, rotate to such a zone with the fewest recorded
// encounters. Otherwise prefer needed tool drops, then needed upgrade drops,
// then cost order. If a missing def sits in a band-blocked zone, first target
// Hull-upgrade drops that raise the safety band. Boss only when bossReady().
pub fn chooseZone(g: *def.GameState, out: *const FullReport, policy: i32) i32 {
    var up_need: [def.MAX_PARTS]i32 = undefined;
    var tool_need: [def.MAX_PARTS]i32 = undefined;
    var hull_need: [def.MAX_PARTS]i32 = undefined;
    sim_policy.upgradeNeedMask(g, &up_need);
    sim_policy.toolNeedMask(g, &tool_need);
    hullNeedMask(g, &hull_need);

    var opp: [8]bool = undefined;
    var missing: [8]i32 = undefined;
    var tool_count: [8]i32 = undefined;
    var up_count: [8]i32 = undefined;
    var hull_count: [8]i32 = undefined;
    var any_missing = false;
    var any_tool = false;
    var any_up = false;
    var any_hull = false;
    var blocked_missing = false;

    var z: i32 = 0;
    while (z < BOSS_ZONE) : (z += 1) {
        const zu: usize = @intCast(usize, z);
        opp[zu] = false;
        missing[zu] = 0;
        tool_count[zu] = 0;
        up_count[zu] = 0;
        hull_count[zu] = 0;
        var defs: [def.MAX_ENCOUNTER]i32 = undefined;
        var weights: [def.MAX_ENCOUNTER]i32 = undefined;
        const n = report.buildPool(g, z, &defs, &weights);
        const has_opp = n > 0 and report.poolWeightSum(&weights, n) > 0;
        if (!has_opp) continue;

        var i: i32 = 0;
        while (i < n) : (i += 1) {
            const d = defs[@intCast(usize, i)];
            if (weights[@intCast(usize, i)] <= 0) continue;
            if (!journal.journalUnlocked(&g.world, d)) missing[zu] += 1;
        }

        if (!zoneEligible(g, z)) {
            if (missing[zu] > 0) blocked_missing = true;
            continue;
        }
        opp[zu] = true;
        i = 0;
        while (i < n) : (i += 1) {
            const d = defs[@intCast(usize, i)];
            if (weights[@intCast(usize, i)] <= 0) continue;
            var poolc = creatures.defAt(d);
            if (sim_policy.dropInMask(&poolc, &tool_need)) tool_count[zu] += 1;
            if (sim_policy.dropInMask(&poolc, &up_need)) up_count[zu] += 1;
            if (sim_policy.dropInMask(&poolc, &hull_need)) hull_count[zu] += 1;
        }
        if (missing[zu] > 0) any_missing = true;
        if (tool_count[zu] > 0) any_tool = true;
        if (up_count[zu] > 0) any_up = true;
        if (hull_count[zu] > 0) any_hull = true;
    }

    if (report.bossReady(g)) return BOSS_ZONE;

    var best: i32 = -1;
    var best_cost: i32 = 0;

    // P41: missing-journal rotation by fewest recorded encounters.
    if (any_missing) {
        var best_enc: i32 = 0;
        z = 0;
        while (z < BOSS_ZONE) : (z += 1) {
            const zu: usize = @intCast(usize, z);
            if (!opp[zu] or missing[zu] <= 0) continue;
            // P41 correction: rotate on the current phase's recorded
            // encounters, not the zone's day+night total.
            const enc = out.encounters[report.slot(z, g.world.phase)];
            const cost = zoneCost(g, z);
            var take = false;
            if (best < 0) {
                take = true;
            } else if (enc < best_enc) {
                take = true;
            } else if (enc == best_enc and betterZone(policy, z, cost, best, best_cost)) {
                take = true;
            }
            if (take) {
                best = z;
                best_enc = enc;
                best_cost = cost;
            }
        }
        return best;
    }

    var filter: i32 = 0;
    if (blocked_missing and any_hull) {
        filter = 4;
    } else if (any_tool) {
        filter = 2;
    } else if (any_up) {
        filter = 3;
    }

    z = 0;
    while (z < BOSS_ZONE) : (z += 1) {
        const zu: usize = @intCast(usize, z);
        if (!opp[zu]) continue;
        if (filter == 2 and tool_count[zu] <= 0) continue;
        if (filter == 3 and up_count[zu] <= 0) continue;
        if (filter == 4 and hull_count[zu] <= 0) continue;
        const cost = zoneCost(g, z);
        if (betterZone(policy, z, cost, best, best_cost)) {
            best = z;
            best_cost = cost;
        }
    }
    return best;
}

// First available target in the chosen zone supplies the prepared counter tool.
pub fn plannedTool(g: *def.GameState, zone: i32) i32 {
    if (zone == BOSS_ZONE) return def.TOOL_PLATE;
    var defs: [def.MAX_ENCOUNTER]i32 = undefined;
    var weights: [def.MAX_ENCOUNTER]i32 = undefined;
    const n = report.buildPool(g, zone, &defs, &weights);
    var i: i32 = 0;
    while (i < n) : (i += 1) {
        if (weights[@intCast(usize, i)] <= 0) continue;
        var cdef = creatures.defAt(defs[@intCast(usize, i)]);
        return sim_policy.counterTool(&cdef);
    }
    return def.TOOL_PLATE;
}

fn selectToolFor(g: *def.GameState, zone: i32) void {
    var tool = plannedTool(g, zone);
    if (!items.toolOwned(&g.world, tool)) {
        if (items.toolOwned(&g.world, def.TOOL_PLATE)) {
            tool = def.TOOL_PLATE;
        } else {
            tool = 0;
        }
    }
    _ = dock.dockSelectTool(g, tool);
}

// ---- Dock pass -----------------------------------------------------------



// P40: AGGRESSIVE rests at dock until current Hull reaches
// min(150, hullMax) before every departure; CASUAL rests to full (report-only
// control). Each successful dock Rest costs one phase.
pub fn dockRest(g: *def.GameState, policy: i32, out: *FullReport) void {
    const mx = world.hullMax(&g.world);
    var target = mx;
    if (policy == POLICY_AGGRESSIVE and target > 150) target = 150;
    while (g.world.hull < target) {
        expedition.restAtDock(g);
        out.ledger_rest += 1;
    }
}

// One ordered economy pass per visit: Craft -> Refine -> Upgrade -> Buy.
// Craft runs first so tool recipes are not consumed by refining. Tool
// selection and Rest are the later pass stages, called by the main loop once
// the prepared target zone is known.
fn dockEconomy(g: *def.GameState, out: *FullReport, gap: *i32) void {
    var t: i32 = 1;
    while (t <= 7) : (t += 1) {
        var w0 = g.world;
        if (dock.dockCraft(g, t) == dock.DOCK_OK) {
            out.ledger_craft += 1;
            report.trackPhases(g, out, gap, &w0);
        }
    }

    var m: i32 = economy.MAT_CHITIN;
    while (m <= economy.MAT_GLASS) : (m += 1) {
        var w0 = g.world;
        const before = g.world.materials[@intCast(usize, m)];
        const rc = dock.dockRefine(g, m);
        if (rc == dock.DOCK_OK) {
            out.ledger_refine += 1;
            const after = g.world.materials[@intCast(usize, m)];
            if (after > before) out.material_income[@intCast(usize, m)] += after - before;
            report.trackPhases(g, out, gap, &w0);
        }
    }

    var axis: i32 = 0;
    while (axis < 5) : (axis += 1) {
        var before: [def.MAX_MATERIALS]i32 = undefined;
        report.snapshotMaterials(g, &before);
        var w0 = g.world;
        const rc = dock.dockUpgrade(g, axis);
        if (rc == dock.DOCK_OK) {
            out.ledger_upgrade += 1;
            report.addMaterialSpend(g, &before, out);
            report.trackPhases(g, out, gap, &w0);
        }
    }

    var c: i32 = 0;
    while (c < report.cosmeticTotal()) : (c += 1) {
        var w0 = g.world;
        if (dock.dockBuy(g, c) == dock.DOCK_OK) {
            out.ledger_buy += 1;
            report.trackPhases(g, out, gap, &w0);
        }
    }
}

pub fn dockEconomyForTest(g: *def.GameState, out: *FullReport, gap: *i32) void {
    dockEconomy(g, out, gap);
}

// ---- Fight / expedition --------------------------------------------------



fn subdueChoiceFor(g: *const def.GameState) i32 {
    if (report.roleOf(g.fight.def_index) == creatures.ROLE_RARE) return expedition.SUB_RELEASE;
    return expedition.SUB_SELL;
}

fn runFight(g: *def.GameState, out: *FullReport, tier: i32, gap: *i32) void {
    const is_boss = report.roleOf(g.fight.def_index) == creatures.ROLE_BOSS;
    var actions: i32 = 0;
    var ascended = false;
    var steps: i32 = 0;

    while (steps < MAX_FIGHT_ACTIONS) : (steps += 1) {
        if (g.exp.active == 0) break;

        // Pending Subdue: loot is already in the hold; Release rare / Sell other.
        if (g.fight.outcome == def.OUT_SUBDUE and g.fight.def_index != def.NO_FIGHT) {
            const choice = subdueChoiceFor(g);
            expedition.expeditionStep(g, choice);
            if (choice == expedition.SUB_RELEASE) {
                out.rare_releases += 1;
            } else {
                out.sales += 1;
            }
            break;
        }

        if (g.fight.def_index == def.NO_FIGHT) break;
        if (!expedition.isInFight(g)) break;

        var action: i32 = def.ACT_STRIKE;
        if (!is_boss) {
            var cdef = creatures.defAt(g.fight.def_index);
            action = sim_policy.fightAction(g, &cdef);
        }

        var before: [def.MAX_PARTS]i32 = undefined;
        report.copyHold(g, &before);
        var w0 = g.world;
        expedition.expeditionStep(g, action);
        actions += 1;
        report.addHoldIncome(g, &before, out);

        const delta = g.world.field_phases - w0.field_phases;
        if (delta > 0) {
            // Hull-0 ascent: +1 field phase then return travel.
            out.ledger_fight += 1;
            if (delta > 1) out.ledger_travel += delta - 1;
            const zone = g.exp.zone;
            out.phases_spent[report.slot(zone, g.world.phase)] += delta;
        }
        report.trackPhases(g, out, gap, &w0);

        if (g.fight.hull <= 0 or g.world.hull <= 0) {
            ascended = true;
            break;
        }
        if (g.exp.active == 0) break;
        if (g.fight.def_index == def.NO_FIGHT) break;
        if (g.fight.outcome != def.OUT_ONGOING and g.fight.outcome != def.OUT_SUBDUE) break;
    }

    out.tier_actions[tier] += actions;
    if (ascended) out.tier_ascents[tier] += 1;
    if (g.fight.outcome == def.OUT_OVERKILL) out.tier_overkills[tier] += 1;
}

fn surfaceThreshold(policy: i32) i32 {
    if (policy == POLICY_AGGRESSIVE) return 25;
    return 50;
}

fn runExpedition(g: *def.GameState, out: *FullReport, policy: i32, gap: *i32) void {
    const zone = g.exp.zone;
    var fights: i32 = 0;
    var hunts: i32 = 0;

    while (g.exp.active != 0 and hunts < MAX_HUNTS_PER_RUN) : (hunts += 1) {
        if (g.world.hull <= surfaceThreshold(policy)) break;
        if (policy == POLICY_CASUAL and fights >= 1) break;
        if (g.exp.fight_index >= world.maxFights(&g.world, zone)) break;

        const is_boss = tables.zoneIsBoss(zone) != 0;
        if (is_boss) {
            if (!report.bossEligible(g)) break;
        } else if (!report.zoneOpportunity(g, zone)) {
            break;
        }

        const hunt_phase = g.world.phase;
        expedition.expeditionStep(g, expedition.EXP_HUNT);
        if (g.fight.def_index == def.NO_FIGHT) break;

        const idx = g.fight.def_index;
        const role = report.roleOf(idx);
        const s = report.slot(zone, hunt_phase);
        out.encounters[s] += 1;
        if (role == creatures.ROLE_COMMON) {
            out.common[s] += 1;
        } else if (role == creatures.ROLE_NAMED) {
            out.named[s] += 1;
        } else if (role == creatures.ROLE_RARE) {
            out.rare[s] += 1;
        }
        const tier = report.tierOf(idx);
        out.tier_fights[tier] += 1;
        out.hunts += 1;
        if (out.hunts == 1) {
            // The first Hunt phase itself was entered before accounting began.
            _ = report.samplePhase(&g.world, out, gap);
        }

        runFight(g, out, tier, gap);
        fights += 1;
    }
}

fn surface(g: *def.GameState, out: *FullReport, gap: *i32) void {
    if (g.exp.active == 0) return;
    const zone = g.exp.zone;
    const phase = g.world.phase;
    var w0 = g.world;
    expedition.expeditionStep(g, expedition.EXP_SURFACE);
    const delta = g.world.field_phases - w0.field_phases;
    out.ledger_travel += delta;
    out.phases_spent[report.slot(zone, phase)] += delta;
    report.trackPhases(g, out, gap, &w0);
}

// ---- Boss gate rates -----------------------------------------------------

fn runBossRate(seed: u32, hull: i32, variant: i32) i32 {
    const idx = report.bossDefIndex();
    if (idx < 0) return 0;
    var opts = sim.defaultOptions();
    opts.boss = 1;
    opts.variant = variant;
    opts.tool = def.TOOL_PLATE;
    const r = sim.runSimOptions(idx, BOSS_FIGHTS_PER_SEED, seed, hull, opts);
    const kills = r.kill + r.overkill;
    return kills * 1000 / BOSS_FIGHTS_PER_SEED;
}

fn fillBossRates(seed: u32, out: *FullReport) void {
    out.boss_kill_pm_150 = runBossRate(seed, BOSS_HULL_MIN, 0);
    out.boss_kill_pm_200 = runBossRate(seed, BOSS_HULL_MAX, 0);
    var v: i32 = 0;
    while (v < 5) : (v += 1) {
        out.boss_variant_kill_pm[@intCast(usize, v)] = runBossRate(seed, BOSS_HULL_MAX, v);
    }
}

// ---- Entry ---------------------------------------------------------------

pub fn simFull(days_cap: i32, seed: u32, policy: i32, out: *FullReport) void {
    report.initReport(out);
    out.seed = seed;
    out.policy = policy;

    var g: def.GameState = undefined;
    game.newGame(&g);
    g.world.rng_state = seed;

    var gap: i32 = 0;
    _ = report.samplePhase(&g.world, out, &gap);

    while (true) {
        report.updateCompletion(&g, out);
        if (out.completed != 0) {
            out.days_100 = g.world.cycle;
            break;
        }
        if (g.world.cycle > days_cap) {
            out.cap_hit = 1;
            break;
        }

        dockEconomy(&g, out, &gap);
        report.markJournalRead(&g);
        report.readLegends(&g, out);
        report.updateCompletion(&g, out);
        if (out.completed != 0) {
            out.days_100 = g.world.cycle;
            break;
        }
        if (g.world.cycle > days_cap) {
            out.cap_hit = 1;
            break;
        }

        // No legal prepared target (empty band, no ready boss): report a phase,
        // advance one phase and retry. Dead-day telemetry is handled by the
        // per-phase sampler, never by this loop.
        var zone: i32 = -1;
        while (true) {
            zone = chooseZone(&g, out, policy);
            if (zone >= 0) break;
            var w0 = g.world;
            world.advancePhase(&g.world);
            out.ledger_dock += 1;
            report.trackPhases(&g, out, &gap, &w0);
            if (g.world.cycle > days_cap) {
                out.cap_hit = 1;
                break;
            }
        }
        if (out.cap_hit != 0) break;

        selectToolFor(&g, zone);
        var wr = g.world;
        dockRest(&g, policy, out);
        report.trackPhases(&g, out, &gap, &wr);
        if (g.world.cycle > days_cap) {
            out.cap_hit = 1;
            break;
        }

        // Rest may have changed the phase/availability; keep the chosen zone
        // only while it still has an opportunity, then re-select the tool.
        if (zone != BOSS_ZONE and !report.zoneOpportunity(&g, zone)) {
            zone = chooseZone(&g, out, policy);
            if (zone < 0) continue;
            selectToolFor(&g, zone);
        }

        const phase_before = g.world.phase;
        var wd = g.world;
        _ = expedition.depart(&g, zone);
        const departed = g.world.field_phases - wd.field_phases;
        out.ledger_dock += 1;
        if (departed > 1) out.ledger_travel += departed - 1;
        out.phases_spent[report.slot(zone, phase_before)] += departed;
        report.trackPhases(&g, out, &gap, &wd);

        runExpedition(&g, out, policy, &gap);
        surface(&g, out, &gap);
    }

    out.days = g.world.cycle;
    out.cycles = g.world.cycle;
    out.field_phases = g.world.field_phases;
    report.updateCompletion(&g, out);

    fillBossRates(seed, out);
}
