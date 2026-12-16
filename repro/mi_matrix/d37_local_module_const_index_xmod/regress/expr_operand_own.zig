const K: u8 = 200;

pub fn check() void {
    var a: [100]u8 = undefined;
    a[K + 100] = 1;
    _ = a;
}
