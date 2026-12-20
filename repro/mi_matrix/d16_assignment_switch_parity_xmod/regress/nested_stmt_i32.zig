var g: i32 = 0;

pub fn main() void {
    var v: u32 = 0;
    v += 1;
    const y: i32 = {
        switch (v) { 0 => g = 1, else => g = 2 }
        3
    };
    _ = y;
}
