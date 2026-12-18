// cli.zig — z98dav command-line parsing, credential/URL policy, and command
// execution over dav_client/std_dav.
//
// Pinned usage: z98dav <sub> [flags] args with
//   ls <remote> | get <remote> <local> | put <local> <remote> |
//   rm <remote> | mkdir <remote> | move <src-remote> <dst-remote>
// Flags: --url, --cred FILE, --depth N (1), --overwrite; --recursive is
// rejected as a usage error. Env: Z98DAV_URL, Z98DAV_CRED. Credential file is
// an INI [dav] body (url/user/pass), loaded through common/cred.zig with a
// plain-INI fallback; passwords are never written to stdout/stderr.
//
// Exit codes: 0 success; 1 local/transfer failure; 2 bad args/path;
// 3 auth/transport/HTTP status; 4 partial/rejected.

const std = @import("std");
const file_mod = @import("std_file.zig");
const http = @import("std_http.zig");
const dav = @import("std_dav.zig");
const time_mod = @import("std_time.zig");
const common_cli = @import("../common/cli.zig");
const common_ini = @import("../common/ini.zig");
const cred = @import("../common/cred.zig");
const dav_client = @import("dav_client.zig");

pub const Output = struct {
    ctx: *void,
    out_fn: fn (*void, []const u8) void,
    err_fn: fn (*void, []const u8) void,
    tty: bool,
};

const EXIT_OK: i32 = 0;
const EXIT_LOCAL: i32 = 1;
const EXIT_USAGE: i32 = 2;
const EXIT_AUTH: i32 = 3;
const EXIT_PARTIAL: i32 = 4;

const CRED_BUF: usize = 2048;

const USAGE: []const u8 = "usage: z98dav <sub> [flags] args\n  ls <remote> [--depth N]\n  get <remote> <local>\n  put <local> <remote>\n  rm <remote>\n  mkdir <remote>\n  move [--overwrite] <src-remote> <dst-remote>\nflags: --url URL --cred FILE (env Z98DAV_URL Z98DAV_CRED)\n";

const Options = struct {
    sub: []const u8,
    arg1: []const u8,
    arg2: []const u8,
    url_flag: []const u8,
    url_flag_set: bool,
    cred_flag: []const u8,
    cred_flag_set: bool,
    depth: u32,
    depth_set: bool,
    overwrite: bool,
};

const CredData = struct {
    url: []const u8,
    user: []const u8,
    pass: []const u8,
    has_url: bool,
    has_user: bool,
    has_pass: bool,
};

const ListCtx = struct {
    out: *Output,
    count: u32,
};

const DestParts = struct {
    dir: []const u8,
    base: []const u8,
    ok: bool,
};

fn eq(a: []const u8, b: []const u8) bool {
    return common_cli.eq(a, b);
}

fn startsWith(s: []const u8, p: []const u8) bool {
    if (p.len > s.len) return false;
    return eq(s[0..p.len], p);
}

fn endsWithSep(s: []const u8) bool {
    if (s.len == 0) return false;
    const c = s[s.len - 1];
    return c == '/' or c == '\\';
}

fn formatU64(v: u64, out: []u8) []const u8 {
    var tmp: [20]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (x > 0) : (x /= 10) {
            tmp[n] = @intCast(u8, '0' + x % 10);
            n += 1;
        }
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        out[i] = tmp[n - 1 - i];
    }
    return out[0..n];
}

fn expectedArgs(sub: []const u8) i32 {
    if (eq(sub, "ls")) return 1;
    if (eq(sub, "get")) return 2;
    if (eq(sub, "put")) return 2;
    if (eq(sub, "rm")) return 1;
    if (eq(sub, "mkdir")) return 1;
    if (eq(sub, "move")) return 2;
    return -1;
}

fn parseArgs(args: []const []const u8, opts: *Options, errmsg: *[]const u8) bool {
    opts.sub = "";
    opts.arg1 = "";
    opts.arg2 = "";
    opts.url_flag = "";
    opts.url_flag_set = false;
    opts.cred_flag = "";
    opts.cred_flag_set = false;
    opts.depth = 1;
    opts.depth_set = false;
    opts.overwrite = false;
    if (args.len == 0) {
        errmsg.* = "missing subcommand";
        return false;
    }
    const sub = args[0];
    const need_i = expectedArgs(sub);
    if (need_i < 0) {
        errmsg.* = "unknown subcommand";
        return false;
    }
    const need: usize = @intCast(usize, need_i);
    opts.sub = sub;
    var pos: usize = 0;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (eq(a, "--url")) {
            if (i + 1 >= args.len) {
                errmsg.* = "missing value for --url";
                return false;
            }
            i += 1;
            opts.url_flag = args[i];
            opts.url_flag_set = true;
        } else if (startsWith(a, "--url=")) {
            opts.url_flag = a[6..];
            opts.url_flag_set = true;
        } else if (eq(a, "--cred")) {
            if (i + 1 >= args.len) {
                errmsg.* = "missing value for --cred";
                return false;
            }
            i += 1;
            opts.cred_flag = args[i];
            opts.cred_flag_set = true;
        } else if (startsWith(a, "--cred=")) {
            opts.cred_flag = a[7..];
            opts.cred_flag_set = true;
        } else if (eq(a, "--depth")) {
            if (i + 1 >= args.len) {
                errmsg.* = "missing value for --depth";
                return false;
            }
            i += 1;
            const dv = common_cli.parseU32(args[i]) orelse {
                errmsg.* = "bad depth";
                return false;
            };
            if (dv != 1) {
                errmsg.* = "unsupported depth (only 1)";
                return false;
            }
            opts.depth = dv;
            opts.depth_set = true;
        } else if (startsWith(a, "--depth=")) {
            const dv = common_cli.parseU32(a[8..]) orelse {
                errmsg.* = "bad depth";
                return false;
            };
            if (dv != 1) {
                errmsg.* = "unsupported depth (only 1)";
                return false;
            }
            opts.depth = dv;
            opts.depth_set = true;
        } else if (eq(a, "--overwrite")) {
            opts.overwrite = true;
        } else if (eq(a, "--recursive")) {
            errmsg.* = "recursive is not supported";
            return false;
        } else if (a.len > 0 and a[0] == '-') {
            errmsg.* = "unknown flag";
            return false;
        } else {
            if (pos >= need) {
                errmsg.* = "too many arguments";
                return false;
            }
            if (pos == 0) opts.arg1 = a else opts.arg2 = a;
            pos += 1;
        }
    }
    if (pos < need) {
        errmsg.* = "missing argument";
        return false;
    }
    if (opts.depth_set and !eq(opts.sub, "ls")) {
        errmsg.* = "depth only valid for ls";
        return false;
    }
    return true;
}

fn writeErr(out: *Output, msg: []const u8) void {
    out.err_fn(out.ctx, msg);
}

fn wipeBytes(buf: []u8) void {
    var i: usize = 0;
    while (i < buf.len) : (i += 1) buf[i] = 0;
}

// Try common/cred.zig's CRC/rollback state loader first, then accept a plain
// INI file at the same path. Bodies are capped at CRED_BUF.
fn loadCredBody(ar: *std.arena.Arena, path: []const u8, out_body: []u8) ?usize {
    if (path.len == 0) return null;
    var slot: cred.CredentialSlot = undefined;
    slot.len = 0;
    cred.load(&slot, path) catch {
        slot.len = 0;
    };
    if (slot.len > 0) {
        if (slot.len > out_body.len) {
            wipeBytes(slot.bytes[0..slot.len]);
            return null;
        }
        var i: usize = 0;
        while (i < slot.len) : (i += 1) out_body[i] = slot.bytes[i];
        const copied = slot.len;
        wipeBytes(slot.bytes[0..slot.len]);
        return copied;
    }
    var f = file_mod.open(ar, path, file_mod.Mode.Read) catch return null;
    var n: usize = 0;
    while (n < out_body.len) {
        const r = file_mod.read(&f, out_body[n..]) catch {
            file_mod.close(&f);
            return null;
        };
        if (r == 0) break;
        n += r;
    }
    var extra: [1]u8 = undefined;
    const e = file_mod.read(&f, extra[0..]) catch 1;
    file_mod.close(&f);
    if (e != 0) return null;
    return n;
}

fn parseCredBody(body: []const u8, data: *CredData) void {
    data.url = "";
    data.user = "";
    data.pass = "";
    data.has_url = false;
    data.has_user = false;
    data.has_pass = false;
    var in_dav = false;
    var pos: usize = 0;
    while (common_ini.nextLine(body, &pos)) |line| {
        if (common_ini.sectionName(line)) |name| {
            in_dav = eq(name, "dav");
        } else if (in_dav) {
            if (common_ini.splitKeyValue(line)) |kv| {
                if (eq(kv.key, "url")) {
                    data.url = kv.value;
                    data.has_url = kv.value.len > 0;
                } else if (eq(kv.key, "user")) {
                    data.user = kv.value;
                    data.has_user = true;
                } else if (eq(kv.key, "pass")) {
                    data.pass = kv.value;
                    data.has_pass = true;
                }
            }
        }
    }
}

fn pathIsDir(ar: *std.arena.Arena, path: []const u8) bool {
    var d = file_mod.openDir(ar, path) catch return false;
    file_mod.closeDir(&d);
    return true;
}

fn trimTrailingSep(s: []const u8) []const u8 {
    var n = s.len;
    while (n > 0 and (s[n - 1] == '/' or s[n - 1] == '\\')) : (n -= 1) {}
    return s[0..n];
}

fn baseName(path: []const u8) []const u8 {
    var i = path.len;
    while (i > 0) : (i -= 1) {
        if (path[i - 1] == '/' or path[i - 1] == '\\') return path[i..];
    }
    return path[0..];
}

fn splitGetDest(ar: *std.arena.Arena, local: []const u8, remote: []const u8) DestParts {
    var bad = DestParts{ .dir = "", .base = "", .ok = false };
    if (local.len == 0 or remote.len == 0) return bad;
    var dir_only = endsWithSep(local);
    if (!dir_only and pathIsDir(ar, local)) dir_only = true;
    if (dir_only) {
        const d = trimTrailingSep(local);
        const b = baseName(remote);
        if (d.len == 0 or b.len == 0) return bad;
        return DestParts{ .dir = d, .base = b, .ok = true };
    }
    var sep: usize = local.len;
    var i: usize = local.len;
    while (i > 0) : (i -= 1) {
        const c = local[i - 1];
        if (c == '/' or c == '\\') {
            sep = i - 1;
            break;
        }
    }
    if (sep == local.len) {
        const b = baseName(remote);
        if (b.len == 0) return bad;
        return DestParts{ .dir = local, .base = b, .ok = true };
    }
    const b = local[sep + 1 ..];
    if (b.len == 0) return bad;
    var d = local[0..sep];
    if (sep == 0) d = "/";
    return DestParts{ .dir = d, .base = b, .ok = true };
}

fn displayDate(raw: []const u8) []const u8 {
    if (raw.len == 0) return raw;
    if (time_mod.parseRfc1123HttpDate(raw) != null) return raw;
    return raw;
}

fn emitEntry(state: *void, e: *const dav.Entry) dav.DavError!void {
    var lc: *ListCtx = @ptrCast(*ListCtx, state);
    lc.out.out_fn(lc.out.ctx, e.name);
    lc.out.out_fn(lc.out.ctx, "\t");
    var nb: [20]u8 = undefined;
    lc.out.out_fn(lc.out.ctx, formatU64(e.size, nb[0..]));
    lc.out.out_fn(lc.out.ctx, "\t");
    lc.out.out_fn(lc.out.ctx, displayDate(e.modified));
    lc.out.out_fn(lc.out.ctx, "\n");
    lc.count += 1;
    return;
}

fn progressOut(ctx: *void, op: []const u8, total: u64) void {
    var o: *Output = @ptrCast(*Output, ctx);
    if (!o.tty) return;
    o.err_fn(o.ctx, "z98dav: ");
    o.err_fn(o.ctx, op);
    o.err_fn(o.ctx, " ");
    var nb: [20]u8 = undefined;
    o.err_fn(o.ctx, formatU64(total, nb[0..]));
    o.err_fn(o.ctx, " bytes\n");
}

fn failApp(out: *Output, e: dav_client.AppError) i32 {
    var code: i32 = EXIT_AUTH;
    var msg: []const u8 = "z98dav: transport failed\n";
    if (e == error.OutOfMemory) {
        msg = "z98dav: out of memory\n";
        code = EXIT_LOCAL;
    } else if (e == error.LocalIo) {
        msg = "z98dav: local I/O failed\n";
        code = EXIT_LOCAL;
    } else if (e == error.InvalidPath) {
        msg = "z98dav: invalid path\n";
        code = EXIT_USAGE;
    } else if (e == error.AuthRequired) {
        msg = "z98dav: authentication required\n";
        code = EXIT_AUTH;
    } else if (e == error.HttpFailed) {
        msg = "z98dav: transport failed\n";
        code = EXIT_AUTH;
    } else if (e == error.BadResponse) {
        msg = "z98dav: server error\n";
        code = EXIT_AUTH;
    } else if (e == error.RedirectDenied) {
        msg = "z98dav: redirect denied\n";
        code = EXIT_AUTH;
    } else if (e == error.EntryTooLarge) {
        msg = "z98dav: entry too large\n";
        code = EXIT_AUTH;
    } else if (e == error.TooManyEntries) {
        msg = "z98dav: too many entries\n";
        code = EXIT_PARTIAL;
    } else if (e == error.Conflict) {
        msg = "z98dav: conflict\n";
        code = EXIT_PARTIAL;
    } else if (e == error.Partial) {
        msg = "z98dav: partial result\n";
        code = EXIT_PARTIAL;
    }
    writeErr(out, msg);
    return code;
}

fn usageError(out: *Output, msg: []const u8) i32 {
    writeErr(out, "z98dav: ");
    writeErr(out, msg);
    writeErr(out, "\n");
    writeErr(out, USAGE);
    return EXIT_USAGE;
}

pub fn loadAndPrepareAuth(
    arena: *std.arena.Arena, cred_path: []const u8,
    url_flag: []const u8, url_flag_set: bool,
    env_url: []const u8, env_url_set: bool,
    out: *Output,
    cred_body: []u8, url_buf: []u8, url_len: *usize, out_auth: *[]const u8) i32
{
    var cred_len: usize = 0;
    if (loadCredBody(arena, cred_path, cred_body)) |v| {
        cred_len = v;
    } else {
        wipeBytes(cred_body);
        writeErr(out, "z98dav: missing credentials\n");
        return EXIT_AUTH;
    }
    var cr: CredData = undefined;
    parseCredBody(cred_body[0..cred_len], &cr);
    if (!cr.has_user or !cr.has_pass or cr.user.len == 0 or cr.pass.len == 0) {
        wipeBytes(cred_body[0..cred_len]);
        writeErr(out, "z98dav: missing credentials\n");
        return EXIT_AUTH;
    }

    var url: []const u8 = "";
    if (url_flag_set and url_flag.len > 0) {
        url = url_flag;
    } else if (env_url_set and env_url.len > 0) {
        url = env_url;
    } else if (cr.has_url) {
        url = cr.url;
    }
    if (url.len == 0) {
        wipeBytes(cred_body[0..cred_len]);
        writeErr(out, "z98dav: missing url\n");
        return EXIT_USAGE;
    }
    if (!startsWith(url, "http://") and !startsWith(url, "https://")) {
        wipeBytes(cred_body[0..cred_len]);
        writeErr(out, "z98dav: bad url\n");
        return EXIT_USAGE;
    }
    if (url.len > url_buf.len) {
        wipeBytes(cred_body[0..cred_len]);
        writeErr(out, "z98dav: bad url\n");
        return EXIT_USAGE;
    }
    var j: usize = 0;
    while (j < url.len) : (j += 1) url_buf[j] = url[j];

    cred.registerRedactionSecret(cred_body[0..cred_len]);
    cred.registerRedactionSecret(cr.pass);
    const auth = dav_client.createAuth(arena, cr.user, cr.pass) catch |e| {
        wipeBytes(cred_body[0..cred_len]);
        return failApp(out, e);
    };
    wipeBytes(cred_body[0..cred_len]);
    url_len.* = url.len;
    out_auth.* = auth;
    return EXIT_OK;
}

pub fn run(args: []const []const u8, env_url: []const u8, env_url_set: bool,
    env_cred: []const u8, env_cred_set: bool, default_cred_path: []const u8,
    factory: *http.TransportFactory, arena: *std.arena.Arena, out: *Output) i32
{
    var opts: Options = undefined;
    var perr: []const u8 = "usage error";
    if (!parseArgs(args, &opts, &perr)) return usageError(out, perr);

    var cred_path: []const u8 = default_cred_path;
    if (env_cred_set and env_cred.len > 0) cred_path = env_cred;
    if (opts.cred_flag_set) cred_path = opts.cred_flag;
    var cred_body: [CRED_BUF]u8 = undefined;
    var url_buf: [CRED_BUF]u8 = undefined;
    var url_len: usize = 0;
    var auth: []const u8 = "";
    const prep_rc = loadAndPrepareAuth(arena, cred_path,
        opts.url_flag, opts.url_flag_set, env_url, env_url_set, out,
        cred_body[0..], url_buf[0..], &url_len, &auth);
    if (prep_rc != EXIT_OK) return prep_rc;
    var client = dav_client.initClient(arena, url_buf[0..url_len], auth, factory) catch |e| {
        return failApp(out, e);
    };
    var prog = dav_client.Progress{ .ctx = @ptrCast(*void, out), .emit_fn = progressOut };

    if (eq(opts.sub, "ls")) {
        var lc = ListCtx{ .out = out, .count = 0 };
        var sink = dav.EntrySink{ .ctx = @ptrCast(*void, &lc), .emit_fn = emitEntry };
        dav_client.listEntries(&client, opts.arg1, &sink) catch |e| {
            if (lc.count > 0) {
                writeErr(out, "z98dav: partial listing\n");
                return EXIT_PARTIAL;
            }
            return failApp(out, e);
        };
        return EXIT_OK;
    }

    if (eq(opts.sub, "get")) {
        if (opts.arg1.len == 0 or opts.arg2.len == 0 or endsWithSep(opts.arg1)) {
            return usageError(out, "recursive directory download unsupported");
        }
        const dest = splitGetDest(arena, opts.arg2, opts.arg1);
        if (!dest.ok) return usageError(out, "bad local destination");
        var pathbuf: [1024]u8 = undefined;
        var plen: usize = 0;
        dav_client.getToFile(&client, opts.arg1, dest.dir, dest.base, pathbuf[0..], &plen, &prog) catch |e| {
            return failApp(out, e);
        };
        return EXIT_OK;
    }

    if (eq(opts.sub, "put")) {
        if (opts.arg1.len == 0 or opts.arg2.len == 0 or endsWithSep(opts.arg2)) {
            return usageError(out, "bad put path");
        }
        dav_client.putFromFile(&client, opts.arg1, opts.arg2, &prog) catch |e| {
            return failApp(out, e);
        };
        return EXIT_OK;
    }

    if (eq(opts.sub, "rm")) {
        if (opts.arg1.len == 0) return usageError(out, "missing remote path");
        dav_client.remove(&client, opts.arg1) catch |e| return failApp(out, e);
        return EXIT_OK;
    }

    if (eq(opts.sub, "mkdir")) {
        if (opts.arg1.len == 0) return usageError(out, "missing remote path");
        dav_client.mkcol(&client, opts.arg1) catch |e| return failApp(out, e);
        return EXIT_OK;
    }

    if (eq(opts.sub, "move")) {
        if (opts.arg1.len == 0 or opts.arg2.len == 0) return usageError(out, "missing remote path");
        dav_client.move(&client, opts.arg1, opts.arg2, opts.overwrite) catch |e| return failApp(out, e);
        return EXIT_OK;
    }

    return usageError(out, "unknown subcommand");
}
