// tls_http_test.zig — native gate for the shared TLS transport helper.
//
// No live network. MockHttp serves a recorded local-server response, and the
// helper rejects a pre-2026 clock, a missing root store, and every non-https
// URL before any connect. `tls_http_test [FIXTURE]` (default cwd fixture path).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const http = @import("std_http.zig");
const x509 = @import("std_x509.zig");
const rootca = @import("std_rootca.zig");
const tls = @import("std_tls.zig");
const rand = @import("std_rand.zig");
const tls_http = @import("../tls_http.zig");
const mock_http = @import("../mock_http.zig");
const net = @import("std_net.zig");
const time = @import("std_time.zig");
const ARENA_BYTES: usize = 4 * 1024 * 1024;
const VALID_NOW: i64 = 1800000000;
const PRE_2026: i64 = 1767225599;

var g_arena_buf: [ARENA_BYTES]u8 = undefined;
var g_conn_buf: [262144]u8 = undefined;
var g_read_buf: [8192]u8 = undefined;
var g_rng = rand.xoshiroInit(0x5A17);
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

fn argAt(argv: [*][*]u8, i: usize) []const u8 {
    const p: [*]const u8 = @ptrCast([*]const u8, argv[i]);
    var n: usize = 0;
    while (p[n] != 0) : (n += 1) {}
    return p[0..n];
}

fn expectTlsError(result: tls_http.HttpTlsError!http.HttpTransport, want: tls_http.HttpTlsError) bool {
    const trans = result catch |e| return e == want;
    _ = trans;
    return false;
}

fn expectTlsVoid(result: tls_http.HttpTlsError!void, want: tls_http.HttpTlsError) bool {
    result catch |e| return e == want;
    return false;
}

fn tlsVoidOk(result: tls_http.HttpTlsError!void) bool {
    result catch return false;
    return true;
}

fn tlsConfig(host: []const u8, store: *x509.TrustStore, now_unix: i64, mode: tls.TrustMode) tls.TlsConfig {
    return tls.TlsConfig{
        .hostname = host,
        .store = store,
        .rng = &g_rng,
        .now_unix = now_unix,
        .min_version = tls.TLS_VERSION_12,
        .max_version = tls.TLS_VERSION_13,
        .trust_mode = mode,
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
}

fn testMock(ar: *arena_mod.Arena, fixture: []const u8) void {
    const request = "GET /fixture HTTP/1.1\r\nHost: example.test\r\n\r\n";
    const exchanges = [_]mock_http.Exchange{
        .{ .request = request, .response = fixture },
    };
    var mock: mock_http.MockHttp = undefined;
    mock_http.init(&mock, ar, exchanges[0..]) catch {
        ck("mock_init", false);
        return;
    };
    var factory = mock_http.factory(&mock);
    var canon_factory: http.TransportFactory = factory;
    _ = canon_factory;
    ck("mock_factory_size", @sizeOf(mock_http.TransportFactory) == @sizeOf(http.TransportFactory));
    const trans = factory.open_fn(factory.state, "https://example.test/fixture") catch {
        ck("mock_open", false);
        return;
    };
    ck("mock_open", true);
    const wrote = trans.write_fn(trans.state, request) catch 0;
    ck("mock_request_write", wrote == request.len);

    var n: usize = 0;
    while (n < g_read_buf.len) {
        const r = trans.read_fn(trans.state, g_read_buf[n..]) catch break;
        if (r == 0) break;
        n += r;
    }
    _ = trans.close_fn(trans.state, false);
    ck("mock_response_bytes", n == fixture.len and eq(g_read_buf[0..n], fixture));
    ck("mock_request_capture", eq(mock_http.requestAt(&mock, 0), request));
    ck("mock_url_capture", eq(mock_http.urlAt(&mock, 0), "https://example.test/fixture"));
    ck("mock_closed", mock_http.closedAt(&mock, 0));
    factory.open_fn(factory.state, "https://example.test/exhausted") catch |e| {
        ck("mock_open_error_canonical", e == error.ConnectFailed);
        return;
    };
    ck("mock_open_error_canonical", false);
}

fn attemptTlsConn(port: u16, conn_ar: *arena_mod.Arena, cfg: *const tls.TlsConfig) bool {
    const start = time.ticksMs();
    const trans = tls_http.openTransportTlsTimed("127.0.0.1", port, conn_ar, cfg, start, 20, 20) catch |e| {
        return e == error.Transport;
    };
    _ = trans.close_fn(trans.state, true);
    return false;
}

fn testConnLifetime() void {
    _ = net.init();
    var server: net.Socket = 0;
    var port: u16 = 0;
    var p: u32 = 46200;
    while (p < 46280) : (p += 1) {
        server = net.tcpListen(@intCast(u16, p), 8) catch continue;
        port = @intCast(u16, p);
        break;
    }
    if (port == 0) {
        ck("tls_conn_lifetime_server", false);
        return;
    }
    var sock_copy: net.Socket = server;
    net.setNonBlocking(&sock_copy) catch {};
    var conn_ar = arena_mod.init(g_conn_buf[0..]);
    var no_anchors: [0]x509.TrustAnchor = undefined;
    var empty_store = x509.TrustStore{ .anchors = no_anchors[0..] };
    var cfg = tlsConfig("127.0.0.1", &empty_store, VALID_NOW, .tofu);
    var all_transport = true;
    var calls: usize = 0;
    while (calls < 40) : (calls += 1) {
        if (!attemptTlsConn(port, &conn_ar, &cfg)) all_transport = false;
        var drain: u32 = 0;
        while (drain < 4) : (drain += 1) {
            const accepted = net.tcpAccept(&server) catch null;
            if (accepted) |cfd| {
                net.close(cfd);
            } else {
                break;
            }
        }
    }
    net.close(server);
    ck("tls_conn_lifetime_repeated_opens_no_oom", all_transport and calls == 40);
    ck("tls_conn_lifetime_arena_bounded", conn_ar.used == 0);
}

fn run(fixture_path: []const u8) void {
    var ar = arena_mod.init(g_arena_buf[0..]);

    var store: x509.TrustStore = undefined;
    rootca.loadStore(&ar, &store) catch {
        ck("root_store_load", false);
        return;
    };
    ck("root_store_load", store.anchors.len > 0);

    const fixture = file_mod.readAll(&ar, fixture_path) catch {
        ck("fixture_read", false);
        return;
    };
    ck("fixture_read", fixture.len > 0);

    ck("time_gate_reject", expectTlsError(
        tls_http.openTransportUrl("https://example.test/fixture", &ar, &store, PRE_2026),
        error.TimeGate,
    ));

    var no_anchors: [0]x509.TrustAnchor = undefined;
    var empty_store = x509.TrustStore{ .anchors = no_anchors[0..] };
    ck("missing_root_reject", expectTlsError(
        tls_http.openTransportUrl("https://example.test/fixture", &ar, &empty_store, VALID_NOW),
        error.MissingRoot,
    ));

    const ipps_hp = tls_http.parseHostPort("ipps://printer.local/ipp") catch tls_http.HostPort{ .host = "", .port = 0 };
    ck("ipps_default_port", eq(ipps_hp.host, "printer.local") and ipps_hp.port == 631);
    const ipps_explicit = tls_http.parseHostPort("ipps://printer.local:8631/ipp") catch tls_http.HostPort{ .host = "", .port = 0 };
    ck("ipps_explicit_port", ipps_explicit.port == 8631);

    var ca_empty = tlsConfig("printer.local", &empty_store, VALID_NOW, .ca);
    ck("ca_empty_preflight", expectTlsVoid(tls_http.validateTransport("printer.local", &ca_empty), error.MissingRoot));
    var tofu_empty = tlsConfig("printer.local", &empty_store, VALID_NOW, .tofu);
    ck("tofu_empty_preflight", tlsVoidOk(tls_http.validateTransport("printer.local", &tofu_empty)));
    var tofu_pre = tlsConfig("printer.local", &empty_store, PRE_2026, .tofu);
    ck("tofu_time_gate", expectTlsVoid(tls_http.validateTransport("printer.local", &tofu_pre), error.TimeGate));
    ck("ipps_tofu_empty_transport", expectTlsError(
        tls_http.openTransportUrlTls("ipps://printer.local/ipp", &ar, &tofu_pre),
        error.TimeGate,
    ));
    var ca_full = tlsConfig("printer.local", &store, VALID_NOW, .ca);
    ck("ca_full_preflight", tlsVoidOk(tls_http.validateTransport("printer.local", &ca_full)));

    ck("http_scheme_reject", expectTlsError(
        tls_http.openTransportUrl("http://example.test/fixture", &ar, &store, VALID_NOW),
        error.NotHttps,
    ));
    ck("bad_scheme_reject", expectTlsError(
        tls_http.openTransportUrl("ftp://example.test/fixture", &ar, &store, VALID_NOW),
        error.NotHttps,
    ));

    testMock(&ar, fixture);
    testConnLifetime();


    if (g_fail != 0) {
        std.io.write("tls_http_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("tls_http_test ok\n");
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    var path: []const u8 = "examples/z98/common/tests/fixtures/mock_get.http";
    if (argc >= 2) path = argAt(argv, 1);
    run(path);
}
