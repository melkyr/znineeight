const mid = @import("../../module_value_types_xmod/mid.zig");
const leaf = mid.leaf;

pub fn main() void {
    const p: *i32 = &leaf.counter;
    if (p.* != 5) {
        @panic("alias_legal_address: counter address read mismatch");
    }
    p.* = 11;
    if (leaf.counter != 11) {
        @panic("alias_legal_address: counter address store mismatch");
    }
}
