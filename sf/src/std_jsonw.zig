// std_jsonw.zig — Z98 std lib: fixed-buffer JSON writer (M4C Task 3).
//
// Contract: alloc none | errors OutputFull, BadState, BadString | coroutine no.
// Writes into the caller's buffer; there is no arena and no allocation. Output
// is deterministic, has no insignificant whitespace, and is limited to 32
// nested containers. `sf/src/std.zig` is NOT modified (modules are imported by
// path, not re-exported).
//
//   init(out)          JsonWriter  writer over the caller's `out`
//   objBegin/objEnd
//   objKey(key)        key followed by ':' (object only)
//   str(s)             quoted/escaped JSON string
//   int(v)             signed decimal i64
//   boolValue(v)       true / false
//   nullValue()        null
//   raw(s)             caller-supplied bytes emitted verbatim as a value
//   arrayBegin/arrayEnd
//   finish() ![]u8     the bytes written (depth 0, exactly one root value)
//
// Z98 reserves the tokens `bool` and `null`, so the two scalar operations are
// named `boolValue` and `nullValue` here; they are the brief's `bool`/`null`.
//
// Escaping (pinned by stdlib_jsonw_xmod): `"` -> \" and `\` -> \\; the named
// short escapes \b \f \n \r \t; every other byte < 0x20 -> \u00XX (lowercase
// hex). Bytes >= 0x80 must form valid UTF-8 (RFC 3629) and pass through
// unchanged; invalid UTF-8 is `BadString` (str/objKey).
//
// State errors (`BadState`): a value with no object key, a key outside an
// object or while a key is pending, a mismatched/unopened container end, more
// than one root value, `finish` with no root value or an unclosed container,
// and opening a 33rd container (the cap is 32). `OutputFull` means the next
// byte does not fit; the writer is then unusable.

const utf8 = @import("std_utf8.zig");

pub const JsonWriteError = error{ OutputFull, BadState, BadString };

const MAX_DEPTH: usize = 32;

const KIND_OBJ: u8 = 1;
const KIND_ARR: u8 = 2;

pub const JsonWriter = struct {
    out: []u8,
    len: usize,
    depth: usize,
    kinds: [MAX_DEPTH]u8,
    counts: [MAX_DEPTH]usize,
    pending_key: bool,
    root_count: usize,
};

pub fn init(out: []u8) JsonWriter {
    var w: JsonWriter = undefined;
    w.out = out;
    w.len = 0;
    w.depth = 0;
    w.pending_key = false;
    w.root_count = 0;
    return w;
}

fn writeByte(w: *JsonWriter, b: u8) JsonWriteError!void {
    if (w.len >= w.out.len) return error.OutputFull;
    w.out[w.len] = b;
    w.len += 1;
}

fn writeBytes(w: *JsonWriter, bytes: []const u8) JsonWriteError!void {
    if (bytes.len > w.out.len - w.len) return error.OutputFull;
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) {
        w.out[w.len + i] = bytes[i];
    }
    w.len += bytes.len;
}

// A scalar/container value: emits the separating comma for array/root positions
// and consumes an object's pending key. Object pair counts are bumped by objKey.
fn beginValue(w: *JsonWriter) JsonWriteError!void {
    if (w.depth == 0) {
        if (w.root_count != 0) return error.BadState;
        w.root_count = 1;
        return;
    }
    const idx: usize = w.depth - 1;
    if (w.kinds[idx] == KIND_OBJ) {
        if (!w.pending_key) return error.BadState;
        w.pending_key = false;
        return;
    }
    if (w.counts[idx] > 0) try writeByte(w, ',');
    w.counts[idx] += 1;
}

fn openContainer(w: *JsonWriter, kind: u8, opener: u8) JsonWriteError!void {
    try beginValue(w);
    if (w.depth >= MAX_DEPTH) return error.BadState;
    w.kinds[w.depth] = kind;
    w.counts[w.depth] = 0;
    w.depth += 1;
    try writeByte(w, opener);
}

fn hexDigit(v: u8) u8 {
    if (v < 10) return '0' + v;
    return 'a' + (v - 10);
}

fn writeString(w: *JsonWriter, s: []const u8) JsonWriteError!void {
    try writeByte(w, '"');
    var i: usize = 0;
    while (i < s.len) {
        const c: u8 = s[i];
        if (c == '"') {
            try writeByte(w, '\\');
            try writeByte(w, '"');
            i += 1;
        } else if (c == '\\') {
            try writeByte(w, '\\');
            try writeByte(w, '\\');
            i += 1;
        } else if (c == '\n') {
            try writeByte(w, '\\');
            try writeByte(w, 'n');
            i += 1;
        } else if (c == '\t') {
            try writeByte(w, '\\');
            try writeByte(w, 't');
            i += 1;
        } else if (c == '\r') {
            try writeByte(w, '\\');
            try writeByte(w, 'r');
            i += 1;
        } else if (c == 0x08) {
            try writeByte(w, '\\');
            try writeByte(w, 'b');
            i += 1;
        } else if (c == 0x0C) {
            try writeByte(w, '\\');
            try writeByte(w, 'f');
            i += 1;
        } else if (c < 0x20) {
            try writeByte(w, '\\');
            try writeByte(w, 'u');
            try writeByte(w, '0');
            try writeByte(w, '0');
            try writeByte(w, hexDigit(c >> 4));
            try writeByte(w, hexDigit(c & 0x0F));
            i += 1;
        } else if (c < 0x80) {
            try writeByte(w, c);
            i += 1;
        } else {
            const cp = utf8.decode(s[i..]) orelse return error.BadString;
            const n: usize = @intCast(usize, cp.len);
            try writeBytes(w, s[i .. i + n]);
            i += n;
        }
    }
    try writeByte(w, '"');
}

pub fn objBegin(w: *JsonWriter) JsonWriteError!void {
    try openContainer(w, KIND_OBJ, '{');
}

pub fn objKey(w: *JsonWriter, key: []const u8) JsonWriteError!void {
    if (w.depth == 0) return error.BadState;
    const idx: usize = w.depth - 1;
    if (w.kinds[idx] != KIND_OBJ) return error.BadState;
    if (w.pending_key) return error.BadState;
    if (w.counts[idx] > 0) try writeByte(w, ',');
    try writeString(w, key);
    try writeByte(w, ':');
    w.pending_key = true;
    w.counts[idx] += 1;
}

pub fn str(w: *JsonWriter, s: []const u8) JsonWriteError!void {
    try beginValue(w);
    try writeString(w, s);
}

pub fn int(w: *JsonWriter, v: i64) JsonWriteError!void {
    try beginValue(w);
    var tmp: [20]u8 = undefined;
    var n: usize = 0;
    var mag: u64 = 0;
    if (v < 0) {
        mag = @intCast(u64, -(v + 1)) + 1;
    } else {
        mag = @intCast(u64, v);
    }
    if (mag == 0) {
        tmp[0] = '0';
        n = 1;
    }
    while (mag > 0) : (mag = mag / 10) {
        tmp[n] = @intCast(u8, mag % 10 + 48);
        n += 1;
    }
    if (v < 0) try writeByte(w, '-');
    var i: usize = 0;
    while (i < n) : (i += 1) {
        try writeByte(w, tmp[n - 1 - i]);
    }
}

pub fn boolValue(w: *JsonWriter, v: bool) JsonWriteError!void {
    try beginValue(w);
    if (v) {
        try writeBytes(w, "true");
    } else {
        try writeBytes(w, "false");
    }
}

pub fn nullValue(w: *JsonWriter) JsonWriteError!void {
    try beginValue(w);
    try writeBytes(w, "null");
}

pub fn raw(w: *JsonWriter, s: []const u8) JsonWriteError!void {
    try beginValue(w);
    try writeBytes(w, s);
}

pub fn objEnd(w: *JsonWriter) JsonWriteError!void {
    if (w.depth == 0) return error.BadState;
    const idx: usize = w.depth - 1;
    if (w.kinds[idx] != KIND_OBJ) return error.BadState;
    if (w.pending_key) return error.BadState;
    try writeByte(w, '}');
    w.depth = idx;
}

pub fn arrayBegin(w: *JsonWriter) JsonWriteError!void {
    try openContainer(w, KIND_ARR, '[');
}

pub fn arrayEnd(w: *JsonWriter) JsonWriteError!void {
    if (w.depth == 0) return error.BadState;
    const idx: usize = w.depth - 1;
    if (w.kinds[idx] != KIND_ARR) return error.BadState;
    try writeByte(w, ']');
    w.depth = idx;
}

pub fn finish(w: *JsonWriter) JsonWriteError![]u8 {
    if (w.depth != 0) return error.BadState;
    if (w.root_count != 1) return error.BadState;
    return w.out[0..w.len];
}
