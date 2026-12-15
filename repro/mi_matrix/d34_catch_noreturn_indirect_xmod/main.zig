const std = @import("std");
const S = struct { a: i32 };
fn die() noreturn { std.os.exit(0); }
fn f() error{Bad}!S { return S{ .a = 7 }; }
fn decode(out: *S) void {
    out.* = f() catch {
        die();
    };
}
pub fn main() void {
    var s: S = undefined;
    decode(&s);
    std.io.write("D34=");
    std.io.printInt(@intCast(i32, s.a));
    std.io.write("\n");
}
