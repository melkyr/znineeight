// main.zig — z98print production bootstrap.
//
// CLI: --list/--attrs/--printer/--file, plus the no-argument full-screen
// picker. `ipp://` uses plain HTTP on 631; `ipps://` uses TOFU TLS on 631 via
// common/tls_http with time-ensure, fingerprint pinning, persistence, and
// CertificateVerify still enforced by std_tls. No capture and no spooler.
//
// Production app/session/UI lives in app.zig; test-only replay lives in
// tests/z98print_harness.zig.

const std = @import("std");
const os = @import("std_os.zig");
const app = @import("app.zig");

fn out(s: []const u8) void {
    if (s.len != 0) std.io.write(s);
}

fn eq(a: []const u8, b: []const u8) bool {
    return std.str.eql(a, b);
}

fn startsWith(s: []const u8, p: []const u8) bool {
    return std.str.startsWith(s, p);
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    os.initArgs(argc, argv);
    app.init();

    var want_list = false;
    var want_attrs = false;
    var have_printer = false;
    var have_file = false;
    var url: []const u8 = "";
    var printer_uri: []const u8 = "";
    var file_path: []const u8 = "";
    var i: usize = 1;
    while (i < os.argc()) : (i += 1) {
        const a = os.argv(i);
        if (eq(a, "--list")) {
            want_list = true;
        } else if (eq(a, "--attrs")) {
            want_attrs = true;
        } else if (eq(a, "--printer")) {
            i += 1;
            if (i >= os.argc()) {
                out("z98print: --printer needs a value\n");
                os.exit(2);
            }
            printer_uri = os.argv(i);
            have_printer = true;
        } else if (eq(a, "--file")) {
            i += 1;
            if (i >= os.argc()) {
                out("z98print: --file needs a value\n");
                os.exit(2);
            }
            file_path = os.argv(i);
            have_file = true;
        } else if (startsWith(a, "-")) {
            out("z98print: bad arg\n");
            os.exit(2);
        } else {
            if (url.len != 0) {
                out("z98print: bad arg\n");
                os.exit(2);
            }
            url = a;
        }
    }
    if (have_file and !have_printer) {
        out("z98print: --file needs --printer\n");
        os.exit(2);
    }
    if (want_list and url.len == 0) url = printer_uri;
    if (want_attrs and !have_printer and url.len > 0) printer_uri = url;
    if (want_list and url.len == 0) {
        out("usage: z98print --list <ipp-url>\n");
        os.exit(2);
    }
    app.setUrl(url);
    app.setPrinterUri(printer_uri);
    app.setFilePath(file_path);

    if (want_list or want_attrs or have_printer or have_file) {
        const final = if (want_list) app.doList() else if (want_attrs) app.doAttrs() else app.autoCli();
        os.exit(final);
    }
    if (!app.runInteractive()) {
        out("z98print: gfx open failed\n");
        os.exit(3);
    }
    os.exit(0);
}
