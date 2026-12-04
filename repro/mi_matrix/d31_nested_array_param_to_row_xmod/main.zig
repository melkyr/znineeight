var cube: [2][2][2]i32 = undefined;

fn store(a: [2][2]i32) void {
    cube[1] = a;
}

pub fn main() void {
    cube[0][0][0] = 40;
    cube[0][1][1] = 50;
    store([2][2]i32{
        [2]i32{ 1, 2 },
        [2]i32{ 3, 4 },
    });
    if (cube[1][0][0] != 1 or cube[1][0][1] != 2 or cube[1][1][0] != 3 or cube[1][1][1] != 4) {
        @panic("p04 row nested");
    }
    if (cube[0][0][0] != 40 or cube[0][1][1] != 50) @panic("p04 row sibling");
}
