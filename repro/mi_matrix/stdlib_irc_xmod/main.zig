// stdlib_irc_xmod — STDLIB std_irc (P5-M4D §6.7) pure-codec GREEN fixture.
//
// Drives the pure IRC codec with caller buffers only (no sockets, no app
// state): tags and tag escaping, prefix/command/params/trailing, the classic
// 512-byte and IRCv3 8192-byte caps, casefold modes, all 11 ISUPPORT tokens,
// CTCP ACTION/VERSION/PING with DCC ignored, mIRC styled runs, CAP LS multiline
// accumulation, overlong discard, and the SASL PLAIN base64 vector.
//
// GREEN (contract): deterministic byte-exact stdout `irc codec ok\n` (RUNRC=0).
// Any mismatch increments g_fail and calls @panic.
const std = @import("std");
const irc = @import("std_irc.zig");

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

fn fillLine(buf: []u8, prefix: []const u8, ch: u8) []const u8 {
    var i: usize = 0;
    while (i < prefix.len) : (i += 1) buf[i] = prefix[i];
    while (i < buf.len) : (i += 1) buf[i] = ch;
    return buf[0..buf.len];
}

fn testParse() void {
    const line = "@a=hello\\sworld;b=\\:;c=\\\\ :nick!user@host PRIVMSG #chan :hello world";
    var msg: irc.IrcMessage = undefined;
    ck(irc.ircParseLine(line, &msg), "parse full");
    ck(eqBytes(msg.tags, "a=hello\\sworld;b=\\:;c=\\\\"), "parse tags raw");
    ck(eqBytes(msg.prefix, "nick!user@host"), "parse prefix");
    ck(eqBytes(msg.command, "PRIVMSG"), "parse command");
    ck(msg.param_count == 1, "parse param count");
    ck(eqBytes(msg.params[0], "#chan"), "parse param");
    ck(eqBytes(msg.trailing, "hello world"), "parse trailing");

    var unescaped: [64]u8 = undefined;
    const u = irc.ircTagUnescape(msg.tags, unescaped[0..]) orelse {
        ck(false, "tag unescape");
        return;
    };
    ck(eqBytes(u, "a=hello world;b=;;c=\\"), "tag unescape value");

    var p15: irc.IrcMessage = undefined;
    ck(irc.ircParseLine("CMD a b c d e f g h i j k l m n o", &p15), "parse 15 params");
    ck(p15.param_count == 15, "parse 15 count");
    ck(eqBytes(p15.params[0], "a"), "parse 15 first");
    ck(eqBytes(p15.params[14], "o"), "parse 15 last");
    ck(eqBytes(p15.trailing, ""), "parse 15 no trailing");

    var empty_trail: irc.IrcMessage = undefined;
    ck(irc.ircParseLine("CMD #c :", &empty_trail), "parse empty trailing");
    ck(empty_trail.param_count == 1, "parse empty trailing count");
    ck(eqBytes(empty_trail.trailing, ""), "parse empty trailing value");

    var no_prefix: irc.IrcMessage = undefined;
    ck(irc.ircParseLine("PING :token", &no_prefix), "parse no prefix");
    ck(eqBytes(no_prefix.prefix, ""), "parse no prefix value");
    ck(eqBytes(no_prefix.command, "PING"), "parse no prefix command");
    ck(no_prefix.param_count == 0, "parse no prefix params");
    ck(eqBytes(no_prefix.trailing, "token"), "parse no prefix trailing");

    var bad: irc.IrcMessage = undefined;
    ck(!irc.ircParseLine("", &bad), "parse empty line");
    ck(!irc.ircParseLine("@only-tags", &bad), "parse tags no command");
}

fn testCaps() void {
    var classic: [512]u8 = undefined;
    const c512 = fillLine(classic[0..], "PING ", 'a');
    var msg: irc.IrcMessage = undefined;
    ck(irc.ircParseLine(c512, &msg), "cap 512 accept");
    ck(eqBytes(msg.command, "PING"), "cap 512 command");

    var over: [513]u8 = undefined;
    const c513 = fillLine(over[0..], "PING ", 'a');
    ck(!irc.ircParseLine(c513, &msg), "cap 513 reject");

    var tagged: [8192]u8 = undefined;
    const t8192 = fillLine(tagged[0..], "@t=v PING ", 'a');
    ck(irc.ircParseLine(t8192, &msg), "cap 8192 accept");
    ck(eqBytes(msg.tags, "t=v"), "cap 8192 tags");
    ck(eqBytes(msg.command, "PING"), "cap 8192 command");

    var tagged_over: [8193]u8 = undefined;
    const t8193 = fillLine(tagged_over[0..], "@t=v PING ", 'a');
    ck(!irc.ircParseLine(t8193, &msg), "cap 8193 reject");

    var cont: [513]u8 = undefined;
    const c = fillLine(cont[0..], ":srv PRIVMSG #c :", 'x');
    ck(!irc.ircParseLine(c, &msg), "overlong continuation discard");
}

fn foldEq(mode: u8, src: []const u8, want: []const u8, what: []const u8) void {
    var out: [64]u8 = undefined;
    const got = irc.ircCasefold(mode, src, out[0..]) orelse {
        ck(false, what);
        return;
    };
    ck(eqBytes(got, want), what);
}

fn testCasefold() void {
    foldEq(irc.casemap_ascii, "Nick[\\]^", "nick[\\]^", "casefold ascii");
    foldEq(irc.casemap_rfc1459, "Nick[\\]^", "nick{|}~", "casefold rfc1459");
    foldEq(irc.casemap_rfc1459_strict, "Nick[\\]^", "nick{|}^", "casefold strict");
    foldEq(irc.casemap_ascii, "{}|~", "{}|~", "casefold lowercase keep");
    var small: [2]u8 = undefined;
    ck(irc.ircCasefold(irc.casemap_ascii, "abc", small[0..]) == null, "casefold full");
    var out: [8]u8 = undefined;
    ck(irc.ircCasefold(99, "abc", out[0..]) == null, "casefold bad mode");
}

fn testIsupport() void {
    const src = "PREFIX=(ov)@+ CHANTYPES=#& CHANMODES=beI,k,l,imnpst CASEMAPPING=rfc1459-strict NICKLEN=30 CHANNELLEN=64 TOPICLEN=390 NETWORK=TestNet TARGMAX=PRIVMSG:4,NOTICE:4,JOIN: STATUSMSG=@+ MONITOR=100";
    var isup: irc.IrcIsupport = undefined;
    ck(irc.ircIsupport(src, &isup), "isupport parse");
    ck(eqBytes(isup.prefix, "(ov)@+"), "isupport PREFIX");
    ck(eqBytes(isup.chantypes, "#&"), "isupport CHANTYPES");
    ck(eqBytes(isup.chanmodes, "beI,k,l,imnpst"), "isupport CHANMODES");
    ck(isup.casemapping == irc.casemap_rfc1459_strict, "isupport CASEMAPPING");
    ck(isup.nicklen == 30, "isupport NICKLEN");
    ck(isup.channellen == 64, "isupport CHANNELLEN");
    ck(isup.topiclen == 390, "isupport TOPICLEN");
    ck(eqBytes(isup.network, "TestNet"), "isupport NETWORK");
    ck(eqBytes(isup.targmax, "PRIVMSG:4,NOTICE:4,JOIN:"), "isupport TARGMAX");
    ck(eqBytes(isup.statusmsg, "@+"), "isupport STATUSMSG");
    ck(isup.monitor == 100, "isupport MONITOR");

    var ascii_map: irc.IrcIsupport = undefined;
    ck(irc.ircIsupport("casemapping=ascii NICKLEN=9", &ascii_map), "isupport lowercase keys");
    ck(ascii_map.casemapping == irc.casemap_ascii, "isupport ascii map");
    ck(ascii_map.nicklen == 9, "isupport lowercase nicklen");

    var none: irc.IrcIsupport = undefined;
    ck(!irc.ircIsupport("NOPE=1 :are supported", &none), "isupport unknown tokens");
}

fn testCtcp() void {
    var msg: irc.IrcMessage = undefined;
    var out: [64]u8 = undefined;

    ck(irc.ircParseLine(":n!u@h PRIVMSG #c :\x01ACTION waves\x01", &msg), "ctcp action parse");
    const action = irc.ircCtcp(&msg, out[0..]) orelse {
        ck(false, "ctcp action");
        return;
    };
    ck(eqBytes(action, "ACTION waves"), "ctcp action value");

    ck(irc.ircParseLine(":n!u@h NOTICE #c :\x01VERSION\x01", &msg), "ctcp version parse");
    const version = irc.ircCtcp(&msg, out[0..]) orelse {
        ck(false, "ctcp version");
        return;
    };
    ck(eqBytes(version, "VERSION"), "ctcp version value");

    ck(irc.ircParseLine(":n!u@h PRIVMSG #c :\x01PING 123\x01", &msg), "ctcp ping parse");
    const ping = irc.ircCtcp(&msg, out[0..]) orelse {
        ck(false, "ctcp ping");
        return;
    };
    ck(eqBytes(ping, "PING 123"), "ctcp ping value");

    ck(irc.ircParseLine(":n!u@h PRIVMSG #c :\x01DCC SEND f 1 2 3 4\x01", &msg), "ctcp dcc parse");
    ck(irc.ircCtcp(&msg, out[0..]) == null, "ctcp dcc ignored");

    ck(irc.ircParseLine(":n!u@h PRIVMSG #c :plain text", &msg), "ctcp plain parse");
    ck(irc.ircCtcp(&msg, out[0..]) == null, "ctcp plain ignored");

    ck(irc.ircParseLine(":n!u@h PRIVMSG #c :\x01CLIENTINFO\x01", &msg), "ctcp other parse");
    ck(irc.ircCtcp(&msg, out[0..]) == null, "ctcp other ignored");

    var small: [4]u8 = undefined;
    ck(irc.ircParseLine(":n!u@h PRIVMSG #c :\x01VERSION\x01", &msg), "ctcp small parse");
    ck(irc.ircCtcp(&msg, small[0..]) == null, "ctcp output full");
}

const Run = struct { style: u8, fg: u8, bg: u8, text: []const u8 };

fn nextRun(out: []const u8, off: *usize) Run {
    const o = off.*;
    const n: usize = @intCast(usize, out[o + 3]) | (@intCast(usize, out[o + 4]) << 8);
    var r = Run{ .style = out[o], .fg = out[o + 1], .bg = out[o + 2], .text = out[o + 5 .. o + 5 + n] };
    off.* = o + 5 + n;
    return r;
}

fn testMirc() void {
    var out: [256]u8 = undefined;
    const n = irc.ircMircRuns("a\x02B\x02n\x034C\x03d\x1dI\x1d\x1fU\x1f\x0fZ", out[0..]);
    ck(n == 8, "mirc run count");

    var off: usize = 0;
    var r = nextRun(out[0..], &off);
    ck(eqBytes(r.text, "a") and r.style == 0, "mirc normal a");
    r = nextRun(out[0..], &off);
    ck(eqBytes(r.text, "B") and (r.style & irc.mirc_bold) != 0, "mirc bold");
    r = nextRun(out[0..], &off);
    ck(eqBytes(r.text, "n") and r.style == 0, "mirc normal n");
    r = nextRun(out[0..], &off);
    ck(eqBytes(r.text, "C") and (r.style & irc.mirc_color) != 0 and r.fg == 4 and r.bg == 0xFF, "mirc color");
    r = nextRun(out[0..], &off);
    ck(eqBytes(r.text, "d") and r.style == 0, "mirc color reset");
    r = nextRun(out[0..], &off);
    ck(eqBytes(r.text, "I") and (r.style & irc.mirc_italic) != 0, "mirc italic");
    r = nextRun(out[0..], &off);
    ck(eqBytes(r.text, "U") and (r.style & irc.mirc_underline) != 0, "mirc underline");
    r = nextRun(out[0..], &off);
    ck(eqBytes(r.text, "Z") and r.style == 0, "mirc reset");
    ck(off == 0 + 5 * 8 + 8, "mirc consumed");

    const n2 = irc.ircMircRuns("\x0304,01X\x03", out[0..]);
    ck(n2 == 1, "mirc bg run count");
    off = 0;
    r = nextRun(out[0..], &off);
    ck(eqBytes(r.text, "X") and r.fg == 4 and r.bg == 1, "mirc bg values");

    var small: [4]u8 = undefined;
    ck(irc.ircMircRuns("abc", small[0..]) == 0, "mirc output full");
    ck(irc.ircMircRuns("", out[0..]) == 0, "mirc empty");
}

fn testCap() void {
    var out: [128]u8 = undefined;
    const l1 = ":srv CAP * LS * :multi-prefix sasl";
    const a = irc.ircCapAccumulate("", l1, out[0..]) orelse {
        ck(false, "cap first");
        return;
    };
    ck(eqBytes(a, "multi-prefix sasl"), "cap first value");

    var out2: [128]u8 = undefined;
    const l2 = ":srv CAP * LS :account-notify";
    const b = irc.ircCapAccumulate(a, l2, out2[0..]) orelse {
        ck(false, "cap second");
        return;
    };
    ck(eqBytes(b, "multi-prefix sasl account-notify"), "cap second value");

    var out3: [128]u8 = undefined;
    const l3 = ":srv CAP * LS * :away-notify";
    const c = irc.ircCapAccumulate(b, l3, out3[0..]) orelse {
        ck(false, "cap third");
        return;
    };
    ck(eqBytes(c, "multi-prefix sasl account-notify away-notify"), "cap third value");

    var small: [4]u8 = undefined;
    ck(irc.ircCapAccumulate("", l1, small[0..]) == null, "cap output full");
    var other: [128]u8 = undefined;
    ck(irc.ircCapAccumulate("", ":srv 001 nick :welcome", other[0..]) == null, "cap non-cap line");
}

fn testSasl() void {
    var out: [64]u8 = undefined;
    const got = irc.ircSaslPlain("user", "pass", out[0..]) orelse {
        ck(false, "sasl plain");
        return;
    };
    ck(eqBytes(got, "AHVzZXIAcGFzcw=="), "sasl base64 vector");
    var small: [4]u8 = undefined;
    ck(irc.ircSaslPlain("user", "pass", small[0..]) == null, "sasl output full");
}

pub fn main() void {
    testParse();
    testCaps();
    testCasefold();
    testIsupport();
    testCtcp();
    testMirc();
    testCap();
    testSasl();
    if (g_fail == 0) {
        std.io.write("irc codec ok\n");
    } else {
        std.io.write("irc codec FAIL\n");
    }
}
