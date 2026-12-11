// irc_test.zig — deterministic fixture recorder for z98irc (Task 17 tests).
//
// usage: irc_test <outdir>
//
// Writes `server.bin`: the recorded IRC server transcript used by the
// test-only `--test-events` replay path. The transcript contains named
// sections selected by the profile `scenario` key. Re-generation is
// byte-stable, so the tier can compare the committed fixture with a fresh
// recording before running the PE.
//
// This generator is deliberately independent of the app: it imports only
// stdlib modules and writes plain IRC lines. The production client still
// enforces TLS 1.3 and reads lines through std_stream.TlsLineReader.
//
// No live network. No real Win98 hardware claim.

const std = @import("std");

const BUF_MAX: usize = 2 * 1024 * 1024;
const MESSAGE_COUNT: usize = 10000;

var g_buf: [BUF_MAX]u8 = undefined;
var g_len: usize = 0;

fn append(s: []const u8) void {
    if (g_len + s.len > g_buf.len) return;
    var i: usize = 0;
    while (i < s.len) : (i += 1) g_buf[g_len + i] = s[i];
    g_len += s.len;
}

fn appendByte(b: u8) void {
    if (g_len >= g_buf.len) return;
    g_buf[g_len] = b;
    g_len += 1;
}

fn appendU32(v: u32) void {
    var tmp: [16]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        append("0");
        return;
    }
    while (x > 0) : (x = x / 10) {
        tmp[n] = @intCast(u8, '0' + (x % 10));
        n += 1;
    }
    while (n > 0) {
        n -= 1;
        appendByte(tmp[n]);
    }
}

// A classic IRC line of exactly `total` bytes (before LF), ending in `marker`.
fn appendClassic(total: usize, marker: []const u8) void {
    const base = ":alice!u@h PRIVMSG #z98 :";
    append(base);
    var fill = total - base.len - marker.len;
    while (fill > 0) : (fill -= 1) appendByte('x');
    append(marker);
    append("\n");
}

// An overlong line: the first 8192 bytes are filler, the injected command
// lives in the continuation that the client must discard.
fn appendOverlong() void {
    var n: usize = 0;
    while (n < 9000) : (n += 1) appendByte('A');
    append(" PRIVMSG #z98 :INJECTED\n");
}

fn appendPrelude() void {
    append(":server CAP * LS * :multi-prefix sasl\n");
    append(":server CAP * LS :away-notify server-time\n");
    append("AUTHENTICATE +\n");
    append(":server 903 z98nick :SASL authentication successful\n");
    append(":server 005 z98nick PREFIX=(ov)@+ CHANTYPES=#& CHANMODES=eIbq,k,flj,CFLMPQcgimnprstz CASEMAPPING=rfc1459 NICKLEN=9 CHANNELLEN=50 TOPICLEN=307 NETWORK=TestNet TARGMAX=PRIVMSG:4 STATUSMSG=@+ MONITOR=100 :are supported\n");
    append(":server 001 z98nick :Welcome to TestNet\n");
    append(":server 332 z98nick #z98 :Welcome topic\n");
    append(":server 353 z98nick = #z98 :@op +voice regular nick2 alice\n");
    append(":server 366 z98nick #z98 :End of NAMES\n");
    append("PING :token-1\n");
}

fn appendFull() void {
    append("== full\n");
    appendPrelude();
    append(":alice!u@h PRIVMSG #z98 :hello world\n");
    append(":alice!u@h PRIVMSG #z98 :\x01ACTION waves\x01\n");
    append(":alice!u@h PRIVMSG #z98 :\x01DCC SEND file 1 2 3\x01\n");
    append(":alice!u@h PRIVMSG #z98 :\x02bold\x02 and \x0304red\x03 text\n");
    appendOverlong();
    appendClassic(512, "cap512");
    appendClassic(513, "cap513");
    var n: usize = 1;
    while (n <= MESSAGE_COUNT) : (n += 1) {
        append(":alice!u@h PRIVMSG #z98 :msg ");
        appendU32(@intCast(u32, n));
        append("\n");
    }
}

fn appendSaslFail() void {
    append("== sasl_fail\n");
    append(":server CAP * LS :multi-prefix sasl\n");
    append("AUTHENTICATE +\n");
    append(":server 904 z98nick :SASL authentication failed\n");
}

fn appendReconnect() void {
    append("== reconnect\n");
    appendPrelude();
    append("ERROR :closing link\n");
}

fn appendOverlongSection() void {
    append("== overlong\n");
    append(":server CAP * LS :multi-prefix sasl\n");
    append(":server 001 z98nick :Welcome to TestNet\n");
    appendOverlong();
    append(":alice!u@h PRIVMSG #z98 :after-overlong\n");
}

fn writeFile(outdir: []const u8, name: []const u8) !void {
    var path: [512]u8 = undefined;
    var n: usize = 0;
    while (n < outdir.len) : (n += 1) path[n] = outdir[n];
    if (n > 0 and path[n - 1] != '/' and path[n - 1] != '\\') {
        path[n] = '/';
        n += 1;
    }
    var i: usize = 0;
    while (i < name.len) : (i += 1) path[n + i] = name[i];
    n += name.len;
    const fd = std.io.fileOpen(path[0..n], true) orelse return error.Open;
    std.io.fileWrite(fd, g_buf[0..g_len]);
    std.io.fileClose(fd);
}

fn argAt(argv: [*][*]u8, i: usize) []const u8 {
    const p: [*]const u8 = @ptrCast([*]const u8, argv[i]);
    var n: usize = 0;
    while (p[n] != 0) : (n += 1) {}
    return p[0..n];
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    if (argc != 2) std.os.exit(2);
    const outdir = argAt(argv, 1);

    append("# z98irc recorded server transcript v1\n");
    appendFull();
    appendSaslFail();
    appendReconnect();
    appendOverlongSection();

    writeFile(outdir, "server.bin") catch {
        std.os.exit(1);
    };
    std.os.exit(0);
}
