const std = @import("std");
const E8 = enum(u8) { A, B };
const E64 = enum(i64) { X, Y };
const S = struct {
    ok: i32,
    a1: u1,
    a3: u3,
    s7: i7,
    a16: u16,
    s16: i16,
    a64: u64,
    s64: i64,
    f32v: f32,
    f64v: f64,
    b: bool,
    e8: E8,
    e64: E64,
};

pub fn main() void {
    var s: S = S{
        .ok = 9,
        .a1 = undefined,
        .a3 = undefined,
        .s7 = undefined,
        .a16 = undefined,
        .s16 = undefined,
        .a64 = undefined,
        .s64 = undefined,
        .f32v = undefined,
        .f64v = undefined,
        .b = undefined,
        .e8 = undefined,
        .e64 = undefined,
    };
    std.io.printInt(s.ok);
    std.io.writeByte('\n');
}
