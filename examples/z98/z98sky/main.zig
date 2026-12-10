// main.zig — z98sky: Bluesky publish CLI for P5-M4C Task 11.
//
// Usage:
//   z98sky <image>                              post an image to Bluesky
//   z98sky --set-app-password <handle>:<password>
//   z98sky --forget                             remove the stored app password
//
// The image is decoded/downscaled/PNG-encoded, uploaded with uploadBlob
// (<= 1,000,000 bytes), and referenced by a createRecord post. A 401 refreshes
// the session once and retries. If no downscale attempt fits the blob limit the
// post falls back to text only and reports the reason. The post URL is printed
// and rendered as a 1-bit BMP, with a text BMP fallback above 134 bytes.
//
// Credentials live in z98sky.cred beside the executable through cred.zig
// (CRC + rollback). Crash backtraces are redacted before they are written; the
// app password and JWTs are never printed, logged, or formatted into an error.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const os = @import("std_os.zig");
const http = @import("std_http.zig");
const cred = @import("../common/cred.zig");
const tls_http = @import("../common/tls_http.zig");
const sky = @import("atproto.zig");

const EXIT_OK: i32 = 0;
const EXIT_FAIL: i32 = 1;
const EXIT_ARGS: i32 = 2;

const PATH_BUF: usize = 512;
const CRASH_BUF: usize = 4096;
const NET_ARENA_BYTES: usize = 8 * 1024 * 1024;
const IMAGE_ARENA_BYTES: usize = 32 * 1024 * 1024;
const WORK_ARENA_BYTES: usize = 4 * 1024 * 1024;
const MAX_FRAMES: usize = 32;

const MSG_NO_CRED: []const u8 = "z98sky: credentials not set\n";
const MSG_BAD_CRED: []const u8 = "z98sky: bad app password\n";
const MSG_CRED: []const u8 = "z98sky: credential error\n";
const MSG_FILE: []const u8 = "z98sky: cannot read file\n";
const MSG_IMAGE: []const u8 = "z98sky: cannot read image\n";
const MSG_AUTH: []const u8 = "z98sky: login failed\n";
const MSG_UPLOAD: []const u8 = "z98sky: upload failed\n";
const MSG_POST: []const u8 = "z98sky: post failed\n";
const MSG_NETWORK: []const u8 = "z98sky: network failed\n";
const MSG_OOM: []const u8 = "z98sky: out of memory\n";
const MSG_QR: []const u8 = "z98sky: qr write failed\n";
const MSG_SAVED: []const u8 = "z98sky: app password saved\n";
const MSG_FORGOT: []const u8 = "z98sky: credentials forgotten\n";

var g_base_buf: [PATH_BUF]u8 = undefined;
var g_base_len: usize = 0;
var g_cred_path: [PATH_BUF]u8 = undefined;
var g_cred_len: usize = 0;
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
    writeStr("usage: z98sky <image>\n");
    writeStr("       z98sky --set-app-password <handle>:<password>\n");
    writeStr("       z98sky --forget\n");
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

fn basename(path: []const u8) []const u8 {
    var start: usize = 0;
    var i: usize = 0;
    while (i < path.len) : (i += 1) {
        if (path[i] == '/' or path[i] == '\\') start = i + 1;
    }
    return path[start..];
}

fn setBase() void {
    var tmp: [PATH_BUF]u8 = undefined;
    if (os.modulePath(tmp[0..])) |mp| {
        g_base_len = copyTo(g_base_buf[0..], dirOf(mp));
    } else {
        g_base_buf[0] = '.';
        g_base_len = 1;
    }
    var cp: [PATH_BUF]u8 = undefined;
    if (joinPath(g_base_buf[0..g_base_len], sky.CRED_FILE, cp[0..])) |p| {
        g_cred_len = copyTo(g_cred_path[0..], p);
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

fn setAppPassword(arg: []const u8) i32 {
    var colon: usize = arg.len;
    var i: usize = 0;
    while (i < arg.len) : (i += 1) {
        const c = arg[i];
        if (c < 32 or c > 126) {
            writeStr(MSG_BAD_CRED);
            return EXIT_FAIL;
        }
        if (c == ':' and colon == arg.len) colon = i;
    }
    if (colon == arg.len or colon == 0 or colon + 1 == arg.len) {
        writeStr(MSG_BAD_CRED);
        return EXIT_FAIL;
    }
    if (arg.len > cred.SLOT_BYTES) {
        writeStr(MSG_BAD_CRED);
        return EXIT_FAIL;
    }
    var slot: cred.CredentialSlot = undefined;
    slot.len = copyTo(slot.bytes[0..], arg);
    cred.save(&slot, g_cred_path[0..g_cred_len]) catch {
        writeStr(MSG_CRED);
        return EXIT_FAIL;
    };
    writeStr(MSG_SAVED);
    return EXIT_OK;
}

fn forgetCredential() i32 {
    var slot: cred.CredentialSlot = undefined;
    slot.len = 0;
    cred.forget(&slot, g_cred_path[0..g_cred_len]);
    writeStr(MSG_FORGOT);
    return EXIT_OK;
}

fn mapError(e: sky.SkyError) i32 {
    if (e == error.BadCredential or e == error.TextTooLong or e == error.BadText) {
        writeStr(MSG_BAD_CRED);
    } else if (e == error.NotImage or e == error.BadImage) {
        writeStr(MSG_IMAGE);
    } else if (e == error.AuthFailed or e == error.RefreshFailed or e == error.BadSession) {
        writeStr(MSG_AUTH);
    } else if (e == error.UploadFailed or e == error.BlobTooLarge) {
        writeStr(MSG_UPLOAD);
    } else if (e == error.PostFailed or e == error.BadJson or e == error.UrlTooLong) {
        writeStr(MSG_POST);
    } else if (e == error.OutOfMemory) {
        writeStr(MSG_OOM);
    } else {
        writeStr(MSG_NETWORK);
    }
    return EXIT_FAIL;
}

fn publish(path: []const u8) i32 {
    var slot: cred.CredentialSlot = undefined;
    cred.load(&slot, g_cred_path[0..g_cred_len]) catch {
        writeStr(MSG_NO_CRED);
        return EXIT_FAIL;
    };
    if (slot.len == 0) {
        writeStr(MSG_NO_CRED);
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
    const image_ptr = std.gpa.gpaAlloc(&g, IMAGE_ARENA_BYTES, 8) orelse {
        _ = std.gpa.gpaFree(&g, net_ptr);
        writeStr(MSG_OOM);
        return EXIT_FAIL;
    };
    var image_arena = arena_mod.init(image_ptr[0..IMAGE_ARENA_BYTES]);
    const work_ptr = std.gpa.gpaAlloc(&g, WORK_ARENA_BYTES, 8) orelse {
        _ = std.gpa.gpaFree(&g, image_ptr);
        _ = std.gpa.gpaFree(&g, net_ptr);
        writeStr(MSG_OOM);
        return EXIT_FAIL;
    };
    var work_arena = arena_mod.init(work_ptr[0..WORK_ARENA_BYTES]);

    var fbuf: [64]u8 = undefined;
    var far = arena_mod.init(fbuf[0..]);
    const f = file_mod.open(&far, path, file_mod.Mode.Read) catch {
        _ = std.gpa.gpaFree(&g, work_ptr);
        _ = std.gpa.gpaFree(&g, image_ptr);
        _ = std.gpa.gpaFree(&g, net_ptr);
        writeStr(MSG_FILE);
        return EXIT_FAIL;
    };
    const total = file_mod.size(&f) catch {
        file_mod.close(&f);
        _ = std.gpa.gpaFree(&g, work_ptr);
        _ = std.gpa.gpaFree(&g, image_ptr);
        _ = std.gpa.gpaFree(&g, net_ptr);
        writeStr(MSG_FILE);
        return EXIT_FAIL;
    };
    file_mod.close(&f);
    if (total < 0) {
        _ = std.gpa.gpaFree(&g, work_ptr);
        _ = std.gpa.gpaFree(&g, image_ptr);
        _ = std.gpa.gpaFree(&g, net_ptr);
        writeStr(MSG_FILE);
        return EXIT_FAIL;
    }
    const src_len: usize = @intCast(usize, total);
    const src_ptr = std.gpa.gpaAlloc(&g, src_len + 1, 8) orelse {
        _ = std.gpa.gpaFree(&g, work_ptr);
        _ = std.gpa.gpaFree(&g, image_ptr);
        _ = std.gpa.gpaFree(&g, net_ptr);
        writeStr(MSG_OOM);
        return EXIT_FAIL;
    };
    var src_arena = arena_mod.init(src_ptr[0 .. src_len + 1]);
    const src = file_mod.readAll(&src_arena, path) catch {
        _ = std.gpa.gpaFree(&g, src_ptr);
        _ = std.gpa.gpaFree(&g, work_ptr);
        _ = std.gpa.gpaFree(&g, image_ptr);
        _ = std.gpa.gpaFree(&g, net_ptr);
        writeStr(MSG_FILE);
        return EXIT_FAIL;
    };

    var rf: tls_http.RealFactory = undefined;
    tls_http.realFactoryInit(&rf, &net_arena);
    var factory = http.TransportFactory{
        .state = @ptrCast(*void, &rf.factory),
        .open_fn = openRealAdapter,
    };

    const name = basename(path);
    var text_buf: [sky.MAX_TEXT]u8 = undefined;
    const text = sky.textFromFilename(name, text_buf[0..]);
    var now = tls_http.currentUnix();
    if (now <= 0) now = 1;

    var out: sky.PublishResult = undefined;
    var rc: i32 = EXIT_OK;
    sky.publishImage(&factory, slot.bytes[0..slot.len], src, name, text, now,
        &image_arena, &work_arena, &image_arena, &out) catch |e| {
        rc = mapError(e);
    };

    _ = std.gpa.gpaFree(&g, src_ptr);
    _ = std.gpa.gpaFree(&g, work_ptr);
    _ = std.gpa.gpaFree(&g, image_ptr);
    _ = std.gpa.gpaFree(&g, net_ptr);
    if (rc != EXIT_OK) return rc;

    writeStr("z98sky: posted ");
    writeStr(out.uri[0..out.uri_len]);
    writeStr("\npost: ");
    writeStr(out.url[0..out.url_len]);
    writeStr("\n");
    if (!out.used_image) {
        writeStr("image: skipped (");
        if (out.reason_len > 0) {
            writeStr(out.reason[0..out.reason_len]);
        } else {
            writeStr("too large");
        }
        writeStr(")\n");
    }

    if (!sky.writeQr(out.url[0..out.url_len], g_qr_base[0..g_qr_base_len], &out)) {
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

    if (g_cred_len == 0) {
        usage();
        std.os.exit(EXIT_ARGS);
    }
    if (std.os.argc() == 2) {
        const a1 = std.os.argv(1);
        if (eq(a1, "--forget")) {
            std.os.exit(forgetCredential());
        }
        if (a1.len > 0 and a1[0] != '-') {
            std.os.exit(publish(a1));
        }
        usage();
        std.os.exit(EXIT_ARGS);
    }
    if (std.os.argc() == 3 and eq(std.os.argv(1), "--set-app-password")) {
        std.os.exit(setAppPassword(std.os.argv(2)));
    }
    usage();
    std.os.exit(EXIT_ARGS);
}
