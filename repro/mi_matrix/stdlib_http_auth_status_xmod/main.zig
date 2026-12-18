// stdlib_http_auth_status_xmod — STDLIB std_http Basic auth + status predicate
// GREEN fixture.
//
// Covers:
//   - basicAuthValue exact RFC 7617 value (`Basic ` + base64(user:password)),
//     empty user/password, credential redaction (plaintext user/password do
//     not appear in the returned header value or transient arena bytes), and
//     transient pair/base64 wipe on success and OOM paths;
//   - isSuccessStatus 200..299 inclusive (207 Multi-Status success), boundaries
//     199/299/300 and common failure statuses.
//
// GREEN (contract): deterministic byte-exact stdout `http auth/status ok\n`
// (RUNRC=0). A mismatch increments g_fail and calls @panic.
const std = @import("std");
const http = @import("std_http.zig");

var g_fail: u32 = 0;
var g_storage: [65536]u8 = undefined;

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

fn contains(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > hay.len) return false;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len) : (j += 1) {
            if (hay[i + j] != needle[j]) break;
        }
        if (j == needle.len) return true;
    }
    return false;
}

fn authCase(user: []const u8, pass: []const u8, want: []const u8, what: []const u8) void {
    var ar = std.arena.init(g_storage[0..]);
    const got = http.basicAuthValue(&ar, user, pass) catch @panic(what);
    ck(eqBytes(got, want), what);
    if (user.len > 0) ck(!contains(got, user), what);
    if (pass.len > 0) ck(!contains(got, pass), what);
    const out_off: usize = @ptrToInt(got.ptr) - @ptrToInt(ar.data);
    const transient: []const u8 = ar.data[0..out_off];
    if (user.len > 0) ck(!contains(transient, user), "plaintext user wiped from arena");
    if (pass.len > 0) ck(!contains(transient, pass), "plaintext pass wiped from arena");
    if (got.len > 6) ck(!contains(transient, got[6..]), "base64 transient wiped from arena");
}

fn checkWipeOnOom() void {
    var pair_buf: [5]u8 = undefined;
    var pair_ar = std.arena.init(pair_buf[0..]);
    var hit = false;
    _ = http.basicAuthValue(&pair_ar, "ab", "cd") catch |e| {
        if (e == error.OutOfMemory) hit = true;
    };
    ck(hit, "pair OOM hit");
    ck(!contains(pair_buf[0..], "ab") and !contains(pair_buf[0..], "cd"), "pair wiped on b64 OOM");

    var out_buf: [20]u8 = undefined;
    var out_ar = std.arena.init(out_buf[0..]);
    hit = false;
    _ = http.basicAuthValue(&out_ar, "ab", "cd") catch |e| {
        if (e == error.OutOfMemory) hit = true;
    };
    ck(hit, "out OOM hit");
    ck(!contains(out_buf[0..], "ab") and !contains(out_buf[0..], "cd"), "pair wiped on out OOM");
    ck(!contains(out_buf[0..], "YWI6Y2Q="), "b64 wiped on out OOM");
}

pub fn main() void {
    // RFC 7617 / RFC 2617 canonical vector: Aladdin:open sesame.
    authCase("Aladdin", "open sesame", "Basic QWxhZGRpbjpvcGVuIHNlc2FtZQ==", "rfc basic value");
    authCase("user", "", "Basic dXNlcjo=", "empty password");
    authCase("", "", "Basic Og==", "empty user and password");
    authCase("a:b", "passwd", "Basic YTpiOnBhc3N3ZA==", "colon in user");
    authCase("Aladdin", "open sesame", "Basic QWxhZGRpbjpvcGVuIHNlc2FtZQ==", "repeat exact");

    ck(!http.isSuccessStatus(0), "0 not success");
    ck(!http.isSuccessStatus(199), "199 not success");
    ck(http.isSuccessStatus(200), "200 success");
    ck(http.isSuccessStatus(201), "201 success");
    ck(http.isSuccessStatus(204), "204 success");
    ck(http.isSuccessStatus(207), "207 success");
    ck(http.isSuccessStatus(299), "299 success");
    ck(!http.isSuccessStatus(300), "300 not success");
    ck(!http.isSuccessStatus(304), "304 not success");
    ck(!http.isSuccessStatus(401), "401 not success");
    ck(!http.isSuccessStatus(417), "417 not success");
    ck(!http.isSuccessStatus(500), "500 not success");
    checkWipeOnOom();

    if (g_fail == 0) {
        std.io.write("http auth/status ok\n");
    } else {
        std.io.write("http auth/status FAIL\n");
    }
}
