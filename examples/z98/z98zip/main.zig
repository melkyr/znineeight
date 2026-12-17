// main.zig — z98zip: optional ZIP list/extract CLI for P5-M3 (spec §8.4).
//
// Usage:
//   z98zip list archive.zip
//   z98zip extract archive.zip outdir
//
// `list` prints each central-directory entry (name, method, uncompressed and
// compressed sizes) through std_zip.list. `extract` writes the stored/deflate
// entries under outdir, verifying CRC-32 through std_zip.extract; a CRC
// mismatch, an unsafe entry name (path traversal `..`, absolute, or drive
// path), or an unsupported feature (ZIP64, encryption, unknown method) fails
// cleanly with a nonzero exit and no partial extraction: every entry name is
// validated before any file is written.
//
// Output names are 8.3-sanitized basenames via std_path83.sanitizeFilename
// (subdirectory path components are flattened, and an existing file is
// overwritten). The target directory is created with a local one-level
// mkdir/CreateDirectoryA helper (std_shell is Windows-only). No stdlib change.
//
// Win9x-safe: PE32, no-CRT, kernel32-only console image. Z98 subset only;
// direct imports (no std barrel except std).

const std = @import("std");
const file_mod = @import("std_file.zig");
const path83 = @import("std_path83.zig");
const zip = @import("std_zip.zig");

// Local one-level directory create (the std_shell_pal.zig pattern, R8): the
// target-selected extern is guarded by @isWindows() at the call site so the
// native build emits the POSIX mkdir and the -osw cross build emits
// CreateDirectoryA. std_shell itself is not imported (its <shellapi.h> is
// Windows-only and would break the native gate).
@cInclude("<std_os_prelude.h>");
@cInclude("<sys/stat.h>");

pub extern "stdcall" fn CreateDirectoryA(lpPathName: [*]const u8, lpSecurityAttributes: *void) i32;
pub extern "c" fn mkdir(path: [*]const u8, mode: u32) i32;

const EXIT_OK: i32 = 0;
const EXIT_FAIL: i32 = 1;
const EXIT_ARGS: i32 = 2;

const LIST_ARENA_BYTES: usize = 65536;
const NAME_BUF: usize = 12;
const PATH_BUF: usize = 1024;

var g_list_buf: [LIST_ARENA_BYTES]u8 = undefined;

const USAGE: []const u8 = "usage: z98zip list <archive>\n       z98zip extract <archive> <outdir>\n";
const CANT_READ: []const u8 = "z98zip: cannot read archive\n";
const NOT_ZIP: []const u8 = "z98zip: not a zip archive\n";
const UNSUPPORTED: []const u8 = "z98zip: unsupported zip feature\n";
const OOM: []const u8 = "z98zip: out of memory\n";
const REJECT_PRE: []const u8 = "z98zip: rejecting unsafe path: ";
const CRC_PRE: []const u8 = "z98zip: crc mismatch: ";
const CORRUPT_PRE: []const u8 = "z98zip: corrupt entry: ";
const CANT_WRITE_PRE: []const u8 = "z98zip: cannot write: ";
const CANT_WRITE_DIR: []const u8 = "z98zip: cannot create outdir\n";
const PATH_TOO_LONG: []const u8 = "z98zip: path too long\n";
const EXTRACTED_PRE: []const u8 = "z98zip: extracted ";
const EXTRACTED_SUF: []const u8 = " entries\n";

fn write(s: []const u8) void {
    std.io.write(s);
}

fn fail(msg: []const u8) noreturn {
    write(msg);
    std.os.exit(EXIT_FAIL);
}

fn failOom() noreturn {
    fail(OOM);
}

fn failFile() file_mod.File {
    fail(CANT_READ);
    @panic("unreachable");
}

fn failReadSize() i64 {
    fail(CANT_READ);
    return -1;
}

fn failReadAll(oom: bool, empty: []u8) []u8 {
    if (oom) failOom();
    fail(CANT_READ);
    return empty;
}

fn failGpa() std.gpa.Gpa {
    failOom();
    @panic("unreachable");
}

fn oomPtr() [*]u8 {
    failOom();
    @panic("unreachable");
}

fn failList(oom: bool, unsupported: bool) []zip.Entry {
    if (oom) failOom();
    if (unsupported) fail(UNSUPPORTED);
    fail(NOT_ZIP);
    @panic("unreachable");
}

fn failReject(name: []const u8) noreturn {
    write(REJECT_PRE);
    write(name);
    write("\n");
    std.os.exit(EXIT_FAIL);
}

fn failExtract(name: []const u8, e: zip.ZipError) usize {
    if (e == error.CrcMismatch) {
        write(CRC_PRE);
        write(name);
        write("\n");
    } else if (e == error.Unsupported) {
        fail(UNSUPPORTED);
    } else {
        write(CORRUPT_PRE);
        write(name);
        write("\n");
    }
    std.os.exit(EXIT_FAIL);
    return 0;
}

fn failWrite(name: []const u8) void {
    write(CANT_WRITE_PRE);
    write(name);
    write("\n");
    std.os.exit(EXIT_FAIL);
}

fn failPathTooLong() []const u8 {
    fail(PATH_TOO_LONG);
    @panic("unreachable");
}

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn ensureDir(path: []const u8) bool {
    if (path.len == 0) return false;
    if (file_mod.exists(path)) return true;
    var cbuf: [PATH_BUF]u8 = undefined;
    if (path.len >= cbuf.len) return false;
    var i: usize = 0;
    while (i < path.len) : (i += 1) cbuf[i] = path[i];
    cbuf[path.len] = 0;
    if (@isWindows()) {
        return CreateDirectoryA(@ptrCast([*]const u8, &cbuf[0]), nullVoid()) != 0;
    } else {
        return mkdir(@ptrCast([*]const u8, &cbuf[0]), @intCast(u32, 493)) == 0;
    }
}

fn printMethod(m: u16) void {
    if (m == 8) write("deflate") else write("stored");
}

fn fileSize(path: []const u8) usize {
    var tiny: [1]u8 = undefined;
    var file_arena = std.arena.init(tiny[0..]);
    var f = file_mod.open(&file_arena, path, file_mod.Mode.Read) catch failFile();
    const sz = file_mod.size(&f) catch failReadSize();
    file_mod.close(&f);
    if (sz < 0) fail(CANT_READ);
    return @intCast(usize, sz);
}

// A directory entry ends in a separator and is not extracted.
fn isDirEntry(name: []const u8) bool {
    if (name.len == 0) return false;
    const last = name[name.len - 1];
    return last == '/' or last == '\\';
}

// Reject traversal (`..`/`.` components), absolute paths (leading separator),
// and drive/ADS paths (any `:`). Empty names are rejected too.
fn isSafeName(name: []const u8) bool {
    if (name.len == 0) return false;
    var i: usize = 0;
    while (i < name.len) : (i += 1) {
        if (name[i] == ':') return false;
    }
    var start: usize = 0;
    var j: usize = 0;
    while (j <= name.len) : (j += 1) {
        if (j == name.len or name[j] == '/' or name[j] == '\\') {
            const comp = name[start..j];
            if (comp.len == 0) return false;
            if (comp.len == 1 and comp[0] == '.') return false;
            if (comp.len == 2 and comp[0] == '.' and comp[1] == '.') return false;
            start = j + 1;
        }
    }
    return true;
}

fn joinPath(dir: []const u8, name: []const u8, out: []u8) ?[]const u8 {
    var sep: u8 = '\\';
    if (!@isWindows()) sep = '/';
    // Worst case is dir + separator + name; the separator is skipped when dir
    // already ends in one, so this is a conservative upper bound. Refuse to
    // write when it does not fit rather than overflow the caller's buffer.
    if (dir.len + 1 + name.len > out.len) return null;
    var at: usize = 0;
    var i: usize = 0;
    while (i < dir.len) : (i += 1) {
        out[at] = dir[i];
        at += 1;
    }
    if (dir.len == 0 or (dir[dir.len - 1] != '/' and dir[dir.len - 1] != '\\')) {
        out[at] = sep;
        at += 1;
    }
    i = 0;
    while (i < name.len) : (i += 1) {
        out[at] = name[i];
        at += 1;
    }
    return out[0..at];
}

fn readArchive(g: *std.gpa.Gpa, path: []const u8) []const u8 {
    const n = fileSize(path);
    if (n == 0) fail(NOT_ZIP);
    const p = std.gpa.gpaAlloc(g, n, 8) orelse oomPtr();
    var src_arena = std.arena.init(p[0..n]);
    const src = file_mod.readAll(&src_arena, path) catch |e| failReadAll(e == error.OutOfMemory, p[0..0]);
    return src;
}

fn doList(g: *std.gpa.Gpa, archive_path: []const u8) void {
    const src = readArchive(g, archive_path);
    var list_arena = std.arena.init(g_list_buf[0..]);
    const entries = zip.list(src, &list_arena) catch |e| failList(e == error.OutOfMemory, e == error.Unsupported);
    var i: usize = 0;
    while (i < entries.len) : (i += 1) {
        write(entries[i].name);
        write(" ");
        printMethod(entries[i].method);
        write(" ");
        std.fmt.printU32(entries[i].uncompressed);
        write(" ");
        std.fmt.printU32(entries[i].compressed);
        write("\n");
    }
    std.os.exit(EXIT_OK);
}

fn doExtract(g: *std.gpa.Gpa, archive_path: []const u8, outdir: []const u8) void {
    const src = readArchive(g, archive_path);
    var list_arena = std.arena.init(g_list_buf[0..]);
    const entries = zip.list(src, &list_arena) catch |e| failList(e == error.OutOfMemory, e == error.Unsupported);

    if (!ensureDir(outdir)) fail(CANT_WRITE_DIR);

    // Validate every entry name before writing anything so a traversal entry
    // cannot leave a partial extraction behind.
    var i: usize = 0;
    while (i < entries.len) : (i += 1) {
        if (isDirEntry(entries[i].name)) continue;
        if (!isSafeName(entries[i].name)) failReject(entries[i].name);
    }

    var count: usize = 0;
    i = 0;
    while (i < entries.len) : (i += 1) {
        const entry = entries[i];
        if (isDirEntry(entry.name)) continue;
        var name_buf: [NAME_BUF]u8 = undefined;
        const name_len = path83.sanitizeFilename(entry.name, name_buf[0..]) catch {
            write(REJECT_PRE);
            write(entry.name);
            write("\n");
            @exit(@intCast(u8, EXIT_FAIL));
        };
        var path_buf: [PATH_BUF]u8 = undefined;
        const path = joinPath(outdir, name_buf[0..name_len], path_buf[0..]) orelse failPathTooLong();

        const dst_len: usize = @intCast(usize, entry.uncompressed);
        var alloc_len: usize = dst_len;
        if (alloc_len == 0) alloc_len = 1;
        const dst = std.gpa.gpaAlloc(g, alloc_len, 8) orelse oomPtr();
        const wrote = zip.extract(src, entry, dst[0..dst_len]) catch |e| failExtract(entry.name, e);
        file_mod.writeAll(path, dst[0..wrote]) catch failWrite(entry.name);
        _ = std.gpa.gpaFree(g, dst);
        count += 1;
    }
    write(EXTRACTED_PRE);
    std.fmt.printU32(@intCast(u32, count));
    write(EXTRACTED_SUF);
    std.os.exit(EXIT_OK);
}

pub fn main(argc: i32, argv: [*][*]u8) void {
    std.os.initArgs(argc, argv);
    const n = std.os.argc();
    if (n < 3) {
        write(USAGE);
        std.os.exit(EXIT_ARGS);
    }
    const cmd = std.os.argv(1);
    const arg1 = std.os.argv(2);

    var cfg = std.gpa.gpaConfigTarget64();
    var g = std.gpa.gpaInit(cfg) catch failGpa();

    if (std.str.eql(cmd, "list")) {
        if (n != 3) {
            write(USAGE);
            std.os.exit(EXIT_ARGS);
        }
        doList(&g, arg1);
    } else if (std.str.eql(cmd, "extract")) {
        if (n != 4) {
            write(USAGE);
            std.os.exit(EXIT_ARGS);
        }
        const arg2 = std.os.argv(3);
        doExtract(&g, arg1, arg2);
    } else {
        write(USAGE);
        std.os.exit(EXIT_ARGS);
    }
}
