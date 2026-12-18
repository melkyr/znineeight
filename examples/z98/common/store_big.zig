const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const state_mod = @import("std_state.zig");

pub const MAX_BIG_BYTES: usize = 65536;
pub const FRAME_OVERHEAD: usize = 24;
const READ_BUF_BYTES: usize = MAX_BIG_BYTES + 32;
const SIBLING_BUF: usize = 512;

pub const StoreError = error{
    OutOfMemory,
    TooLarge,
    ReadFailed,
    WriteFailed,
    CrcMismatch,
    RenameFailed,
};

pub const StoreIo = state_mod.StateIo;

pub fn storeIoDefault() StoreIo {
    return state_mod.stateIoDefault();
}

fn sibling(path: []const u8, ext: []const u8, out: []u8) ?[]const u8 {
    var dot: usize = path.len;
    var i: usize = path.len;
    while (i > 0) {
        i -= 1;
        const c = path[i];
        if (c == '/' or c == '\\') break;
        if (c == '.') dot = i;
    }
    if (dot + ext.len > out.len) return null;
    var j: usize = 0;
    while (j < dot) : (j += 1) out[j] = path[j];
    j = 0;
    while (j < ext.len) : (j += 1) out[dot + j] = ext[j];
    return out[0 .. dot + ext.len];
}

fn readRawBound(path: []const u8, buf: []u8, out_len: *usize) StoreError!void {
    var tiny: [1]u8 = undefined;
    var ta = arena_mod.init(tiny[0..]);
    var f = file_mod.open(&ta, path, file_mod.Mode.Read) catch return error.ReadFailed;
    var n: usize = 0;
    while (n < buf.len) {
        const r = file_mod.read(&f, buf[n..]) catch {
            file_mod.close(&f);
            return error.ReadFailed;
        };
        if (r == 0) break;
        n += r;
    }
    file_mod.close(&f);
    if (n == buf.len) return error.TooLarge;
    out_len.* = n;
}

pub fn writeBig(path: []const u8, body: []const u8) StoreError!void {
    var io = storeIoDefault();
    return writeBigWith(&io, path, body);
}

pub fn writeBigWith(io: *const StoreIo, path: []const u8, body: []const u8) StoreError!void {
    if (body.len > MAX_BIG_BYTES) return error.TooLarge;

    var tp_buf: [SIBLING_BUF]u8 = undefined;
    var bk_buf: [SIBLING_BUF]u8 = undefined;
    const tp = sibling(path, ".tp", tp_buf[0..]) orelse return error.WriteFailed;
    const bk = sibling(path, ".bk", bk_buf[0..]) orelse return error.WriteFailed;

    var frame: [READ_BUF_BYTES]u8 = undefined;
    const total = state_mod.encodeTextFrame(body, frame[0..]) orelse return error.TooLarge;

    io.write_fn(tp, frame[0..total]) catch return error.WriteFailed;

    var vlen: usize = 0;
    readRawBound(tp, frame[0..], &vlen) catch return error.WriteFailed;
    const back = state_mod.parseTextFrame(frame[0..vlen]) catch return error.WriteFailed;
    if (back.len != body.len) return error.WriteFailed;

    if (file_mod.exists(bk)) {
        io.remove_fn(bk) catch return error.WriteFailed;
    }

    var had_backup = false;
    if (file_mod.exists(path)) {
        io.rename_fn(path, bk) catch return error.RenameFailed;
        had_backup = true;
    }

    io.rename_fn(tp, path) catch {
        if (had_backup) {
            io.rename_fn(bk, path) catch {};
        }
        return error.RenameFailed;
    };
}

pub fn readBig(arena: *arena_mod.Arena, path: []const u8) StoreError![]u8 {
    var buf: [READ_BUF_BYTES]u8 = undefined;
    var n: usize = 0;
    readRawBound(path, buf[0..], &n) catch |e| {
        if (e == error.TooLarge) return error.TooLarge;
        return error.ReadFailed;
    };
    const body = state_mod.parseTextFrame(buf[0..n]) catch |e| {
        if (e == error.CrcMismatch) return error.CrcMismatch;
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.ReadFailed;
    };
    if (body.len > MAX_BIG_BYTES) return error.TooLarge;
    const raw = arena_mod.alloc(arena, body.len + 1) catch return error.OutOfMemory;
    var i: usize = 0;
    while (i < body.len) : (i += 1) raw[i] = body[i];
    return raw[0..body.len];
}
