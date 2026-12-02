const std = @import("std");

const MaterialAmt = struct { kind: i32, amt: i32 };

fn upgradeCost(out: *[3]MaterialAmt) void {
    out[0] = MaterialAmt{ .kind = 1, .amt = 2 };
    out[1] = MaterialAmt{ .kind = 3, .amt = 4 };
    out[2] = MaterialAmt{ .kind = 5, .amt = 6 };
}

pub fn main() void {
    var row: [3]MaterialAmt = undefined;
    upgradeCost(&row);
    std.io.printInt(row[0].amt);
    std.io.write(" ");
    std.io.printInt(row[2].amt);
    std.io.write("\n");
}
