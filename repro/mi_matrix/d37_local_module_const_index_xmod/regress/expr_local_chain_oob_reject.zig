pub fn main() void {
    var arr: [2]u8 = undefined;
    const a: usize = 1;
    const b: usize = a + 1;
    arr[b] = 7;
    _ = arr;
}
