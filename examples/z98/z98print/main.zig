// main.zig — z98print: native IPP print client for P5-M4D (design §7.4).
//
// CLI: --list/--attrs/--printer/--file, plus the no-argument full-screen
// picker. `ipp://` uses plain HTTP on 631; `ipps://` uses TOFU TLS on 631 via
// common/tls_http with time-ensure, fingerprint pinning, persistence, and
// CertificateVerify still enforced by std_tls. No capture and no spooler.
//
// Test-only `--test-events <path>` replays the global 14-field UiEvent format.
// `command` events drive list/attrs/validate/print/progress/cancel/401 and the
// recorded IPP fixtures. This path is not part of the normal CLI.

const std = @import("std");
const gfx = @import("std_gfx.zig");
const ui_gfx = @import("../common/ui_gfx.zig");
const std_ui = @import("std_ui.zig");
const arena_mod = @import("std_arena.zig");
const time = @import("std_time.zig");
const time_sync = @import("std_time_sync.zig");
const os = @import("std_os.zig");
const parse = @import("std_parse.zig");
const known = @import("known.zig");
const ipp_client = @import("ipp_client.zig");
const format = @import("format.zig");
const std_image = @import("std_image.zig");

const ARENA_SIZE: usize = 16777216;
const IMG_ARENA_SIZE: usize = 4194304;
const IMG_SCRATCH_SIZE: usize = 1048576;
const REQ_MAX: usize = 2097152;
const RESP_MAX: usize = 1048576;
const SCRIPT_MAX: usize = 1048576;
const DOC_MAX: usize = 2097152;
const PS_MAX: usize = 2097152;
const OUT_MAX: usize = 4194304;
const EVENTS_MAX: usize = 65536;
const SCREEN_MAX: usize = 16384;
const URL_MAX: usize = 1024;
const HOST_MAX: usize = 256;
const PATH_MAX: usize = 1024;
const FILE_MAX: usize = 1024;
const STATUS_MAX: usize = 512;
const JOB_MAX: usize = 512;
const NAME_MAX: usize = 128;
// 1,000,000 pixels * 4 RGBA bytes = 4,000,000 bytes, which fits the 4 MiB
// image arena below. Keeping the decoder cap and arena in lockstep prevents a
// max-size image from failing halfway through decode.
const IMAGE_MAX_PIXELS: i32 = 1000000;
const TIME_FLOOR: i64 = 1767225600;
const TIME_SLACK: i64 = 86400;
const TIME_TIMEOUT_MS: u32 = 1500;
const KNOWN_PATH: []const u8 = "known_hosts.ini";
const SCREEN_PATH: []const u8 = "screen.txt";
const TIME_STATE_PATH: []const u8 = "time_state.ini";

const W_LIST: u16 = 1;
const W_FILE: u16 = 2;
const W_PRINT: u16 = 3;
const W_CANCEL: u16 = 4;
const W_STATUS: u16 = 5;

const TofuState = enum(u8) { none, first, pinned, changed, expired };

var g_arena_buf: [ARENA_SIZE]u8 = undefined;
var g_img_arena_buf: [IMG_ARENA_SIZE]u8 = undefined;
var g_img_scratch_buf: [IMG_SCRATCH_SIZE]u8 = undefined;
var g_req_buf: [REQ_MAX]u8 = undefined;
var g_resp_buf: [RESP_MAX]u8 = undefined;
var g_script_buf: [SCRIPT_MAX]u8 = undefined;
var g_doc_buf: [DOC_MAX]u8 = undefined;
var g_ps_buf: [PS_MAX]u8 = undefined;
var g_out_buf: [OUT_MAX]u8 = undefined;
var g_events_buf: [EVENTS_MAX]u8 = undefined;
var g_status_buf: [STATUS_MAX]u8 = undefined;
var g_host_buf: [HOST_MAX]u8 = undefined;
var g_path_buf: [PATH_MAX]u8 = undefined;
var g_printer_buf: [URL_MAX]u8 = undefined;
var g_file_buf: [FILE_MAX]u8 = undefined;
var g_job_buf: [JOB_MAX]u8 = undefined;
var g_name_buf: [NAME_MAX]u8 = undefined;

var g_arena: arena_mod.Arena = undefined;
var g_img_arena: arena_mod.Arena = undefined;
var g_img_scratch: arena_mod.Arena = undefined;
var g_ui: std_ui.Ui = undefined;
var g_gfx: *gfx.Gfx = undefined;
var g_adapter: ui_gfx.Adapter = undefined;
var g_known: known.Store = undefined;
var g_client: ipp_client.Client = undefined;
var g_printers: [ipp_client.MAX_PRINTERS]ipp_client.Printer = undefined;
var g_printer_count: usize = 0;
var g_events_len: usize = 0;
var g_status_len: usize = 0;
var g_printer_uri: []const u8 = "";
var g_file_path: []const u8 = "";
var g_url: []const u8 = "";
var g_test_mode: bool = false;
var g_did_command: bool = false;
var g_exit: i32 = 0;
var g_now: i64 = ipp_client.TEST_NOW;
var g_tofu: TofuState = .none;
var g_request_ids: [32]u32 = undefined;
var g_request_id_count: usize = 0;
var g_job_uri: []const u8 = "";
var g_last_format: []const u8 = "none";
var g_print_script: []const u8 = "print.bin";

const Kind = format.Kind;

var g_items = std_ui.ItemSource{
    .ctx = @ptrCast(*void, &g_printers),
    .count = itemCount,
    .render = itemRender,
};

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn startsWith(s: []const u8, p: []const u8) bool {
    return std.str.startsWith(s, p);
}

fn copyInto(dst: []u8, src: []const u8) usize {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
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

fn emit(s: []const u8) void {
    if (!g_test_mode) return;
    out("PRINT ");
    out(s);
    out("\n");
}

fn readWhole(path: []const u8, dst: []u8) usize {
    const fd = std.io.fileOpen(path, false) orelse return 0;
    var n: usize = 0;
    while (n < dst.len) {
        const r = std.io.fileRead(fd, dst[n..]);
        if (r == 0) break;
        n += r;
    }
    std.io.fileClose(fd);
    return n;
}

// 0 = exact whole file read, 1 = open/read failure, 2 = file exceeds dst.
fn readSourceExact(path: []const u8, dst: []u8, len: *usize) u8 {
    const fd = std.io.fileOpen(path, false) orelse return 1;
    var n: usize = 0;
    while (n < dst.len) {
        const r = std.io.fileRead(fd, dst[n..]);
        if (r == 0) break;
        n += r;
    }
    var extra: [1]u8 = undefined;
    const e = std.io.fileRead(fd, extra[0..]);
    std.io.fileClose(fd);
    len.* = n;
    if (e != 0) return 2;
    return 0;
}

fn basename(path: []const u8) []const u8 {
    var i = path.len;
    while (i > 0) : (i -= 1) {
        if (path[i - 1] == '/' or path[i - 1] == '\\') return path[i..];
    }
    return path[0..];
}

// ---------------------------------------------------------------------------
// Time, TOFU, client setup
// ---------------------------------------------------------------------------

fn ensureTime() void {
    if (g_test_mode) {
        g_now = ipp_client.TEST_NOW + 7;
        emit("time=ensure test=1");
        return;
    }
    var buf: [2048]u8 = undefined;
    var ar = arena_mod.init(buf[0..]);
    var servers: [2][]const u8 = undefined;
    servers[0] = "pool.ntp.org";
    servers[1] = "time.windows.com";
    const cfg = time_sync.TimeSyncConfig{
        .floor_unix = TIME_FLOOR,
        .regress_slack_sec = TIME_SLACK,
        .state_path = TIME_STATE_PATH,
        .servers = servers[0..],
        .timeout_ms = TIME_TIMEOUT_MS,
        .allow_approximate = false,
    };
    _ = time_sync.timeEnsure(&ar, cfg) catch {};
    g_now = time.wallClockUnix();
    if (g_now <= 0) g_now = TIME_FLOOR;
    emit("time=ensure");
}

fn setupClient(url: []const u8) bool {
    var scheme: ipp_client.Scheme = .ipp;
    var host: []const u8 = "";
    var port: u16 = 631;
    var path: []const u8 = "/";
    if (!ipp_client.parseUrl(url, &scheme, &host, &port, &path)) return false;
    const hn = copyInto(g_host_buf[0..], host);
    const pn = copyInto(g_path_buf[0..], path);
    g_client.arena = &g_arena;
    ipp_client.init(&g_client, &g_arena, scheme, g_host_buf[0..hn], port,
        g_path_buf[0..pn], g_test_mode, g_req_buf[0..], g_resp_buf[0..], g_script_buf[0..]);
    g_client.now = g_now;
    emit(if (scheme == .ipps) "scheme=ipps" else "scheme=ipp");
    return true;
}

fn emitTofu(state: TofuState) void {
    const name: []const u8 = if (state == .first) "first" else if (state == .pinned) "pinned" else if (state == .changed) "CHANGED" else if (state == .expired) "expired" else "none";
    out("PRINT tofu=");
    out(name);
    out(" known=");
    outU32(@intCast(u32, g_known.count));
    out("\n");
}

// Returns 0 = proceed, 1 = hard block, 3 = transport/probe failure.
fn prepareTofu() i32 {
    if (g_client.scheme != .ipps) return 0;
    ensureTime();
    g_client.now = g_now;
    if (g_test_mode) {
        out("PRINT tls_now=");
        outI64(g_client.now);
        out("\n");
    }
    var sha: [32]u8 = undefined;
    var na: i64 = 0;
    if (!ipp_client.probePeer(&g_client, &sha, &na)) {
        emit("tofu=probe-failed");
        return 3;
    }
    if (known.find(&g_known, g_client.host, g_client.port)) |idx| {
        const k = &g_known.entries[idx];
        var same = true;
        var i: usize = 0;
        while (i < 32) : (i += 1) {
            if (k.sha256[i] != sha[i]) {
                same = false;
                break;
            }
        }
        if (!same) {
            g_tofu = .changed;
            emitTofu(g_tofu);
            return 1;
        }
        ipp_client.setExpectedPin(&g_client, k.sha256[0..]);
        var expired = false;
        if (k.not_after != 0 and g_now > k.not_after) expired = true;
        if (na != 0 and g_now > na) expired = true;
        if (expired) {
            k.not_after = na;
            _ = known.save(&g_known, KNOWN_PATH);
            g_tofu = .expired;
            emitTofu(g_tofu);
            return 0;
        }
        g_tofu = .pinned;
        emitTofu(g_tofu);
        return 0;
    }
    _ = known.add(&g_known, g_client.host, g_client.port, sha[0..], g_now, na);
    _ = known.save(&g_known, KNOWN_PATH);
    ipp_client.setExpectedPin(&g_client, sha[0..]);
    g_tofu = .first;
    emitTofu(g_tofu);
    return 0;
}

fn recordRequestId(id: u32) void {
    if (g_request_id_count < g_request_ids.len) {
        g_request_ids[g_request_id_count] = id;
        g_request_id_count += 1;
    }
}

fn flushRequestIds() void {
    if (!g_test_mode) return;
    if (g_request_id_count == 0) return;
    out("PRINT request_ids=");
    var i: usize = 0;
    while (i < g_request_id_count) : (i += 1) {
        if (i != 0) out(",");
        outU32(g_request_ids[i]);
    }
    out("\n");
    g_request_id_count = 0;
}

// ---------------------------------------------------------------------------
// Operations
// ---------------------------------------------------------------------------

fn selectedPrinter() ?*const ipp_client.Printer {
    return ipp_client.selectPrinter(g_printers[0..], g_printer_count, g_client.path);
}

fn emitPrinter(p: *const ipp_client.Printer) void {
    out("PRINT printer=");
    out(p.name);
    out(" uri=");
    out(p.uri);
    out(" formats=");
    var i: usize = 0;
    while (i < p.format_count) : (i += 1) {
        if (i != 0) out(",");
        out(p.formats[i]);
    }
    out("\n");
}

fn doList() i32 {
    g_did_command = true;
    if (g_url.len == 0) {
        emit("op=list error=bad-url");
        return 2;
    }
    if (!setupClient(g_url)) return 2;
    const tr = prepareTofu();
    if (tr != 0) return tr;
    if (!ipp_client.listPrinters(&g_client)) {
        if (g_client.tls_mismatch) {
            emit("tofu=request-mismatch");
            return 1;
        }
        out("PRINT op=list error=transport\n");
        out("PRINT last_http=");
        outU32(g_client.last_http);
        out(" last_ipp=");
        outU32(g_client.last_ipp);
        out(" diag=");
        outU32(g_client.diag);
        out("\n");
        if (g_client.last_http == 401) emit("http=401");
        return 3;
    }
    recordRequestId(g_client.last_request_id);
    g_printer_count = ipp_client.collectPrinters(&g_client, g_printers[0..]);
    out("PRINT op=list printers=");
    outU32(@intCast(u32, g_printer_count));
    out("\n");
    var i: usize = 0;
    while (i < g_printer_count) : (i += 1) emitPrinter(&g_printers[i]);
    flushRequestIds();
    return 0;
}

fn doAttrs() i32 {
    g_did_command = true;
    if (g_printer_uri.len == 0) {
        emit("op=attrs error=bad-args");
        return 2;
    }
    if (!setupClient(g_printer_uri)) return 2;
    const tr = prepareTofu();
    if (tr != 0) return tr;
    if (!ipp_client.getPrinterAttrs(&g_client, g_printer_uri)) {
        if (g_client.tls_mismatch) {
            emit("tofu=request-mismatch");
            return 1;
        }
        out("PRINT op=attrs error=transport\n");
        return 3;
    }
    recordRequestId(g_client.last_request_id);
    g_printer_count = ipp_client.collectPrinters(&g_client, g_printers[0..]);
    const p = selectedPrinter() orelse {
        emit("op=attrs error=no-printer");
        return 3;
    };
    out("PRINT op=attrs status=");
    outU32(g_client.last_ipp);
    out(" request_id=");
    outU32(g_client.last_request_seen);
    out("\n");
    emitPrinter(p);
    flushRequestIds();
    return 0;
}

const Prepared = struct {
    kind: u8, // 0 postscript, 1 png, 2 jpeg, 3 pwg
    fmt: []const u8,
    doc: []const u8,
};

fn chooseImageFormat(p: *const ipp_client.Printer, kind: Kind) u8 {
    // JPEG pass-through is only valid when the source bytes are JPEG. PNG/PNM
    // have no JPEG encoder here, so a JPEG-only printer is unsupported.
    if (kind == .jpeg and ipp_client.hasFormat(p, "image/jpeg")) return 2;
    if (ipp_client.hasFormat(p, "image/png")) return 1;
    if (ipp_client.hasFormat(p, "image/pwg-raster")) return 3;
    return 255;
}

fn onlyPostscript(p: *const ipp_client.Printer) bool {
    return ipp_client.hasFormat(p, "application/postscript") and
        !ipp_client.hasFormat(p, "image/png") and
        !ipp_client.hasFormat(p, "image/jpeg") and
        !ipp_client.hasFormat(p, "image/pwg-raster");
}

fn prepareDocument(src: []const u8, kind: Kind, p: *const ipp_client.Printer,
    prepared: *Prepared) i32
{
    if (kind == .text) {
        if (!ipp_client.hasFormat(p, "application/postscript")) {
            emit("unsupported=text-no-postscript");
            return 4;
        }
        const n = format.renderTextPs(src, g_ps_buf[0..]) orelse {
            emit("unsupported=postscript-too-large");
            return 4;
        };
        prepared.* = Prepared{ .kind = 0, .fmt = "application/postscript", .doc = g_ps_buf[0..n] };
        return 0;
    }
    if (!format.isImage(kind)) {
        emit("unsupported=file-type");
        return 4;
    }
    g_img_arena = arena_mod.init(g_img_arena_buf[0..]);
    g_img_scratch = arena_mod.init(g_img_scratch_buf[0..]);
    const img = format.decodeImage(src, &g_img_arena, &g_img_scratch, IMAGE_MAX_PIXELS) orelse {
        if (kind == .png) emit("reject=truncated") else emit("reject=image");
        return 4;
    };
    const choice = chooseImageFormat(p, kind);
    if (choice == 255) {
        if (onlyPostscript(p)) emit("unsupported=image-ps-only") else emit("unsupported=image-format");
        return 4;
    }
    if (choice == 1) {
        const n = format.encodePng(img, g_out_buf[0..]) orelse {
            emit("unsupported=png-too-large");
            return 4;
        };
        prepared.* = Prepared{ .kind = 1, .fmt = "image/png", .doc = g_out_buf[0..n] };
        return 0;
    }
    if (choice == 2) {
        prepared.* = Prepared{ .kind = 2, .fmt = "image/jpeg", .doc = src };
        return 0;
    }
    const n = format.pwgEncode(img, &g_img_arena, &g_img_scratch, g_out_buf[0..]) orelse {
        emit("unsupported=pwg-too-large");
        return 4;
    };
    prepared.* = Prepared{ .kind = 3, .fmt = "image/pwg-raster", .doc = g_out_buf[0..n] };
    return 0;
}

fn jobName(path: []const u8, outbuf: []u8) []const u8 {
    const b = basename(path);
    if (b.len == 0) return "z98print";
    const n = copyInto(outbuf, b);
    return outbuf[0..n];
}

fn copyJobUri() void {
    g_job_uri = "";
    if (ipp_client.findAttr(&g_client, "job-uri")) |v| {
        const n = copyInto(g_job_buf[0..], v);
        g_job_uri = g_job_buf[0..n];
    }
}

fn doPrint(cancel: bool) i32 {
    g_did_command = true;
    if (g_printer_uri.len == 0 or g_file_path.len == 0) {
        emit("op=print error=bad-args");
        return 2;
    }
    var doc_len: usize = 0;
    const rr = readSourceExact(g_file_path, g_doc_buf[0..], &doc_len);
    if (rr == 1 or doc_len == 0) {
        emit("op=print error=file");
        return 2;
    }
    if (rr == 2) {
        emit("reject=file-too-large");
        return 4;
    }
    const kind = format.detect(g_doc_buf[0..doc_len]);
    if (!setupClient(g_printer_uri)) return 2;

    const tr = prepareTofu();
    if (tr != 0) return tr;
    if (!ipp_client.getPrinterAttrs(&g_client, g_printer_uri)) {
        if (g_client.tls_mismatch) {
            emit("tofu=request-mismatch");
            return 1;
        }
        out("PRINT op=print error=attrs\n");
        return 3;
    }
    recordRequestId(g_client.last_request_id);
    g_printer_count = ipp_client.collectPrinters(&g_client, g_printers[0..]);
    const p = selectedPrinter() orelse {
        emit("op=print error=no-printer");
        return 3;
    };

    var prep: Prepared = undefined;
    const prc = prepareDocument(g_doc_buf[0..doc_len], kind, p, &prep);
    if (prc != 0) {
        flushRequestIds();
        return prc;
    }
    g_last_format = prep.fmt;
    const jn = jobName(g_file_path, g_name_buf[0..]);

    if (!ipp_client.validateJob(&g_client, g_printer_uri, prep.fmt, jn)) {
        if (g_client.tls_mismatch) {
            emit("tofu=request-mismatch");
            return 1;
        }
        out("PRINT op=validate error=transport\n");
        flushRequestIds();
        return 3;
    }
    recordRequestId(g_client.last_request_id);
    out("PRINT op=validate status=");
    outU32(g_client.last_ipp);
    out("\n");
    if (g_client.last_ipp > 0x00ff) {
        flushRequestIds();
        return 1;
    }

    if (!ipp_client.beginTestScript(&g_client, g_print_script) and g_test_mode) {
        emit("op=print error=fixture");
        flushRequestIds();
        return 3;
    }
    if (!ipp_client.printJob(&g_client, g_printer_uri, prep.fmt, jn, prep.doc)) {
        if (g_client.tls_mismatch) {
            emit("tofu=request-mismatch");
            return 1;
        }
        out("PRINT op=print error=transport\n");
        if (g_client.last_http == 401) emit("http=401");
        flushRequestIds();
        return 3;
    }
    recordRequestId(g_client.last_request_id);
    copyJobUri();
    out("PRINT op=print status=");
    outU32(g_client.last_ipp);
    out(" format=");
    out(prep.fmt);
    out(" doc_bytes=");
    outU32(@intCast(u32, prep.doc.len));
    out("\n");
    if (g_test_mode and g_client.continue_mode == 1) emit("http_continue=ok");
    if (g_client.last_ipp > 0x00ff) {
        flushRequestIds();
        return 1;
    }

    if (cancel) {
        if (!ipp_client.cancelJob(&g_client, g_job_uri)) {
            if (g_client.tls_mismatch) {
                emit("tofu=request-mismatch");
                return 1;
            }
            emit("op=cancel error=transport");
            flushRequestIds();
            return 3;
        }
        recordRequestId(g_client.last_request_id);
        out("PRINT op=cancel status=");
        outU32(g_client.last_ipp);
        out("\n");
        flushRequestIds();
        return if (g_client.last_ipp <= 0x00ff) 1 else 3;
    }

    var polls: usize = 0;
    while (polls < 4) : (polls += 1) {
        if (!ipp_client.getJobAttrs(&g_client, g_job_uri)) {
            if (g_client.tls_mismatch) {
                emit("tofu=request-mismatch");
                return 1;
            }
            out("PRINT progress error=transport diag=");
            outU32(g_client.diag);
            out(" http=");
            outU32(g_client.last_http);
            out(" ipp=");
            outU32(g_client.last_ipp);
            out("\n");
            flushRequestIds();
            return 3;
        }
        recordRequestId(g_client.last_request_id);
        out("PRINT progress job_state=");
        outU32(g_client.job_state);
        out("\n");
        if (g_client.job_state == 9) {
            flushRequestIds();
            return 0;
        }
        if (g_client.job_state == 7 or g_client.job_state == 8) {
            flushRequestIds();
            return 1;
        }
    }
    flushRequestIds();
    return 0;
}

fn doContinueTimeout() i32 {
    g_did_command = true;
    if (!setupClient(if (g_url.len > 0) g_url else "ipp://print.test/printers/office")) return 2;
    if (ipp_client.selftestContinueTimeout(&g_client)) {
        emit("http_continue=timeout");
        return 0;
    }
    emit("http_continue=timeout-failed");
    return 3;
}

fn doTrailing() i32 {
    g_did_command = true;
    const n = readWhole("image.png", g_doc_buf[0..]);
    if (n == 0 or n + 4 > g_doc_buf.len) return 4;
    g_doc_buf[n] = 'J';
    g_doc_buf[n + 1] = 'U';
    g_doc_buf[n + 2] = 'N';
    g_doc_buf[n + 3] = 'K';
    g_img_arena = arena_mod.init(g_img_arena_buf[0..]);
    g_img_scratch = arena_mod.init(g_img_scratch_buf[0..]);
    const img = format.decodeImage(g_doc_buf[0 .. n + 4], &g_img_arena, &g_img_scratch, IMAGE_MAX_PIXELS);
    if (img != null) {
        emit("trailing=ignored");
        return 0;
    }
    emit("trailing=reject");
    return 4;
}

fn doUnauthorized() i32 {
    g_did_command = true;
    if (!setupClient(if (g_printer_uri.len > 0) g_printer_uri else "ipp://print.test/printers/office")) return 2;
    if (!ipp_client.beginTestScript(&g_client, "401.bin")) return 3;
    _ = ipp_client.printJob(&g_client, g_printer_uri, "application/postscript", "unauthorized", "");
    if (g_client.last_http == 401) {
        emit("http=401");
        return 3;
    }
    emit("http=401-missing");
    return 3;
}

fn doRequestPinMismatch() i32 {
    g_did_command = true;
    const url: []const u8 = if (g_printer_uri.len > 0) g_printer_uri else "ipps://print.test:631/printers/office";
    if (!setupClient(url)) return 2;
    const tr = prepareTofu();
    if (tr != 0) return tr;
    var wrong: [32]u8 = undefined;
    var i: usize = 0;
    while (i < 32) : (i += 1) wrong[i] = 0xaa;
    ipp_client.setExpectedPin(&g_client, wrong[0..]);
    if (!ipp_client.getPrinterAttrs(&g_client, g_printer_uri)) {
        if (g_client.tls_mismatch) {
            emit("tofu=request-mismatch");
            return 1;
        }
        emit("tofu=request-mismatch-missing");
        return 3;
    }
    emit("tofu=request-mismatch-missing");
    return 3;
}

fn doProgressFailure() i32 {
    g_print_script = "printfail.bin";
    const rc = doPrint(false);
    g_print_script = "print.bin";
    return rc;
}

fn doBufferCheck() i32 {
    g_did_command = true;
    const need: usize = @intCast(usize, IMAGE_MAX_PIXELS) * 4;
    if (g_img_arena_buf.len < need or IMAGE_MAX_PIXELS > std_image.max_pixels) {
        emit("buffers=fail");
        return 3;
    }
    out("PRINT buffers=ok max_pixels=");
    outU32(@intCast(u32, IMAGE_MAX_PIXELS));
    out(" arena=");
    outU32(@intCast(u32, g_img_arena_buf.len));
    out("\n");
    return 0;
}

fn runCommand(cmd: u16) i32 {
    if (cmd == 1) return doList();
    if (cmd == 2) return doAttrs();
    if (cmd == 3) return doPrint(false);
    if (cmd == 4) return doPrint(false);
    if (cmd == 5) return doPrint(true);
    if (cmd == 6) return doContinueTimeout();
    if (cmd == 7) return doTrailing();
    if (cmd == 8) return doPrint(false);
    if (cmd == 9) return doUnauthorized();
    if (cmd == 10) return doRequestPinMismatch();
    if (cmd == 11) return doProgressFailure();
    if (cmd == 12) return doBufferCheck();
    return 0;
}

// ---------------------------------------------------------------------------
// UI
// ---------------------------------------------------------------------------

fn itemCount(ctx: *void) u32 {
    _ = ctx;
    return @intCast(u32, g_printer_count);
}

fn itemRender(ctx: *void, index: u32, cells: []std_ui.Cell) u32 {
    _ = ctx;
    var j: usize = 0;
    while (j < cells.len) : (j += 1) {
        cells[j] = std_ui.Cell{
            .ch = ' ',
            .fg = @intCast(u8, @enumToInt(std_ui.ThemeToken.text)),
            .bg = @intCast(u8, @enumToInt(std_ui.ThemeToken.panel)),
            .attr = 0,
        };
    }
    if (index >= g_printer_count) return @intCast(u32, cells.len);
    const p = &g_printers[index];
    var i: usize = 0;
    while (i < p.name.len and i < cells.len) : (i += 1) cells[i].ch = p.name[i];
    if (i + 2 < cells.len) {
        cells[i].ch = ' ';
        i += 1;
        cells[i].ch = ' ';
        i += 1;
        var k: usize = 0;
        while (k < p.uri.len and i < cells.len) : (k += 1) {
            cells[i].ch = p.uri[k];
            i += 1;
        }
    }
    return @intCast(u32, cells.len);
}

fn setStatusText(text: []const u8) void {
    g_status_len = copyInto(g_status_buf[0..], text);
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id == W_STATUS) g_ui.widgets[i].text = g_status_buf[0..g_status_len];
    }
}

fn extractEdit(id: u16, outbuf: []u8) []const u8 {
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id != id) continue;
        const w = &g_ui.widgets[i];
        const st = &g_ui.states[i];
        var p: usize = 0;
        var k: i32 = 0;
        while (k < st.gap_start) : (k += 1) {
            if (p < outbuf.len) {
                outbuf[p] = w.edit_buf[@intCast(usize, k)];
                p += 1;
            }
        }
        k = st.gap_start;
        while (k < st.text_len) : (k += 1) {
            const off = st.gap_end + (k - st.gap_start);
            if (p < outbuf.len) {
                outbuf[p] = w.edit_buf[@intCast(usize, off)];
                p += 1;
            }
        }
        return outbuf[0..p];
    }
    return outbuf[0..0];
}

fn setFocus(id: u16) void {
    g_ui.focus = id;
    var i: usize = 0;
    while (i < std_ui.MAX_WIDGETS) : (i += 1) g_ui.states[i].focused = false;
    i = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id == id and (g_ui.widgets[i].flags & 1) != 0) {
            g_ui.states[i].focused = true;
        }
    }
}

fn layoutAndDraw(now_ms: u32) void {
    std_ui.uiLayout(&g_ui);
    _ = std_ui.uiDraw(&g_ui, now_ms);
}

fn onPrint(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    var ubuf: [FILE_MAX]u8 = undefined;
    const u = extractEdit(W_FILE, ubuf[0..]);
    if (u.len == 0) {
        setStatusText("file required");
        return true;
    }
    const n = copyInto(g_file_buf[0..], u);
    g_file_path = g_file_buf[0..n];
    if (g_printer_uri.len == 0) {
        setStatusText("printer required");
        return true;
    }
    const rc = doPrint(false);
    if (rc == 0) setStatusText("completed") else if (rc == 1) setStatusText("cancelled") else if (rc == 4) setStatusText("unsupported") else setStatusText("error");
    return true;
}

fn onCancel(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    g_exit = 1;
    setStatusText("cancelled");
    return true;
}

fn onFile(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    return false;
}

fn noEvent(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    return false;
}

fn buildWidgets() void {
    var widgets: [5]std_ui.Widget = undefined;
    var i: usize = 0;
    while (i < 5) : (i += 1) {
        widgets[i] = std_ui.Widget{
            .id = 0,
            .parent = 0,
            .kind = .panel,
            .dock = .none,
            .want_w = 0,
            .want_h = 0,
            .x = 0,
            .y = 0,
            .w = 0,
            .h = 0,
            .flags = 0,
            .text = "",
            .edit_buf = g_file_buf[0..0],
            .edit_cap = 0,
            .items = &g_items,
            .on_event = noEvent,
            .app = @ptrCast(*void, &g_items),
        };
    }
    widgets[0] = std_ui.Widget{
        .id = W_LIST,
        .parent = 0,
        .kind = .list,
        .dock = .fill,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 1,
        .text = "",
        .edit_buf = g_file_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[1] = std_ui.Widget{
        .id = W_FILE,
        .parent = 0,
        .kind = .edit,
        .dock = .bottom,
        .want_w = 0,
        .want_h = 1,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 1,
        .text = "",
        .edit_buf = g_file_buf[0..],
        .edit_cap = FILE_MAX,
        .items = &g_items,
        .on_event = onFile,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[2] = std_ui.Widget{
        .id = W_STATUS,
        .parent = 0,
        .kind = .label,
        .dock = .bottom,
        .want_w = 0,
        .want_h = 1,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 0,
        .text = g_status_buf[0..0],
        .edit_buf = g_file_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[3] = std_ui.Widget{
        .id = W_PRINT,
        .parent = 0,
        .kind = .button,
        .dock = .bottom,
        .want_w = 0,
        .want_h = 1,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 1,
        .text = "Print",
        .edit_buf = g_file_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = onPrint,
        .app = @ptrCast(*void, &g_items),
    };
    widgets[4] = std_ui.Widget{
        .id = W_CANCEL,
        .parent = 0,
        .kind = .button,
        .dock = .bottom,
        .want_w = 0,
        .want_h = 1,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = 1,
        .text = "Cancel",
        .edit_buf = g_file_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = onCancel,
        .app = @ptrCast(*void, &g_items),
    };
    std_ui.uiInit(&g_ui, ui_gfx.backend(&g_adapter), &g_arena, widgets[0..]);
    setFocus(W_LIST);
}

// ---------------------------------------------------------------------------
// Event replay
// ---------------------------------------------------------------------------

fn kindFromName(s: []const u8, dst: *std_ui.UiEventKind) bool {
    if (eq(s, "key")) dst.* = .key else if (eq(s, "char")) dst.* = .char else if (eq(s, "mouse_down")) dst.* = .mouse_down else if (eq(s, "mouse_up")) dst.* = .mouse_up else if (eq(s, "mouse_move")) dst.* = .mouse_move else if (eq(s, "wheel")) dst.* = .wheel else if (eq(s, "focus_in")) dst.* = .focus_in else if (eq(s, "focus_out")) dst.* = .focus_out else if (eq(s, "resize")) dst.* = .resize else if (eq(s, "close")) dst.* = .close else if (eq(s, "command")) dst.* = .command else if (eq(s, "timer")) dst.* = .timer else return false;
    return true;
}

fn parseEvent(line: []const u8, ev: *std_ui.UiEvent) bool {
    var toks: [14][]const u8 = undefined;
    var n: usize = 0;
    var p: usize = 0;
    while (p < line.len and n < 14) {
        while (p < line.len and (line[p] == ' ' or line[p] == '\t')) : (p += 1) {}
        const s = p;
        while (p < line.len and line[p] != ' ' and line[p] != '\t') : (p += 1) {}
        if (s == p) break;
        toks[n] = line[s..p];
        n += 1;
    }
    if (n < 14) return false;
    if (!kindFromName(toks[0], &ev.kind)) return false;
    const target = parse.parseUint(toks[1]) orelse return false;
    const chv = parse.parseUint(toks[2]) orelse return false;
    const code = parse.parseUint(toks[3]) orelse return false;
    const mods = parse.parseUint(toks[4]) orelse return false;
    const x = parse.parseInt(toks[5]) orelse return false;
    const y = parse.parseInt(toks[6]) orelse return false;
    const button = parse.parseUint(toks[7]) orelse return false;
    const clicks = parse.parseUint(toks[8]) orelse return false;
    const wheel = parse.parseInt(toks[9]) orelse return false;
    const cmd = parse.parseUint(toks[10]) orelse return false;
    const now_ms = parse.parseUint(toks[11]) orelse return false;
    const cols = parse.parseUint(toks[12]) orelse return false;
    const rows = parse.parseUint(toks[13]) orelse return false;
    ev.target = @intCast(u16, target);
    ev.ch = @intCast(u8, chv);
    ev.code = @intCast(u16, code);
    ev.mods = @intCast(u8, mods);
    ev.x = x;
    ev.y = y;
    ev.button = @intCast(u8, button);
    ev.clicks = @intCast(u8, clicks);
    ev.wheel = wheel;
    ev.cmd = @intCast(u16, cmd);
    ev.now_ms = now_ms;
    ev.cols = cols;
    ev.rows = rows;
    return true;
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
        if (!parseEvent(line, &ev)) continue;
        if (ev.kind == .command) {
            const rc = runCommand(ev.cmd);
            if (rc != 0) g_exit = rc;
            layoutAndDraw(ev.now_ms);
            continue;
        }
        if (ev.kind == .resize) {
            _ = std_ui.uiHandle(&g_ui, &ev);
            layoutAndDraw(ev.now_ms);
            continue;
        }
        _ = std_ui.uiHandle(&g_ui, &ev);
        layoutAndDraw(ev.now_ms);
    }
}

fn dumpScreen() void {
    if (!g_test_mode) return;
    var buf: [SCREEN_MAX]u8 = undefined;
    const n = std_ui.uiDumpCells(&g_ui, buf[0..]);
    const fd = std.io.fileOpen(SCREEN_PATH, true) orelse return;
    std.io.fileWrite(fd, buf[0..n]);
    std.io.fileClose(fd);
}

fn mapGfxEvent(raw: *const gfx.Event, now_ms: u32) std_ui.UiEvent {
    var ev = std_ui.UiEvent{
        .kind = .timer,
        .target = 0,
        .ch = 0,
        .code = 0,
        .mods = 0,
        .x = 0,
        .y = 0,
        .button = 0,
        .clicks = 1,
        .wheel = 0,
        .cols = 100,
        .rows = 40,
        .cmd = 0,
        .now_ms = now_ms,
    };
    ev.ch = raw.ch;
    ev.code = raw.code;
    ev.mods = raw.mods;
    ev.x = @intCast(i32, raw.x);
    ev.y = @intCast(i32, raw.y);
    ev.button = raw.button;
    ev.wheel = raw.wheel;
    ev.cols = raw.cols;
    ev.rows = raw.rows;
    if (raw.kind == .key_down) {
        if (raw.ch >= 32 and raw.ch <= 126) ev.kind = .char else ev.kind = .key;
    } else if (raw.kind == .mouse_down) ev.kind = .mouse_down else if (raw.kind == .mouse_up) ev.kind = .mouse_up else if (raw.kind == .mouse_move) ev.kind = .mouse_move else if (raw.kind == .wheel) ev.kind = .wheel else if (raw.kind == .resize) ev.kind = .resize else if (raw.kind == .close) ev.kind = .close else if (raw.kind == .focus_gained) ev.kind = .focus_in else if (raw.kind == .focus_lost) ev.kind = .focus_out;
    return ev;
}

fn runInteractive() void {
    g_url = "";
    if (g_printer_uri.len > 0) {
        g_url = g_printer_uri;
    }
    if (g_url.len > 0) {
        if (setupClient(g_url)) {
            _ = prepareTofu();
            if (ipp_client.listPrinters(&g_client)) {
                g_printer_count = ipp_client.collectPrinters(&g_client, g_printers[0..]);
            }
        }
    }
    setStatusText("select printer and file");
    layoutAndDraw(0);
    while (true) {
        var raw: gfx.Event = undefined;
        if (!gfx.gfxPollEvent(g_gfx, &raw)) {
            if (!gfx.gfxWaitEvent(g_gfx, 100)) {
                layoutAndDraw(time.ticksMs());
                continue;
            }
            if (!gfx.gfxPollEvent(g_gfx, &raw)) continue;
        }
        if (raw.kind == .close) break;
        const now_ms = time.ticksMs();
        var ev = mapGfxEvent(&raw, now_ms);
        _ = std_ui.uiHandle(&g_ui, &ev);
        layoutAndDraw(now_ms);
        if (g_exit != 0) break;
    }
}

fn autoCli() i32 {
    if (g_printer_uri.len > 0 and g_file_path.len > 0) return doPrint(false);
    if (g_printer_uri.len > 0) return doAttrs();
    if (g_url.len > 0) return doList();
    return 0;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    g_arena = arena_mod.init(g_arena_buf[0..]);
    ipp_client.emptyStore();
    known.init(&g_known);
    known.load(&g_known, KNOWN_PATH);

    var events_path: []const u8 = "";
    var want_list = false;
    var want_attrs = false;
    var have_printer = false;
    var have_file = false;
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
            g_printer_uri = os.argv(i);
            have_printer = true;
        } else if (eq(a, "--file")) {
            i += 1;
            if (i >= os.argc()) {
                out("z98print: --file needs a value\n");
                os.exit(2);
            }
            g_file_path = os.argv(i);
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
            if (g_url.len != 0) {
                out("z98print: bad arg\n");
                os.exit(2);
            }
            g_url = a;
        }
    }
    if (have_file and !have_printer) {
        out("z98print: --file needs --printer\n");
        os.exit(2);
    }
    if (want_list and g_url.len == 0) g_url = g_printer_uri;
    if (want_attrs and !have_printer and g_url.len > 0) g_printer_uri = g_url;
    if (want_list and g_url.len == 0) {
        out("usage: z98print --list <ipp-url>\n");
        os.exit(2);
    }

    if (g_test_mode) {
        g_events_len = readWhole(events_path, g_events_buf[0..]);
        g_gfx = gfx.gfxOpenMemory(100, 40) catch {
            out("z98print: gfx open failed\n");
            os.exit(3);
        };
    } else if (want_list or want_attrs or have_printer or have_file) {
        const final = if (want_list) doList() else if (want_attrs) doAttrs() else autoCli();
        os.exit(final);
    } else {
        g_gfx = gfx.gfxOpen("z98print", 100, 40) catch {
            out("z98print: gfx open failed\n");
            os.exit(3);
        };
    }

    ui_gfx.init(&g_adapter, g_gfx);
    buildWidgets();
    setStatusText("ready");
    layoutAndDraw(0);

    if (g_test_mode) {
        replayEvents();
        if (!g_did_command) {
            const rc = autoCli();
            if (rc != 0) g_exit = rc;
        }
        layoutAndDraw(1000);
        dumpScreen();
        out("PRINT final exit=");
        outI64(g_exit);
        out("\n");
    } else {
        runInteractive();
    }
    gfx.gfxClose(g_gfx);
    os.exit(g_exit);
}
