// std_irc.zig — Z98 std lib L5: pure IRC codec (P5-M4D design §6.7).
//
// Pure codec: caller-provided buffers, fixed arrays, no sockets, no app state.
// `sf/src/std.zig` is NOT modified (L5 modules are imported by path).
//
//   ircParseLine(line, out) bool
//       tags/prefix/command/up to 15 params/trailing; untagged lines cap at
//       512 bytes, tagged (IRCv3) lines at 8192.
//   ircTagUnescape(src, out) ?[]const u8
//       IRCv3 tag escapes: \: -> ;, \s -> space, \\ -> \, \r, \n.
//   ircCasefold(mode, src, out) ?[]const u8
//       ascii / rfc1459 / rfc1459-strict.
//   ircIsupport(src, out) bool
//       parse the 11 design tokens.
//   ircCapAccumulate(prev, line, out) ?[]const u8
//       CAP LS 302 multiline accumulation.
//   ircCtcp(msg, out) ?[]const u8
//       ACTION/VERSION/PING body without SOH; DCC and other CTCP are ignored.
//   ircMircRuns(text, out) usize
//       mIRC colour/bold/italic/underline/reset into styled run records.
//   ircSaslPlain(user, pass, out) ?[]const u8
//       "\0user\0pass" base64 via the existing std_base64 encoder.

const base64 = @import("std_base64.zig");
const arena_mod = @import("std_arena.zig");

pub const casemap_ascii: u8 = 0;
pub const casemap_rfc1459: u8 = 1;
pub const casemap_rfc1459_strict: u8 = 2;

pub const mirc_bold: u8 = 1;
pub const mirc_italic: u8 = 2;
pub const mirc_underline: u8 = 4;
pub const mirc_color: u8 = 8;

const MAX_CLASSIC: usize = 512;
const MAX_IRCv3: usize = 8192;

pub const IrcMessage = struct {
    tags: []const u8,
    prefix: []const u8,
    command: []const u8,
    params: [15][]const u8,
    param_count: u8,
    trailing: []const u8,
};

pub const IrcIsupport = struct {
    prefix: []const u8,
    chantypes: []const u8,
    chanmodes: []const u8,
    casemapping: u8,
    nicklen: u32,
    channellen: u32,
    topiclen: u32,
    network: []const u8,
    targmax: []const u8,
    statusmsg: []const u8,
    monitor: u32,
};

fn isDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn lowerByte(c: u8) u8 {
    if (c >= 'A' and c <= 'Z') return c + 32;
    return c;
}

fn eqIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (lowerByte(a[i]) != lowerByte(b[i])) return false;
    }
    return true;
}

fn findByte(s: []const u8, c: u8) usize {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == c) return i;
    }
    return s.len;
}

fn findByteFrom(s: []const u8, start: usize, c: u8) usize {
    var i: usize = start;
    while (i < s.len) : (i += 1) {
        if (s[i] == c) return i;
    }
    return s.len;
}

fn parseU32(s: []const u8) u32 {
    if (s.len == 0) return 0;
    var v: u64 = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (!isDigit(s[i])) return 0;
        v = v * 10 + @intCast(u64, s[i] - '0');
        if (v > 4294967295) return 0;
    }
    return @intCast(u32, v);
}

pub fn ircParseLine(line: []const u8, out: *IrcMessage) bool {
    out.tags = "";
    out.prefix = "";
    out.command = "";
    out.trailing = "";
    out.param_count = 0;
    var k: usize = 0;
    while (k < out.params.len) : (k += 1) out.params[k] = "";

    var tagged: bool = false;
    if (line.len > 0 and line[0] == '@') tagged = true;
    if (tagged) {
        if (line.len > MAX_IRCv3) return false;
    } else {
        if (line.len > MAX_CLASSIC) return false;
    }

    var src: []const u8 = line;
    if (src.len > 0 and src[src.len - 1] == '\n') src = src[0 .. src.len - 1];
    if (src.len > 0 and src[src.len - 1] == '\r') src = src[0 .. src.len - 1];

    var i: usize = 0;
    if (i < src.len and src[i] == '@') {
        const sp = findByte(src, ' ');
        if (sp >= src.len) return false;
        out.tags = src[i + 1 .. sp];
        i = sp + 1;
    }

    if (i < src.len and src[i] == ':') {
        i += 1;
        const sp = findByteFrom(src, i, ' ');
        if (sp >= src.len) return false;
        out.prefix = src[i..sp];
        i = sp + 1;
    }

    while (i < src.len and src[i] == ' ') i += 1;
    if (i >= src.len) return false;
    const cmd_start = i;
    while (i < src.len and src[i] != ' ') i += 1;
    out.command = src[cmd_start..i];

    while (i < src.len) {
        while (i < src.len and src[i] == ' ') i += 1;
        if (i >= src.len) break;
        if (src[i] == ':') {
            out.trailing = src[i + 1 ..];
            break;
        }
        const p_start = i;
        while (i < src.len and src[i] != ' ') i += 1;
        if (out.param_count >= 15) return false;
        out.params[@intCast(usize, out.param_count)] = src[p_start..i];
        out.param_count += 1;
    }
    return true;
}

pub fn ircTagUnescape(src: []const u8, out: []u8) ?[]const u8 {
    if (out.len < src.len) return null;
    var i: usize = 0;
    var o: usize = 0;
    while (i < src.len) {
        if (src[i] == '\\') {
            if (i + 1 >= src.len) {
                i += 1;
            } else {
                const c = src[i + 1];
                if (c == ':') {
                    out[o] = ';';
                } else if (c == 's') {
                    out[o] = ' ';
                } else if (c == '\\') {
                    out[o] = '\\';
                } else if (c == 'r') {
                    out[o] = '\r';
                } else if (c == 'n') {
                    out[o] = '\n';
                } else {
                    out[o] = c;
                }
                o += 1;
                i += 2;
            }
        } else {
            out[o] = src[i];
            o += 1;
            i += 1;
        }
    }
    return out[0..o];
}

pub fn ircCasefold(mode: u8, src: []const u8, out: []u8) ?[]const u8 {
    if (mode > casemap_rfc1459_strict) return null;
    if (out.len < src.len) return null;
    var i: usize = 0;
    while (i < src.len) : (i += 1) {
        const c = src[i];
        var o = c;
        if (c >= 'A' and c <= 'Z') {
            o = c + 32;
        } else if (mode != casemap_ascii) {
            if (c == '[') {
                o = '{';
            } else if (c == ']') {
                o = '}';
            } else if (c == '\\') {
                o = '|';
            } else if (c == '^' and mode == casemap_rfc1459) {
                o = '~';
            }
        }
        out[i] = o;
    }
    return out[0..src.len];
}

pub fn ircIsupport(src: []const u8, out: *IrcIsupport) bool {
    out.prefix = "";
    out.chantypes = "";
    out.chanmodes = "";
    out.casemapping = casemap_rfc1459;
    out.nicklen = 0;
    out.channellen = 0;
    out.topiclen = 0;
    out.network = "";
    out.targmax = "";
    out.statusmsg = "";
    out.monitor = 0;

    var recognized: usize = 0;
    var i: usize = 0;
    while (i < src.len) {
        while (i < src.len and (src[i] == ' ' or src[i] == '\t')) i += 1;
        const start = i;
        while (i < src.len and src[i] != ' ' and src[i] != '\t') i += 1;
        if (i == start) continue;
        const token = src[start..i];
        const eq = findByte(token, '=');
        if (eq >= token.len) continue;
        const key = token[0..eq];
        const val = token[eq + 1 ..];

        if (eqIgnoreCase(key, "PREFIX")) {
            out.prefix = val;
            recognized += 1;
        } else if (eqIgnoreCase(key, "CHANTYPES")) {
            out.chantypes = val;
            recognized += 1;
        } else if (eqIgnoreCase(key, "CHANMODES")) {
            out.chanmodes = val;
            recognized += 1;
        } else if (eqIgnoreCase(key, "CASEMAPPING")) {
            if (eqIgnoreCase(val, "ascii")) {
                out.casemapping = casemap_ascii;
            } else if (eqIgnoreCase(val, "rfc1459")) {
                out.casemapping = casemap_rfc1459;
            } else if (eqIgnoreCase(val, "rfc1459-strict")) {
                out.casemapping = casemap_rfc1459_strict;
            }
            recognized += 1;
        } else if (eqIgnoreCase(key, "NICKLEN")) {
            out.nicklen = parseU32(val);
            recognized += 1;
        } else if (eqIgnoreCase(key, "CHANNELLEN")) {
            out.channellen = parseU32(val);
            recognized += 1;
        } else if (eqIgnoreCase(key, "TOPICLEN")) {
            out.topiclen = parseU32(val);
            recognized += 1;
        } else if (eqIgnoreCase(key, "NETWORK")) {
            out.network = val;
            recognized += 1;
        } else if (eqIgnoreCase(key, "TARGMAX")) {
            out.targmax = val;
            recognized += 1;
        } else if (eqIgnoreCase(key, "STATUSMSG")) {
            out.statusmsg = val;
            recognized += 1;
        } else if (eqIgnoreCase(key, "MONITOR")) {
            out.monitor = parseU32(val);
            recognized += 1;
        }
    }
    return recognized > 0;
}

pub fn ircCapAccumulate(prev: []const u8, line: []const u8, out: []u8) ?[]const u8 {
    var msg: IrcMessage = undefined;
    if (!ircParseLine(line, &msg)) return null;
    if (!eqIgnoreCase(msg.command, "CAP")) return null;
    if (msg.param_count < 2) return null;
    if (!eqIgnoreCase(msg.params[1], "LS")) return null;

    var payload: []const u8 = "";
    if (msg.trailing.len > 0) {
        payload = msg.trailing;
    } else if (msg.param_count >= 3) {
        if (eqBytes(msg.params[2], "*")) {
            if (msg.param_count >= 4) payload = msg.params[3];
        } else {
            payload = msg.params[2];
        }
    }

    var used: usize = 0;
    if (prev.len > 0) {
        if (out.len < prev.len) return null;
        var i: usize = 0;
        while (i < prev.len) : (i += 1) out[i] = prev[i];
        used = prev.len;
    }
    if (payload.len > 0) {
        if (used > 0) {
            if (out.len < used + 1) return null;
            out[used] = ' ';
            used += 1;
        }
        if (out.len < used + payload.len) return null;
        var i: usize = 0;
        while (i < payload.len) : (i += 1) out[used + i] = payload[i];
        used += payload.len;
    }
    return out[0..used];
}

pub fn ircCtcp(msg: *const IrcMessage, out: []u8) ?[]const u8 {
    if (!eqIgnoreCase(msg.command, "PRIVMSG") and !eqIgnoreCase(msg.command, "NOTICE")) {
        return null;
    }
    var payload: []const u8 = msg.trailing;
    if (payload.len == 0 and msg.param_count > 0) {
        payload = msg.params[@intCast(usize, msg.param_count - 1)];
    }
    if (payload.len < 2) return null;
    if (payload[0] != 1 or payload[payload.len - 1] != 1) return null;
    const inner = payload[1 .. payload.len - 1];
    if (inner.len == 0) return null;

    var ce: usize = 0;
    while (ce < inner.len and inner[ce] != ' ') : (ce += 1) {}
    const cmd = inner[0..ce];
    if (eqIgnoreCase(cmd, "DCC")) return null;
    if (!eqIgnoreCase(cmd, "ACTION") and !eqIgnoreCase(cmd, "VERSION") and !eqIgnoreCase(cmd, "PING")) {
        return null;
    }
    if (out.len < inner.len) return null;
    var i: usize = 0;
    while (i < inner.len) : (i += 1) out[i] = inner[i];
    return out[0..inner.len];
}

fn emitRun(out: []u8, off: *usize, style: u8, fg: u8, bg: u8, text: []const u8) ?usize {
    if (text.len == 0) return 0;
    var rem: usize = text.len;
    var tpos: usize = 0;
    var count: usize = 0;
    while (rem > 0) {
        var chunk: usize = rem;
        if (chunk > 65535) chunk = 65535;
        if (off.* > out.len) return null;
        if (out.len - off.* < 5 + chunk) return null;
        out[off.*] = style;
        out[off.* + 1] = fg;
        out[off.* + 2] = bg;
        out[off.* + 3] = @intCast(u8, chunk & 0xFF);
        out[off.* + 4] = @intCast(u8, (chunk >> 8) & 0xFF);
        var k: usize = 0;
        while (k < chunk) : (k += 1) out[off.* + 5 + k] = text[tpos + k];
        off.* += 5 + chunk;
        tpos += chunk;
        rem -= chunk;
        count += 1;
    }
    return count;
}

fn flushRun(out: []u8, off: *usize, style: u8, fg: u8, bg: u8, text: []const u8, start: usize, end: usize) ?usize {
    if (end <= start) return 0;
    return emitRun(out, off, style, fg, bg, text[start..end]);
}

fn readColor(text: []const u8, pos: *usize) u8 {
    var n: usize = 0;
    var v: u32 = 0;
    while (pos.* < text.len and n < 2 and isDigit(text[pos.*])) {
        v = v * 10 + @intCast(u32, text[pos.*] - '0');
        pos.* += 1;
        n += 1;
    }
    if (n == 0) return 0xFF;
    return @intCast(u8, v);
}

pub fn ircMircRuns(text: []const u8, out: []u8) usize {
    var runs: usize = 0;
    var off: usize = 0;
    var style: u8 = 0;
    var fg: u8 = 0xFF;
    var bg: u8 = 0xFF;
    var start: usize = 0;
    var i: usize = 0;

    while (i < text.len) {
        const c = text[i];
        if (c == 3) {
            const n = flushRun(out, &off, style, fg, bg, text, start, i) orelse return runs;
            runs += n;
            var j = i + 1;
            const fg2 = readColor(text, &j);
            var bg2: u8 = 0xFF;
            if (fg2 != 0xFF and j < text.len and text[j] == ',') {
                j += 1;
                bg2 = readColor(text, &j);
            }
            if (fg2 == 0xFF) {
                style = style & ~mirc_color;
                fg = 0xFF;
                bg = 0xFF;
            } else {
                style = style | mirc_color;
                fg = fg2;
                bg = bg2;
            }
            start = j;
            i = j;
        } else if (c == 2) {
            const n = flushRun(out, &off, style, fg, bg, text, start, i) orelse return runs;
            runs += n;
            style = style ^ mirc_bold;
            start = i + 1;
            i += 1;
        } else if (c == 0x1D) {
            const n = flushRun(out, &off, style, fg, bg, text, start, i) orelse return runs;
            runs += n;
            style = style ^ mirc_italic;
            start = i + 1;
            i += 1;
        } else if (c == 0x1F) {
            const n = flushRun(out, &off, style, fg, bg, text, start, i) orelse return runs;
            runs += n;
            style = style ^ mirc_underline;
            start = i + 1;
            i += 1;
        } else if (c == 0x0F) {
            const n = flushRun(out, &off, style, fg, bg, text, start, i) orelse return runs;
            runs += n;
            style = 0;
            fg = 0xFF;
            bg = 0xFF;
            start = i + 1;
            i += 1;
        } else {
            i += 1;
        }
    }
    const n = flushRun(out, &off, style, fg, bg, text, start, text.len) orelse return runs;
    runs += n;
    return runs;
}

pub fn ircSaslPlain(user: []const u8, pass: []const u8, out: []u8) ?[]const u8 {
    var raw: [MAX_IRCv3]u8 = undefined;
    if (user.len > raw.len) return null;
    if (pass.len > raw.len) return null;
    if (user.len + pass.len > raw.len - 2) return null;

    var n: usize = 0;
    raw[n] = 0;
    n += 1;
    var i: usize = 0;
    while (i < user.len) : (i += 1) {
        raw[n + i] = user[i];
    }
    n += user.len;
    raw[n] = 0;
    n += 1;
    i = 0;
    while (i < pass.len) : (i += 1) {
        raw[n + i] = pass[i];
    }
    n += pass.len;

    var arena = arena_mod.init(out);
    const enc = base64.encode(&arena, raw[0..n]) catch return null;
    return enc;
}
