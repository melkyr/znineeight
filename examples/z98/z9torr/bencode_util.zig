// bencode_util.zig — z9torr: shared bencode value/dict/canonical/resume helpers.
//
// Pure helpers shared by dht.zig, pex.zig, resume.zig, tracker.zig, and
// torrent.zig. Value/Entry constructors live here because Z98 mis-lowers an
// inline union literal whose payload is a compile-time constant or runtime
// slice-expression (it emits `payload = x` instead of `payload.bytes._0 = x`).
// A fixed array of `bencode.Entry` is always fully initialised (an `undefined`
// one lowers its union field to `= 0`).

const std = @import("std");
const bencode = @import("std_bencode");

pub const UtilError = error{OutOfMemory};

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a) |item, i| {
        if (item != b[i]) return false;
    }
    return true;
}

// --- dict lookup ------------------------------------------------------------

pub fn findEntry(entries: []bencode.Entry, key: []const u8) ?usize {
    for (entries) |entry, i| {
        if (eqBytes(entry.key, key)) return i;
    }
    return null;
}

pub fn findIndex(entries: []bencode.Entry, key: []const u8) ?usize {
    return findEntry(entries, key);
}

pub fn dictGetBytes(entries: []bencode.Entry, key: []const u8, out: *[]const u8) bool {
    for (entries) |entry| {
        if (eqBytes(entry.key, key)) {
            switch (entry.value) {
                .bytes => |b| {
                    out.* = b;
                    return true;
                },
                else => return false,
            }
        }
    }
    return false;
}

pub fn dictGetInt(entries: []bencode.Entry, key: []const u8, out: *i64) bool {
    for (entries) |entry| {
        if (eqBytes(entry.key, key)) {
            switch (entry.value) {
                .int_val => |n| {
                    out.* = n;
                    return true;
                },
                else => return false,
            }
        }
    }
    return false;
}

pub fn dictGetDict(entries: []bencode.Entry, key: []const u8, out: *[]bencode.Entry) bool {
    for (entries) |entry| {
        if (eqBytes(entry.key, key)) {
            switch (entry.value) {
                .dict => |d| {
                    out.* = d;
                    return true;
                },
                else => return false,
            }
        }
    }
    return false;
}

pub fn dictGetList(entries: []bencode.Entry, key: []const u8, out: *[]bencode.Value) bool {
    for (entries) |entry| {
        if (eqBytes(entry.key, key)) {
            switch (entry.value) {
                .list => |l| {
                    out.* = l;
                    return true;
                },
                else => return false,
            }
        }
    }
    return false;
}

// --- value/entry constructors ----------------------------------------------

pub fn bv(b: []const u8) bencode.Value {
    return bencode.Value{ .bytes = b };
}

pub fn bi(n: i64) bencode.Value {
    return bencode.Value{ .int_val = n };
}

pub fn bd(entries: []bencode.Entry) bencode.Value {
    return bencode.Value{ .dict = entries };
}

pub fn be(k: []const u8, v: bencode.Value) bencode.Entry {
    return bencode.Entry{ .key = k, .value = v };
}

// --- arena allocation for bencode slices -----------------------------------

pub fn allocValues(arena: *std.arena.Arena, n: usize) UtilError![]bencode.Value {
    var raw = std.arena.alloc(arena, n * @sizeOf(bencode.Value)) catch return error.OutOfMemory;
    return @ptrCast([*]bencode.Value, raw)[0..n];
}

pub fn allocEntries(arena: *std.arena.Arena, n: usize) UtilError![]bencode.Entry {
    const p = std.arena.alloc(arena, n * @sizeOf(bencode.Entry)) catch return error.OutOfMemory;
    return @ptrCast([*]bencode.Entry, p)[0..n];
}

// --- canonical bencoding check ---------------------------------------------
//
// `std_bencode.encode` emits dict keys in insertion order, but BEP 5/BEP 10
// require canonical (strictly ascending) keys. This recursive check decodes an
// already-encoded message and verifies every dict's keys are strictly
// ascending.

fn keyStrictlyLess(a: []const u8, b: []const u8) bool {
    var n: usize = a.len;
    if (b.len < n) n = b.len;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        if (a[i] != b[i]) return a[i] < b[i];
    }
    return a.len < b.len;
}

pub fn dictKeysSorted(entries: []bencode.Entry) bool {
    var i: usize = 1;
    while (i < entries.len) : (i += 1) {
        if (!keyStrictlyLess(entries[i - 1].key, entries[i].key)) return false;
    }
    return true;
}

pub fn valueCanonical(v: bencode.Value) bool {
    switch (v) {
        .dict => |es| {
            if (!dictKeysSorted(es)) return false;
            for (es) |item| {
                if (!valueCanonical(item.value)) return false;
            }
            return true;
        },
        .list => |items| {
            for (items) |item| {
                if (!valueCanonical(item)) return false;
            }
            return true;
        },
        else => return true,
    }
}

pub fn canonicalDicts(arena: *std.arena.Arena, bytes: []const u8) bool {
    var root = bencode.decode(arena, bytes) catch return false;
    return valueCanonical(root);
}
