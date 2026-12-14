// P3-M3 entry-stop honesty fixture: module init faults before main. z9dbg
// must report a pre-entry signal stop, not a normal entry stop. The address
// is a non-null unmapped page so the positive runtime fixture stays valid
// under the definite-null analyzer (zero-address casts are a negative test in
// tests/analyzers/null_inttoptr_zero_reject.zig).
var bad: u32 = boom();

fn boom() u32 {
    var p: *u32 = @intToPtr(*u32, 0x1000);
    return p.*;
}

pub fn main() void {}
