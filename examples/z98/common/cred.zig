// cred.zig — shared credential state and redaction for Z98 publish apps
// (P5-M4C Task 9B).
//
// CredentialSlot is a fixed 2 KB text buffer; there is no hidden heap. save and
// load go through std_state (CRC + `.tp`/`.bk` rollback), so a corrupt or
// partially written credential file is rejected before the slot changes.
// forget removes the credential file plus its `.tp`/`.bk` siblings and zeroes
// the slot. Access/JWT tokens stay memory-only; callers persist only the
// long-lived credential (IA key pair, Bluesky app password, YouTube refresh
// token, or BYO client id/secret) through this slot.
//
// installCrashRedaction() is called before any credential is loaded. Once
// installed, save/load register the secret bytes in a fixed in-memory table;
// redactCrashState masks every registered secret occurrence in a byte buffer.
// redactForLog never returns slot contents. No function formats a secret into
// an error or log string.
//
// Z98 subset only; direct std imports.

const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const state_mod = @import("std_state.zig");

pub const SLOT_BYTES: usize = 2048;

pub const CredentialSlot = struct {
    bytes: [SLOT_BYTES]u8,
    len: usize,
};

pub const CredError = error{
    ReadFailed,
    WriteFailed,
    CrcMismatch,
    RenameFailed,
    OutOfMemory,
    TooLarge,
};

const STATE_BUF: usize = 4096;
const SIBLING_BUF: usize = 4096;
const PATH_LIMIT: usize = 4096;
const MAX_REG: usize = 8;
const MASK: u8 = '*';
const LOG_MARKER: []const u8 = "[redacted]";

var g_installed: bool = false;
var g_reg: [MAX_REG][SLOT_BYTES]u8 = undefined;
var g_reg_lens: [MAX_REG]usize = undefined;
var g_reg_count: usize = 0;

fn mapState(e: state_mod.StateError) CredError {
    if (e == error.ReadFailed) return error.ReadFailed;
    if (e == error.WriteFailed) return error.WriteFailed;
    if (e == error.CrcMismatch) return error.CrcMismatch;
    if (e == error.RenameFailed) return error.RenameFailed;
    return error.OutOfMemory;
}

fn copyBytes(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[i] = src[i];
}

fn equalBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn matchesAt(text: []const u8, at: usize, secret: []const u8) bool {
    var i: usize = 0;
    while (i < secret.len) : (i += 1) {
        if (text[at + i] != secret[i]) return false;
    }
    return true;
}

fn wipeRegistry() void {
    var r: usize = 0;
    while (r < MAX_REG) : (r += 1) {
        var i: usize = 0;
        while (i < SLOT_BYTES) : (i += 1) g_reg[r][i] = 0;
        g_reg_lens[r] = 0;
    }
    g_reg_count = 0;
}

fn registerSecret(bytes: []const u8) void {
    if (bytes.len == 0 or bytes.len > SLOT_BYTES) return;
    var r: usize = 0;
    while (r < g_reg_count) : (r += 1) {
        if (g_reg_lens[r] == bytes.len and equalBytes(g_reg[r][0..g_reg_lens[r]], bytes)) return;
    }
    var idx: usize = g_reg_count;
    if (idx >= MAX_REG) {
        var j: usize = 1;
        while (j < MAX_REG) : (j += 1) {
            var k: usize = 0;
            while (k < SLOT_BYTES) : (k += 1) g_reg[j - 1][k] = g_reg[j][k];
            g_reg_lens[j - 1] = g_reg_lens[j];
        }
        idx = MAX_REG - 1;
        g_reg_count = MAX_REG;
        var z: usize = 0;
        while (z < SLOT_BYTES) : (z += 1) g_reg[idx][z] = 0;
    } else {
        g_reg_count += 1;
    }
    var k: usize = 0;
    while (k < bytes.len) : (k += 1) g_reg[idx][k] = bytes[k];
    while (k < SLOT_BYTES) : (k += 1) g_reg[idx][k] = 0;
    g_reg_lens[idx] = bytes.len;
}

fn unregisterSecret(bytes: []const u8) void {
    if (bytes.len == 0 or bytes.len > SLOT_BYTES) return;
    var r: usize = 0;
    while (r < g_reg_count) {
        if (g_reg_lens[r] == bytes.len and equalBytes(g_reg[r][0..g_reg_lens[r]], bytes)) {
            var j: usize = r;
            while (j + 1 < g_reg_count) : (j += 1) {
                g_reg_lens[j] = g_reg_lens[j + 1];
                var k: usize = 0;
                while (k < SLOT_BYTES) : (k += 1) g_reg[j][k] = g_reg[j + 1][k];
            }
            g_reg_count -= 1;
        } else {
            r += 1;
        }
    }
    var z: usize = g_reg_count;
    while (z < MAX_REG) : (z += 1) {
        var k: usize = 0;
        while (k < SLOT_BYTES) : (k += 1) g_reg[z][k] = 0;
        g_reg_lens[z] = 0;
    }
}

fn wipeSlot(slot: *CredentialSlot) void {
    var i: usize = 0;
    while (i < SLOT_BYTES) : (i += 1) slot.bytes[i] = 0;
    slot.len = 0;
}

fn siblingPath(path: []const u8, ext: []const u8, out: []u8) ?[]const u8 {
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

fn removeIfPresent(path: []const u8) bool {
    if (path.len >= PATH_LIMIT) return false;
    if (!file_mod.exists(path)) return true;
    file_mod.remove(path) catch return false;
    return true;
}

pub fn installCrashRedaction() void {
    g_installed = true;
    wipeRegistry();
}

pub fn hasSecrets() bool {
    return g_reg_count != 0;
}

// Register an app-parsed secret/credential body with the same crash-redaction
// registry used by save/load (plain-INI fallback and parsed password callers).
pub fn registerRedactionSecret(bytes: []const u8) void {
    registerSecret(bytes);
}

pub fn save(slot: *const CredentialSlot, path: []const u8) CredError!void {
    if (slot.len > SLOT_BYTES) return error.TooLarge;
    state_mod.writeTextState(path, slot.bytes[0..slot.len]) catch |e| return mapState(e);
    registerSecret(slot.bytes[0..slot.len]);
}

pub fn load(slot: *CredentialSlot, path: []const u8) CredError!void {
    var store: [STATE_BUF]u8 = undefined;
    var ar = arena_mod.init(store[0..]);
    const body = state_mod.readTextState(&ar, path) catch |e| return mapState(e);
    if (body.len > SLOT_BYTES) return error.TooLarge;
    wipeSlot(slot);
    copyBytes(slot.bytes[0..body.len], body);
    slot.len = body.len;
    registerSecret(slot.bytes[0..slot.len]);
}

pub fn forget(slot: *CredentialSlot, path: []const u8) void {
    var n: usize = slot.len;
    if (n > SLOT_BYTES) n = 0;
    var failed = false;
    if (path.len >= PATH_LIMIT) {
        failed = true;
    } else if (!removeIfPresent(path)) {
        failed = true;
    }
    var buf: [SIBLING_BUF]u8 = undefined;
    if (siblingPath(path, ".bk", buf[0..])) |p| {
        if (!removeIfPresent(p)) failed = true;
    } else {
        failed = true;
    }
    if (siblingPath(path, ".tp", buf[0..])) |p| {
        if (!removeIfPresent(p)) failed = true;
    } else {
        failed = true;
    }
    if (failed) {
        registerSecret(slot.bytes[0..n]);
        wipeSlot(slot);
        return;
    }
    unregisterSecret(slot.bytes[0..n]);
    wipeSlot(slot);
}

pub fn redactForLog(slot: *const CredentialSlot) []const u8 {
    _ = slot;
    return LOG_MARKER;
}

pub fn redactCrashState(text: []u8) void {
    if (!g_installed) return;
    var at: usize = 0;
    while (at < text.len) {
        var best_len: usize = 0;
        var r: usize = 0;
        while (r < g_reg_count) : (r += 1) {
            const secret_len = g_reg_lens[r];
            if (secret_len > best_len and at + secret_len <= text.len) {
                if (matchesAt(text, at, g_reg[r][0..secret_len])) best_len = secret_len;
            }
        }
        if (best_len > 0) {
            var k: usize = 0;
            while (k < best_len) : (k += 1) text[at + k] = MASK;
            at += best_len;
        } else {
            at += 1;
        }
    }
}
