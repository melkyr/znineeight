extern fn c_extern_row() [3]i32;

pub fn main() void {
    var r: [3]i32 = c_extern_row();
    r[0] = r[0] + 1;
}
