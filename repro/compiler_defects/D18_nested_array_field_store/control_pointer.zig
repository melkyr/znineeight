const std = @import("std");

const Exp = struct { hold: [4]i32, hold_n: i32 };
const State = struct { exp: Exp };

fn reset(s: *State) void {
    const e: *Exp = &s.exp;
    var i: usize = 0;
    while (i < 4) : (i += 1) {
        e.hold[i] = 0;
    }
    e.hold_n = 0;
}

pub fn main() void {
    var s: State = State{ .exp = Exp{ .hold = [4]i32{ 1, 2, 3, 4 }, .hold_n = 4 } };
    reset(&s);
    std.io.printInt(s.exp.hold[0]);
    std.io.write(" ");
    std.io.printInt(s.exp.hold_n);
    std.io.write("\n");
}
