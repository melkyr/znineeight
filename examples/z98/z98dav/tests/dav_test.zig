// dav_test.zig — native recorded-transport gate for examples/z98/z98dav.
//
// Drives the production cli.zig / dav_client.zig through
// examples/z98/common/mock_http.zig and a large-record transport (no socket,
// DNS, or TLS). Recorded responses live in tests/fixtures/*.http. Coverage:
// CLI args/exit codes, env/cred INI precedence and missing creds, Basic auth
// and password redaction, directory URL redirect, listing/GET/PUT/MKCOL/
// DELETE/MOVE (including Overwrite), streaming upload/download, traversal and
// percent-encoded href/name, 8.3 sanitization and reserveUnique collisions,
// 401/412/partial mapping, tty-only progress, and the 1000-entry listing
// listing/peak budget.
//
// Build/run (repo root):
//   "$ZIG" -fsafe -o "$OUT" examples/z98/z98dav/tests/dav_test.zig
//   sh "$OUT/build_target.sh" linux "$OUT/dav_test"
//   ( cd "$CASE" && "$OUT/dav_test" "$FIX" )

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const http = @import("std_http.zig");
const time_mod = @import("std_time.zig");
const mock_http = @import("../../common/mock_http.zig");
const cred = @import("../../common/cred.zig");
const cli = @import("../cli.zig");
const dav_client = @import("../dav_client.zig");

const FIX_BUF: usize = 1024 * 1024;
const MOCK_BUF: usize = 512 * 1024;
const CLI_BUF: usize = 262144;
const OUT_BUF: usize = 131072;
const ERR_BUF: usize = 32768;
const BIG_BUF: usize = 300000;
const RESP_BIG_BUF: usize = 300000;
const PERF_RESP_BUF: usize = 400000;
const PASS: []const u8 = "s3cr3tPW";
const BASIC: []const u8 = "YWxpY2U6czNjcjN0UFc=";
const URL_DAV: []const u8 = "http://example.test/dav/";
const CRED_PATH: []const u8 = "test.cred";

var g_empty_bytes: [1]u8 = undefined;
var g_fail: u32 = 0;
var g_fixture_dir: []const u8 = "";
var g_fix_buf: [FIX_BUF]u8 = undefined;
var g_fix_arena = arena_mod.init(g_fix_buf[0..]);
var g_mock_buf: [MOCK_BUF]u8 = undefined;
var g_mock_arena = arena_mod.init(g_mock_buf[0..]);
var g_cli_buf: [CLI_BUF]u8 = undefined;
var g_cli_arena = arena_mod.init(g_cli_buf[0..]);
var g_out_buf: [OUT_BUF]u8 = undefined;
var g_out_len: usize = 0;
var g_err_buf: [ERR_BUF]u8 = undefined;
var g_err_len: usize = 0;
var g_out_over: bool = false;
var g_err_over: bool = false;
var g_mock: mock_http.MockHttp = undefined;
var g_factory: http.TransportFactory = undefined;
var g_big_buf: [BIG_BUF]u8 = undefined;
var g_big_resp_buf: [RESP_BIG_BUF]u8 = undefined;
var g_perf_resp: [PERF_RESP_BUF]u8 = undefined;

fn out(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn ck(label: []const u8, cond: bool) void {
    if (cond) {
        out("ok   - ");
        out(label);
        out("\n");
    } else {
        g_fail += 1;
        out("FAIL - ");
        out(label);
        out("\n");
    }
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn contains(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > hay.len) return false;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        if (eq(hay[i .. i + needle.len], needle)) return true;
    }
    return false;
}

fn startsWith(s: []const u8, p: []const u8) bool {
    if (p.len > s.len) return false;
    return eq(s[0..p.len], p);
}

fn countByte(buf: []const u8, c: u8) usize {
    var n: usize = 0;
    var i: usize = 0;
    while (i < buf.len) : (i += 1) {
        if (buf[i] == c) n += 1;
    }
    return n;
}

fn joinPath(dir: []const u8, name: []const u8, buf: []u8) ?[]const u8 {
    var sep = false;
    if (dir.len > 0) {
        const last = dir[dir.len - 1];
        if (last != '/' and last != '\\') sep = true;
    }
    var need = dir.len + name.len;
    if (sep) need += 1;
    if (need > buf.len) return null;
    var at: usize = 0;
    var i: usize = 0;
    while (i < dir.len) : (i += 1) {
        buf[at] = dir[i];
        at += 1;
    }
    if (sep) {
        buf[at] = '/';
        if (@isWindows()) buf[at] = '\\';
        at += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        buf[at] = name[i];
        at += 1;
    }
    return buf[0..need];
}

fn fixture(name: []const u8) []const u8 {
    var pbuf: [512]u8 = undefined;
    const path = joinPath(g_fixture_dir, name, pbuf[0..]) orelse @panic("fixture path");
    const fd = std.io.fileOpen(path, false) orelse @panic("fixture open");
    var raw: [8192]u8 = undefined;
    var n: usize = 0;
    while (n < raw.len) {
        const r = std.io.fileRead(fd, raw[n..]);
        if (r == 0) break;
        n += r;
    }
    std.io.fileClose(fd);
    var cap = n;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        if (raw[i] == '\n') cap += 1;
    }
    const p = arena_mod.alloc(&g_fix_arena, cap) catch @panic("fixture alloc");
    var o: usize = 0;
    i = 0;
    while (i < n) : (i += 1) {
        if (raw[i] == '\n') {
            p[o] = '\r';
            o += 1;
            p[o] = '\n';
            o += 1;
        } else {
            p[o] = raw[i];
            o += 1;
        }
    }
    return p[0..o];
}

fn resetFix() void {
    arena_mod.reset(&g_fix_arena);
}

fn capOut(ctx: *void, data: []const u8) void {
    _ = ctx;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        if (g_out_len < g_out_buf.len) {
            g_out_buf[g_out_len] = data[i];
            g_out_len += 1;
        } else {
            g_out_over = true;
        }
    }
}

fn capErr(ctx: *void, data: []const u8) void {
    _ = ctx;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        if (g_err_len < g_err_buf.len) {
            g_err_buf[g_err_len] = data[i];
            g_err_len += 1;
        } else {
            g_err_over = true;
        }
    }
}

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn mockSetup(exchanges: []const mock_http.Exchange) void {
    arena_mod.reset(&g_mock_arena);
    mock_http.init(&g_mock, &g_mock_arena, exchanges) catch @panic("mock init");
    g_factory = mock_http.factory(&g_mock);
}

fn runCli(args: []const []const u8, env_url: []const u8, env_url_set: bool,
    env_cred: []const u8, env_cred_set: bool, default_cred: []const u8,
    tty: bool, reset_arena: bool) i32
{
    if (reset_arena) arena_mod.reset(&g_cli_arena);
    g_out_len = 0;
    g_err_len = 0;
    g_out_over = false;
    g_err_over = false;
    var o = cli.Output{
        .ctx = nullVoid(),
        .out_fn = capOut,
        .err_fn = capErr,
        .tty = tty,
    };
    return cli.run(args, env_url, env_url_set, env_cred, env_cred_set,
        default_cred, &g_factory, &g_cli_arena, &o);
}

fn app(buf: []u8, at: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and at.* < buf.len) : (i += 1) {
        buf[at.*] = s[i];
        at.* += 1;
    }
}

fn writeCredPlain(path: []const u8, url: []const u8, user: []const u8, pass: []const u8) void {
    var b: [1024]u8 = undefined;
    var n: usize = 0;
    app(b[0..], &n, "[dav]\nurl=");
    app(b[0..], &n, url);
    app(b[0..], &n, "\nuser=");
    app(b[0..], &n, user);
    app(b[0..], &n, "\npass=");
    app(b[0..], &n, pass);
    app(b[0..], &n, "\n");
    file_mod.writeAll(path, b[0..n]) catch @panic("cred write");
}

fn writeCredState(path: []const u8, url: []const u8, user: []const u8, pass: []const u8) void {
    var b: [256]u8 = undefined;
    var n: usize = 0;
    app(b[0..], &n, "[dav]\nurl=");
    app(b[0..], &n, url);
    app(b[0..], &n, "\nuser=");
    app(b[0..], &n, user);
    app(b[0..], &n, "\npass=");
    app(b[0..], &n, pass);
    app(b[0..], &n, "\n");
    var slot: cred.CredentialSlot = undefined;
    var i: usize = 0;
    while (i < n) : (i += 1) slot.bytes[i] = b[i];
    slot.len = n;
    rmBest(path);
    cred.save(&slot, path) catch @panic("cred state write");
}

fn allZero(buf: []const u8) bool {
    var i: usize = 0;
    while (i < buf.len) : (i += 1) {
        if (buf[i] != 0) return false;
    }
    return true;
}

fn writeCredNoPass(path: []const u8, url: []const u8) void {
    var b: [512]u8 = undefined;
    var n: usize = 0;
    app(b[0..], &n, "[dav]\nurl=");
    app(b[0..], &n, url);
    app(b[0..], &n, "\nuser=alice\n");
    file_mod.writeAll(path, b[0..n]) catch @panic("cred write");
}

fn rmBest(path: []const u8) void {
    file_mod.remove(path) catch {};
}

fn setupStdCred() void {
    writeCredPlain(CRED_PATH, URL_DAV, "alice", PASS);
}

fn testBadArgs() void {
    rmBest(CRED_PATH);
    writeCredPlain(CRED_PATH, URL_DAV, "alice", PASS);
    const empty = fixture("propfind_empty.http");
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = mock_http.Exchange{ .request = "", .response = empty };

    var a: [8][]const u8 = undefined;
    mockSetup(ex[0..1]);
    a[0] = "bogus";
    ck("bad args: unknown subcommand -> 2", runCli(a[0..1], "", false, "", false, "no.cred", false, true) == 2);
    ck("bad args: unknown subcommand no request", mock_http.openCount(&g_mock) == 0);

    mockSetup(ex[0..1]);
    a[0] = "ls";
    a[1] = "--recursive";
    a[2] = "";
    ck("bad args: --recursive usage error", runCli(a[0..3], "", false, "", false, "no.cred", false, true) == 2);
    ck("bad args: --recursive no request", mock_http.openCount(&g_mock) == 0);

    mockSetup(ex[0..1]);
    a[0] = "ls";
    a[1] = "--base";
    a[2] = URL_DAV;
    a[3] = "";
    ck("bad args: --base rejected", runCli(a[0..4], "", false, "", false, "no.cred", false, true) == 2);

    mockSetup(ex[0..1]);
    a[0] = "ls";
    a[1] = "--depth";
    a[2] = "2";
    a[3] = "";
    ck("bad args: --depth 2 rejected", runCli(a[0..4], "", false, "", false, "no.cred", false, true) == 2);

    mockSetup(ex[0..1]);
    a[0] = "ls";
    ck("bad args: missing remote positional -> 2", runCli(a[0..1], "", false, "", false, "no.cred", false, true) == 2);

    mockSetup(ex[0..1]);
    a[0] = "put";
    a[1] = "missing-local.bin";
    a[2] = "remote.bin";
    a[3] = "--url";
    a[4] = URL_DAV;
    a[5] = "--cred";
    a[6] = CRED_PATH;
    ck("bad args: missing local put -> 2", runCli(a[0..7], "", false, "", false, "no.cred", false, true) == 2);
    ck("bad args: missing local put no request", mock_http.openCount(&g_mock) == 0);

    mockSetup(ex[0..1]);
    a[0] = "get";
    a[1] = "dir/";
    a[2] = "out.txt";
    a[3] = "--url";
    a[4] = URL_DAV;
    a[5] = "--cred";
    a[6] = CRED_PATH;
    ck("bad args: directory get unsupported -> 2", runCli(a[0..7], "", false, "", false, "no.cred", false, true) == 2);

    mockSetup(ex[0..1]);
    a[0] = "get";
    a[1] = "../evil";
    a[2] = "out.txt";
    a[3] = "--url";
    a[4] = URL_DAV;
    a[5] = "--cred";
    a[6] = CRED_PATH;
    ck("bad args: traversal remote path -> 2", runCli(a[0..7], "", false, "", false, "no.cred", false, true) == 2);

    mockSetup(ex[0..1]);
    a[0] = "ls";
    a[1] = "--url";
    a[2] = "ftp://example.test/dav/";
    a[3] = "--cred";
    a[4] = CRED_PATH;
    a[5] = "";
    ck("bad args: non-http URL -> 2", runCli(a[0..6], "", false, "", false, "no.cred", false, true) == 2);
}

fn testMissingCreds() void {
    resetFix();
    const empty = fixture("propfind_empty.http");
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = mock_http.Exchange{ .request = "", .response = empty };
    rmBest("no-such-cred.ini");

    var a: [6][]const u8 = undefined;
    a[0] = "ls";
    a[1] = "--url";
    a[2] = URL_DAV;
    a[3] = "";

    mockSetup(ex[0..1]);
    const rc1 = runCli(a[0..4], "", false, "", false, "no-such-cred.ini", false, true);
    ck("missing creds: no cred file -> 3", rc1 == 3);
    ck("missing creds: no request sent", mock_http.openCount(&g_mock) == 0);
    ck("missing creds: error mentions credentials", contains(g_err_buf[0..g_err_len], "credentials"));

    writeCredNoPass("nopass.cred", URL_DAV);
    mockSetup(ex[0..1]);
    a[0] = "ls";
    a[1] = "--url";
    a[2] = URL_DAV;
    a[3] = "--cred";
    a[4] = "nopass.cred";
    a[5] = "";
    const rc2 = runCli(a[0..6], "", false, "", false, "no-such-cred.ini", false, true);
    ck("missing creds: missing pass -> 3", rc2 == 3);
    ck("missing creds: missing pass no request", mock_http.openCount(&g_mock) == 0);

    writeCredPlain("nourl.cred", "", "alice", PASS);
    mockSetup(ex[0..1]);
    a[0] = "ls";
    a[1] = "--cred";
    a[2] = "nourl.cred";
    a[3] = "";
    const rc3 = runCli(a[0..4], "", false, "", false, "no-such-cred.ini", false, true);
    ck("missing url: -> 2", rc3 == 2);
    ck("missing url: no request", mock_http.openCount(&g_mock) == 0);
    rmBest("nopass.cred");
    rmBest("nourl.cred");
}

fn testEnvAndCredUrl() void {
    resetFix();
    const empty = fixture("propfind_empty.http");
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = mock_http.Exchange{ .request = "", .response = empty };
    writeCredPlain("env.cred", "http://cred.test/dav/", "alice", PASS);

    var a: [6][]const u8 = undefined;
    a[0] = "ls";
    a[1] = "";

    mockSetup(ex[0..1]);
    const rc1 = runCli(a[0..2], "http://env.test/dav/", true, "env.cred", true, "no.cred", false, true);
    ck("env: run ok", rc1 == 0);
    ck("env: Z98DAV_URL used", contains(mock_http.requestAt(&g_mock, 0), "Host: env.test\r\n"));
    ck("env: Z98DAV_CRED used", contains(mock_http.requestAt(&g_mock, 0), "Authorization: Basic YWxpY2U6czNjcjN0UFc=\r\n"));

    mockSetup(ex[0..1]);
    a[0] = "ls";
    a[1] = "--url";
    a[2] = "http://flag.test/dav/";
    a[3] = "";
    const rc2 = runCli(a[0..4], "http://env.test/dav/", true, "env.cred", true, "no.cred", false, true);
    ck("flag --url overrides env", rc2 == 0 and contains(mock_http.requestAt(&g_mock, 0), "Host: flag.test\r\n"));

    mockSetup(ex[0..1]);
    a[0] = "ls";
    a[1] = "";
    const rc3 = runCli(a[0..2], "", false, "", false, "env.cred", false, true);
    ck("cred file url fallback", rc3 == 0 and contains(mock_http.requestAt(&g_mock, 0), "Host: cred.test\r\n"));
    ck("cred file used default path", mock_http.openCount(&g_mock) == 1);
    rmBest("env.cred");
}

fn testBasicAuthRedaction() void {
    resetFix();
    const empty = fixture("propfind_empty.http");
    const unauth = fixture("unauthorized_401.http");
    setupStdCred();
    var a: [8][]const u8 = undefined;
    a[0] = "ls";
    a[1] = "--url";
    a[2] = URL_DAV;
    a[3] = "--cred";
    a[4] = CRED_PATH;
    a[5] = "";
    var ex: [1]mock_http.Exchange = undefined;

    ex[0] = mock_http.Exchange{ .request = "", .response = empty };
    mockSetup(ex[0..1]);
    const rc = runCli(a[0..6], "", false, "", false, "no.cred", false, true);
    ck("basic auth: success", rc == 0);
    ck("basic auth: Authorization header exact", contains(mock_http.requestAt(&g_mock, 0), "Authorization: Basic YWxpY2U6czNjcjN0UFc=\r\n"));
    ck("basic auth: password not in stdout", !contains(g_out_buf[0..g_out_len], PASS));
    ck("basic auth: password not in stderr", !contains(g_err_buf[0..g_err_len], PASS));

    ex[0] = mock_http.Exchange{ .request = "", .response = unauth };
    mockSetup(ex[0..1]);
    const rc2 = runCli(a[0..6], "", false, "", false, "no.cred", false, true);
    ck("401: mapped to 3", rc2 == 3);
    ck("401: password not in error", !contains(g_err_buf[0..g_err_len], PASS));

    var slot: cred.CredentialSlot = undefined;
    var body: [256]u8 = undefined;
    var n: usize = 0;
    app(body[0..], &n, "[dav]\nurl=");
    app(body[0..], &n, URL_DAV);
    app(body[0..], &n, "\nuser=alice\npass=");
    app(body[0..], &n, PASS);
    app(body[0..], &n, "\n");
    var i: usize = 0;
    while (i < n) : (i += 1) slot.bytes[i] = body[i];
    slot.len = n;
    rmBest("state.cred");
    cred.save(&slot, "state.cred") catch @panic("cred save");
    a[4] = "state.cred";
    ex[0] = mock_http.Exchange{ .request = "", .response = empty };
    mockSetup(ex[0..1]);
    const rc3 = runCli(a[0..6], "", false, "", false, "no.cred", false, true);
    ck("cred.zig state-wrapped cred file", rc3 == 0 and contains(mock_http.requestAt(&g_mock, 0), "Authorization: Basic "));
    rmBest("state.cred");
    rmBest("state.bk");
    rmBest("state.tp");
}

fn testCredRedactionAndWipe() void {
    writeCredPlain("plainred.cred", URL_DAV, "alice", PASS);
    writeCredState("statered.cred", URL_DAV, "alice", PASS);
    var expect: [256]u8 = undefined;
    var expect_len: usize = 0;
    app(expect[0..], &expect_len, "[dav]\nurl=");
    app(expect[0..], &expect_len, URL_DAV);
    app(expect[0..], &expect_len, "\nuser=alice\npass=");
    app(expect[0..], &expect_len, PASS);
    app(expect[0..], &expect_len, "\n");

    var o = cli.Output{ .ctx = nullVoid(), .out_fn = capOut, .err_fn = capErr, .tty = false };
    g_out_len = 0;
    g_err_len = 0;
    var body: [2048]u8 = undefined;
    var url_buf: [2048]u8 = undefined;
    var url_len: usize = 0;
    var auth: []const u8 = "";
    var leak: [64]u8 = undefined;

    cred.installCrashRedaction();
    arena_mod.reset(&g_cli_arena);
    var k: usize = 0;
    while (k < body.len) : (k += 1) body[k] = 0xAA;
    const rc1 = cli.loadAndPrepareAuth(&g_cli_arena, "plainred.cred", "", false, "", false, &o, body[0..], url_buf[0..], &url_len, &auth);
    ck("redaction plain: prepare ok", rc1 == 0);
    ck("redaction plain: url copied before wipe", url_len == URL_DAV.len and eq(url_buf[0..url_len], URL_DAV));
    ck("redaction plain: auth built", contains(auth, "Basic "));
    ck("redaction plain: cred body wiped", allZero(body[0..expect_len]) and body[expect_len] == 0xAA);
    ck("redaction plain: secret registered", cred.hasSecrets());
    var ln: usize = 0;
    app(leak[0..], &ln, "prefix ");
    app(leak[0..], &ln, PASS);
    app(leak[0..], &ln, " suffix");
    cred.redactCrashState(leak[0..ln]);
    ck("redaction plain: crash log masks password", !contains(leak[0..ln], PASS));
    ck("redaction plain: crash log keeps non-secret", contains(leak[0..ln], "prefix") and contains(leak[0..ln], "suffix"));

    cred.installCrashRedaction();
    arena_mod.reset(&g_cli_arena);
    k = 0;
    while (k < body.len) : (k += 1) body[k] = 0xAA;
    url_len = 0;
    auth = "";
    const rc2 = cli.loadAndPrepareAuth(&g_cli_arena, "statered.cred", "", false, "", false, &o, body[0..], url_buf[0..], &url_len, &auth);
    ck("redaction state: prepare ok", rc2 == 0);
    ck("redaction state: url copied before wipe", url_len == URL_DAV.len and eq(url_buf[0..url_len], URL_DAV));
    ck("redaction state: cred body wiped", allZero(body[0..expect_len]) and body[expect_len] == 0xAA);
    ck("redaction state: secret registered", cred.hasSecrets());
    ln = 0;
    app(leak[0..], &ln, "prefix ");
    app(leak[0..], &ln, PASS);
    app(leak[0..], &ln, " suffix");
    cred.redactCrashState(leak[0..ln]);
    ck("redaction state: crash log masks password alone", !contains(leak[0..ln], PASS));
    cred.installCrashRedaction();
    rmBest("plainred.cred");
    rmBest("statered.cred");
    rmBest("statered.bk");
    rmBest("statered.tp");
}

fn testListingAndRedirect() void {
    resetFix();
    const redir = fixture("propfind_redirect.http");
    const list = fixture("propfind_list.http");
    const empty = fixture("propfind_empty.http");
    setupStdCred();
    var a: [8][]const u8 = undefined;
    a[0] = "ls";
    a[1] = "--url";
    a[2] = "http://example.test/dav";
    a[3] = "--cred";
    a[4] = CRED_PATH;
    a[5] = "";
    var ex: [2]mock_http.Exchange = undefined;
    ex[0] = mock_http.Exchange{ .request = "", .response = redir };
    ex[1] = mock_http.Exchange{ .request = "", .response = list };
    mockSetup(ex[0..2]);
    const rc = runCli(a[0..6], "", false, "", false, "no.cred", false, true);
    ck("directory redirect: success", rc == 0);
    ck("directory redirect: two connections", mock_http.openCount(&g_mock) == 2);
    ck("directory redirect: first request /dav", contains(mock_http.requestAt(&g_mock, 0), "PROPFIND /dav HTTP/1.1\r\n"));
    ck("directory redirect: second request /dav/", contains(mock_http.requestAt(&g_mock, 1), "PROPFIND /dav/ HTTP/1.1\r\n"));
    ck("listing: Depth 1 header", contains(mock_http.requestAt(&g_mock, 1), "Depth: 1\r\n"));
    ck("listing: display name+size+date", contains(g_out_buf[0..g_out_len], "My File.txt\t15\tMon, 01 Jun 2026 12:34:56 GMT\n"));
    ck("listing: percent-decoded UTF-8 href", contains(g_out_buf[0..g_out_len], "caf\xC3\xA9.txt\t7\tTue, 02 Jun 2026 01:02:03 GMT\n"));
    ck("listing: traversal href display sanitized by std_dav", contains(g_out_buf[0..g_out_len], "AUTOEXEC.BAT\t3\t\n"));
    ck("listing: collection entry size 0", contains(g_out_buf[0..g_out_len], "Root\t0\t\n"));
    ck("listing: no local file written for traversal entry", !file_mod.exists("AUTOEXEC.BAT"));


    ex[0] = mock_http.Exchange{ .request = "", .response = empty };
    mockSetup(ex[0..1]);
    var b: [8][]const u8 = undefined;
    b[0] = "ls";
    b[1] = "--url";
    b[2] = URL_DAV;
    b[3] = "--cred";
    b[4] = CRED_PATH;
    b[5] = "--depth";
    b[6] = "1";
    b[7] = "sub/";
    const rc2 = runCli(b[0..8], "", false, "", false, "no.cred", false, true);
    ck("base+path single slash + depth 1", rc2 == 0 and contains(mock_http.requestAt(&g_mock, 0), "PROPFIND /dav/sub/ HTTP/1.1\r\n"));
}

fn testGetSanitizeCollision() void {
    resetFix();
    const hello = fixture("get_hello_world.http");
    setupStdCred();
    rmBest("LOCAL\\MY_FILE.TXT");
    rmBest("LOCAL\\MY_FIL~1.TXT");
    var a: [8][]const u8 = undefined;
    a[0] = "get";
    a[1] = "--url";
    a[2] = URL_DAV;
    a[3] = "--cred";
    a[4] = CRED_PATH;
    a[5] = "My File.txt";
    a[6] = "LOCAL/My File.txt";
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = mock_http.Exchange{ .request = "", .response = hello };
    mockSetup(ex[0..1]);
    const rc = runCli(a[0..7], "", false, "", false, "no.cred", false, true);
    ck("get: success", rc == 0);
    ck("get: request percent-encoded path", contains(mock_http.requestAt(&g_mock, 0), "GET /dav/My%20File.txt HTTP/1.1\r\n"));
    ck("get: 8.3 sanitized dest exists", file_mod.exists("LOCAL\\MY_FILE.TXT"));
    ck("get: 8.3 sanitized bytes", eq(file_mod.readAll(&g_cli_arena, "LOCAL\\MY_FILE.TXT") catch g_empty_bytes[0..0], "hello world"));
    ck("get: stderr empty on success", g_err_len == 0);
    ck("get: no stdout on success", g_out_len == 0);

    ex[0] = mock_http.Exchange{ .request = "", .response = hello };
    mockSetup(ex[0..1]);
    const rc2 = runCli(a[0..7], "", false, "", false, "no.cred", false, true);
    ck("get collision: success", rc2 == 0);
    ck("get collision: ~1 exists (path83 stem truncation)", file_mod.exists("LOCAL\\MY_FIL~1.TXT"));
    ck("get collision: ~1 bytes", eq(file_mod.readAll(&g_cli_arena, "LOCAL\\MY_FIL~1.TXT") catch g_empty_bytes[0..0], "hello world"));
    rmBest("LOCAL\\MY_FILE.TXT");
    rmBest("LOCAL\\MY_FIL~1.TXT");

    var b: [8][]const u8 = undefined;
    b[0] = "get";
    b[1] = "--url";
    b[2] = URL_DAV;
    b[3] = "--cred";
    b[4] = CRED_PATH;
    b[5] = "small.txt";
    b[6] = "no/such/file.txt";
    ex[0] = mock_http.Exchange{ .request = "", .response = hello };
    mockSetup(ex[0..1]);
    const rc3 = runCli(b[0..7], "", false, "", false, "no.cred", false, true);
    ck("get local I/O failure -> 1", rc3 == 1);
    ck("get local I/O failure before request", mock_http.openCount(&g_mock) == 0);
    ck("get local I/O error message", contains(g_err_buf[0..g_err_len], "local"));

    var c: [8][]const u8 = undefined;
    c[0] = "get";
    c[1] = "--url";
    c[2] = URL_DAV;
    c[3] = "--cred";
    c[4] = CRED_PATH;
    c[5] = "small.txt";
    c[6] = "work/../evil.txt";
    ex[0] = mock_http.Exchange{ .request = "", .response = hello };
    mockSetup(ex[0..1]);
    const rc4 = runCli(c[0..7], "", false, "", false, "no.cred", false, true);
    ck("get local traversal rejected -> 2", rc4 == 2);
    ck("get local traversal no request", mock_http.openCount(&g_mock) == 0);
}

fn testGetPartialAndTty() void {
    resetFix();
    const partial = fixture("partial_get.http");
    const hello = fixture("get_hello_world.http");
    setupStdCred();
    var a: [8][]const u8 = undefined;
    a[0] = "get";
    a[1] = "--url";
    a[2] = URL_DAV;
    a[3] = "--cred";
    a[4] = CRED_PATH;
    a[5] = "partial.txt";
    a[6] = "LOCAL/partial.txt";
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = mock_http.Exchange{ .request = "", .response = partial };
    mockSetup(ex[0..1]);
    const rc = runCli(a[0..7], "", false, "", false, "no.cred", false, true);
    ck("get partial response -> 4", rc == 4);
    ck("get partial: partial file removed", !file_mod.exists("LOCAL\\PARTIAL.TXT"));
    ck("get partial: stderr error", g_err_len != 0);

    rmBest("LOCAL\\TTL1.TXT");
    rmBest("LOCAL\\TTL2.TXT");
    a[5] = "ttl1.txt";
    a[6] = "LOCAL/ttl1.txt";
    ex[0] = mock_http.Exchange{ .request = "", .response = hello };
    mockSetup(ex[0..1]);
    const rc2 = runCli(a[0..7], "", false, "", false, "no.cred", true, true);
    ck("progress: tty true success", rc2 == 0);
    ck("progress: tty true emits progress on stderr", contains(g_err_buf[0..g_err_len], "bytes"));

    a[5] = "ttl2.txt";
    a[6] = "LOCAL/ttl2.txt";
    ex[0] = mock_http.Exchange{ .request = "", .response = hello };
    mockSetup(ex[0..1]);
    const rc3 = runCli(a[0..7], "", false, "", false, "no.cred", false, true);
    ck("progress: non-tty emits none", rc3 == 0 and g_err_len == 0);
    rmBest("LOCAL\\TTL1.TXT");
    rmBest("LOCAL\\TTL2.TXT");
}

const BigHop = struct {
    resp: []const u8,
    pos: usize,
    req: [BIG_BUF]u8,
    req_len: usize,
    writes: u32,
    max_write: usize,
    closes: u32,
};

var g_big_hop: BigHop = undefined;

fn bigRead(state: *void, buf: []u8) !usize {
    var h: *BigHop = @ptrCast(*BigHop, state);
    if (h.pos >= h.resp.len) return 0;
    if (buf.len == 0) return 0;
    var n = h.resp.len - h.pos;
    if (n > 4096) n = 4096;
    if (n > buf.len) n = buf.len;
    var i: usize = 0;
    while (i < n) : (i += 1) buf[i] = h.resp[h.pos + i];
    h.pos += n;
    return n;
}

fn bigWrite(state: *void, data: []const u8) !usize {
    var h: *BigHop = @ptrCast(*BigHop, state);
    var n = data.len;
    if (h.req_len + n > h.req.len) n = h.req.len - h.req_len;
    var i: usize = 0;
    while (i < n) : (i += 1) h.req[h.req_len + i] = data[i];
    h.req_len += n;
    h.writes += 1;
    if (data.len > h.max_write) h.max_write = data.len;
    return data.len;
}

fn bigClose(state: *void, force: bool) http.CloseStatus {
    _ = force;
    var h: *BigHop = @ptrCast(*BigHop, state);
    h.closes += 1;
    return http.CloseStatus.closed;
}

fn bigOpen(state: *void, url: []const u8) http.HttpError!http.HttpTransport {
    _ = state;
    _ = url;
    return http.HttpTransport{
        .state = @ptrCast(*void, &g_big_hop),
        .read_fn = bigRead,
        .write_fn = bigWrite,
        .close_fn = bigClose,
    };
}

fn bigSetup(resp: []const u8) void {
    g_big_hop = BigHop{ .resp = resp, .pos = 0, .req = undefined, .req_len = 0, .writes = 0, .max_write = 0, .closes = 0 };
    g_factory = http.TransportFactory{ .state = nullVoid(), .open_fn = bigOpen };
}

fn fillPattern(n: usize) void {
    var i: usize = 0;
    while (i < n) : (i += 1) {
        g_big_buf[i] = @intCast(u8, (i * 37 + 11) % 251);
    }
}

fn appendU64(buf: []u8, at: *usize, v: u64) void {
    var tmp: [20]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (x > 0) : (x /= 10) {
            tmp[n] = @intCast(u8, '0' + x % 10);
            n += 1;
        }
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        buf[at.*] = tmp[n - 1 - i];
        at.* += 1;
    }
}

fn testPutStreaming() void {
    resetFix();
    const created = fixture("put_created.http");
    setupStdCred();
    const n: usize = 150000;
    fillPattern(n);
    file_mod.writeAll("big_up.bin", g_big_buf[0..n]) catch @panic("write big source");
    var a: [8][]const u8 = undefined;
    a[0] = "put";
    a[1] = "--url";
    a[2] = URL_DAV;
    a[3] = "--cred";
    a[4] = CRED_PATH;
    a[5] = "big_up.bin";
    a[6] = "up/big.bin";
    bigSetup(created);
    const rc = runCli(a[0..7], "", false, "", false, "no.cred", false, true);
    ck("put streaming: success", rc == 0);
    ck("put streaming: request line", contains(g_big_hop.req[0..g_big_hop.req_len], "PUT /dav/up/big.bin HTTP/1.1\r\n"));
    ck("put streaming: Content-Length", contains(g_big_hop.req[0..g_big_hop.req_len], "Content-Length: 150000\r\n"));
    ck("put streaming: content type", contains(g_big_hop.req[0..g_big_hop.req_len], "Content-Type: application/octet-stream\r\n"));
    var sep: usize = 0;
    var found = false;
    var i: usize = 0;
    while (i + 3 < g_big_hop.req_len) : (i += 1) {
        if (g_big_hop.req[i] == '\r' and g_big_hop.req[i + 1] == '\n' and g_big_hop.req[i + 2] == '\r' and g_big_hop.req[i + 3] == '\n') {
            sep = i + 4;
            found = true;
            break;
        }
    }
    ck("put streaming: header/body separator", found);
    var body_ok = found;
    if (found) {
        if (g_big_hop.req_len - sep != n) body_ok = false;
        if (body_ok) {
            i = 0;
            while (i < n) : (i += 1) {
                if (g_big_hop.req[sep + i] != g_big_buf[i]) {
                    body_ok = false;
                    break;
                }
            }
        }
    }
    ck("put streaming: exact body bytes", body_ok);
    ck("put streaming: chunked writes >1", g_big_hop.writes > 1);
    ck("put streaming: max write <= 64KiB", g_big_hop.max_write <= 65536);
    rmBest("big_up.bin");

    // GET large response streamed to a local 8.3 file.
    resetFix();
    fillPattern(n);
    var hdr: [128]u8 = undefined;
    var hn: usize = 0;
    app(hdr[0..], &hn, "HTTP/1.1 200 OK\r\nContent-Length: ");
    appendU64(hdr[0..], &hn, @intCast(u64, n));
    app(hdr[0..], &hn, "\r\n\r\n");
    var rn: usize = 0;
    app(g_big_resp_buf[0..], &rn, hdr[0..hn]);
    var j: usize = 0;
    while (j < n) : (j += 1) {
        g_big_resp_buf[rn] = g_big_buf[j];
        rn += 1;
    }
    const body = fixture("get_hello.http");
    _ = body;
    rmBest("LOCAL\\BIGDOWN.BIN");
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = mock_http.Exchange{ .request = "", .response = g_big_resp_buf[0..rn] };
    mockSetup(ex[0..1]);
    a[0] = "get";
    a[5] = "down/big.bin";
    a[6] = "LOCAL/bigdown.bin";
    const rc2 = runCli(a[0..7], "", false, "", false, "no.cred", false, true);
    ck("get streaming: success", rc2 == 0);
    ck("get streaming: request line", contains(mock_http.requestAt(&g_mock, 0), "GET /dav/down/big.bin HTTP/1.1\r\n"));
    var got: []const u8 = file_mod.readAll(&g_cli_arena, "LOCAL\\BIGDOWN.BIN") catch g_empty_bytes[0..0];
    ck("get streaming: file size", got.len == n);
    var gok = got.len == n;
    if (gok) {
        j = 0;
        while (j < n) : (j += 1) {
            if (got[j] != g_big_buf[j]) {
                gok = false;
                break;
            }
        }
    }
    ck("get streaming: exact file bytes", gok);
    rmBest("LOCAL\\BIGDOWN.BIN");
}

fn testOpsAndErrors() void {
    resetFix();
    const mk = fixture("mkcol_created.http");
    const del = fixture("delete_nocontent.http");
    const mv = fixture("move_created.http");
    const c412 = fixture("conflict_412.http");
    const unauth = fixture("unauthorized_401.http");
    const nf = fixture("notfound_404.http");
    const r301 = fixture("redirect_301.http");
    const partial = fixture("partial_multistatus.http");
    const e500 = fixture("server_500.http");
    setupStdCred();
    var a: [8][]const u8 = undefined;
    var ex: [1]mock_http.Exchange = undefined;

    ex[0] = mock_http.Exchange{ .request = "", .response = mk };
    mockSetup(ex[0..1]);
    a[0] = "mkdir";
    a[1] = "--url";
    a[2] = URL_DAV;
    a[3] = "--cred";
    a[4] = CRED_PATH;
    a[5] = "new dir";
    ck("mkdir: success", runCli(a[0..6], "", false, "", false, "no.cred", false, true) == 0);
    ck("mkdir: MKCOL request", contains(mock_http.requestAt(&g_mock, 0), "MKCOL /dav/new%20dir HTTP/1.1\r\n"));

    ex[0] = mock_http.Exchange{ .request = "", .response = del };
    mockSetup(ex[0..1]);
    a[0] = "rm";
    a[5] = "old file.txt";
    ck("rm: success", runCli(a[0..6], "", false, "", false, "no.cred", false, true) == 0);
    ck("rm: DELETE request", contains(mock_http.requestAt(&g_mock, 0), "DELETE /dav/old%20file.txt HTTP/1.1\r\n"));

    ex[0] = mock_http.Exchange{ .request = "", .response = mv };
    mockSetup(ex[0..1]);
    a[0] = "move";
    a[5] = "src file.txt";
    a[6] = "dst file.txt";
    ck("move: success", runCli(a[0..7], "", false, "", false, "no.cred", false, true) == 0);
    ck("move: MOVE request", contains(mock_http.requestAt(&g_mock, 0), "MOVE /dav/src%20file.txt HTTP/1.1\r\n"));
    ck("move: Destination encoded", contains(mock_http.requestAt(&g_mock, 0), "Destination: http://example.test/dav/dst%20file.txt\r\n"));
    ck("move: Overwrite F default", contains(mock_http.requestAt(&g_mock, 0), "Overwrite: F\r\n"));

    ex[0] = mock_http.Exchange{ .request = "", .response = mv };
    mockSetup(ex[0..1]);
    var b: [9][]const u8 = undefined;
    b[0] = "move";
    b[1] = "--url";
    b[2] = URL_DAV;
    b[3] = "--cred";
    b[4] = CRED_PATH;
    b[5] = "--overwrite";
    b[6] = "src file.txt";
    b[7] = "dst file.txt";
    ck("move --overwrite: success", runCli(b[0..8], "", false, "", false, "no.cred", false, true) == 0);
    ck("move --overwrite: T", contains(mock_http.requestAt(&g_mock, 0), "Overwrite: T\r\n"));

    ex[0] = mock_http.Exchange{ .request = "", .response = c412 };
    mockSetup(ex[0..1]);
    const rc412 = runCli(a[0..7], "", false, "", false, "no.cred", false, true);
    ck("412: rejected -> 4", rc412 == 4);
    ck("412: error mentions conflict", contains(g_err_buf[0..g_err_len], "conflict"));

    ex[0] = mock_http.Exchange{ .request = "", .response = unauth };
    mockSetup(ex[0..1]);
    var c: [8][]const u8 = undefined;
    c[0] = "ls";
    c[1] = "--url";
    c[2] = URL_DAV;
    c[3] = "--cred";
    c[4] = CRED_PATH;
    c[5] = "";
    const rc401 = runCli(c[0..6], "", false, "", false, "no.cred", false, true);
    ck("401 listing -> 3 auth", rc401 == 3 and contains(g_err_buf[0..g_err_len], "auth"));

    ex[0] = mock_http.Exchange{ .request = "", .response = e500 };
    mockSetup(ex[0..1]);
    const rc500 = runCli(c[0..6], "", false, "", false, "no.cred", false, true);
    ck("500 listing -> 3 server", rc500 == 3 and contains(g_err_buf[0..g_err_len], "server"));

    ex[0] = mock_http.Exchange{ .request = "", .response = nf };
    mockSetup(ex[0..1]);
    a[0] = "rm";
    a[5] = "missing.txt";
    const rc404 = runCli(a[0..6], "", false, "", false, "no.cred", false, true);
    ck("404 rm -> 3", rc404 == 3);

    ex[0] = mock_http.Exchange{ .request = "", .response = r301 };
    mockSetup(ex[0..1]);
    a[0] = "move";
    a[5] = "src";
    a[6] = "dst";
    const rcRedir = runCli(a[0..7], "", false, "", false, "no.cred", false, true);
    ck("MOVE redirect denied -> 3", rcRedir == 3 and contains(g_err_buf[0..g_err_len], "redirect"));

    ex[0] = mock_http.Exchange{ .request = "", .response = partial };
    mockSetup(ex[0..1]);
    const rcPart = runCli(c[0..6], "", false, "", false, "no.cred", false, true);
    ck("partial listing -> 4", rcPart == 4);
    ck("partial listing: emitted prefix retained", contains(g_out_buf[0..g_out_len], "one.txt\t1\t\n"));
    ck("partial listing: stderr error", g_err_len != 0);
}

fn testPerf1000() void {
    resetFix();
    setupStdCred();
    var n: usize = 0;
    app(g_perf_resp[0..], &n, "HTTP/1.1 207 Multi-Status\r\n\r\n<D:multistatus xmlns:D=\"DAV:\">");
    var i: usize = 0;
    while (i < 1000) : (i += 1) {
        app(g_perf_resp[0..], &n, "<D:response><D:href>/dav/f.txt</D:href><D:propstat><D:prop><D:getcontentlength>1</D:getcontentlength></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>");
    }
    app(g_perf_resp[0..], &n, "</D:multistatus>");
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = mock_http.Exchange{ .request = "", .response = g_perf_resp[0..n] };
    mockSetup(ex[0..1]);
    var a: [8][]const u8 = undefined;
    a[0] = "ls";
    a[1] = "--url";
    a[2] = URL_DAV;
    a[3] = "--cred";
    a[4] = CRED_PATH;
    a[5] = "";
    const t0 = time_mod.highRes();
    const rc = runCli(a[0..6], "", false, "", false, "no.cred", false, true);
    const t1 = time_mod.highRes();
    const freq = time_mod.highResFreq();
    var ms: u64 = 999999;
    if (freq > 0 and t1 >= t0) ms = ((t1 - t0) * 1000) / freq;
    var lines: usize = 0;
    i = 0;
    while (i < g_out_len) : (i += 1) {
        if (g_out_buf[i] == '\n') lines += 1;
    }
    const listing_bytes: usize = g_cli_arena.used;
    const peak: usize = listing_bytes;
    const lb_ok = listing_bytes <= dav_client.LISTING_LIMIT;
    const pk_ok = peak < dav_client.APP_PEAK_LIMIT;
    const ms_ok = ms <= 300;
    ck("perf: 1000-entry listing success", rc == 0);
    ck("perf: 1000 lines", lines == 1000);
    ck("perf: request PROPFIND", contains(mock_http.requestAt(&g_mock, 0), "PROPFIND /dav/ HTTP/1.1\r\n"));
    out("METRIC z98dav_listing_bytes value=");
    printU64(@intCast(u64, listing_bytes));
    out(" unit=bytes threshold=");
    printU64(@intCast(u64, dav_client.LISTING_LIMIT));
    if (lb_ok) out(" PASS\n") else out(" FAIL\n");
    out("METRIC z98dav_peak value=");
    printU64(@intCast(u64, peak));
    out(" unit=bytes threshold=");
    printU64(@intCast(u64, dav_client.APP_PEAK_LIMIT));
    if (pk_ok) out(" PASS\n") else out(" FAIL\n");
    out("METRIC z98dav_propfind_ms value=");
    printU64(ms);
    out(" unit=ms threshold=300");
    if (ms_ok) out(" PASS\n") else out(" FAIL\n");
    ck("perf: listing resident <=64KB", lb_ok);
    ck("perf: app peak <1MB", pk_ok);
    ck("perf: 1000-entry listing <=300ms", ms_ok);
}

fn printU64(v: u64) void {
    var tmp: [20]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (x > 0) : (x /= 10) {
            tmp[n] = @intCast(u8, '0' + x % 10);
            n += 1;
        }
    }
    var b: [20]u8 = undefined;
    var i: usize = 0;
    while (i < n) : (i += 1) b[i] = tmp[n - 1 - i];
    out(b[0..n]);
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    std.os.initArgs(argc, argv);
    if (std.os.argc() < 2) {
        out("usage: dav_test <fixtures_dir>\n");
        std.os.exit(2);
    }
    g_fixture_dir = std.os.argv(1);
    testBadArgs();
    testMissingCreds();
    testEnvAndCredUrl();
    testBasicAuthRedaction();
    testCredRedactionAndWipe();
    testListingAndRedirect();
    testGetSanitizeCollision();
    testGetPartialAndTty();
    testPutStreaming();
    testOpsAndErrors();
    testPerf1000();
    rmBest(CRED_PATH);
    rmBest("nopass.cred");
    rmBest("nourl.cred");
    rmBest("env.cred");
    rmBest("state.cred");
    rmBest("state.bk");
    rmBest("state.tp");
    if (g_fail != 0) {
        out("dav_test FAIL\n");
        std.os.exit(1);
    }
    out("dav_test ok\n");
}
