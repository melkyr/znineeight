var g: [2]i32 = undefined;

fn store(a: [2]i32) void {
    g = a;
}

pub fn main() void {
    store([2]i32{ 11, 13 });
    if (g[0] != 11 or g[1] != 13) @panic("p07 global");
}
