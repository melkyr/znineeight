var g: i32 = 0;

pub fn main() void {
    const block: i32 = {
        g = 2;
    };
    _ = block;
}
