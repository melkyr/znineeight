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

pub const POLICY_AGGRESSIVE: i32 = 0;
pub const POLICY_CASUAL: i32 = 1;

pub const ZONE_SLOTS: usize = 9; // Z1-Z8 (0..7) + boss route (8)
pub const PHASE_SLOTS: usize = 2;
pub const TELEMETRY_SLOTS: usize = 18; // 9 zones * 2 phases
pub const BOSS_ZONE: i32 = 8;
pub const TIER_SLOTS: usize = 5; // index 1..4 used

pub const MAX_FIGHT_ACTIONS: i32 = 1000;
pub const MAX_HUNTS_PER_RUN: i32 = 64;
pub const BOSS_FIGHTS_PER_SEED: i32 = 200;
pub const BOSS_HULL_MIN: i32 = 150;
pub const BOSS_HULL_MAX: i32 = 200;

pub const FullReport = struct {
    // Completion / time.
    completed: i32,
    cap_hit: i32,
    days: i32,
    cycles: i32,
    field_phases: i32,
    ledger_dock: i32,
    ledger_travel: i32,
    ledger_fight: i32,
    ledger_rest: i32,
    ledger_refine: i32,
    ledger_upgrade: i32,
    ledger_craft: i32,
    ledger_buy: i32,
    // Completion counters + targets.
    boat_t3: i32,
    cosmetics_owned_count: i32,
    journal_unlocked_count: i32,
    legends_viewed: i32,
    boss_defeated: i32,
    days_boat_max: i32,
    days_cosmetics: i32,
    days_100: i32,
    hunts: i32,
    sales: i32,
    rare_releases: i32,
    // Telemetry: zone*2+phase.
    encounters: [TELEMETRY_SLOTS]i32,
    empty_pool_phases: [TELEMETRY_SLOTS]i32,
    phases_spent: [TELEMETRY_SLOTS]i32,
    common: [TELEMETRY_SLOTS]i32,
    named: [TELEMETRY_SLOTS]i32,
    rare: [TELEMETRY_SLOTS]i32,
    rare_reachable_locked: [TELEMETRY_SLOTS]i32,
    // Materials/parts. Part income is gross parts from fights (ids 1..13);
    // material arrays are refined materials 1..7 only. Keystones are report-only.
    part_income: [def.MAX_PARTS]i32,
    material_income: [def.MAX_MATERIALS]i32,
    material_spent: [def.MAX_MATERIALS]i32,
    // Dead days (phase based).
    dead_days: i32,
    max_gap_phases: i32,
    // Per-tier fight metrics (index 1..4).
    tier_fights: [TIER_SLOTS]i32,
    tier_actions: [TIER_SLOTS]i32,
    tier_ascents: [TIER_SLOTS]i32,
    tier_overkills: [TIER_SLOTS]i32,
    // Boss gate: Armor variant. Variants 1..4 report-only at max Hull.
    boss_kill_pm_150: i32,
    boss_kill_pm_200: i32,
    boss_variant_kill_pm: [5]i32,
    // Inputs echoed for the caller.
    seed: u32,
    policy: i32,
};

fn slot(zone: i32, phase: i32) usize {
    var p = phase;
    if (p != world.PHASE_NIGHT) p = world.PHASE_DAY;
    return @intCast(usize, zone) * 2 + @intCast(usize, p);
}

fn zeroTelemetry(a: *[TELEMETRY_SLOTS]i32) void {
    var i: usize = 0;
    while (i < TELEMETRY_SLOTS) : (i += 1) a[i] = 0;
}

fn initReport(out: *FullReport) void {
    out.completed = 0;
    out.cap_hit = 0;
    out.days = 0;
    out.cycles = 0;
    out.field_phases = 0;
    out.ledger_dock = 0;
    out.ledger_travel = 0;
    out.ledger_fight = 0;
    out.ledger_rest = 0;
    out.ledger_refine = 0;
    out.ledger_upgrade = 0;
    out.ledger_craft = 0;
    out.ledger_buy = 0;
    out.boat_t3 = 0;
    out.cosmetics_owned_count = 0;
    out.journal_unlocked_count = 0;
    out.legends_viewed = 0;
    out.boss_defeated = 0;
    out.days_boat_max = 0;
    out.days_cosmetics = 0;
    out.days_100 = 0;
    out.hunts = 0;
    out.sales = 0;
    out.rare_releases = 0;
    zeroTelemetry(&out.encounters);
    zeroTelemetry(&out.empty_pool_phases);
    zeroTelemetry(&out.phases_spent);
    zeroTelemetry(&out.common);
    zeroTelemetry(&out.named);
    zeroTelemetry(&out.rare);
    zeroTelemetry(&out.rare_reachable_locked);
    var i: usize = 0;
    while (i < def.MAX_PARTS) : (i += 1) out.part_income[i] = 0;
    i = 0;
    while (i < def.MAX_MATERIALS) : (i += 1) {
        out.material_income[i] = 0;
        out.material_spent[i] = 0;
    }
    out.dead_days = 0;
    out.max_gap_phases = 0;
    i = 0;
    while (i < TIER_SLOTS) : (i += 1) {
        out.tier_fights[i] = 0;
        out.tier_actions[i] = 0;
        out.tier_ascents[i] = 0;
        out.tier_overkills[i] = 0;
    }
    out.boss_kill_pm_150 = 0;
    out.boss_kill_pm_200 = 0;
    i = 0;
    while (i < 5) : (i += 1) out.boss_variant_kill_pm[i] = 0;
    out.seed = 0;
    out.policy = 0;
}

// ---- Small helpers -------------------------------------------------------

fn popcount(mask: u32) i32 {
    var x = mask;
    var n: i32 = 0;
    while (x != 0) {
        n += @intCast(i32, x & 1);
        x = x >> 1;
    }
    return n;
}

fn roleOf(d: i32) i32 {
    if (d < 0 or d >= creatures.defCount()) return 0;
    return creatures.defAt(d).role;
}

fn tierOf(d: i32) i32 {
    if (roleOf(d) == creatures.ROLE_BOSS) return 4;
    if (d < 19) return 1;
    if (d < 30) return 2;
    if (d < 41) return 3;
    return 4;
}

fn bossDefIndex() i32 {
    var d: i32 = 0;
    while (d < creatures.defCount()) : (d += 1) {
        if (creatures.defAt(d).role == creatures.ROLE_BOSS) return d;
    }
    return -1;
}

fn cosmeticTotal() i32 {
    return @intCast(i32, tables.cosmetics().len);
}

fn boatMaxed(g: *const def.GameState) bool {
    var i: usize = 0;
    while (i < 5) : (i += 1) {
        if (g.world.boat[i] < 3) return false;
    }
    return true;
}

fn journalUnlockedCount(g: *const def.GameState) i32 {
    var n: i32 = 0;
    var d: i32 = 0;
    while (d < creatures.defCount()) : (d += 1) {
        if (journal.journalUnlocked(&g.world, d)) n += 1;
    }
    return n;
}

// ---- Encounter opportunity (apportion + world.available) -----------------

fn clearPool(defs: *[def.MAX_ENCOUNTER]i32, weights: *[def.MAX_ENCOUNTER]i32) void {
    var i: usize = 0;
    while (i < def.MAX_ENCOUNTER) : (i += 1) {
        defs[i] = 0;
        weights[i] = 0;
    }
}

fn buildPool(g: *def.GameState, zone: i32, defs: *[def.MAX_ENCOUNTER]i32, weights: *[def.MAX_ENCOUNTER]i32) i32 {
    clearPool(defs, weights);
    if (zone < 0 or zone >= BOSS_ZONE) return 0;
    return encounter.apportion(&g.world, zone, defs, weights);
}

fn poolWeightSum(weights: *const [def.MAX_ENCOUNTER]i32, n: i32) i32 {
    var total: i32 = 0;
    var i: i32 = 0;
    while (i < n) : (i += 1) {
        total += weights[@intCast(usize, i)];
    }
    return total;
}

// Same predicate as rollEncounter: a row count with zero total weight is not
// an opportunity (rare-only pool with rareChance == 0 / full lockout).
pub fn zoneOpportunity(g: *def.GameState, zone: i32) bool {
    var defs: [def.MAX_ENCOUNTER]i32 = undefined;
    var weights: [def.MAX_ENCOUNTER]i32 = undefined;
    const n = buildPool(g, zone, &defs, &weights);
    if (n <= 0) return false;
    return poolWeightSum(&weights, n) > 0;
}

fn bossEligible(g: *const def.GameState) bool {
    if (g.world.boss_kills > 0) return false;
    if (!world.bossGateOpen(&g.world)) return false;
    const idx = bossDefIndex();
    if (idx < 0) return false;
    return true;
}

fn countLockedRare(g: *def.GameState, zone: i32) i32 {
    const rows = tables.rows(zone, g.world.phase);
    var n: i32 = 0;
    var i: usize = 0;
    while (i < rows.len) : (i += 1) {
        const d = rows[i].def_index;
        if (roleOf(d) != creatures.ROLE_RARE) continue;
        if (!world.available(&g.world, zone, d)) {
            n += 1;
        } else if (world.rareChance(&g.world, zone) == 0) {
            n += 1;
        }
    }
    return n;
}

// Evaluate every Z1-Z8 opportunity for the current phase. Updates the
// per-zone/phase empty-pool and locked-rare telemetry, returns true when at
// least one zone has a real opportunity.
fn scanOpportunities(g: *def.GameState, out: *FullReport) bool {
    var any = false;
    const p = g.world.phase;
    var z: i32 = 0;
    while (z < BOSS_ZONE) : (z += 1) {
        const s = slot(z, p);
        var defs: [def.MAX_ENCOUNTER]i32 = undefined;
        var weights: [def.MAX_ENCOUNTER]i32 = undefined;
        const n = buildPool(g, z, &defs, &weights);
        const total = if (n > 0) poolWeightSum(&weights, n) else 0;
        if (n > 0 and total > 0) {
            any = true;
        } else {
            out.empty_pool_phases[s] += 1;
        }
        out.rare_reachable_locked[s] += countLockedRare(g, z);
    }
    return any;
}

// ---- Completion / journal marking ---------------------------------------

fn updateCompletion(g: *def.GameState, out: *FullReport) void {
    out.cosmetics_owned_count = popcount(g.world.cosmetics_owned);
    out.journal_unlocked_count = journalUnlockedCount(g);
    out.boss_defeated = if (g.world.boss_kills > 0) 1 else 0;
    out.boat_t3 = if (boatMaxed(g)) 1 else 0;

    if (out.boat_t3 != 0 and out.days_boat_max == 0) {
        out.days_boat_max = g.world.cycle;
    }
    const cos_total = cosmeticTotal();
    if (cos_total > 0 and out.cosmetics_owned_count >= cos_total and out.days_cosmetics == 0) {
        out.days_cosmetics = g.world.cycle;
    }

    var done = true;
    if (out.boat_t3 == 0) done = false;
    if (out.cosmetics_owned_count < cos_total) done = false;
    if (out.journal_unlocked_count < creatures.defCount()) done = false;
    if (out.legends_viewed < 5) done = false;
    if (g.world.boss_kills <= 0) done = false;
    if (done) out.completed = 1;
}

// Journal reading is a no-cost UI action: opening an unlocked entry clears its
// "new" marker. Legend reading is a separate explicit no-cost action below.
fn markJournalRead(g: *def.GameState) void {
    var d: i32 = 0;
    while (d < creatures.defCount()) : (d += 1) {
        if (journal.journalUnlocked(&g.world, d)) {
            _ = journal.journalOpen(&g.world, d);
        }
    }
}

// Explicit no-cost read of the five Legends entries (Journal -> [L] Legends).
// It models the UI action directly rather than inferring completion from a
// hidden "all creatures seen" side effect.
pub fn readLegends(g: *def.GameState, out: *FullReport) void {
    _ = g;
    var i: i32 = 0;
    while (i < 5) : (i += 1) {
        if (out.legends_viewed < 5) out.legends_viewed += 1;
    }
}

// ---- Route choice --------------------------------------------------------

fn zoneCost(g: *def.GameState, zone: i32) i32 {
    return expedition.travelCostForZone(g, zone);
}

// Literal M15 policy: highest/lowest travel cost among Z1-Z8 that have a real
// positive-weight opportunity. The Derelict is a candidate only while the gate
// is open and it is undefeated. Ties go to the deeper zone (AGGRESSIVE) or the
// shallower zone (CASUAL); the boss route is index 8, so it wins an AGGRESSIVE
// cost tie and is CASUAL's fallback only when no hunting zone is available.
fn chooseZone(g: *def.GameState, policy: i32) i32 {
    var best: i32 = -1;
    var best_cost: i32 = 0;

    var z: i32 = 0;
    while (z < BOSS_ZONE) : (z += 1) {
        if (!zoneOpportunity(g, z)) continue;
        const cost = zoneCost(g, z);
        var take = false;
        if (best < 0) {
            take = true;
        } else if (policy == POLICY_AGGRESSIVE) {
            if (cost > best_cost) take = true;
            if (cost == best_cost and z > best) take = true;
        } else {
            if (cost < best_cost) take = true;
            if (cost == best_cost and z < best) take = true;
        }
        if (take) {
            best = z;
            best_cost = cost;
        }
    }

    if (bossEligible(g)) {
        const cost = zoneCost(g, BOSS_ZONE);
        var take = false;
        if (best < 0) {
            take = true;
        } else if (policy == POLICY_AGGRESSIVE) {
            if (cost > best_cost) take = true;
            if (cost == best_cost and BOSS_ZONE > best) take = true;
        } else {
            if (cost < best_cost) take = true;
            if (cost == best_cost and BOSS_ZONE < best) take = true;
        }
        if (take) {
            best = BOSS_ZONE;
            best_cost = cost;
        }
    }
    return best;
}

// ---- Dock pass -----------------------------------------------------------

fn snapshotMaterials(g: *const def.GameState, snap: *[def.MAX_MATERIALS]i32) void {
    var i: usize = 0;
    while (i < def.MAX_MATERIALS) : (i += 1) snap[i] = g.world.materials[i];
}

fn addMaterialSpend(g: *const def.GameState, before: *const [def.MAX_MATERIALS]i32, out: *FullReport) void {
    var i: i32 = 1;
    while (i <= economy.MAT_GLASS) : (i += 1) {
        const u: usize = @intCast(usize, i);
        if (g.world.materials[u] < before[u]) {
            out.material_spent[u] += before[u] - g.world.materials[u];
        }
    }
}

fn selectTool(g: *def.GameState) void {
    // Prefer Steel Plate (the boss/report loadout), then Brine Net, then any
    // owned tool in id order. Selection is free and never refuses.
    if (items.toolOwned(&g.world, def.TOOL_PLATE)) {
        _ = dock.dockSelectTool(g, def.TOOL_PLATE);
        return;
    }
    if (items.toolOwned(&g.world, def.TOOL_BRINE_NET)) {
        _ = dock.dockSelectTool(g, def.TOOL_BRINE_NET);
        return;
    }
    var t: i32 = 1;
    while (t <= 7) : (t += 1) {
        if (items.toolOwned(&g.world, t)) {
            _ = dock.dockSelectTool(g, t);
            return;
        }
    }
    _ = dock.dockSelectTool(g, 0);
}

fn restAtDock(g: *def.GameState, policy: i32, out: *FullReport) void {
    var do_rest = false;
    if (policy == POLICY_AGGRESSIVE) {
        if (g.world.hull < 50) do_rest = true;
    } else {
        if (g.world.hull < world.hullMax(&g.world)) do_rest = true;
    }
    if (!do_rest) return;
    expedition.restAtDock(g);
    out.ledger_rest += 1;
}

// One ordered economy pass per visit. Every refusal costs no phase and is
// simply skipped; successful Refine/Upgrade/Craft/Buy cost one phase each.
fn dockPass(g: *def.GameState, policy: i32, out: *FullReport) void {
    var m: i32 = economy.MAT_CHITIN;
    while (m <= economy.MAT_GLASS) : (m += 1) {
        const before = g.world.materials[@intCast(usize, m)];
        const rc = dock.dockRefine(g, m);
        if (rc == dock.DOCK_OK) {
            out.ledger_refine += 1;
            const after = g.world.materials[@intCast(usize, m)];
            if (after > before) out.material_income[@intCast(usize, m)] += after - before;
        }
    }

    var axis: i32 = 0;
    while (axis < 5) : (axis += 1) {
        var before: [def.MAX_MATERIALS]i32 = undefined;
        snapshotMaterials(g, &before);
        const rc = dock.dockUpgrade(g, axis);
        if (rc == dock.DOCK_OK) {
            out.ledger_upgrade += 1;
            addMaterialSpend(g, &before, out);
        }
    }

    var t: i32 = 1;
    while (t <= 7) : (t += 1) {
        if (dock.dockCraft(g, t) == dock.DOCK_OK) out.ledger_craft += 1;
    }

    var c: i32 = 0;
    while (c < cosmeticTotal()) : (c += 1) {
        if (dock.dockBuy(g, c) == dock.DOCK_OK) out.ledger_buy += 1;
    }

    selectTool(g);
    restAtDock(g, policy, out);
}

// ---- Fight / expedition --------------------------------------------------

fn copyHold(g: *const def.GameState, out: *[def.MAX_PARTS]i32) void {
    var i: usize = 0;
    while (i < def.MAX_PARTS) : (i += 1) out[i] = g.exp.hold[i];
}

fn addHoldIncome(g: *const def.GameState, before: *const [def.MAX_PARTS]i32, out: *FullReport) void {
    var i: usize = 0;
    while (i < def.MAX_PARTS) : (i += 1) {
        if (g.exp.hold[i] > before[i]) {
            out.part_income[i] += g.exp.hold[i] - before[i];
        }
    }
}

fn subdueChoiceFor(g: *const def.GameState) i32 {
    if (roleOf(g.fight.def_index) == creatures.ROLE_RARE) return expedition.SUB_RELEASE;
    return expedition.SUB_SELL;
}

fn runFight(g: *def.GameState, out: *FullReport, tier: i32) void {
    const is_boss = roleOf(g.fight.def_index) == creatures.ROLE_BOSS;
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
            action = sim_policy.choose(g, &cdef).kind;
        }

        var before: [def.MAX_PARTS]i32 = undefined;
        copyHold(g, &before);
        const phases_before = g.world.field_phases;
        expedition.expeditionStep(g, action);
        actions += 1;
        addHoldIncome(g, &before, out);

        const delta = g.world.field_phases - phases_before;
        if (delta > 0) {
            // Hull-0 ascent: +1 field phase then return travel.
            out.ledger_fight += 1;
            if (delta > 1) out.ledger_travel += delta - 1;
            const zone = g.exp.zone;
            out.phases_spent[slot(zone, g.world.phase)] += delta;
        }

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

fn runExpedition(g: *def.GameState, out: *FullReport, policy: i32) void {
    const zone = g.exp.zone;
    var fights: i32 = 0;
    var hunts: i32 = 0;

    while (g.exp.active != 0 and hunts < MAX_HUNTS_PER_RUN) : (hunts += 1) {
        if (g.world.hull <= surfaceThreshold(policy)) break;
        if (policy == POLICY_CASUAL and fights >= 1) break;
        if (g.exp.fight_index >= world.maxFights(&g.world, zone)) break;

        const is_boss = tables.zoneIsBoss(zone) != 0;
        if (is_boss) {
            if (!bossEligible(g)) break;
        } else if (!zoneOpportunity(g, zone)) {
            out.empty_pool_phases[slot(zone, g.world.phase)] += 1;
            break;
        }

        const hunt_phase = g.world.phase;
        expedition.expeditionStep(g, expedition.EXP_HUNT);
        if (g.fight.def_index == def.NO_FIGHT) {
            if (g.last_event == def.EV_HUNT_EMPTY) {
                out.empty_pool_phases[slot(zone, hunt_phase)] += 1;
            }
            break;
        }

        const idx = g.fight.def_index;
        const role = roleOf(idx);
        const s = slot(zone, hunt_phase);
        out.encounters[s] += 1;
        if (role == creatures.ROLE_COMMON) {
            out.common[s] += 1;
        } else if (role == creatures.ROLE_NAMED) {
            out.named[s] += 1;
        } else if (role == creatures.ROLE_RARE) {
            out.rare[s] += 1;
        }
        const tier = tierOf(idx);
        out.tier_fights[tier] += 1;
        out.hunts += 1;

        runFight(g, out, tier);
        fights += 1;
    }
}

fn surface(g: *def.GameState, out: *FullReport) void {
    if (g.exp.active == 0) return;
    const zone = g.exp.zone;
    const phase = g.world.phase;
    const before = g.world.field_phases;
    expedition.expeditionStep(g, expedition.EXP_SURFACE);
    const delta = g.world.field_phases - before;
    out.ledger_travel += delta;
    out.phases_spent[slot(zone, phase)] += delta;
}

// ---- Boss gate rates -----------------------------------------------------

fn runBossRate(seed: u32, hull: i32, variant: i32) i32 {
    const idx = bossDefIndex();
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
    initReport(out);
    out.seed = seed;
    out.policy = policy;

    var g: def.GameState = undefined;
    game.newGame(&g);
    g.world.rng_state = seed;

    var gap: i32 = 0;

    while (true) {
        updateCompletion(&g, out);
        if (out.completed != 0) {
            out.days_100 = g.world.cycle;
            break;
        }
        if (g.world.cycle > days_cap) {
            out.cap_hit = 1;
            break;
        }

        dockPass(&g, policy, out);
        markJournalRead(&g);
        readLegends(&g, out);
        updateCompletion(&g, out);
        if (out.completed != 0) {
            out.days_100 = g.world.cycle;
            break;
        }
        if (g.world.cycle > days_cap) {
            out.cap_hit = 1;
            break;
        }

        // A phase with no reachable Z1-Z8 encounter (and no eligible boss) is a
        // dead day: report one empty phase, advance one phase, retry.
        var ready = false;
        while (true) {
            const any_zone = scanOpportunities(&g, out);
            if (any_zone or bossEligible(&g)) {
                ready = true;
                gap = 0;
                break;
            }
            out.dead_days += 1;
            gap += 1;
            if (gap > out.max_gap_phases) out.max_gap_phases = gap;
            world.advancePhase(&g.world);
            out.ledger_dock += 1;
            if (g.world.cycle > days_cap) {
                out.cap_hit = 1;
                break;
            }
        }
        if (!ready) break;

        const zone = chooseZone(&g, policy);
        if (zone < 0) {
            // No target selected despite a ready phase: advance a dock phase so
            // the loop cannot spin forever (not counted as a dead day).
            world.advancePhase(&g.world);
            out.ledger_dock += 1;
            continue;
        }

        const phase_before = g.world.phase;
        const fp_before = g.world.field_phases;
        _ = expedition.depart(&g, zone);
        const departed = g.world.field_phases - fp_before;
        out.ledger_dock += 1;
        if (departed > 1) out.ledger_travel += departed - 1;
        out.phases_spent[slot(zone, phase_before)] += departed;

        runExpedition(&g, out, policy);
        surface(&g, out);
    }

    out.days = g.world.cycle;
    out.cycles = g.world.cycle;
    out.field_phases = g.world.field_phases;
    updateCompletion(&g, out);

    fillBossRates(seed, out);
}
