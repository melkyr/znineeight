// expedition_cosmetics.zig — zone/Z and Derelict cosmetics unlock helpers.
//
// Split out of expedition.zig for M15 LOC. Pure state writes: only the
// World.cosmetics_unlocked bits named by CosmeticRow.unlock are set.

const def = @import("def.zig");
const tables = @import("tables_t1.zig");

// Zone milestones de-gray the 12 cosmetics (R12: `CosmeticRow.unlock` is a
// condition id, the stored bits are item indexes 0..11). Derelict bits stay 0
// until M11.
pub fn unlockZoneCosmetics(w: *def.World, zone: i32) void {
    var cond: i32 = 0;
    switch (zone) {
        0 => cond = def.UNLOCK_Z1,
        1 => cond = def.UNLOCK_Z2,
        2 => cond = def.UNLOCK_Z3,
        else => return,
    }
    const rows = tables.cosmetics();
    var i: usize = 0;
    while (i < rows.len) : (i += 1) {
        if (rows[i].unlock != cond) continue;
        const bit: u32 = @intCast(u32, i);
        w.cosmetics_unlocked = w.cosmetics_unlocked | (@intCast(u32, 1) << bit);
    }
}

// P37: a Derelict defeat (Kill or Overkill) unlocks the condition-4 cosmetics
// (Derelict Cog, Trench Mark, Boss Sigil). This is the only approved M15
// runtime gameplay change; the dock still owns the actual purchase.
pub fn unlockDerelictCosmetics(w: *def.World) void {
    const rows = tables.cosmetics();
    var i: usize = 0;
    while (i < rows.len) : (i += 1) {
        if (rows[i].unlock != def.UNLOCK_DERELICT) continue;
        const bit: u32 = @intCast(u32, i);
        w.cosmetics_unlocked = w.cosmetics_unlocked | (@intCast(u32, 1) << bit);
    }
}
