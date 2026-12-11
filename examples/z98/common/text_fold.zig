// text_fold.zig — app-common text folding for display and the Win9x clipboard.
//
// Storage, URLs, and wire formats keep the original UTF-8 bytes. Display cells
// fold one codepoint to one ASCII cell (32..126); combining marks are dropped.
// Clipboard output folds to Windows-1252. Any codepoint that has no target
// representation becomes '?' and is counted once per fold session.
//
// The seen table records up to 64 distinct unmapped codepoints. Repeats of a
// recorded codepoint are counted once; codepoints beyond the table are counted
// on every occurrence.

pub const Session = struct {
    unmapped: u32,
    seen: [64]u32,
    seen_n: u8,
};

pub fn initSession() Session {
    var s: Session = undefined;
    s.unmapped = 0;
    s.seen_n = 0;
    var i: usize = 0;
    while (i < s.seen.len) : (i += 1) s.seen[i] = 0;
    return s;
}

const Decoded = struct { cp: u32, len: usize, ok: bool };

fn isCont(b: u8) bool {
    return b >= 0x80 and b <= 0xBF;
}

fn decode(src: []const u8, at: usize) Decoded {
    const b0 = src[at];
    if (b0 < 0x80) return Decoded{ .cp = @intCast(u32, b0), .len = 1, .ok = true };
    if (b0 >= 0xC2 and b0 <= 0xDF) {
        if (at + 1 >= src.len or !isCont(src[at + 1])) return Decoded{ .cp = 0xFFFD, .len = 1, .ok = false };
        const cp = (@intCast(u32, b0 & 0x1F) << 6) | @intCast(u32, src[at + 1] & 0x3F);
        return Decoded{ .cp = cp, .len = 2, .ok = true };
    }
    if (b0 >= 0xE0 and b0 <= 0xEF) {
        if (at + 2 >= src.len or !isCont(src[at + 1]) or !isCont(src[at + 2])) {
            return Decoded{ .cp = 0xFFFD, .len = 1, .ok = false };
        }
        const b1 = src[at + 1];
        if (b0 == 0xE0 and b1 < 0xA0) return Decoded{ .cp = 0xFFFD, .len = 1, .ok = false };
        if (b0 == 0xED and b1 > 0x9F) return Decoded{ .cp = 0xFFFD, .len = 1, .ok = false };
        const cp = (@intCast(u32, b0 & 0x0F) << 12) |
            (@intCast(u32, b1 & 0x3F) << 6) |
            @intCast(u32, src[at + 2] & 0x3F);
        return Decoded{ .cp = cp, .len = 3, .ok = true };
    }
    if (b0 >= 0xF0 and b0 <= 0xF4) {
        if (at + 3 >= src.len or !isCont(src[at + 1]) or !isCont(src[at + 2]) or !isCont(src[at + 3])) {
            return Decoded{ .cp = 0xFFFD, .len = 1, .ok = false };
        }
        const b1 = src[at + 1];
        if (b0 == 0xF0 and b1 < 0x90) return Decoded{ .cp = 0xFFFD, .len = 1, .ok = false };
        if (b0 == 0xF4 and b1 > 0x8F) return Decoded{ .cp = 0xFFFD, .len = 1, .ok = false };
        const cp = (@intCast(u32, b0 & 0x07) << 18) |
            (@intCast(u32, b1 & 0x3F) << 12) |
            (@intCast(u32, src[at + 2] & 0x3F) << 6) |
            @intCast(u32, src[at + 3] & 0x3F);
        return Decoded{ .cp = cp, .len = 4, .ok = true };
    }
    return Decoded{ .cp = 0xFFFD, .len = 1, .ok = false };
}

fn isCombining(cp: u32) bool {
    if (cp >= 0x0300 and cp <= 0x036F) return true;
    if (cp >= 0x1AB0 and cp <= 0x1AFF) return true;
    if (cp >= 0x1DC0 and cp <= 0x1DFF) return true;
    if (cp >= 0x20D0 and cp <= 0x20FF) return true;
    if (cp >= 0xFE20 and cp <= 0xFE2F) return true;
    return false;
}

fn noteUnmapped(s: *Session, cp: u32) void {
    const n: usize = @intCast(usize, s.seen_n);
    var i: usize = 0;
    while (i < n) : (i += 1) {
        if (s.seen[i] == cp) return;
    }
    if (n < s.seen.len) {
        s.seen[n] = cp;
        s.seen_n += 1;
    }
    s.unmapped += 1;
}

fn put(out: []u8, at: *usize, b: u8) bool {
    if (at.* >= out.len) return false;
    out[at.*] = b;
    at.* += 1;
    return true;
}

pub fn displayFold(src: []const u8, out: []u8, session: *Session) ?[]u8 {
    var i: usize = 0;
    var o: usize = 0;
    while (i < src.len) {
        const d = decode(src, i);
        i += d.len;
        if (!d.ok) {
            noteUnmapped(session, 0xFFFD);
            if (!put(out, &o, '?')) return null;
            continue;
        }
        if (isCombining(d.cp)) continue;
        if (d.cp >= 32 and d.cp <= 126) {
            if (!put(out, &o, @intCast(u8, d.cp))) return null;
        } else {
            noteUnmapped(session, d.cp);
            if (!put(out, &o, '?')) return null;
        }
    }
    return out[0..o];
}

fn cp1252Byte(cp: u32) ?u8 {
    if (cp >= 0xA0 and cp <= 0xFF) return @intCast(u8, cp);
    if (cp == 0x20AC) return 0x80;
    if (cp == 0x201A) return 0x82;
    if (cp == 0x0192) return 0x83;
    if (cp == 0x201E) return 0x84;
    if (cp == 0x2026) return 0x85;
    if (cp == 0x2020) return 0x86;
    if (cp == 0x2021) return 0x87;
    if (cp == 0x02C6) return 0x88;
    if (cp == 0x2030) return 0x89;
    if (cp == 0x0160) return 0x8A;
    if (cp == 0x2039) return 0x8B;
    if (cp == 0x0152) return 0x8C;
    if (cp == 0x017D) return 0x8E;
    if (cp == 0x2018) return 0x91;
    if (cp == 0x2019) return 0x92;
    if (cp == 0x201C) return 0x93;
    if (cp == 0x201D) return 0x94;
    if (cp == 0x2022) return 0x95;
    if (cp == 0x2013) return 0x96;
    if (cp == 0x2014) return 0x97;
    if (cp == 0x02DC) return 0x98;
    if (cp == 0x2122) return 0x99;
    if (cp == 0x0161) return 0x9A;
    if (cp == 0x203A) return 0x9B;
    if (cp == 0x0153) return 0x9C;
    if (cp == 0x017E) return 0x9E;
    if (cp == 0x0178) return 0x9F;
    return null;
}

pub fn clipboardFold(src: []const u8, out: []u8, session: *Session) ?[]u8 {
    var i: usize = 0;
    var o: usize = 0;
    while (i < src.len) {
        const d = decode(src, i);
        i += d.len;
        if (!d.ok) {
            noteUnmapped(session, 0xFFFD);
            if (!put(out, &o, '?')) return null;
            continue;
        }
        if (isCombining(d.cp)) continue;
        if (d.cp == 9 or d.cp == 10 or d.cp == 13) {
            if (!put(out, &o, @intCast(u8, d.cp))) return null;
            continue;
        }
        if (d.cp >= 32 and d.cp <= 126) {
            if (!put(out, &o, @intCast(u8, d.cp))) return null;
            continue;
        }
        if (cp1252Byte(d.cp)) |b| {
            if (!put(out, &o, b)) return null;
        } else {
            noteUnmapped(session, d.cp);
            if (!put(out, &o, '?')) return null;
        }
    }
    return out[0..o];
}
