const mid = @import("../../module_value_types_xmod/mid.zig");
const leaf = mid.leaf;

pub fn main() void {
    leaf.counter = 9;
    if (leaf.counter != 9) {
        @panic("alias_legal_store: counter store mismatch");
    }
}
