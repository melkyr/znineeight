// cred_test.zig — native gate for the shared credential/redaction helper.
//
// Covers the Task 9B contract: save/load/forget round-trip through std_state
// (CRC + rollback), CRC mismatch rejection, redactForLog never returning the
// raw secret, redactCrashState removing a registered secret, too-large slots
// and stored bodies failing cleanly, and a full 2 KB token surviving a
// round-trip. No heap, no live network.

const std = @import("std");
const arena_mod = @import("std_arena.zig");
const file_mod = @import("std_file.zig");
const state_mod = @import("std_state.zig");
const cred = @import("../cred.zig");

@cInclude("<sys/stat.h>");
@cInclude("<unistd.h>");
extern "c" fn mkdir(path: [*]const u8, mode: i32) i32;
extern "c" fn rmdir(path: [*]const u8) i32;

const DIR: []const u8 = "t_cred";
const PATH: []const u8 = "t_cred/cred.st";
const BK: []const u8 = "t_cred/cred.bk";
const TP: []const u8 = "t_cred/cred.tp";
const PATH2: []const u8 = "t_cred/cred2.st";
const BK2: []const u8 = "t_cred/cred2.bk";
const TP2: []const u8 = "t_cred/cred2.tp";
const SECRET: []const u8 = "IA-ACCESS-SECRET-0123456789";
const SECRET2: []const u8 = "BLUESKY-APP-PASSWORD-9876543210";

var g_fail: u32 = 0;
var g_long_path: [4200]u8 = undefined;

fn ck(what: []const u8, cond: bool) void {
    std.io.write(what);
    if (cond) {
        std.io.write(" 1\n");
    } else {
        std.io.write(" 0\n");
        g_fail += 1;
    }
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn contains(hay: []const u8, needle: []const u8) bool {
    if (needle.len == 0 or needle.len > hay.len) return false;
    var at: usize = 0;
    while (at + needle.len <= hay.len) : (at += 1) {
        if (eq(hay[at .. at + needle.len], needle)) return true;
    }
    return false;
}

fn startsWith(s: []const u8, prefix: []const u8) bool {
    if (prefix.len > s.len) return false;
    return eq(s[0..prefix.len], prefix);
}

fn endsWith(s: []const u8, suffix: []const u8) bool {
    if (suffix.len > s.len) return false;
    return eq(s[s.len - suffix.len ..], suffix);
}

fn allZero(bytes: []const u8) bool {
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) {
        if (bytes[i] != 0) return false;
    }
    return true;
}

fn allByte(bytes: []const u8, byte: u8) bool {
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) {
        if (bytes[i] != byte) return false;
    }
    return true;
}

fn fill(slot: *cred.CredentialSlot, byte: u8, n: usize) void {
    var i: usize = 0;
    while (i < n) : (i += 1) slot.bytes[i] = byte;
    slot.len = n;
}

fn copyInto(dst: []u8, src: []const u8) usize {
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[i] = src[i];
    return src.len;
}

fn cstr(path: []const u8, out: []u8) bool {
    if (path.len >= out.len) return false;
    var i: usize = 0;
    while (i < path.len) : (i += 1) out[i] = path[i];
    out[path.len] = 0;
    return true;
}

fn mkdirP(path: []const u8) void {
    var b: [256]u8 = undefined;
    if (!cstr(path, b[0..])) {
        ck("mkdir_path", false);
        return;
    }
    if (mkdir(@ptrCast([*]const u8, &b[0]), 511) != 0) {
        ck("mkdir", false);
    }
}

fn rmdirBest(path: []const u8) void {
    var b: [256]u8 = undefined;
    if (!cstr(path, b[0..])) return;
    _ = rmdir(@ptrCast([*]const u8, &b[0]));
}

fn resetDir() void {
    file_mod.remove(PATH) catch {};
    file_mod.remove(BK) catch {};
    file_mod.remove(TP) catch {};
    file_mod.remove(PATH2) catch {};
    file_mod.remove(BK2) catch {};
    file_mod.remove(TP2) catch {};
    rmdirBest(BK);
    rmdirBest(TP);
    rmdirBest(DIR);
    mkdirP(DIR);
}

fn cleanupDir() void {
    file_mod.remove(PATH) catch {};
    file_mod.remove(BK) catch {};
    file_mod.remove(TP) catch {};
    file_mod.remove(PATH2) catch {};
    file_mod.remove(BK2) catch {};
    file_mod.remove(TP2) catch {};
    rmdirBest(BK);
    rmdirBest(TP);
    rmdirBest(DIR);
}

pub fn main() void {
    resetDir();
    cred.installCrashRedaction();
    ck("hasSecrets_none", !cred.hasSecrets());

    var life: cred.CredentialSlot = undefined;
    life.len = copyInto(life.bytes[0..], SECRET);
    var life_save_ok = true;
    cred.save(&life, PATH) catch {
        life_save_ok = false;
    };
    ck("hasSecrets_lifecycle_save", life_save_ok and cred.hasSecrets());

    var life_loaded: cred.CredentialSlot = undefined;
    life_loaded.len = 0;
    var life_load_ok = true;
    cred.load(&life_loaded, PATH) catch {
        life_load_ok = false;
    };
    ck("hasSecrets_lifecycle_load", life_load_ok and cred.hasSecrets());
    cred.forget(&life, PATH);
    ck("hasSecrets_after_forget", !cred.hasSecrets());
    var reg: [64]u8 = undefined;
    const rn = copyInto(reg[0..], SECRET);
    cred.redactCrashState(reg[0..rn]);
    ck("forget_registry_empty", !cred.hasSecrets() and contains(reg[0..rn], SECRET));

    var a: cred.CredentialSlot = undefined;
    a.len = copyInto(a.bytes[0..], SECRET);

    var save_ok = true;
    cred.save(&a, PATH) catch {
        save_ok = false;
    };
    ck("save_ok", save_ok);
    ck("save_file_exists", file_mod.exists(PATH));

    var b: cred.CredentialSlot = undefined;
    b.len = 0;
    var load_ok = true;
    cred.load(&b, PATH) catch {
        load_ok = false;
    };
    ck("load_ok", load_ok);
    ck("load_roundtrip", b.len == a.len and eq(b.bytes[0..b.len], a.bytes[0..a.len]));

    const shown = cred.redactForLog(&b);
    ck("redactForLog_not_raw", !contains(shown, SECRET));
    ck("redactForLog_marker", eq(shown, "[redacted]"));

    var text: [256]u8 = undefined;
    var p: usize = 0;
    p += copyInto(text[p..], "prefix Authorization: LOW ");
    p += copyInto(text[p..], SECRET);
    p += copyInto(text[p..], " suffix");
    cred.redactCrashState(text[0..p]);
    ck("crash_secret_removed", !contains(text[0..p], SECRET));
    ck("crash_prefix_kept", startsWith(text[0..p], "prefix Authorization: LOW "));
    ck("crash_suffix_kept", endsWith(text[0..p], " suffix"));

    var first: cred.CredentialSlot = undefined;
    first.len = copyInto(first.bytes[0..], SECRET);
    var second: cred.CredentialSlot = undefined;
    second.len = copyInto(second.bytes[0..], SECRET2);
    var two_save_ok = true;
    cred.save(&first, PATH) catch {
        two_save_ok = false;
    };
    cred.save(&second, PATH2) catch {
        two_save_ok = false;
    };
    ck("two_secret_save", two_save_ok);

    cred.forget(&first, PATH);
    var t2: [256]u8 = undefined;
    var q: usize = 0;
    q += copyInto(t2[q..], "one=");
    q += copyInto(t2[q..], SECRET);
    q += copyInto(t2[q..], " two=");
    q += copyInto(t2[q..], SECRET2);
    q += copyInto(t2[q..], " end");
    cred.redactCrashState(t2[0..q]);
    ck("two_secret_forget_first", contains(t2[0..q], SECRET));
    ck("two_secret_second_still_masked", !contains(t2[0..q], SECRET2));
    ck("two_secret_prefix_kept", startsWith(t2[0..q], "one="));
    ck("two_secret_suffix_kept", endsWith(t2[0..q], " end"));

    file_mod.writeAll(PATH, "secret[crc32]\nhash=0x00000000\n") catch {};
    var c: cred.CredentialSlot = undefined;
    c.len = 0;
    var crc_rejected = false;
    cred.load(&c, PATH) catch |e| {
        crc_rejected = e == error.CrcMismatch;
    };
    ck("crc_mismatch", crc_rejected);
    ck("crc_slot_untouched", c.len == 0);

    file_mod.remove(PATH) catch {};
    var too_big: cred.CredentialSlot = undefined;
    too_big.len = cred.SLOT_BYTES + 1;
    var save_too_large = false;
    cred.save(&too_big, PATH) catch |e| {
        save_too_large = e == error.TooLarge;
    };
    ck("save_too_large", save_too_large);
    ck("save_too_large_no_file", !file_mod.exists(PATH));

    var body: [cred.SLOT_BYTES + 1]u8 = undefined;
    var i: usize = 0;
    while (i < body.len) : (i += 1) body[i] = 'k';
    var wrote_big = true;
    state_mod.writeTextState(PATH, body[0..]) catch {
        wrote_big = false;
    };
    ck("write_oversize_state", wrote_big);
    fill(&b, 'P', cred.SLOT_BYTES);
    var load_too_large = false;
    cred.load(&b, PATH) catch |e| {
        load_too_large = e == error.TooLarge;
    };
    ck("load_too_large", load_too_large);
    ck("load_too_large_slot_untouched",
        b.len == cred.SLOT_BYTES and allByte(b.bytes[0..cred.SLOT_BYTES], 'P'));

    file_mod.remove(PATH) catch {};
    var long_slot: cred.CredentialSlot = undefined;
    fill(&long_slot, 'L', cred.SLOT_BYTES);
    var long_save_ok = true;
    cred.save(&long_slot, PATH) catch {
        long_save_ok = false;
    };
    ck("long_save_ok", long_save_ok);
    b.len = 0;
    var long_load_ok = true;
    cred.load(&b, PATH) catch {
        long_load_ok = false;
    };
    ck("long_load_ok", long_load_ok);
    ck("long_roundtrip", b.len == cred.SLOT_BYTES and eq(b.bytes[0..b.len], long_slot.bytes[0..long_slot.len]));

    cred.forget(&b, PATH);
    ck("forget_wipes_slot", b.len == 0 and allZero(b.bytes[0..cred.SLOT_BYTES]));
    ck("forget_removes_file", !file_mod.exists(PATH));
    ck("forget_removes_bk", !file_mod.exists(BK));
    ck("forget_removes_tp", !file_mod.exists(TP));

    cred.forget(&b, PATH);
    ck("forget_idempotent", !file_mod.exists(PATH));

    var fail_slot: cred.CredentialSlot = undefined;
    fail_slot.len = copyInto(fail_slot.bytes[0..], SECRET);
    cred.save(&fail_slot, PATH) catch {};
    mkdirP(BK);
    cred.forget(&fail_slot, PATH);
    var keep: [64]u8 = undefined;
    const keep_len = copyInto(keep[0..], SECRET);
    cred.redactCrashState(keep[0..keep_len]);
    ck("forget_cleanup_failure_not_silent",
        !contains(keep[0..keep_len], SECRET) and !file_mod.exists(PATH)
        and file_mod.exists(BK));
    ck("forget_cleanup_failure_wipes_slot",
        fail_slot.len == 0 and allZero(fail_slot.bytes[0..cred.SLOT_BYTES]));
    rmdirBest(BK);
    cred.installCrashRedaction();
    ck("forget_cleanup_failure_reset", !cred.hasSecrets());

    fail_slot.len = copyInto(fail_slot.bytes[0..], SECRET);
    cred.save(&fail_slot, PATH) catch {};
    var lp: usize = 0;
    while (lp < g_long_path.len) : (lp += 1) g_long_path[lp] = 'L';
    cred.forget(&fail_slot, g_long_path[0..]);
    ck("forget_long_path_not_silent", cred.hasSecrets());
    cred.installCrashRedaction();
    ck("forget_long_path_reset", !cred.hasSecrets());

    cleanupDir();

    if (g_fail != 0) {
        std.io.write("cred_test FAIL\n");
        std.os.exit(1);
    }
    std.io.write("cred_test ok\n");
}
