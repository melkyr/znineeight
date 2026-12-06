// std_json.zig — Z98 std lib: iterative JSON event parser (design §7.12).
//
// Contract: alloc only for escaped strings (caller's arena) | errors BadSyntax,
// TooDeep, TooManyNodes, Unsupported, OutOfMemory, OutputFull. No recursion, no
// global buffer, no whole-document allocation.
//
//   init(src)                 Parser over `src`
//   next(p, arena) JsonEvent  the next token; `done` once after the whole
//                             top-level value (and on every later call)
//
// Event stream: object_begin / object_end, array_begin / array_end, key (object
// key only), string (string value), number (exact source slice), boolean,
// null_value, done.
//
// Limits (checked before any further allocation):
//   MAX_DEPTH = 64          nested containers; the 65th opening is TooDeep.
//   MAX_NODES = 100_000     JSON values: every scalar and every container at
//                           its opening. Object keys are structural and are not
//                           counted as separate nodes.
//
// Strings are slices into the input when they contain no escapes; a string with
// escapes is decoded into the arena (decoded length never exceeds the raw
// length). `\uXXXX` / UTF-16 surrogate pairs are converted with std_utf8.
// Numbers are returned as their exact source slice; the caller parses fields.
//
// The parser validates the whole document: after the top-level value only JSON
// whitespace may remain, otherwise `done` reports BadSyntax.

const std = @import("std");
const utf8 = @import("std_utf8.zig");

pub const JsonError = error{
    BadSyntax,
    TooDeep,
    TooManyNodes,
    Unsupported,
    OutOfMemory,
    OutputFull,
};

pub const JsonEvent = union(enum) {
    object_begin,
    object_end,
    array_begin,
    array_end,
    key: []const u8,
    string: []const u8,
    number: []const u8,
    boolean: bool,
    null_value,
    done,
};

const MAX_DEPTH: usize = 64;
const MAX_FRAMES: usize = 65;
const MAX_NODES: usize = 100000;

const Kind = enum {
    root,
    object,
    array,
};

const State = enum {
    value,
    first_value,
    first_key,
    key,
    colon,
    comma_end,
    done,
};

const Ctx = struct {
    kind: Kind,
    state: State,
};

pub const Parser = struct {
    src: []const u8,
    index: usize,
    depth: usize,
    nodes: usize,
    done: bool,
    frames: [MAX_FRAMES]Ctx,
};

pub fn init(src: []const u8) Parser {
    var p = Parser{
        .src = src,
        .index = 0,
        .depth = 0,
        .nodes = 0,
        .done = false,
        .frames = undefined,
    };
    p.frames[0] = Ctx{ .kind = Kind.root, .state = State.value };
    return p;
}

fn afterValue(kind: Kind) State {
    if (kind == Kind.root) return State.done;
    return State.comma_end;
}

fn skipWs(p: *Parser) void {
    while (p.index < p.src.len) {
        const c = p.src[p.index];
        if (c == ' ' or c == '\t' or c == '\n' or c == '\r') {
            p.index += 1;
        } else {
            return;
        }
    }
}

fn hexVal(c: u8) i32 {
    if (c >= '0' and c <= '9') return @intCast(i32, c - '0');
    if (c >= 'a' and c <= 'f') return @intCast(i32, c - 'a') + 10;
    if (c >= 'A' and c <= 'F') return @intCast(i32, c - 'A') + 10;
    return 0 - 1;
}

fn readHex4(s: []const u8) JsonError!u32 {
    var v: u32 = 0;
    var i: usize = 0;
    while (i < 4) : (i += 1) {
        const h = hexVal(s[i]);
        if (h < 0) return error.BadSyntax;
        v = (v << 4) | @intCast(u32, h);
    }
    return v;
}

fn parseNumber(p: *Parser) JsonError![]const u8 {
    const s = p.src;
    var i: usize = p.index;
    const start: usize = i;
    if (i < s.len and s[i] == '-') i += 1;
    if (i >= s.len) return error.BadSyntax;
    const c0 = s[i];
    if (c0 == '0') {
        i += 1;
    } else if (c0 >= '1' and c0 <= '9') {
        i += 1;
        while (i < s.len and s[i] >= '0' and s[i] <= '9') : (i += 1) {}
    } else {
        return error.BadSyntax;
    }
    if (i < s.len and s[i] == '.') {
        i += 1;
        const frac_start: usize = i;
        while (i < s.len and s[i] >= '0' and s[i] <= '9') : (i += 1) {}
        if (i == frac_start) return error.BadSyntax;
    }
    if (i < s.len and (s[i] == 'e' or s[i] == 'E')) {
        i += 1;
        if (i < s.len and (s[i] == '+' or s[i] == '-')) i += 1;
        const exp_start: usize = i;
        while (i < s.len and s[i] >= '0' and s[i] <= '9') : (i += 1) {}
        if (i == exp_start) return error.BadSyntax;
    }
    const tok: []const u8 = s[start..i];
    p.index = i;
    return tok;
}

fn parseString(p: *Parser, arena: *std.arena.Arena) JsonError![]const u8 {
    const s = p.src;
    var i: usize = p.index;
    if (i >= s.len or s[i] != '"') return error.BadSyntax;
    i += 1;
    const start: usize = i;
    var has_escape = false;
    while (i < s.len) {
        const c = s[i];
        if (c == '"') break;
        if (c == '\\') {
            has_escape = true;
            i += 1;
            if (i >= s.len) return error.BadSyntax;
        } else if (c < 0x20) {
            return error.BadSyntax;
        }
        i += 1;
    }
    if (i >= s.len) return error.BadSyntax;
    const raw: []const u8 = s[start..i];
    p.index = i + 1;
    if (!has_escape) {
        const out: []const u8 = raw;
        return out;
    }

    const buf = std.arena.alloc(arena, raw.len) catch return error.OutOfMemory;
    var out: []u8 = buf[0..raw.len];
    var outlen: usize = 0;
    var j: usize = 0;
    while (j < raw.len) {
        const c = raw[j];
        if (c != '\\') {
            out[outlen] = c;
            outlen += 1;
            j += 1;
        } else {
            j += 1;
            if (j >= raw.len) return error.BadSyntax;
            const e = raw[j];
            if (e == '"') {
                out[outlen] = '"';
                outlen += 1;
                j += 1;
            } else if (e == '\\') {
                out[outlen] = '\\';
                outlen += 1;
                j += 1;
            } else if (e == '/') {
                out[outlen] = '/';
                outlen += 1;
                j += 1;
            } else if (e == 'b') {
                out[outlen] = 0x08;
                outlen += 1;
                j += 1;
            } else if (e == 'f') {
                out[outlen] = 0x0C;
                outlen += 1;
                j += 1;
            } else if (e == 'n') {
                out[outlen] = 0x0A;
                outlen += 1;
                j += 1;
            } else if (e == 'r') {
                out[outlen] = 0x0D;
                outlen += 1;
                j += 1;
            } else if (e == 't') {
                out[outlen] = 0x09;
                outlen += 1;
                j += 1;
            } else if (e == 'u') {
                if (j + 5 > raw.len) return error.BadSyntax;
                const hi = try readHex4(raw[j + 1 .. j + 5]);
                j += 5;
                var cp: u32 = hi;
                if (hi >= 0xD800 and hi <= 0xDBFF) {
                    if (j + 6 > raw.len) return error.BadSyntax;
                    if (raw[j] != '\\' or raw[j + 1] != 'u') return error.BadSyntax;
                    const lo = try readHex4(raw[j + 2 .. j + 6]);
                    if (lo < 0xDC00 or lo > 0xDFFF) return error.BadSyntax;
                    cp = 0x10000 + ((hi - 0xD800) << 10) + (lo - 0xDC00);
                    j += 6;
                } else if (hi >= 0xDC00 and hi <= 0xDFFF) {
                    return error.BadSyntax;
                }
                var tmp: [4]u8 = undefined;
                const enc = utf8.encode(tmp[0..], cp) orelse return error.BadSyntax;
                var k: usize = 0;
                while (k < enc.len) : (k += 1) {
                    out[outlen] = enc[k];
                    outlen += 1;
                }
            } else {
                return error.BadSyntax;
            }
        }
    }
    const result: []const u8 = out[0..outlen];
    return result;
}

fn expectLiteral(p: *Parser, lit: []const u8) JsonError!void {
    if (p.index + lit.len > p.src.len) return error.BadSyntax;
    var i: usize = 0;
    while (i < lit.len) : (i += 1) {
        if (p.src[p.index + i] != lit[i]) return error.BadSyntax;
    }
    p.index += lit.len;
}

fn parseValue(p: *Parser, arena: *std.arena.Arena, frame: *Ctx) JsonError!JsonEvent {
    const c = p.src[p.index];
    if (c == '{') {
        if (p.depth + 1 > MAX_DEPTH) return error.TooDeep;
        if (p.nodes >= MAX_NODES) return error.TooManyNodes;
        p.nodes += 1;
        p.index += 1;
        frame.state = afterValue(frame.kind);
        p.depth += 1;
        p.frames[p.depth] = Ctx{ .kind = Kind.object, .state = State.first_key };
        return JsonEvent{ .object_begin = {} };
    } else if (c == '[') {
        if (p.depth + 1 > MAX_DEPTH) return error.TooDeep;
        if (p.nodes >= MAX_NODES) return error.TooManyNodes;
        p.nodes += 1;
        p.index += 1;
        frame.state = afterValue(frame.kind);
        p.depth += 1;
        p.frames[p.depth] = Ctx{ .kind = Kind.array, .state = State.first_value };
        return JsonEvent{ .array_begin = {} };
    } else {
        if (p.nodes >= MAX_NODES) return error.TooManyNodes;
        p.nodes += 1;
        if (c == '"') {
            const s = try parseString(p, arena);
            frame.state = afterValue(frame.kind);
            return JsonEvent{ .string = s };
        } else if (c == '-' or (c >= '0' and c <= '9')) {
            const s = try parseNumber(p);
            frame.state = afterValue(frame.kind);
            return JsonEvent{ .number = s };
        } else if (c == 't') {
            try expectLiteral(p, "true");
            frame.state = afterValue(frame.kind);
            return JsonEvent{ .boolean = true };
        } else if (c == 'f') {
            try expectLiteral(p, "false");
            frame.state = afterValue(frame.kind);
            return JsonEvent{ .boolean = false };
        } else if (c == 'n') {
            try expectLiteral(p, "null");
            frame.state = afterValue(frame.kind);
            return JsonEvent{ .null_value = {} };
        } else {
            return error.BadSyntax;
        }
    }
}

fn parseKey(p: *Parser, arena: *std.arena.Arena, frame: *Ctx) JsonError!JsonEvent {
    if (p.index >= p.src.len or p.src[p.index] != '"') return error.BadSyntax;
    const s = try parseString(p, arena);
    frame.state = State.colon;
    return JsonEvent{ .key = s };
}

pub fn next(p: *Parser, arena: *std.arena.Arena) JsonError!JsonEvent {
    while (true) {
        const frame = &p.frames[p.depth];
        if (p.depth == 0 and frame.state == State.done) {
            if (p.done) return JsonEvent{ .done = {} };
            skipWs(p);
            if (p.index != p.src.len) return error.BadSyntax;
            p.done = true;
            return JsonEvent{ .done = {} };
        }
        skipWs(p);
        if (p.index >= p.src.len) return error.BadSyntax;
        const c = p.src[p.index];
        switch (frame.state) {
            State.value => {
                return parseValue(p, arena, frame);
            },
            State.first_value => {
                if (c == ']') {
                    p.index += 1;
                    p.depth -= 1;
                    return JsonEvent{ .array_end = {} };
                }
                return parseValue(p, arena, frame);
            },
            State.first_key => {
                if (c == '}') {
                    p.index += 1;
                    p.depth -= 1;
                    return JsonEvent{ .object_end = {} };
                }
                return parseKey(p, arena, frame);
            },
            State.key => {
                return parseKey(p, arena, frame);
            },
            State.colon => {
                if (c != ':') return error.BadSyntax;
                p.index += 1;
                frame.state = State.value;
            },
            State.comma_end => {
                if (c == ',') {
                    p.index += 1;
                    if (frame.kind == Kind.object) {
                        frame.state = State.key;
                    } else {
                        frame.state = State.value;
                    }
                } else if (c == '}' and frame.kind == Kind.object) {
                    p.index += 1;
                    p.depth -= 1;
                    return JsonEvent{ .object_end = {} };
                } else if (c == ']' and frame.kind == Kind.array) {
                    p.index += 1;
                    p.depth -= 1;
                    return JsonEvent{ .array_end = {} };
                } else {
                    return error.BadSyntax;
                }
            },
            else => {
                return error.BadSyntax;
            },
        }
    }
    return error.BadSyntax;
}
