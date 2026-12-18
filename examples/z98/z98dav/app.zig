// app.zig — z98dav dual-pane commander state machine and queue executor.
//
// App-only module over frozen std_dav / std_ui / std_path83 / cred. Owns local
// and remote pane loading, modal lifecycles (Connect/Conflict/prompt/Delete/
// Quit/F1 keymap), key dispatch, serialized blocking transfers with cooperative
// RequestSource/ResponseSink cancellation + 120 s idle timeout, rolling 5 s
// throughput, failed-transfer retention/retry, and conflict overwrite/skip/
// rename/apply-all policy.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const http = @import("std_http.zig");
const time_mod = @import("std_time.zig");
const dav = @import("std_dav.zig");
const std_ui = @import("std_ui.zig");
const std_ui_keys = @import("std_ui_keys.zig");
const path83 = @import("std_path83.zig");
const ui_app = @import("../common/ui_app.zig");
const ui_replay = @import("../common/ui_replay.zig");
const cred = @import("../common/cred.zig");
const dav_client = @import("dav_client.zig");
const queue = @import("queue.zig");
const ui = @import("ui.zig");

@cInclude("<std_os_prelude.h>");
@cInclude("<sys/stat.h>");

pub extern "stdcall" fn CreateDirectoryA(lpPathName: [*]const u8, lpSecurityAttributes: *void) i32;
pub extern "c" fn mkdir(path: [*]const u8, mode: u32) i32;

pub const State = ui.State;

const EmptyHeaders = [1]http.Header;
const RemoteListCtx = struct {
    s: *State,
    truncated: bool,
};

const UploadCtx = struct {
    s: *State,
    t: *queue.Transfer,
    f: *file_mod.File,
    io_err: bool,
    timeout: bool,
};

const DownloadCtx = struct {
    s: *State,
    t: *queue.Transfer,
    f: *file_mod.File,
    io_err: bool,
    timeout: bool,
};

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}


fn startsWith(s: []const u8, p: []const u8) bool {
    if (p.len > s.len) return false;
    var i: usize = 0;
    while (i < p.len) : (i += 1) {
        if (s[i] != p[i]) return false;
    }
    return true;
}

fn eqAscii(a: []const u8, b: []const u8) bool {
    return ui.eqBytes(a, b);
}

fn eqNoCase(a: []const u8, b: []const u8) bool {
    return ui.eqNoCase(a, b);
}

fn joinLocal(dir: []const u8, name: []const u8, out: []u8) ?[]const u8 {
    const sep: u8 = if (@isWindows()) '\\' else '/';
    var need_sep = false;
    if (dir.len > 0 and dir[dir.len - 1] != '/' and dir[dir.len - 1] != '\\') need_sep = true;
    var need = dir.len + name.len;
    if (need_sep) need += 1;
    if (need > out.len) return null;
    var p: usize = 0;
    var i: usize = 0;
    while (i < dir.len) : (i += 1) {
        out[p] = dir[i];
        p += 1;
    }
    if (need_sep) {
        out[p] = sep;
        p += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        out[p] = name[i];
        p += 1;
    }
    return out[0..p];
}

fn joinRemote(dir: []const u8, name: []const u8, out: []u8) ?[]const u8 {
    var need_sep = false;
    if (dir.len > 0 and dir[dir.len - 1] != '/') need_sep = true;
    var need = dir.len + name.len;
    if (need_sep) need += 1;
    if (need > out.len) return null;
    var p: usize = 0;
    var i: usize = 0;
    while (i < dir.len) : (i += 1) {
        out[p] = dir[i];
        p += 1;
    }
    if (need_sep) {
        out[p] = '/';
        p += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        out[p] = name[i];
        p += 1;
    }
    return out[0..p];
}

fn joinLocalC(dir: []const u8, name: []const u8, out: []u8) []const u8 {
    return joinLocal(dir, name, out) orelse out[0..0];
}

fn joinRemoteC(dir: []const u8, name: []const u8, out: []u8) []const u8 {
    return joinRemote(dir, name, out) orelse out[0..0];
}

fn replaceRemoteLeaf(old_path: []const u8, new_name: []const u8, out: []u8) ?[]const u8 {
    var prefix: usize = 0;
    var i: usize = 0;
    while (i < old_path.len) : (i += 1) {
        if (old_path[i] == '/') prefix = i + 1;
    }
    const need = prefix + new_name.len;
    if (need > out.len) return null;
    i = 0;
    while (i < prefix) : (i += 1) out[i] = old_path[i];
    i = 0;
    while (i < new_name.len) : (i += 1) out[prefix + i] = new_name[i];
    return out[0..need];
}

fn baseName(path: []const u8) []const u8 {
    var i: usize = path.len;
    while (i > 0) : (i -= 1) {
        const c = path[i - 1];
        if (c == '/' or c == '\\') return path[i..];
    }
    return path;
}

fn parentPath(path: []const u8, out: []u8) ?[]const u8 {
    var end = path.len;
    while (end > 0 and (path[end - 1] == '/' or path[end - 1] == '\\')) : (end -= 1) {}
    if (end == 0) return null;
    var cut = end;
    while (cut > 0) {
        cut -= 1;
        const c = path[cut];
        if (c == '/' or c == '\\') break;
    }
    if (cut == 0) return null;
    if (cut == 1 and path[0] == '/' ) {
        out[0] = '/';
        return out[0..1];
    }
    if (cut == 2 and path[1] == ':') {
        out[0] = path[0];
        out[1] = ':';
        out[2] = path[2];
        return out[0..3];
    }
    var p: usize = 0;
    while (p < cut and p < out.len) : (p += 1) out[p] = path[p];
    if (p == 0) return null;
    return out[0..p];
}

fn currentRoot(s: *State) []const u8 {
    return s.local_root[0..@intCast(usize, s.local_root_len)];
}

fn currentRemotePath(s: *State) []const u8 {
    return s.remote_path[0..@intCast(usize, s.remote_path_len)];
}

fn activePane(s: *State) *ui.PaneList {
    if (s.active_pane == 1) return &s.right;
    return &s.left;
}

fn otherPane(s: *State) *ui.PaneList {
    if (s.active_pane == 1) return &s.left;
    return &s.right;
}

fn resetArena(s: *State) void {
    arena_mod.reset(s.arena);
}

fn localMkdirOne(path: []const u8) bool {
    if (path.len == 0 or path.len >= 4096) return false;
    if (file_mod.exists(path)) return true;
    var cbuf: [4096]u8 = undefined;
    var i: usize = 0;
    while (i < path.len) : (i += 1) cbuf[i] = path[i];
    cbuf[path.len] = 0;
    if (@isWindows()) {
        return CreateDirectoryA(@ptrCast([*]const u8, &cbuf[0]), nullVoid()) != 0;
    } else {
        return mkdir(@ptrCast([*]const u8, &cbuf[0]), @intCast(u32, 493)) == 0;
    }
}

fn swapPaneEntries(p: *ui.PaneList, a: usize, b: usize) void {
    if (a == b) return;
    const nl = p.name_len[a]; p.name_len[a] = p.name_len[b]; p.name_len[b] = nl;
    const no = p.name_off[a]; p.name_off[a] = p.name_off[b]; p.name_off[b] = no;
    const hl = p.href_len[a]; p.href_len[a] = p.href_len[b]; p.href_len[b] = hl;
    const ho = p.href_off[a]; p.href_off[a] = p.href_off[b]; p.href_off[b] = ho;
    const ll = p.local_len[a]; p.local_len[a] = p.local_len[b]; p.local_len[b] = ll;
    const lo = p.local_off[a]; p.local_off[a] = p.local_off[b]; p.local_off[b] = lo;
    const dc = p.date_code[a]; p.date_code[a] = p.date_code[b]; p.date_code[b] = dc;
    const sz = p.sizes[a]; p.sizes[a] = p.sizes[b]; p.sizes[b] = sz;
    const fl = p.flags[a]; p.flags[a] = p.flags[b]; p.flags[b] = fl;
}

fn sortRealLocal(p: *ui.PaneList, first: usize, count: usize) void {
    var i: usize = first + 1;
    while (i < first + count and i < @intCast(usize, p.count)) : (i += 1) {
        var j = i;
        while (j > first) : (j -= 1) {
            const a = ui.paneName(p, j - 1);
            const b = ui.paneName(p, j);
            if (!lessName(b, a)) break;
            swapPaneEntries(p, j - 1, j);
        }
    }
}

fn lessName(a: []const u8, b: []const u8) bool {
    const min = if (a.len < b.len) a.len else b.len;
    var i: usize = 0;
    while (i < min) : (i += 1) {
        var ca = a[i];
        var cb = b[i];
        if (ca >= 'A' and ca <= 'Z') ca = ca + 32;
        if (cb >= 'A' and cb <= 'Z') cb = cb + 32;
        if (ca < cb) return true;
        if (ca > cb) return false;
    }
    return a.len < b.len;
}

pub fn loadLocal(s: *State) void {
    resetArena(s);
    ui.paneClear(&s.left);
    ui.paneAddParent(&s.left);
    var real_count: usize = 0;
    const root = currentRoot(s);
    if (root.len == 0) {
        ui.paneClear(&s.left);
        ui.paneAddPlaceholder(&s.left, "Local root unset. Ctrl+L root.", true);
        s.left.table.selected = 0;
        return;
    }
    var d = file_mod.openDir(s.arena, root) catch {
        ui.paneClear(&s.left);
        ui.paneAddPlaceholder(&s.left, "Local root unreadable. Ctrl+L root.", true);
        s.left.table.selected = 0;
        return;
    };
    var scratch_buf: [1024]u8 = undefined;
    var scratch = arena_mod.init(scratch_buf[0..]);
    var truncated = false;
    while (!truncated) {
        if (s.left.count >= @intCast(u16, ui.MAX_LIST)) {
            truncated = true;
            break;
        }
        arena_mod.reset(&scratch);
        var ent = file_mod.readDir(&scratch, &d) catch {
            break;
        };
        if (ent) |e| {
            if (eqAscii(e.name, ".") or eqAscii(e.name, "..")) continue;
            var pbuf: [4096]u8 = undefined;
            const full = joinLocal(root, e.name, pbuf[0..]) orelse continue;
            var size: u64 = 0;
            var date_code: u16 = 0;
            var flags: u8 = 0;
            if (e.is_dir) {
                flags = ui.PF_DIR;
            } else {
                size = readFileSize(s.arena, full);
                const mt = file_mod.mtime(full) catch -1;
                if (mt >= 0) date_code = ui.dateCodeFromUnix(mt);
            }
            if (ui.paneAdd(&s.left, e.name, date_code, size, flags)) {
                real_count += 1;
            } else {
                truncated = true;
                break;
            }
        } else break;
    }
    file_mod.closeDir(&d);
    if (real_count == 0 and !truncated) {
        ui.paneAddPlaceholder(&s.left, "Empty local directory. F5 copy.", false);
    } else if (real_count > 0) {
        sortRealLocal(&s.left, 1, real_count);
    }
    s.left.table.selected = 0;
    s.left.table.top_row = 0;
    if (truncated) setError(s, "Listing truncated at 1008 entries.");
}

fn urlPathPart(href: []const u8, out: []u8) ?[]const u8 {
    var start: usize = 0;
    const scheme = indexOf(href, "://");
    if (scheme >= 0) {
        var p: usize = @intCast(usize, scheme + 3);
        while (p < href.len and href[p] != '/') : (p += 1) {}
        if (p >= href.len) {
            out[0] = '/';
            return out[0..1];
        }
        start = p;
    } else if (href.len > 0 and href[0] == '/') {
        start = 0;
    } else {
        return null;
    }
    const sl = href[start..];
    if (sl.len > out.len) return null;
    var i: usize = 0;
    while (i < sl.len) : (i += 1) out[i] = sl[i];
    return out[0..sl.len];
}

fn indexOf(hay: []const u8, needle: []const u8) i32 {
    if (needle.len == 0 or needle.len > hay.len) return -1;
    var i: usize = 0;
    while (i + needle.len <= hay.len) : (i += 1) {
        var j: usize = 0;
        while (j < needle.len) : (j += 1) {
            if (hay[i + j] != needle[j]) break;
        }
        if (j == needle.len) return @intCast(i32, i);
    }
    return -1;
}

fn hexVal(c: u8) i32 {
    if (c >= '0' and c <= '9') return @intCast(i32, c - '0');
    if (c >= 'a' and c <= 'f') return @intCast(i32, 10 + c - 'a');
    if (c >= 'A' and c <= 'F') return @intCast(i32, 10 + c - 'A');
    return -1;
}

fn percentDecodeTo(src: []const u8, out: []u8) ?[]const u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < src.len) {
        var ch = src[i];
        if (src[i] == '%' and i + 2 < src.len) {
            const hi = hexVal(src[i + 1]);
            const lo = hexVal(src[i + 2]);
            if (hi >= 0 and lo >= 0) {
                ch = @intCast(u8, hi * 16 + lo);
                i += 3;
            } else {
                i += 1;
            }
        } else {
            i += 1;
        }
        if (n >= out.len) return null;
        out[n] = ch;
        n += 1;
    }
    return out[0..n];
}

// Convert an Entry.href (normalized absolute URL path, percent-encoded) into a
// decoded path relative to the configured base URL path. Paths outside the
// base prefix fall back to their decoded leaf component (safe, in-base).
fn hrefToRel(s: *State, href: []const u8, out: []u8) ?[]const u8 {
    var hp_buf: [ui.PATH_CAP]u8 = undefined;
    const hp = urlPathPart(href, hp_buf[0..]) orelse return null;
    var bp_buf: [ui.PATH_CAP]u8 = undefined;
    const bp = urlPathPart(s.base_url[0..@intCast(usize, s.base_url_len)], bp_buf[0..]) orelse return null;
    var bplen = bp.len;
    while (bplen > 1 and bp[bplen - 1] == '/') : (bplen -= 1) {}
    var start: usize = 0;
    if (bp.len > 0 and bp[0] == '/' and bplen == 1) {
        start = 1;
        if (start > hp.len) start = hp.len;
    } else if (hp.len >= bplen and eqAscii(hp[0..bplen], bp[0..bplen])) {
        start = bplen;
        if (start < hp.len and hp[start] == '/') start += 1;
    } else {
        var last: usize = 0;
        var k: usize = 0;
        while (k < hp.len) : (k += 1) {
            if (hp[k] == '/') last = k + 1;
        }
        start = last;
    }
    var end = hp.len;
    while (end > start and hp[end - 1] == '/') : (end -= 1) {}
    return percentDecodeTo(hp[start..end], out);
}

fn remoteLocalName(display: []const u8, href_rel: []const u8, out: []u8) []const u8 {
    if (localSanitizeBase(display, out)) |b| return b;
    const leaf = baseName(href_rel);
    if (localSanitizeBase(leaf, out)) |b| return b;
    return "";
}

fn isSelfEntry(s: *State, e: *const dav.Entry) bool {
    if (!e.is_dir) return false;
    var relbuf: [ui.PATH_CAP]u8 = undefined;
    const rel = hrefToRel(s, e.href, relbuf[0..]) orelse return false;
    const cur = currentRemotePath(s);
    var cend = cur.len;
    while (cend > 0 and cur[cend - 1] == '/') : (cend -= 1) {}
    return eqNoCase(rel, cur[0..cend]);
}

fn remoteEntryCallback(ctx: *void, e: *const dav.Entry) dav.DavError!void {
    const c: *RemoteListCtx = @ptrCast(*RemoteListCtx, ctx);
    if (isSelfEntry(c.s, e)) return;
    if (c.s.right.count >= @intCast(u16, ui.MAX_LIST)) {
        c.truncated = true;
        return;
    }
    if (e.name.len == 0) return;
    var hrefbuf: [ui.PATH_CAP]u8 = undefined;
    const rel = hrefToRel(c.s, e.href, hrefbuf[0..]) orelse "";
    var localbuf: [16]u8 = undefined;
    const local = remoteLocalName(e.name, rel, localbuf[0..]);
    if (local.len == 0) {
        c.truncated = true;
        return;
    }
    const date_code = ui.dateCodeFromRfc1123(e.modified);
    var fl: u8 = 0;
    if (e.is_dir) fl = ui.PF_DIR;
    if (!ui.paneAddRemote(&c.s.right, e.name, rel, local, date_code, e.size, fl)) {
        c.truncated = true;
    }
}

fn remoteListingPath(s: *State, out: []u8) ?[]const u8 {
    const rp = currentRemotePath(s);
    if (rp.len == 0) return out[0..0];
    if (rp.len + 1 > out.len) return null;
    var i: usize = 0;
    while (i < rp.len) : (i += 1) out[i] = rp[i];
    out[rp.len] = '/';
    return out[0..rp.len + 1];
}

pub fn loadRemote(s: *State) bool {
    resetArena(s);
    ui.paneClear(&s.right);
    if (!s.connected) {
        ui.paneAddPlaceholder(&s.right, "Not connected. F9 to connect.", false);
        s.right.table.selected = 0;
        return false;
    }
    ui.paneAddParent(&s.right);
    var lpbuf: [ui.PATH_CAP]u8 = undefined;
    const lpath = remoteListingPath(s, lpbuf[0..]) orelse "";
    var client = dav_client.initClient(s.arena, s.base_url[0..@intCast(usize, s.base_url_len)], s.auth_buf[0..@intCast(usize, s.auth_len)], s.factory) catch |e| {
        var mbuf: [80]u8 = undefined;
        var mp: usize = 0;
        appendStr(mbuf[0..], &mp, "Remote error: ");
        appendStr(mbuf[0..], &mp, appErrorName(e));
        appendStr(mbuf[0..], &mp, ". F9 to connect.");
        ui.paneClear(&s.right);
        ui.paneAddPlaceholder(&s.right, mbuf[0..mp], true);
        s.right.table.selected = 0;
        setError(s, mbuf[0..mp]);
        return false;
    };
    var lc = RemoteListCtx{ .s = s, .truncated = false };
    var sink = dav.EntrySink{ .ctx = @ptrCast(*void, &lc), .emit_fn = remoteEntryCallback };
    dav_client.listEntries(&client, lpath, &sink) catch |e| {
        var mbuf: [80]u8 = undefined;
        var mp: usize = 0;
        appendStr(mbuf[0..], &mp, "Remote error: ");
        appendStr(mbuf[0..], &mp, appErrorName(e));
        appendStr(mbuf[0..], &mp, ". F9 to connect.");
        ui.paneClear(&s.right);
        ui.paneAddPlaceholder(&s.right, mbuf[0..mp], true);
        s.right.table.selected = 0;
        setError(s, mbuf[0..mp]);
        return false;
    };
    var real_count: usize = 0;
    var i: usize = 0;
    while (i < @intCast(usize, s.right.count)) : (i += 1) {
        if (ui.paneIsReal(&s.right, i)) real_count += 1;
    }
    if (real_count == 0 and !lc.truncated) {
        ui.paneAddPlaceholder(&s.right, "Empty remote directory. F5 copy.", false);
    }
    s.right.table.selected = 0;
    s.right.table.top_row = 0;
    if (lc.truncated) {
        setError(s, "Listing truncated at 1008 entries.");
    }
    return true;
}

fn appendStr(buf: []u8, pos: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and pos.* < buf.len) : (i += 1) {
        buf[pos.*] = s[i];
        pos.* += 1;
    }
}

fn appendU32Str(buf: []u8, pos: *usize, v_in: u32) void {
    var tmp: [12]u8 = undefined;
    var n: usize = 0;
    var v = v_in;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (v > 0) : (v /= 10) {
            tmp[n] = @intCast(u8, 48 + (v % 10));
            n += 1;
        }
    }
    var i: usize = 0;
    while (i < n and pos.* < buf.len) : (i += 1) {
        buf[pos.*] = tmp[n - 1 - i];
        pos.* += 1;
    }
}

fn appendU64Str(buf: []u8, pos: *usize, v_in: u64) void {
    var tmp: [24]u8 = undefined;
    var n: usize = 0;
    var v = v_in;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (v > 0) : (v /= 10) {
            tmp[n] = @intCast(u8, 48 + (v % 10));
            n += 1;
        }
    }
    var i: usize = 0;
    while (i < n and pos.* < buf.len) : (i += 1) {
        buf[pos.*] = tmp[n - 1 - i];
        pos.* += 1;
    }
}

fn appErrorName(e: dav_client.AppError) []const u8 {
    if (e == error.OutOfMemory) return "OutOfMemory";
    if (e == error.HttpFailed) return "HttpFailed";
    if (e == error.BadResponse) return "BadResponse";
    if (e == error.RedirectDenied) return "RedirectDenied";
    if (e == error.TooManyEntries) return "TooManyEntries";
    if (e == error.EntryTooLarge) return "EntryTooLarge";
    if (e == error.InvalidPath) return "InvalidPath";
    if (e == error.Conflict) return "Conflict";
    if (e == error.AuthRequired) return "AuthRequired";
    if (e == error.Partial) return "HttpFailed";
    return "HttpFailed";
}

fn restoreNoticeAttention(s: *State) void {
    if (s.notice_is_error) {
        std_ui.uiSetAttention(&s.ui, ui.W_SEP, true);
    } else {
        std_ui.uiSetAttention(&s.ui, 0, false);
    }
}

pub fn setError(s: *State, msg: []const u8) void {
    s.notice_is_error = true;
    _ = ui_app.attentionSet(&s.ui, ui.W_SEP, msg, s.notice_buf[0..]);
}

pub fn clearNotice(s: *State) void {
    s.notice_is_error = false;
    var i: usize = 0;
    while (i < 100) : (i += 1) s.notice_buf[i] = '-';
    s.notice_buf[100] = 0;
    ui.setWidgetText(s, ui.W_SEP, s.notice_buf[0..100]);
    std_ui.uiSetAttention(&s.ui, ui.W_SEP, false);
}

fn pushSimpleModal(s: *State, root: u16) void {
    s.ui.modals[@intCast(usize, s.ui.modal_count)] = root;
    s.ui.modal_count += 1;
}

fn popSimpleModal(s: *State) void {
    if (s.ui.modal_count == 0) return;
    s.ui.modal_count -= 1;
    s.ui.modals[@intCast(usize, s.ui.modal_count)] = 0;
}

fn restoreFocus(s: *State) void {
    if (s.saved_focus != 0) {
        ui.setFocusId(s, s.saved_focus);
    } else if (s.active_pane == 1) {
        ui.setFocusId(s, ui.W_PANE_R);
    } else {
        ui.setFocusId(s, ui.W_PANE_L);
    }
    s.saved_focus = 0;
}

pub fn openHelp(s: *State, now: u32) void {
    if (s.help.open) return;
    if (ui_app.helpOpen(&s.ui, &s.help, now)) {
        ui.setGroupVisible(s, ui.W_HELP, ui.W_HELP_CLOSE, true);
    }
}

pub fn closeHelp(s: *State, now: u32) void {
    if (ui_app.helpClose(&s.ui, &s.help, now)) {
        ui.setGroupVisible(s, ui.W_HELP, ui.W_HELP_CLOSE, false);
        restoreNoticeAttention(s);
    }
}

fn parseUrlHost(url: []const u8, out: []u8) usize {
    var p: usize = 0;
    const scheme = indexOf(url, "://");
    if (scheme >= 0) p = @intCast(usize, scheme + 3);
    var n: usize = 0;
    while (p < url.len and url[p] != '/' and url[p] != '?' and url[p] != '#' and url[p] != ':') : (p += 1) {
        if (n < out.len) {
            out[n] = url[p];
            n += 1;
        }
    }
    return n;
}

fn toggleRemember(s: *State) void {
    s.remember = !s.remember;
    if (s.remember) {
        ui.setWidgetText(s, ui.W_CONN_REMEMBER, "Remember: on");
    } else {
        ui.setWidgetText(s, ui.W_CONN_REMEMBER, "Remember: off");
    }
}

fn openConnect(s: *State) void {
    if (s.modal != ui.MODAL_NONE) return;
    s.saved_focus = s.ui.focus;
    s.modal = ui.MODAL_CONNECT;
    s.remember = false;
    s.pass_len = 0;
    ui.setWidgetText(s, ui.W_CONN_REMEMBER, "Remember: off");
    ui.setWidgetText(s, ui.W_CONN_LINE, "Connect to WebDAV; Remember writes credential file");
    ui.setGroupVisible(s, ui.W_CONN, ui.W_CONN_CANCEL, true);
    pushSimpleModal(s, ui.W_CONN);
    ui.setWidgetDisabled(s, ui.W_CONN_DISCONNECT, !s.connected);
    if (s.connected and s.base_url_len > 0) {
        ui.setEditText(s, ui.W_CONN_URL, s.base_url[0..@intCast(usize, s.base_url_len)]);
    } else {
        ui.setEditText(s, ui.W_CONN_URL, "");
    }
    ui.setEditText(s, ui.W_CONN_USER, "");
    std_ui.uiSetAttention(&s.ui, ui.W_CONN_LINE, false);
    ui.setFocusId(s, ui.W_CONN_URL);
}

fn closeConnect(s: *State) void {
    ui.setGroupVisible(s, ui.W_CONN, ui.W_CONN_CANCEL, false);
    popSimpleModal(s);
    s.modal = ui.MODAL_NONE;
    s.pass_len = 0;
    restoreFocus(s);
    restoreNoticeAttention(s);
}

fn writeRememberedCred(s: *State, url: []const u8, user: []const u8, pass: []const u8) bool {
    var body: [640]u8 = undefined;
    var n: usize = 0;
    appendStr(body[0..], &n, "[dav]\nurl=");
    appendStr(body[0..], &n, url);
    appendStr(body[0..], &n, "\nuser=");
    appendStr(body[0..], &n, user);
    appendStr(body[0..], &n, "\npass=");
    appendStr(body[0..], &n, pass);
    appendStr(body[0..], &n, "\n");
    if (n > cred.SLOT_BYTES) return false;
    var slot: cred.CredentialSlot = undefined;
    var i: usize = 0;
    while (i < cred.SLOT_BYTES) : (i += 1) slot.bytes[i] = 0;
    i = 0;
    while (i < n) : (i += 1) slot.bytes[i] = body[i];
    slot.len = n;
    cred.registerRedactionSecret(body[0..n]);
    cred.registerRedactionSecret(pass);
    const path = s.cred_path[0..@intCast(usize, s.cred_path_len)];
    if (path.len == 0) return false;
    cred.save(&slot, path) catch {
        var z: usize = 0;
        while (z < cred.SLOT_BYTES) : (z += 1) slot.bytes[z] = 0;
        return false;
    };
    i = 0;
    while (i < cred.SLOT_BYTES) : (i += 1) slot.bytes[i] = 0;
    return true;
}

fn submitConnect(s: *State) void {
    var url_buf: [ui.URL_CAP]u8 = undefined;
    const ul = ui.extractEditText(s, ui.W_CONN_URL, url_buf[0..]);
    const url = url_buf[0..ul];
    if (url.len == 0 or (!startsWith(url, "http://") and !startsWith(url, "https://"))) {
        _ = ui_app.attentionSet(&s.ui, ui.W_CONN_LINE, "URL must start http:// or https://", s.modal_line1_buf[0..]);
        return;
    }
    var user_buf: [128]u8 = undefined;
    const unl = ui.extractEditText(s, ui.W_CONN_USER, user_buf[0..]);
    const user = user_buf[0..unl];
    const pass = s.pass_buf[0..@intCast(usize, s.pass_len)];

    ui.setGroupVisible(s, ui.W_CONN, ui.W_CONN_CANCEL, false);
    popSimpleModal(s);
    s.modal = ui.MODAL_NONE;
    s.saved_focus = 0;
    s.enter_download_id = 0;

    s.base_url_len = @intCast(u16, ui.copyBytes(s.base_url[0..], url));
    s.remote_host_len = @intCast(u8, parseUrlHost(url, s.remote_host[0..]));
    s.remote_path_len = 0;
    s.auth_len = 0;
    resetArena(s);
    if (user.len > 0 or pass.len > 0) {
        const auth = createAuthSafe(s.arena, user, pass);
        if (auth.len > 0 and auth.len <= ui.AUTH_CAP) {
            s.auth_len = @intCast(u16, ui.copyBytes(s.auth_buf[0..], auth));
        }
    }
    var remember_failed = false;
    if (s.remember) {
        if (!writeRememberedCred(s, url, user, pass)) remember_failed = true;
    }
    s.connected = true;
    s.active_pane = 1;
    ui.setWidgetDisabled(s, ui.W_CONN_DISCONNECT, false);
    clearNotice(s);
    _ = loadRemote(s);
    if (remember_failed) {
        setError(s, "Remember failed: credential write error.");
    }
    s.active_pane = 1;
    ui.setFocusId(s, ui.W_PANE_R);
    ui.setWidgetDisabled(s, ui.W_CONN_DISCONNECT, !s.connected);
}

fn disconnect(s: *State) void {
    ui.setGroupVisible(s, ui.W_CONN, ui.W_CONN_CANCEL, false);
    if (s.ui.modal_count > 0) popSimpleModal(s);
    s.modal = ui.MODAL_NONE;
    s.pass_len = 0;
    s.saved_focus = 0;
    s.connected = false;
    s.base_url_len = 0;
    s.auth_len = 0;
    s.remote_path_len = 0;
    s.remote_host_len = 0;
    ui.paneClear(&s.right);
    ui.paneAddPlaceholder(&s.right, "Not connected. F9 to connect.", false);
    s.right.table.selected = 0;
    s.right.table.top_row = 0;
    s.active_pane = 0;
    ui.setWidgetDisabled(s, ui.W_CONN_DISCONNECT, true);
    ui.setFocusId(s, ui.W_PANE_L);
    clearNotice(s);
}

fn openPrompt(s: *State, kind: u8) void {
    if (s.modal != ui.MODAL_NONE) return;
    s.saved_focus = s.ui.focus;
    s.prompt_kind = kind;
    s.modal = ui.MODAL_PROMPT;
    ui.setGroupVisible(s, ui.W_PROMPT, ui.W_PROMPT_CANCEL, true);
    pushSimpleModal(s, ui.W_PROMPT);
    if (kind == ui.PROMPT_MKDIR) {
        ui.setWidgetText(s, ui.W_PROMPT_TITLE, "Mkdir");
        ui.setWidgetText(s, ui.W_PROMPT_LABEL, "Create folder name");
        ui.setWidgetText(s, ui.W_PROMPT_OK, "Create");
        ui.setEditText(s, ui.W_PROMPT_INPUT, "");
    } else if (kind == ui.PROMPT_RENAME) {
        ui.setWidgetText(s, ui.W_PROMPT_TITLE, "Rename (MOVE)");
        ui.setWidgetText(s, ui.W_PROMPT_LABEL, "New name");
        ui.setWidgetText(s, ui.W_PROMPT_OK, "Rename");
        var init_name: []const u8 = "";
        const p = activePane(s);
        const idx: usize = @intCast(usize, p.table.selected);
        if (idx < @intCast(usize, p.count) and ui.paneIsReal(p, idx)) init_name = ui.paneName(p, idx);
        ui.setEditText(s, ui.W_PROMPT_INPUT, init_name);
    } else if (kind == ui.PROMPT_LOCAL_ROOT) {
        ui.setWidgetText(s, ui.W_PROMPT_TITLE, "Local root");
        ui.setWidgetText(s, ui.W_PROMPT_LABEL, "Local root path");
        ui.setWidgetText(s, ui.W_PROMPT_OK, "Change");
        ui.setEditText(s, ui.W_PROMPT_INPUT, currentRoot(s));
    } else {
        ui.setWidgetText(s, ui.W_PROMPT_TITLE, "Remote root");
        ui.setWidgetText(s, ui.W_PROMPT_LABEL, "Remote root path");
        ui.setWidgetText(s, ui.W_PROMPT_OK, "Apply");
        ui.setEditText(s, ui.W_PROMPT_INPUT, currentRemotePath(s));
    }
    ui.setFocusId(s, ui.W_PROMPT_INPUT);
}

fn closePrompt(s: *State) void {
    ui.setGroupVisible(s, ui.W_PROMPT, ui.W_PROMPT_CANCEL, false);
    popSimpleModal(s);
    s.modal = ui.MODAL_NONE;
    restoreFocus(s);
    restoreNoticeAttention(s);
}

fn validSimpleName(name: []const u8) bool {
    if (name.len == 0 or name.len > 200) return false;
    if (eqAscii(name, ".") or eqAscii(name, "..")) return false;
    var i: usize = 0;
    while (i < name.len) : (i += 1) {
        const c = name[i];
        if (c == '/' or c == '\\' or c == ':' or c < 0x20 or c == 0x7F) return false;
    }
    return true;
}

fn validRemotePath(p: []const u8) bool {
    if (p.len == 0) return true;
    if (p[0] == '/' or p[0] == '\\') return false;
    var start: usize = 0;
    var i: usize = 0;
    while (i <= p.len) : (i += 1) {
        if (i == p.len or p[i] == '/') {
            const comp = p[start..i];
            if (eqAscii(comp, "..") or eqAscii(comp, ".")) return false;
            start = i + 1;
        } else {
            const c = p[i];
            if (c == '\\' or c == ':' or c < 0x20 or c == 0x7F) return false;
        }
    }
    return true;
}

fn readUnixDate(path: []const u8, out: []u8) usize {
    const mt = file_mod.mtime(path) catch -1;
    if (mt >= 0) return ui.dateFromUnix(mt, out);
    out[0] = '-';
    out[1] = '-';
    return 2;
}
fn readFileSize(arena: *arena_mod.Arena, path: []const u8) u64 {
    var f = file_mod.open(arena, path, file_mod.Mode.Read) catch return 0;
    const sz = file_mod.size(&f) catch -1;
    file_mod.close(&f);
    if (sz < 0) return 0;
    return @intCast(u64, sz);
}

fn createAuthSafe(arena: *arena_mod.Arena, user: []const u8, pass: []const u8) []const u8 {
    const a = dav_client.createAuth(arena, user, pass) catch return "";
    return a;
}

fn submitPrompt(s: *State) void {
    var name_buf: [ui.PATH_CAP]u8 = undefined;
    const nl = ui.extractEditText(s, ui.W_PROMPT_INPUT, name_buf[0..]);
    const name = name_buf[0..nl];
    if (s.prompt_kind == ui.PROMPT_MKDIR) {
        if (!validSimpleName(name)) {
            closePrompt(s);
            setError(s, "InvalidPath");
            return;
        }
        if (s.active_pane == 0) {
            var pbuf: [4096]u8 = undefined;
            const full = joinLocalC(currentRoot(s), name, pbuf[0..]);
            if (full.len == 0) {
                closePrompt(s);
                setError(s, "InvalidPath");
                return;
            }
            if (file_mod.exists(full)) {
                closePrompt(s);
                setError(s, "Directory exists.");
                return;
            }
            if (!localMkdirOne(full)) {
                closePrompt(s);
                setError(s, "Mkdir failed.");
                return;
            }
            closePrompt(s);
            clearNotice(s);
            loadLocal(s);
            return;
        }
        if (!s.connected) {
            closePrompt(s);
            setError(s, "Not connected. F9 to connect.");
            return;
        }
        var rpbuf: [ui.PATH_CAP]u8 = undefined;
        const rpath = joinRemoteC(currentRemotePath(s), name, rpbuf[0..]);
        if (rpath.len == 0) {
            closePrompt(s);
            setError(s, "InvalidPath");
            return;
        }
        resetArena(s);
        var client = dav_client.initClient(s.arena, s.base_url[0..@intCast(usize, s.base_url_len)], s.auth_buf[0..@intCast(usize, s.auth_len)], s.factory) catch |e| {
            closePrompt(s);
            setError(s, appErrorName(e));
            return;
        };
        dav_client.mkcol(&client, rpath) catch |e| {
            closePrompt(s);
            setError(s, appErrorName(e));
            return;
        };
        var localbuf: [16]u8 = undefined;
        const loc = remoteLocalName(name, rpath, localbuf[0..]);
        ui.paneUpsertRemote(&s.right, name, rpath, loc, 0, 0, ui.PF_DIR);
        closePrompt(s);
        clearNotice(s);
        return;

    }
    if (s.prompt_kind == ui.PROMPT_RENAME) {
        if (!validSimpleName(name)) {
            closePrompt(s);
            setError(s, "InvalidPath");
            return;
        }
        const p = activePane(s);
        const idx: usize = @intCast(usize, p.table.selected);
        if (!ui.paneIsReal(p, idx)) {
            closePrompt(s);
            setError(s, "Nothing to rename.");
            return;
        }
        const oldname = ui.paneName(p, idx);
        if (s.active_pane == 0) {
            var obuf: [4096]u8 = undefined;
            var nbuf: [4096]u8 = undefined;
            const oldp = joinLocal(currentRoot(s), oldname, obuf[0..]) orelse {
                closePrompt(s);
                setError(s, "InvalidPath");
                return;
            };
            const newp = joinLocal(currentRoot(s), name, nbuf[0..]) orelse {
                closePrompt(s);
                setError(s, "InvalidPath");
                return;
            };
            file_mod.rename(oldp, newp) catch {
                closePrompt(s);
                setError(s, "Rename failed.");
                return;
            };
            closePrompt(s);
            clearNotice(s);
            loadLocal(s);
            return;
        }
        if (!s.connected) {
            closePrompt(s);
            setError(s, "Not connected. F9 to connect.");
            return;
        }
        var opb: [ui.PATH_CAP]u8 = undefined;
        var opb2: [ui.PATH_CAP]u8 = undefined;
        var opb3: [ui.PATH_CAP]u8 = undefined;
        var npb: [ui.PATH_CAP]u8 = undefined;
        var oldr: []const u8 = ui.paneHref(p, idx);
        if (oldr.len == 0) {
            oldr = joinRemote(currentRemotePath(s), oldname, opb[0..]) orelse {
                closePrompt(s);
                setError(s, "InvalidPath");
                return;
            };
        }
        _ = opb2;
        _ = opb3;
        const newr = replaceRemoteLeaf(oldr, name, npb[0..]) orelse {
            closePrompt(s);
            setError(s, "InvalidPath");
            return;
        };
        resetArena(s);
        var client = dav_client.initClient(s.arena, s.base_url[0..@intCast(usize, s.base_url_len)], s.auth_buf[0..@intCast(usize, s.auth_len)], s.factory) catch |e| {
            closePrompt(s);
            setError(s, appErrorName(e));
            return;
        };
        dav_client.move(&client, oldr, newr, false) catch |e| {
            closePrompt(s);
            setError(s, appErrorName(e));
            return;
        };
        const size = p.sizes[idx];
        const flags = p.flags[idx] & (ui.PF_DIR);
        const dcode = ui.paneDateCode(p, idx);
        var localbuf: [16]u8 = undefined;
        const loc = remoteLocalName(name, newr, localbuf[0..]);
        ui.paneRemoveAt(&s.right, idx);
        ui.paneUpsertRemote(&s.right, name, newr, loc, dcode, size, flags);
        closePrompt(s);
        clearNotice(s);
        return;

    }
    if (s.prompt_kind == ui.PROMPT_LOCAL_ROOT) {
        var tmp_arena_buf: [1]u8 = undefined;
        _ = tmp_arena_buf;
        var chk = file_mod.openDir(s.arena, name) catch {
            closePrompt(s);
            setError(s, "Local root not a directory.");
            return;
        };
        file_mod.closeDir(&chk);
        s.local_root_len = @intCast(u16, ui.copyBytes(s.local_root[0..], name));
        closePrompt(s);
        clearNotice(s);
        loadLocal(s);
        return;
    }
    if (s.prompt_kind == ui.PROMPT_REMOTE_ROOT) {
        if (!validRemotePath(name)) {
            closePrompt(s);
            setError(s, "InvalidPath");
            return;
        }
        if (!s.connected) {
            closePrompt(s);
            setError(s, "Not connected. F9 to connect.");
            return;
        }
        s.remote_path_len = @intCast(u16, ui.copyBytes(s.remote_path[0..], name));
        closePrompt(s);
        clearNotice(s);
        _ = loadRemote(s);
        return;
    }
    closePrompt(s);
}

fn collectTargets(s: *State, p: *ui.PaneList, out: []u16) usize {
    var n: usize = 0;
    var marked: u32 = 0;
    var i: usize = 0;
    while (i < @intCast(usize, p.count)) : (i += 1) {
        if ((p.flags[i] & ui.PF_MARKED) != 0 and ui.paneIsReal(p, i)) marked += 1;
    }
    if (marked > 0) {
        i = 0;
        while (i < @intCast(usize, p.count) and n < out.len) : (i += 1) {
            if ((p.flags[i] & ui.PF_MARKED) != 0 and ui.paneIsReal(p, i)) {
                out[n] = @intCast(u16, i);
                n += 1;
            }
        }
        return n;
    }
    const idx: usize = @intCast(usize, p.table.selected);
    if (idx < @intCast(usize, p.count) and ui.paneIsReal(p, idx)) {
        out[0] = @intCast(u16, idx);
        return 1;
    }
    return 0;
}

fn enqueueOne(s: *State, p: *ui.PaneList, idx: usize, op: u8, batch: u32, out_id: *u32) bool {
    if (idx >= @intCast(usize, p.count)) return false;
    if (!ui.paneIsReal(p, idx)) return false;
    if (ui.paneIsDir(p, idx)) return false;
    const size = p.sizes[idx];
    var slot: i32 = -1;
    if (s.active_pane == 0) {
        const name = ui.paneName(p, idx);
        var spbuf: [ui.PATH_CAP]u8 = undefined;
        const sp = joinLocal(currentRoot(s), name, spbuf[0..]) orelse return false;
        const dst_dir = currentRemotePath(s);
        slot = queue.add(&s.queue, queue.DIR_UP, op, batch, sp, dst_dir, name, name, size, s.now_ms);
    } else {
        var spbuf: [ui.PATH_CAP]u8 = undefined;
        var sp: []const u8 = ui.paneHref(p, idx);
        if (sp.len == 0) {
            sp = joinRemote(currentRemotePath(s), ui.paneName(p, idx), spbuf[0..]) orelse return false;
        }
        const src_name = ui.paneName(p, idx);
        const local = ui.paneLocalName(p, idx);
        const dst_dir = currentRoot(s);
        slot = queue.add(&s.queue, queue.DIR_DOWN, op, batch, sp, dst_dir, src_name, local, size, s.now_ms);
    }
    if (slot < 0) return false;
    out_id.* = s.queue.items[@intCast(usize, slot)].id;
    return true;
}

fn startTransfer(s: *State, op: u8) void {
    if (!s.connected) {
        setError(s, "Not connected. F9 to connect.");
        return;
    }
    const p = activePane(s);
    var targets: [queue.MAX_QUEUE]u16 = undefined;
    const tn = collectTargets(s, p, targets[0..]);
    if (tn == 0) {
        setError(s, "Nothing selected.");
        return;
    }
    const batch = queue.newBatch(&s.queue);
    var added: u32 = 0;
    var skipped_dir = false;
    var i: usize = 0;
    while (i < tn) : (i += 1) {
        const idx: usize = @intCast(usize, targets[i]);
        if (ui.paneIsDir(p, idx)) {
            skipped_dir = true;
            continue;
        }
        var dummy_id: u32 = 0;
        if (!enqueueOne(s, p, idx, op, batch, &dummy_id)) {
            setError(s, "Queue full or invalid path.");
            break;
        }
        added += 1;
    }
    if (added > 0) {
        ui.paneClearMarks(p);
        if (skipped_dir) setError(s, "Directories unsupported.") else clearNotice(s);
    } else if (skipped_dir) {
        setError(s, "Directories unsupported.");
    }
}

fn localSanitizeBase(raw: []const u8, out: []u8) ?[]const u8 {
    const n = path83.sanitizeFilename(raw, out) catch return null;
    return out[0..n];
}

fn localTargetPath(s: *State, t: *queue.Transfer, out: []u8) ?[]const u8 {
    _ = s;
    if (t.dir == queue.DIR_DOWN and t.policy == queue.POLICY_RENAME) {
        const b = queue.dstName(t);
        if (b.len == 0 or b.len > 12) return null;
        return joinLocal(queue.dstDir(t), b, out);
    }
    var basebuf: [16]u8 = undefined;
    const base = localSanitizeBase(queue.dstName(t), basebuf[0..]) orelse return null;
    return joinLocal(queue.dstDir(t), base, out);
}

fn detectConflict(s: *State, t: *queue.Transfer) bool {
    if (t.dir == queue.DIR_UP) {
        var tbuf: [ui.PATH_CAP]u8 = undefined;
        const target = joinRemote(queue.dstDir(t), queue.dstName(t), tbuf[0..]) orelse return false;
        if (ui.paneFindHref(&s.right, target) != null) return true;
        return false;
    }
    var pbuf: [4096]u8 = undefined;
    const path = localTargetPath(s, t, pbuf[0..]) orelse return false;
    return file_mod.exists(path);
}

fn uniqueRemoteName(s: *State, t: *queue.Transfer, base: []const u8, out: []u8) ?[]const u8 {
    var n: u32 = 1;
    while (n <= 9999) : (n += 1) {
        var cand: [queue.NAME_CAP]u8 = undefined;
        const cl = queue.renameCandidate(base, n, cand[0..]) orelse return null;
        var rbuf: [ui.PATH_CAP]u8 = undefined;
        const target = joinRemote(queue.dstDir(t), cand[0..cl], rbuf[0..]) orelse continue;
        if (ui.paneFindHref(&s.right, target) == null) {
            if (cl > out.len) return null;
            var i: usize = 0;
            while (i < cl) : (i += 1) out[i] = cand[i];
            return out[0..cl];
        }
    }
    return null;
}

fn localRenameCandidate(base: []const u8, n: u32, out: []u8) ?usize {
    if (base.len == 0 or base.len > 12) return null;
    var dot: usize = base.len;
    var i: usize = base.len;
    while (i > 0) {
        i -= 1;
        if (base[i] == '.') {
            if (i > 0) dot = i;
            break;
        }
    }
    const stem = base[0..dot];
    const ext = base[dot..];
    var digits: [5]u8 = undefined;
    var dn: usize = 0;
    var v = n;
    if (v == 0) {
        digits[0] = '0';
        dn = 1;
    } else {
        while (v > 0) : (v /= 10) {
            digits[dn] = @intCast(u8, 48 + (v % 10));
            dn += 1;
        }
    }
    const suffix = 1 + dn;
    if (suffix >= 8) return null;
    var take = stem.len;
    const max_stem = 8 - suffix;
    if (take > max_stem) take = max_stem;
    const need = take + suffix + ext.len;
    if (need > 12 or need > out.len) return null;
    var p: usize = 0;
    i = 0;
    while (i < take) : (i += 1) {
        out[p] = stem[i];
        p += 1;
    }
    out[p] = '~';
    p += 1;
    i = dn;
    while (i > 0) {
        i -= 1;
        out[p] = digits[i];
        p += 1;
    }
    i = 0;
    while (i < ext.len) : (i += 1) {
        out[p] = ext[i];
        p += 1;
    }
    return p;
}

fn uniqueLocalName(s: *State, t: *queue.Transfer, base_sanitized: []const u8, out: []u8) ?[]const u8 {
    _ = s;
    var n: u32 = 1;
    while (n <= 9999) : (n += 1) {
        var cand: [16]u8 = undefined;
        const cl = localRenameCandidate(base_sanitized, n, cand[0..]) orelse return null;
        if (cl > out.len) return null;
        var i: usize = 0;
        while (i < cl) : (i += 1) out[i] = cand[i];
        var pbuf: [4096]u8 = undefined;
        const full = joinLocal(queue.dstDir(t), out[0..cl], pbuf[0..]) orelse continue;
        if (!file_mod.exists(full)) return out[0..cl];
    }
    return null;
}

fn applyPolicy(s: *State, t: *queue.Transfer, policy: u8, record_all: bool) void {
    if (policy == queue.POLICY_OVERWRITE) {
        t.policy = queue.POLICY_OVERWRITE;
        t.awaiting_conflict = false;
    } else if (policy == queue.POLICY_SKIP) {
        t.policy = queue.POLICY_SKIP;
        t.awaiting_conflict = false;
        t.state = queue.STATE_DONE;
        t.done = 0;
        t.reason_len = 0;
        queue.setDetail(t, "skipped");
    } else if (policy == queue.POLICY_RENAME) {
        var newbuf: [queue.NAME_CAP]u8 = undefined;
        if (t.dir == queue.DIR_UP) {
            const uniq = uniqueRemoteName(s, t, queue.dstName(t), newbuf[0..]) orelse {
                t.policy = queue.POLICY_NONE;
                t.awaiting_conflict = true;
                return;
            };
            queue.setDstName(t, uniq);
        } else {
            var sbuf: [16]u8 = undefined;
            const sbase = localSanitizeBase(queue.dstName(t), sbuf[0..]) orelse {
                t.policy = queue.POLICY_NONE;
                t.awaiting_conflict = true;
                return;
            };
            const uniq2 = uniqueLocalName(s, t, sbase, newbuf[0..]) orelse {
                t.policy = queue.POLICY_NONE;
                t.awaiting_conflict = true;
                return;
            };
            queue.setDstName(t, uniq2);
        }
        t.policy = queue.POLICY_RENAME;
        t.awaiting_conflict = false;
    }
    if (record_all and policy != queue.POLICY_CANCEL) {
        s.queue.apply_all = true;
        s.queue.apply_all_policy = policy;
        s.queue.apply_all_batch = t.batch;
    }
}

fn appendConflictLine(buf: []u8, pos: *usize, label: []const u8, name: []const u8, size: u64, date: []const u8) void {
    appendStr(buf, pos, label);
    appendStr(buf, pos, name);
    appendStr(buf, pos, "  size=");
    appendU64Str(buf, pos, size);
    appendStr(buf, pos, " bytes  date=");
    appendStr(buf, pos, date);
}

fn openConflict(s: *State, t: *queue.Transfer, now: u32) void {
    if (s.modal != ui.MODAL_NONE) return;
    var p1: usize = 0;
    var p2: usize = 0;
    if (t.dir == queue.DIR_UP) {
        const src_path = queue.srcPath(t);
        var ldate: [ui.DATE_MAX]u8 = undefined;
        const dl = readUnixDate(src_path, ldate[0..]);
        appendConflictLine(s.modal_line1_buf[0..], &p1, "Source ", queue.srcName(t), t.size, ldate[0..dl]);
        var tbuf: [ui.PATH_CAP]u8 = undefined;
        const target = joinRemoteC(queue.dstDir(t), queue.dstName(t), tbuf[0..]);
        var ridx: usize = 0;
        if (ui.paneFindHref(&s.right, target)) |hi| {
            ridx = @intCast(usize, hi);
        } else if (ui.paneFind(&s.right, queue.dstName(t))) |ni| {
            ridx = @intCast(usize, ni);
        }
        const rsize = s.right.sizes[ridx];
        var rdbuf: [8]u8 = undefined;
        const rdl = ui.formatDateCode(ui.paneDateCode(&s.right, ridx), rdbuf[0..]);
        appendConflictLine(s.modal_line2_buf[0..], &p2, "Target ", queue.dstName(t), rsize, rdbuf[0..rdl]);
    } else {
        var ridx: usize = 0;
        if (ui.paneFindHref(&s.right, queue.srcPath(t))) |hi| {
            ridx = @intCast(usize, hi);
        } else if (ui.paneFind(&s.right, queue.srcName(t))) |ni| {
            ridx = @intCast(usize, ni);
        }
        const rsize = s.right.sizes[ridx];
        var rdbuf: [8]u8 = undefined;
        const rdl = ui.formatDateCode(ui.paneDateCode(&s.right, ridx), rdbuf[0..]);
        appendConflictLine(s.modal_line1_buf[0..], &p1, "Source ", queue.srcName(t), rsize, rdbuf[0..rdl]);
        var lbuf: [4096]u8 = undefined;
        const lpath = localTargetPath(s, t, lbuf[0..]) orelse "";
        var lsize: u64 = 0;
        if (lpath.len > 0) lsize = readFileSize(s.arena, lpath);
        var ldate: [ui.DATE_MAX]u8 = undefined;
        var dl: usize = 2;
        if (lpath.len > 0) {
            dl = readUnixDate(lpath, ldate[0..]);
        } else {
            ldate[0] = '-';
            ldate[1] = '-';
        }
        appendConflictLine(s.modal_line2_buf[0..], &p2, "Target ", baseName(lpath), lsize, ldate[0..dl]);
    }
    s.modal_line1_len = @intCast(u16, p1);
    s.modal_line2_len = @intCast(u16, p2);
    ui.setWidgetText(s, ui.W_CONFLICT_LINE1, s.modal_line1_buf[0..p1]);
    ui.setWidgetText(s, ui.W_CONFLICT_LINE2, s.modal_line2_buf[0..p2]);
    s.saved_focus = s.ui.focus;
    s.modal = ui.MODAL_CONFLICT;
    s.conflict_xfer_id = t.id;
    s.conflict_apply_all = false;
    s.conflict_choice = queue.POLICY_OVERWRITE;
    ui.setWidgetText(s, ui.W_CONFLICT_APPLYALL, "Apply to all: off");
    ui.setGroupVisible(s, ui.W_CONFLICT, ui.W_CONFLICT_APPLYALL, true);
    pushSimpleModal(s, ui.W_CONFLICT);
    ui.setFocusId(s, ui.W_CONFLICT_OVERWRITE);
    _ = now;
}

fn closeConflict(s: *State) void {
    ui.setGroupVisible(s, ui.W_CONFLICT, ui.W_CONFLICT_APPLYALL, false);
    popSimpleModal(s);
    s.modal = ui.MODAL_NONE;
    s.conflict_xfer_id = 0;
    restoreFocus(s);
    restoreNoticeAttention(s);
}

fn resolveConflict(s: *State, policy: u8, apply_all: bool) void {
    const xid = s.conflict_xfer_id;
    const rslot = queue.findSlotById(&s.queue, xid);
    if (rslot < 0) {
        closeConflict(s);
        return;
    }
    const t = &s.queue.items[@intCast(usize, rslot)];
    if (apply_all and policy != queue.POLICY_CANCEL) {
        s.queue.apply_all = true;
        s.queue.apply_all_policy = policy;
        s.queue.apply_all_batch = t.batch;
    }
    if (policy == queue.POLICY_CANCEL) {
        t.awaiting_conflict = false;
        t.policy = queue.POLICY_NONE;
        t.state = queue.STATE_DONE;
        t.done = 0;
        t.reason_len = 0;
        queue.setDetail(t, "cancelled");
    } else {
        applyPolicy(s, t, policy, false);
    }
    closeConflict(s);
}

fn toggleApplyAll(s: *State) void {
    s.conflict_apply_all = !s.conflict_apply_all;
    if (s.conflict_apply_all) {
        ui.setWidgetText(s, ui.W_CONFLICT_APPLYALL, "Apply to all: on");
    } else {
        ui.setWidgetText(s, ui.W_CONFLICT_APPLYALL, "Apply to all: off");
    }
}

fn openConfirmCommon(s: *State, kind: u8, title: []const u8, msg: []const u8, ok_text: []const u8, count: u32, now: u32) void {
    s.saved_focus = s.ui.focus;
    s.confirm_kind = kind;
    ui.setWidgetText(s, ui.W_CONFIRM_TITLE, title);
    ui.setWidgetText(s, ui.W_CONFIRM_OK, ok_text);
    ui.setWidgetText(s, ui.W_CONFIRM_CANCEL, "Cancel");
    ui.setGroupVisible(s, ui.W_CONFIRM, ui.W_CONFIRM_CANCEL, true);
    s.modal = ui.MODAL_CONFIRM;
    if (!ui_app.confirmOpen(&s.ui, &s.confirm, ui.W_CONFIRM_MSG, ui.W_CONFIRM_OK, ui.W_CONFIRM_CANCEL, count, now)) {
        ui.setGroupVisible(s, ui.W_CONFIRM, ui.W_CONFIRM_CANCEL, false);
        s.modal = ui.MODAL_NONE;
        return;
    }
    var n: usize = 0;
    while (n < msg.len and n < s.confirm_msg_buf.len) : (n += 1) s.confirm_msg_buf[n] = msg[n];
    s.confirm_msg_buf[n] = 0;
    ui.setWidgetText(s, ui.W_CONFIRM_MSG, s.confirm_msg_buf[0..n]);
    var i: usize = 0;
    while (i < n and i < s.confirm.text.len) : (i += 1) s.confirm.text[i] = s.confirm_msg_buf[i];
    s.confirm.text_len = n;
    std_ui.uiSetAttention(&s.ui, ui.W_CONFIRM_MSG, true);
}

fn buildDeleteMsg(s: *State, p: *ui.PaneList, out: []u8) usize {
    var targets: [queue.MAX_QUEUE]u16 = undefined;
    const tn = collectTargets(s, p, targets[0..]);
    var pos: usize = 0;
    appendStr(out, &pos, "Delete ");
    appendU32Str(out, &pos, @intCast(u32, tn));
    appendStr(out, &pos, " item(s): ");
    var i: usize = 0;
    while (i < tn) : (i += 1) {
        if (i > 0) appendStr(out, &pos, ", ");
        appendStr(out, &pos, ui.paneName(p, @intCast(usize, targets[i])));
        if (pos > 120) break;
    }
    appendStr(out, &pos, ". This action is irreversible.");
    return pos;
}

fn openDeleteConfirm(s: *State, now: u32) void {
    if (s.modal != ui.MODAL_NONE) return;
    const p = activePane(s);
    var targets: [queue.MAX_QUEUE]u16 = undefined;
    const tn = collectTargets(s, p, targets[0..]);
    if (tn == 0) {
        setError(s, "Nothing to delete.");
        return;
    }
    var mbuf: [ui_app.CONFIRM_TEXT_MAX]u8 = undefined;
    const mn = buildDeleteMsg(s, p, mbuf[0..]);
    openConfirmCommon(s, ui.CONFIRM_DELETE, "Delete", mbuf[0..mn], "Delete", @intCast(u32, tn), now);
}

fn openQuitConfirm(s: *State, now: u32) void {
    const count = queue.unfinished(&s.queue);
    if (count == 0) {
        s.quit_requested = true;
        return;
    }
    if (s.modal == ui.MODAL_CONFLICT) {
        s.resume_conflict_id = s.conflict_xfer_id;
        ui.setGroupVisible(s, ui.W_CONFLICT, ui.W_CONFLICT_APPLYALL, false);
        popSimpleModal(s);
        s.modal = ui.MODAL_NONE;
        s.conflict_xfer_id = 0;
    }
    var mbuf: [ui_app.CONFIRM_TEXT_MAX]u8 = undefined;
    var p: usize = 0;
    appendU32Str(mbuf[0..], &p, count);
    appendStr(mbuf[0..], &p, " active/queued. Abort and quit? This is irreversible.");
    openConfirmCommon(s, ui.CONFIRM_QUIT, "Quit", mbuf[0..p], "Abort and quit", count, now);
}

fn closeConfirmCancel(s: *State) void {
    if (ui_app.confirmCancel(&s.ui, &s.confirm, s.now_ms)) {
        ui.setGroupVisible(s, ui.W_CONFIRM, ui.W_CONFIRM_CANCEL, false);
        s.modal = ui.MODAL_NONE;
        s.confirm_kind = 0;
        restoreNoticeAttention(s);
        if (s.resume_conflict_id != 0) {
            const id = s.resume_conflict_id;
            s.resume_conflict_id = 0;
            const cslot = queue.findSlotById(&s.queue, id);
            if (cslot >= 0) {
                const ct = &s.queue.items[@intCast(usize, cslot)];
                if (ct.awaiting_conflict and s.modal == ui.MODAL_NONE) openConflict(s, ct, s.now_ms);
            }
        }
    }
}

fn performDelete(s: *State) void {
    const p = activePane(s);
    var targets: [queue.MAX_QUEUE]u16 = undefined;
    const tn = collectTargets(s, p, targets[0..]);
    if (tn == 0) {
        clearNotice(s);
        return;
    }
    var hrefs: [queue.MAX_QUEUE][ui.PATH_CAP]u8 = undefined;
    var href_lens: [queue.MAX_QUEUE]u16 = undefined;
    if (s.active_pane == 1) {
        var t: usize = 0;
        while (t < tn) : (t += 1) {
            const idx: usize = @intCast(usize, targets[t]);
            if (idx >= @intCast(usize, p.count)) {
                href_lens[t] = 0;
                continue;
            }
            const h = ui.paneHref(p, idx);
            if (h.len > 0 and h.len < ui.PATH_CAP) {
                href_lens[t] = @intCast(u16, ui.copyBytes(hrefs[t][0..], h));
            } else {
                const rb = joinRemoteC(currentRemotePath(s), ui.paneName(p, idx), hrefs[t][0..]);
                href_lens[t] = @intCast(u16, rb.len);
            }
        }
    }
    var failed = false;
    var last_err: []const u8 = "";
    var i: usize = 0;
    while (i < tn) : (i += 1) {
        const idx: usize = @intCast(usize, targets[i]);
        if (s.active_pane == 0) {
            if (idx >= @intCast(usize, p.count)) continue;
            const name = ui.paneName(p, idx);
            var pbuf: [4096]u8 = undefined;
            const full = joinLocal(currentRoot(s), name, pbuf[0..]) orelse {
                failed = true;
                last_err = "InvalidPath";
                continue;
            };
            file_mod.remove(full) catch {
                failed = true;
                last_err = "HttpFailed";
                continue;
            };
        } else {
            if (!s.connected) {
                failed = true;
                last_err = "HttpFailed";
                continue;
            }
            const hlen: usize = @intCast(usize, href_lens[i]);
            if (hlen == 0) {
                failed = true;
                last_err = "InvalidPath";
                continue;
            }
            var rpbuf: [ui.PATH_CAP]u8 = undefined;
            const rpath = ui.copyBytes(rpbuf[0..], hrefs[i][0..hlen]);
            resetArena(s);
            var client = dav_client.initClient(s.arena, s.base_url[0..@intCast(usize, s.base_url_len)], s.auth_buf[0..@intCast(usize, s.auth_len)], s.factory) catch |e| {
                failed = true;
                last_err = appErrorName(e);
                continue;
            };
            dav_client.remove(&client, rpbuf[0..rpath]) catch |e| {
                failed = true;
                last_err = appErrorName(e);
                continue;
            };
            if (ui.paneFindHref(&s.right, rpbuf[0..rpath])) |ridx| {
                ui.paneRemoveAt(&s.right, @intCast(usize, ridx));
            }
        }
    }
    ui.paneClearMarks(p);
    if (failed) setError(s, last_err) else clearNotice(s);
    if (s.active_pane == 0) loadLocal(s);
}

fn confirmAction(ctx: *void) void {
    const s: *State = @ptrCast(*State, ctx);
    const kind = s.confirm_kind;
    ui.setGroupVisible(s, ui.W_CONFIRM, ui.W_CONFIRM_CANCEL, false);
    s.modal = ui.MODAL_NONE;
    s.confirm_kind = 0;
    restoreNoticeAttention(s);
    if (kind == ui.CONFIRM_DELETE) {
        performDelete(s);
    } else if (kind == ui.CONFIRM_QUIT) {
        _ = queue.abortAll(&s.queue, s.now_ms);
        s.quit_requested = true;
        s.resume_conflict_id = 0;
        if (s.modal == ui.MODAL_CONFLICT) {
            ui.setGroupVisible(s, ui.W_CONFLICT, ui.W_CONFLICT_APPLYALL, false);
        }
    }
}

fn acceptConfirm(s: *State) void {
    _ = ui_app.confirmAccept(&s.ui, &s.confirm, s.now_ms);
}

fn paneNav(s: *State, code: u16) bool {
    const p = activePane(s);
    if (p.count == 0) return true;
    const last: i32 = @intCast(i32, p.count) - 1;
    var sel: i32 = @intCast(i32, p.table.selected);
    const vis = ui.paneVisibleRows(s);
    const vis_i: i32 = @intCast(i32, vis);
    if (code == std_ui.KEY_UP or code == 'k') {
        if (sel > 0) sel -= 1;
    } else if (code == std_ui.KEY_DOWN or code == 'j') {
        if (sel < last) sel += 1;
    } else if (code == std_ui.KEY_HOME) {
        sel = 0;
    } else if (code == std_ui.KEY_END) {
        sel = last;
    } else if (code == std_ui_keys.KEY_PGUP) {
        sel -= vis_i;
        if (sel < 0) sel = 0;
    } else if (code == std_ui_keys.KEY_PGDN) {
        sel += vis_i;
        if (sel > last) sel = last;
    } else {
        return false;
    }
    if (sel < 0) sel = 0;
    if (sel > last) sel = last;
    p.table.selected = @intCast(u32, sel);
    var top = p.table.top_row;
    const vis_u: u32 = @intCast(u32, vis);
    if (p.table.selected < top) top = p.table.selected;
    if (p.table.selected >= top + vis_u) top = p.table.selected - vis_u + 1;
    p.table.top_row = top;
    return true;
}

fn markAllVisible(s: *State) void {
    const p = activePane(s);
    const top: usize = @intCast(usize, p.table.top_row);
    const vis: usize = ui.paneVisibleRows(s);
    var end = top + vis;
    if (end > @intCast(usize, p.count)) end = @intCast(usize, p.count);
    var i = top;
    while (i < end) : (i += 1) {
        if (!ui.paneIsReal(p, i)) continue;
        if ((p.flags[i] & ui.PF_MARKED) == 0) p.flags[i] = p.flags[i] | ui.PF_MARKED;
    }
}

fn toggleMarkAdvance(s: *State) void {
    const p = activePane(s);
    const idx: usize = @intCast(usize, p.table.selected);
    if (idx < @intCast(usize, p.count)) ui.paneToggleMark(p, idx);
    const last: i32 = @intCast(i32, p.count) - 1;
    var sel: i32 = @intCast(i32, p.table.selected);
    if (sel < last) sel += 1;
    if (sel < 0) sel = 0;
    p.table.selected = @intCast(u32, sel);
    var top = p.table.top_row;
    const vis: u32 = @intCast(u32, ui.paneVisibleRows(s));
    if (p.table.selected >= top + vis) top = p.table.selected - vis + 1;
    p.table.top_row = top;
}

fn enterLocal(s: *State) void {
    const p = &s.left;
    const idx: usize = @intCast(usize, p.table.selected);
    if (idx >= @intCast(usize, p.count)) return;
    if (ui.paneIsPlaceholder(p, idx)) return;
    const name = ui.paneName(p, idx);
    if (ui.paneIsParent(p, idx)) {
        var pbuf: [ui.PATH_CAP]u8 = undefined;
        const par = parentPath(currentRoot(s), pbuf[0..]) orelse return;
        s.local_root_len = @intCast(u16, ui.copyBytes(s.local_root[0..], par));
        clearNotice(s);
        loadLocal(s);
        return;
    }
    if (ui.paneIsDir(p, idx)) {
        var pbuf: [ui.PATH_CAP]u8 = undefined;
        const full = joinLocal(currentRoot(s), name, pbuf[0..]) orelse {
            setError(s, "InvalidPath");
            return;
        };
        s.local_root_len = @intCast(u16, ui.copyBytes(s.local_root[0..], full));
        clearNotice(s);
        loadLocal(s);
        return;
    }
    // Enter on a local file: no shell-open.
}

fn enterRemote(s: *State) void {
    if (!s.connected) {
        setError(s, "Not connected. F9 to connect.");
        return;
    }
    const p = &s.right;
    const idx: usize = @intCast(usize, p.table.selected);
    if (idx >= @intCast(usize, p.count)) return;
    if (ui.paneIsPlaceholder(p, idx)) return;
    const name = ui.paneName(p, idx);
    if (ui.paneIsParent(p, idx)) {
        const rp = currentRemotePath(s);
        if (rp.len == 0) return;
        var out: [ui.PATH_CAP]u8 = undefined;
        const par = parentPath(rp, out[0..]) orelse "";
        s.remote_path_len = @intCast(u16, ui.copyBytes(s.remote_path[0..], par));
        clearNotice(s);
        _ = loadRemote(s);
        return;
    }
    if (ui.paneIsDir(p, idx)) {
        var rpbuf: [ui.PATH_CAP]u8 = undefined;
        var rpath: []const u8 = ui.paneHref(p, idx);
        if (rpath.len == 0) {
            rpath = joinRemote(currentRemotePath(s), name, rpbuf[0..]) orelse {
                setError(s, "InvalidPath");
                return;
            };
        }
        s.remote_path_len = @intCast(u16, ui.copyBytes(s.remote_path[0..], rpath));
        clearNotice(s);
        _ = loadRemote(s);
        return;
    }
    // Enter on a remote file downloads only the current row and selects it.
    const batch = queue.newBatch(&s.queue);
    var xid: u32 = 0;
    if (!enqueueOne(s, p, idx, queue.OP_COPY, batch, &xid)) {
        setError(s, "Queue full or invalid path.");
        return;
    }
    s.enter_download_id = xid;
    clearNotice(s);
}

fn uploadRead(ctx: *void, dst: []u8) http.HttpError!usize {
    const uc: *UploadCtx = @ptrCast(*UploadCtx, ctx);
    const s = uc.s;
    const t = uc.t;
    const now = s.clock_fn(s.clock_ctx);
    s.now_ms = now;
    if (t.cancelled) return error.Timeout;
    if (now >= t.last_ms and now - t.last_ms > queue.IDLE_TIMEOUT_MS) {
        uc.timeout = true;
        return error.Timeout;
    }
    if (dst.len == 0) return 0;
    var want = dst.len;
    if (want > 65536) want = 65536;
    const n = file_mod.read(uc.f, dst[0..want]) catch {
        uc.io_err = true;
        return error.ConnectFailed;
    };
    if (n == 0) return 0;
    t.last_ms = now;
    t.done += @intCast(u64, n);
    queue.recordBytes(&s.queue, now, @intCast(u64, n));
    s.progress_hook(s.progress_ctx);
    return n;
}

fn downloadWrite(ctx: *void, data: []const u8) http.HttpError!void {
    const dc: *DownloadCtx = @ptrCast(*DownloadCtx, ctx);
    const s = dc.s;
    const t = dc.t;
    const now = s.clock_fn(s.clock_ctx);
    s.now_ms = now;
    if (t.cancelled) return error.Timeout;
    if (now >= t.last_ms and now - t.last_ms > queue.IDLE_TIMEOUT_MS) {
        dc.timeout = true;
        return error.Timeout;
    }
    var off: usize = 0;
    while (off < data.len) {
        const w = file_mod.write(dc.f, data[off..]) catch {
            dc.io_err = true;
            return error.ConnectFailed;
        };
        if (w == 0) {
            dc.io_err = true;
            return error.ConnectFailed;
        }
        off += w;
    }
    if (data.len > 0) {
        t.last_ms = now;
        t.done += @intCast(u64, data.len);
        queue.recordBytes(&s.queue, now, @intCast(u64, data.len));
        s.progress_hook(s.progress_ctx);
    }
}

fn failTransfer(t: *queue.Transfer, reason: []const u8, detail: []const u8) void {
    t.state = queue.STATE_FAILED;
    t.awaiting_conflict = false;
    queue.setReason(t, reason);
    queue.setDetail(t, detail);
}

fn doneTransfer(t: *queue.Transfer, detail: []const u8) void {
    t.state = queue.STATE_DONE;
    t.awaiting_conflict = false;
    t.reason_len = 0;
    queue.setDetail(t, detail);
}

fn execUpload(s: *State, t: *queue.Transfer) void {
    resetArena(s);
    var client = dav_client.initClient(s.arena, s.base_url[0..@intCast(usize, s.base_url_len)], s.auth_buf[0..@intCast(usize, s.auth_len)], s.factory) catch |e| {
        failTransfer(t, appErrorName(e), "");
        return;
    };
    var rpbuf: [ui.PATH_CAP]u8 = undefined;
    const rpath = joinRemote(queue.dstDir(t), queue.dstName(t), rpbuf[0..]) orelse {
        failTransfer(t, "InvalidPath", "");
        return;
    };
    const src_path = queue.srcPath(t);
    var f = file_mod.open(s.arena, src_path, file_mod.Mode.Read) catch {
        failTransfer(t, "InvalidPath", "local open");
        return;
    };
    var uc = UploadCtx{ .s = s, .t = t, .f = &f, .io_err = false, .timeout = false };
    var src = http.RequestSource{ .state = @ptrCast(*void, &uc), .read_fn = uploadRead };
    var resp: http.Response = undefined;
    dav.putFromSource(&client, rpath, &src, t.size, "application/octet-stream", "", &resp) catch |e| {
        file_mod.close(&f);
        if (t.cancelled) {
            doneTransfer(t, "cancelled");
            return;
        }
        if (uc.timeout) {
            failTransfer(t, "HttpFailed", "timeout");
            return;
        }
        if (uc.io_err) {
            failTransfer(t, "HttpFailed", "local io");
            return;
        }
        failTransfer(t, queue.errorName(e), "");
        return;
    };
    file_mod.close(&f);
    if (t.op == queue.OP_MOVE) {
        file_mod.remove(src_path) catch {
            failTransfer(t, "HttpFailed", "local delete");
            return;
        };
    }
    if (t.size == 0) t.done = t.done;
    doneTransfer(t, "");
}

fn execDownload(s: *State, t: *queue.Transfer) void {
    resetArena(s);
    var client = dav_client.initClient(s.arena, s.base_url[0..@intCast(usize, s.base_url_len)], s.auth_buf[0..@intCast(usize, s.auth_len)], s.factory) catch |e| {
        failTransfer(t, appErrorName(e), "");
        return;
    };
    const remote_path = queue.srcPath(t);
    var lbuf: [4096]u8 = undefined;
    const lpath = localTargetPath(s, t, lbuf[0..]) orelse {
        failTransfer(t, "InvalidPath", "");
        return;
    };
    var f = file_mod.open(s.arena, lpath, file_mod.Mode.Write) catch {
        failTransfer(t, "InvalidPath", "local open");
        return;
    };
    var dc = DownloadCtx{ .s = s, .t = t, .f = &f, .io_err = false, .timeout = false };
    var rs = http.ResponseSink{ .state = @ptrCast(*void, &dc), .write_fn = downloadWrite };
    var head: http.Response = undefined;
    var headers: [1]http.Header = undefined;
    dav.getToSink(&client, remote_path, headers[0..0], &rs, &head) catch |e| {
        file_mod.close(&f);
        file_mod.remove(lpath) catch {};
        if (t.cancelled) {
            doneTransfer(t, "cancelled");
            return;
        }
        if (dc.timeout) {
            failTransfer(t, "HttpFailed", "timeout");
            return;
        }
        if (dc.io_err) {
            failTransfer(t, "HttpFailed", "local io");
            return;
        }
        failTransfer(t, queue.errorName(e), "");
        return;
    };
    file_mod.close(&f);
    if (t.op == queue.OP_MOVE) {
        dav.delete(&client, remote_path, "") catch |e| {
            failTransfer(t, queue.errorName(e), "");
            return;
        };
    }
    doneTransfer(t, "");
}

fn selectLocalByName(s: *State, name: []const u8) void {
    var i: usize = 0;
    while (i < @intCast(usize, s.left.count)) : (i += 1) {
        if (eqNoCase(ui.paneName(&s.left, i), name)) {
            s.left.table.selected = @intCast(u32, i);
            const vis = ui.paneVisibleRows(s);
            if (i >= vis) s.left.table.top_row = @intCast(u32, i - vis + 1) else s.left.table.top_row = 0;
            return;
        }
    }
}

fn afterTransfer(s: *State, t: *queue.Transfer) void {
    if (t.state == queue.STATE_DONE and t.detail_len == 0) {
        if (t.dir == queue.DIR_UP) {
            clearNotice(s);
            if (eqAscii(currentRemotePath(s), queue.dstDir(t))) {
                var hrefbuf: [ui.PATH_CAP]u8 = undefined;
                const href = joinRemoteC(queue.dstDir(t), queue.dstName(t), hrefbuf[0..]);
                var lbuf: [16]u8 = undefined;
                const loc = remoteLocalName(queue.dstName(t), href, lbuf[0..]);
                const dcode = ui.dateCodeFromUnix(time_mod.wallClockUnix());
                ui.paneUpsertRemote(&s.right, queue.dstName(t), href, loc, dcode, t.size, 0);
            }
            if (t.op == queue.OP_MOVE) {
                loadLocal(s);
            }
        } else {
            if (t.op == queue.OP_MOVE) {
                if (ui.paneFindHref(&s.right, queue.srcPath(t))) |ridx| {
                    ui.paneRemoveAt(&s.right, @intCast(usize, ridx));
                } else if (ui.paneFind(&s.right, queue.srcName(t))) |ridx2| {
                    ui.paneRemoveAt(&s.right, @intCast(usize, ridx2));
                }
            }
            clearNotice(s);
            loadLocal(s);
            var lbuf: [4096]u8 = undefined;
            if (localTargetPath(s, t, lbuf[0..])) |lpath| {
                selectLocalByName(s, baseName(lpath));
            }
            if (s.enter_download_id == t.id) {
                s.active_pane = 0;
                ui.setFocusId(s, ui.W_PANE_L);
                s.enter_download_id = 0;
            }
        }
    } else if (t.state == queue.STATE_FAILED) {
        var mbuf: [ui_app.ATTENTION_MAX]u8 = undefined;
        var p: usize = 0;
        appendStr(mbuf[0..], &p, "Transfer failed: ");
        appendStr(mbuf[0..], &p, queue.srcName(t));
        appendStr(mbuf[0..], &p, ": ");
        appendStr(mbuf[0..], &p, queue.reasonText(t));
        if (queue.detailText(t).len > 0) {
            appendStr(mbuf[0..], &p, " (");
            appendStr(mbuf[0..], &p, queue.detailText(t));
            appendStr(mbuf[0..], &p, ")");
        }
        setError(s, mbuf[0..p]);
    }
}

pub fn tick(s: *State, now_ms: u32) void {
    s.now_ms = now_ms;
    if (s.quit_requested) return;
    const aslot = queue.findActiveSlot(&s.queue);
    if (aslot >= 0) {
        const at = &s.queue.items[@intCast(usize, aslot)];
        if (at.awaiting_conflict) {
            if (s.modal == ui.MODAL_NONE) openConflict(s, at, now_ms);
            return;
        }
        execTransfer(s, at);
        afterTransfer(s, at);
        return;
    }
    const nslot = queue.findNextQueuedSlot(&s.queue);
    if (nslot < 0) return;
    const t = &s.queue.items[@intCast(usize, nslot)];
    t.state = queue.STATE_ACTIVE;
    t.awaiting_conflict = false;
    t.cancelled = false;
    t.policy = queue.POLICY_NONE;
    t.done = 0;
    t.reason_len = 0;
    t.detail_len = 0;
    t.start_ms = now_ms;
    t.last_ms = now_ms;
    s.queue.selected_id = t.id;
    const ap = queue.applyAllFor(&s.queue, t.batch);
    if (ap != queue.POLICY_NONE) {
        applyPolicy(s, t, ap, false);
    }
    if (t.state == queue.STATE_DONE) {
        return;
    }
    if (t.awaiting_conflict) {
        openConflict(s, t, now_ms);
        return;
    }
    if (t.policy == queue.POLICY_NONE and detectConflict(s, t)) {
        t.awaiting_conflict = true;
        openConflict(s, t, now_ms);
        return;
    }
    execTransfer(s, t);
    afterTransfer(s, t);
}

fn execTransfer(s: *State, t: *queue.Transfer) void {
    s.now_ms = s.clock_fn(s.clock_ctx);
    t.last_ms = s.now_ms;
    queue.recordBytes(&s.queue, s.now_ms, 0);
    if (t.dir == queue.DIR_UP) execUpload(s, t) else execDownload(s, t);
}

fn isLetter(code: u16, lower: u16) bool {
    return code == lower or code == lower - 32;
}

fn ctrlDown(ev: *const std_ui.UiEvent) bool {
    return (ev.mods & std_ui.MOD_CTRL) != 0;
}

fn eventChar(ev: *const std_ui.UiEvent) u8 {
    if (ev.kind == .char) return ev.ch;
    if (ev.kind == .key) {
        if ((ev.mods & std_ui.MOD_CTRL) != 0) return 0;
        if (ev.code >= 'a' and ev.code <= 'z') return @intCast(u8, ev.code);
        if (ev.code >= 'A' and ev.code <= 'Z') return @intCast(u8, ev.code + 32);
    }
    return 0;
}

fn handlePassEdit(s: *State, ev: *const std_ui.UiEvent) bool {
    if (ev.kind == .char) {
        if (ev.ch >= 32 and ev.ch <= 126 and s.pass_len < 127) {
            s.pass_buf[@intCast(usize, s.pass_len)] = ev.ch;
            s.pass_len += 1;
        }
        return true;
    }
    if (ev.kind == .key) {
        if (ev.code == std_ui.KEY_BACKSPACE) {
            if (s.pass_len > 0) s.pass_len -= 1;
            return true;
        }
        if (ev.code == std_ui.KEY_DELETE) {
            s.pass_len = 0;
            return true;
        }
    }
    return false;
}

fn handleModalEnter(s: *State, ev: *const std_ui.UiEvent) void {
    _ = ev;
    if (s.modal == ui.MODAL_PROMPT) {
        submitPrompt(s);
        return;
    }
    if (s.modal == ui.MODAL_CONNECT) {
        const f = s.ui.focus;
        if (f == ui.W_CONN_REMEMBER) {
            toggleRemember(s);
        } else if (f == ui.W_CONN_DISCONNECT) {
            if (s.connected) disconnect(s);
        } else if (f == ui.W_CONN_CANCEL) {
            closeConnect(s);
        } else {
            submitConnect(s);
        }
        return;
    }
    if (s.modal == ui.MODAL_CONFLICT) {
        if (s.ui.focus == ui.W_CONFLICT_APPLYALL) {
            toggleApplyAll(s);
        } else if (s.ui.focus == ui.W_CONFLICT_SKIP) {
            resolveConflict(s, queue.POLICY_SKIP, s.conflict_apply_all);
        } else if (s.ui.focus == ui.W_CONFLICT_RENAME) {
            resolveConflict(s, queue.POLICY_RENAME, s.conflict_apply_all);
        } else if (s.ui.focus == ui.W_CONFLICT_CANCEL) {
            resolveConflict(s, queue.POLICY_CANCEL, false);
        } else {
            resolveConflict(s, queue.POLICY_OVERWRITE, s.conflict_apply_all);
        }
        return;
    }
    if (s.modal == ui.MODAL_CONFIRM) {
        if (s.ui.focus == ui.W_CONFIRM_CANCEL) {
            closeConfirmCancel(s);
        } else if (s.ui.focus == ui.W_CONFIRM_OK) {
            acceptConfirm(s);
        } else {
            closeConfirmCancel(s);
        }
        return;
    }
}

fn handleModalShortcut(s: *State, ch: u8) bool {
    if (s.modal == ui.MODAL_CONFLICT) {
        if (ch == 'o') {
            resolveConflict(s, queue.POLICY_OVERWRITE, s.conflict_apply_all);
            return true;
        }
        if (ch == 's') {
            resolveConflict(s, queue.POLICY_SKIP, s.conflict_apply_all);
            return true;
        }
        if (ch == 'r') {
            resolveConflict(s, queue.POLICY_RENAME, s.conflict_apply_all);
            return true;
        }
        if (ch == 'c') {
            resolveConflict(s, queue.POLICY_CANCEL, false);
            return true;
        }
        if (ch == 'a') {
            toggleApplyAll(s);
            return true;
        }
    }
    if (s.modal == ui.MODAL_CONFIRM) {
        if (ch == 'y') {
            acceptConfirm(s);
            return true;
        }
        if (ch == 'n') {
            closeConfirmCancel(s);
            return true;
        }
    }
    return false;
}

fn handleModalEsc(s: *State) void {
    if (s.modal == ui.MODAL_CONNECT) {
        closeConnect(s);
    } else if (s.modal == ui.MODAL_CONFLICT) {
        resolveConflict(s, queue.POLICY_CANCEL, false);
    } else if (s.modal == ui.MODAL_PROMPT) {
        closePrompt(s);
    } else if (s.modal == ui.MODAL_CONFIRM) {
        closeConfirmCancel(s);
    }
}

fn openCurrentModalForResume(s: *State) void {
    if (s.resume_conflict_id == 0) return;
    const id = s.resume_conflict_id;
    s.resume_conflict_id = 0;
    const rslot = queue.findSlotById(&s.queue, id);
    if (rslot >= 0) {
        const rt = &s.queue.items[@intCast(usize, rslot)];
        if (rt.awaiting_conflict and s.modal == ui.MODAL_NONE) openConflict(s, rt, s.now_ms);
    }
}

fn handleModalEvent(s: *State, ev: *const std_ui.UiEvent) void {
    if (s.modal == ui.MODAL_HELP) return;
    if (ev.kind == .mouse_down or ev.kind == .mouse_up or ev.kind == .mouse_move or ev.kind == .wheel) {
        _ = std_ui.uiHandle(&s.ui, ev);
        return;
    }
    if (ev.kind == .key) {
        if (ev.code == std_ui.KEY_ESC) {
            handleModalEsc(s);
            return;
        }
        if (ev.code == std_ui.KEY_TAB) {
            _ = std_ui.uiHandle(&s.ui, ev);
            return;
        }
        if (ev.code == std_ui.KEY_ENTER) {
            handleModalEnter(s, ev);
            return;
        }
        if (s.modal == ui.MODAL_CONNECT and s.ui.focus == ui.W_CONN_PASS) {
            if (handlePassEdit(s, ev)) return;
        }
        const ch = eventChar(ev);
        if (ch != 0) {
            if (handleModalShortcut(s, ch)) return;
            if (s.modal == ui.MODAL_CONNECT and s.ui.focus == ui.W_CONN_REMEMBER and ch == ' ') {
                toggleRemember(s);
                return;
            }
            return;
        }
        _ = std_ui.uiHandle(&s.ui, ev);
        return;
    }
    if (ev.kind == .char) {
        if (s.modal == ui.MODAL_CONNECT and s.ui.focus == ui.W_CONN_PASS) {
            _ = handlePassEdit(s, ev);
            return;
        }
        if (handleModalShortcut(s, ev.ch)) return;
        if (s.modal == ui.MODAL_CONNECT and s.ui.focus == ui.W_CONN_REMEMBER and ev.ch == ' ') {
            toggleRemember(s);
            return;
        }
        if (s.modal == ui.MODAL_CONNECT or s.modal == ui.MODAL_PROMPT) {
            _ = std_ui.uiHandle(&s.ui, ev);
        }
        return;
    }
    _ = std_ui.uiHandle(&s.ui, ev);
}

fn handleQuitKey(s: *State, now: u32) void {
    openQuitConfirm(s, now);
}

fn escHierarchy(s: *State) void {
    if (s.help.open) {
        closeHelp(s, s.now_ms);
        return;
    }
    if (s.modal != ui.MODAL_NONE) {
        handleModalEsc(s);
        return;
    }
    if (s.queue_expanded) {
        s.queue_expanded = false;
        if (s.active_pane == 1) ui.setFocusId(s, ui.W_PANE_R) else ui.setFocusId(s, ui.W_PANE_L);
        return;
    }
    if (s.notice_is_error) {
        clearNotice(s);
        return;
    }
    if (s.active_pane == 1) {
        const rp = currentRemotePath(s);
        if (rp.len > 0 and s.connected) {
            var out: [ui.PATH_CAP]u8 = undefined;
            const par = parentPath(rp, out[0..]) orelse "";
            s.remote_path_len = @intCast(u16, ui.copyBytes(s.remote_path[0..], par));
            _ = loadRemote(s);
        }
    } else {
        var out: [ui.PATH_CAP]u8 = undefined;
        if (parentPath(currentRoot(s), out[0..])) |par| {
            s.local_root_len = @intCast(u16, ui.copyBytes(s.local_root[0..], par));
            loadLocal(s);
        }
    }
}

fn switchPane(s: *State) void {
    s.active_pane = 1 - s.active_pane;
    if (s.queue_expanded) return;
    if (s.active_pane == 1) ui.setFocusId(s, ui.W_PANE_R) else ui.setFocusId(s, ui.W_PANE_L);
}

fn toggleQueueExpand(s: *State) void {
    s.queue_expanded = !s.queue_expanded;
    if (s.queue_expanded) {
        ui.setFocusId(s, ui.W_QUEUE);
    } else if (s.active_pane == 1) {
        ui.setFocusId(s, ui.W_PANE_R);
    } else {
        ui.setFocusId(s, ui.W_PANE_L);
    }
}

fn queueKeyChar(s: *State, ch: u8) bool {
    if (ch == 'c') {
        const r = queue.cancelSelected(&s.queue, s.now_ms);
        if (r == 1) {
            setError(s, "Cancel requested.");
        } else if (r == 2) {
            clearNotice(s);
        }
        return true;
    }
    if (ch == 'r') {
        if (queue.retrySelected(&s.queue)) clearNotice(s);
        return true;
    }
    return false;
}

pub fn handleEvent(s: *State, ev: *std_ui.UiEvent) bool {
    ui_replay.normalizeEventCode(ev);
    s.now_ms = ev.now_ms;
    if (s.quit_requested) return true;
    if (ev.kind == .timer) {
        tick(s, ev.now_ms);
        return true;
    }
    if (s.help.open) {
        if (ev.kind == .key) {
            if (ev.code == std_ui_keys.KEY_F1 or ev.code == std_ui.KEY_ESC or ev.code == std_ui.KEY_ENTER) {
                closeHelp(s, ev.now_ms);
                return true;
            }
        }
        return true;
    }
    if (ev.kind == .key) {
        if (ev.code == std_ui_keys.KEY_F1) {
            openHelp(s, ev.now_ms);
            return true;
        }
        if (s.modal == ui.MODAL_NONE and ctrlDown(ev) and isLetter(ev.code, 116)) {
            _ = ui_app.handleCtrlT(&s.ui, ev, s.theme_ctx, s.theme_cycle_fn);
            return true;
        }
        if (ev.code == std_ui_keys.KEY_F10 and (s.modal == ui.MODAL_NONE or s.modal == ui.MODAL_CONFLICT)) {
            handleQuitKey(s, ev.now_ms);
            return true;
        }
    }
    if (s.modal != ui.MODAL_NONE) {
        handleModalEvent(s, ev);
        return true;
    }
    if (ev.kind == .key) {
        if (ev.code == std_ui.KEY_TAB) {
            switchPane(s);
            return true;
        }
        if (ctrlDown(ev) and isLetter(ev.code, 108)) {
            openPrompt(s, ui.PROMPT_LOCAL_ROOT);
            return true;
        }
        if (ctrlDown(ev) and isLetter(ev.code, 114)) {
            openPrompt(s, ui.PROMPT_REMOTE_ROOT);
            return true;
        }
        if (ctrlDown(ev) and isLetter(ev.code, 113)) {
            toggleQueueExpand(s);
            return true;
        }
        if (ctrlDown(ev) and isLetter(ev.code, 97)) {
            markAllVisible(s);
            return true;
        }
        if (ev.code == std_ui_keys.KEY_INSERT) {
            toggleMarkAdvance(s);
            return true;
        }
        if (ev.code == std_ui_keys.KEY_F5) {
            startTransfer(s, queue.OP_COPY);
            return true;
        }
        if (ev.code == std_ui_keys.KEY_F6) {
            startTransfer(s, queue.OP_MOVE);
            return true;
        }
        if (ev.code == std_ui_keys.KEY_F7) {
            openPrompt(s, ui.PROMPT_MKDIR);
            return true;
        }
        if (ev.code == std_ui_keys.KEY_F8) {
            openDeleteConfirm(s, ev.now_ms);
            return true;
        }
        if (ev.code == std_ui_keys.KEY_F9) {
            openConnect(s);
            return true;
        }
        if (ev.code == std_ui_keys.KEY_F2) {
            openPrompt(s, ui.PROMPT_RENAME);
            return true;
        }
        if (ev.code == std_ui.KEY_ENTER) {
            if (s.active_pane == 1) enterRemote(s) else enterLocal(s);
            return true;
        }
        if (ev.code == std_ui.KEY_ESC) {
            escHierarchy(s);
            return true;
        }
        const nav = if (s.queue_expanded) false else paneNav(s, ev.code);
        if (nav) return true;
        if (s.queue_expanded) {
            if (ev.code == std_ui.KEY_UP) {
                queue.moveSelection(&s.queue, -1);
                return true;
            }
            if (ev.code == std_ui.KEY_DOWN) {
                queue.moveSelection(&s.queue, 1);
                return true;
            }
            if (ev.code == std_ui.KEY_HOME) {
                queue.ensureSelection(&s.queue);
                const s0 = queue.displaySlot(&s.queue, 0);
                if (s0 >= 0) s.queue.selected_id = s.queue.items[@intCast(usize, s0)].id;
                return true;
            }
            if (ev.code == std_ui.KEY_END) {
                if (s.queue.count > 0) {
                    const se = queue.displaySlot(&s.queue, @intCast(u16, s.queue.count - 1));
                    if (se >= 0) s.queue.selected_id = s.queue.items[@intCast(usize, se)].id;
                }
                return true;
            }

            if (ev.code == std_ui_keys.KEY_PGUP) {
                queue.moveSelection(&s.queue, -5);
                return true;
            }
            if (ev.code == std_ui_keys.KEY_PGDN) {
                queue.moveSelection(&s.queue, 5);
                return true;
            }
        }
        return false;
    }
    if (ev.kind == .char) {
        if (s.queue_expanded and (ev.ch == 'j' or ev.ch == 'k')) {
            queue.moveSelection(&s.queue, if (ev.ch == 'j') 1 else -1);
            return true;
        }
        if (!s.queue_expanded and (ev.ch == 'j' or ev.ch == 'k')) {
            if (ev.ch == 'j') _ = paneNav(s, std_ui.KEY_DOWN) else _ = paneNav(s, std_ui.KEY_UP);
            return true;
        }
        if (queueKeyChar(s, ev.ch)) return true;
        return false;
    }
    return false;
}

pub fn onWidgetEvent(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    const s: *State = @ptrCast(*State, ctx);
    if (ev.kind != .mouse_up and !(ev.kind == .key and ev.code == std_ui.KEY_ENTER)) return false;
    if (id == ui.W_HELP_CLOSE) {
        closeHelp(s, s.now_ms);
        return true;
    }
    if (id == ui.W_CONN_REMEMBER) {
        toggleRemember(s);
        return true;
    }
    if (id == ui.W_CONN_OK) {
        submitConnect(s);
        return true;
    }
    if (id == ui.W_CONN_DISCONNECT) {
        if (s.connected) disconnect(s);
        return true;
    }
    if (id == ui.W_CONN_CANCEL) {
        closeConnect(s);
        return true;
    }
    if (id == ui.W_CONFLICT_APPLYALL) {
        toggleApplyAll(s);
        return true;
    }
    if (id == ui.W_CONFLICT_OVERWRITE) {
        resolveConflict(s, queue.POLICY_OVERWRITE, s.conflict_apply_all);
        return true;
    }
    if (id == ui.W_CONFLICT_SKIP) {
        resolveConflict(s, queue.POLICY_SKIP, s.conflict_apply_all);
        return true;
    }
    if (id == ui.W_CONFLICT_RENAME) {
        resolveConflict(s, queue.POLICY_RENAME, s.conflict_apply_all);
        return true;
    }
    if (id == ui.W_CONFLICT_CANCEL) {
        resolveConflict(s, queue.POLICY_CANCEL, false);
        return true;
    }
    if (id == ui.W_PROMPT_OK) {
        submitPrompt(s);
        return true;
    }
    if (id == ui.W_PROMPT_CANCEL) {
        closePrompt(s);
        return true;
    }
    if (id == ui.W_CONFIRM_OK) {
        acceptConfirm(s);
        return true;
    }
    if (id == ui.W_CONFIRM_CANCEL) {
        closeConfirmCancel(s);
        return true;
    }
    return false;
}

pub fn initState(s: *State, arena: *std_arena.Arena, backend: std_ui.UiBackend, factory: *http.TransportFactory, cred_path: []const u8, local_root: []const u8) void {
    ui.initState(s, arena, backend, factory, cred_path);
    s.local_root_len = @intCast(u16, ui.copyBytes(s.local_root[0..], local_root));
    ui.setEventHook(s, onWidgetEvent, @ptrCast(*void, s));
    ui_app.confirmConfigure(&s.confirm, ui.W_CONFIRM, @ptrCast(*void, s), confirmAction);
    ui.setWidgetText(s, ui.W_SEP, s.notice_buf[0..100]);
    clearNotice(s);
    loadLocal(s);
    ui.paneClear(&s.right);
    ui.paneAddPlaceholder(&s.right, "Not connected. F9 to connect.", false);
    s.right.table.selected = 0;
}

pub fn statusText(s: *State) []const u8 {
    return ui.statusText(s);
}

pub fn dumpCells(s: *State, out: []u8) usize {
    return ui.dumpCells(s, out);
}

pub fn dumpSemantic(s: *State, out: []u8) usize {
    return ui.dumpSemantic(s, out);
}

pub fn draw(s: *State, now_ms: u32) void {
    ui.drawState(s, now_ms);
}
