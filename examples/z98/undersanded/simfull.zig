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
pub const DIAG_MAX_IDS: usize = 16;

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

pub fn initReportForTest(out: *FullReport) void {
    initReport(out);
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
fn samplePhase(w: *def.World, out: *FullReport, gap: *i32) bool {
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
fn trackPhases(g: *def.GameState, out: *FullReport, gap: *i32, before: *const def.World) void {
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
    updateDiagnostics(g, out);
}

// Diagnostic-only snapshot (P-c82dc596). Reads state, never writes gameplay.
fn updateDiagnostics(g: *const def.GameState, out: *FullReport) void {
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

pub fn diagnosticsForTest(g: *const def.GameState, out: *FullReport) void {
    updateDiagnostics(g, out);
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
pub fn readLegends(g: *def.GameState, out: *FullReport) void {
    _ = g;
    var i: i32 = 0;
    while (i < 5) : (i += 1) {
        if (out.legends_viewed < 5) out.legends_viewed += 1;
    }
}

// ---- Material/part need analysis ----------------------------------------

fn clearNeeds(need: *[def.MAX_PARTS]i32) void {
    var i: usize = 0;
    while (i < def.MAX_PARTS) : (i += 1) need[i] = 0;
}

fn stockFor(g: *const def.GameState, kind: i32) i32 {
    if (kind <= 0 or kind >= def.MAX_PARTS) return 0;
    if (kind <= economy.MAT_GLASS) {
        return g.world.materials[@intCast(usize, kind)];
    }
    return g.exp.hold[@intCast(usize, kind)];
}

fn upgradeNeedRaw(g: *const def.GameState, raw: *[def.MAX_PARTS]i32) void {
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

fn toolNeedRaw(g: *const def.GameState, raw: *[def.MAX_PARTS]i32) void {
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

// Remaining upgrade costs (keystones 8/9 come from the hold, materials 1..7
// from World.materials) reduced to a 0/1 need mask.
fn upgradeNeedMask(g: *const def.GameState, mask: *[def.MAX_PARTS]i32) void {
    upgradeNeedRaw(g, mask);
    var k: i32 = 1;
    while (k < def.MAX_PARTS) : (k += 1) {
        const u: usize = @intCast(usize, k);
        if (mask[u] <= stockFor(g, k)) {
            mask[u] = 0;
        } else {
            mask[u] = 1;
        }
    }
}

// Unowned tool recipes are needs too (P39). Tool costs are hold parts, so the
// stock comparison always uses Expedition.hold, never refined materials.
fn toolNeedMask(g: *const def.GameState, mask: *[def.MAX_PARTS]i32) void {
    toolNeedRaw(g, mask);
    var k: i32 = 1;
    while (k < def.MAX_PARTS) : (k += 1) {
        const u: usize = @intCast(usize, k);
        if (mask[u] <= g.exp.hold[u]) {
            mask[u] = 0;
        } else {
            mask[u] = 1;
        }
    }
}

fn dropInMask(cdef: *const def.CreatureDef, mask: *const [def.MAX_PARTS]i32) bool {
    var outcome: i32 = 0;
    while (outcome < 3) : (outcome += 1) {
        var i: usize = 0;
        while (i < def.MAX_DROP_LINES) : (i += 1) {
            var part: i32 = 0;
            if (outcome == 0) {
                part = cdef.sub[i].part;
            } else if (outcome == 1) {
                part = cdef.kill[i].part;
            } else {
                part = cdef.over[i].part;
            }
            if (part > 0 and part < def.MAX_PARTS) {
                if (mask[@intCast(usize, part)] > 0) return true;
            }
        }
    }
    return false;
}

// P39 needed-subdue: if the current creature's Subdue table can drop a part
// that is still needed (upgrade or unowned tool recipe) and stock is below
// need, force the Subdue route even when kill is estimated shorter.
pub fn preferSubdue(g: *def.GameState, cdef: *const def.CreatureDef) bool {
    var up: [def.MAX_PARTS]i32 = undefined;
    var tool: [def.MAX_PARTS]i32 = undefined;
    upgradeNeedMask(g, &up);
    toolNeedMask(g, &tool);
    var i: usize = 0;
    while (i < def.MAX_DROP_LINES) : (i += 1) {
        const part = cdef.sub[i].part;
        if (part > 0 and part < def.MAX_PARTS) {
            const u: usize = @intCast(usize, part);
            if (up[u] > 0 or tool[u] > 0) return true;
        }
    }
    return false;
}

pub fn fightAction(g: *def.GameState, cdef: *const def.CreatureDef) i32 {
    if (preferSubdue(g, cdef)) return sim_policy.chooseSubdue(g, cdef).kind;
    return sim_policy.choose(g, cdef).kind;
}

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
        if (mask[u] <= stockFor(g, k)) {
            mask[u] = 0;
        } else {
            mask[u] = 1;
        }
    }
}

fn encounterCount(out: *const FullReport, zone: i32) i32 {
    return out.encounters[slot(zone, world.PHASE_DAY)] +
        out.encounters[slot(zone, world.PHASE_NIGHT)];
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
    upgradeNeedMask(g, &up_need);
    toolNeedMask(g, &tool_need);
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
        const n = buildPool(g, z, &defs, &weights);
        const has_opp = n > 0 and poolWeightSum(&weights, n) > 0;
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
            if (dropInMask(&poolc, &tool_need)) tool_count[zu] += 1;
            if (dropInMask(&poolc, &up_need)) up_count[zu] += 1;
            if (dropInMask(&poolc, &hull_need)) hull_count[zu] += 1;
        }
        if (missing[zu] > 0) any_missing = true;
        if (tool_count[zu] > 0) any_tool = true;
        if (up_count[zu] > 0) any_up = true;
        if (hull_count[zu] > 0) any_hull = true;
    }

    if (bossReady(g)) return BOSS_ZONE;

    var best: i32 = -1;
    var best_cost: i32 = 0;

    // P41: missing-journal rotation by fewest recorded encounters.
    if (any_missing) {
        var best_enc: i32 = 0;
        z = 0;
        while (z < BOSS_ZONE) : (z += 1) {
            const zu: usize = @intCast(usize, z);
            if (!opp[zu] or missing[zu] <= 0) continue;
            const enc = encounterCount(out, z);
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
    const n = buildPool(g, zone, &defs, &weights);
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

fn snapshotMaterials(g: *const def.GameState, snap: *[def.MAX_MATERIALS]i32) void {
    // P40: material slots are ids 1..7 only; never read keystone/hold slots
    // through World.materials just to snapshot the spend.
    var i: usize = 0;
    while (i < def.MAX_MATERIALS) : (i += 1) snap[i] = 0;
    i = @intCast(usize, economy.MAT_CHITIN);
    while (i <= @intCast(usize, economy.MAT_GLASS)) : (i += 1) {
        snap[i] = g.world.materials[i];
    }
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
            trackPhases(g, out, gap, &w0);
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
            trackPhases(g, out, gap, &w0);
        }
    }

    var axis: i32 = 0;
    while (axis < 5) : (axis += 1) {
        var before: [def.MAX_MATERIALS]i32 = undefined;
        snapshotMaterials(g, &before);
        var w0 = g.world;
        const rc = dock.dockUpgrade(g, axis);
        if (rc == dock.DOCK_OK) {
            out.ledger_upgrade += 1;
            addMaterialSpend(g, &before, out);
            trackPhases(g, out, gap, &w0);
        }
    }

    var c: i32 = 0;
    while (c < cosmeticTotal()) : (c += 1) {
        var w0 = g.world;
        if (dock.dockBuy(g, c) == dock.DOCK_OK) {
            out.ledger_buy += 1;
            trackPhases(g, out, gap, &w0);
        }
    }
}

pub fn dockEconomyForTest(g: *def.GameState, out: *FullReport, gap: *i32) void {
    dockEconomy(g, out, gap);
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

fn runFight(g: *def.GameState, out: *FullReport, tier: i32, gap: *i32) void {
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
            action = fightAction(g, &cdef);
        }

        var before: [def.MAX_PARTS]i32 = undefined;
        copyHold(g, &before);
        var w0 = g.world;
        expedition.expeditionStep(g, action);
        actions += 1;
        addHoldIncome(g, &before, out);

        const delta = g.world.field_phases - w0.field_phases;
        if (delta > 0) {
            // Hull-0 ascent: +1 field phase then return travel.
            out.ledger_fight += 1;
            if (delta > 1) out.ledger_travel += delta - 1;
            const zone = g.exp.zone;
            out.phases_spent[slot(zone, g.world.phase)] += delta;
        }
        trackPhases(g, out, gap, &w0);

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
            if (!bossEligible(g)) break;
        } else if (!zoneOpportunity(g, zone)) {
            break;
        }

        const hunt_phase = g.world.phase;
        expedition.expeditionStep(g, expedition.EXP_HUNT);
        if (g.fight.def_index == def.NO_FIGHT) break;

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
        if (out.hunts == 1) {
            // The first Hunt phase itself was entered before accounting began.
            _ = samplePhase(&g.world, out, gap);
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
    out.phases_spent[slot(zone, phase)] += delta;
    trackPhases(g, out, gap, &w0);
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
    _ = samplePhase(&g.world, out, &gap);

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

        dockEconomy(&g, out, &gap);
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
            trackPhases(&g, out, &gap, &w0);
            if (g.world.cycle > days_cap) {
                out.cap_hit = 1;
                break;
            }
        }
        if (out.cap_hit != 0) break;

        selectToolFor(&g, zone);
        var wr = g.world;
        dockRest(&g, policy, out);
        trackPhases(&g, out, &gap, &wr);
        if (g.world.cycle > days_cap) {
            out.cap_hit = 1;
            break;
        }

        // Rest may have changed the phase/availability; keep the chosen zone
        // only while it still has an opportunity, then re-select the tool.
        if (zone != BOSS_ZONE and !zoneOpportunity(&g, zone)) {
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
        out.phases_spent[slot(zone, phase_before)] += departed;
        trackPhases(&g, out, &gap, &wd);

        runExpedition(&g, out, policy, &gap);
        surface(&g, out, &gap);
    }

    out.days = g.world.cycle;
    out.cycles = g.world.cycle;
    out.field_phases = g.world.field_phases;
    updateCompletion(&g, out);

    fillBossRates(seed, out);
}
