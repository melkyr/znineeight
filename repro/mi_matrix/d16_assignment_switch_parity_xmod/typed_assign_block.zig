var g: i32 = 0;
const E = error{Bad};

pub fn main() void {
    const y: ?i32 = {
        g = 1;
    };
    const z: E!i32 = {
        g = 1;
    };
    _ = y;
    _ = z;
}
