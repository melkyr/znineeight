// lan_http_test.zig — native gate for the shared LAN HTTP helpers.
const std = @import("std");
const lan = @import("../lan_http.zig");
const state = @import("std_state.zig");
const http1 = @import("std_http1.zig");
const arena_mod = @import("std_arena.zig");

var g_buf: [65536]u8 = undefined;
var g_fail: u32 = 0;
fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) { std.io.write(" 1\n"); } else { std.io.write(" 0\n"); g_fail += 1; }
}
fn eq(a: []const u8, b: []const u8) bool { return a.len == b.len and std.str.eql(a, b); }

fn run() void {
    var raw: [16]u8 = undefined;
    var ri: usize = 0;
    while (ri < raw.len) : (ri += 1) { raw[ri] = @intCast(u8, ri); }
    var tok: [lan.TOKEN_LEN]u8 = undefined;
    const n = lan.b64url16(raw[0..], tok[0..]);
    ck("b64_len", n == 22);
    ck("b64_value", eq(tok[0..], "AAECAwQFBgcICQoLDA0ODw"));
    ck("valid_token", lan.validToken(tok[0..]));
    ck("valid_len21", !lan.validToken(tok[0..21]));
    ck("valid_pad", !lan.validToken("AAAAAAAAAAAAAAAAAAAAA="));

    ck("query_first", eq(lan.queryToken("t=abc&x=1"), "abc"));
    ck("query_later", eq(lan.queryToken("x=1&t=abc&z=2"), "abc"));
    ck("query_absent", eq(lan.queryToken("x=1"), ""));
    ck("token_equal", lan.tokenEqual("abc", "abc"));
    ck("token_diff", !lan.tokenEqual("abc", "abd"));
    ck("token_len", !lan.tokenEqual("abc", "ab"));
    ck("authorize_ok", lan.authorize("t=abc", "abc"));
    ck("authorize_bad", !lan.authorize("t=abd", "abc"));

    var t2: [lan.TOKEN_LEN]u8 = undefined;
    lan.makeToken(&t2);
    ck("make_token", lan.validToken(t2[0..]));

    var a = arena_mod.init(g_buf[0..]);
    ck("state_token", lan.writeTokenState("/tmp/lan_http_token.state", tok[0..]));
    const b1 = state.readTextState(&a, "/tmp/lan_http_token.state") catch "";
    ck("state_token_body", eq(b1, "token=AAECAwQFBgcICQoLDA0ODw\n"));

    ck("state_counters", lan.writeTokenCountersState("/tmp/lan_http_counters.state", "abc", 3, 4));
    const b2 = state.readTextState(&a, "/tmp/lan_http_counters.state") catch "";
    ck("state_counters_body", eq(b2, "token=abc\nup=3\ndown=4\n"));

    ck("status_431", lan.statusForHttpError(error.HeaderTooLarge) == 431);
    ck("status_405", lan.statusForHttpError(error.UnsupportedMethod) == 405);
    ck("status_400", lan.statusForHttpError(error.BadRequest) == 400);
    ck("reason_405", eq(lan.reasonForStatus(405), "Method Not Allowed"));
    ck("reason_431", eq(lan.reasonForStatus(431), "Request Header Fields Too Large"));
    ck("reason_default", eq(lan.reasonForStatus(404), "Bad Request"));

    if (g_fail != 0) { std.io.write("lan_http_test FAIL\n"); std.os.exit(1); }
    std.io.write("lan_http_test ok\n");
}
pub fn main() void { run(); }
