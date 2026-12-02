const std = @import("std");

const CostSlot = struct { kind: i32, amt: i32 };
const ToolRow = struct { id: i32, cost: [3]CostSlot };

fn slot(kind: i32, amt: i32) CostSlot {
    return CostSlot{ .kind = kind, .amt = amt };
}

const NONE_SLOT = CostSlot{ .kind = 0, .amt = 0 };

pub const TOOLS = [_]ToolRow{
    .{ .id = 1, .cost = [3]CostSlot{ slot(2, 3), NONE_SLOT, NONE_SLOT } },
};

pub fn main() void {
    std.io.printInt(TOOLS[0].cost[0].amt);
    std.io.write("\n");
}
