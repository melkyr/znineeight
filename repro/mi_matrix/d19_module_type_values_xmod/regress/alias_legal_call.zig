const mid = @import("../../module_value_types_xmod/mid.zig");
const leaf = mid.leaf;

pub fn main() void {
    const n: i32 = leaf.add(2, 3);
    if (n != 5) {
        @panic("alias_legal_call: add mismatch");
    }
}
