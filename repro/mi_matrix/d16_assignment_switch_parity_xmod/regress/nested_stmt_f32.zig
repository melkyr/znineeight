var g: i32 = 0;

fn three() f32 { return 3.0; }

pub fn main() void {
    var v: u32 = 0;
    v += 1;
    const y: f32 = {
        switch (v) { 0 => g = 1, else => g = 2 }
        three()
    };
    _ = y;
}
