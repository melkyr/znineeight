const std = @import("std");

const MaterialAmt = struct { kind: i32, amt: i32 };

fn costRow() [3]MaterialAmt {
    var out: [3]MaterialAmt = [3]MaterialAmt{
        .{ .kind = 1, .amt = 2 },
        .{ .kind = 3, .amt = 4 },
        .{ .kind = 5, .amt = 6 },
    };
    return out;
}

pub fn main() void {
    var row: [3]MaterialAmt = costRow();
    std.io.printInt(row[0].amt);
    std.io.write(" ");
    std.io.printInt(row[2].amt);
    std.io.write("\n");
}
