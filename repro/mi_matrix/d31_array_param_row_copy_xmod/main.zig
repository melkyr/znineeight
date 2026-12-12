fn rowNested(a: [2][2][2]i32) [2][2]i32 {
    const r: [2][2]i32 = a[1];
    return r;
}

pub fn main() void {
    const n = [2][2][2]i32{
        [2][2]i32{ [2]i32{ 40, 41 }, [2]i32{ 42, 43 } },
        [2][2]i32{ [2]i32{ 1, 2 }, [2]i32{ 3, 4 } },
    };
    const q = rowNested(n);
    if (q[0][0] != 1 or q[0][1] != 2 or q[1][0] != 3 or q[1][1] != 4) @panic("p13 nested row copy");
}
