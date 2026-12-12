// zero_len_array_init_xmod — D28 (zero-length array const initializer).
//
// This fixture is GREEN under GCC/mingw: it prints `0` for the zero-length
// array's `.len`. It exists so the corpus build stays passing while the
// generated C still contains the invalid-for-OWC empty initializer `{  }`
// for `EMPTY` (the C typedef is `[1]` but no element is listed). See NOTES.md
// and examples/torrent_example_defects.md D28.
const std = @import("std");

const Row = struct { a: i32, b: i32 };

pub const EMPTY = [0]Row{};

pub fn main() void {
    std.io.printInt(@intCast(i32, EMPTY.len));
    std.io.writeByte('\n');
}
