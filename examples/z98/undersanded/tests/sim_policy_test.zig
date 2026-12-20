// sim_policy_test.zig — native tests for the M13.1 prepared-player policy
// (spec §25.9, §21.3, §38 P34).
//
// Build/run (repo root):
//   "$ZIG" -fsafe -W -osl --output-dir "$OUT" \
//       examples/z98/undersanded/tests/sim_policy_test.zig
//   sh "$OUT/build_target.sh" linux "$OUT/sim_policy_test"
//   "$OUT/sim_policy_test"
// Prints `ok - <case>` / `FAIL - <case>`; non-zero exit on any failure.

const io = @import("std_io");
const os = @import("std_os");
const def = @import("../def.zig");
const behavior = @import("../behavior.zig");
const fight = @import("../fight.zig");
const creatures = @import("../creatures_t1.zig");
const policy = @import("../sim_policy.zig");
const sim = @import("../sim.zig");

var fails: usize = 0;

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

fn noRules() []const behavior.Rule {
    return creatures.RULES[0..0];
}

fn start(cdef: *const def.CreatureDef) def.GameState {
    var s: def.GameState = undefined;
    sim.zeroState(&s);
    s.exp.seed = 98;
    s.exp.fight_index = 0;
    fight.startFightDef(&s, 0, cdef, noRules());
    return s;
}

// Quiet synthetic creature: player first, no damage, no rules, deterministic.
fn quietDef() def.CreatureDef {
    var d = creatures.defAt(0);
    d.id = 120;
    d.family = 0;
    d.role = creatures.ROLE_COMMON;
    d.hp = 1000;
    d.resolve = 80;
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
    d.rule_start = 0;
    d.rule_count = 0;
    return d;
}

fn hasLogMsg(s: *const def.GameState, msg_id: i32) bool {
    var i: i32 = 0;
    while (i < s.log_n) : (i += 1) {
        if (s.log[@intCast(usize, i)].msg_id == msg_id) return true;
    }
    return false;
}

fn ownsTool(s: *const def.GameState, tool: i32) bool {
    const bit: u32 = @intCast(u32, 1) << @intCast(u32, tool);
    return (s.world.tools_owned & bit) != 0;
}

// Loadout lifecycle: rigged tools start active with no charge; activated tools
// wait for EQUIP with one charge. Both are owned so the EQUIP gate passes.
fn tLoadoutToolKinds() bool {
    var s: def.GameState = undefined;
    sim.zeroState(&s);

    sim.setTool(&s, def.TOOL_BRINE_NET);
    if (s.fight.tool != def.TOOL_BRINE_NET) return false;
    if (s.fight.tool_active != 1) return false;
    if (s.fight.tool_charge != 0) return false;
    if (!ownsTool(&s, def.TOOL_BRINE_NET)) return false;

    sim.setTool(&s, def.TOOL_LURE);
    if (s.fight.tool != def.TOOL_LURE) return false;
    if (s.fight.tool_active != 0) return false;
    if (s.fight.tool_charge != 1) return false;
    if (!ownsTool(&s, def.TOOL_LURE)) return false;

    sim.setTool(&s, def.TOOL_SONAR);
    if (s.fight.tool_active != 0) return false;
    if (s.fight.tool_charge != 1) return false;
    if (!ownsTool(&s, def.TOOL_SONAR)) return false;

    sim.setTool(&s, def.TOOL_PLATE);
    if (s.fight.tool_active != 1) return false;
    if (s.fight.tool_charge != 0) return false;
    return true;
}

// §25.9 prepared loadout: authored counter tool 1..7, else Steel Plate.
fn tCounterToolMapping() bool {
    var d = creatures.defAt(0);
    var tool: i32 = 1;
    while (tool <= 7) : (tool += 1) {
        d.counter_tool = tool;
        if (policy.counterTool(&d) != tool) return false;
    }
    d.counter_tool = 0;
    if (policy.counterTool(&d) != def.TOOL_PLATE) return false;
    d.counter_tool = 8;
    if (policy.counterTool(&d) != def.TOOL_PLATE) return false;
    d.counter_tool = -1;
    if (policy.counterTool(&d) != def.TOOL_PLATE) return false;
    return true;
}

// F_SHELL with Brine Net subdue: Brine is rigged, so it is active at loadout
// and never emits EQUIP. Strike while HP > 50%, then Restrain, so a bar switch
// is observable.
fn tShellBrineSubdue() bool {
    var d = creatures.defAt(0);
    d.flags = def.F_SHELL;
    d.hp = 160;
    d.resolve = 120;
    d.resist_restrain_pct = 50;
    var s = start(&d);
    sim.setTool(&s, def.TOOL_BRINE_NET);
    if (s.fight.tool_active != 1) return false;

    if (policy.path(&s, &d) != policy.PATH_SUBDUE) return false;
    s.fight.hp = 130;
    s.fight.max_hp = 160;
    if (policy.choose(&s, &d).kind != def.ACT_STRIKE) return false;
    s.fight.hp = 70;
    if (policy.choose(&s, &d).kind != def.ACT_RESTRAIN) return false;
    if (policy.choose(&s, &d).kind == def.ACT_EQUIP) return false;
    return true;
}

// F_SHELL without Brine Net is a Strike-only kill route; never Restrain even
// when Resolve is full.
fn tShellWithoutBrineStrike() bool {
    var d = creatures.defAt(0);
    d.flags = def.F_SHELL;
    d.hp = 160;
    d.resolve = 120;
    d.resist_restrain_pct = 50;
    var s = start(&d);
    sim.setTool(&s, def.TOOL_PLATE);

    if (policy.path(&s, &d) != policy.PATH_KILL) return false;
    s.fight.hp = 130;
    s.fight.max_hp = 160;
    if (policy.choose(&s, &d).kind != def.ACT_STRIKE) return false;
    s.fight.hp = 10;
    s.fight.res = s.fight.max_res;
    if (policy.choose(&s, &d).kind != def.ACT_STRIKE) return false;

    s.fight.tool = 0;
    if (policy.path(&s, &d) != policy.PATH_KILL) return false;
    if (policy.choose(&s, &d).kind != def.ACT_STRIKE) return false;
    return true;
}

// Lure is activated: the prepared policy EQUIPs once, then the active Lure
// suppresses a decoy miss.
fn tLureEquipThenEffect() bool {
    var d = quietDef();
    d.flags = def.F_DECOY;
    var s = start(&d);
    sim.setTool(&s, def.TOOL_LURE);
    if (s.fight.tool_active != 0) return false;
    if (s.fight.tool_charge != 1) return false;

    if (policy.choose(&s, &d).kind != def.ACT_EQUIP) return false;
    fight.step(&s, def.Action{ .kind = def.ACT_EQUIP, .arg = 0 }, &d, noRules());
    if (s.fight.tool_active != 1) return false;
    if (s.fight.tool_charge != 0) return false;
    if (policy.choose(&s, &d).kind == def.ACT_EQUIP) return false;

    s.fight.pending_miss = 1;
    const hp_before = s.fight.hp;
    const a = policy.choose(&s, &d);
    if (a.kind == def.ACT_EQUIP) return false;
    fight.step(&s, a, &d, noRules());
    if (s.fight.hp >= hp_before) return false;
    return true;
}

// Sonar is activated: EQUIP once, then the active Sonar suppresses the ink
// latch (no randomised action / MSG_INK).
fn tSonarEquipThenEffect() bool {
    var d = quietDef();
    d.flags = def.F_INK;
    var s = start(&d);
    sim.setTool(&s, def.TOOL_SONAR);
    if (s.fight.tool_active != 0) return false;
    if (s.fight.tool_charge != 1) return false;

    if (policy.choose(&s, &d).kind != def.ACT_EQUIP) return false;
    fight.step(&s, def.Action{ .kind = def.ACT_EQUIP, .arg = 0 }, &d, noRules());
    if (s.fight.tool_active != 1) return false;
    if (s.fight.tool_charge != 0) return false;
    if (policy.choose(&s, &d).kind == def.ACT_EQUIP) return false;

    s.log_n = 0;
    s.fight.pending_ink = 1;
    const a = policy.choose(&s, &d);
    if (a.kind == def.ACT_EQUIP) return false;
    fight.step(&s, a, &d, noRules());
    if (hasLogMsg(&s, def.MSG_INK)) return false;
    return true;
}

// F_PHASING always subdue. Phase turns Restrain (Strike would miss); Solid
// turns use the normal HP split; below 30% HP Phase locks.
fn tPhasingPhaseSolid() bool {
    var d = creatures.defAt(0);
    d.flags = def.F_PHASING;
    d.hp = 100;
    d.resolve = 110;
    var s = start(&d);
    if (policy.path(&s, &d) != policy.PATH_SUBDUE) return false;

    s.fight.round = 1;
    s.fight.hp = 80;
    s.fight.max_hp = 100;
    if (policy.choose(&s, &d).kind != def.ACT_STRIKE) return false;
    s.fight.hp = 40;
    if (policy.choose(&s, &d).kind != def.ACT_RESTRAIN) return false;

    s.fight.round = 3;
    s.fight.hp = 80;
    if (policy.choose(&s, &d).kind != def.ACT_RESTRAIN) return false;

    s.fight.round = 1;
    s.fight.hp = 20;
    if (policy.choose(&s, &d).kind != def.ACT_RESTRAIN) return false;
    return true;
}

// Kill is chosen only when its estimate is at least three actions shorter.
// hp=100/res=84: subdue 2+6=8, kill 5 -> 5+3 <= 8 KILL.
// hp=100/res=83: subdue 2+5=7, kill 5 -> 5+3 > 7 SUBDUE.
fn tKillSubdueBoundary() bool {
    var d = creatures.defAt(0);
    d.flags = 0;
    d.hp = 100;
    d.resist_restrain_pct = 100;

    d.resolve = 84;
    var s = start(&d);
    if (policy.path(&s, &d) != policy.PATH_KILL) return false;
    s.fight.hp = 20;
    if (policy.choose(&s, &d).kind != def.ACT_STRIKE) return false;

    d.resolve = 83;
    s = start(&d);
    if (policy.path(&s, &d) != policy.PATH_SUBDUE) return false;
    s.fight.hp = 80;
    if (policy.choose(&s, &d).kind != def.ACT_STRIKE) return false;
    s.fight.hp = 40;
    if (policy.choose(&s, &d).kind != def.ACT_RESTRAIN) return false;
    return true;
}

// Zero/negative restrain resistance must not divide by zero; the guard keeps
// the estimate deterministic.
fn tResistGuard() bool {
    var d = creatures.defAt(0);
    d.flags = 0;
    d.hp = 100;
    d.resolve = 100;
    d.resist_restrain_pct = 0;
    var s = start(&d);
    const zero_path = policy.path(&s, &d);
    if (zero_path != policy.PATH_SUBDUE and zero_path != policy.PATH_KILL) return false;

    d.resist_restrain_pct = -5;
    s = start(&d);
    const neg_path = policy.path(&s, &d);
    if (neg_path != policy.PATH_SUBDUE and neg_path != policy.PATH_KILL) return false;
    return true;
}

fn tModalAttempt() bool {
    var d = creatures.defAt(3);
    d.flags = def.F_SHELL;
    var s = start(&d);
    s.fight.tool = def.TOOL_PLATE;
    s.screen = def.SCREEN_SUBDUE;
    if (policy.choose(&s, &d).kind != def.ACT_ATTEMPT) return false;
    s.screen = def.SCREEN_SUBDUE_POST;
    if (policy.choose(&s, &d).kind != def.ACT_ATTEMPT) return false;
    return true;
}

fn reportEq(a: *const sim.SimReport, b: *const sim.SimReport) bool {
    if (a.fights != b.fights) return false;
    if (a.actions != b.actions) return false;
    if (a.rare_fights != b.rare_fights) return false;
    if (a.rare_actions != b.rare_actions) return false;
    if (a.ascents != b.ascents) return false;
    if (a.switch_fights != b.switch_fights) return false;
    if (a.prompts != b.prompts) return false;
    if (a.subdue != b.subdue) return false;
    if (a.kill != b.kill) return false;
    if (a.overkill != b.overkill) return false;
    if (a.fled != b.fled) return false;
    if (a.rare_surges != b.rare_surges) return false;
    return true;
}

// Default --sim is unchanged: prepared defaults to 0, so runSim and an
// explicit default-options run match the pre-M13.1 M3 baseline (5 T1 rows,
// 200 fights, seed 98, Hull 150).
fn tDefaultSimUnchanged() bool {
    const d = sim.defaultOptions();
    if (d.prepared != 0) return false;

    const baseline = [5]sim.SimReport{
        .{ .fights = 200, .actions = 1687, .rare_fights = 0, .rare_actions = 0, .ascents = 0, .switch_fights = 200, .prompts = 0, .subdue = 200, .kill = 0, .overkill = 0, .fled = 0, .rare_surges = 0 },
        .{ .fights = 200, .actions = 2045, .rare_fights = 0, .rare_actions = 0, .ascents = 0, .switch_fights = 200, .prompts = 0, .subdue = 200, .kill = 0, .overkill = 0, .fled = 0, .rare_surges = 0 },
        .{ .fights = 200, .actions = 2255, .rare_fights = 0, .rare_actions = 0, .ascents = 0, .switch_fights = 200, .prompts = 0, .subdue = 200, .kill = 0, .overkill = 0, .fled = 0, .rare_surges = 0 },
        .{ .fights = 200, .actions = 2305, .rare_fights = 200, .rare_actions = 2305, .ascents = 8, .switch_fights = 200, .prompts = 292, .subdue = 192, .kill = 0, .overkill = 0, .fled = 0, .rare_surges = 95 },
        .{ .fights = 200, .actions = 1077, .rare_fights = 200, .rare_actions = 1077, .ascents = 3, .switch_fights = 50, .prompts = 73, .subdue = 47, .kill = 0, .overkill = 0, .fled = 150, .rare_surges = 23 },
    };

    var i: i32 = 0;
    while (i < 5) : (i += 1) {
        const plain = sim.runSim(i, 200, 98, 150);
        if (!reportEq(&plain, &baseline[@intCast(usize, i)])) return false;
        const opts = sim.runSimOptions(i, 200, 98, 150, sim.defaultOptions());
        if (!reportEq(&opts, &plain)) return false;
    }
    return true;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    _ = argv;

    report("counter_tool_mapping", tCounterToolMapping());
    report("loadout_tool_kinds", tLoadoutToolKinds());
    report("shell_brine_subdue", tShellBrineSubdue());
    report("shell_without_brine_strike", tShellWithoutBrineStrike());
    report("lure_equip_then_effect", tLureEquipThenEffect());
    report("sonar_equip_then_effect", tSonarEquipThenEffect());
    report("phasing_phase_solid", tPhasingPhaseSolid());
    report("kill_subdue_boundary", tKillSubdueBoundary());
    report("resist_guard", tResistGuard());
    report("modal_attempt", tModalAttempt());
    report("default_sim_unchanged", tDefaultSimUnchanged());

    if (fails != 0) {
        io.write("sim_policy_test FAIL\n");
        os.exit(1);
    }
    io.write("sim_policy_test PASS\n");
}
