// client.zig — z98irc protocol/state core (Task 17).
//
// Fixed-buffer IRC client state: the 2000-line scrollback ring with RLE styled
// runs, the channel nick list, CAP/SASL registration, PING/PONG, ISUPPORT,
// overlong-discard accounting, input history, nick completion, and a flood
// token bucket. Transport is injected as a send callback so the same state
// machine serves the live TLS socket and the recorded replay harness.
//
// The line reader contract is std_stream.TlsLineReader: a returned line aliases
// the reader's internal buffer and is consumed before the next read. This
// module copies every byte it keeps.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const std_irc = @import("std_irc.zig");

pub const RING_MAX: usize = 2000;
pub const LINE_MAX: usize = 512;
pub const LIST_MAX: usize = 128;
pub const NICK_MAX: usize = 256;
pub const NICK_LEN: usize = 64;
pub const RUN_MAX: usize = 16;
pub const HIST_MAX: usize = 64;
pub const INPUT_MAX: usize = 512;
pub const CAP_MAX: usize = 1024;
pub const SEND_MAX: usize = 16384;
pub const TOPIC_MAX: usize = 256;
pub const CHAN_MAX: usize = 64;

pub const Kind = enum(u8) { chat = 0, action = 1, notice = 2, system = 3 };
pub const Sasl = enum(u8) { none = 0, pending = 1, ok = 2, fail = 3 };

pub const StyleRun = struct {
    off: u16,
    len: u16,
    style: u8,
    fg: u8,
    bg: u8,
};

pub const Message = struct {
    kind: u8,
    nick_len: u8,
    nick: [NICK_LEN]u8,
    text_len: u16,
    text: [LINE_MAX]u8,
    run_count: u8,
    runs: [RUN_MAX]StyleRun,
    seq: u32,
    ts_ms: u32,
};

pub const Ring = struct {
    items: [RING_MAX]Message,
    start: usize,
    count: usize,
    next_seq: u32,
};

pub const Nick = struct {
    len: u8,
    name: [NICK_LEN]u8,
    prefix: u8,
    active: bool,
};

pub const IsupportStore = struct {
    prefix: [32]u8,
    prefix_len: usize,
    chantypes: [16]u8,
    chantypes_len: usize,
    chanmodes: [128]u8,
    chanmodes_len: usize,
    casemapping: u8,
    nicklen: u32,
    channellen: u32,
    topiclen: u32,
    network: [64]u8,
    network_len: usize,
    targmax: [64]u8,
    targmax_len: usize,
    statusmsg: [32]u8,
    statusmsg_len: usize,
    monitor: u32,
};

// Static ISUPPORT scratch keeps the codec's returned slices alive across the
// immediate copy into IsupportStore (a stack temporary would dangle).
var g_isupport_buf: [1024]u8 = undefined;

pub const Client = struct {
    ring: Ring,
    nicks: [NICK_MAX]Nick,
    nick_count: usize,
    caps: [CAP_MAX]u8,
    caps_len: usize,
    cap_done: bool,
    cap_req_sent: bool,
    cap_ack_done: bool,
    cap_end_sent: bool,
    nick_in_use: bool,
    topic: [TOPIC_MAX]u8,
    topic_len: usize,
    channel: [CHAN_MAX]u8,
    channel_len: usize,
    nick: [NICK_LEN]u8,
    nick_len: usize,
    user: [NICK_LEN]u8,
    user_len: usize,
    realname: [128]u8,
    realname_len: usize,
    cred_user: [NICK_LEN]u8,
    cred_user_len: usize,
    cred_pass: [INPUT_MAX]u8,
    cred_pass_len: usize,
    cred_has: bool,
    isupport: IsupportStore,
    sasl: Sasl,
    registered: bool,
    disconnected: bool,
    reconnect_attempt: u32,
    reconnect_delay: u32,
    ping_token: [128]u8,
    ping_len: usize,
    pong_count: u32,
    dcc_ignored: u32,
    overlong: u32,
    classic512: u32,
    classic513: u32,
    chat_count: u32,
    list_shown: usize,
    list_dropped: usize,
    rle_runs: u32,
    hist: [HIST_MAX * INPUT_MAX]u8,
    hist_len: [HIST_MAX]usize,
    hist_count: usize,
    hist_pos: usize,
    flood_tokens: u32,
    flood_last_ms: u32,
    flood_allowed: u32,
    flood_denied: u32,
    sent: [SEND_MAX]u8,
    sent_len: usize,
    send_ok: bool,
    send_fail: u32,
    send_total: u32,
    send_ctx: *void,
    send_fn: fn (*void, []const u8) bool,
};

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn startsWith(s: []const u8, prefix: []const u8) bool {
    if (prefix.len > s.len) return false;
    return eq(s[0..prefix.len], prefix);
}

pub fn contains(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0 or needle.len > hay.len) return false;
    var at: usize = 0;
    while (at + needle.len <= hay.len) : (at += 1) {
        if (eq(hay[at .. at + needle.len], needle)) return true;
    }
    return false;
}

fn copyInto(dst: []u8, src: []const u8) usize {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

fn appendBytes(self: *Client, s: []const u8) void {
    if (self.sent_len + s.len + 1 > SEND_MAX) return;
    var i: usize = 0;
    while (i < s.len) : (i += 1) self.sent[self.sent_len + i] = s[i];
    self.sent_len += s.len;
    self.sent[self.sent_len] = '\n';
    self.sent_len += 1;
}

fn sendCmd(self: *Client, text: []const u8) bool {
    // Never persist a SASL payload in the diagnostic send log. The wire callback
    // still receives the real bytes; only the diagnostic copy is redacted.
    if (startsWith(text, "AUTHENTICATE ") and
        !eq(text, "AUTHENTICATE PLAIN") and
        !eq(text, "AUTHENTICATE +") and
        !eq(text, "AUTHENTICATE *"))
    {
        appendBytes(self, "AUTHENTICATE <redacted>");
    } else {
        appendBytes(self, text);
    }
    const ok = self.send_fn(self.send_ctx, text);
    self.send_total += 1;
    if (ok) {
        self.send_ok = true;
    } else {
        self.send_ok = false;
        self.send_fail += 1;
    }
    return ok;
}

fn addSpace(out: []u8, at: *usize) void {
    if (at.* < out.len) {
        out[at.*] = ' ';
        at.* += 1;
    }
}

fn appendOut(out: []u8, at: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and at.* < out.len) : (i += 1) {
        out[at.*] = s[i];
        at.* += 1;
    }
}

pub fn resetNick(n: *Nick) void {
    n.len = 0;
    n.prefix = 0;
    n.active = false;
    var i: usize = 0;
    while (i < NICK_LEN) : (i += 1) n.name[i] = 0;
}

pub fn init(c: *Client, nick: []const u8, user: []const u8, realname: []const u8, channel: []const u8) void {
    const r: *Ring = &c.ring;
    const ns: *[NICK_MAX]Nick = &c.nicks;
    r.start = 0;
    r.count = 0;
    r.next_seq = 1;
    c.nick_count = 0;
    c.caps_len = 0;
    c.cap_done = false;
    c.cap_req_sent = false;
    c.cap_ack_done = false;
    c.cap_end_sent = false;
    c.nick_in_use = false;
    c.topic_len = 0;
    c.channel_len = copyInto(c.channel[0..], channel);
    c.nick_len = copyInto(c.nick[0..], nick);
    c.user_len = copyInto(c.user[0..], user);
    c.realname_len = copyInto(c.realname[0..], realname);
    c.cred_user_len = 0;
    c.cred_pass_len = 0;
    c.cred_has = false;
    c.isupport.prefix_len = 0;
    c.isupport.chantypes_len = 0;
    c.isupport.chanmodes_len = 0;
    c.isupport.casemapping = std_irc.casemap_rfc1459;
    c.isupport.nicklen = 0;
    c.isupport.channellen = 0;
    c.isupport.topiclen = 0;
    c.isupport.network_len = 0;
    c.isupport.targmax_len = 0;
    c.isupport.statusmsg_len = 0;
    c.isupport.monitor = 0;
    c.sasl = .none;
    c.registered = false;
    c.disconnected = false;
    c.reconnect_attempt = 0;
    c.reconnect_delay = 0;
    c.ping_len = 0;
    c.pong_count = 0;
    c.dcc_ignored = 0;
    c.overlong = 0;
    c.classic512 = 0;
    c.classic513 = 0;
    c.chat_count = 0;
    c.list_shown = 0;
    c.list_dropped = 0;
    c.rle_runs = 0;
    c.hist_count = 0;
    c.hist_pos = 0;
    c.flood_tokens = 5;
    c.flood_last_ms = 0;
    c.flood_allowed = 0;
    c.flood_denied = 0;
    c.sent_len = 0;
    c.send_ok = true;
    c.send_fail = 0;
    c.send_total = 0;
    var i: usize = 0;
    while (i < NICK_MAX) : (i += 1) resetNick(&ns[i]);
}

pub fn setSend(c: *Client, ctx: *void, send_fn: fn (*void, []const u8) bool) void {
    c.send_ctx = ctx;
    c.send_fn = send_fn;
}

pub fn setCredential(c: *Client, bytes: []const u8) void {
    c.cred_user_len = 0;
    c.cred_pass_len = 0;
    c.cred_has = false;
    if (bytes.len == 0) return;
    var colon: usize = bytes.len;
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) {
        if (bytes[i] == ':') {
            colon = i;
            break;
        }
    }
    if (colon >= bytes.len) return;
    c.cred_user_len = copyInto(c.cred_user[0..], bytes[0..colon]);
    c.cred_pass_len = copyInto(c.cred_pass[0..], bytes[colon + 1 ..]);
    c.cred_has = true;
}

pub fn begin(c: *Client) void {
    sendCmd(c, "CAP LS 302");
    var buf: [256]u8 = undefined;
    var at: usize = 0;
    appendOut(buf[0..], &at, "NICK ");
    appendOut(buf[0..], &at, c.nick[0..c.nick_len]);
    sendCmd(c, buf[0..at]);
    at = 0;
    appendOut(buf[0..], &at, "USER ");
    appendOut(buf[0..], &at, c.user[0..c.user_len]);
    appendOut(buf[0..], &at, " 0 * :");
    appendOut(buf[0..], &at, c.realname[0..c.realname_len]);
    sendCmd(c, buf[0..at]);
}

pub fn ringGet(c: *Client, index: usize, out: *Message) bool {
    const r: *Ring = &c.ring;
    if (index >= r.count) return false;
    var idx = r.start + index;
    if (idx >= RING_MAX) idx -= RING_MAX;
    out.* = r.items[idx];
    return true;
}

fn plainMessage(m: *Message, kind: Kind, nick: []const u8, text: []const u8) void {
    m.kind = @enumToInt(kind);
    m.nick_len = @intCast(u8, copyInto(m.nick[0..], nick));
    m.text_len = @intCast(u16, copyInto(m.text[0..], text));
    m.run_count = 0;
    if (m.text_len > 0) {
        m.runs[0] = StyleRun{
            .off = 0,
            .len = m.text_len,
            .style = 0,
            .fg = 0xFF,
            .bg = 0xFF,
        };
        m.run_count = 1;
    }
}

fn styledMessage(m: *Message, kind: Kind, nick: []const u8, text: []const u8) void {
    m.kind = @enumToInt(kind);
    m.nick_len = @intCast(u8, copyInto(m.nick[0..], nick));
    m.text_len = 0;
    m.run_count = 0;
    var scratch: [4096]u8 = undefined;
    const n = std_irc.ircMircRuns(text, scratch[0..]);
    if (n == 0) {
        plainMessage(m, kind, nick, text);
        return;
    }
    var p: usize = 0;
    var toff: usize = 0;
    var r: usize = 0;
    while (r < n) : (r += 1) {
        if (p + 5 > scratch.len) break;
        const style = scratch[p];
        const fg = scratch[p + 1];
        const bg = scratch[p + 2];
        const len: usize = @intCast(usize, scratch[p + 3]) | (@intCast(usize, scratch[p + 4]) << 8);
        p += 5;
        if (p + len > scratch.len) break;
        var take = len;
        if (toff + take > LINE_MAX) take = LINE_MAX - toff;
        var i: usize = 0;
        while (i < take) : (i += 1) m.text[toff + i] = scratch[p + i];
        if (take > 0 and m.run_count < RUN_MAX) {
            m.runs[@intCast(usize, m.run_count)] = StyleRun{
                .off = @intCast(u16, toff),
                .len = @intCast(u16, take),
                .style = style,
                .fg = fg,
                .bg = bg,
            };
            m.run_count += 1;
        }
        toff += take;
        p += len;
        if (toff >= LINE_MAX) break;
    }
    m.text_len = @intCast(u16, toff);
    if (m.run_count == 0 and m.text_len > 0) {
        m.runs[0] = StyleRun{ .off = 0, .len = m.text_len, .style = 0, .fg = 0xFF, .bg = 0xFF };
        m.run_count = 1;
    }
}

pub fn pushMessage(c: *Client, kind: Kind, nick: []const u8, text: []const u8, now_ms: u32) void {
    const r: *Ring = &c.ring;
    var idx: usize = 0;
    if (r.count < RING_MAX) {
        idx = r.start + r.count;
        if (idx >= RING_MAX) idx -= RING_MAX;
        r.count += 1;
    } else {
        idx = r.start;
        r.start += 1;
        if (r.start >= RING_MAX) r.start = 0;
    }
    var m: Message = undefined;
    if (kind == .system) {
        plainMessage(&m, kind, "", text);
    } else {
        styledMessage(&m, kind, nick, text);
    }
    m.seq = r.next_seq;
    r.next_seq += 1;
    m.ts_ms = now_ms;
    if (kind == .chat or kind == .action) c.chat_count += 1;
    c.rle_runs += m.run_count;
    r.items[idx] = m;
}

fn fold(mode: u8, src: []const u8, out: []u8) []const u8 {
    if (std_irc.ircCasefold(mode, src, out)) |f| return f;
    const n = copyInto(out, src);
    return out[0..n];
}

fn nickFind(c: *Client, name: []const u8) ?usize {
    const ns: *[NICK_MAX]Nick = &c.nicks;
    var a: [NICK_LEN]u8 = undefined;
    var b: [NICK_LEN]u8 = undefined;
    const want = fold(c.isupport.casemapping, name, a[0..]);
    var i: usize = 0;
    while (i < c.nick_count) : (i += 1) {
        const have = fold(c.isupport.casemapping, ns[i].name[0..ns[i].len], b[0..]);
        if (eq(want, have)) return i;
    }
    return null;
}

fn nickAdd(c: *Client, name: []const u8, prefix: u8) void {
    if (name.len == 0) return;
    if (nickFind(c, name) != null) return;
    if (c.nick_count >= NICK_MAX) return;
    const ns: *[NICK_MAX]Nick = &c.nicks;
    const n = &ns[c.nick_count];
    resetNick(n);
    n.len = @intCast(u8, copyInto(n.name[0..], name));
    n.prefix = prefix;
    n.active = true;
    c.nick_count += 1;
}

fn nickRemove(c: *Client, name: []const u8) void {
    const ns: *[NICK_MAX]Nick = &c.nicks;
    const idx = nickFind(c, name) orelse return;
    var i = idx;
    while (i + 1 < c.nick_count) : (i += 1) {
        ns[i] = ns[i + 1];
    }
    c.nick_count -= 1;
    resetNick(&ns[c.nick_count]);
}

fn nickRename(c: *Client, old: []const u8, newname: []const u8) void {
    const ns: *[NICK_MAX]Nick = &c.nicks;
    const idx = nickFind(c, old) orelse {
        nickAdd(c, newname, 0);
        return;
    };
    ns[idx].len = @intCast(u8, copyInto(ns[idx].name[0..], newname));
}

fn parseNames(c: *Client, text: []const u8) void {
    var p: usize = 0;
    while (p < text.len) {
        while (p < text.len and text[p] == ' ') : (p += 1) {}
        const start = p;
        while (p < text.len and text[p] != ' ') : (p += 1) {}
        if (p == start) break;
        var name = text[start..p];
        var prefix: u8 = 0;
        while (name.len > 0) {
            const ch = name[0];
            if (ch == '@' or ch == '+' or ch == '%' or ch == '&' or ch == '~') {
                prefix = ch;
                name = name[1..];
            } else {
                break;
            }
        }
        if (name.len > 0) nickAdd(c, name, prefix);
    }
}

fn sourceNick(prefix: []const u8) []const u8 {
    var end: usize = prefix.len;
    var i: usize = 0;
    while (i < prefix.len) : (i += 1) {
        if (prefix[i] == '!' or prefix[i] == '@') {
            end = i;
            break;
        }
    }
    return prefix[0..end];
}

fn capsHave(c: *Client, token: []const u8) bool {
    var p: usize = 0;
    const caps = c.caps[0..c.caps_len];
    while (p < caps.len) {
        while (p < caps.len and caps[p] == ' ') : (p += 1) {}
        const start = p;
        while (p < caps.len and caps[p] != ' ') : (p += 1) {}
        if (p > start and eq(caps[start..p], token)) return true;
    }
    return false;
}

fn sendCapEnd(c: *Client) void {
    if (c.cap_end_sent) return;
    c.cap_end_sent = true;
    sendCmd(c, "CAP END");
}

fn startSaslPlain(c: *Client) void {
    if (c.sasl != .none) return;
    sendCmd(c, "AUTHENTICATE PLAIN");
    c.sasl = .pending;
}

fn onCapDone(c: *Client) void {
    if (c.caps_len > 0) {
        var buf: [CAP_MAX + 16]u8 = undefined;
        var at: usize = 0;
        appendOut(buf[0..], &at, "CAP REQ :");
        appendOut(buf[0..], &at, c.caps[0..c.caps_len]);
        sendCmd(c, buf[0..at]);
        c.cap_req_sent = true;
    }
    if (c.cred_has and capsHave(c, "sasl")) {
        return;
    }
    sendCapEnd(c);
}

fn handleCap(c: *Client, line: []const u8, msg: *const std_irc.IrcMessage) void {
    if (msg.param_count < 2) return;
    if (eq(msg.params[1], "LS")) {
        var tmp: [CAP_MAX]u8 = undefined;
        if (std_irc.ircCapAccumulate(c.caps[0..c.caps_len], line, tmp[0..])) |acc| {
            c.caps_len = copyInto(c.caps[0..], acc);
        }
        var more = false;
        if (msg.param_count >= 3 and eq(msg.params[2], "*")) more = true;
        if (!more and !c.cap_done) {
            c.cap_done = true;
            onCapDone(c);
        }
    } else if (eq(msg.params[1], "ACK")) {
        if (c.cap_done and !c.cap_ack_done) {
            c.cap_ack_done = true;
            if (c.cred_has and capsHave(c, "sasl")) {
                startSaslPlain(c);
            } else {
                sendCapEnd(c);
            }
        }
    }
}

fn handleIsupport(c: *Client, msg: *const std_irc.IrcMessage) void {
    var at: usize = 0;
    var i: usize = 1;
    while (i < msg.param_count) : (i += 1) {
        if (i > 1) addSpace(g_isupport_buf[0..], &at);
        appendOut(g_isupport_buf[0..], &at, msg.params[i]);
    }
    if (msg.trailing.len > 0) {
        if (at > 0) addSpace(g_isupport_buf[0..], &at);
        appendOut(g_isupport_buf[0..], &at, msg.trailing);
    }
    var out: std_irc.IrcIsupport = undefined;
    if (!std_irc.ircIsupport(g_isupport_buf[0..at], &out)) return;
    const pfx: []const u8 = out.prefix;
    const cht: []const u8 = out.chantypes;
    const chm: []const u8 = out.chanmodes;
    const net: []const u8 = out.network;
    const tgm: []const u8 = out.targmax;
    const stm: []const u8 = out.statusmsg;
    const isp: *IsupportStore = &c.isupport;
    isp.prefix_len = copyInto(isp.prefix[0..], pfx);
    isp.chantypes_len = copyInto(isp.chantypes[0..], cht);
    isp.chanmodes_len = copyInto(isp.chanmodes[0..], chm);
    isp.casemapping = out.casemapping;
    isp.nicklen = out.nicklen;
    isp.channellen = out.channellen;
    isp.topiclen = out.topiclen;
    isp.network_len = copyInto(isp.network[0..], net);
    isp.targmax_len = copyInto(isp.targmax[0..], tgm);
    isp.statusmsg_len = copyInto(isp.statusmsg[0..], stm);
    isp.monitor = out.monitor;
}

fn handleSaslPayload(c: *Client) void {
    var raw: [INPUT_MAX + NICK_LEN + 2]u8 = undefined;
    var at: usize = 0;
    appendOut(raw[0..], &at, c.cred_user[0..c.cred_user_len]);
    appendOut(raw[0..], &at, ":");
    appendOut(raw[0..], &at, c.cred_pass[0..c.cred_pass_len]);
    var enc: [CAP_MAX]u8 = undefined;
    if (std_irc.ircSaslPlain(c.cred_user[0..c.cred_user_len], c.cred_pass[0..c.cred_pass_len], enc[0..])) |b64| {
        var buf: [CAP_MAX + 16]u8 = undefined;
        var p: usize = 0;
        appendOut(buf[0..], &p, "AUTHENTICATE ");
        appendOut(buf[0..], &p, b64);
        sendCmd(c, buf[0..p]);
    } else {
        _ = at;
        _ = raw;
        sendCmd(c, "AUTHENTICATE *");
    }
}

fn handlePrivmsg(c: *Client, msg: *const std_irc.IrcMessage, now_ms: u32) void {
    var body: []const u8 = msg.trailing;
    if (body.len == 0 and msg.param_count > 0) {
        body = msg.params[@intCast(usize, msg.param_count - 1)];
    }
    const src = sourceNick(msg.prefix);
    if (body.len >= 2 and body[0] == 1) {
        if (contains(body, "DCC")) {
            c.dcc_ignored += 1;
            return;
        }
        var ctcp: [LINE_MAX]u8 = undefined;
        if (std_irc.ircCtcp(msg, ctcp[0..])) |inner| {
            if (startsWith(inner, "ACTION ")) {
                pushMessage(c, .action, src, inner[7..], now_ms);
            }
        }
        return;
    }
    pushMessage(c, .chat, src, body, now_ms);
}

fn handleList(c: *Client, msg: *const std_irc.IrcMessage, now_ms: u32) void {
    if (eq(msg.command, "321")) {
        c.list_shown = 0;
        c.list_dropped = 0;
        var buf: [64]u8 = undefined;
        var at: usize = 0;
        appendOut(buf[0..], &at, "list start");
        if (msg.trailing.len > 0) {
            addSpace(buf[0..], &at);
            appendOut(buf[0..], &at, msg.trailing);
        }
        pushMessage(c, .system, "", buf[0..at], now_ms);
        return;
    }
    if (eq(msg.command, "322")) {
        if (c.list_shown >= LIST_MAX) {
            c.list_dropped += 1;
            return;
        }
        var buf: [LINE_MAX]u8 = undefined;
        var at: usize = 0;
        appendOut(buf[0..], &at, "list");
        var chan: []const u8 = "";
        if (msg.param_count >= 2) chan = msg.params[1];
        if (chan.len > 0) {
            addSpace(buf[0..], &at);
            appendOut(buf[0..], &at, chan);
        }
        var users: []const u8 = "";
        if (msg.param_count >= 3) users = msg.params[2];
        if (users.len > 0) {
            addSpace(buf[0..], &at);
            appendOut(buf[0..], &at, users);
        }
        if (msg.trailing.len > 0) {
            addSpace(buf[0..], &at);
            appendOut(buf[0..], &at, msg.trailing);
        }
        pushMessage(c, .system, "", buf[0..at], now_ms);
        c.list_shown += 1;
        return;
    }
    if (eq(msg.command, "323")) {
        var buf: [64]u8 = undefined;
        var at: usize = 0;
        appendOut(buf[0..], &at, "list end");
        if (c.list_dropped > 0) appendOut(buf[0..], &at, " (truncated)");
        pushMessage(c, .system, "", buf[0..at], now_ms);
        c.list_shown = 0;
        c.list_dropped = 0;
    }
}

pub fn noteOverflow(c: *Client) void {
    c.overlong += 1;
}


pub fn handleServerLine(c: *Client, line: []const u8, now_ms: u32) void {
    if (line.len == 512) c.classic512 += 1;
    if (line.len == 513) c.classic513 += 1;
    var msg: std_irc.IrcMessage = undefined;
    if (!std_irc.ircParseLine(line, &msg)) return;

    if (eq(msg.command, "CAP")) {
        handleCap(c, line, &msg);
    } else if (eq(msg.command, "AUTHENTICATE")) {
        if (msg.param_count >= 1 and eq(msg.params[0], "+")) {
            if (c.cred_has) {
                if (c.sasl == .none) startSaslPlain(c);
                handleSaslPayload(c);
            } else {
                sendCmd(c, "AUTHENTICATE *");
            }
        }
    } else if (eq(msg.command, "903")) {
        c.sasl = .ok;
        sendCapEnd(c);
    } else if (eq(msg.command, "904") or eq(msg.command, "905") or eq(msg.command, "906")) {
        c.sasl = .fail;
        c.disconnected = true;
        sendCmd(c, "QUIT :SASL failed");
    } else if (eq(msg.command, "433")) {
        c.nick_in_use = true;
        pushMessage(c, .system, "", "nickname in use", now_ms);
    } else if (eq(msg.command, "005")) {
        handleIsupport(c, &msg);
    } else if (eq(msg.command, "001")) {
        c.registered = true;
        if (c.channel_len > 0) {
            var buf: [CHAN_MAX + 8]u8 = undefined;
            var at: usize = 0;
            appendOut(buf[0..], &at, "JOIN ");
            appendOut(buf[0..], &at, c.channel[0..c.channel_len]);
            sendCmd(c, buf[0..at]);
        }
    } else if (eq(msg.command, "332")) {
        if (msg.trailing.len > 0) c.topic_len = copyInto(c.topic[0..], msg.trailing);
    } else if (eq(msg.command, "331")) {
        c.topic_len = 0;
    } else if (eq(msg.command, "353")) {
        parseNames(c, msg.trailing);
    } else if (eq(msg.command, "PING")) {
        var token: []const u8 = msg.trailing;
        if (token.len == 0 and msg.param_count > 0) token = msg.params[0];
        c.ping_len = copyInto(c.ping_token[0..], token);
        c.pong_count += 1;
        var buf: [160]u8 = undefined;
        var at: usize = 0;
        appendOut(buf[0..], &at, "PONG :");
        appendOut(buf[0..], &at, c.ping_token[0..c.ping_len]);
        sendCmd(c, buf[0..at]);
    } else if (eq(msg.command, "321") or eq(msg.command, "322") or eq(msg.command, "323")) {
        handleList(c, &msg, now_ms);
    } else if (eq(msg.command, "PRIVMSG")) {
        handlePrivmsg(c, &msg, now_ms);
    } else if (eq(msg.command, "NOTICE")) {
        const src = sourceNick(msg.prefix);
        pushMessage(c, .notice, src, msg.trailing, now_ms);
    } else if (eq(msg.command, "JOIN")) {
        const src = sourceNick(msg.prefix);
        nickAdd(c, src, 0);
    } else if (eq(msg.command, "PART")) {
        nickRemove(c, sourceNick(msg.prefix));
    } else if (eq(msg.command, "QUIT")) {
        nickRemove(c, sourceNick(msg.prefix));
    } else if (eq(msg.command, "NICK")) {
        var newname: []const u8 = msg.trailing;
        if (newname.len == 0 and msg.param_count > 0) newname = msg.params[0];
        nickRename(c, sourceNick(msg.prefix), newname);
    } else if (eq(msg.command, "ERROR")) {
        c.disconnected = true;
        c.reconnect_attempt += 1;
        c.reconnect_delay = backoffMs(c.reconnect_attempt);
    }
}

pub fn complete(c: *Client, prefix: []const u8, out: []u8) ?[]const u8 {
    const ns: *[NICK_MAX]Nick = &c.nicks;
    var a: [NICK_LEN]u8 = undefined;
    var b: [NICK_LEN]u8 = undefined;
    const want = fold(c.isupport.casemapping, prefix, a[0..]);
    var i: usize = 0;
    while (i < c.nick_count) : (i += 1) {
        const have = fold(c.isupport.casemapping, ns[i].name[0..ns[i].len], b[0..]);
        if (have.len < want.len) continue;
        if (eq(have[0..want.len], want)) {
            return out[0..copyInto(out, ns[i].name[0..ns[i].len])];
        }
    }
    return null;
}

fn histSet(c: *Client, row: usize, text: []const u8) void {
    const base = row * INPUT_MAX;
    var n = text.len;
    if (n > INPUT_MAX) n = INPUT_MAX;
    var i: usize = 0;
    while (i < n) : (i += 1) c.hist[base + i] = text[i];
    c.hist_len[row] = n;
}

fn histGet(c: *Client, row: usize, out: []u8) []const u8 {
    const base = row * INPUT_MAX;
    const n = c.hist_len[row];
    var i: usize = 0;
    while (i < n and i < out.len) : (i += 1) out[i] = c.hist[base + i];
    return out[0..i];
}

fn histSame(c: *Client, row: usize, text: []const u8) bool {
    const base = row * INPUT_MAX;
    if (c.hist_len[row] != text.len) return false;
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        if (c.hist[base + i] != text[i]) return false;
    }
    return true;
}

pub fn historyPush(c: *Client, text: []const u8) void {
    if (text.len == 0) return;
    if (c.hist_count > 0 and histSame(c, c.hist_count - 1, text)) {
        c.hist_pos = c.hist_count;
        return;
    }
    if (c.hist_count < HIST_MAX) {
        histSet(c, c.hist_count, text);
        c.hist_count += 1;
    } else {
        var i: usize = 1;
        while (i < HIST_MAX) : (i += 1) {
            c.hist_len[i - 1] = c.hist_len[i];
            const src = i * INPUT_MAX;
            const dst = (i - 1) * INPUT_MAX;
            var k: usize = 0;
            while (k < INPUT_MAX) : (k += 1) c.hist[dst + k] = c.hist[src + k];
        }
        histSet(c, HIST_MAX - 1, text);
        c.hist_count = HIST_MAX;
    }
    c.hist_pos = c.hist_count;
}

pub fn historyPrev(c: *Client, out: []u8) ?[]const u8 {
    if (c.hist_pos == 0 or c.hist_count == 0) return null;
    c.hist_pos -= 1;
    if (c.hist_pos >= c.hist_count) c.hist_pos = c.hist_count - 1;
    return histGet(c, c.hist_pos, out);
}

pub fn historyNext(c: *Client, out: []u8) ?[]const u8 {
    if (c.hist_count == 0) return null;
    if (c.hist_pos + 1 >= c.hist_count) {
        c.hist_pos = c.hist_count;
        return null;
    }
    c.hist_pos += 1;
    return histGet(c, c.hist_pos, out);
}

pub fn floodAllow(c: *Client, now_ms: u32) bool {
    var refill: u32 = 0;
    if (now_ms > c.flood_last_ms) {
        refill = (now_ms - c.flood_last_ms) / 1000;
    }
    if (refill > 0) {
        c.flood_tokens += refill;
        if (c.flood_tokens > 5) c.flood_tokens = 5;
        c.flood_last_ms = now_ms;
    }
    if (c.flood_tokens > 0) {
        c.flood_tokens -= 1;
        c.flood_last_ms = now_ms;
        c.flood_allowed += 1;
        return true;
    }
    c.flood_denied += 1;
    return false;
}

pub fn backoffMs(attempt: u32) u32 {
    if (attempt == 0) return 1000;
    var idx = attempt - 1;
    if (idx > 5) idx = 5;
    if (idx == 0) return 1000;
    if (idx == 1) return 2000;
    if (idx == 2) return 4000;
    if (idx == 3) return 8000;
    if (idx == 4) return 16000;
    return 30000;
}

pub fn pongCount(c: *Client) u32 {
    return c.pong_count;
}

pub fn send(c: *Client, text: []const u8) bool {
    return sendCmd(c, text);
}
