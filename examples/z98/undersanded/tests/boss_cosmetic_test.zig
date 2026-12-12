// boss_cosmetic_test.zig — P37 boss-cosmetic cases (Derelict unlock).
//
// Split out of boss_test.zig for M15 LOC; boss_test imports and runs these so
// the main driver still covers the P37 behavior.

const def = @import("../def.zig");
const world = @import("../world.zig");
const game = @import("../game.zig");
const fight = @import("../fight.zig");
const boss = @import("../boss.zig");
const creatures = @import("../creatures_t1.zig");
const tables_t1 = @import("../tables_t1.zig");
const expedition = @import("../expedition.zig");

const BOSS_INDEX: i32 = 18;

pub fn prepare(s: *def.GameState) void {
    game.newGame(s);
    s.exp.active = 1;
    s.exp.zone = 8;
    s.exp.fight_index = 0;
    s.exp.seed = 98;
    var d = creatures.defAt(BOSS_INDEX);
    fight.startFightDef(s, BOSS_INDEX, &d, creatures.rules());
}

pub fn setBoat(s: *def.GameState, hull: i32, speed: i32, cargo: i32, oxygen: i32, precision: i32) void {
    const w = &s.world;
    w.boat[world.BOAT_HULL] = hull;
    w.boat[world.BOAT_SPEED] = speed;
    w.boat[world.BOAT_CARGO] = cargo;
    w.boat[world.BOAT_OXYGEN] = oxygen;
    w.boat[world.BOAT_PRECISION] = precision;
}

fn derelictCosmeticsCase(overkill: bool) bool {
    var s: def.GameState = undefined;
    prepare(&s);
    setBoat(&s, 1, 0, 0, 0, 0);
    boss.startBoss(&s, &s.world);

    const rows = tables_t1.cosmetics();
    var found: i32 = 0;
    var i: usize = 0;
    while (i < rows.len) : (i += 1) {
        if (rows[i].unlock != def.UNLOCK_DERELICT) continue;
        found += 1;
        const bit: u32 = @intCast(u32, 1) << @intCast(u32, i);
        if ((s.world.cosmetics_unlocked & bit) != 0) return false;
    }
    if (found <= 0) return false;

    s.fight.hp = 1;
    s.fight.player_speed = 100;
    if (overkill) {
        s.fight.margin_pct = 0;
    } else {
        s.fight.margin_pct = 1000;
    }
    expedition.expeditionStep(&s, def.ACT_STRIKE);

    if (overkill) {
        if (s.fight.outcome != def.OUT_OVERKILL) return false;
    } else {
        if (s.fight.outcome != def.OUT_KILL) return false;
    }
    if (s.world.boss_kills != 1) return false;

    i = 0;
    while (i < rows.len) : (i += 1) {
        if (rows[i].unlock != def.UNLOCK_DERELICT) continue;
        const bit: u32 = @intCast(u32, 1) << @intCast(u32, i);
        if ((s.world.cosmetics_unlocked & bit) == 0) return false;
    }
    return true;
}

pub fn tDerelictCosmeticsKill() bool {
    return derelictCosmeticsCase(false);
}

pub fn tDerelictCosmeticsOverkill() bool {
    return derelictCosmeticsCase(true);
}
