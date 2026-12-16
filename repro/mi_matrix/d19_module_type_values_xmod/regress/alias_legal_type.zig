const mid = @import("../../module_value_types_xmod/mid.zig");
const leaf = mid.leaf;

pub fn main() void {
    var p: leaf.Point = leaf.ORIGIN;
    if (p.x != 1 or p.y != 2) {
        @panic("alias_legal_type: Point mismatch");
    }
}
