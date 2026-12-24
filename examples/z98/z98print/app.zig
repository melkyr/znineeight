// app.zig — z98print production app/session/UI module.
//
// Owns the CLI operations, TOFU pin policy/modals, document preparation
// orchestration, picker state, event handling, and rendering. Shared by
// production main.zig and tests/z98print_harness.zig. Transport selection and
// peer identity come from the caller-owned ipp_client.TransportProvider seam;
// time and observation hooks are production extension points with no test
// flags or mode branches in this module.

const std = @import("std");
const gfx = @import("std_gfx.zig");
const ui_gfx = @import("../common/ui_gfx.zig");
const ui_replay = @import("../common/ui_replay.zig");
const std_ui = @import("std_ui.zig");
const std_ui_keys = @import("std_ui_keys.zig");
const arena_mod = @import("std_arena.zig");
const time = @import("std_time.zig");
const time_sync = @import("std_time_sync.zig");
const parse = @import("std_parse.zig");
const known = @import("../common/tofu_pins.zig");
const ipp_client = @import("ipp_client.zig");
const format = @import("format.zig");
const file_read = @import("../common/file_read.zig");

const ARENA_SIZE: usize = 16777216;
pub const IMG_ARENA_SIZE: usize = 4194304;
const IMG_SCRATCH_SIZE: usize = 1048576;
const REQ_MAX: usize = 2097152;
const RESP_MAX: usize = 1048576;
const DOC_MAX: usize = 2097152;
const PS_MAX: usize = 2097152;
const OUT_MAX: usize = 4194304;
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
pub const IMAGE_MAX_PIXELS: i32 = 1000000;
const TIME_FLOOR: i64 = 1767225600;
const TIME_SLACK: i64 = 86400;
const TIME_TIMEOUT_MS: u32 = 1500;
const KNOWN_PATH: []const u8 = "known_hosts.ini";
const TIME_STATE_PATH: []const u8 = "time_state.ini";

pub const STAGE_LIST: u8 = 1;
pub const STAGE_ATTRS: u8 = 2;
pub const STAGE_VALIDATE: u8 = 3;
pub const STAGE_SUBMIT: u8 = 4;

pub const Record = struct {
    code: u16,
    a: i64,
    b: i64,
    c: i64,
    s1: []const u8,
    s2: []const u8,
};

pub const Hooks = struct {
    time_now: fn () i64,
    on_record: fn (rec: *const Record) void,
    before_stage: fn (stage: u8) void,
    on_ui_action: fn () void,
};

pub const REC_SCHEME: u16 = 1;
pub const REC_TOFU: u16 = 2;
pub const REC_TOFU_PROBE_FAILED: u16 = 3;
pub const REC_TOFU_REQUEST_MISMATCH: u16 = 4;
pub const REC_REQUEST_ID: u16 = 5;
pub const REC_REQUEST_FLUSH: u16 = 6;
pub const REC_PRINTER: u16 = 7;
pub const REC_OP_LIST_TRANSPORT: u16 = 8;
pub const REC_OP_LIST_OK: u16 = 9;
pub const REC_OP_ATTRS_BADARGS: u16 = 10;
pub const REC_OP_ATTRS_TRANSPORT: u16 = 11;
pub const REC_OP_ATTRS_NO_PRINTER: u16 = 12;
pub const REC_OP_ATTRS_OK: u16 = 13;
pub const REC_UNSUPPORTED: u16 = 14;
pub const REC_REJECT: u16 = 15;
pub const REC_OP_PRINT_BADARGS: u16 = 16;
pub const REC_OP_PRINT_FILE: u16 = 17;
pub const REC_OP_PRINT_ATTRS: u16 = 18;
pub const REC_OP_PRINT_NO_PRINTER: u16 = 19;
pub const REC_OP_VALIDATE_TRANSPORT: u16 = 20;
pub const REC_OP_VALIDATE_STATUS: u16 = 21;
pub const REC_OP_PRINT_TRANSPORT: u16 = 22;
pub const REC_OP_PRINT_STATUS: u16 = 23;
pub const REC_OP_CANCEL_TRANSPORT: u16 = 24;
pub const REC_OP_CANCEL_STATUS: u16 = 25;
pub const REC_PROGRESS_TRANSPORT: u16 = 26;
pub const REC_PROGRESS_JOB_STATE: u16 = 27;
pub const REC_PROGRESS_TIMEOUT: u16 = 28;
pub const REC_UI_TOFU_MODAL: u16 = 29;
pub const REC_UI_TOFU_ACCEPTED0: u16 = 30;
pub const REC_UI_TOFU_ACCEPTED1: u16 = 31;
pub const REC_UI_TOFU_ACCEPT_BLOCKED: u16 = 32;
pub const REC_UI_OPTIONS: u16 = 33;
pub const REC_UI_SELECT_PRINTER: u16 = 34;
pub const REC_UI_OPTION: u16 = 35;
pub const REC_UI_LIST_TRANSPORT: u16 = 36;
pub const REC_UI_LIST_PRINTERS: u16 = 37;
pub const REC_UI_ERROR: u16 = 38;
pub const REC_UI_PRINT_START: u16 = 39;
pub const REC_UI_PRINT_TRANSPORT: u16 = 40;
pub const REC_UI_PRINT_UNSUPPORTED: u16 = 41;
pub const REC_UI_VALIDATE_STATUS: u16 = 42;
pub const REC_UI_PRINT_STATUS: u16 = 43;
pub const REC_UI_PROGRESS: u16 = 44;
pub const REC_UI_PROGRESS_TIMEOUT: u16 = 45;
pub const REC_UI_CANCEL_STATUS: u16 = 46;
pub const REC_UI_CANCEL_PENDING: u16 = 47;
pub const REC_OP_LIST_BADURL: u16 = 48;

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

const W_HELP: u16 = 30;
const W_HELP_TITLE: u16 = 31;
const W_HELP_KEYS1: u16 = 32;
const W_HELP_KEYS2: u16 = 33;
const W_HELP_KEYS3: u16 = 34;
const W_HELP_KEYS4: u16 = 35;
const W_HELP_MODAL: u16 = 36;
const W_HELP_CMDS1: u16 = 37;
const W_HELP_CMDS2: u16 = 38;
const W_HELP_LEG1: u16 = 39;
const W_HELP_LEG2: u16 = 40;
const W_HELP_CLOSE: u16 = 41;

const HELP_TITLE: []const u8 = "z98print help  F1/Esc/Enter close";
const HELP_KEYS1: []const u8 = "Keys: Enter connect/select/print  F1 help  Esc cancel/close";
const HELP_KEYS2: []const u8 = "      Tab/Shift+Tab focus  Up/Down select  Left/Right/Home/End edit";
const HELP_KEYS3: []const u8 = "      Ctrl+A/C/X/V edit  Delete/Backspace  wheel/click list/button";
const HELP_KEYS4: []const u8 = "      Cancel button aborts pending/Cancel-Job  timer drives print";
const HELP_MODAL: []const u8 = "Modal: Enter Accept/Continue  Esc cancel  changed pin hard-blocks";
const HELP_CMDS1: []const u8 = "Commands: z98print --list <url>  --attrs <url>  (ipp:// or ipps://)";
const HELP_CMDS2: []const u8 = "      --printer <url> --file <path>  no-arg picker; no slash commands";
const HELP_LEG1: []const u8 = "Colour legend: surface panel text muted field ok warn status";
const HELP_LEG2: []const u8 = "  alt link accent2 accent3 accent4 select attention bright";

const TofuState = enum(u8) { none, first, pinned, changed, expired };
const ModalState = enum(u8) { none, first, expired, changed };
const PendingAction = enum(u8) { none, list, print };
const PrintPhase = enum(u8) { idle, attrs, validate, submit, poll, done, failed, cancelled };

var g_arena_buf: [ARENA_SIZE]u8 = undefined;
var g_img_arena_buf: [IMG_ARENA_SIZE]u8 = undefined;
var g_img_scratch_buf: [IMG_SCRATCH_SIZE]u8 = undefined;
var g_req_buf: [REQ_MAX]u8 = undefined;
var g_resp_buf: [RESP_MAX]u8 = undefined;
var g_doc_buf: [DOC_MAX]u8 = undefined;
var g_ps_buf: [PS_MAX]u8 = undefined;
var g_out_buf: [OUT_MAX]u8 = undefined;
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
var g_status_len: usize = 0;
var g_printer_uri: []const u8 = "";
var g_file_path: []const u8 = "";
var g_url: []const u8 = "";
var g_now: i64 = 0;
var g_tofu: TofuState = .none;
var g_job_uri: []const u8 = "";
var g_last_format: []const u8 = "none";
var g_provider_state: u8 = 0;
var g_provider_default: ipp_client.TransportProvider = undefined;
var g_provider_ptr: *ipp_client.TransportProvider = undefined;
var g_url_edit_buf: [URL_MAX]u8 = undefined;
var g_file_edit_buf: [FILE_MAX]u8 = undefined;
var g_url_resolved: [URL_MAX]u8 = undefined;
var g_file_resolved: [FILE_MAX]u8 = undefined;
var g_selected: usize = 0;
var g_opt_vals: [ipp_client.MAX_FORMATS + 1][]const u8 = undefined;
var g_opt_count: usize = 0;
var g_pref_format: []const u8 = "";
var g_modal: ModalState = .none;
var g_help_open: bool = false;
var g_help_saved_focus: u16 = 0;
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

fn copyInto(dst: []u8, src: []const u8) usize {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

fn noopRecord(rec: *const Record) void {
    _ = rec;
}

fn noopStage(stage: u8) void {
    _ = stage;
}

fn noopUiAction() void {}

fn liveTimeNow() i64 {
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
    var now = time.wallClockUnix();
    if (now <= 0) now = TIME_FLOOR;
    return now;
}

pub var hooks = Hooks{
    .time_now = liveTimeNow,
    .on_record = noopRecord,
    .before_stage = noopStage,
    .on_ui_action = noopUiAction,
};

fn observe(code: u16, a: i64, b: i64, c: i64, s1: []const u8, s2: []const u8) void {
    const r = Record{ .code = code, .a = a, .b = b, .c = c, .s1 = s1, .s2 = s2 };
    hooks.on_record(&r);
}

fn rec1(code: u16, a: i64, s1: []const u8) void {
    observe(code, a, 0, 0, s1, "");
}

fn rec2(code: u16, a: i64, b: i64, s1: []const u8) void {
    observe(code, a, b, 0, s1, "");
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
    g_now = hooks.time_now();
}

pub fn setupClient(url: []const u8) bool {
    var scheme: ipp_client.Scheme = .ipp;
    var host: []const u8 = "";
    var port: u16 = 631;
    var path: []const u8 = "/";
    if (!ipp_client.parseUrl(url, &scheme, &host, &port, &path)) return false;
    const hn = copyInto(g_host_buf[0..], host);
    const pn = copyInto(g_path_buf[0..], path);
    g_client.arena = &g_arena;
    ipp_client.init(&g_client, &g_arena, scheme, g_host_buf[0..hn], port,
        g_path_buf[0..pn], g_provider_ptr, g_req_buf[0..], g_resp_buf[0..]);
    g_client.now = g_now;
    rec1(REC_SCHEME, 0, if (scheme == .ipps) "ipps" else "ipp");
    return true;
}

fn emitTofu(state: TofuState) void {
    const name: []const u8 = if (state == .first) "first" else if (state == .pinned) "pinned" else if (state == .changed) "CHANGED" else if (state == .expired) "expired" else "none";
    rec1(REC_TOFU, @intCast(i64, g_known.count), name);
}

// Returns 0 = proceed, 1 = hard block, 3 = transport/probe failure.
pub fn prepareTofu() i32 {
    if (g_client.scheme != .ipps) return 0;
    ensureTime();
    g_client.now = g_now;
    var sha: [32]u8 = undefined;
    var na: i64 = 0;
    if (!ipp_client.probePeer(&g_client, &sha, &na)) {
        rec1(REC_TOFU_PROBE_FAILED, 0, "");
        return 3;
    }
    if (known.find(&g_known, g_client.host, g_client.port)) |idx| {
        const k = &g_known.entries[idx];
        const same = known.shaEquals(k, sha[0..]);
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
            _ = known.save(&g_known, KNOWN_PATH, "# z98print known_hosts v1\n");
            g_tofu = .expired;
            emitTofu(g_tofu);
            return 0;
        }
        g_tofu = .pinned;
        emitTofu(g_tofu);
        return 0;
    }
    _ = known.add(&g_known, g_client.host, g_client.port, sha[0..], g_now, na);
    _ = known.save(&g_known, KNOWN_PATH, "# z98print known_hosts v1\n");
    ipp_client.setExpectedPin(&g_client, sha[0..]);
    g_tofu = .first;
    emitTofu(g_tofu);
    return 0;
}

fn recordRequestId(id: u32) void {
    rec1(REC_REQUEST_ID, @intCast(i64, id), "");
}

fn flushRequestIds() void {
    rec1(REC_REQUEST_FLUSH, 0, "");
}

// ---------------------------------------------------------------------------
// Operations
// ---------------------------------------------------------------------------

fn selectedPrinter() ?*const ipp_client.Printer {
    return ipp_client.selectPrinter(g_printers[0..], g_printer_count, g_client.path);
}

fn printerIndexOf(p: *const ipp_client.Printer) usize {
    var i: usize = 0;
    while (i < g_printer_count) : (i += 1) {
        if (&g_printers[i] == p) return i;
    }
    return 0;
}

fn emitPrinter(p: *const ipp_client.Printer) void {
    rec1(REC_PRINTER, @intCast(i64, printerIndexOf(p)), "");
}

pub fn doList() i32 {
    if (g_url.len == 0) {
        rec1(REC_OP_LIST_BADURL, 0, "");
        return 2;
    }
    if (!setupClient(g_url)) return 2;
    const tr = prepareTofu();
    if (tr != 0) return tr;
    hooks.before_stage(STAGE_LIST);
    if (!ipp_client.listPrinters(&g_client)) {
        if (g_client.tls_mismatch) {
            rec1(REC_TOFU_REQUEST_MISMATCH, 0, "");
            return 1;
        }
        observe(REC_OP_LIST_TRANSPORT, @intCast(i64, g_client.last_http),
            @intCast(i64, g_client.last_ipp), @intCast(i64, g_client.diag), "", "");
        return 3;
    }
    recordRequestId(g_client.last_request_id);
    g_printer_count = ipp_client.collectPrinters(&g_client, g_printers[0..]);
    rec1(REC_OP_LIST_OK, @intCast(i64, g_printer_count), "");
    var i: usize = 0;
    while (i < g_printer_count) : (i += 1) emitPrinter(&g_printers[i]);
    flushRequestIds();
    return 0;
}

pub fn doAttrs() i32 {
    if (g_printer_uri.len == 0) {
        rec1(REC_OP_ATTRS_BADARGS, 0, "");
        return 2;
    }
    if (!setupClient(g_printer_uri)) return 2;
    const tr = prepareTofu();
    if (tr != 0) return tr;
    hooks.before_stage(STAGE_ATTRS);
    if (!ipp_client.getPrinterAttrs(&g_client, g_printer_uri)) {
        if (g_client.tls_mismatch) {
            rec1(REC_TOFU_REQUEST_MISMATCH, 0, "");
            return 1;
        }
        rec1(REC_OP_ATTRS_TRANSPORT, 0, "");
        return 3;
    }
    recordRequestId(g_client.last_request_id);
    g_printer_count = ipp_client.collectPrinters(&g_client, g_printers[0..]);
    const p = selectedPrinter() orelse {
        rec1(REC_OP_ATTRS_NO_PRINTER, 0, "");
        return 3;
    };
    rec2(REC_OP_ATTRS_OK, @intCast(i64, g_client.last_ipp), @intCast(i64, g_client.last_request_seen), "");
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
            rec1(REC_UNSUPPORTED, 0, "text-no-postscript");
            return 4;
        }
        if (!ipp_client.hasFormat(p, "application/postscript")) {
            rec1(REC_UNSUPPORTED, 0, "text-no-postscript");
            return 4;
        }
        var limited = false;
        const n = format.renderTextPs(src, g_ps_buf[0..], &limited) orelse {
            rec1(REC_UNSUPPORTED, 0, "postscript-too-large");
            return 4;
        };
        if (limited) {
            rec1(REC_REJECT, 0, "text-too-many-lines");
            return 4;
        }
        prepared.* = Prepared{ .kind = 0, .fmt = "application/postscript", .doc = g_ps_buf[0..n] };
        return 0;
    }
    if (!format.isImage(kind)) {
        rec1(REC_UNSUPPORTED, 0, "file-type");
        return 4;
    }
    g_img_arena = arena_mod.init(g_img_arena_buf[0..]);
    g_img_scratch = arena_mod.init(g_img_scratch_buf[0..]);
    const img = format.decodeImage(src, &g_img_arena, &g_img_scratch, IMAGE_MAX_PIXELS) orelse {
        if (kind == .png) rec1(REC_REJECT, 0, "truncated") else rec1(REC_REJECT, 0, "image");
        return 4;
    };
    const choice = chooseImageFormat(p, kind);
    if (choice == 254) {
        rec1(REC_UNSUPPORTED, 0, "image-ps-only");
        return 4;
    }
    if (choice == 255) {
        if (onlyPostscript(p)) rec1(REC_UNSUPPORTED, 0, "image-ps-only") else rec1(REC_UNSUPPORTED, 0, "image-format");
        return 4;
    }
    if (choice == 1) {
        const n = format.encodePng(img, g_out_buf[0..]) orelse {
            rec1(REC_UNSUPPORTED, 0, "png-too-large");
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
        rec1(REC_UNSUPPORTED, 0, "pwg-too-large");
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

pub fn doPrint(cancel: bool) i32 {
    if (g_printer_uri.len == 0 or g_file_path.len == 0) {
        rec1(REC_OP_PRINT_BADARGS, 0, "");
        return 2;
    }
    var doc_len: usize = 0;
    const rr = file_read.readExact(g_file_path, g_doc_buf[0..], &doc_len);
    if (rr == 1 or doc_len == 0) {
        rec1(REC_OP_PRINT_FILE, 0, "");
        return 2;
    }
    if (rr == 2) {
        rec1(REC_REJECT, 0, "file-too-large");
        return 4;
    }
    const kind = format.detect(g_doc_buf[0..doc_len]);
    if (!setupClient(g_printer_uri)) return 2;

    const tr = prepareTofu();
    if (tr != 0) return tr;
    hooks.before_stage(STAGE_ATTRS);
    if (!ipp_client.getPrinterAttrs(&g_client, g_printer_uri)) {
        if (g_client.tls_mismatch) {
            rec1(REC_TOFU_REQUEST_MISMATCH, 0, "");
            return 1;
        }
        rec1(REC_OP_PRINT_ATTRS, 0, "");
        return 3;
    }
    recordRequestId(g_client.last_request_id);
    g_printer_count = ipp_client.collectPrinters(&g_client, g_printers[0..]);
    const p = selectedPrinter() orelse {
        rec1(REC_OP_PRINT_NO_PRINTER, 0, "");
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

    hooks.before_stage(STAGE_VALIDATE);
    if (!ipp_client.validateJob(&g_client, g_printer_uri, prep.fmt, jn)) {
        if (g_client.tls_mismatch) {
            rec1(REC_TOFU_REQUEST_MISMATCH, 0, "");
            return 1;
        }
        rec1(REC_OP_VALIDATE_TRANSPORT, 0, "");
        flushRequestIds();
        return 3;
    }
    recordRequestId(g_client.last_request_id);
    rec1(REC_OP_VALIDATE_STATUS, @intCast(i64, g_client.last_ipp), "");
    if (g_client.last_ipp > 0x00ff) {
        flushRequestIds();
        return 1;
    }

    hooks.before_stage(STAGE_SUBMIT);
    if (!ipp_client.printJob(&g_client, g_printer_uri, prep.fmt, jn, prep.doc)) {
        if (g_client.tls_mismatch) {
            rec1(REC_TOFU_REQUEST_MISMATCH, 0, "");
            return 1;
        }
        rec1(REC_OP_PRINT_TRANSPORT, @intCast(i64, g_client.last_http), "");
        flushRequestIds();
        return 3;
    }
    recordRequestId(g_client.last_request_id);
    copyJobUri();
    observe(REC_OP_PRINT_STATUS, @intCast(i64, g_client.last_ipp),
        @intCast(i64, prep.doc.len), 0, prep.fmt, "");
    if (g_client.last_ipp > 0x00ff) {
        flushRequestIds();
        return 1;
    }

    if (cancel) {
        if (!ipp_client.cancelJob(&g_client, g_job_uri)) {
            if (g_client.tls_mismatch) {
                rec1(REC_TOFU_REQUEST_MISMATCH, 0, "");
                return 1;
            }
            rec1(REC_OP_CANCEL_TRANSPORT, 0, "");
            flushRequestIds();
            return 3;
        }
        recordRequestId(g_client.last_request_id);
        rec1(REC_OP_CANCEL_STATUS, @intCast(i64, g_client.last_ipp), "");
        flushRequestIds();
        return if (g_client.last_ipp <= 0x00ff) 1 else 3;
    }

    var polls: usize = 0;
    while (polls < 4) : (polls += 1) {
        if (!ipp_client.getJobAttrs(&g_client, g_job_uri)) {
            if (g_client.tls_mismatch) {
                rec1(REC_TOFU_REQUEST_MISMATCH, 0, "");
                return 1;
            }
            observe(REC_PROGRESS_TRANSPORT, @intCast(i64, g_client.diag),
                @intCast(i64, g_client.last_http), @intCast(i64, g_client.last_ipp), "", "");
            flushRequestIds();
            return 3;
        }
        recordRequestId(g_client.last_request_id);
        rec1(REC_PROGRESS_JOB_STATE, @intCast(i64, g_client.job_state), "");
        if (g_client.job_state == 9) {
            flushRequestIds();
            return 0;
        }
        if (g_client.job_state == 7 or g_client.job_state == 8) {
            flushRequestIds();
            return 1;
        }
    }
    rec1(REC_PROGRESS_TIMEOUT, 0, "");
    flushRequestIds();
    return 1;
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
    var p: usize = copyInto(g_status_buf[0..], text);
    p += copyInto(g_status_buf[p..], "  F1 help");
    g_status_len = p;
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
        if (g_ui.widgets[i].id == id and (g_ui.widgets[i].flags & 1) != 0 and
            (g_ui.widgets[i].flags & 4) == 0)
        {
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
    rec1(REC_UI_TOFU_MODAL, @intCast(i64, g_known.count), modalName());
}

fn classifyTofuUi() u8 {
    if (g_client.scheme != .ipps) {
        g_tofu = .none;
        return 0;
    }
    ensureTime();
    g_client.now = g_now;
    var sha: [32]u8 = undefined;
    var na: i64 = 0;
    if (!ipp_client.probePeer(&g_client, &sha, &na)) {
        rec1(REC_TOFU_PROBE_FAILED, 0, "");
        return 3;
    }
    if (known.find(&g_known, g_client.host, g_client.port)) |idx| {
        const k = &g_known.entries[idx];
        const same = known.shaEquals(k, sha[0..]);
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
    rec1(REC_UI_TOFU_ACCEPTED0, @intCast(i64, g_known.count), "");
}

fn acceptPending() void {
    if (g_modal != .first and g_modal != .expired) return;
    const was = g_modal;
    if (was == .first) {
        _ = known.add(&g_known, g_client.host, g_client.port, g_pending_sha[0..], g_now, g_pending_na);
        _ = known.save(&g_known, KNOWN_PATH, "# z98print known_hosts v1\n");
    } else {
        if (known.find(&g_known, g_client.host, g_client.port)) |idx| {
            g_known.entries[idx].not_after = g_pending_na;
            _ = known.save(&g_known, KNOWN_PATH, "# z98print known_hosts v1\n");
        }
    }
    ipp_client.setExpectedPin(&g_client, g_pending_sha[0..]);
    const action = g_pending_action;
    g_pending_action = .none;
    closeModal();
    rec1(REC_UI_TOFU_ACCEPTED1, @intCast(i64, g_known.count), if (was == .first) "first" else "expired");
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
    rec1(REC_UI_TOFU_ACCEPTED0, @intCast(i64, g_known.count), "");
}

fn emitOptions() void {
    rec1(REC_UI_OPTIONS, @intCast(i64, g_opt_count), "");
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
    rec1(REC_UI_SELECT_PRINTER, @intCast(i64, index), "");
}

fn selectOptionIndex(index: usize) void {
    if (index >= g_opt_count) return;
    setSelIndex(W_OPTS, @intCast(i32, index));
    g_pref_format = if (index == 0) "" else g_opt_vals[index];
    setStatusText(if (g_pref_format.len == 0) "format auto" else "format selected");
    rec1(REC_UI_OPTION, 0, if (g_pref_format.len == 0) "auto" else g_pref_format);
}

fn uiListNow() void {
    hooks.before_stage(STAGE_LIST);
    if (!ipp_client.listPrinters(&g_client)) {
        if (g_client.tls_mismatch) {
            rec1(REC_TOFU_REQUEST_MISMATCH, 0, "");
            setStatusText("TLS pin mismatch: hard block");
        } else {
            rec1(REC_UI_LIST_TRANSPORT, 0, "");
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
    rec1(REC_UI_LIST_PRINTERS, @intCast(i64, g_printer_count), "");
}

fn startList() void {
    hooks.on_ui_action();
    var ubuf: [URL_MAX]u8 = undefined;
    const u = extractEdit(W_URL, ubuf[0..]);
    if (u.len == 0) {
        setStatusText("URL required");
        rec1(REC_UI_ERROR, 0, "url-required");
        return;
    }
    const un = copyInto(g_url_resolved[0..], u);
    g_url = g_url_resolved[0..un];
    if (!setupClient(g_url)) {
        setStatusText("bad URL (use ipp:// or ipps://)");
        rec1(REC_UI_ERROR, 0, "bad-url");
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
    rec1(REC_UI_PRINT_START, 0, g_file_path);
}

fn startPrint() void {
    hooks.on_ui_action();
    var ubuf: [FILE_MAX]u8 = undefined;
    const u = extractEdit(W_FILE, ubuf[0..]);
    if (u.len == 0) {
        setStatusText("file required");
        rec1(REC_UI_ERROR, 0, "file-required");
        return;
    }
    const fn_ = copyInto(g_file_resolved[0..], u);
    g_file_path = g_file_resolved[0..fn_];
    if (g_printer_uri.len == 0) {
        setStatusText("printer required");
        rec1(REC_UI_ERROR, 0, "printer-required");
        return;
    }
    var doc_len: usize = 0;
    const rr = file_read.readExact(g_file_path, g_doc_buf[0..], &doc_len);
    if (rr == 1 or doc_len == 0) {
        setStatusText("file read failed");
        rec1(REC_UI_ERROR, 0, "file");
        return;
    }
    if (rr == 2) {
        setStatusText("file too large");
        setProgress(0, "unsupported");
        rec1(REC_REJECT, 0, "file-too-large");
        return;
    }
    g_doc_len = doc_len;
    g_doc_kind = format.detect(g_doc_buf[0..doc_len]);
    if (!setupClient(g_printer_uri)) {
        setStatusText("bad printer URL");
        rec1(REC_UI_ERROR, 0, "printer-url");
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
        rec1(REC_TOFU_REQUEST_MISMATCH, 0, "");
        setStatusText("TLS pin mismatch: hard block");
    } else {
        observe(REC_UI_PRINT_TRANSPORT, @intCast(i64, g_client.last_http),
            @intCast(i64, g_client.last_ipp), @intCast(i64, g_client.diag), "", "");
        setStatusText("transport error");
    }
    g_phase = .failed;
    setProgress(0, "error");
}

fn tickAttrs() void {
    hooks.before_stage(STAGE_ATTRS);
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
        rec1(REC_UI_PRINT_UNSUPPORTED, 0, "");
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
    hooks.before_stage(STAGE_VALIDATE);
    if (!ipp_client.validateJob(&g_client, g_printer_uri, g_prep.fmt, jn)) {
        failStage("validate");
        return;
    }
    recordRequestId(g_client.last_request_id);
    rec1(REC_UI_VALIDATE_STATUS, @intCast(i64, g_client.last_ipp), "");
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
    hooks.before_stage(STAGE_SUBMIT);
    if (!ipp_client.printJob(&g_client, g_printer_uri, g_prep.fmt, jn, g_prep.doc)) {
        failStage("print");
        return;
    }
    recordRequestId(g_client.last_request_id);
    copyJobUri();
    observe(REC_UI_PRINT_STATUS, @intCast(i64, g_client.last_ipp),
        @intCast(i64, g_prep.doc.len), 0, g_prep.fmt, "");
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
        rec2(REC_UI_PROGRESS, @intCast(i64, st), 100, "");
        return;
    }
    if (st == 7 or st == 8) {
        g_phase = .done;
        setProgress(100, "cancelled");
        setStatusText("job cancelled");
        rec2(REC_UI_PROGRESS, @intCast(i64, st), 100, "");
        return;
    }
    var pct: u32 = 40 + @intCast(u32, g_poll_count) * 20;
    if (pct > 90) pct = 90;
    setProgress(pct, "printing");
    rec2(REC_UI_PROGRESS, @intCast(i64, st), @intCast(i64, pct), "");
    if (g_poll_count >= 4) {
        g_phase = .failed;
        setStatusText("incomplete");
        setProgress(pct, "incomplete");
        rec1(REC_UI_PROGRESS_TIMEOUT, 0, "");
    }
}

pub fn uiTick(now_ms: u32) void {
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
    hooks.on_ui_action();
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
        rec1(REC_UI_CANCEL_STATUS, @intCast(i64, g_client.last_ipp), g_job_uri);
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
        rec1(REC_UI_CANCEL_PENDING, 1, "");
        return;
    }
    setStatusText("nothing to cancel");
    rec1(REC_UI_CANCEL_PENDING, 0, "");
}

pub fn layoutAndDraw(now_ms: u32) void {
    std_ui.uiLayout(&g_ui);
    placeActions();
    placeModal();
    placeHelp();
    _ = ui_gfx.drawFrame(&g_adapter, &g_ui, now_ms);
}

fn placeActions() void {
    const bar = findWidget(W_ACTIONBAR) orelse return;
    setWidgetRect(W_REFRESH, bar.x + 1, bar.y, 10, 1);
    setWidgetRect(W_PRINT, bar.x + 12, bar.y, 10, 1);
    setWidgetRect(W_CANCEL, bar.x + 23, bar.y, 10, 1);
}

fn placeModal() void {
    if (g_modal == .none) return;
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

fn isHelpWidget(id: u16) bool {
    return id >= W_HELP and id <= W_HELP_CLOSE;
}

fn setHelpVisible(v: bool) void {
    var i: usize = 0;
    while (i < g_ui.widget_count) : (i += 1) {
        const id = g_ui.widgets[i].id;
        if (!isHelpWidget(id)) continue;
        if (id == W_HELP_CLOSE) {
            g_ui.widgets[i].flags = if (v) (1 | 8) else (4 | 1 | 8);
        } else {
            g_ui.widgets[i].flags = if (v) 0 else 4;
        }
        if (!v) {
            g_ui.widgets[i].x = 0;
            g_ui.widgets[i].y = 0;
            g_ui.widgets[i].w = 0;
            g_ui.widgets[i].h = 0;
        }
    }
}

fn openHelp() void {
    if (g_help_open) return;
    g_help_saved_focus = g_ui.focus;
    g_help_open = true;
    setHelpVisible(true);
    g_ui.modal_count = 1;
    g_ui.modals[0] = W_HELP;
    setFocus(W_HELP_CLOSE);
}

fn closeHelp() void {
    if (!g_help_open) return;
    g_help_open = false;
    if (g_modal != .none) {
        g_ui.modal_count = 1;
        g_ui.modals[0] = W_MODAL;
    } else {
        g_ui.modal_count = 0;
        g_ui.modals[0] = 0;
    }
    setHelpVisible(false);
    if (g_help_saved_focus == 0) {
        if (g_modal != .none) g_help_saved_focus = W_MODAL_OK else g_help_saved_focus = W_URL;
    }
    setFocus(g_help_saved_focus);
}

fn onHelpClose(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    if (ev.kind == .key and ev.code == std_ui.KEY_ENTER) {
        closeHelp();
        return true;
    }
    if (ev.kind == .mouse_up) {
        closeHelp();
        return true;
    }
    return false;
}

fn placeHelp() void {
    if (!g_help_open) return;
    const cols: i32 = @intCast(i32, g_ui.cols);
    const rows: i32 = @intCast(i32, g_ui.rows);
    var w: i32 = 78;
    if (w > cols - 4) w = cols - 4;
    if (w < 20) w = 20;
    const h: i32 = 14;
    const x = (cols - w) / 2;
    const y = (rows - h) / 2;
    setWidgetRect(W_HELP, x, y, w, h);
    setWidgetRect(W_HELP_TITLE, x + 2, y + 1, w - 4, 1);
    setWidgetRect(W_HELP_KEYS1, x + 2, y + 2, w - 4, 1);
    setWidgetRect(W_HELP_KEYS2, x + 2, y + 3, w - 4, 1);
    setWidgetRect(W_HELP_KEYS3, x + 2, y + 4, w - 4, 1);
    setWidgetRect(W_HELP_KEYS4, x + 2, y + 5, w - 4, 1);
    setWidgetRect(W_HELP_MODAL, x + 2, y + 6, w - 4, 1);
    setWidgetRect(W_HELP_CMDS1, x + 2, y + 7, w - 4, 1);
    setWidgetRect(W_HELP_CMDS2, x + 2, y + 8, w - 4, 1);
    setWidgetRect(W_HELP_LEG1, x + 2, y + 9, w - 4, 1);
    setWidgetRect(W_HELP_LEG2, x + 2, y + 10, w - 4, 1);
    setWidgetRect(W_HELP_CLOSE, x + 2, y + 12, 22, 1);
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

pub fn activateModalOk() void {
    if (g_modal == .changed) {
        setStatusText("TLS pin mismatch: hard block");
        rec1(REC_UI_TOFU_ACCEPT_BLOCKED, 0, "");
        return;
    }
    acceptPending();
}

pub fn activateModalNo() void {
    rejectPending();
}

fn onModalOk(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    // Consent is explicit: Enter. A stray character or pointer event delivered
    // to the focused button must never persist a pin.
    if (ev.kind == .key and ev.code == std_ui.KEY_ENTER) {
        activateModalOk();
    }
    return true;
}

fn onModalNo(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    if (ev.kind == .key and ev.code == std_ui.KEY_ESC) {
        activateModalNo();
    }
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

pub fn buildWidgets() void {
    seedEditBuffer(g_url_edit_buf[0..], if (g_printer_uri.len != 0) g_printer_uri else g_url);
    seedEditBuffer(g_file_edit_buf[0..], g_file_path);

    var widgets: [30]std_ui.Widget = undefined;
    var i: usize = 0;
    while (i < 30) : (i += 1) widgets[i] = blankWidget();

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
    widgets[1].text = "Enter=connect  F1 help  Tab=focus  select printer and format";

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

    widgets[18] = blankWidget();
    widgets[18].id = W_HELP;
    widgets[18].kind = .panel;
    widgets[18].flags = 4;

    widgets[19] = blankWidget();
    widgets[19].id = W_HELP_TITLE;
    widgets[19].parent = W_HELP;
    widgets[19].kind = .label;
    widgets[19].flags = 4;
    widgets[19].text = HELP_TITLE;

    widgets[20] = blankWidget();
    widgets[20].id = W_HELP_KEYS1;
    widgets[20].parent = W_HELP;
    widgets[20].kind = .label;
    widgets[20].flags = 4;
    widgets[20].text = HELP_KEYS1;

    widgets[21] = blankWidget();
    widgets[21].id = W_HELP_KEYS2;
    widgets[21].parent = W_HELP;
    widgets[21].kind = .label;
    widgets[21].flags = 4;
    widgets[21].text = HELP_KEYS2;

    widgets[22] = blankWidget();
    widgets[22].id = W_HELP_KEYS3;
    widgets[22].parent = W_HELP;
    widgets[22].kind = .label;
    widgets[22].flags = 4;
    widgets[22].text = HELP_KEYS3;

    widgets[23] = blankWidget();
    widgets[23].id = W_HELP_KEYS4;
    widgets[23].parent = W_HELP;
    widgets[23].kind = .label;
    widgets[23].flags = 4;
    widgets[23].text = HELP_KEYS4;

    widgets[24] = blankWidget();
    widgets[24].id = W_HELP_MODAL;
    widgets[24].parent = W_HELP;
    widgets[24].kind = .label;
    widgets[24].flags = 4;
    widgets[24].text = HELP_MODAL;

    widgets[25] = blankWidget();
    widgets[25].id = W_HELP_CMDS1;
    widgets[25].parent = W_HELP;
    widgets[25].kind = .label;
    widgets[25].flags = 4;
    widgets[25].text = HELP_CMDS1;

    widgets[26] = blankWidget();
    widgets[26].id = W_HELP_CMDS2;
    widgets[26].parent = W_HELP;
    widgets[26].kind = .label;
    widgets[26].flags = 4;
    widgets[26].text = HELP_CMDS2;

    widgets[27] = blankWidget();
    widgets[27].id = W_HELP_LEG1;
    widgets[27].parent = W_HELP;
    widgets[27].kind = .label;
    widgets[27].flags = 4;
    widgets[27].text = HELP_LEG1;

    widgets[28] = blankWidget();
    widgets[28].id = W_HELP_LEG2;
    widgets[28].parent = W_HELP;
    widgets[28].kind = .label;
    widgets[28].flags = 4;
    widgets[28].text = HELP_LEG2;

    widgets[29] = blankWidget();
    widgets[29].id = W_HELP_CLOSE;
    widgets[29].parent = W_HELP;
    widgets[29].kind = .button;
    widgets[29].flags = 4 | 1 | 8;
    widgets[29].text = "Close (F1/Esc/Enter)";
    widgets[29].on_event = onHelpClose;

    std_ui.uiInit(&g_ui, ui_gfx.backend(&g_adapter), &g_arena, widgets[0..]);
    setFocus(W_URL);
}

// ---------------------------------------------------------------------------
// UI lifecycle / production entry points
// ---------------------------------------------------------------------------

fn gridChanged(before_cols: u16, before_rows: u16) void {
    if (g_ui.cols == before_cols and g_ui.rows == before_rows) return;
    g_settings.cols = g_ui.cols;
    g_settings.rows = g_ui.rows;
    _ = ui_gfx.saveSettings(ui_gfx.SETTINGS_PATH, &g_settings);
}

pub fn init() void {
    g_arena = arena_mod.init(g_arena_buf[0..]);
    ipp_client.emptyStore();
    known.init(&g_known);
    known.load(&g_known, KNOWN_PATH);
    g_provider_default = ipp_client.productionProvider(@ptrCast(*void, &g_provider_state));
    g_provider_ptr = &g_provider_default;
    g_help_open = false;
    g_help_saved_focus = 0;
}


pub fn setProvider(p: *ipp_client.TransportProvider) void {
    g_provider_ptr = p;
}

pub fn setUrl(url: []const u8) void {
    g_url = url;
}

pub fn setPrinterUri(uri: []const u8) void {
    g_printer_uri = uri;
}

pub fn setFilePath(path: []const u8) void {
    g_file_path = path;
}

pub fn setDefaultSettings() void {
    g_settings = ui_gfx.defaultSettings();
}

pub fn attachGfx(g: *gfx.Gfx) void {
    g_gfx = g;
    ui_gfx.init(&g_adapter, g_gfx);
}

pub fn applySettings() void {
    _ = ui_gfx.applySettings(&g_adapter, &g_ui, &g_settings);
}

pub fn setStatusReady() void {
    setStatusText("ready");
}

pub fn closeGfx() void {
    ui_gfx.close(&g_adapter);
    gfx.gfxClose(g_gfx);
}

pub fn dumpCells(buf: []u8) usize {
    return std_ui.uiDumpCells(&g_ui, buf);
}

fn globalShortcut(ev: *const std_ui.UiEvent) bool {
    if (ev.kind != .key) return false;
    if (g_help_open) {
        if (ev.code == std_ui_keys.KEY_F1 or ev.code == std_ui.KEY_ESC or ev.code == std_ui.KEY_ENTER) {
            closeHelp();
            return true;
        }
        return false;
    }
    if (ev.code == std_ui_keys.KEY_F1) {
        openHelp();
        return true;
    }
    return false;
}

pub fn handleUiEvent(ev: *std_ui.UiEvent) void {
    if (!globalShortcut(ev)) _ = std_ui.uiHandle(&g_ui, ev);
    modalDismissed();
}

pub fn fitEventGrid(ev: *std_ui.UiEvent) void {
    const geom = ui_gfx.fitGrid(g_gfx, ev.cols, ev.rows);
    ev.cols = geom.cols;
    ev.rows = geom.rows;
}

pub fn knownCount() usize {
    return g_known.count;
}

pub fn selectedIndex() usize {
    return g_selected;
}

pub fn printerUri() []const u8 {
    return g_printer_uri;
}

pub fn filePath() []const u8 {
    return g_file_path;
}

pub fn urlText() []const u8 {
    return g_url;
}

pub fn progressPct() u32 {
    return g_progress_pct;
}

pub fn lastFormat() []const u8 {
    return g_last_format;
}

pub fn themeNameNow() []const u8 {
    return themeName(ui_gfx.getTheme(&g_adapter));
}

pub fn modalNameNow() []const u8 {
    return modalName();
}

pub fn phaseNameNow() []const u8 {
    return phaseName();
}

pub fn modalHostText() []const u8 {
    return g_modal_host_buf[0..g_modal_host_len];
}

pub fn modalFpText() []const u8 {
    return g_modal_fp_buf[0..g_modal_fp_len];
}

pub fn modalDatesText() []const u8 {
    return g_modal_dates_buf[0..g_modal_dates_len];
}

pub fn printerAt(index: usize) ?*const ipp_client.Printer {
    if (index >= g_printer_count) return null;
    return &g_printers[index];
}

pub fn optionCount() usize {
    return g_opt_count;
}

pub fn optionAt(index: usize) []const u8 {
    if (index >= g_opt_count) return "";
    return g_opt_vals[index];
}

pub fn prefFormat() []const u8 {
    return g_pref_format;
}

pub fn clientPtr() *ipp_client.Client {
    return &g_client;
}

pub fn arenaPtr() *arena_mod.Arena {
    return &g_arena;
}

pub fn focusId() u16 {
    return g_ui.focus;
}

pub fn helpOpen() bool {
    return g_help_open;
}

pub fn statusText() []const u8 {
    return g_status_buf[0..g_status_len];
}

pub fn dumpTokens(buf: []u8) usize {
    return std_ui.uiDumpTokens(&g_ui, buf);
}

pub fn runInteractive() bool {
    _ = ui_gfx.loadSettings(ui_gfx.SETTINGS_PATH, &g_settings);
    const geom = ui_gfx.startupGrid(g_settings.cols, g_settings.rows);
    g_settings.cols = @intCast(u16, geom.cols);
    g_settings.rows = @intCast(u16, geom.rows);
    g_gfx = gfx.gfxOpen("z98print", geom.cols, geom.rows) catch return false;
    ui_gfx.init(&g_adapter, g_gfx);
    const fit = ui_gfx.startupGeom(g_gfx, g_settings.cols, g_settings.rows);
    g_settings.cols = @intCast(u16, fit.cols);
    g_settings.rows = @intCast(u16, fit.rows);
    _ = gfx.gfxSetClientSize(g_gfx, fit.cols * fit.cw, fit.rows * fit.ch);
    buildWidgets();
    applySettings();
    setStatusText("ready");
    layoutAndDraw(0);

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
            const eager = ui_gfx.fitGrid(g_gfx, raw.cols, raw.rows);
            ev.cols = eager.cols;
            ev.rows = eager.rows;
        }
        handleUiEvent(&ev);
        if (raw.kind == .resize) gridChanged(before_cols, before_rows);
        layoutAndDraw(now_ms);
    }
    ui_gfx.close(&g_adapter);
    gfx.gfxClose(g_gfx);
    return true;
}

pub fn autoCli() i32 {
    if (g_printer_uri.len > 0 and g_file_path.len > 0) return doPrint(false);
    if (g_printer_uri.len > 0) return doAttrs();
    if (g_url.len > 0) return doList();
    return 0;
}
