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
const ui_replay = @import("../common/ui_replay.zig");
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
const FMT_MAX: usize = 48;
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

const W_URL: u16 = 1;
const W_HINT: u16 = 2;
const W_LIST: u16 = 3;
const W_OPTS: u16 = 4;
const W_FILE: u16 = 5;
const W_PROGRESS: u16 = 6;
const W_STATUS: u16 = 7;
const W_REFRESH: u16 = 8;
const W_PRINT: u16 = 9;
const W_CANCEL: u16 = 10;
const W_ACTIONBAR: u16 = 11;
const W_MODAL: u16 = 20;
const W_MODAL_TITLE: u16 = 21;
const W_MODAL_HOST: u16 = 22;
const W_MODAL_FP: u16 = 23;
const W_MODAL_DATES: u16 = 24;
const W_MODAL_OK: u16 = 25;
const W_MODAL_NO: u16 = 26;

const TofuState = enum(u8) { none, first, pinned, changed, expired };
const ModalState = enum(u8) { none, first, expired, changed };
const PendingAction = enum(u8) { none, list, print };
const PrintPhase = enum(u8) { idle, attrs, validate, submit, poll, done, failed, cancelled };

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
var g_job_buf: [JOB_MAX]u8 = undefined;
var g_name_buf: [NAME_MAX]u8 = undefined;

var g_arena: arena_mod.Arena = undefined;
var g_img_arena: arena_mod.Arena = undefined;
var g_img_scratch: arena_mod.Arena = undefined;
var g_ui: std_ui.Ui = undefined;
var g_gfx: *gfx.Gfx = undefined;
var g_adapter: ui_gfx.Adapter = undefined;
var g_settings: ui_gfx.Settings = undefined;
var g_known: known.Store = undefined;
var g_client: ipp_client.Client = undefined;
var g_printers: [ipp_client.MAX_PRINTERS]ipp_client.Printer = undefined;
var g_printer_name_store: [ipp_client.MAX_PRINTERS][NAME_MAX]u8 = undefined;
var g_printer_uri_store: [ipp_client.MAX_PRINTERS][URL_MAX]u8 = undefined;
var g_printer_fmt_store: [ipp_client.MAX_PRINTERS][ipp_client.MAX_FORMATS][FMT_MAX]u8 = undefined;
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
var g_did_ui: bool = false;
var g_url_edit_buf: [URL_MAX]u8 = undefined;
var g_file_edit_buf: [FILE_MAX]u8 = undefined;
var g_url_resolved: [URL_MAX]u8 = undefined;
var g_file_resolved: [FILE_MAX]u8 = undefined;
var g_selected: usize = 0;
var g_opt_vals: [ipp_client.MAX_FORMATS + 1][]const u8 = undefined;
var g_opt_count: usize = 0;
var g_pref_format: []const u8 = "";
var g_modal: ModalState = .none;
var g_pending_action: PendingAction = .none;
var g_pending_sha: [32]u8 = undefined;
var g_pending_na: i64 = 0;
var g_modal_title_buf: [128]u8 = undefined;
var g_modal_title_len: usize = 0;
var g_modal_host_buf: [160]u8 = undefined;
var g_modal_host_len: usize = 0;
var g_modal_fp_buf: [96]u8 = undefined;
var g_modal_fp_len: usize = 0;
var g_modal_dates_buf: [128]u8 = undefined;
var g_modal_dates_len: usize = 0;
var g_phase: PrintPhase = .idle;
var g_poll_count: usize = 0;
var g_progress_pct: u32 = 0;
var g_progress_buf: [96]u8 = undefined;
var g_progress_len: usize = 0;
var g_doc_kind: Kind = .text;
var g_doc_len: usize = 0;
var g_prep: Prepared = undefined;

const Kind = format.Kind;

var g_items = std_ui.ItemSource{
    .ctx = @ptrCast(*void, &g_printers),
    .count = itemCount,
    .render = itemRender,
};

var g_opt_items = std_ui.ItemSource{
    .ctx = @ptrCast(*void, &g_opt_vals),
    .count = optCount,
    .render = optRender,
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
    // A picker format override wins over the automatic negotiation order.
    if (g_pref_format.len != 0) {
        if (eq(g_pref_format, "application/postscript")) return 254;
        if (eq(g_pref_format, "image/jpeg")) {
            if (kind == .jpeg and ipp_client.hasFormat(p, "image/jpeg")) return 2;
            return 255;
        }
        if (eq(g_pref_format, "image/png")) {
            if (ipp_client.hasFormat(p, "image/png")) return 1;
            return 255;
        }
        if (eq(g_pref_format, "image/pwg-raster")) {
            if (ipp_client.hasFormat(p, "image/pwg-raster")) return 3;
            return 255;
        }
        return 255;
    }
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
        if (g_pref_format.len != 0 and !eq(g_pref_format, "application/postscript")) {
            emit("unsupported=text-no-postscript");
            return 4;
        }
        if (!ipp_client.hasFormat(p, "application/postscript")) {
            emit("unsupported=text-no-postscript");
            return 4;
        }
        var limited = false;
        const n = format.renderTextPs(src, g_ps_buf[0..], &limited) orelse {
            emit("unsupported=postscript-too-large");
            return 4;
        };
        if (limited) {
            emit("reject=text-too-many-lines");
            return 4;
        }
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
    if (choice == 254) {
        emit("unsupported=image-ps-only");
        return 4;
    }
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
    out("PRINT progress error=timeout\n");
    flushRequestIds();
    return 1;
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

// Printer slices returned by collectPrinters point into the reusable IPP
// response buffer. The picker keeps the list alive across later requests, so
// copy each string into app-owned storage before issuing anything else.
fn stabilizePrinters(count: usize) void {
    var i: usize = 0;
    while (i < count and i < g_printers.len) : (i += 1) {
        const p = &g_printers[i];
        var n = copyInto(g_printer_name_store[i][0..], p.name);
        p.name = g_printer_name_store[i][0..n];
        n = copyInto(g_printer_uri_store[i][0..], p.uri);
        p.uri = g_printer_uri_store[i][0..n];
        var j: usize = 0;
        while (j < p.format_count and j < ipp_client.MAX_FORMATS) : (j += 1) {
            n = copyInto(g_printer_fmt_store[i][j][0..], p.formats[j]);
            p.formats[j] = g_printer_fmt_store[i][j][0..n];
        }
    }
}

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

fn optCount(ctx: *void) u32 {
    _ = ctx;
    return @intCast(u32, g_opt_count);
}

fn optRender(ctx: *void, index: u32, cells: []std_ui.Cell) u32 {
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
    if (index >= g_opt_count) return @intCast(u32, cells.len);
    const s = g_opt_vals[index];
    var i: usize = 0;
    while (i < s.len and i < cells.len) : (i += 1) cells[i].ch = s[i];
    return @intCast(u32, cells.len);
}

fn findWidget(id: u16) ?*std_ui.Widget {
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id == id) return &g_ui.widgets[i];
    }
    return null;
}

fn setWidgetText(id: u16, text: []const u8) void {
    const w = findWidget(id) orelse return;
    w.text = text;
}

fn setWidgetRect(id: u16, x: i32, y: i32, w: i32, h: i32) void {
    const v = findWidget(id) orelse return;
    v.x = x;
    v.y = y;
    v.w = w;
    v.h = h;
}

fn setWidgetFlags(id: u16, flags: u32) void {
    const w = findWidget(id) orelse return;
    w.flags = flags;
}

fn setSelIndex(id: u16, index: i32) void {
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id == id) {
            g_ui.states[i].sel_index = index;
            return;
        }
    }
}

fn setStatusText(text: []const u8) void {
    g_status_len = copyInto(g_status_buf[0..], text);
    setWidgetText(W_STATUS, g_status_buf[0..g_status_len]);
}

fn setProgress(pct: u32, label: []const u8) void {
    g_progress_pct = pct;
    var p: usize = 0;
    p += copyInto(g_progress_buf[p..], "progress [");
    var filled: u32 = pct * 20 / 100;
    if (filled > 20) filled = 20;
    var i: u32 = 0;
    while (i < 20) : (i += 1) {
        g_progress_buf[p] = if (i < filled) '#' else '-';
        p += 1;
    }
    p += copyInto(g_progress_buf[p..], "] ");
    var tmp: [8]u8 = undefined;
    p += copyInto(g_progress_buf[p..], parse.utoa(tmp[0..], pct));
    p += copyInto(g_progress_buf[p..], "% ");
    p += copyInto(g_progress_buf[p..], label);
    g_progress_len = p;
    setWidgetText(W_PROGRESS, g_progress_buf[0..g_progress_len]);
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

fn modalName() []const u8 {
    if (g_modal == .first) return "first";
    if (g_modal == .expired) return "expired";
    if (g_modal == .changed) return "changed";
    return "none";
}

fn phaseName() []const u8 {
    if (g_phase == .attrs) return "attrs";
    if (g_phase == .validate) return "validate";
    if (g_phase == .submit) return "submit";
    if (g_phase == .poll) return "poll";
    if (g_phase == .done) return "done";
    if (g_phase == .failed) return "failed";
    if (g_phase == .cancelled) return "cancelled";
    return "idle";
}

fn themeName(t: gfx.Theme) []const u8 {
    if (t == .white) return "white";
    if (t == .dark) return "dark";
    return "solarized";
}

fn setModalField(id: u16, buf: []u8, out_len: *usize, text: []const u8) void {
    out_len.* = copyInto(buf, text);
    setWidgetText(id, buf[0..out_len.*]);
}

fn setModalTitle(text: []const u8) void {
    g_modal_title_len = copyInto(g_modal_title_buf[0..], text);
    setWidgetText(W_MODAL_TITLE, g_modal_title_buf[0..g_modal_title_len]);
}

fn openModal(kind: ModalState, title: []const u8, allow_continue: bool) void {
    g_modal = kind;
    setModalTitle(title);
    g_ui.modal_count = 1;
    g_ui.modals[0] = W_MODAL;
    setWidgetFlags(W_MODAL_OK, if (allow_continue) 1 | 8 else 0);
    setWidgetFlags(W_MODAL_NO, 1);
    setFocus(if (allow_continue) W_MODAL_OK else W_MODAL_NO);
}

fn hexByte(c: u8) u8 {
    if (c < 10) return c + '0';
    return c - 10 + 'a';
}

fn openTofuModal(kind: ModalState, host: []const u8, port: u16, sha: []const u8,
    first_seen: i64, not_after: i64, allow_continue: bool, title: []const u8) void
{
    openModal(kind, title, allow_continue);
    var b: [160]u8 = undefined;
    var tmp: [24]u8 = undefined;
    var p: usize = 0;
    p += copyInto(b[p..], "host=");
    p += copyInto(b[p..], host);
    p += copyInto(b[p..], " port=");
    p += copyInto(b[p..], parse.utoa(tmp[0..], port));
    setModalField(W_MODAL_HOST, g_modal_host_buf[0..], &g_modal_host_len, b[0..p]);

    p = 0;
    p += copyInto(b[p..], "sha256=");
    var i: usize = 0;
    while (i < 32) : (i += 1) {
        b[p] = hexByte(sha[i] >> 4);
        b[p + 1] = hexByte(sha[i] & 15);
        p += 2;
    }
    setModalField(W_MODAL_FP, g_modal_fp_buf[0..], &g_modal_fp_len, b[0..p]);

    p = 0;
    p += copyInto(b[p..], "first_seen=");
    p += copyInto(b[p..], parse.itoa64(tmp[0..], first_seen));
    p += copyInto(b[p..], " not_after=");
    p += copyInto(b[p..], parse.itoa64(tmp[0..], not_after));
    setModalField(W_MODAL_DATES, g_modal_dates_buf[0..], &g_modal_dates_len, b[0..p]);
}

fn closeModal() void {
    g_ui.modal_count = 0;
    g_ui.modals[0] = 0;
    g_modal = .none;
    setWidgetRect(W_MODAL, 0, 0, 0, 0);
    setWidgetRect(W_MODAL_TITLE, 0, 0, 0, 0);
    setWidgetRect(W_MODAL_HOST, 0, 0, 0, 0);
    setWidgetRect(W_MODAL_FP, 0, 0, 0, 0);
    setWidgetRect(W_MODAL_DATES, 0, 0, 0, 0);
    setWidgetRect(W_MODAL_OK, 0, 0, 0, 0);
    setWidgetRect(W_MODAL_NO, 0, 0, 0, 0);
    setFocus(W_LIST);
}

fn emitUiModal() void {
    if (!g_test_mode) return;
    out("PRINT ui=tofu modal=");
    out(modalName());
    out(" known=");
    outU32(@intCast(u32, g_known.count));
    out("\n");
}

fn classifyTofuUi() u8 {
    if (g_client.scheme != .ipps) {
        g_tofu = .none;
        return 0;
    }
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
    var i: usize = 0;
    if (known.find(&g_known, g_client.host, g_client.port)) |idx| {
        const k = &g_known.entries[idx];
        var same = true;
        i = 0;
        while (i < 32) : (i += 1) {
            if (k.sha256[i] != sha[i]) {
                same = false;
                break;
            }
        }
        if (!same) {
            g_tofu = .changed;
            g_pending_action = .none;
            g_pending_sha = sha;
            g_pending_na = na;
            openTofuModal(.changed, g_client.host, g_client.port, sha[0..],
                k.first_seen, k.not_after, false,
                "CHANGED certificate: hard block. Pin not updated.");
            emitTofu(g_tofu);
            emitUiModal();
            return 1;
        }
        var expired = false;
        if (k.not_after != 0 and g_now > k.not_after) expired = true;
        if (na != 0 and g_now > na) expired = true;
        if (expired) {
            g_tofu = .expired;
            g_pending_sha = sha;
            g_pending_na = na;
            openTofuModal(.expired, g_client.host, g_client.port, sha[0..],
                k.first_seen, if (k.not_after != 0) k.not_after else na, true,
                "Certificate expired. Continue explicitly?");
            emitTofu(g_tofu);
            emitUiModal();
            return 2;
        }
        ipp_client.setExpectedPin(&g_client, k.sha256[0..]);
        g_tofu = .pinned;
        emitTofu(g_tofu);
        return 0;
    }
    g_tofu = .first;
    g_pending_sha = sha;
    g_pending_na = na;
    openTofuModal(.first, g_client.host, g_client.port, sha[0..], g_now, na, true,
        "New TLS certificate. Accept and pin this host?");
    emitTofu(g_tofu);
    emitUiModal();
    return 2;
}

fn rejectPending() void {
    if (g_modal == .none) return;
    g_pending_action = .none;
    closeModal();
    setStatusText("certificate not accepted");
    setProgress(0, "cancelled");
    out("PRINT ui=tofu accepted=0 known=");
    outU32(@intCast(u32, g_known.count));
    out("\n");
}

fn acceptPending() void {
    if (g_modal != .first and g_modal != .expired) return;
    const was = g_modal;
    if (was == .first) {
        _ = known.add(&g_known, g_client.host, g_client.port, g_pending_sha[0..], g_now, g_pending_na);
        _ = known.save(&g_known, KNOWN_PATH);
    } else {
        if (known.find(&g_known, g_client.host, g_client.port)) |idx| {
            g_known.entries[idx].not_after = g_pending_na;
            _ = known.save(&g_known, KNOWN_PATH);
        }
    }
    ipp_client.setExpectedPin(&g_client, g_pending_sha[0..]);
    const action = g_pending_action;
    g_pending_action = .none;
    closeModal();
    out("PRINT ui=tofu accepted=1 mode=");
    out(if (was == .first) "first" else "expired");
    out(" known=");
    outU32(@intCast(u32, g_known.count));
    out("\n");
    if (action == .list) {
        uiListNow();
    } else if (action == .print) {
        beginPrintStages();
    }
}

fn modalDismissed() void {
    if (g_modal == .none) return;
    if (g_ui.modal_count != 0) return;
    g_pending_action = .none;
    closeModal();
    setStatusText("certificate not accepted");
    setProgress(0, "cancelled");
    out("PRINT ui=tofu accepted=0 known=");
    outU32(@intCast(u32, g_known.count));
    out("\n");
}

fn emitOptions() void {
    if (!g_test_mode) return;
    out("PRINT ui=options count=");
    outU32(@intCast(u32, g_opt_count));
    out(" selected=");
    out(if (g_pref_format.len == 0) "auto" else g_pref_format);
    out(" formats=");
    var i: usize = 1;
    while (i < g_opt_count) : (i += 1) {
        if (i != 1) out(",");
        out(g_opt_vals[i]);
    }
    out("\n");
}

fn rebuildOptions() void {
    g_opt_count = 0;
    g_opt_vals[0] = "Auto (best)";
    g_opt_count = 1;
    if (g_selected < g_printer_count) {
        const p = &g_printers[g_selected];
        var i: usize = 0;
        while (i < p.format_count and g_opt_count < g_opt_vals.len) : (i += 1) {
            g_opt_vals[g_opt_count] = p.formats[i];
            g_opt_count += 1;
        }
    }
    g_pref_format = "";
    setSelIndex(W_OPTS, 0);
    emitOptions();
}

fn selectPrinterIndex(index: usize) void {
    if (index >= g_printer_count) return;
    g_selected = index;
    const p = &g_printers[index];
    const n = copyInto(g_printer_buf[0..], p.uri);
    g_printer_uri = g_printer_buf[0..n];
    rebuildOptions();
    setSelIndex(W_LIST, @intCast(i32, index));
    setStatusText("printer selected");
    out("PRINT ui=select printer=");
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

fn selectOptionIndex(index: usize) void {
    if (index >= g_opt_count) return;
    setSelIndex(W_OPTS, @intCast(i32, index));
    g_pref_format = if (index == 0) "" else g_opt_vals[index];
    setStatusText(if (g_pref_format.len == 0) "format auto" else "format selected");
    out("PRINT ui=option format=");
    out(if (g_pref_format.len == 0) "auto" else g_pref_format);
    out("\n");
}

fn uiListNow() void {
    if (!ipp_client.listPrinters(&g_client)) {
        if (g_client.tls_mismatch) {
            out("PRINT tofu=request-mismatch\n");
            setStatusText("TLS pin mismatch: hard block");
        } else {
            out("PRINT ui=list error=transport\n");
            setStatusText("list failed: transport");
        }
        setProgress(0, "error");
        return;
    }
    g_printer_count = ipp_client.collectPrinters(&g_client, g_printers[0..]);
    stabilizePrinters(g_printer_count);
    var sel: usize = 0;
    const want = basename(g_client.path);
    if (want.len > 0) {
        var i: usize = 0;
        while (i < g_printer_count) : (i += 1) {
            if (eq(g_printers[i].name, want) or eq(basename(g_printers[i].uri), want)) {
                sel = i;
                break;
            }
        }
    }
    selectPrinterIndex(sel);
    setProgress(0, "ready");
    setStatusText("printers listed");
    out("PRINT ui=list printers=");
    outU32(@intCast(u32, g_printer_count));
    out("\n");
}

fn startList() void {
    g_did_ui = true;
    var ubuf: [URL_MAX]u8 = undefined;
    const u = extractEdit(W_URL, ubuf[0..]);
    if (u.len == 0) {
        setStatusText("URL required");
        out("PRINT ui=error reason=url-required\n");
        return;
    }
    const un = copyInto(g_url_resolved[0..], u);
    g_url = g_url_resolved[0..un];
    if (!setupClient(g_url)) {
        setStatusText("bad URL (use ipp:// or ipps://)");
        out("PRINT ui=error reason=bad-url\n");
        return;
    }
    const tr = classifyTofuUi();
    if (tr == 0) {
        uiListNow();
    } else if (tr == 1) {
        setStatusText("TLS pin mismatch: hard block");
        setProgress(0, "blocked");
    } else if (tr == 3) {
        setStatusText("TLS probe failed");
        setProgress(0, "error");
    } else {
        g_pending_action = .list;
        setStatusText("confirm TLS certificate");
        setProgress(0, "TLS");
    }
}

fn beginPrintStages() void {
    g_phase = .attrs;
    g_poll_count = 0;
    setProgress(5, "preparing");
    setStatusText("preparing");
    out("PRINT ui=print start file=");
    out(g_file_path);
    out("\n");
}

fn startPrint() void {
    g_did_ui = true;
    var ubuf: [FILE_MAX]u8 = undefined;
    const u = extractEdit(W_FILE, ubuf[0..]);
    if (u.len == 0) {
        setStatusText("file required");
        out("PRINT ui=error reason=file-required\n");
        return;
    }
    const fn_ = copyInto(g_file_resolved[0..], u);
    g_file_path = g_file_resolved[0..fn_];
    if (g_printer_uri.len == 0) {
        setStatusText("printer required");
        out("PRINT ui=error reason=printer-required\n");
        return;
    }
    var doc_len: usize = 0;
    const rr = readSourceExact(g_file_path, g_doc_buf[0..], &doc_len);
    if (rr == 1 or doc_len == 0) {
        setStatusText("file read failed");
        out("PRINT ui=error reason=file\n");
        return;
    }
    if (rr == 2) {
        setStatusText("file too large");
        setProgress(0, "unsupported");
        out("PRINT reject=file-too-large\n");
        return;
    }
    g_doc_len = doc_len;
    g_doc_kind = format.detect(g_doc_buf[0..doc_len]);
    if (!setupClient(g_printer_uri)) {
        setStatusText("bad printer URL");
        out("PRINT ui=error reason=printer-url\n");
        return;
    }
    const tr = classifyTofuUi();
    if (tr == 0) {
        beginPrintStages();
    } else if (tr == 1) {
        setStatusText("TLS pin mismatch: hard block");
        setProgress(0, "blocked");
    } else if (tr == 3) {
        setStatusText("TLS probe failed");
        setProgress(0, "error");
    } else {
        g_pending_action = .print;
        setStatusText("confirm TLS certificate");
        setProgress(0, "TLS");
    }
}

fn failStage(what: []const u8) void {
    _ = what;
    if (g_client.tls_mismatch) {
        out("PRINT tofu=request-mismatch\n");
        setStatusText("TLS pin mismatch: hard block");
    } else {
        out("PRINT ui=print error=transport\n");
        out("PRINT last_http=");
        outU32(g_client.last_http);
        out(" last_ipp=");
        outU32(g_client.last_ipp);
        out(" diag=");
        outU32(g_client.diag);
        out("\n");
        setStatusText("transport error");
    }
    g_phase = .failed;
    setProgress(0, "error");
}

fn tickAttrs() void {
    if (!ipp_client.getPrinterAttrs(&g_client, g_printer_uri)) {
        failStage("attrs");
        return;
    }
    recordRequestId(g_client.last_request_id);
    // Keep the picker's printer list intact; Get-Printer-Attributes may return
    // only the requested printer. The list already carries the advertised
    // formats used for negotiation.
    const p: *const ipp_client.Printer = if (g_selected < g_printer_count)
        &g_printers[g_selected]
    else
        (selectedPrinter() orelse {
            setStatusText("no printer");
            g_phase = .failed;
            setProgress(0, "error");
            return;
        });
    var prep: Prepared = undefined;
    const prc = prepareDocument(g_doc_buf[0..g_doc_len], g_doc_kind, p, &prep);
    if (prc != 0) {
        g_phase = .failed;
        setStatusText("unsupported format");
        setProgress(0, "unsupported");
        out("PRINT ui=print error=unsupported\n");
        return;
    }
    g_prep = prep;
    g_last_format = prep.fmt;
    g_phase = .validate;
    setProgress(15, "validating");
    setStatusText("validating");
}

fn tickValidate() void {
    const jn = jobName(g_file_path, g_name_buf[0..]);
    if (!ipp_client.validateJob(&g_client, g_printer_uri, g_prep.fmt, jn)) {
        failStage("validate");
        return;
    }
    recordRequestId(g_client.last_request_id);
    out("PRINT ui=validate status=");
    outU32(g_client.last_ipp);
    out("\n");
    if (g_client.last_ipp > 0x00ff) {
        g_phase = .failed;
        setStatusText("validate rejected");
        setProgress(0, "error");
        return;
    }
    g_phase = .submit;
    setProgress(30, "submitting");
    setStatusText("submitting");
}

fn tickSubmit() void {
    const jn = jobName(g_file_path, g_name_buf[0..]);
    if (!ipp_client.beginTestScript(&g_client, g_print_script) and g_test_mode) {
        setStatusText("fixture missing");
        g_phase = .failed;
        setProgress(0, "error");
        return;
    }
    if (!ipp_client.printJob(&g_client, g_printer_uri, g_prep.fmt, jn, g_prep.doc)) {
        failStage("print");
        return;
    }
    recordRequestId(g_client.last_request_id);
    copyJobUri();
    out("PRINT ui=print status=");
    outU32(g_client.last_ipp);
    out(" format=");
    out(g_prep.fmt);
    out(" doc_bytes=");
    outU32(@intCast(u32, g_prep.doc.len));
    out("\n");
    if (g_client.last_ipp > 0x00ff) {
        g_phase = .failed;
        setStatusText("print rejected");
        setProgress(0, "error");
        return;
    }
    g_phase = .poll;
    g_poll_count = 0;
    setProgress(40, "printing");
    setStatusText("printing");
}

fn tickPoll() void {
    if (g_job_uri.len == 0) {
        setStatusText("no job");
        g_phase = .failed;
        setProgress(0, "error");
        return;
    }
    if (!ipp_client.getJobAttrs(&g_client, g_job_uri)) {
        failStage("progress");
        return;
    }
    recordRequestId(g_client.last_request_id);
    g_poll_count += 1;
    const st = g_client.job_state;
    if (st == 9) {
        g_phase = .done;
        setProgress(100, "completed");
        setStatusText("completed");
        out("PRINT ui=progress job_state=9 pct=100\n");
        return;
    }
    if (st == 7 or st == 8) {
        g_phase = .done;
        setProgress(100, "cancelled");
        setStatusText("job cancelled");
        out("PRINT ui=progress job_state=");
        outU32(st);
        out(" pct=100\n");
        return;
    }
    var pct: u32 = 40 + @intCast(u32, g_poll_count) * 20;
    if (pct > 90) pct = 90;
    setProgress(pct, "printing");
    out("PRINT ui=progress job_state=");
    outU32(st);
    out(" pct=");
    outU32(pct);
    out("\n");
    if (g_poll_count >= 4) {
        g_phase = .failed;
        setStatusText("incomplete");
        setProgress(pct, "incomplete");
        out("PRINT ui=progress error=timeout\n");
    }
}

fn uiTick(now_ms: u32) void {
    _ = now_ms;
    if (g_phase == .attrs) {
        tickAttrs();
    } else if (g_phase == .validate) {
        tickValidate();
    } else if (g_phase == .submit) {
        tickSubmit();
    } else if (g_phase == .poll) {
        tickPoll();
    }
}

fn cancelPrint() void {
    g_did_ui = true;
    if (g_modal != .none) {
        rejectPending();
        return;
    }
    if ((g_phase == .poll or g_phase == .submit) and g_job_uri.len > 0) {
        if (!ipp_client.cancelJob(&g_client, g_job_uri)) {
            failStage("cancel");
            return;
        }
        recordRequestId(g_client.last_request_id);
        out("PRINT ui=cancel status=");
        outU32(g_client.last_ipp);
        out(" job=");
        out(g_job_uri);
        out("\n");
        if (g_client.last_ipp <= 0x00ff) {
            g_phase = .done;
            setProgress(100, "cancelled");
            setStatusText("cancelled");
        } else {
            g_phase = .failed;
            setProgress(0, "cancel failed");
            setStatusText("cancel failed");
        }
        return;
    }
    if (g_phase == .attrs or g_phase == .validate or g_phase == .submit) {
        g_phase = .cancelled;
        setProgress(0, "cancelled");
        setStatusText("cancelled");
        out("PRINT ui=cancel pending=1\n");
        return;
    }
    setStatusText("nothing to cancel");
    out("PRINT ui=cancel pending=0\n");
}

fn layoutAndDraw(now_ms: u32) void {
    std_ui.uiLayout(&g_ui);
    placeActions();
    placeModal();
    _ = ui_gfx.drawFrame(&g_adapter, &g_ui, now_ms);
}

fn placeActions() void {
    const bar = findWidget(W_ACTIONBAR) orelse return;
    setWidgetRect(W_REFRESH, bar.x + 1, bar.y, 10, 1);
    setWidgetRect(W_PRINT, bar.x + 12, bar.y, 10, 1);
    setWidgetRect(W_CANCEL, bar.x + 23, bar.y, 10, 1);
}

fn placeModal() void {
    if (g_ui.modal_count == 0) return;
    const cols: i32 = @intCast(i32, g_ui.cols);
    const rows: i32 = @intCast(i32, g_ui.rows);
    var w: i32 = 78;
    if (w > cols - 4) w = cols - 4;
    if (w < 20) w = 20;
    const h: i32 = 9;
    const x = (cols - w) / 2;
    const y = (rows - h) / 2;
    setWidgetRect(W_MODAL, x, y, w, h);
    setWidgetRect(W_MODAL_TITLE, x + 2, y + 1, w - 4, 1);
    setWidgetRect(W_MODAL_HOST, x + 2, y + 2, w - 4, 1);
    setWidgetRect(W_MODAL_FP, x + 2, y + 3, w - 4, 1);
    setWidgetRect(W_MODAL_DATES, x + 2, y + 4, w - 4, 1);
    setWidgetRect(W_MODAL_OK, x + 2, y + 6, 12, 1);
    setWidgetRect(W_MODAL_NO, x + 16, y + 6, 10, 1);
}

fn onUrl(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    if (ev.kind == .key and ev.code == std_ui.KEY_ENTER) {
        startList();
        return true;
    }
    return false;
}

fn onRefresh(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    if (ev.kind == .mouse_up or (ev.kind == .key and ev.code == std_ui.KEY_ENTER)) {
        startList();
        return true;
    }
    return false;
}

fn onPrint(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    if (ev.kind == .mouse_up or (ev.kind == .key and ev.code == std_ui.KEY_ENTER)) {
        startPrint();
        return true;
    }
    return false;
}

fn onCancel(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    if (ev.kind == .mouse_up or (ev.kind == .key and ev.code == std_ui.KEY_ENTER)) {
        cancelPrint();
        return true;
    }
    return false;
}

fn onFile(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    if (ev.kind == .key and ev.code == std_ui.KEY_ENTER) {
        startPrint();
        return true;
    }
    return false;
}

fn onList(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    const select = ev.kind == .mouse_down or (ev.kind == .key and ev.code == std_ui.KEY_ENTER);
    if (!select) return false;
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id != W_LIST) continue;
        const s = g_ui.states[i].sel_index;
        if (s < 0) return true;
        selectPrinterIndex(@intCast(usize, s));
        return true;
    }
    return false;
}

fn onOptions(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    const select = ev.kind == .mouse_down or (ev.kind == .key and ev.code == std_ui.KEY_ENTER);
    if (!select) return false;
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        if (g_ui.widgets[i].id != W_OPTS) continue;
        const s = g_ui.states[i].sel_index;
        if (s < 0) return true;
        selectOptionIndex(@intCast(usize, s));
        return true;
    }
    return false;
}

fn onModalOk(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    // Consent is explicit: Enter or a test-only command. A stray character or
    // pointer event delivered to the focused button must never persist a pin.
    const explicit = ev.kind == .command or
        (ev.kind == .key and ev.code == std_ui.KEY_ENTER);
    if (!explicit) return true;
    if (g_modal == .changed) {
        setStatusText("TLS pin mismatch: hard block");
        out("PRINT ui=tofu accept-blocked\n");
        return true;
    }
    acceptPending();
    return true;
}

fn onModalNo(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    const explicit = ev.kind == .command or
        (ev.kind == .key and ev.code == std_ui.KEY_ESC);
    if (!explicit) return true;
    rejectPending();
    return true;
}

fn noEvent(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    return false;
}

fn seedEditBuffer(dst: []u8, src: []const u8) void {
    const n = copyInto(dst, src);
    if (n < dst.len) dst[n] = 0;
}

fn blankWidget() std_ui.Widget {
    return std_ui.Widget{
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
        .edit_buf = g_file_edit_buf[0..0],
        .edit_cap = 0,
        .items = &g_items,
        .on_event = noEvent,
        .app = @ptrCast(*void, &g_items),
    };
}

fn buildWidgets() void {
    seedEditBuffer(g_url_edit_buf[0..], if (g_printer_uri.len != 0) g_printer_uri else g_url);
    seedEditBuffer(g_file_edit_buf[0..], g_file_path);

    var widgets: [18]std_ui.Widget = undefined;
    var i: usize = 0;
    while (i < 18) : (i += 1) widgets[i] = blankWidget();

    widgets[0] = blankWidget();
    widgets[0].id = W_URL;
    widgets[0].kind = .edit;
    widgets[0].dock = .top;
    widgets[0].want_h = 1;
    widgets[0].flags = 1;
    widgets[0].edit_buf = g_url_edit_buf[0..];
    widgets[0].edit_cap = URL_MAX;
    widgets[0].on_event = onUrl;

    widgets[1] = blankWidget();
    widgets[1].id = W_HINT;
    widgets[1].kind = .label;
    widgets[1].dock = .top;
    widgets[1].want_h = 1;
    widgets[1].text = "Enter=connect  Tab=focus  select printer and format";

    widgets[2] = blankWidget();
    widgets[2].id = W_LIST;
    widgets[2].kind = .list;
    widgets[2].dock = .fill;
    widgets[2].flags = 1;
    widgets[2].items = &g_items;
    widgets[2].on_event = onList;

    widgets[3] = blankWidget();
    widgets[3].id = W_OPTS;
    widgets[3].kind = .list;
    widgets[3].dock = .right;
    widgets[3].want_w = 28;
    widgets[3].flags = 1;
    widgets[3].items = &g_opt_items;
    widgets[3].on_event = onOptions;

    widgets[4] = blankWidget();
    widgets[4].id = W_REFRESH;
    widgets[4].kind = .button;
    widgets[4].flags = 1;
    widgets[4].text = "List";
    widgets[4].on_event = onRefresh;

    widgets[5] = blankWidget();
    widgets[5].id = W_PRINT;
    widgets[5].kind = .button;
    widgets[5].flags = 1;
    widgets[5].text = "Print";
    widgets[5].on_event = onPrint;

    widgets[6] = blankWidget();
    widgets[6].id = W_CANCEL;
    widgets[6].kind = .button;
    widgets[6].flags = 1;
    widgets[6].text = "Cancel";
    widgets[6].on_event = onCancel;

    widgets[7] = blankWidget();
    widgets[7].id = W_ACTIONBAR;
    widgets[7].kind = .label;
    widgets[7].dock = .bottom;
    widgets[7].want_h = 1;

    widgets[8] = blankWidget();
    widgets[8].id = W_STATUS;
    widgets[8].kind = .label;
    widgets[8].dock = .bottom;
    widgets[8].want_h = 1;
    widgets[8].text = g_status_buf[0..0];

    widgets[9] = blankWidget();
    widgets[9].id = W_PROGRESS;
    widgets[9].kind = .label;
    widgets[9].dock = .bottom;
    widgets[9].want_h = 1;
    widgets[9].text = g_progress_buf[0..0];

    widgets[10] = blankWidget();
    widgets[10].id = W_FILE;
    widgets[10].kind = .edit;
    widgets[10].dock = .bottom;
    widgets[10].want_h = 1;
    widgets[10].flags = 1;
    widgets[10].edit_buf = g_file_edit_buf[0..];
    widgets[10].edit_cap = FILE_MAX;
    widgets[10].on_event = onFile;

    widgets[11] = blankWidget();
    widgets[11].id = W_MODAL;
    widgets[11].kind = .panel;

    widgets[12] = blankWidget();
    widgets[12].id = W_MODAL_TITLE;
    widgets[12].parent = W_MODAL;
    widgets[12].kind = .label;
    widgets[12].text = g_modal_title_buf[0..0];

    widgets[13] = blankWidget();
    widgets[13].id = W_MODAL_HOST;
    widgets[13].parent = W_MODAL;
    widgets[13].kind = .label;
    widgets[13].text = g_modal_host_buf[0..0];

    widgets[14] = blankWidget();
    widgets[14].id = W_MODAL_FP;
    widgets[14].parent = W_MODAL;
    widgets[14].kind = .label;
    widgets[14].text = g_modal_fp_buf[0..0];

    widgets[15] = blankWidget();
    widgets[15].id = W_MODAL_DATES;
    widgets[15].parent = W_MODAL;
    widgets[15].kind = .label;
    widgets[15].text = g_modal_dates_buf[0..0];

    widgets[16] = blankWidget();
    widgets[16].id = W_MODAL_OK;
    widgets[16].parent = W_MODAL;
    widgets[16].kind = .button;
    widgets[16].flags = 1;
    widgets[16].text = "Accept";
    widgets[16].on_event = onModalOk;

    widgets[17] = blankWidget();
    widgets[17].id = W_MODAL_NO;
    widgets[17].parent = W_MODAL;
    widgets[17].kind = .button;
    widgets[17].flags = 1;
    widgets[17].text = "Cancel";
    widgets[17].on_event = onModalNo;

    std_ui.uiInit(&g_ui, ui_gfx.backend(&g_adapter), &g_arena, widgets[0..]);
    setFocus(W_URL);
}


// ---------------------------------------------------------------------------
// Event replay
// ---------------------------------------------------------------------------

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
            uiTick(ev.now_ms);
            layoutAndDraw(ev.now_ms);
            continue;
        }
        if (ev.kind == .command and ev.target == 0) {
            const rc = runCommand(ev.cmd);
            if (rc != 0) g_exit = rc;
            layoutAndDraw(ev.now_ms);
            continue;
        }
        if (ev.kind == .resize) {
            const geom = ui_gfx.fitGrid(g_gfx, ev.cols, ev.rows);
            ev.cols = geom.cols;
            ev.rows = geom.rows;
            _ = std_ui.uiHandle(&g_ui, &ev);
            layoutAndDraw(ev.now_ms);
            continue;
        }
        _ = std_ui.uiHandle(&g_ui, &ev);
        modalDismissed();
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

fn emitUiFinal() void {
    if (!g_test_mode) return;
    out("PRINT ui_final phase=");
    out(phaseName());
    out(" modal=");
    out(modalName());
    out(" known=");
    outU32(@intCast(u32, g_known.count));
    out(" selected=");
    outU32(@intCast(u32, g_selected));
    out(" printer=");
    out(g_printer_uri);
    out(" progress=");
    outU32(g_progress_pct);
    out(" format=");
    out(g_last_format);
    out(" theme=");
    out(themeName(ui_gfx.getTheme(&g_adapter)));
    out("\n");
    out("PRINT ui_modal_host=");
    out(g_modal_host_buf[0..g_modal_host_len]);
    out("\nPRINT ui_modal_fp=");
    out(g_modal_fp_buf[0..g_modal_fp_len]);
    out("\nPRINT ui_modal_dates=");
    out(g_modal_dates_buf[0..g_modal_dates_len]);
    out("\n");
}

fn gridChanged(before_cols: u16, before_rows: u16) void {
    if (g_test_mode) return;
    if (g_ui.cols == before_cols and g_ui.rows == before_rows) return;
    g_settings.cols = g_ui.cols;
    g_settings.rows = g_ui.rows;
    _ = ui_gfx.saveSettings(ui_gfx.SETTINGS_PATH, &g_settings);
}

fn runInteractive() void {
    g_url = "";
    if (g_printer_uri.len > 0) {
        g_url = g_printer_uri;
    }
    if (g_url.len > 0) {
        startList();
    } else {
        setStatusText("enter URL, select printer and file");
    }
    layoutAndDraw(0);
    while (true) {
        var raw: gfx.Event = undefined;
        if (!gfx.gfxPollEvent(g_gfx, &raw)) {
            if (!gfx.gfxWaitEvent(g_gfx, 100)) {
                uiTick(time.ticksMs());
                layoutAndDraw(time.ticksMs());
                continue;
            }
            if (!gfx.gfxPollEvent(g_gfx, &raw)) continue;
        }
        if (raw.kind == .close) break;
        const now_ms = time.ticksMs();
        const before_cols = g_ui.cols;
        const before_rows = g_ui.rows;
        var ev = ui_replay.mapGfxEvent(&raw, now_ms);
        if (raw.kind == .resize) {
            const geom = ui_gfx.fitGrid(g_gfx, raw.cols, raw.rows);
            ev.cols = geom.cols;
            ev.rows = geom.rows;
        }
        _ = std_ui.uiHandle(&g_ui, &ev);
        modalDismissed();
        if (raw.kind == .resize) gridChanged(before_cols, before_rows);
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
        g_settings = ui_gfx.defaultSettings();
        g_events_len = readWhole(events_path, g_events_buf[0..]);
        g_gfx = gfx.gfxOpenMemory(100, 40) catch {
            out("z98print: gfx open failed\n");
            os.exit(3);
        };
    } else if (want_list or want_attrs or have_printer or have_file) {
        const final = if (want_list) doList() else if (want_attrs) doAttrs() else autoCli();
        os.exit(final);
    } else {
        _ = ui_gfx.loadSettings(ui_gfx.SETTINGS_PATH, &g_settings);
        const geom = ui_gfx.startupGrid(g_settings.cols, g_settings.rows);
        g_settings.cols = @intCast(u16, geom.cols);
        g_settings.rows = @intCast(u16, geom.rows);
        g_gfx = gfx.gfxOpen("z98print", geom.cols, geom.rows) catch {
            out("z98print: gfx open failed\n");
            os.exit(3);
        };
    }

    ui_gfx.init(&g_adapter, g_gfx);
    if (!g_test_mode) {
        const fit = ui_gfx.startupGeom(g_gfx, g_settings.cols, g_settings.rows);
        g_settings.cols = @intCast(u16, fit.cols);
        g_settings.rows = @intCast(u16, fit.rows);
        _ = gfx.gfxSetClientSize(g_gfx, fit.cols * fit.cw, fit.rows * fit.ch);
    }
    buildWidgets();
    _ = ui_gfx.applySettings(&g_adapter, &g_ui, &g_settings);
    setStatusText("ready");
    layoutAndDraw(0);

    if (g_test_mode) {
        replayEvents();
        if (!g_did_command and !g_did_ui) {
            const rc = autoCli();
            if (rc != 0) g_exit = rc;
        }
        layoutAndDraw(1000);
        dumpScreen();
        emitUiFinal();
        out("PRINT final exit=");
        outI64(g_exit);
        out("\n");
    } else {
        runInteractive();
    }
    gfx.gfxClose(g_gfx);
    os.exit(g_exit);
}
