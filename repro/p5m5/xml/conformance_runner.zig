// p5m5 external xmltest conformance runner (operator hook).
// Reads one XML file and prints `OK` (well-formed to EOF) or
// `MALFORMED <XmlError tag>`. Locally authored; no external suite vendored.
const std = @import("std");
const xml = @import("std_xml.zig");
const file = @import("std_file.zig");
const os = @import("std_os.zig");

var g_arena_buf: [4194304]u8 = undefined;

fn errTag(e: xml.XmlError) []const u8 {
    if (e == error.OutOfMemory) return "OutOfMemory";
    if (e == error.BadUtf8) return "BadUtf8";
    if (e == error.TooDeep) return "TooDeep";
    if (e == error.TooManyAttrs) return "TooManyAttrs";
    if (e == error.NameTooLong) return "NameTooLong";
    if (e == error.TooManyNs) return "TooManyNs";
    if (e == error.TextTooLong) return "TextTooLong";
    if (e == error.UnsupportedEncoding) return "UnsupportedEncoding";
    return "Malformed";
}

fn feedOutcome(src: []const u8) void {
    var p = xml.parserInit(.utf8);
    var out: xml.Node = undefined;
    out.kind = 0;
    var ev = xml.feed(&p, src, &out);
    var guard: u32 = 0;
    while (guard < 4000000) : (guard += 1) {
        if (ev == .malformed) {
            std.io.write("MALFORMED ");
            std.io.write(errTag(xml.errorCode(&p)));
            std.io.writeByte('\n');
            return;
        }
        if (ev == .eof) {
            std.io.write("OK\n");
            return;
        }
        if (ev == .need_more) {
            ev = xml.finish(&p, &out);
        } else {
            ev = xml.feed(&p, "", &out);
        }
    }
    std.io.write("MALFORMED Malformed\n");
}

pub fn main(argc: i32, argv: [*]*const u8) void {
    os.initArgs(argc, argv);
    if (os.argc() < 2) {
        std.io.write("USAGE\n");
        os.exit(2);
        return;
    }
    var ar = std.arena.init(g_arena_buf[0..]);
    const src = file.readAll(&ar, os.argv(1)) catch {
        std.io.write("READ_ERROR\n");
        os.exit(2);
        return;
    };
    feedOutcome(src);
    os.exit(0);
}
