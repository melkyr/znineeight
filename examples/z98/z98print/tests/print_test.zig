// print_test.zig — deterministic z98print fixture recorder (design §7.4).
//
// Writes the committed recorded IPP/HTTP fixtures, the PNG/truncated PNG
// inputs, page.ps, known_hosts.ini, and events.txt, plus uncommitted scratch
// JPEG/PPM inputs used by tier_print.sh. Responses use std_ipp's encoder with
// the status in the operation/status field; concatenated connections are
// separated by --IPP-RESPONSE--. Normal print connections start with
// `100 Continue` so the opt-in body path is exercised.

const std = @import("std");
const ipp = @import("std_ipp.zig");
const std_image = @import("std_image.zig");
const std_png = @import("std_png.zig");
const std_pngenc = @import("std_pngenc.zig");
const std_arena = @import("std_arena.zig");

const RESP_SEP = "\n--IPP-RESPONSE--\n";
const MAXBUF: usize = 65536;

const JPEG_BYTES = [_]u8{
    0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01,
    0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0xff, 0xdb, 0x00, 0x43,
    0x00, 0x08, 0x06, 0x06, 0x07, 0x06, 0x05, 0x08, 0x07, 0x07, 0x07, 0x09,
    0x09, 0x08, 0x0a, 0x0c, 0x14, 0x0d, 0x0c, 0x0b, 0x0b, 0x0c, 0x19, 0x12,
    0x13, 0x0f, 0x14, 0x1d, 0x1a, 0x1f, 0x1e, 0x1d, 0x1a, 0x1c, 0x1c, 0x20,
    0x24, 0x2e, 0x27, 0x20, 0x22, 0x2c, 0x23, 0x1c, 0x1c, 0x28, 0x37, 0x29,
    0x2c, 0x30, 0x31, 0x34, 0x34, 0x34, 0x1f, 0x27, 0x39, 0x3d, 0x38, 0x32,
    0x3c, 0x2e, 0x33, 0x34, 0x32, 0xff, 0xdb, 0x00, 0x43, 0x01, 0x09, 0x09,
    0x09, 0x0c, 0x0b, 0x0c, 0x18, 0x0d, 0x0d, 0x18, 0x32, 0x21, 0x1c, 0x21,
    0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32,
    0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32,
    0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32,
    0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32, 0x32,
    0x32, 0x32, 0xff, 0xc0, 0x00, 0x11, 0x08, 0x00, 0x08, 0x00, 0x08, 0x03,
    0x01, 0x22, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01, 0xff, 0xc4, 0x00,
    0x15, 0x00, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x06, 0xff, 0xc4, 0x00, 0x14,
    0x10, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0xc4, 0x00, 0x15, 0x01, 0x01,
    0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x06, 0x07, 0xff, 0xc4, 0x00, 0x14, 0x11, 0x01, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0xff, 0xda, 0x00, 0x0c, 0x03, 0x01, 0x00, 0x02, 0x11,
    0x03, 0x11, 0x00, 0x3f, 0x00, 0x8b, 0x00, 0x65, 0x71, 0x7f, 0xff, 0xd9,
};

fn append(dst: []u8, at: *usize, src: []const u8) bool {
    if (at.* > dst.len) return false;
    if (src.len > dst.len - at.*) return false;
    var i: usize = 0;
    while (i < src.len) : (i += 1) dst[at.* + i] = src[i];
    at.* += src.len;
    return true;
}

fn appendU32(dst: []u8, at: *usize, v: u32) bool {
    var tmp: [10]u8 = undefined;
    var n: usize = 0;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    }
    var x = v;
    while (x > 0) {
        tmp[n] = @intCast(u8, x % 10 + 48);
        n += 1;
        x = x / 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        if (at.* >= dst.len) return false;
        dst[at.*] = tmp[n - 1 - i];
        at.* += 1;
    }
    return true;
}

fn writeFile(name: []const u8, bytes: []const u8) bool {
    const fd = std.io.fileOpen(name, true) orelse return false;
    std.io.fileWrite(fd, bytes);
    std.io.fileClose(fd);
    return true;
}

fn putAttr(attrs: []ipp.Attr, at: *usize, group: u8, name: []const u8,
    tag: u8, value: []const u8) void
{
    attrs[at.*] = ipp.Attr{ .group = group, .name = name, .value_tag = tag, .value = value };
    at.* += 1;
}

fn buildBody(out: []u8, status: u16, request_id: u32, attrs: []ipp.Attr) usize {
    const n = ipp.ippEncode(out, status, request_id, attrs) orelse return 0;
    return n;
}

fn addPrinter(attrs: []ipp.Attr, at: *usize, name: []const u8, uri: []const u8,
    formats: [][]const u8) void
{
    putAttr(attrs, at, ipp.group_printer, "printer-name", ipp.tag_name_without_language, name);
    putAttr(attrs, at, ipp.group_printer, "printer-uri-supported", ipp.tag_uri, uri);
    var i: usize = 0;
    while (i < formats.len) : (i += 1) {
        const n = if (i == 0) "document-format-supported" else "";
        putAttr(attrs, at, ipp.group_printer, n, ipp.tag_mime_media_type, formats[i]);
    }
}

fn appendHttpExchange(out: []u8, at: *usize, body: []const u8, with_continue: bool) bool {
    if (with_continue) {
        if (!append(out, at, "HTTP/1.1 100 Continue\r\n\r\n")) return false;
    }
    if (!append(out, at, "HTTP/1.1 200 OK\r\nContent-Type: application/ipp\r\nContent-Length: ")) return false;
    if (!appendU32(out, at, @intCast(u32, body.len))) return false;
    if (!append(out, at, "\r\n\r\n")) return false;
    return append(out, at, body);
}

fn makePrinters(body: []u8) usize {
    var attrs: [32]ipp.Attr = undefined;
    var n: usize = 0;
    putAttr(attrs[0..], &n, ipp.group_operation, "attributes-charset", ipp.tag_charset, "utf-8");
    putAttr(attrs[0..], &n, ipp.group_operation, "attributes-natural-language", ipp.tag_natural_language, "en");
    var f_office: [4][]const u8 = undefined;
    f_office[0] = "application/postscript";
    f_office[1] = "image/png";
    f_office[2] = "image/jpeg";
    f_office[3] = "image/pwg-raster";
    addPrinter(attrs[0..], &n, "office", "ipp://print.test/printers/office", f_office[0..]);
    var f_ps: [1][]const u8 = undefined;
    f_ps[0] = "application/postscript";
    addPrinter(attrs[0..], &n, "psonly", "ipp://print.test/printers/psonly", f_ps[0..]);
    var f_pwg: [1][]const u8 = undefined;
    f_pwg[0] = "image/pwg-raster";
    addPrinter(attrs[0..], &n, "pwgonly", "ipp://print.test/printers/pwgonly", f_pwg[0..]);
    var f_jpg: [1][]const u8 = undefined;
    f_jpg[0] = "image/jpeg";
    addPrinter(attrs[0..], &n, "jpegonly", "ipp://print.test/printers/jpegonly", f_jpg[0..]);
    return buildBody(body, 0, 2, attrs[0..n]);
}

fn makeOk(body: []u8) usize {
    var attrs: [2]ipp.Attr = undefined;
    var n: usize = 0;
    putAttr(attrs[0..], &n, ipp.group_operation, "attributes-charset", ipp.tag_charset, "utf-8");
    putAttr(attrs[0..], &n, ipp.group_operation, "attributes-natural-language", ipp.tag_natural_language, "en");
    // 0x0001 is IPP successful-ok-ignored-or-substituted-attributes.
    return buildBody(body, 1, 3, attrs[0..n]);
}

fn makeJob(body: []u8, request_id: u32, state: u32) usize {
    var attrs: [8]ipp.Attr = undefined;
    var n: usize = 0;
    putAttr(attrs[0..], &n, ipp.group_operation, "attributes-charset", ipp.tag_charset, "utf-8");
    putAttr(attrs[0..], &n, ipp.group_operation, "attributes-natural-language", ipp.tag_natural_language, "en");
    putAttr(attrs[0..], &n, ipp.group_job, "job-uri", ipp.tag_uri, "ipp://print.test/jobs/1");
    var idv: [4]u8 = [4]u8{ 0, 0, 0, 1 };
    var stv: [4]u8 = [4]u8{ 0, 0, 0, 0 };
    stv[3] = @intCast(u8, state);
    putAttr(attrs[0..], &n, ipp.group_job, "job-id", ipp.tag_integer, idv[0..]);
    putAttr(attrs[0..], &n, ipp.group_job, "job-state", ipp.tag_enum, stv[0..]);
    return buildBody(body, 1, request_id, attrs[0..n]);
}

fn makeUnauthorized(out: []u8) usize {
    var at: usize = 0;
    _ = append(out, &at, "HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"print\"\r\nContent-Length: 0\r\n\r\n");
    return at;
}

fn makeImage(out: []u8) usize {
    var pixels: [4 * 4 * 4]u8 = undefined;
    var y: usize = 0;
    while (y < 4) : (y += 1) {
        var x: usize = 0;
        while (x < 4) : (x += 1) {
            const o = (y * 4 + x) * 4;
            pixels[o] = @intCast(u8, x * 60);
            pixels[o + 1] = @intCast(u8, y * 60);
            pixels[o + 2] = @intCast(u8, 190);
            pixels[o + 3] = 255;
        }
    }
    const img = std_image.Image{ .w = 4, .h = 4, .stride = 16, .pixels = pixels[0..], .fmt = std_image.RGBA8 };
    return std_pngenc.encode(img, out) catch 0;
}

fn makePpm(out: []u8) usize {
    var at: usize = 0;
    _ = append(out, &at, "P6\n4 4\n255\n");
    var y: usize = 0;
    while (y < 4) : (y += 1) {
        var x: usize = 0;
        while (x < 4) : (x += 1) {
            out[at] = @intCast(u8, x * 60);
            out[at + 1] = @intCast(u8, y * 60);
            out[at + 2] = 190;
            at += 3;
        }
    }
    return at;
}

fn makeKnown(out: []u8) usize {
    var at: usize = 0;
    _ = append(out, &at, "# z98print known_hosts v1\n");
    _ = append(out, &at, "host=print.test port=631 sha256=000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f first_seen=1700000000 not_after=1900000000\n");
    _ = append(out, &at, "host=print.test port=632 sha256=ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff first_seen=1700000000 not_after=1900000000\n");
    return at;
}

fn makeEvents(out: []u8) usize {
    var at: usize = 0;
    _ = append(out, &at, "# list printers with the recorded IPP fixture\n");
    _ = append(out, &at, "command 0 0 0 0 0 0 0 0 0 1 0 100 40\n");
    return at;
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    const os = @import("std_os.zig");
    os.initArgs(argc, argv);
    if (os.argc() < 2) {
        std.io.write("usage: print_test <outdir>\n");
        os.exit(2);
    }
    const dir = os.argv(1);

    var namebuf: [512]u8 = undefined;
    var buf: [MAXBUF]u8 = undefined;

    // printers.bin: one connection, 100 Continue + CUPS-Get-Printers response.
    var pn: usize = 0;
    pn += copyName(namebuf[0..], dir);
    pn += copyName(namebuf[pn..], "/printers.bin");
    var blen = makePrinters(buf[0..]);
    var at: usize = 0;
    var script: [MAXBUF]u8 = undefined;
    if (!appendHttpExchange(script[0..], &at, buf[0..blen], true)) {
        std.io.write("printers failed\n");
        os.exit(1);
    }
    if (!writeFile(namebuf[0..pn], script[0..at])) os.exit(1);

    // validate.bin
    pn = 0;
    pn += copyName(namebuf[0..], dir);
    pn += copyName(namebuf[pn..], "/validate.bin");
    blen = makeOk(buf[0..]);
    at = 0;
    if (!appendHttpExchange(script[0..], &at, buf[0..blen], true)) os.exit(1);
    if (!writeFile(namebuf[0..pn], script[0..at])) os.exit(1);

    // print.bin: Print-Job, two Get-Job-Attributes progress responses.
    pn = 0;
    pn += copyName(namebuf[0..], dir);
    pn += copyName(namebuf[pn..], "/print.bin");
    at = 0;
    blen = makeJob(buf[0..], 4, 5);
    if (!appendHttpExchange(script[0..], &at, buf[0..blen], true)) os.exit(1);
    if (!append(script[0..], &at, RESP_SEP)) os.exit(1);
    blen = makeJob(buf[0..], 5, 5);
    if (!appendHttpExchange(script[0..], &at, buf[0..blen], true)) os.exit(1);
    if (!append(script[0..], &at, RESP_SEP)) os.exit(1);
    blen = makeJob(buf[0..], 6, 9);
    if (!appendHttpExchange(script[0..], &at, buf[0..blen], true)) os.exit(1);
    if (!writeFile(namebuf[0..pn], script[0..at])) os.exit(1);

    // printfail.bin (scratch): Print-Job + one progress response, then EOF so
    // the second Get-Job-Attributes connection fails transport.
    pn = 0;
    pn += copyName(namebuf[0..], dir);
    pn += copyName(namebuf[pn..], "/printfail.bin");
    at = 0;
    blen = makeJob(buf[0..], 4, 5);
    if (!appendHttpExchange(script[0..], &at, buf[0..blen], true)) os.exit(1);
    if (!append(script[0..], &at, RESP_SEP)) os.exit(1);
    blen = makeJob(buf[0..], 5, 5);
    if (!appendHttpExchange(script[0..], &at, buf[0..blen], true)) os.exit(1);
    if (!writeFile(namebuf[0..pn], script[0..at])) os.exit(1);

    // 401.bin
    pn = 0;
    pn += copyName(namebuf[0..], dir);
    pn += copyName(namebuf[pn..], "/401.bin");
    at = makeUnauthorized(script[0..]);
    if (!writeFile(namebuf[0..pn], script[0..at])) os.exit(1);

    // image.png / truncated.png
    var png: [8192]u8 = undefined;
    const png_len = makeImage(png[0..]);
    if (png_len == 0) os.exit(1);
    pn = 0;
    pn += copyName(namebuf[0..], dir);
    pn += copyName(namebuf[pn..], "/image.png");
    if (!writeFile(namebuf[0..pn], png[0..png_len])) os.exit(1);
    pn = 0;
    pn += copyName(namebuf[0..], dir);
    pn += copyName(namebuf[pn..], "/truncated.png");
    if (!writeFile(namebuf[0..pn], png[0 .. png_len - 12])) os.exit(1);

    // page.ps (text source), known_hosts.ini, events.txt
    pn = 0;
    pn += copyName(namebuf[0..], dir);
    pn += copyName(namebuf[pn..], "/page.ps");
    const ps_text = "Hello z98print\nSecond line\n";
    if (!writeFile(namebuf[0..pn], ps_text)) os.exit(1);

    var known_buf: [1024]u8 = undefined;
    const known_len = makeKnown(known_buf[0..]);
    pn = 0;
    pn += copyName(namebuf[0..], dir);
    pn += copyName(namebuf[pn..], "/known_hosts.ini");
    if (!writeFile(namebuf[0..pn], known_buf[0..known_len])) os.exit(1);

    var events_buf: [256]u8 = undefined;
    const events_len = makeEvents(events_buf[0..]);
    pn = 0;
    pn += copyName(namebuf[0..], dir);
    pn += copyName(namebuf[pn..], "/events.txt");
    if (!writeFile(namebuf[0..pn], events_buf[0..events_len])) os.exit(1);

    // Uncommitted scratch inputs for JPEG and PNM negotiation.
    pn = 0;
    pn += copyName(namebuf[0..], dir);
    pn += copyName(namebuf[pn..], "/image.jpg");
    if (!writeFile(namebuf[0..pn], JPEG_BYTES[0..])) os.exit(1);
    var ppm: [64]u8 = undefined;
    const ppm_len = makePpm(ppm[0..]);
    pn = 0;
    pn += copyName(namebuf[0..], dir);
    pn += copyName(namebuf[pn..], "/image.ppm");
    if (!writeFile(namebuf[0..pn], ppm[0..ppm_len])) os.exit(1);

    // Self-checks: response decode, truncated-image rejection, trailing policy.
    var resp_attrs: [64]ipp.Attr = undefined;
    var resp: ipp.IppResponse = undefined;
    blen = makeOk(buf[0..]);
    if (ipp.ippDecode(buf[0..blen], &resp, resp_attrs[0..]) == null) {
        std.io.write("FIXTURE ippdecode=fail\n");
        os.exit(1);
    }
    std.io.write("FIXTURE ippdecode=ok\n");

    var arena_buf: [65536]u8 = undefined;
    var scratch_buf: [65536]u8 = undefined;
    var ar = std_arena.init(arena_buf[0..]);
    var sc = std_arena.init(scratch_buf[0..]);
    if (!decodeOk(png[0..png_len], &ar, &sc)) {
        std.io.write("FIXTURE image=rejected\n");
        os.exit(1);
    }
    std.io.write("FIXTURE image=ok\n");
    ar = std_arena.init(arena_buf[0..]);
    sc = std_arena.init(scratch_buf[0..]);
    if (decodeOk(png[0 .. png_len - 12], &ar, &sc)) {
        std.io.write("FIXTURE truncated=accepted\n");
        os.exit(1);
    } else {
        std.io.write("FIXTURE truncated=rejected\n");
    }
    ar = std_arena.init(arena_buf[0..]);
    sc = std_arena.init(scratch_buf[0..]);
    var trailing: [8300]u8 = undefined;
    var i: usize = 0;
    while (i < png_len) : (i += 1) trailing[i] = png[i];
    trailing[png_len] = 'J';
    trailing[png_len + 1] = 'U';
    trailing[png_len + 2] = 'N';
    trailing[png_len + 3] = 'K';
    if (decodeOk(trailing[0 .. png_len + 4], &ar, &sc)) {
        std.io.write("FIXTURE trailing=accepted\n");
        os.exit(1);
    } else {
        std.io.write("FIXTURE trailing=rejected (frozen decoder policy)\n");
    }
    os.exit(0);
}

fn decodeOk(src: []const u8, ar: *std_arena.Arena, sc: *std_arena.Arena) bool {
    _ = std_png.decode(src, ar, sc, std_image.max_pixels) catch return false;
    return true;
}


fn copyName(dst: []u8, src: []const u8) usize {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}
