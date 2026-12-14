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
const arena_mod = @import("std_arena.zig");
const tls = @import("std_tls.zig");
const x509 = @import("std_x509.zig");
const rand = @import("std_rand.zig");
const tls12 = @import("../../../../repro/mi_matrix/stdlib_tls12_handshake_xmod/ecdsa_aes_data.zig");

const BUF_MAX: usize = 2 * 1024 * 1024;
const MESSAGE_COUNT: usize = 10000;

// Test-only would-block marker understood by the app's memory source. It splits
// the overlong continuation and makes the discard path retry across reads.
const WB_MARKER = [_]u8{ 0, 'Z', '9', '8', 'W', 'B', 0 };

var g_buf: [BUF_MAX]u8 = undefined;
var g_len: usize = 0;
var g_store_buf: [32768]u8 = undefined;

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

// An overlong line with an exact 8192-byte prefix. The injected command starts
// immediately in the continuation, so a client that parses the tail would run
// it. The overflow path must discard the whole physical line.
fn appendOverlong() void {
    var n: usize = 0;
    while (n < 8192) : (n += 1) appendByte('B');
    appendByte('X');
    appendByte('X');
    n = 0;
    while (n < WB_MARKER.len) : (n += 1) appendByte(WB_MARKER[n]);
    append("PRIVMSG #z98 :INJECTED\n");
}

// An overlong line whose 8192nd byte is CR: the reader strips it, returns 8191
// bytes, and carries a pending CR. The next byte is not LF, so the prefix and
// the whole continuation must be discarded.
fn appendCrOverlong() void {
    var n: usize = 0;
    while (n < 8191) : (n += 1) appendByte('A');
    appendByte('\r');
    append("PRIVMSG #z98 :CRINJECTED\n");
}

// A valid exactly-8192-byte tagged line. The reader sees a full buffer, but the
// next byte is the terminator, so the line must be accepted (not discarded).
fn appendFull8192() void {
    append("@t=");
    var fill: usize = 8192 - 3 - 23;
    while (fill > 0) : (fill -= 1) appendByte('F');
    append(" PRIVMSG #z98 :full8192\n");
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
    appendCrOverlong();
    appendFull8192();
    append(":alice!u@h PRIVMSG #z98 :after-overlong\n");
}

fn appendLongline() void {
    append("== longline\n");
    append(":server CAP * LS :multi-prefix sasl\n");
    append(":server 001 z98nick :Welcome to TestNet\n");
    append(":alice!u@h PRIVMSG #z98 :");
    var n: usize = 0;
    while (n < 200) : (n += 1) appendByte('A');
    append("TAILMARK\n");
    append(":alice!u@h PRIVMSG #z98 :caf");
    appendByte(0xC3);
    appendByte(0xA9);
    append(" ");
    appendByte(0xE2);
    appendByte(0x98);
    appendByte(0x83);
    append(" e");
    appendByte(0xCC);
    appendByte(0x81);
    append("\n");
    append(":alice!u@h PRIVMSG #z98 :after-long\n");
}

fn appendSendFail() void {
    append("== send_fail\n");
    append(":server CAP * LS :multi-prefix sasl\n");
    append(":server 001 z98nick :Welcome to TestNet\n");
    append(":alice!u@h PRIVMSG #z98 :sendfail-seed\n");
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

// Behavioral TLS-version gate: drive the frozen std_tls stack with the same
// TLS 1.3-only bounds the app uses and feed a canned TLS 1.2 server flight.
// Acceptance returns false; a version/handshake rejection returns true.
fn tls13RejectsTls12() bool {
    var ar = arena_mod.init(g_store_buf[0..]);
    var store: x509.TrustStore = undefined;
    x509.trustStoreLoad(&ar, tls12.store_bin[0..], &store) catch return false;
    var rng = rand.xoshiroInit(tls12.seed);
    var cfg = tls.TlsConfig{
        .hostname = tls12.hostname,
        .store = &store,
        .rng = &rng,
        .now_unix = tls12.now_unix,
        .min_version = tls.TLS_VERSION_13,
        .max_version = tls.TLS_VERSION_13,
        .trust_mode = .ca,
        .alpn_h2 = false,
        .prefer_chacha20 = false,
        .offer_aes256 = false,
        .offer_pq = false,
        .x509_policy = .{
            .require_ca = true,
            .enforce_path_len = true,
            .enforce_key_usage = true,
            .enforce_eku = true,
            .enforce_name_constraints = false,
        },
    };
    var sess: tls.TlsSession = undefined;
    tls.tlsInit(&sess, &cfg);
    var outbuf: [tls.TLS_MAX_WIRE_RECORD + 64]u8 = undefined;
    const first = tls.tlsStep(&sess, "", outbuf[0..]) catch return false;
    switch (first) {
        .send => {},
        else => return false,
    }
    var pos: usize = 0;
    var guard: usize = 0;
    while (pos < tls12.server_raw.len and guard < 1000) : (guard += 1) {
        var take = tls12.server_raw.len - pos;
        if (take > 4096) take = 4096;
        const input: []const u8 = tls12.server_raw[pos .. pos + take];
        const act = tls.tlsStep(&sess, input, outbuf[0..]) catch |e| {
            return e == error.UnsupportedVersion or e == error.HandshakeFailed;
        };
        pos += take;
        switch (act) {
            .send => {},
            .established => return false,
            .closed => return true,
            else => {},
        }
    }
    return false;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    if (argc != 2) std.os.exit(2);
    const outdir = argAt(argv, 1);

    append("# z98irc recorded server transcript v1\n");
    appendFull();
    appendSaslFail();
    appendReconnect();
    appendOverlongSection();
    appendLongline();
    appendSendFail();

    writeFile(outdir, "server.bin") catch {
        std.os.exit(1);
    };
    if (tls13RejectsTls12()) {
        std.io.write("TLS12_REJECT ok\n");
    } else {
        std.io.write("TLS12_REJECT fail\n");
        std.os.exit(1);
    }
    std.os.exit(0);
}
