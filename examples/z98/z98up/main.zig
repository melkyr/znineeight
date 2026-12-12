// main.zig — z98up: YouTube resumable-upload CLI for P5-M4C Task 12.
//
// Usage:
//   z98up --youtube <file>                 upload a video to YouTube
//   z98up --set-client <id>:<secret>       store the BYO OAuth client pair
//   z98up --paste-refresh-token <token>    store a refresh token directly
//   z98up --forget                         remove client, token, and session
//
// The file identity (size + CRC-32) is checked before any network request, so
// a missing/empty file fails before the device flow. With a stored refresh
// token the app refreshes the session; otherwise it runs the official Google
// device flow, prints the verification URL, a large boxed user_code, and a QR
// of the verification URL, then polls token with the pinned
// authorization_pending/slow_down (+5 s)/access_denied/expired_token handling.
//
// Upload is a session-init POST, 256 KiB Resumable chunks through the shared
// std_upload substrate (Content-Range, 308/Range resume), a status query that
// reconciles confirmed bytes (5xx retries on the same session), and a final
// status query for the video id. z98up.state persists the session URI, lo/hi
// confirmed bytes, and file identity; z98up.cred holds the refresh token and
// z98up.client the BYO pair through the shared credential helper. Access
// tokens stay memory-only, and crash backtraces are redacted before they are
// written.
//
// Z98 subset only; direct imports (no std barrel except std).

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const os = @import("std_os.zig");
const http = @import("std_http.zig");
const cred = @import("../common/cred.zig");
const tls_http = @import("../common/tls_http.zig");
const oauth = @import("oauth.zig");
const upload = @import("upload.zig");
const state_mod = @import("state.zig");

const EXIT_OK: i32 = 0;
const EXIT_FAIL: i32 = 1;
const EXIT_ARGS: i32 = 2;

const PATH_BUF: usize = 512;
const CRASH_BUF: usize = 4096;
const NET_ARENA_BYTES: usize = 8 * 1024 * 1024;
const WORK_ARENA_BYTES: usize = 4 * 1024 * 1024;
const AUTH_ARENA_BYTES: usize = 2 * 1024 * 1024;
const MAX_FRAMES: usize = 32;

const MSG_NO_CLIENT: []const u8 = "z98up: client not set\n";
const MSG_BAD_CLIENT: []const u8 = "z98up: bad client\n";
const MSG_BAD_TOKEN: []const u8 = "z98up: bad refresh token\n";
const MSG_CRED: []const u8 = "z98up: credential error\n";
const MSG_FILE: []const u8 = "z98up: cannot read file\n";
const MSG_EMPTY: []const u8 = "z98up: empty file\n";
const MSG_DENIED: []const u8 = "z98up: access denied\n";
const MSG_EXPIRED: []const u8 = "z98up: device code expired\n";
const MSG_AUTH: []const u8 = "z98up: login failed\n";
const MSG_UPLOAD: []const u8 = "z98up: upload failed\n";
const MSG_SESSION: []const u8 = "z98up: upload session lost\n";
const MSG_NETWORK: []const u8 = "z98up: network failed\n";
const MSG_OOM: []const u8 = "z98up: out of memory\n";
const MSG_QR: []const u8 = "z98up: qr write failed\n";
const MSG_CLIENT_SAVED: []const u8 = "z98up: client saved\n";
const MSG_TOKEN_SAVED: []const u8 = "z98up: refresh token saved\n";
const MSG_FORGOT: []const u8 = "z98up: credentials forgotten\n";

var g_base_buf: [PATH_BUF]u8 = undefined;
var g_base_len: usize = 0;
var g_cred_path: [PATH_BUF]u8 = undefined;
var g_cred_len: usize = 0;
var g_client_path: [PATH_BUF]u8 = undefined;
var g_client_len: usize = 0;
var g_state_path: [PATH_BUF]u8 = undefined;
var g_state_len: usize = 0;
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
    writeStr("usage: z98up --youtube <file>\n");
    writeStr("       z98up --set-client <id>:<secret>\n");
    writeStr("       z98up --paste-refresh-token <token>\n");
    writeStr("       z98up --forget\n");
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
    var p: [PATH_BUF]u8 = undefined;
    if (joinPath(g_base_buf[0..g_base_len], state_mod.CRED_FILE, p[0..])) |v| {
        g_cred_len = copyTo(g_cred_path[0..], v);
    }
    if (joinPath(g_base_buf[0..g_base_len], state_mod.CLIENT_FILE, p[0..])) |v| {
        g_client_len = copyTo(g_client_path[0..], v);
    }
    if (joinPath(g_base_buf[0..g_base_len], state_mod.STATE_FILE, p[0..])) |v| {
        g_state_len = copyTo(g_state_path[0..], v);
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

fn openRealAdapter(state_ptr: *void, url: []const u8) http.HttpError!http.HttpTransport {
    const f: *tls_http.TransportFactory = @ptrCast(*tls_http.TransportFactory, state_ptr);
    return f.open_fn(f.state, url) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.ConnectFailed;
    };
}

fn printable(value: []const u8, allow_space: bool) bool {
    var i: usize = 0;
    while (i < value.len) : (i += 1) {
        const c = value[i];
        if (c < 32 or c > 126) return false;
        if (!allow_space and c == ' ') return false;
    }
    return true;
}

fn splitClient(value: []const u8, id: *[]const u8, secret: *[]const u8) bool {
    var colon: usize = value.len;
    var i: usize = 0;
    while (i < value.len) : (i += 1) {
        const c = value[i];
        if (c < 32 or c > 126) return false;
        if (c == ':' and colon == value.len) colon = i;
    }
    if (colon == 0 or colon == value.len or colon + 1 == value.len) return false;
    id.* = value[0..colon];
    secret.* = value[colon + 1 ..];
    return true;
}

fn setClient(arg: []const u8) i32 {
    var id: []const u8 = undefined;
    var secret: []const u8 = undefined;
    if (!splitClient(arg, &id, &secret)) {
        writeStr(MSG_BAD_CLIENT);
        return EXIT_FAIL;
    }
    if (arg.len > cred.SLOT_BYTES) {
        writeStr(MSG_BAD_CLIENT);
        return EXIT_FAIL;
    }
    var slot: cred.CredentialSlot = undefined;
    state_mod.saveClient(&slot, g_client_path[0..g_client_len], arg) catch {
        writeStr(MSG_CRED);
        return EXIT_FAIL;
    };
    writeStr(MSG_CLIENT_SAVED);
    return EXIT_OK;
}

fn pasteRefreshToken(arg: []const u8) i32 {
    if (arg.len == 0 or arg.len > cred.SLOT_BYTES or !printable(arg, false)) {
        writeStr(MSG_BAD_TOKEN);
        return EXIT_FAIL;
    }
    var slot: cred.CredentialSlot = undefined;
    state_mod.saveRefreshToken(&slot, g_cred_path[0..g_cred_len], arg) catch {
        writeStr(MSG_CRED);
        return EXIT_FAIL;
    };
    writeStr(MSG_TOKEN_SAVED);
    return EXIT_OK;
}

fn forgetAll() i32 {
    var cslot: cred.CredentialSlot = undefined;
    cslot.len = 0;
    state_mod.loadClient(&cslot, g_client_path[0..g_client_len]) catch {};
    cred.forget(&cslot, g_client_path[0..g_client_len]);

    var rslot: cred.CredentialSlot = undefined;
    rslot.len = 0;
    state_mod.loadRefreshToken(&rslot, g_cred_path[0..g_cred_len]) catch {};
    cred.forget(&rslot, g_cred_path[0..g_cred_len]);

    state_mod.clear(g_state_path[0..g_state_len]);
    writeStr(MSG_FORGOT);
    return EXIT_OK;
}

fn mapOAuth(e: oauth.OAuthError) i32 {
    if (e == error.AccessDenied) {
        writeStr(MSG_DENIED);
    } else if (e == error.ExpiredToken) {
        writeStr(MSG_EXPIRED);
    } else if (e == error.InvalidClient or e == error.InvalidGrant or e == error.BadClient) {
        writeStr(MSG_AUTH);
    } else if (e == error.OutOfMemory) {
        writeStr(MSG_OOM);
    } else {
        writeStr(MSG_NETWORK);
    }
    return EXIT_FAIL;
}

fn mapUpload(e: upload.UploadError) i32 {
    if (e == error.EmptyFile) {
        writeStr(MSG_EMPTY);
    } else if (e == error.BadFile or e == error.OpenFailed or e == error.SizeFailed or e == error.ReadFailed) {
        writeStr(MSG_FILE);
    } else if (e == error.SessionLost) {
        writeStr(MSG_SESSION);
    } else if (e == error.OutOfMemory) {
        writeStr(MSG_OOM);
    } else if (e == error.HttpFailed) {
        writeStr(MSG_NETWORK);
    } else {
        writeStr(MSG_UPLOAD);
    }
    return EXIT_FAIL;
}

fn printDeviceCode(dc: *const oauth.DeviceCode) bool {
    writeStr("z98up: open ");
    writeStr(dc.verification_url[0..dc.verification_url_len]);
    writeStr("\n");
    var banner_buf: [512]u8 = undefined;
    const banner = oauth.bannerUserCode(dc.user_code[0..dc.user_code_len], banner_buf[0..]);
    if (banner) |b| writeStr(b);
    var q: upload.QrOut = undefined;
    if (!upload.writeQr(dc.verification_url[0..dc.verification_url_len], g_qr_base[0..g_qr_base_len], &q)) {
        writeStr(MSG_QR);
        return false;
    }
    writeStr("qr: ");
    writeStr(q.path[0..q.len]);
    writeStr("\n");
    return true;
}

fn publish(path: []const u8) i32 {
    var client_slot: cred.CredentialSlot = undefined;
    state_mod.loadClient(&client_slot, g_client_path[0..g_client_len]) catch {
        writeStr(MSG_NO_CLIENT);
        return EXIT_FAIL;
    };
    if (client_slot.len == 0) {
        writeStr(MSG_NO_CLIENT);
        return EXIT_FAIL;
    }
    var client_id: []const u8 = undefined;
    var client_secret: []const u8 = undefined;
    if (!splitClient(client_slot.bytes[0..client_slot.len], &client_id, &client_secret)) {
        writeStr(MSG_BAD_CLIENT);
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
    const work_ptr = std.gpa.gpaAlloc(&g, WORK_ARENA_BYTES, 8) orelse {
        _ = std.gpa.gpaFree(&g, net_ptr);
        writeStr(MSG_OOM);
        return EXIT_FAIL;
    };
    var work_arena = arena_mod.init(work_ptr[0..WORK_ARENA_BYTES]);
    const auth_ptr = std.gpa.gpaAlloc(&g, AUTH_ARENA_BYTES, 8) orelse {
        _ = std.gpa.gpaFree(&g, work_ptr);
        _ = std.gpa.gpaFree(&g, net_ptr);
        writeStr(MSG_OOM);
        return EXIT_FAIL;
    };
    var auth_arena = arena_mod.init(auth_ptr[0..AUTH_ARENA_BYTES]);

    var identity: state_mod.Identity = undefined;
    upload.inspectFile(path, &work_arena, &identity) catch |e| {
        _ = std.gpa.gpaFree(&g, auth_ptr);
        _ = std.gpa.gpaFree(&g, work_ptr);
        _ = std.gpa.gpaFree(&g, net_ptr);
        return mapUpload(e);
    };

    var persisted = state_mod.empty();
    state_mod.load(&work_arena, g_state_path[0..g_state_len], &persisted) catch {};
    if (persisted.session_len > 0 and !state_mod.matches(&persisted, &identity)) {
        state_mod.clearSession(&persisted);
        state_mod.clear(g_state_path[0..g_state_len]);
    }

    var rf: tls_http.RealFactory = undefined;
    tls_http.realFactoryInit(&rf, &net_arena);
    var factory = http.TransportFactory{
        .state = @ptrCast(*void, &rf.factory),
        .open_fn = openRealAdapter,
    };

    var refresh_slot: cred.CredentialSlot = undefined;
    refresh_slot.len = 0;
    state_mod.loadRefreshToken(&refresh_slot, g_cred_path[0..g_cred_len]) catch {
        refresh_slot.len = 0;
    };
    const have_refresh = refresh_slot.len > 0;

    var token: oauth.Token = undefined;
    token.access_len = 0;
    var have_access = false;
    if (have_refresh) {
        oauth.refreshSession(&factory, client_id, client_secret,
            refresh_slot.bytes[0..refresh_slot.len], &work_arena, &auth_arena, &token) catch {};
        if (token.access_len > 0) {
            have_access = true;
            if (token.refresh_len > 0) {
                var saved: cred.CredentialSlot = undefined;
                state_mod.saveRefreshToken(&saved, g_cred_path[0..g_cred_len],
                    token.refresh_token[0..token.refresh_len]) catch {};
            }
        }
    }

    if (!have_access) {
        var dc: oauth.DeviceCode = undefined;
        oauth.requestDeviceCode(&factory, client_id, &work_arena, &auth_arena, &dc) catch |e| {
            _ = std.gpa.gpaFree(&g, auth_ptr);
            _ = std.gpa.gpaFree(&g, work_ptr);
            _ = std.gpa.gpaFree(&g, net_ptr);
            return mapOAuth(e);
        };
        if (!printDeviceCode(&dc)) {
            _ = std.gpa.gpaFree(&g, auth_ptr);
            _ = std.gpa.gpaFree(&g, work_ptr);
            _ = std.gpa.gpaFree(&g, net_ptr);
            return EXIT_FAIL;
        }
        oauth.pollDeviceToken(&factory, client_id, client_secret,
            dc.device_code[0..dc.device_code_len], dc.interval, dc.expires_in,
            &work_arena, &auth_arena, &token) catch |e| {
            _ = std.gpa.gpaFree(&g, auth_ptr);
            _ = std.gpa.gpaFree(&g, work_ptr);
            _ = std.gpa.gpaFree(&g, net_ptr);
            return mapOAuth(e);
        };
        have_access = true;
        if (token.refresh_len > 0) {
            var saved: cred.CredentialSlot = undefined;
            state_mod.saveRefreshToken(&saved, g_cred_path[0..g_cred_len],
                token.refresh_token[0..token.refresh_len]) catch {};
        }
    }

    arena_mod.reset(&work_arena);
    arena_mod.reset(&auth_arena);
    var outcome: upload.Outcome = undefined;
    var rc: i32 = EXIT_OK;
    upload.uploadFile(&factory, token.access_token[0..token.access_len], path,
        &identity, &persisted, g_state_path[0..g_state_len], &auth_arena, &work_arena,
        &outcome) catch |e| {
        rc = mapUpload(e);
    };

    _ = std.gpa.gpaFree(&g, auth_ptr);
    _ = std.gpa.gpaFree(&g, work_ptr);
    _ = std.gpa.gpaFree(&g, net_ptr);
    if (rc != EXIT_OK) return rc;

    writeStr("z98up: uploaded ");
    writeStr(outcome.video_id[0..outcome.video_id_len]);
    writeStr("\nvideo: ");
    writeStr(outcome.video_url[0..outcome.video_url_len]);
    writeStr("\n");
    var qbuf: [256]u8 = undefined;
    const q = upload.quotaText(qbuf[0..]);
    writeStr(q);
    writeStr("\n");
    return EXIT_OK;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    std.os.initArgs(argc, argv);
    setBase();
    setCrashPaths();
    std.debug.setTrapHandler(crashHandler);
    cred.installCrashRedaction();

    if (g_cred_len == 0 or g_client_len == 0 or g_state_len == 0) {
        usage();
        std.os.exit(EXIT_ARGS);
    }
    if (std.os.argc() == 2) {
        if (eq(std.os.argv(1), "--forget")) {
            std.os.exit(forgetAll());
        }
        usage();
        std.os.exit(EXIT_ARGS);
    }
    if (std.os.argc() == 3) {
        const a1 = std.os.argv(1);
        if (eq(a1, "--youtube")) {
            std.os.exit(publish(std.os.argv(2)));
        }
        if (eq(a1, "--set-client")) {
            std.os.exit(setClient(std.os.argv(2)));
        }
        if (eq(a1, "--paste-refresh-token")) {
            std.os.exit(pasteRefreshToken(std.os.argv(2)));
        }
    }
    usage();
    std.os.exit(EXIT_ARGS);
}
