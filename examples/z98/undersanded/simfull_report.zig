// simfull_report.zig — UNDERSANDED M15 simulator report state and diagnostics.
//
// `FullReport`, zero/init, completion/diagnostic snapshots and the small
// material-need helpers shared with the simulator. Pure: reads state only;
// diagnostics never mutate gameplay.

const def = @import("def.zig");
const world = @import("world.zig");
const creatures = @import("creatures_t1.zig");
const tables = @import("tables_t1.zig");
const items = @import("items.zig");
const economy = @import("economy.zig");
const journal = @import("journal.zig");
const encounter = @import("encounter.zig");

pub const POLICY_AGGRESSIVE: i32 = 0;
pub const POLICY_CASUAL: i32 = 1;

pub const BOSS_ZONE: i32 = 8;
pub const TELEMETRY_SLOTS: usize = 18; // 9 zones * 2 phases
pub const TIER_SLOTS: usize = 5; // index 1..4 used
pub const DIAG_MAX_IDS: usize = 16;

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
    // Dead days (phase based), after the first Hunt.
    dead_days: i32,
    max_gap_phases: i32,
    startup_dead_exempt: i32,
    // Per-tier fight metrics (index 1..4).
    tier_fights: [TIER_SLOTS]i32,
    tier_actions: [TIER_SLOTS]i32,
    tier_ascents: [TIER_SLOTS]i32,
    tier_overkills: [TIER_SLOTS]i32,
    // Boss gate: Armor variant. Variants 1..4 report-only at max Hull.
    boss_kill_pm_150: i32,
    boss_kill_pm_200: i32,
    boss_variant_kill_pm: [5]i32,
    // Diagnostic-only fields (report-only; no gate/behavior effect).
    diag_first_unmet: i32,
    boat_tiers: [5]i32,
    missing_journal_count: i32,
    missing_journal_ids: [DIAG_MAX_IDS]i32,
    unowned_tool_count: i32,
    unowned_tool_ids: [def.MAX_TOOLS]i32,
    short_part_count: i32,
    short_part_ids: [DIAG_MAX_IDS]i32,
    short_upgrade: [DIAG_MAX_IDS]i32,
    short_tool: [DIAG_MAX_IDS]i32,
    // Inputs echoed for the caller.
    seed: u32,
    policy: i32,
};

fn zeroTelemetry(a: *[TELEMETRY_SLOTS]i32) void {
    var i: usize = 0;
    while (i < TELEMETRY_SLOTS) : (i += 1) a[i] = 0;
}

pub fn initReport(out: *FullReport) void {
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
    out.startup_dead_exempt = 0;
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
    out.diag_first_unmet = 0;
    i = 0;
    while (i < 5) : (i += 1) out.boat_tiers[i] = 0;
    out.missing_journal_count = 0;
    i = 0;
    while (i < DIAG_MAX_IDS) : (i += 1) out.missing_journal_ids[i] = 0;
    out.unowned_tool_count = 0;
    i = 0;
    while (i < def.MAX_TOOLS) : (i += 1) out.unowned_tool_ids[i] = 0;
    out.short_part_count = 0;
    i = 0;
    while (i < DIAG_MAX_IDS) : (i += 1) {
        out.short_part_ids[i] = 0;
        out.short_upgrade[i] = 0;
        out.short_tool[i] = 0;
    }
    out.seed = 0;
    out.policy = 0;
}

fn popcount(mask: u32) i32 {
    var x = mask;
    var n: i32 = 0;
    while (x != 0) {
        n += @intCast(i32, x & 1);
        x = x >> 1;
    }
    return n;
}

pub fn boatMaxed(g: *const def.GameState) bool {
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

pub fn cosmeticTotal() i32 {
    return @intCast(i32, tables.cosmetics().len);
}

pub fn stockFor(g: *const def.GameState, kind: i32) i32 {
    if (kind <= 0 or kind >= def.MAX_PARTS) return 0;
    if (kind <= economy.MAT_GLASS) {
        return g.world.materials[@intCast(usize, kind)];
    }
    return g.exp.hold[@intCast(usize, kind)];
}

pub fn upgradeNeedRaw(g: *const def.GameState, raw: *[def.MAX_PARTS]i32) void {
    var i: usize = 0;
    while (i < def.MAX_PARTS) : (i += 1) raw[i] = 0;
    var axis: i32 = 0;
    while (axis < 5) : (axis += 1) {
        var tier = g.world.boat[@intCast(usize, axis)] + 1;
        while (tier <= 3) : (tier += 1) {
            var cost: [3]economy.MaterialAmt = undefined;
            economy.upgradeCost(axis, tier, &cost);
            var c: usize = 0;
            while (c < cost.len) : (c += 1) {
                const kind = cost[c].kind;
                if (kind > 0 and kind < def.MAX_PARTS) {
                    raw[@intCast(usize, kind)] += cost[c].amt;
                }
            }
        }
    }
}

pub fn toolNeedRaw(g: *const def.GameState, raw: *[def.MAX_PARTS]i32) void {
    var i: usize = 0;
    while (i < def.MAX_PARTS) : (i += 1) raw[i] = 0;
    const rows = tables.tools();
    var r: usize = 0;
    while (r < rows.len) : (r += 1) {
        if (items.toolOwned(&g.world, rows[r].id)) continue;
        var c: usize = 0;
        while (c < rows[r].cost.len) : (c += 1) {
            const kind = rows[r].cost[c].kind;
            const amt = rows[r].cost[c].amt;
            if (kind > 0 and kind < def.MAX_PARTS and amt > 0) {
                raw[@intCast(usize, kind)] += amt;
            }
        }
    }
}

pub fn updateCompletion(g: *def.GameState, out: *FullReport) void {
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
    updateDiagnostics(g, out);
}

// Diagnostic-only snapshot (P-c82dc596). Reads state, never writes gameplay.
pub fn updateDiagnostics(g: *const def.GameState, out: *FullReport) void {
    var i: usize = 0;
    while (i < 5) : (i += 1) out.boat_tiers[i] = g.world.boat[i];

    out.missing_journal_count = 0;
    i = 0;
    while (i < DIAG_MAX_IDS) : (i += 1) out.missing_journal_ids[i] = 0;
    var missing: i32 = 0;
    var d: i32 = 0;
    while (d < creatures.defCount()) : (d += 1) {
        if (journal.journalUnlocked(&g.world, d)) continue;
        if (missing < @intCast(i32, DIAG_MAX_IDS)) {
            out.missing_journal_ids[@intCast(usize, missing)] = d;
        }
        missing += 1;
    }
    out.missing_journal_count = missing;

    out.unowned_tool_count = 0;
    i = 0;
    while (i < def.MAX_TOOLS) : (i += 1) out.unowned_tool_ids[i] = 0;
    const rows = tables.tools();
    var r: usize = 0;
    var unowned: i32 = 0;
    while (r < rows.len) : (r += 1) {
        if (items.toolOwned(&g.world, rows[r].id)) continue;
        if (unowned < @intCast(i32, def.MAX_TOOLS)) {
            out.unowned_tool_ids[@intCast(usize, unowned)] = rows[r].id;
        }
        unowned += 1;
    }
    out.unowned_tool_count = unowned;

    var up: [def.MAX_PARTS]i32 = undefined;
    var tool: [def.MAX_PARTS]i32 = undefined;
    upgradeNeedRaw(g, &up);
    toolNeedRaw(g, &tool);
    out.short_part_count = 0;
    i = 0;
    while (i < DIAG_MAX_IDS) : (i += 1) {
        out.short_part_ids[i] = 0;
        out.short_upgrade[i] = 0;
        out.short_tool[i] = 0;
    }
    var shorts: i32 = 0;
    var k: i32 = 1;
    while (k < def.MAX_PARTS) : (k += 1) {
        const u: usize = @intCast(usize, k);
        var us = up[u] - stockFor(g, k);
        var ts = tool[u] - g.exp.hold[u];
        if (us < 0) us = 0;
        if (ts < 0) ts = 0;
        if (us > 0 or ts > 0) {
            if (shorts < @intCast(i32, DIAG_MAX_IDS)) {
                const si: usize = @intCast(usize, shorts);
                out.short_part_ids[si] = k;
                out.short_upgrade[si] = us;
                out.short_tool[si] = ts;
            }
            shorts += 1;
        }
    }
    out.short_part_count = shorts;

    var first: i32 = 0;
    if (!boatMaxed(g)) first = 1;
    if (first == 0 and out.cosmetics_owned_count < cosmeticTotal()) first = 2;
    if (first == 0 and out.journal_unlocked_count < creatures.defCount()) first = 3;
    if (first == 0 and out.legends_viewed < 5) first = 4;
    if (first == 0 and g.world.boss_kills <= 0) first = 5;
    out.diag_first_unmet = first;
}

// ---- Telemetry / state predicates ---------------------------------------

pub fn slot(zone: i32, phase: i32) usize {
    var p = phase;
    if (p != world.PHASE_NIGHT) p = world.PHASE_DAY;
    return @intCast(usize, zone) * 2 + @intCast(usize, p);
}

pub fn initReportForTest(out: *FullReport) void {
    initReport(out);
}

pub fn roleOf(d: i32) i32 {
    if (d < 0 or d >= creatures.defCount()) return 0;
    return creatures.defAt(d).role;
}

pub fn tierOf(d: i32) i32 {
    if (roleOf(d) == creatures.ROLE_BOSS) return 4;
    if (d < 19) return 1;
    if (d < 30) return 2;
    if (d < 41) return 3;
    return 4;
}

pub fn bossDefIndex() i32 {
    var d: i32 = 0;
    while (d < creatures.defCount()) : (d += 1) {
        if (creatures.defAt(d).role == creatures.ROLE_BOSS) return d;
    }
    return -1;
}

fn seenBit(w: *const def.World, d: i32) bool {
    if (d < 0 or d >= def.MAX_CREATURES) return false;
    const word: usize = @intCast(usize, d / 32);
    const bit: u32 = @intCast(u32, d % 32);
    const m: u32 = @intCast(u32, 1) << bit;
    return (w.seen_mask[word] & m) != 0;
}

fn nonBossSeenAll(g: *const def.GameState) bool {
    var d: i32 = 0;
    var total: i32 = 0;
    var seen: i32 = 0;
    while (d < creatures.defCount()) : (d += 1) {
        if (roleOf(d) == creatures.ROLE_BOSS) continue;
        total += 1;
        if (seenBit(&g.world, d)) seen += 1;
    }
    return total > 0 and seen >= total;
}

fn nonBossJournalAll(g: *const def.GameState) bool {
    var d: i32 = 0;
    var total: i32 = 0;
    var unlocked: i32 = 0;
    while (d < creatures.defCount()) : (d += 1) {
        if (roleOf(d) == creatures.ROLE_BOSS) continue;
        total += 1;
        if (journal.journalUnlocked(&g.world, d)) unlocked += 1;
    }
    return total > 0 and unlocked >= total;
}

// ---- Encounter opportunity (apportion + world.available) -----------------

fn clearPool(defs: *[def.MAX_ENCOUNTER]i32, weights: *[def.MAX_ENCOUNTER]i32) void {
    var i: usize = 0;
    while (i < def.MAX_ENCOUNTER) : (i += 1) {
        defs[i] = 0;
        weights[i] = 0;
    }
}

pub fn buildPool(g: *def.GameState, zone: i32, defs: *[def.MAX_ENCOUNTER]i32, weights: *[def.MAX_ENCOUNTER]i32) i32 {
    clearPool(defs, weights);
    if (zone < 0 or zone >= BOSS_ZONE) return 0;
    return encounter.apportion(&g.world, zone, defs, weights);
}

pub fn poolWeightSum(weights: *const [def.MAX_ENCOUNTER]i32, n: i32) i32 {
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

pub fn bossEligible(g: *const def.GameState) bool {
    if (g.world.boss_kills > 0) return false;
    if (!world.bossGateOpen(&g.world)) return false;
    const idx = bossDefIndex();
    if (idx < 0) return false;
    return true;
}

fn bossEligibleWorld(w: *const def.World) bool {
    if (w.boss_kills > 0) return false;
    if (!world.bossGateOpen(w)) return false;
    return bossDefIndex() >= 0;
}

// P39 boss readiness: gate open, boss undefeated, current Hull >= 150, every
// non-boss journal entry unlocked, and all five axes at T3.
pub fn bossReady(g: *const def.GameState) bool {
    if (!bossEligible(g)) return false;
    if (g.world.hull < 150) return false;
    if (!nonBossJournalAll(g)) return false;
    if (!boatMaxed(g)) return false;
    return true;
}

fn buildPoolWorld(w: *def.World, zone: i32, defs: *[def.MAX_ENCOUNTER]i32, weights: *[def.MAX_ENCOUNTER]i32) i32 {
    clearPool(defs, weights);
    if (zone < 0 or zone >= BOSS_ZONE) return 0;
    return encounter.apportion(w, zone, defs, weights);
}

fn countLockedRareWorld(w: *def.World, zone: i32) i32 {
    const rows = tables.rows(zone, w.phase);
    var n: i32 = 0;
    var i: usize = 0;
    while (i < rows.len) : (i += 1) {
        const d = rows[i].def_index;
        if (roleOf(d) != creatures.ROLE_RARE) continue;
        if (!world.available(w, zone, d)) {
            n += 1;
        } else if (world.rareChance(w, zone) == 0) {
            n += 1;
        }
    }
    return n;
}

// Per-phase sample of every Z1-Z8 pool. Dead-day/empty-pool telemetry starts
// at the first Hunt (P39-B); pre-Hunt empty phases only set
// startup_dead_exempt. Post-Hunt phases are sampled exactly once.
pub fn samplePhase(w: *def.World, out: *FullReport, gap: *i32) bool {
    var any = false;
    const p = w.phase;
    var z: i32 = 0;
    while (z < BOSS_ZONE) : (z += 1) {
        const s = slot(z, p);
        var defs: [def.MAX_ENCOUNTER]i32 = undefined;
        var weights: [def.MAX_ENCOUNTER]i32 = undefined;
        const n = buildPoolWorld(w, z, &defs, &weights);
        const total = if (n > 0) poolWeightSum(&weights, n) else 0;
        const opp = n > 0 and total > 0;
        if (opp) any = true;
        if (out.hunts > 0) {
            if (!opp) out.empty_pool_phases[s] += 1;
            out.rare_reachable_locked[s] += countLockedRareWorld(w, z);
        }
    }
    const boss_ok = bossEligibleWorld(w);
    if (out.hunts > 0) {
        if (!any and !boss_ok) {
            out.dead_days += 1;
            gap.* += 1;
            if (gap.* > out.max_gap_phases) out.max_gap_phases = gap.*;
        } else {
            gap.* = 0;
        }
    } else if (!any and !boss_ok) {
        out.startup_dead_exempt = 1;
    }
    return any or boss_ok;
}

pub fn samplePhaseForTest(w: *def.World, out: *FullReport, gap: *i32) bool {
    return samplePhase(w, out, gap);
}

// The action already advanced `g.world` by N phases. Replay the N phase
// transitions from the pre-action shadow and sample each one exactly once.
pub fn trackPhases(g: *def.GameState, out: *FullReport, gap: *i32, before: *const def.World) void {
    const delta = g.world.field_phases - before.field_phases;
    if (delta <= 0) return;
    var w = before.*;
    var i: i32 = 0;
    while (i < delta) : (i += 1) {
        world.advancePhase(&w);
        _ = samplePhase(&w, out, gap);
    }
}

// ---- Completion / journal marking ---------------------------------------

pub fn diagnosticsForTest(g: *const def.GameState, out: *FullReport) void {
    updateDiagnostics(g, out);
}

// Journal reading is a no-cost UI action: opening an unlocked entry clears its
// "new" marker. Legend reading is a separate explicit no-cost action below.
pub fn markJournalRead(g: *def.GameState) void {
    var d: i32 = 0;
    while (d < creatures.defCount()) : (d += 1) {
        if (journal.journalUnlocked(&g.world, d)) {
            _ = journal.journalOpen(&g.world, d);
        }
    }
}

// Explicit no-cost read of the five Legends entries (Journal -> [L] Legends).
pub fn readLegends(g: *def.GameState, out: *FullReport) void {
    _ = g;
    var i: i32 = 0;
    while (i < 5) : (i += 1) {
        if (out.legends_viewed < 5) out.legends_viewed += 1;
    }
}
pub fn snapshotMaterials(g: *const def.GameState, snap: *[def.MAX_MATERIALS]i32) void {
    // P40: material slots are ids 1..7 only; never read keystone/hold slots
    // through World.materials just to snapshot the spend.
    var i: usize = 0;
    while (i < def.MAX_MATERIALS) : (i += 1) snap[i] = 0;
    i = @intCast(usize, economy.MAT_CHITIN);
    while (i <= @intCast(usize, economy.MAT_GLASS)) : (i += 1) {
        snap[i] = g.world.materials[i];
    }
}
pub fn addMaterialSpend(g: *const def.GameState, before: *const [def.MAX_MATERIALS]i32, out: *FullReport) void {
    var i: i32 = 1;
    while (i <= economy.MAT_GLASS) : (i += 1) {
        const u: usize = @intCast(usize, i);
        if (g.world.materials[u] < before[u]) {
            out.material_spent[u] += before[u] - g.world.materials[u];
        }
    }
}
pub fn copyHold(g: *const def.GameState, out: *[def.MAX_PARTS]i32) void {
    var i: usize = 0;
    while (i < def.MAX_PARTS) : (i += 1) out[i] = g.exp.hold[i];
}
pub fn addHoldIncome(g: *const def.GameState, before: *const [def.MAX_PARTS]i32, out: *FullReport) void {
    var i: usize = 0;
    while (i < def.MAX_PARTS) : (i += 1) {
        if (g.exp.hold[i] > before[i]) {
            out.part_income[i] += g.exp.hold[i] - before[i];
        }
    }
}
