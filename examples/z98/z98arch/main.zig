// main.zig — z98arch: Internet Archive publish CLI for P5-M4C Task 10.
//
// Usage:
//   z98arch <file>                       publish an image to archive.org
//   z98arch --set-key <access>:<secret>  store the IA S3-like LOW key
//   z98arch --forget                     remove the stored key
//
// The image is streamed twice: sniff/CRC, then the replayable PUT body. It is
// never loaded whole. The upload target is
// https://s3.us.archive.org/<identifier>/<filename>, using
// `Authorization: LOW <access>:<secret>`, create-on-PUT, ASCII metadata, and
// `Expect: 100-continue` from std_http. The deterministic identifier is
// z98-image-<yyyymmdd>-<crc32hex>. Files at/above 4 GiB are rejected before any
// PUT with `z98arch: file too large`.
//
// Credentials live in z98arch.cred beside the executable through cred.zig
// (CRC + rollback). Crash backtraces are redacted before they are written; the
// key is never printed, logged, or formatted into an error.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const os = @import("std_os.zig");
const http = @import("std_http.zig");
const cred = @import("../common/cred.zig");
const tls_http = @import("../common/tls_http.zig");
const ia = @import("ia.zig");

const EXIT_OK: i32 = 0;
const EXIT_FAIL: i32 = 1;
const EXIT_ARGS: i32 = 2;

const PATH_BUF: usize = 512;
const CRASH_BUF: usize = 4096;
const NET_ARENA_BYTES: usize = 8 * 1024 * 1024;
const UPLOAD_ARENA_BYTES: usize = 2 * 1024 * 1024;
const MAX_FRAMES: usize = 32;

const MSG_NO_KEY: []const u8 = "z98arch: credentials not set\n";
const MSG_BAD_KEY: []const u8 = "z98arch: bad key\n";
const MSG_CRED: []const u8 = "z98arch: credential error\n";
const MSG_FILE: []const u8 = "z98arch: cannot read file\n";
const MSG_TOO_LARGE: []const u8 = "z98arch: file too large\n";
const MSG_NOT_IMAGE: []const u8 = "z98arch: not an image\n";
const MSG_UPLOAD: []const u8 = "z98arch: upload failed\n";
const MSG_NETWORK: []const u8 = "z98arch: network failed\n";
const MSG_OOM: []const u8 = "z98arch: out of memory\n";
const MSG_QR: []const u8 = "z98arch: qr write failed\n";
const MSG_KEY_SAVED: []const u8 = "z98arch: key saved\n";
const MSG_FORGOT: []const u8 = "z98arch: credentials forgotten\n";

var g_base_buf: [PATH_BUF]u8 = undefined;
var g_base_len: usize = 0;
var g_key_path: [PATH_BUF]u8 = undefined;
var g_key_len: usize = 0;
var g_qr_base: [PATH_BUF]u8 = undefined;
var g_qr_base_len: usize = 1;
var g_crash_buf: [CRASH_BUF]u8 = undefined;
var g_crash_dmp: [PATH_BUF]u8 = undefined;
var g_crash_dmp_len: usize = 0;
var g_crash_log: [PATH_BUF]u8 = undefined;
var g_crash_log_len: usize = 0;

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn writeStr(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn usage() void {
    writeStr("usage: z98arch <file>\n");
    writeStr("       z98arch --set-key <access>:<secret>\n");
    writeStr("       z98arch --forget\n");
}

fn copyTo(dst: []u8, src: []const u8) usize {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

fn joinPath(dir: []const u8, name: []const u8, out: []u8) ?[]const u8 {
    var sep = false;
    if (dir.len > 0) {
        const last = dir[dir.len - 1];
        if (last != '\\' and last != '/') sep = true;
    }
    var need = dir.len + name.len;
    if (sep) need += 1;
    if (need > out.len) return null;
    var at: usize = 0;
    var i: usize = 0;
    while (i < dir.len) : (i += 1) {
        out[at] = dir[i];
        at += 1;
    }
    if (sep) {
        out[at] = '\\';
        if (!@isWindows()) out[at] = '/';
        at += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        out[at] = name[i];
        at += 1;
    }
    return out[0..need];
}

fn dirOf(path: []const u8) []const u8 {
    var end: usize = path.len;
    while (end > 0) {
        end -= 1;
        if (path[end] == '/' or path[end] == '\\') return path[0..end];
    }
    return path[0..0];
}

fn setBase() void {
    var tmp: [PATH_BUF]u8 = undefined;
    if (os.modulePath(tmp[0..])) |mp| {
        g_base_len = copyTo(g_base_buf[0..], dirOf(mp));
    } else {
        g_base_buf[0] = '.';
        g_base_len = 1;
    }
    var kp: [PATH_BUF]u8 = undefined;
    if (joinPath(g_base_buf[0..g_base_len], ia.KEY_FILE, kp[0..])) |p| {
        g_key_len = copyTo(g_key_path[0..], p);
    }
    g_qr_base[0] = '.';
    g_qr_base_len = 1;
    if (g_base_len > 0) g_qr_base_len = copyTo(g_qr_base[0..], g_base_buf[0..g_base_len]);
}

fn setCrashPaths() void {
    var tmp: [PATH_BUF]u8 = undefined;
    if (joinPath(g_base_buf[0..g_base_len], "crash.dmp", tmp[0..])) |p| {
        g_crash_dmp_len = copyTo(g_crash_dmp[0..], p);
    }
    if (joinPath(g_base_buf[0..g_base_len], "crash.log", tmp[0..])) |p| {
        g_crash_log_len = copyTo(g_crash_log[0..], p);
    }
}

fn crashHandler(ctx: *std.debug.TrapContext) void {
    if (!cred.hasSecrets()) {
        std.debug.writeCoreDump(ctx, g_crash_dmp[0..g_crash_dmp_len]) catch {};
    }
    var ar = arena_mod.init(g_crash_buf[0..]);
    var b = std.buf.init(&ar);
    std.debug.backtraceLimited(ctx, &b, MAX_FRAMES) catch {};
    var text = std.buf.slice(&b);
    cred.redactCrashState(text);
    file_mod.writeAll(g_crash_log[0..g_crash_log_len], text) catch {};
}

fn openRealAdapter(state: *void, url: []const u8) http.HttpError!http.HttpTransport {
    const f: *tls_http.TransportFactory = @ptrCast(*tls_http.TransportFactory, state);
    return f.open_fn(f.state, url) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.ConnectFailed;
    };
}

fn setKey(arg: []const u8) i32 {
    var colon: usize = arg.len;
    var i: usize = 0;
    while (i < arg.len) : (i += 1) {
        const c = arg[i];
        if (c < 32 or c > 126) {
            writeStr(MSG_BAD_KEY);
            return EXIT_FAIL;
        }
        if (c == ':' and colon == arg.len) colon = i;
    }
    if (colon == arg.len or colon == 0 or colon + 1 == arg.len) {
        writeStr(MSG_BAD_KEY);
        return EXIT_FAIL;
    }
    if (arg.len > cred.SLOT_BYTES) {
        writeStr(MSG_BAD_KEY);
        return EXIT_FAIL;
    }
    var slot: cred.CredentialSlot = undefined;
    slot.len = copyTo(slot.bytes[0..], arg);
    cred.save(&slot, g_key_path[0..g_key_len]) catch {
        writeStr(MSG_CRED);
        return EXIT_FAIL;
    };
    writeStr(MSG_KEY_SAVED);
    return EXIT_OK;
}

fn forgetKey() i32 {
    var slot: cred.CredentialSlot = undefined;
    slot.len = 0;
    cred.forget(&slot, g_key_path[0..g_key_len]);
    writeStr(MSG_FORGOT);
    return EXIT_OK;
}

fn publish(path: []const u8) i32 {
    var slot: cred.CredentialSlot = undefined;
    cred.load(&slot, g_key_path[0..g_key_len]) catch {
        writeStr(MSG_NO_KEY);
        return EXIT_FAIL;
    };
    if (slot.len == 0) {
        writeStr(MSG_NO_KEY);
        return EXIT_FAIL;
    }

    var cfg = std.gpa.gpaConfigTarget64();
    var g = std.gpa.gpaInit(cfg) catch {
        writeStr(MSG_OOM);
        return EXIT_FAIL;
    };
    const net_ptr = std.gpa.gpaAlloc(&g, NET_ARENA_BYTES, 8) orelse {
        writeStr(MSG_OOM);
        return EXIT_FAIL;
    };
    var net_arena = arena_mod.init(net_ptr[0..NET_ARENA_BYTES]);
    const work_ptr = std.gpa.gpaAlloc(&g, UPLOAD_ARENA_BYTES, 8) orelse {
        _ = std.gpa.gpaFree(&g, net_ptr);
        writeStr(MSG_OOM);
        return EXIT_FAIL;
    };
    var work_arena = arena_mod.init(work_ptr[0..UPLOAD_ARENA_BYTES]);

    var rf: tls_http.RealFactory = undefined;
    tls_http.realFactoryInit(&rf, &net_arena);
    var factory = http.TransportFactory{
        .state = @ptrCast(*void, &rf.factory),
        .open_fn = openRealAdapter,
    };

    var out: ia.PublishResult = undefined;
    var now = tls_http.currentUnix();
    if (now <= 0) now = 1;
    var rc: i32 = EXIT_OK;
    ia.publishFile(&factory, slot.bytes[0..slot.len], path, now, &work_arena, &out) catch |e| {
        if (e == error.TooLarge) {
            writeStr(MSG_TOO_LARGE);
            rc = EXIT_FAIL;
        } else if (e == error.NotImage) {
            writeStr(MSG_NOT_IMAGE);
            rc = EXIT_FAIL;
        } else if (e == error.OpenFailed or e == error.ReadFailed or e == error.SeekFailed or e == error.SizeFailed) {
            writeStr(MSG_FILE);
            rc = EXIT_FAIL;
        } else if (e == error.UploadFailed) {
            writeStr(MSG_UPLOAD);
            rc = EXIT_FAIL;
        } else {
            writeStr(MSG_NETWORK);
            rc = EXIT_FAIL;
        }
    };

    _ = std.gpa.gpaFree(&g, work_ptr);
    _ = std.gpa.gpaFree(&g, net_ptr);
    if (rc != EXIT_OK) return rc;

    writeStr("z98arch: uploaded ");
    writeStr(out.identifier[0..out.identifier_len]);
    writeStr("\nitem: ");
    writeStr(out.item_url[0..out.item_len]);
    writeStr("\nfile: ");
    writeStr(out.file_url[0..out.file_len]);
    writeStr("\nmetadata: ");
    writeStr(out.metadata_url[0..out.metadata_len]);
    writeStr("\n");

    if (!ia.writeQr(out.item_url[0..out.item_len], g_qr_base[0..g_qr_base_len], &out)) {
        writeStr(MSG_QR);
        return EXIT_FAIL;
    }
    writeStr("qr: ");
    writeStr(out.qr_path[0..out.qr_len]);
    writeStr("\n");
    return EXIT_OK;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    std.os.initArgs(argc, argv);
    setBase();
    setCrashPaths();
    std.debug.setTrapHandler(crashHandler);
    cred.installCrashRedaction();

    if (g_key_len == 0) {
        usage();
        std.os.exit(EXIT_ARGS);
    }
    if (std.os.argc() == 2) {
        const a1 = std.os.argv(1);
        if (eq(a1, "--forget")) {
            std.os.exit(forgetKey());
        }
        if (a1.len > 0 and a1[0] != '-') {
            std.os.exit(publish(a1));
        }
        usage();
        std.os.exit(EXIT_ARGS);
    }
    if (std.os.argc() == 3 and eq(std.os.argv(1), "--set-key")) {
        std.os.exit(setKey(std.os.argv(2)));
    }
    usage();
    std.os.exit(EXIT_ARGS);
}
