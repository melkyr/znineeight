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
