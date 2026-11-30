// sim_policy.zig — UNDERSANDED prepared-player auto-sim policy (spec §25.9,
// §21.3, §38 P34).
//
// Pure, integer-only route choice for the M13.1 gate. The policy equips the
// row's counter tool, then estimates the subdue and kill routes from the
// creature's full stats:
//
//   subdue ≈ hp/2/20 + res*100/(14*resist)   (Strike to 50%, then Restrain)
//   kill   ≈ hp/20                           (Strike to 0)
//
// Kill is taken only when it is at least three actions shorter. Shell rows
// are special: with Brine Net the subdue route works (Brine ignores Shell);
// without it the only viable route is Strike-only kill. Phasing rows always
// subdue and alternate Restrain (Phase) with the normal HP split (Solid).
// Modal states take the player-equivalent Attempt. No floats, no content.

const def = @import("def.zig");
const fight = @import("fight.zig");
const tools = @import("tools.zig");
const report = @import("simfull_report.zig");

pub const PATH_SUBDUE: i32 = 0;
pub const PATH_KILL: i32 = 1;

// Equip range and fallback (§25.9 prepared loadout).
pub const COUNTER_MIN: i32 = 1;
pub const COUNTER_MAX: i32 = 7;
pub const COUNTER_FALLBACK: i32 = def.TOOL_PLATE;

// Route estimate constants (actions, integer arithmetic).
pub const STRIKE_ACTIONS: i32 = 20;
pub const RESTRAIN_ACTIONS: i32 = 14;
pub const RESIST_BASE: i32 = 100;
pub const KILL_MARGIN: i32 = 3;
pub const POLICY_PCT: i32 = 50;

// The row's counter tool when authored, otherwise Steel Plate.
pub fn counterTool(cdef: *const def.CreatureDef) i32 {
    const tool = cdef.counter_tool;
    if (tool >= COUNTER_MIN and tool <= COUNTER_MAX) return tool;
    return COUNTER_FALLBACK;
}

fn isModal(screen: i32) bool {
    if (screen == def.SCREEN_SUBDUE) return true;
    if (screen == def.SCREEN_SUBDUE_POST) return true;
    return false;
}

fn hasShell(cdef: *const def.CreatureDef) bool {
    return (cdef.flags & def.F_SHELL) != 0;
}

fn hasPhasing(cdef: *const def.CreatureDef) bool {
    return (cdef.flags & def.F_PHASING) != 0;
}

// SUBDUE (0) or KILL (1). Shell+Brine and Phasing always subdue; Shell without
// Brine always kills. Otherwise compare integer action estimates and take kill
// only when it saves at least KILL_MARGIN actions.
pub fn path(s: *const def.GameState, cdef: *const def.CreatureDef) i32 {
    if (hasShell(cdef)) {
        if (s.fight.tool == def.TOOL_BRINE_NET) return PATH_SUBDUE;
        return PATH_KILL;
    }
    if (hasPhasing(cdef)) return PATH_SUBDUE;

    var resist = cdef.resist_restrain_pct;
    if (resist <= 0) resist = RESIST_BASE;

    const hp = cdef.hp;
    const res = cdef.resolve;
    const kill = hp / STRIKE_ACTIONS;
    const subdue = hp / 2 / STRIKE_ACTIONS + res * RESIST_BASE / (RESTRAIN_ACTIONS * resist);
    if (kill + KILL_MARGIN <= subdue) return PATH_KILL;
    return PATH_SUBDUE;
}

// §25.9 prepared action: modal Attempt; activated counter EQUIP once; Shell
// without Brine Strike-only; Phasing Phase Restrain; otherwise kill Strike or
// the subdue HP split. Rigged tools are already active at loadout.
pub fn choose(s: *const def.GameState, cdef: *const def.CreatureDef) def.Action {
    if (isModal(s.screen)) {
        return def.Action{ .kind = def.ACT_ATTEMPT, .arg = 0 };
    }

    // Activated counters (Gland/Lure/Sonar) must be equipped before their
    // effects apply; the tool charge and the active bit come from loadout and
    // fight.step, so this fires exactly once. A broken or spent tool falls
    // through instead of looping on a refused EQUIP.
    if (tools.isActivated(s.fight.tool) and s.fight.tool_active == 0 and
        s.fight.tool_broken == 0 and s.fight.tool_charge > 0)
    {
        return def.Action{ .kind = def.ACT_EQUIP, .arg = 0 };
    }

    if (hasShell(cdef) and s.fight.tool != def.TOOL_BRINE_NET) {
        return def.Action{ .kind = def.ACT_STRIKE, .arg = 0 };
    }

    if (hasPhasing(cdef) and fight.phaseState(s) == fight.PHASE_PHASED) {
        return def.Action{ .kind = def.ACT_RESTRAIN, .arg = 0 };
    }

    if (path(s, cdef) == PATH_KILL) {
        return def.Action{ .kind = def.ACT_STRIKE, .arg = 0 };
    }

    if (fight.abovePct(s.fight.hp, s.fight.max_hp, POLICY_PCT)) {
        return def.Action{ .kind = def.ACT_STRIKE, .arg = 0 };
    }
    return def.Action{ .kind = def.ACT_RESTRAIN, .arg = 0 };
}

// ---- Prepared need/subdue policy (P39; split out for M15 LOC) -------------

// Remaining upgrade costs (keystones 8/9 come from the hold, materials 1..7
// from World.materials) reduced to a 0/1 need mask.
pub fn upgradeNeedMask(g: *const def.GameState, mask: *[def.MAX_PARTS]i32) void {
    report.upgradeNeedRaw(g, mask);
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

// Unowned tool recipes are needs too (P39). Tool costs are hold parts, so the
// stock comparison always uses Expedition.hold, never refined materials.
pub fn toolNeedMask(g: *const def.GameState, mask: *[def.MAX_PARTS]i32) void {
    report.toolNeedRaw(g, mask);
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

pub fn dropInMask(cdef: *const def.CreatureDef, mask: *const [def.MAX_PARTS]i32) bool {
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
    if (preferSubdue(g, cdef)) return chooseSubdue(g, cdef).kind;
    return choose(g, cdef).kind;
}

// Subdue-forced variant (P39): identical modal/equip/Shell/Phasing handling,
// but never takes the kill route when the kill estimate is shorter.
pub fn chooseSubdue(s: *const def.GameState, cdef: *const def.CreatureDef) def.Action {
    if (isModal(s.screen)) {
        return def.Action{ .kind = def.ACT_ATTEMPT, .arg = 0 };
    }
    if (tools.isActivated(s.fight.tool) and s.fight.tool_active == 0 and
        s.fight.tool_broken == 0 and s.fight.tool_charge > 0)
    {
        return def.Action{ .kind = def.ACT_EQUIP, .arg = 0 };
    }
    if (hasShell(cdef) and s.fight.tool != def.TOOL_BRINE_NET) {
        return def.Action{ .kind = def.ACT_STRIKE, .arg = 0 };
    }
    if (hasPhasing(cdef) and fight.phaseState(s) == fight.PHASE_PHASED) {
        return def.Action{ .kind = def.ACT_RESTRAIN, .arg = 0 };
    }
    if (fight.abovePct(s.fight.hp, s.fight.max_hp, POLICY_PCT)) {
        return def.Action{ .kind = def.ACT_STRIKE, .arg = 0 };
    }
    return def.Action{ .kind = def.ACT_RESTRAIN, .arg = 0 };
}
