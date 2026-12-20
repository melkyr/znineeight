// p5m5_fuzz xml — 10000-seed deterministic malformed/randomized XML fuzz
// under -fsafe (P5M5 S10 G4/R16).
//
// Locally authored LCG corpus seeded from fixed state plus
// repro/p5m5/fuzz/xml/seeds.list when readable. Asserts no trap/crash and
// sticky terminal errors; pass = exit 0.
const std = @import("std");
const xml = @import("std_xml.zig");
const file = @import("std_file.zig");

var g_src: [512]u8 = undefined;
var g_rng: u32 = 0x5A17C0DE;
var g_seed_buf: [4096]u8 = undefined;
var g_seed_arena_buf: [16384]u8 = undefined;
var g_seed_len: usize = 0;

fn nextRand() u32 {
    g_rng = g_rng *% 1664525 +% 1013904223;
    return g_rng;
}

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn loadSeeds() void {
    var ar = std.arena.init(g_seed_arena_buf[0..]);
    const data = file.readAll(&ar, "repro/p5m5/fuzz/xml/seeds.list") catch return;
    var i: usize = 0;
    while (i < data.len and i < g_seed_buf.len) : (i += 1) g_seed_buf[i] = data[i];
    g_seed_len = i;
}

fn prefixFor(idx: u32) []const u8 {
    const k = idx % 16;
    if (k == 0) return "<a";
    if (k == 1) return "<a x='";
    if (k == 2) return "<a x=\"";
    if (k == 3) return "<!--";
    if (k == 4) return "<![CDATA[";
    if (k == 5) return "<?pi ";
    if (k == 6) return "<!DOCTYPE r [";
    if (k == 7) return "<a xmlns:p='u' p:x='";
    if (k == 8) return "&\xC3\xA9";
    if (k == 9) return "<a>&#x";
    if (k == 10) return "<a>x]]";
    if (k == 11) return "<";
    if (k == 12) return "</a";
    if (k == 13) return "<a></";
    if (k == 14) return "\xEF\xBB\xBF<a";
    return "<?xml version='1.0' encoding='";
}

fn buildCase(case_id: u32) []const u8 {
    var len: usize = 0;
    const mode = nextRand() % 4;
    if (mode == 3 and g_seed_len > 0) {
        const start: usize = @intCast(usize, nextRand() % @intCast(u32, g_seed_len));
        var n: usize = @intCast(usize, nextRand() % 80 + 1);
        var i: usize = 0;
        while (i < n and start + i < g_seed_len and len < g_src.len) : (i += 1) {
            g_src[len] = g_seed_buf[start + i];
            len += 1;
        }
        if (len < g_src.len) {
            g_src[len] = '<';
            len += 1;
        }
        return g_src[0..len];
    }
    if (mode == 0) {
        const n: usize = @intCast(usize, nextRand() % 120);
        var i: usize = 0;
        while (i < n) : (i += 1) {
            g_src[len] = @intCast(u8, nextRand() & 255);
            len += 1;
        }
        return g_src[0..len];
    }
    if (mode == 1) {
        const pre = prefixFor(case_id + (nextRand() % 16));
        var i: usize = 0;
        while (i < pre.len) : (i += 1) {
            g_src[len] = pre[i];
            len += 1;
        }
        var alpha: []const u8 = "<>/!?=\\\"'&;[]-#0123456789abcXYZ \t\n\r";
        const n: usize = @intCast(usize, nextRand() % 70);
        i = 0;
        while (i < n) : (i += 1) {
            const ai: usize = @intCast(usize, nextRand() % @intCast(u32, alpha.len));
            g_src[len] = alpha[ai];
            len += 1;
        }
        return g_src[0..len];
    }
    const pre2 = prefixFor(case_id * 3 + nextRand() % 16);
    var j: usize = 0;
    while (j < pre2.len) : (j += 1) {
        g_src[len] = pre2[j];
        len += 1;
    }
    var alpha2: []const u8 = "abc&#x;<>/?'\"-= \t\n";
    const n2: usize = @intCast(usize, nextRand() % 50);
    j = 0;
    while (j < n2) : (j += 1) {
        const ai: usize = @intCast(usize, nextRand() % @intCast(u32, alpha2.len));
        g_src[len] = alpha2[ai];
        len += 1;
    }
    return g_src[0..len];
}

fn errTag(e: xml.XmlError) []const u8 {
    if (e == error.BadUtf8) return "BadUtf8";
    if (e == error.TooDeep) return "TooDeep";
    if (e == error.TooManyAttrs) return "TooManyAttrs";
    if (e == error.NameTooLong) return "NameTooLong";
    if (e == error.TooManyNs) return "TooManyNs";
    if (e == error.TextTooLong) return "TextTooLong";
    if (e == error.UnsupportedEncoding) return "UnsupportedEncoding";
    if (e == error.OutOfMemory) return "OutOfMemory";
    return "Malformed";
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn runCase(src: []const u8, enc: xml.Encoding, step_seed: u32) void {
    var p = xml.parserInit(enc);
    var out: xml.Node = undefined;
    out.kind = 0;
    var i: usize = 0;
    var step: usize = 1;
    var seed = step_seed;
    var terminal: u8 = 0;
    var err_first: []const u8 = "";
    var guard: u32 = 0;
    var ev = xml.feed(&p, "", &out);
    ck(ev != .none, "feed never none");
    ck(ev == .need_more, "initial need_more");
    while (guard < 6000) : (guard += 1) {
        if (ev == .malformed) {
            terminal = 1;
            err_first = errTag(xml.errorCode(&p));
            break;
        }
        if (ev == .eof) {
            terminal = 2;
            break;
        }
        if (ev == .need_more) {
            if (i < src.len) {
                if (step == 0) {
                    seed = seed *% 1103515245 +% 12345;
                    step = @intCast(usize, (seed >> 8) % 9 + 1);
                }
                var n = step;
                if (i + n > src.len) n = src.len - i;
                ev = xml.feed(&p, src[i .. i + n], &out);
                i += n;
                step = 0;
            } else {
                ev = xml.finish(&p, &out);
            }
        } else {
            ev = xml.feed(&p, "", &out);
        }
        ck(ev != .none, "event never none");
    }
    ck(terminal != 0, "case terminal");
    if (terminal == 1) {
        ev = xml.feed(&p, "<a/>", &out);
        ck(ev == .malformed, "sticky feed");
        ck(eq(errTag(xml.errorCode(&p)), err_first), "sticky err");
        ev = xml.finish(&p, &out);
        ck(ev == .malformed, "sticky finish");
        ck(eq(errTag(xml.errorCode(&p)), err_first), "sticky err2");
    } else {
        ev = xml.feed(&p, "<a/>", &out);
        ck(ev == .eof, "eof sticky feed");
        ev = xml.finish(&p, &out);
        ck(ev == .eof, "eof sticky finish");
    }
}

pub fn main() void {
    loadSeeds();
    var case_id: u32 = 0;
    while (case_id < 10000) : (case_id += 1) {
        const src = buildCase(case_id);
        const enc: xml.Encoding = if ((case_id & 1) == 0) .utf8 else .latin1;
        runCase(src, enc, nextRand());
    }
    std.io.write("FUZZ xml seeds=10000 ok\n");
}
