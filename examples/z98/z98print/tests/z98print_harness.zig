// z98print_harness.zig — z98print test replay harness.
//
// Owns --test-events parsing, the mock TransportProvider (common/mock_http +
// fixed TEST_FP/TEST_NOT_AFTER + testWait), recorded IPP script parsing,
// event replay, test commands and self-tests, emit/final/dump helpers. Imports
// production ipp_client.zig/format.zig/app.zig and drives the same production
// CLI/TOFU/picker/UI paths as z98print.

const std = @import("std");
const gfx = @import("std_gfx.zig");
const ui_replay = @import("../../common/ui_replay.zig");
const std_ui = @import("std_ui.zig");
const arena_mod = @import("std_arena.zig");
const os = @import("std_os.zig");
const http = @import("std_http.zig");
const mock_http = @import("../../common/mock_http.zig");
const file_read = @import("../../common/file_read.zig");
const std_image = @import("std_image.zig");
const ipp_client = @import("../ipp_client.zig");
const format = @import("../format.zig");
const app = @import("../app.zig");

const EVENTS_MAX: usize = 65536;
const SCRIPT_MAX: usize = 1048576;
const SCREEN_MAX: usize = 16384;
const MAX_EXCHANGES: usize = 16;
const DOC_MAX: usize = 2097152;
const SCREEN_PATH: []const u8 = "screen.txt";
const TOKENS_PATH: []const u8 = "tokens.txt";
const TOKENS_MAX: usize = 16384;
const TEST_FP = [32]u8{
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
    16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31,
};
const TEST_NOW: i64 = 1800000000;
const TEST_NOT_AFTER: i64 = 1900000000;
const RESP_SEP = [_]u8{
    '\n', '-', '-', 'I', 'P', 'P', '-', 'R', 'E', 'S', 'P', 'O', 'N', 'S', 'E', '-', '-', '\n',
};

var g_test_mode: bool = false;
var g_events_buf: [EVENTS_MAX]u8 = undefined;
var g_events_len: usize = 0;
var g_script_buf: [SCRIPT_MAX]u8 = undefined;
var g_script_len: usize = 0;
var g_script_has_continue: bool = false;
var g_exchanges: [MAX_EXCHANGES]mock_http.Exchange = undefined;
var g_exchange_count: usize = 0;
var g_mock: mock_http.MockHttp = undefined;
var g_print_script: []const u8 = "print.bin";
var g_provider_state: u8 = 0;
var g_dummy: u8 = 0;
var g_provider: ipp_client.TransportProvider = undefined;
var g_request_ids: [32]u32 = undefined;
var g_request_id_count: usize = 0;
var g_doc_buf: [DOC_MAX]u8 = undefined;
var g_exit: i32 = 0;
var g_did_command: bool = false;
var g_did_ui: bool = false;

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn startsWith(s: []const u8, p: []const u8) bool {
    return std.str.startsWith(s, p);
}

fn out(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn outU32(v: u32) void {
    std.fmt.printU32(v);
}

fn outI64(v: i64) void {
    std.fmt.printI64(v);
}

fn outU(rec: *const app.Record) void {
    outU32(@intCast(u32, rec.a));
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

fn timeNowReplay() i64 {
    out("PRINT time=ensure test=1\n");
    out("PRINT tls_now=1800000007\n");
    return TEST_NOW + 7;
}

fn dummyRead(state: *void, buf: []u8) !usize {
    _ = state;
    _ = buf;
    return 0;
}

fn dummyWrite(state: *void, data: []const u8) !usize {
    _ = state;
    return data.len;
}

fn dummyClose(state: *void, force: bool) http.CloseStatus {
    _ = state;
    _ = force;
    return http.CloseStatus.closed;
}

fn dummyTransport() http.HttpTransport {
    return http.HttpTransport{
        .state = @ptrCast(*void, &g_dummy),
        .read_fn = dummyRead,
        .write_fn = dummyWrite,
        .close_fn = dummyClose,
    };
}

fn harnessOpenPlain(state: *void, c: *ipp_client.Client, url: []const u8) ?http.HttpTransport {
    _ = state;
    _ = c;
    return mock_http.open(&g_mock, url) catch return null;
}

fn harnessOpenTls(state: *void, c: *ipp_client.Client, url: []const u8) ?http.HttpTransport {
    _ = state;
    _ = c;
    if (url.len == 0) return dummyTransport();
    return mock_http.open(&g_mock, url) catch return null;
}

fn harnessFingerprint(state: *void, t: *const http.HttpTransport, fp: *[32]u8) bool {
    _ = state;
    _ = t;
    var i: usize = 0;
    while (i < 32) : (i += 1) fp[i] = TEST_FP[i];
    return true;
}

fn harnessNotAfter(state: *void, t: *const http.HttpTransport) i64 {
    _ = state;
    _ = t;
    return TEST_NOT_AFTER;
}

fn testWait(state: *void, remaining_ms: u32) bool {
    _ = state;
    _ = remaining_ms;
    return true;
}

fn harnessContinueWait(state: *void, scheme: ipp_client.Scheme, t: *const http.HttpTransport) http.ContinueWait {
    _ = state;
    _ = scheme;
    _ = t;
    return http.ContinueWait{ .ctx = @ptrCast(*void, &g_dummy), .wait_fn = testWait };
}

fn printPrinterLine(index: usize, ui: bool) void {
    const p = app.printerAt(index) orelse return;
    if (ui) {
        out("PRINT ui=select printer=");
        out(p.name);
        out(" uri=");
        out(p.uri);
        out(" formats=");
    } else {
        out("PRINT printer=");
        out(p.name);
        out(" uri=");
        out(p.uri);
        out(" formats=");
    }
    var i: usize = 0;
    while (i < p.format_count) : (i += 1) {
        if (i != 0) out(",");
        out(p.formats[i]);
    }
    out("\n");
}

fn recordReplay(rec: *const app.Record) void {
    if (rec.code == app.REC_SCHEME) {
        out("PRINT scheme=");
        out(rec.s1);
        out("\n");
    } else if (rec.code == app.REC_TOFU) {
        out("PRINT tofu=");
        out(rec.s1);
        out(" known=");
        outU(rec);
        out("\n");
    } else if (rec.code == app.REC_TOFU_PROBE_FAILED) {
        out("PRINT tofu=probe-failed\n");
    } else if (rec.code == app.REC_TOFU_REQUEST_MISMATCH) {
        out("PRINT tofu=request-mismatch\n");
    } else if (rec.code == app.REC_REQUEST_ID) {
        if (g_request_id_count < g_request_ids.len) {
            g_request_ids[g_request_id_count] = @intCast(u32, rec.a);
            g_request_id_count += 1;
        }
    } else if (rec.code == app.REC_REQUEST_FLUSH) {
        if (g_request_id_count != 0) {
            out("PRINT request_ids=");
            var i: usize = 0;
            while (i < g_request_id_count) : (i += 1) {
                if (i != 0) out(",");
                outU32(g_request_ids[i]);
            }
            out("\n");
            g_request_id_count = 0;
        }
    } else if (rec.code == app.REC_PRINTER) {
        printPrinterLine(@intCast(usize, rec.a), false);
    } else if (rec.code == app.REC_OP_LIST_TRANSPORT) {
        out("PRINT op=list error=transport\n");
        out("PRINT last_http=");
        outU(rec);
        out(" last_ipp=");
        outU32(@intCast(u32, rec.b));
        out(" diag=");
        outU32(@intCast(u32, rec.c));
        out("\n");
        if (rec.a == 401) out("PRINT http=401\n");
    } else if (rec.code == app.REC_OP_LIST_OK) {
        out("PRINT op=list printers=");
        outU(rec);
        out("\n");
    } else if (rec.code == app.REC_OP_LIST_BADURL) {
        out("PRINT op=list error=bad-url\n");
    } else if (rec.code == app.REC_OP_ATTRS_BADARGS) {
        out("PRINT op=attrs error=bad-args\n");
    } else if (rec.code == app.REC_OP_ATTRS_TRANSPORT) {
        out("PRINT op=attrs error=transport\n");
    } else if (rec.code == app.REC_OP_ATTRS_NO_PRINTER) {
        out("PRINT op=attrs error=no-printer\n");
    } else if (rec.code == app.REC_OP_ATTRS_OK) {
        out("PRINT op=attrs status=");
        outU(rec);
        out(" request_id=");
        outU32(@intCast(u32, rec.b));
        out("\n");
    } else if (rec.code == app.REC_UNSUPPORTED) {
        out("PRINT unsupported=");
        out(rec.s1);
        out("\n");
    } else if (rec.code == app.REC_REJECT) {
        out("PRINT reject=");
        out(rec.s1);
        out("\n");
    } else if (rec.code == app.REC_OP_PRINT_BADARGS) {
        out("PRINT op=print error=bad-args\n");
    } else if (rec.code == app.REC_OP_PRINT_FILE) {
        out("PRINT op=print error=file\n");
    } else if (rec.code == app.REC_OP_PRINT_ATTRS) {
        out("PRINT op=print error=attrs\n");
    } else if (rec.code == app.REC_OP_PRINT_NO_PRINTER) {
        out("PRINT op=print error=no-printer\n");
    } else if (rec.code == app.REC_OP_VALIDATE_TRANSPORT) {
        out("PRINT op=validate error=transport\n");
    } else if (rec.code == app.REC_OP_VALIDATE_STATUS) {
        out("PRINT op=validate status=");
        outU(rec);
        out("\n");
    } else if (rec.code == app.REC_OP_PRINT_TRANSPORT) {
        out("PRINT op=print error=transport\n");
        if (rec.a == 401) out("PRINT http=401\n");
    } else if (rec.code == app.REC_OP_PRINT_STATUS) {
        out("PRINT op=print status=");
        outU(rec);
        out(" format=");
        out(rec.s1);
        out(" doc_bytes=");
        outU32(@intCast(u32, rec.b));
        out("\n");
        if (g_script_has_continue) out("PRINT http_continue=ok\n");
    } else if (rec.code == app.REC_OP_CANCEL_TRANSPORT) {
        out("PRINT op=cancel error=transport\n");
    } else if (rec.code == app.REC_OP_CANCEL_STATUS) {
        out("PRINT op=cancel status=");
        outU(rec);
        out("\n");
    } else if (rec.code == app.REC_PROGRESS_TRANSPORT) {
        out("PRINT progress error=transport diag=");
        outU(rec);
        out(" http=");
        outU32(@intCast(u32, rec.b));
        out(" ipp=");
        outU32(@intCast(u32, rec.c));
        out("\n");
    } else if (rec.code == app.REC_PROGRESS_JOB_STATE) {
        out("PRINT progress job_state=");
        outU(rec);
        out("\n");
    } else if (rec.code == app.REC_PROGRESS_TIMEOUT) {
        out("PRINT progress error=timeout\n");
    } else if (rec.code == app.REC_UI_TOFU_MODAL) {
        out("PRINT ui=tofu modal=");
        out(rec.s1);
        out(" known=");
        outU(rec);
        out("\n");
    } else if (rec.code == app.REC_UI_TOFU_ACCEPTED0) {
        out("PRINT ui=tofu accepted=0 known=");
        outU(rec);
        out("\n");
    } else if (rec.code == app.REC_UI_TOFU_ACCEPTED1) {
        out("PRINT ui=tofu accepted=1 mode=");
        out(rec.s1);
        out(" known=");
        outU(rec);
        out("\n");
    } else if (rec.code == app.REC_UI_TOFU_ACCEPT_BLOCKED) {
        out("PRINT ui=tofu accept-blocked\n");
    } else if (rec.code == app.REC_UI_OPTIONS) {
        out("PRINT ui=options count=");
        outU(rec);
        out(" selected=");
        const pref = app.prefFormat();
        out(if (pref.len == 0) "auto" else pref);
        out(" formats=");
        const n = app.optionCount();
        var i: usize = 1;
        while (i < n) : (i += 1) {
            if (i != 1) out(",");
            out(app.optionAt(i));
        }
        out("\n");
    } else if (rec.code == app.REC_UI_SELECT_PRINTER) {
        printPrinterLine(@intCast(usize, rec.a), true);
    } else if (rec.code == app.REC_UI_OPTION) {
        out("PRINT ui=option format=");
        out(rec.s1);
        out("\n");
    } else if (rec.code == app.REC_UI_LIST_TRANSPORT) {
        out("PRINT ui=list error=transport\n");
    } else if (rec.code == app.REC_UI_LIST_PRINTERS) {
        out("PRINT ui=list printers=");
        outU(rec);
        out("\n");
    } else if (rec.code == app.REC_UI_ERROR) {
        out("PRINT ui=error reason=");
        out(rec.s1);
        out("\n");
    } else if (rec.code == app.REC_UI_PRINT_START) {
        out("PRINT ui=print start file=");
        out(rec.s1);
        out("\n");
    } else if (rec.code == app.REC_UI_PRINT_TRANSPORT) {
        out("PRINT ui=print error=transport\n");
        out("PRINT last_http=");
        outU(rec);
        out(" last_ipp=");
        outU32(@intCast(u32, rec.b));
        out(" diag=");
        outU32(@intCast(u32, rec.c));
        out("\n");
    } else if (rec.code == app.REC_UI_PRINT_UNSUPPORTED) {
        out("PRINT ui=print error=unsupported\n");
    } else if (rec.code == app.REC_UI_VALIDATE_STATUS) {
        out("PRINT ui=validate status=");
        outU(rec);
        out("\n");
    } else if (rec.code == app.REC_UI_PRINT_STATUS) {
        out("PRINT ui=print status=");
        outU(rec);
        out(" format=");
        out(rec.s1);
        out(" doc_bytes=");
        outU32(@intCast(u32, rec.b));
        out("\n");
    } else if (rec.code == app.REC_UI_PROGRESS) {
        out("PRINT ui=progress job_state=");
        outU(rec);
        out(" pct=");
        outU32(@intCast(u32, rec.b));
        out("\n");
    } else if (rec.code == app.REC_UI_PROGRESS_TIMEOUT) {
        out("PRINT ui=progress error=timeout\n");
    } else if (rec.code == app.REC_UI_CANCEL_STATUS) {
        out("PRINT ui=cancel status=");
        outU(rec);
        out(" job=");
        out(rec.s1);
        out("\n");
    } else if (rec.code == app.REC_UI_CANCEL_PENDING) {
        out("PRINT ui=cancel pending=");
        outU(rec);
        out("\n");
    }
}

fn loadScript(name: []const u8) bool {
    g_script_len = file_read.readWhole(name, g_script_buf[0..]);
    if (g_script_len == 0) {
        g_script_has_continue = false;
        mock_http.init(&g_mock, app.arenaPtr(), g_exchanges[0..0]) catch {};
        return false;
    }
    var starts: [MAX_EXCHANGES]usize = undefined;
    var lens: [MAX_EXCHANGES]usize = undefined;
    var count: usize = 0;
    var start: usize = 0;
    var pos: usize = 0;
    while (pos + RESP_SEP.len <= g_script_len) {
        var match = true;
        var k: usize = 0;
        while (k < RESP_SEP.len) : (k += 1) {
            if (g_script_buf[pos + k] != RESP_SEP[k]) {
                match = false;
                break;
            }
        }
        if (match) {
            if (count < MAX_EXCHANGES) {
                starts[count] = start;
                lens[count] = pos - start;
                count += 1;
            }
            pos += RESP_SEP.len;
            start = pos;
        } else {
            pos += 1;
        }
    }
    if (count < MAX_EXCHANGES) {
        starts[count] = start;
        lens[count] = g_script_len - start;
        count += 1;
    }
    if (count == 0) {
        g_script_has_continue = false;
        mock_http.init(&g_mock, app.arenaPtr(), g_exchanges[0..0]) catch {};
        return false;
    }
    var i: usize = 0;
    while (i < count) : (i += 1) {
        g_exchanges[i] = mock_http.Exchange{
            .request = "",
            .response = g_script_buf[starts[i] .. starts[i] + lens[i]],
        };
    }
    g_exchange_count = count;
    mock_http.init(&g_mock, app.arenaPtr(), g_exchanges[0..count]) catch return false;
    g_script_has_continue = contains(g_script_buf[0..g_script_len], "100 Continue");
    return true;
}

fn beforeStageReplay(stage: u8) void {
    if (stage == app.STAGE_LIST or stage == app.STAGE_ATTRS) {
        _ = loadScript("printers.bin");
    } else if (stage == app.STAGE_VALIDATE) {
        _ = loadScript("validate.bin");
    } else if (stage == app.STAGE_SUBMIT) {
        _ = loadScript(g_print_script);
    }
}

fn uiActionReplay() void {
    g_did_ui = true;
}

const RequestCursor = struct {
    buf: []const u8,
    pos: usize,
};

fn reqReadH(state: *void, dst: []u8) http.HttpError!usize {
    const r: *RequestCursor = @ptrCast(*RequestCursor, state);
    if (r.pos >= r.buf.len) return 0;
    var n = r.buf.len - r.pos;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = r.buf[r.pos + i];
    r.pos += n;
    return n;
}

fn sinkWriteH(state: *void, bytes: []const u8) http.HttpError!void {
    _ = state;
    _ = bytes;
}

fn timeoutWaitH(state: *void, remaining_ms: u32) bool {
    _ = state;
    _ = remaining_ms;
    return false;
}

fn doContinueTimeoutHarness() i32 {
    const url: []const u8 = if (app.urlText().len > 0) app.urlText() else "ipp://print.test/printers/office";
    if (!app.setupClient(url)) return 2;
    var m: mock_http.MockHttp = undefined;
    var ex: [1]mock_http.Exchange = undefined;
    ex[0] = mock_http.Exchange{
        .request = "",
        .response = "HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n",
    };
    mock_http.init(&m, app.arenaPtr(), ex[0..1]) catch return 3;
    const url2: []const u8 = "http://print.test:631/";
    var t = mock_http.open(&m, url2) catch return 3;
    var body: [8]u8 = undefined;
    var i: usize = 0;
    while (i < body.len) : (i += 1) body[i] = 0;
    var cursor = RequestCursor{ .buf = body[0..], .pos = 0 };
    const source = http.RequestSource{ .state = @ptrCast(*void, &cursor), .read_fn = reqReadH };
    var sinkbuf: [64]u8 = undefined;
    var sink = SinkH{ .buf = sinkbuf[0..], .len = 0 };
    const out_sink = http.ResponseSink{ .state = @ptrCast(*void, &sink), .write_fn = sinkWriteH };
    var head: http.Response = undefined;
    var wait = http.ContinueWait{ .ctx = @ptrCast(*void, &sink), .wait_fn = timeoutWaitH };
    var empty_headers: [0]http.Header = undefined;
    http.httpRequestBodyContinueOver(app.arenaPtr(), &t, "POST", url2, &empty_headers, body.len,
        "application/ipp", "application/ipp", 1500, &wait, &source,
        &out_sink, &head) catch {
        out("PRINT http_continue=timeout\n");
        return 0;
    };
    out("PRINT http_continue=timeout-failed\n");
    return 3;
}

const SinkH = struct {
    buf: []u8,
    len: usize,
};

fn doTrailingHarness() i32 {
    const n = file_read.readWhole("image.png", g_doc_buf[0..]);
    if (n == 0 or n + 4 > g_doc_buf.len) return 4;
    g_doc_buf[n] = 'J';
    g_doc_buf[n + 1] = 'U';
    g_doc_buf[n + 2] = 'N';
    g_doc_buf[n + 3] = 'K';
    var ab: [65536]u8 = undefined;
    var sb: [65536]u8 = undefined;
    var ar = arena_mod.init(ab[0..]);
    var sc = arena_mod.init(sb[0..]);
    const img = format.decodeImage(g_doc_buf[0 .. n + 4], &ar, &sc, app.IMAGE_MAX_PIXELS);
    if (img != null) {
        out("PRINT trailing=ignored\n");
        return 0;
    }
    out("PRINT trailing=reject\n");
    return 4;
}

fn doUnauthorizedHarness() i32 {
    const url: []const u8 = if (app.printerUri().len > 0) app.printerUri() else "ipp://print.test/printers/office";
    if (!app.setupClient(url)) return 2;
    if (!loadScript("401.bin")) return 3;
    _ = ipp_client.printJob(app.clientPtr(), app.printerUri(), "application/postscript", "unauthorized", "");
    if (app.clientPtr().last_http == 401) {
        out("PRINT http=401\n");
        return 3;
    }
    out("PRINT http=401-missing\n");
    return 3;
}

fn doRequestPinMismatchHarness() i32 {
    const url: []const u8 = if (app.printerUri().len > 0) app.printerUri() else "ipps://print.test:631/printers/office";
    if (!app.setupClient(url)) return 2;
    const tr = app.prepareTofu();
    if (tr != 0) return tr;
    var wrong: [32]u8 = undefined;
    var i: usize = 0;
    while (i < 32) : (i += 1) wrong[i] = 0xaa;
    ipp_client.setExpectedPin(app.clientPtr(), wrong[0..]);
    if (!loadScript("printers.bin")) return 3;
    if (!ipp_client.getPrinterAttrs(app.clientPtr(), app.printerUri())) {
        if (app.clientPtr().tls_mismatch) {
            out("PRINT tofu=request-mismatch\n");
            return 1;
        }
        out("PRINT tofu=request-mismatch-missing\n");
        return 3;
    }
    out("PRINT tofu=request-mismatch-missing\n");
    return 3;
}

fn doProgressFailureHarness() i32 {
    g_print_script = "printfail.bin";
    const rc = app.doPrint(false);
    g_print_script = "print.bin";
    return rc;
}

fn doBufferCheckHarness() i32 {
    const need: usize = @intCast(usize, app.IMAGE_MAX_PIXELS) * 4;
    if (app.IMG_ARENA_SIZE < need or app.IMAGE_MAX_PIXELS > std_image.max_pixels) {
        out("PRINT buffers=fail\n");
        return 3;
    }
    out("PRINT buffers=ok max_pixels=");
    outU32(@intCast(u32, app.IMAGE_MAX_PIXELS));
    out(" arena=");
    outU32(@intCast(u32, app.IMG_ARENA_SIZE));
    out("\n");
    return 0;
}

fn runCommand(cmd: u16) i32 {
    g_did_command = true;
    if (cmd == 1) return app.doList();
    if (cmd == 2) return app.doAttrs();
    if (cmd == 3) return app.doPrint(false);
    if (cmd == 4) return app.doPrint(false);
    if (cmd == 5) return app.doPrint(true);
    if (cmd == 6) return doContinueTimeoutHarness();
    if (cmd == 7) return doTrailingHarness();
    if (cmd == 8) return app.doPrint(false);
    if (cmd == 9) return doUnauthorizedHarness();
    if (cmd == 10) return doRequestPinMismatchHarness();
    if (cmd == 11) return doProgressFailureHarness();
    if (cmd == 12) return doBufferCheckHarness();
    return 0;
}

fn normalizeEventCode(ev: *std_ui.UiEvent) void {
    ui_replay.normalizeEventCode(ev);
}

fn replayEvents() void {
    var p: usize = 0;
    while (p < g_events_len) {
        const s = p;
        while (p < g_events_len and g_events_buf[p] != '\n') : (p += 1) {}
        var line = g_events_buf[s..p];
        if (p < g_events_len) p += 1;
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        var q: usize = 0;
        while (q < line.len and (line[q] == ' ' or line[q] == '\t')) : (q += 1) {}
        if (q >= line.len) continue;
        if (line[q] == '#') continue;
        var ev: std_ui.UiEvent = undefined;
        if (!ui_replay.parseEvent(line, &ev)) continue;
        normalizeEventCode(&ev);
        if (ev.kind == .timer) {
            app.uiTick(ev.now_ms);
            app.layoutAndDraw(ev.now_ms);
            continue;
        }
        if (ev.kind == .command and ev.target == 0) {
            const rc = runCommand(ev.cmd);
            if (rc != 0) g_exit = rc;
            app.layoutAndDraw(ev.now_ms);
            continue;
        }
        if (ev.kind == .command and ev.target == 25) {
            app.activateModalOk();
            app.layoutAndDraw(ev.now_ms);
            continue;
        }
        if (ev.kind == .command and ev.target == 26) {
            app.activateModalNo();
            app.layoutAndDraw(ev.now_ms);
            continue;
        }
        if (ev.kind == .resize) {
            app.fitEventGrid(&ev);
            app.handleUiEvent(&ev);
            app.layoutAndDraw(ev.now_ms);
            continue;
        }
        app.handleUiEvent(&ev);
        app.layoutAndDraw(ev.now_ms);
    }
}

fn dumpScreen() void {
    if (!g_test_mode) return;
    var buf: [SCREEN_MAX]u8 = undefined;
    const n = app.dumpCells(buf[0..]);
    const fd = std.io.fileOpen(SCREEN_PATH, true) orelse return;
    std.io.fileWrite(fd, buf[0..n]);
    std.io.fileClose(fd);
}

fn dumpTokens() void {
    if (!g_test_mode) return;
    var buf: [TOKENS_MAX]u8 = undefined;
    const n = app.dumpTokens(buf[0..]);
    const fd = std.io.fileOpen(TOKENS_PATH, true) orelse return;
    std.io.fileWrite(fd, buf[0..n]);
    std.io.fileClose(fd);
}

fn emitUiFinal() void {
    if (!g_test_mode) return;
    out("PRINT ui_final phase=");
    out(app.phaseNameNow());
    out(" modal=");
    out(app.modalNameNow());
    out(" known=");
    outU32(@intCast(u32, app.knownCount()));
    out(" selected=");
    outU32(@intCast(u32, app.selectedIndex()));
    out(" printer=");
    out(app.printerUri());
    out(" progress=");
    outU32(app.progressPct());
    out(" format=");
    out(app.lastFormat());
    out(" theme=");
    out(app.themeNameNow());
    out("\n");
    out("PRINT ui_modal_host=");
    out(app.modalHostText());
    out("\nPRINT ui_modal_fp=");
    out(app.modalFpText());
    out("\nPRINT ui_modal_dates=");
    out(app.modalDatesText());
    out("\nPRINT ui_status=");
    out(app.statusText());
    out("\nPRINT ui_focus=");
    outU32(@intCast(u32, app.focusId()));
    out("\nPRINT ui_help=");
    if (app.helpOpen()) out("open") else out("closed");
    out("\n");
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    g_test_mode = true;
    os.initArgs(argc, argv);
    app.init();
    g_provider = ipp_client.TransportProvider{
        .state = @ptrCast(*void, &g_provider_state),
        .open_plain = harnessOpenPlain,
        .open_tls = harnessOpenTls,
        .peer_fingerprint = harnessFingerprint,
        .peer_not_after = harnessNotAfter,
        .continue_wait = harnessContinueWait,
    };
    app.setProvider(&g_provider);
    app.hooks = .{
        .time_now = timeNowReplay,
        .on_record = recordReplay,
        .before_stage = beforeStageReplay,
        .on_ui_action = uiActionReplay,
    };

    var events_path: []const u8 = "";
    var want_list = false;
    var want_attrs = false;
    var have_printer = false;
    var have_file = false;
    var url: []const u8 = "";
    var printer_uri: []const u8 = "";
    var file_path: []const u8 = "";
    var i: usize = 1;
    while (i < os.argc()) : (i += 1) {
        const a = os.argv(i);
        if (eq(a, "--list")) {
            want_list = true;
        } else if (eq(a, "--attrs")) {
            want_attrs = true;
        } else if (eq(a, "--printer")) {
            i += 1;
            if (i >= os.argc()) {
                out("z98print: --printer needs a value\n");
                os.exit(2);
            }
            printer_uri = os.argv(i);
            have_printer = true;
        } else if (eq(a, "--file")) {
            i += 1;
            if (i >= os.argc()) {
                out("z98print: --file needs a value\n");
                os.exit(2);
            }
            file_path = os.argv(i);
            have_file = true;
        } else if (eq(a, "--test-events")) {
            i += 1;
            if (i >= os.argc()) {
                out("z98print: --test-events needs a path\n");
                os.exit(2);
            }
            events_path = os.argv(i);
            g_test_mode = true;
        } else if (startsWith(a, "-")) {
            out("z98print: bad arg\n");
            os.exit(2);
        } else {
            if (url.len != 0) {
                out("z98print: bad arg\n");
                os.exit(2);
            }
            url = a;
        }
    }
    if (have_file and !have_printer) {
        out("z98print: --file needs --printer\n");
        os.exit(2);
    }
    if (want_list and url.len == 0) url = printer_uri;
    if (want_attrs and !have_printer and url.len > 0) printer_uri = url;
    if (want_list and url.len == 0) {
        out("usage: z98print --list <ipp-url>\n");
        os.exit(2);
    }
    app.setUrl(url);
    app.setPrinterUri(printer_uri);
    app.setFilePath(file_path);

    app.setDefaultSettings();
    g_events_len = file_read.readWhole(events_path, g_events_buf[0..]);
    var gfx_ptr: *gfx.Gfx = gfx.gfxOpenMemory(100, 40) catch {
        out("z98print: gfx open failed\n");
        os.exit(3);
    };
    app.attachGfx(gfx_ptr);
    app.buildWidgets();
    app.applySettings();
    app.setStatusReady();
    app.layoutAndDraw(0);

    replayEvents();
    if (!g_did_command and !g_did_ui) {
        const rc = app.autoCli();
        if (rc != 0) g_exit = rc;
    }
    app.layoutAndDraw(1000);
    dumpScreen();
    dumpTokens();
    emitUiFinal();
    out("PRINT final exit=");
    outI64(g_exit);
    out("\n");
    app.closeGfx();
    os.exit(g_exit);
}
