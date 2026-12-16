const mid = @import("../../module_value_types_xmod/mid.zig");
const leaf_alias = mid.leaf;

pub fn main() void {
    _ = leaf_alias.Point;
}
