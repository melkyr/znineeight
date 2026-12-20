const mid = @import("alias_reexport_mid.zig");

pub fn main() void {
    if (mid.sub2.x != 7) {
        @panic("alias_reexport: x mismatch");
    }
    if (mid.sub2.add(2, 3) != 5) {
        @panic("alias_reexport: add mismatch");
    }
    mid.sub2.counter = 9;
    if (mid.sub2.counter != 9) {
        @panic("alias_reexport: counter store mismatch");
    }
    const p: *i32 = &mid.sub2.counter;
    if (p.* != 9) {
        @panic("alias_reexport: counter address read mismatch");
    }
    p.* = 11;
    if (mid.sub2.counter != 11) {
        @panic("alias_reexport: counter address store mismatch");
    }
    var pt: mid.sub2.Point = mid.sub2.ORIGIN;
    if (pt.x != 1 or pt.y != 2) {
        @panic("alias_reexport: Point mismatch");
    }
}
