const U = union(enum) { f: [2]i32, n: i32 };

fn build(a: [2]i32) U {
    const stored: [2]i32 = a;
    return U{ .f = stored };
}

pub fn main() void {
    const u = build([2]i32{ 5, 8 });
    switch (u) {
        .f => |v| {
            if (v[0] != 5 or v[1] != 8) @panic("p27 stored union");
        },
        else => @panic("p27 stored union tag"),
    }
}
