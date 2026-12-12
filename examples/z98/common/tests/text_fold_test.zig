// text_fold_test.zig — native gate for the app-common text folding helpers.
//
// Checks ASCII display folding, combining-mark drop, UTF-8 storage passthrough,
// CP1252 clipboard folding, and the once-per-session unmapped counter.

const std = @import("std");
const text_fold = @import("../text_fold.zig");

var g_fail: u32 = 0;

fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) {
        std.io.write(" 1\n");
    } else {
        std.io.write(" 0\n");
        g_fail += 1;
    }
}

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn run() void {
    var session = text_fold.initSession();
    var out: [64]u8 = undefined;

    const ascii = [_]u8{ 'H', 'e', 'l', 'l', 'o', ' ', '9', '8' };
    const display = text_fold.displayFold(ascii[0..], out[0..], &session) orelse {
        ck("display_ascii", false);
        return;
    };
    ck("display_ascii", eq(display, ascii[0..]));
    ck("storage_utf8_unchanged", eq(ascii[0..], "Hello 98"));

    const combining = [_]u8{ 'e', 0xCC, 0x81 };
    const folded = text_fold.displayFold(combining[0..], out[0..], &session) orelse {
        ck("display_combining", false);
        return;
    };
    ck("display_combining", eq(folded, "e"));

    var s1 = text_fold.initSession();
    const accented = [_]u8{ 0xC3, 0xA9 };
    const u1 = text_fold.displayFold(accented[0..], out[0..], &s1) orelse {
        ck("display_unmapped_once", false);
        return;
    };
    const u2 = text_fold.displayFold(accented[0..], out[0..], &s1) orelse {
        ck("display_unmapped_once_again", false);
        return;
    };
    ck("display_unmapped_once", eq(u1, "?") and eq(u2, "?") and s1.unmapped == 1);

    var s2 = text_fold.initSession();
    const emoji = [_]u8{ 0xF0, 0x9F, 0x98, 0x80 };
    _ = text_fold.displayFold(accented[0..], out[0..], &s2) orelse {
        ck("display_distinct_unmapped", false);
        return;
    };
    _ = text_fold.displayFold(emoji[0..], out[0..], &s2) orelse {
        ck("display_distinct_unmapped_2", false);
        return;
    };
    ck("display_distinct_unmapped", s2.unmapped == 2);

    var tiny: [1]u8 = undefined;
    ck("display_short_buffer", text_fold.displayFold(ascii[0..], tiny[0..], &session) == null);
    ck("storage_after_fold", accented[0] == 0xC3 and accented[1] == 0xA9);

    var cs = text_fold.initSession();
    const cafe = [_]u8{ 'c', 'a', 'f', 0xC3, 0xA9 };
    const cp = text_fold.clipboardFold(cafe[0..], out[0..], &cs) orelse {
        ck("clipboard_cp1252", false);
        return;
    };
    const cafe_cp = [_]u8{ 'c', 'a', 'f', 0xE9 };
    ck("clipboard_cp1252", eq(cp, cafe_cp[0..]));

    const euro = [_]u8{ 0xE2, 0x82, 0xAC };
    const ep = text_fold.clipboardFold(euro[0..], out[0..], &cs) orelse {
        ck("clipboard_euro", false);
        return;
    };
    ck("clipboard_euro", ep.len == 1 and ep[0] == 0x80);

    const quote = [_]u8{ 0xE2, 0x80, 0x99 };
    const qp = text_fold.clipboardFold(quote[0..], out[0..], &cs) orelse {
        ck("clipboard_smart_quote", false);
        return;
    };
    ck("clipboard_smart_quote", qp.len == 1 and qp[0] == 0x92);

    var cc = text_fold.initSession();
    const cf = text_fold.clipboardFold(combining[0..], out[0..], &cc) orelse {
        ck("clipboard_combining", false);
        return;
    };
    ck("clipboard_combining", eq(cf, "e"));

    var cu = text_fold.initSession();
    _ = text_fold.clipboardFold(emoji[0..], out[0..], &cu) orelse {
        ck("clipboard_unmapped_once", false);
        return;
    };
    _ = text_fold.clipboardFold(emoji[0..], out[0..], &cu) orelse {
        ck("clipboard_unmapped_once_2", false);
        return;
    };
    ck("clipboard_unmapped_once", cu.unmapped == 1);

    const line = [_]u8{ 'a', '\n', 'b', '\r', 'c' };
    const lp = text_fold.clipboardFold(line[0..], out[0..], &cs) orelse {
        ck("clipboard_controls", false);
        return;
    };
    ck("clipboard_controls", eq(lp, line[0..]));

    var cap = text_fold.initSession();
    var ci: u32 = 0;
    while (ci < 64) : (ci += 1) {
        const unmapped = [_]u8{ 0xC4, @intCast(u8, 0x80 + ci) };
        _ = text_fold.displayFold(unmapped[0..], out[0..], &cap) orelse {
            ck("display_seen64", false);
            return;
        };
        _ = text_fold.displayFold(unmapped[0..], out[0..], &cap) orelse {
            ck("display_seen64_repeat", false);
            return;
        };
    }
    ck("display_seen64", cap.unmapped == 64);

    const beyond = [_]u8{ 0xC5, 0x80 };
    _ = text_fold.displayFold(beyond[0..], out[0..], &cap) orelse {
        ck("display_seen_cap", false);
        return;
    };
    _ = text_fold.displayFold(beyond[0..], out[0..], &cap) orelse {
        ck("display_seen_cap_repeat", false);
        return;
    };
    ck("display_seen_cap_documented", cap.unmapped == 66);

    const first = [_]u8{ 0xC4, 0x80 };
    _ = text_fold.displayFold(first[0..], out[0..], &cap) orelse {
        ck("display_seen_in_table", false);
        return;
    };
    ck("display_seen_in_table_once", cap.unmapped == 66);

    if (g_fail != 0) {
        std.io.write("text_fold_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("text_fold_test ok\n");
}

pub fn main() void {
    run();
}
