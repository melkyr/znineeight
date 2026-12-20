const mid = @import("../../module_value_addr_global_xmod/mid.zig");

pub fn main() void {
    var p: *i32 = &mid.leaf.counter;
    if (p.* != 5) {
        @panic("address_of_member_ok: module member address read mismatch");
    }
    p.* = 11;
    if (mid.leaf.counter != 11) {
        @panic("address_of_member_ok: module member address store mismatch");
    }
}
