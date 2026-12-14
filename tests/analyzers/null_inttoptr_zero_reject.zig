// null_inttoptr_zero_reject.zig — negative analyzer fixture for the old
// crashinit shape. Reference Zig 0.17 rejects a zero-address cast to a
// non-optional pointer; Z98 classifies @intToPtr(*u32, 0) as definitely null
// and reports ERR_2004_DEFINITE_NULL_DEREF on the dereference.
fn null_inttoptr_zero_deref() u32 {
    var p: *u32 = @intToPtr(*u32, 0);
    return p.*;
}

pub fn main() void {
    _ = null_inttoptr_zero_deref();
}
