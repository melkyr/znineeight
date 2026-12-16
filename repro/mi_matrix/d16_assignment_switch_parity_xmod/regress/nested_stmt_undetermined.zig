var g: i32 = 0;

pub fn main() void {
    var v: u32 = 0;
    v += 1;
    const y: _ = {
        switch (v) { 0 => g = 1, else => g = 2 }
        3
    };
}
