// dav_client.zig — z98dav application-level WebDAV client wrapper.
//
// Wraps the frozen std_dav protocol module with app-owned streaming file I/O,
// std_path83 local destination sanitization/reserveUnique collisions, and
// progress notifications. All wire parsing/HTTP/redirect/auth behavior stays in
// std_dav; this module never parses response bytes and never logs credentials.

const std = @import("std");

const file_mod = @import("std_file.zig");
const http = @import("std_http.zig");
const dav = @import("std_dav.zig");
const path83 = @import("std_path83.zig");

pub const LISTING_LIMIT: usize = 65536;
pub const APP_PEAK_LIMIT: usize = 1048576;

pub const AppError = error{
    OutOfMemory,
    HttpFailed,
    BadResponse,
    RedirectDenied,
    TooManyEntries,
    EntryTooLarge,
    InvalidPath,
    Conflict,
    AuthRequired,
    LocalIo,
    Partial,
};

pub const Progress = struct {
    ctx: *void,
    emit_fn: fn (*void, []const u8, u64) void,
};

fn mapDav(e: dav.DavError) AppError {
    if (e == error.OutOfMemory) return error.OutOfMemory;
    if (e == error.HttpFailed) return error.HttpFailed;
    if (e == error.BadResponse) return error.BadResponse;
    if (e == error.RedirectDenied) return error.RedirectDenied;
    if (e == error.TooManyEntries) return error.TooManyEntries;
    if (e == error.EntryTooLarge) return error.EntryTooLarge;
    if (e == error.InvalidPath) return error.InvalidPath;
    if (e == error.Conflict) return error.Conflict;
    return error.AuthRequired;
}

fn mapPath(e: path83.PathError) AppError {
    if (e == error.OutOfMemory) return error.OutOfMemory;
    return error.InvalidPath;
}

fn tick(p: *const Progress, op: []const u8, n: u64) void {
    p.emit_fn(p.ctx, op, n);
}

pub fn createAuth(ar: *std.arena.Arena, user: []const u8, pass: []const u8) AppError![]const u8 {
    return http.basicAuthValue(ar, user, pass) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.OutOfMemory;
    };
}

pub fn initClient(ar: *std.arena.Arena, base_url: []const u8, auth_value: []const u8, factory: *http.TransportFactory) AppError!dav.Client {
    return dav.clientInit(ar, base_url, auth_value, factory) catch |e| return mapDav(e);
}

pub fn listEntries(c: *dav.Client, path: []const u8, sink: *dav.EntrySink) AppError!void {
    dav.propfindDepth1(c, path, sink) catch |e| return mapDav(e);
}

pub fn mkcol(c: *dav.Client, path: []const u8) AppError!void {
    dav.mkcol(c, path) catch |e| return mapDav(e);
}

pub fn remove(c: *dav.Client, path: []const u8) AppError!void {
    dav.delete(c, path, "") catch |e| return mapDav(e);
}

pub fn move(c: *dav.Client, src: []const u8, dst: []const u8, overwrite: bool) AppError!void {
    dav.move(c, src, dst, overwrite) catch |e| return mapDav(e);
}

const DownloadSink = struct {
    f: *file_mod.File,
    wrote_any: bool,
    write_err: bool,
    total: u64,
    progress: *const Progress,
};

fn downloadWrite(state: *void, data: []const u8) http.HttpError!void {
    var ds: *DownloadSink = @ptrCast(*DownloadSink, state);
    var off: usize = 0;
    while (off < data.len) {
        const w = file_mod.write(ds.f, data[off..]) catch {
            ds.write_err = true;
            return error.ConnectFailed;
        };
        if (w == 0) {
            ds.write_err = true;
            return error.ConnectFailed;
        }
        off += w;
    }
    if (data.len > 0) ds.wrote_any = true;
    ds.total += @intCast(u64, data.len);
    tick(ds.progress, "get", ds.total);
    return;
}

// Reserve/sanitize the destination through std_path83.reserveUnique, then
// stream the GET body directly to the local file. On any error the partial
// destination file is removed and the failure is classified local vs partial
// vs protocol.
pub fn getToFile(c: *dav.Client, remote: []const u8, dir: []const u8, base: []const u8,
    out_path: []u8, out_len: *usize, progress: *const Progress) AppError!void
{
    var i: usize = 0;
    while (i < out_path.len) : (i += 1) out_path[i] = 0;
    path83.reserveUnique(dir, base, out_path) catch |e| return mapPath(e);
    var plen: usize = 0;
    while (plen < out_path.len and out_path[plen] != 0) : (plen += 1) {}
    if (plen == 0) return error.InvalidPath;
    const path = out_path[0..plen];

    var f = file_mod.open(c.arena, path, file_mod.Mode.Write) catch return error.LocalIo;
    var ds = DownloadSink{
        .f = &f,
        .wrote_any = false,
        .write_err = false,
        .total = 0,
        .progress = progress,
    };
    var rs = http.ResponseSink{ .state = @ptrCast(*void, &ds), .write_fn = downloadWrite };
    var head: http.Response = undefined;
    var empty_headers: [1]http.Header = undefined;
    dav.getToSink(c, remote, empty_headers[0..0], &rs, &head) catch |e| {
        file_mod.close(&f);
        file_mod.remove(path) catch {};
        if (ds.write_err) return error.LocalIo;
        if (ds.wrote_any) return error.Partial;
        return mapDav(e);
    };
    file_mod.close(&f);
    out_len.* = plen;
    return;
}

const UploadSource = struct {
    f: *file_mod.File,
    total: u64,
    io_err: bool,
    progress: *const Progress,
};

fn uploadRead(state: *void, dst: []u8) http.HttpError!usize {
    var us: *UploadSource = @ptrCast(*UploadSource, state);
    if (dst.len == 0) return 0;
    var want = dst.len;
    if (want > 65536) want = 65536;
    const n = file_mod.read(us.f, dst[0..want]) catch {
        us.io_err = true;
        return error.ConnectFailed;
    };
    if (n == 0) return 0;
    us.total += @intCast(u64, n);
    tick(us.progress, "put", us.total);
    return n;
}

fn regularFileSize(ar: *std.arena.Arena, path: []const u8, out_size: *u64) bool {
    var f = file_mod.open(ar, path, file_mod.Mode.Read) catch return false;
    const sz = file_mod.size(&f) catch {
        file_mod.close(&f);
        return false;
    };
    if (sz < 0) {
        file_mod.close(&f);
        return false;
    }
    var probe: [1]u8 = undefined;
    _ = file_mod.read(&f, probe[0..]) catch {
        file_mod.close(&f);
        return false;
    };
    file_mod.close(&f);
    out_size.* = @intCast(u64, sz);
    return true;
}

// Validate an existing regular local source file and stream it as the PUT
// body via std_dav.putFromSource (no whole-file allocation).
pub fn putFromFile(c: *dav.Client, local: []const u8, remote: []const u8, progress: *const Progress) AppError!void {
    var size: u64 = 0;
    if (!regularFileSize(c.arena, local, &size)) return error.InvalidPath;
    var f = file_mod.open(c.arena, local, file_mod.Mode.Read) catch return error.LocalIo;
    var us = UploadSource{ .f = &f, .total = 0, .io_err = false, .progress = progress };
    var src = http.RequestSource{ .state = @ptrCast(*void, &us), .read_fn = uploadRead };
    var resp: http.Response = undefined;
    dav.putFromSource(c, remote, &src, size, "application/octet-stream", "", &resp) catch |e| {
        file_mod.close(&f);
        if (us.io_err) return error.LocalIo;
        if (e == error.HttpFailed and us.total > 0) return error.Partial;
        return mapDav(e);
    };
    file_mod.close(&f);
    return;
}
