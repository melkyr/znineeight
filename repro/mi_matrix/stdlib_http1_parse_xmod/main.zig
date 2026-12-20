// stdlib_http1_parse_xmod — STDLIB std_http1 (M2 §8.1) request tokenizer,
// error classification, and nonblocking response writer.
//
// Pinned contract (M2 design §8.1, plan Task 1):
//   - parseRequest returns null for an incomplete header block; otherwise the
//     consumed byte count through the final CRLFCRLF.
//   - CRLF line endings only; a bare LF anywhere in the header block is
//     BadRequest.
//   - 8 KiB header block cap; a terminator ending after 8192 bytes is
//     HeaderTooLarge (exactly 8192 is accepted).
//   - Methods GET/HEAD/POST only; HTTP/1.0 and HTTP/1.1 only.
//   - POST requires Content-Length; chunked -> UnsupportedTransferEncoding.
//   - Expect: 100-continue sets expect_continue; any other expectation is
//     ExpectationFailed.
//   - Connection never keeps the M2 socket alive (keep_alive always false).
//   - multipart/form-data boundary is a slice; quoted values are accepted.
//   - flush performs one nonblocking send; a short send advances `sent`, a
//     WouldBlock sets `want_write`. Unsent bytes stay in out[sent..used].
//   - writeBody compacts out[sent..used] before appending. Each writer call is
//     all-or-nothing and must pass at most `out.len` bytes; a mid-chunk
//     WouldBlock returns before copying any of that chunk, so the caller
//     resumes with flush then retries the same chunk. Bodies larger than `out`
//     stream by looping chunks + flush (pinned below).
//   - HEAD response framing writes status/headers but no body (the caller
//     does not call writeBody for a HEAD request; Conn carries no method).
//
// Python 3.11.2 http.client/http.server oracle (transient, not committed):
//   python3 /tmp/m2_oracle/http1_oracle.py
//   python3 /tmp/m2_oracle/http1_response_oracle.py
//   python3 /tmp/m2_oracle/http1_error_oracle.py
// Confirmed: GET /search?q=1&x=2 -> path=/search query=q=1&x=2; POST body
// yields Content-Length; a quoted multipart boundary is unquoted; HEAD has no
// body even with Content-Length. Error oracle covers split headers, bare LF,
// the 8192/8193 cap boundary, missing/invalid Content-Length, chunked, Expect,
// and the method whitelist. Recorded in sf/docs/tech_docs/14_p5_tool_suite.md.
//
// GREEN (contract): deterministic byte-exact stdout (RUNRC=0):
// get method=GET path=/search query=q=1&x=2 len=0 boundary= expect=0 keep=0 used=47
// post method=POST path=/up query= len=5 boundary= expect=0 keep=0 used=40
// multipart method=POST path=/up query= len=87 boundary=----z98boundary expect=0 keep=0 used=104
// expect method=POST path=/up query= len=1 boundary= expect=1 keep=0 used=62
// mixed method=POST path=/up query= len=7 boundary=abc expect=1 keep=0 used=135
// head method=HEAD path=/index.html query= len=0 boundary= expect=0 keep=0 used=38
// incomplete mid-request null
// incomplete no-blank null
// incomplete missing-lf null
// cap exact used=8192
// err oversized HeaderTooLarge
// err bare-lf BadRequest
// err bare-lf-header BadRequest
// err bad-request-line BadRequest
// err method UnsupportedMethod
// err version UnsupportedVersion
// err post-missing-length LengthRequired
// err post-bad-length BadRequest
// err post-negative-length BadRequest
// err chunked UnsupportedTransferEncoding
// err expect-bad ExpectationFailed
// err header-no-colon BadRequest
// err empty-name BadRequest
// resp resp=HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 5\r\n\r\nhello
// headresp resp=HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\n
// short used=69 sent=2 want=1
// short final_used=0 final_sent=0 sink=HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 5\r\n\r\nhello
// compact out=DEFXYZ sink=ABCDEFXYZ used=0 sent=0
// midbody blocked used=6 sent=0 want=1 out=ABCDEF sink_len=0
// midbody final sink=ABCDEFGHIJ used=0 sent=0
// stream sink=0123456789ABCDEFGHIJ used=0 sent=0
const std = @import("std");
const h = @import("std_http1.zig");
const io = @import("std_io.zig");

var g_short_sink: [128]u8 = undefined;
var g_short_len: usize = 0;
var g_short_calls: u32 = 0;

var g_cap_sink: [128]u8 = undefined;
var g_cap_len: usize = 0;

var g_stream_sink: [64]u8 = undefined;
var g_stream_len: usize = 0;

var g_mid_sink: [64]u8 = undefined;
var g_mid_len: usize = 0;
var g_mid_calls: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn copyTo(dst: []u8, n: *usize, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) {
        dst[n.* + i] = src[i];
    }
    n.* += src.len;
}

fn showEsc(s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c == '\r') {
            io.write("\\r");
        } else if (c == '\n') {
            io.write("\\n");
        } else if (c == '\\') {
            io.write("\\\\");
        } else {
            io.writeByte(c);
        }
    }
}

fn errName(e: h.HttpError) []const u8 {
    if (e == error.BadRequest) {
        var v: []const u8 = "BadRequest";
        return v;
    }
    if (e == error.HeaderTooLarge) {
        var v: []const u8 = "HeaderTooLarge";
        return v;
    }
    if (e == error.UnsupportedMethod) {
        var v: []const u8 = "UnsupportedMethod";
        return v;
    }
    if (e == error.UnsupportedVersion) {
        var v: []const u8 = "UnsupportedVersion";
        return v;
    }
    if (e == error.LengthRequired) {
        var v: []const u8 = "LengthRequired";
        return v;
    }
    if (e == error.UnsupportedTransferEncoding) {
        var v: []const u8 = "UnsupportedTransferEncoding";
        return v;
    }
    if (e == error.ExpectationFailed) {
        var v: []const u8 = "ExpectationFailed";
        return v;
    }
    if (e == error.WouldBlock) {
        var v: []const u8 = "WouldBlock";
        return v;
    }
    if (e == error.OutputFull) {
        var v: []const u8 = "OutputFull";
        return v;
    }
    if (e == error.SendFailed) {
        var v: []const u8 = "SendFailed";
        return v;
    }
    if (e == error.Closed) {
        var v: []const u8 = "Closed";
        return v;
    }
    var u: []const u8 = "Unknown";
    return u;
}

fn showParse(label: []const u8, r: h.Request, used: usize) void {
    io.write(label);
    io.write(" method=");
    io.write(r.method);
    io.write(" path=");
    io.write(r.path);
    io.write(" query=");
    io.write(r.query);
    io.write(" len=");
    io.printInt(@intCast(i32, r.content_length));
    io.write(" boundary=");
    io.write(r.boundary);
    io.write(" expect=");
    if (r.expect_continue) io.write("1") else io.write("0");
    io.write(" keep=");
    if (r.keep_alive) io.write("1") else io.write("0");
    io.write(" used=");
    io.printInt(@intCast(i32, used));
    io.write("\n");
}

fn expectParse(label: []const u8, buf: []const u8, want_used: usize) h.Request {
    var r: h.Request = undefined;
    const got = h.parseRequest(buf, &r) catch @panic(label);
    const used = got orelse @panic(label);
    ck(used == want_used, label);
    showParse(label, r, used);
    return r;
}

fn expectParseErr(buf: []const u8, want: h.HttpError, label: []const u8) void {
    var r: h.Request = undefined;
    _ = h.parseRequest(buf, &r) catch |e| {
        ck(e == want, label);
        io.write("err ");
        io.write(label);
        io.write(" ");
        io.write(errName(e));
        io.write("\n");
        return;
    };
    @panic(label);
}

fn expectNull(buf: []const u8, label: []const u8) void {
    var r: h.Request = undefined;
    const got = h.parseRequest(buf, &r) catch @panic(label);
    ck(got == null, label);
    io.write("incomplete ");
    io.write(label);
    io.write(" null\n");
}

fn shortSend(w: *h.Conn, data: []const u8) h.HttpError!usize {
    _ = w;
    g_short_calls += 1;
    if (g_short_calls == 1) {
        const want: usize = if (data.len >= 2) 2 else data.len;
        var i: usize = 0;
        while (i < want) : (i += 1) {
            g_short_sink[g_short_len + i] = data[i];
        }
        g_short_len += want;
        return want;
    }
    if (g_short_calls == 2) return error.WouldBlock;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        g_short_sink[g_short_len + i] = data[i];
    }
    g_short_len += data.len;
    return data.len;
}

fn capSend(w: *h.Conn, data: []const u8) h.HttpError!usize {
    _ = w;
    const want: usize = if (data.len >= 3) 3 else data.len;
    var i: usize = 0;
    while (i < want) : (i += 1) {
        g_cap_sink[g_cap_len + i] = data[i];
    }
    g_cap_len += want;
    return want;
}

fn streamSend(w: *h.Conn, data: []const u8) h.HttpError!usize {
    _ = w;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        g_stream_sink[g_stream_len + i] = data[i];
    }
    g_stream_len += data.len;
    return data.len;
}

fn blockThenSend(w: *h.Conn, data: []const u8) h.HttpError!usize {
    _ = w;
    g_mid_calls += 1;
    if (g_mid_calls == 1) return error.WouldBlock;
    const want: usize = if (data.len >= 3) 3 else data.len;
    var i: usize = 0;
    while (i < want) : (i += 1) {
        g_mid_sink[g_mid_len + i] = data[i];
    }
    g_mid_len += want;
    return want;
}

fn memSend(w: *h.Conn, data: []const u8) h.HttpError!usize {
    _ = w;
    return data.len;
}

fn makeConn(out: []u8, send: h.SendFn) h.Conn {
    return h.Conn{
        .fd = -1,
        .out = out,
        .used = 0,
        .sent = 0,
        .want_write = false,
        .closed = false,
        .send = send,
    };
}

fn buildCapped(buf: []u8, fill: usize) []const u8 {
    var n: usize = 0;
    const prefix: []const u8 = "GET / HTTP/1.1\r\n";
    var i: usize = 0;
    while (i < prefix.len) : (i += 1) {
        buf[n] = prefix[i];
        n += 1;
    }
    buf[n] = 'X';
    n += 1;
    buf[n] = ':';
    n += 1;
    buf[n] = ' ';
    n += 1;
    i = 0;
    while (i < fill) : (i += 1) {
        buf[n] = 'a';
        n += 1;
    }
    buf[n] = '\r';
    n += 1;
    buf[n] = '\n';
    n += 1;
    buf[n] = '\r';
    n += 1;
    buf[n] = '\n';
    n += 1;
    return buf[0..n];
}

pub fn main() void {
    var r1s: []const u8 = "GET /search?q=1&x=2 HTTP/1.1\r\nHost: example\r\n\r\n";
    _ = expectParse("get", r1s, 47);

    var r2s: []const u8 = "POST /up HTTP/1.1\r\nContent-Length: 5\r\n\r\n";
    _ = expectParse("post", r2s, 40);

    var r3s: []const u8 = "POST /up HTTP/1.1\r\nContent-Length: 87\r\nContent-Type: multipart/form-data; boundary=\"----z98boundary\"\r\n\r\n";
    const r3 = expectParse("multipart", r3s, 104);
    ck(eq(r3.path, "/up"), "multipart path");
    ck(eq(r3.boundary, "----z98boundary"), "multipart boundary");

    var r4s: []const u8 = "POST /up HTTP/1.1\r\nContent-Length: 1\r\nExpect: 100-continue\r\n\r\n";
    const r4 = expectParse("expect", r4s, 62);
    ck(r4.expect_continue, "expect flag");

    var r5s: []const u8 = "POST /up HTTP/1.1\r\ncontent-length: 7\r\ncontent-type: multipart/form-data; boundary=abc\r\nexpect: 100-Continue\r\nconnection: keep-alive\r\n\r\n";
    const r5 = expectParse("mixed", r5s, 135);
    ck(eq(r5.boundary, "abc"), "mixed boundary");
    ck(r5.expect_continue, "mixed expect");
    ck(!r5.keep_alive, "keep_alive false");

    var r6s: []const u8 = "HEAD /index.html HTTP/1.1\r\nHost: x\r\n\r\n";
    _ = expectParse("head", r6s, 38);

    expectNull(r1s[0..8], "mid-request");
    expectNull(r1s[0..30], "no-blank");
    expectNull(r1s[0..46], "missing-lf");

    var capbuf: [9000]u8 = undefined;
    const cap_ok = buildCapped(capbuf[0..], 8169);
    const cap_req = expectParse("cap", cap_ok, 8192);
    ck(eq(cap_req.method, "GET"), "cap method");
    const cap_bad = buildCapped(capbuf[0..], 8170);
    expectParseErr(cap_bad, error.HeaderTooLarge, "oversized");

    var bare1: []const u8 = "GET / HTTP/1.1\nHost: x\r\n\r\n";
    expectParseErr(bare1, error.BadRequest, "bare-lf");
    var bare2: []const u8 = "GET / HTTP/1.1\r\nHost: x\n\r\n";
    expectParseErr(bare2, error.BadRequest, "bare-lf-header");

    var badline: []const u8 = "GET\r\n\r\n";
    expectParseErr(badline, error.BadRequest, "bad-request-line");

    var method: []const u8 = "PUT / HTTP/1.1\r\n\r\n";
    expectParseErr(method, error.UnsupportedMethod, "method");

    var version: []const u8 = "GET / HTTP/1.2\r\n\r\n";
    expectParseErr(version, error.UnsupportedVersion, "version");

    var missing: []const u8 = "POST /u HTTP/1.1\r\nHost: x\r\n\r\n";
    expectParseErr(missing, error.LengthRequired, "post-missing-length");

    var badlen: []const u8 = "POST /u HTTP/1.1\r\nContent-Length: abc\r\n\r\n";
    expectParseErr(badlen, error.BadRequest, "post-bad-length");

    var neglen: []const u8 = "POST /u HTTP/1.1\r\nContent-Length: -1\r\n\r\n";
    expectParseErr(neglen, error.BadRequest, "post-negative-length");

    var chunked: []const u8 = "POST /u HTTP/1.1\r\nContent-Length: 5\r\nTransfer-Encoding: chunked\r\n\r\n";
    expectParseErr(chunked, error.UnsupportedTransferEncoding, "chunked");

    var badexpect: []const u8 = "POST /u HTTP/1.1\r\nContent-Length: 1\r\nExpect: 200-continue\r\n\r\n";
    expectParseErr(badexpect, error.ExpectationFailed, "expect-bad");

    var nocolon: []const u8 = "GET / HTTP/1.1\r\nBadHeader\r\n\r\n";
    expectParseErr(nocolon, error.BadRequest, "header-no-colon");

    var emptyname: []const u8 = "GET / HTTP/1.1\r\n: x\r\n\r\n";
    expectParseErr(emptyname, error.BadRequest, "empty-name");

    var out: [128]u8 = undefined;
    var w = makeConn(out[0..], memSend);
    h.writeStatus(&w, 200, "OK") catch @panic("status");
    h.writeHeader(&w, "Content-Type", "text/plain") catch @panic("header");
    h.writeHeader(&w, "Content-Length", "5") catch @panic("header");
    h.endHeaders(&w) catch @panic("end");
    h.writeBody(&w, "hello") catch @panic("body");
    io.write("resp resp=");
    showEsc(out[0..w.used]);
    io.write("\n");

    var hout: [128]u8 = undefined;
    var hw = makeConn(hout[0..], memSend);
    h.writeStatus(&hw, 200, "OK") catch @panic("head status");
    h.writeHeader(&hw, "Content-Length", "5") catch @panic("head header");
    h.endHeaders(&hw) catch @panic("head end");
    io.write("headresp resp=");
    showEsc(hout[0..hw.used]);
    io.write("\n");

    var sout: [128]u8 = undefined;
    var sw = makeConn(sout[0..], shortSend);
    h.writeStatus(&sw, 200, "OK") catch @panic("short status");
    h.writeHeader(&sw, "Content-Type", "text/plain") catch @panic("short header");
    h.writeHeader(&sw, "Content-Length", "5") catch @panic("short header");
    h.endHeaders(&sw) catch @panic("short end");
    h.writeBody(&sw, "hello") catch @panic("short body");
    h.flush(&sw) catch @panic("short flush1");
    h.flush(&sw) catch |e| {
        ck(e == error.WouldBlock, "short flush2");
    };
    io.write("short used=");
    io.printInt(@intCast(i32, sw.used));
    io.write(" sent=");
    io.printInt(@intCast(i32, sw.sent));
    io.write(" want=");
    if (sw.want_write) io.write("1") else io.write("0");
    io.write("\n");
    h.flush(&sw) catch @panic("short flush3");
    io.write("short final_used=");
    io.printInt(@intCast(i32, sw.used));
    io.write(" final_sent=");
    io.printInt(@intCast(i32, sw.sent));
    io.write(" sink=");
    showEsc(g_short_sink[0..g_short_len]);
    io.write("\n");

    var cout: [8]u8 = undefined;
    var cw = makeConn(cout[0..], capSend);
    h.writeBody(&cw, "ABCDEF") catch @panic("compact body1");
    h.flush(&cw) catch @panic("compact flush1");
    h.writeBody(&cw, "XYZ") catch @panic("compact body2");
    ck(eq(cout[0..cw.used], "DEFXYZ"), "compact out");
    io.write("compact out=");
    io.write(cout[0..cw.used]);
    h.flush(&cw) catch @panic("compact flush2");
    h.flush(&cw) catch @panic("compact flush3");
    io.write(" sink=");
    io.write(g_cap_sink[0..g_cap_len]);
    io.write(" used=");
    io.printInt(@intCast(i32, cw.used));
    io.write(" sent=");
    io.printInt(@intCast(i32, cw.sent));
    io.write("\n");

    var mout: [8]u8 = undefined;
    var mw = makeConn(mout[0..], blockThenSend);
    h.writeBody(&mw, "ABCD") catch @panic("midbody body1");
    h.writeBody(&mw, "EF") catch @panic("midbody body2");
    ck(eq(mout[0..mw.used], "ABCDEF"), "midbody pre out");
    var blocked = false;
    h.writeBody(&mw, "GHIJ") catch |e| {
        ck(e == error.WouldBlock, "midbody block");
        blocked = true;
    };
    ck(blocked, "midbody expected block");
    ck(mw.used == 6, "midbody used");
    ck(mw.sent == 0, "midbody sent");
    ck(mw.want_write, "midbody want");
    ck(eq(mout[0..mw.used], "ABCDEF"), "midbody out unchanged");
    ck(g_mid_len == 0, "midbody sink unchanged");
    io.write("midbody blocked used=");
    io.printInt(@intCast(i32, mw.used));
    io.write(" sent=");
    io.printInt(@intCast(i32, mw.sent));
    io.write(" want=");
    if (mw.want_write) io.write("1") else io.write("0");
    io.write(" out=");
    io.write(mout[0..mw.used]);
    io.write(" sink_len=");
    io.printInt(@intCast(i32, g_mid_len));
    io.write("\n");
    h.flush(&mw) catch @panic("midbody flush2");
    h.flush(&mw) catch @panic("midbody flush3");
    ck(mw.used == 0 and mw.sent == 0, "midbody drained");
    h.writeBody(&mw, "GHIJ") catch @panic("midbody retry");
    h.flush(&mw) catch @panic("midbody flush4");
    h.flush(&mw) catch @panic("midbody flush5");
    io.write("midbody final sink=");
    io.write(g_mid_sink[0..g_mid_len]);
    io.write(" used=");
    io.printInt(@intCast(i32, mw.used));
    io.write(" sent=");
    io.printInt(@intCast(i32, mw.sent));
    io.write("\n");

    var tout: [4]u8 = undefined;
    var tw = makeConn(tout[0..], streamSend);
    var sbody: []const u8 = "0123456789ABCDEFGHIJ";
    var soff: usize = 0;
    while (soff < sbody.len) {
        var take = sbody.len - soff;
        if (take > 4) take = 4;
        h.writeBody(&tw, sbody[soff..soff + take]) catch @panic("stream body");
        h.flush(&tw) catch @panic("stream flush");
        soff += take;
    }
    io.write("stream sink=");
    io.write(g_stream_sink[0..g_stream_len]);
    io.write(" used=");
    io.printInt(@intCast(i32, tw.used));
    io.write(" sent=");
    io.printInt(@intCast(i32, tw.sent));
    io.write("\n");
}
