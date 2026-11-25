// fight_cue_cases.zig — M12 Strike cue trigger cases for fight_test.
//
// Kept out of fight_test.zig so its grandfathered line count stays under the
// quality-smell cap. These are pure fight.step cases: no audio I/O.

const def = @import("../def.zig");
const behavior = @import("../behavior.zig");
const fight = @import("../fight.zig");
const creatures = @import("../creatures_t1.zig");

fn noRules() []const behavior.Rule {
    return creatures.RULES[0..0];
}

fn neutralDef() def.CreatureDef {
    var d = creatures.defAt(2);
    d.id = 99;
    d.family = 0;
    d.role = creatures.ROLE_COMMON;
    d.hp = 1000;
    d.resolve = 100;
    d.speed = 1;
    d.attack = 0;
    d.thrash_regen = 0;
    d.despair_regen = 0;
    d.armor_pct = 100;
    d.flags = 0;
    d.resist_restrain_pct = 100;
    d.blind_chance = 0;
    d.subdue_chance = 95;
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
    d.rule_start = 0;
    d.rule_count = 0;
    return d;
}

fn hasMsg(s: *const def.GameState, msg_id: i32) bool {
    var i: i32 = 0;
    while (i < s.log_n) : (i += 1) {
        if (s.log[@intCast(usize, i)].msg_id == msg_id) return true;
    }
    return false;
}

fn strikeMsgA(s: *const def.GameState) i32 {
    var i: i32 = 0;
    while (i < s.log_n) : (i += 1) {
        if (s.log[@intCast(usize, i)].msg_id == def.MSG_STRIKE) {
            return s.log[@intCast(usize, i)].a;
        }
    }
    return -99999;
}

fn strikeCase(d: *def.CreatureDef, is_miss: bool, want_zero: bool) bool {
    var s: def.GameState = undefined;
    s.exp.seed = 98;
    s.exp.fight_index = 0;
    fight.startFightDef(&s, 0, d, noRules());
    s.cue_mask = 0;
    if (is_miss) s.fight.pending_miss = 1;

    fight.step(&s, def.Action{ .kind = def.ACT_STRIKE, .arg = 0 }, d, noRules());
    if (is_miss) {
        if (!hasMsg(&s, def.MSG_DECOY)) return false;
        return (s.cue_mask & def.CUE_HIT) == 0;
    }
    if (!hasMsg(&s, def.MSG_STRIKE)) return false;
    if (want_zero and strikeMsgA(&s) != 0) return false;
    return (s.cue_mask & def.CUE_HIT) != 0;
}

pub fn landed() bool {
    var d = neutralDef();
    return strikeCase(&d, false, false);
}

// Armor can reduce a landed Strike to 0 damage; the hit cue still fires.
pub fn zeroArmor() bool {
    var d = neutralDef();
    d.armor_pct = 1;
    return strikeCase(&d, false, true);
}

pub fn miss() bool {
    var d = neutralDef();
    return strikeCase(&d, true, false);
}

// Declining the subdue prompt resumes the fight; it must raise no cue bit.
pub fn decline() bool {
    var d = neutralDef();
    var s: def.GameState = undefined;
    s.exp.seed = 98;
    s.exp.fight_index = 0;
    fight.startFightDef(&s, 0, &d, noRules());
    s.cue_mask = 0;
    s.screen = def.SCREEN_SUBDUE;
    fight.step(&s, def.Action{ .kind = def.ACT_DECLINE, .arg = 0 }, &d, noRules());
    if (s.fight.subdue_declined != 1) return false;
    if (s.screen != def.SCREEN_FIGHT) return false;
    return s.cue_mask == 0;
}
