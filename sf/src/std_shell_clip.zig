// std_shell_clip.zig — target-neutral clipboard ANSI filter and size cap.
//
// The clipboard getter (std_shell.clipboardGetText via std_shell_pal) returns
// raw OS text. This module sanitizes it into the ANSI subset the Win98 apps
// display and the z98clip handoff accepts, and enforces the 32 KiB cap. No
// Windows/PAL imports so the filter is testable on any target.

pub const MAX_CLIP: usize = 32768;

fn isAccepted(c: u8) bool {
    if (c >= 32 and c <= 126) return true;
    if (c == 9) return true;
    if (c == 10) return true;
    if (c == 13) return true;
    return false;
}

// Copy accepted bytes from src into out, stopping at MAX_CLIP (or out.len when
// the caller buffer is smaller). Every rejected byte is counted in dropped.
pub fn filterText(src: []const u8, out: []u8, dropped: *usize) usize {
    var n: usize = 0;
    var drop: usize = 0;
    var i: usize = 0;
    while (i < src.len) : (i += 1) {
        const c = src[i];
        if (!isAccepted(c)) {
            drop += 1;
        } else if (n < MAX_CLIP and n < out.len) {
            out[n] = c;
            n += 1;
        }
    }
    dropped.* = drop;
    return n;
}

// Expand bare LF bytes to CRLF for CF_TEXT clipboard writes. Existing CRLF
// pairs and lone CR bytes are preserved. Returns the exact output length, or
// null when out cannot hold the expanded text.
pub fn expandLfToCrlf(src: []const u8, out: []u8) ?usize {
    var extra: usize = 0;
    var i: usize = 0;
    while (i < src.len) : (i += 1) {
        if (src[i] == '\n' and (i == 0 or src[i - 1] != '\r')) extra += 1;
    }
    if (extra > out.len) return null;
    if (src.len > out.len - extra) return null;
    var di: usize = 0;
    i = 0;
    while (i < src.len) : (i += 1) {
        if (src[i] == '\n' and (i == 0 or src[i - 1] != '\r')) {
            out[di] = '\r';
            di += 1;
        }
        out[di] = src[i];
        di += 1;
    }
    return di;
}
