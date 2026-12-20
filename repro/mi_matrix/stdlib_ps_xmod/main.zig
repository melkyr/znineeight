// stdlib_ps_xmod — STDLIB std_ps (P5-M4D §6.9) Level 2 text renderer GREEN
// fixture.
//
// Drives the pure PostScript renderer with caller buffers only (no files, no
// allocation, no app state). The exact document bytes are the stdout golden;
// internal checks also pin the escaping and the top-left cell-to-PostScript
// coordinate conversion.
//
// GREEN (contract): deterministic byte-exact stdout is the rendered
// `psBegin` + three `psText` lines + `psEnd` document (RUNRC=0). Any mismatch
// increments g_fail and calls @panic.
const std = @import("std");
const ps = @import("std_ps.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

pub fn main() void {
    const page = ps.PsPage{
        .width_pt = 612,
        .height_pt = 792,
        .cell_w_pt = 6,
        .cell_h_pt = 12,
        .font_size_pt = 10,
    };

    var out: [1024]u8 = undefined;
    var pos: usize = 0;

    const begin_n = ps.psBegin(page, out[pos..]) orelse {
        ck(false, "psBegin");
        return;
    };
    ck(begin_n > 0, "psBegin length");
    pos += begin_n;

    const line1 = ps.psText(page, 0, 0, "Hello (world) \\ ok", out[pos..]) orelse {
        ck(false, "psText line1");
        return;
    };
    ck(line1 > 0, "psText line1 length");
    pos += line1;

    const line2 = ps.psText(page, 2, 3, "A(B)\\C", out[pos..]) orelse {
        ck(false, "psText line2");
        return;
    };
    ck(line2 > 0, "psText line2 length");
    pos += line2;

    const line3 = ps.psText(page, 4, 1, "", out[pos..]) orelse {
        ck(false, "psText line3");
        return;
    };
    ck(line3 > 0, "psText line3 length");
    pos += line3;

    const end_n = ps.psEnd(out[pos..]) orelse {
        ck(false, "psEnd");
        return;
    };
    ck(end_n > 0, "psEnd length");
    pos += end_n;

    // Escaping and the cell conversion are pinned independently of stdout.
    var line: [128]u8 = undefined;
    const esc_n = ps.psText(page, 2, 3, "A(B)\\C", line[0..]) orelse {
        ck(false, "escape line");
        return;
    };
    ck(eqBytes(line[0..esc_n], "12 744 moveto\n(A\\(B\\)\\\\C) show\n"), "escape bytes");

    const empty_n = ps.psText(page, 4, 1, "", line[0..]) orelse {
        ck(false, "empty line");
        return;
    };
    ck(eqBytes(line[0..empty_n], "24 768 moveto\n() show\n"), "empty bytes");

    // Too-small output buffers are rejected, including exact length - 1.
    ck(ps.psBegin(page, line[0 .. begin_n - 1]) == null, "psBegin short");
    ck(ps.psText(page, 2, 3, "A(B)\\C", line[0 .. esc_n - 1]) == null, "psText short");
    ck(ps.psEnd(line[0 .. end_n - 1]) == null, "psEnd short");

    ck(g_fail == 0, "failures");
    std.io.write(out[0..pos]);
}
