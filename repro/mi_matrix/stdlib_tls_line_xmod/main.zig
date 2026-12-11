// stdlib_tls_line_xmod — P5-M4D Task 7 TLS line reader.
//
// Drives `std_stream.TlsLineReader` through a scripted `ByteSource` (no
// sockets, no async): the source returns chosen chunk sizes, injected
// would-block returns (0), and a negative close status. Every reader state
// transition is pinned: pending CR, exact-multiple overflow, overlong
// continuation, and would-block retry preservation.
//
// GREEN: deterministic stdout listed in expected.txt, rc 0.
const st = @import("std_stream.zig");
const io = @import("std_io.zig");

const Step = struct {
    chunk: usize,
    block: bool,
};

const Src = struct {
    data: []const u8,
    pos: usize,
    steps: []const Step,
    step: usize,
    default_chunk: usize,
    blocks: u32,
};

fn srcRead(ctx: *void, out: []u8) i32 {
    var s: *Src = @ptrCast(*Src, ctx);
    var chunk: usize = s.default_chunk;
    if (s.step < s.steps.len) {
        const cur = s.steps[s.step];
        s.step += 1;
        if (cur.block) {
            s.blocks += 1;
            return 0;
        }
        chunk = cur.chunk;
    }
    if (s.pos >= s.data.len) return -1;
    var n: usize = s.data.len - s.pos;
    if (chunk != 0 and n > chunk) n = chunk;
    if (n > out.len) n = out.len;
    if (n == 0) return 0;
    var i: usize = 0;
    while (i < n) : (i += 1) out[i] = s.data[s.pos + i];
    s.pos += n;
    return @intCast(i32, n);
}

const Rd = struct {
    line: ?[]const u8,
    would_block: bool,
    closed: bool,
};

fn rd(lr: *st.TlsLineReader, out: []u8) Rd {
    const m = st.tlsLineReaderRead(lr, out) catch |e| {
        if (e == error.WouldBlock) return Rd{ .line = null, .would_block = true, .closed = false };
        if (e == error.Closed) return Rd{ .line = null, .would_block = false, .closed = true };
        @panic("unexpected tls line error");
    };
    return Rd{ .line = m, .would_block = false, .closed = false };
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn expectLine(r: Rd, want: []const u8, what: []const u8) void {
    if (r.would_block or r.closed) @panic(what);
    if (r.line) |line| {
        if (!eq(line, want)) @panic(what);
    } else {
        @panic(what);
    }
}

fn expectFill(r: Rd, byte: u8, n: usize, what: []const u8) void {
    if (r.would_block or r.closed) @panic(what);
    if (r.line) |line| {
        if (line.len != n) @panic(what);
        var i: usize = 0;
        while (i < n) : (i += 1) {
            if (line[i] != byte) @panic(what);
        }
    } else {
        @panic(what);
    }
}

fn expectWould(r: Rd, what: []const u8) void {
    if (!r.would_block) @panic(what);
}

fn expectClosed(r: Rd, what: []const u8) void {
    if (!r.closed) @panic(what);
}

var g_data: [24000]u8 = undefined;
var g_out: [8192]u8 = undefined;

fn put(at: usize, s: []const u8) usize {
    var i: usize = 0;
    while (i < s.len) : (i += 1) g_data[at + i] = s[i];
    return at + s.len;
}

fn fill(byte: u8, n: usize) void {
    var i: usize = 0;
    while (i < n) : (i += 1) g_data[i] = byte;
}

fn initWith(data: []const u8, steps: []const Step) Src {
    return Src{ .data = data, .pos = 0, .steps = steps, .step = 0, .default_chunk = 8192, .blocks = 0 };
}

fn mk(ctx: *Src) st.TlsLineReader {
    return st.tlsLineReaderInit(st.ByteSource{ .ctx = @ptrCast(*void, ctx), .read_fn = srcRead });
}

const stepsSplit = [_]Step{
    .{ .chunk = 2, .block = false },
    .{ .chunk = 5, .block = false },
};

const stepsBlockBeforeCr = [_]Step{
    .{ .chunk = 3, .block = false },
    .{ .chunk = 0, .block = true },
};

const stepsBlockAfterCr = [_]Step{
    .{ .chunk = 4, .block = false },
    .{ .chunk = 0, .block = true },
};

const stepsBoundary = [_]Step{
    .{ .chunk = 8192, .block = false },
    .{ .chunk = 0, .block = true },
};

const stepsOverflowRetry = [_]Step{
    .{ .chunk = 8192, .block = false },
    .{ .chunk = 0, .block = true },
};

fn runSplit() void {
    var src = initWith("alpha\r\nb\r\ncharlie\nlast", stepsSplit[0..]);
    var lr = mk(&src);
    expectLine(rd(&lr, g_out[0..]), "alpha", "split alpha");
    expectLine(rd(&lr, g_out[0..]), "b", "split b");
    expectLine(rd(&lr, g_out[0..]), "charlie", "split charlie");
    expectLine(rd(&lr, g_out[0..]), "last", "split final unterminated");
    expectClosed(rd(&lr, g_out[0..]), "split closed");
    io.write("split 4\n");
}

fn runBlockBeforeCr() void {
    var src = initWith("abc\r\ndef\n", stepsBlockBeforeCr[0..]);
    var lr = mk(&src);
    expectWould(rd(&lr, g_out[0..]), "block before cr");
    expectLine(rd(&lr, g_out[0..]), "abc", "block before cr line");
    expectLine(rd(&lr, g_out[0..]), "def", "block before cr def");
    expectClosed(rd(&lr, g_out[0..]), "block before cr closed");
    io.write("block-before-cr 2\n");
}

fn runBlockAfterCr() void {
    var src = initWith("abc\r\ndef\n", stepsBlockAfterCr[0..]);
    var lr = mk(&src);
    expectWould(rd(&lr, g_out[0..]), "block after cr");
    expectLine(rd(&lr, g_out[0..]), "abc", "block after cr line");
    expectLine(rd(&lr, g_out[0..]), "def", "block after cr def");
    expectClosed(rd(&lr, g_out[0..]), "block after cr closed");
    io.write("block-after-cr 2\n");
}

fn runBoundaryCr() void {
    fill('a', 8191);
    const end = put(8191, "\r\nnext\n");
    var src = initWith(g_data[0..end], stepsBoundary[0..]);
    var lr = mk(&src);
    expectFill(rd(&lr, g_out[0..]), 'a', 8191, "boundary cr prefix");
    expectWould(rd(&lr, g_out[0..]), "boundary cr pending retry");
    expectLine(rd(&lr, g_out[0..]), "next", "boundary cr next");
    expectClosed(rd(&lr, g_out[0..]), "boundary cr closed");
    io.write("boundary-cr 8191\n");
}

fn runOverflowRetry() void {
    fill('b', 8192);
    const end = put(8192, "\ntail\n");
    var src = initWith(g_data[0..end], stepsOverflowRetry[0..]);
    var lr = mk(&src);
    expectFill(rd(&lr, g_out[0..]), 'b', 8192, "overflow retry prefix");
    expectWould(rd(&lr, g_out[0..]), "overflow retry would-block");
    expectLine(rd(&lr, g_out[0..]), "tail", "overflow retry tail");
    expectClosed(rd(&lr, g_out[0..]), "overflow retry closed");
    io.write("overflow-retry 8192\n");
}

fn runExactMultiple() void {
    fill('c', 16384);
    const end = put(16384, "\nafter\n");
    var src = initWith(g_data[0..end], stepsSplit[0..0]);
    var lr = mk(&src);
    expectFill(rd(&lr, g_out[0..]), 'c', 8192, "exact multiple prefix 1");
    expectFill(rd(&lr, g_out[0..]), 'c', 8192, "exact multiple prefix 2");
    expectLine(rd(&lr, g_out[0..]), "after", "exact multiple after");
    expectClosed(rd(&lr, g_out[0..]), "exact multiple closed");
    io.write("exact-multiple 8192 8192\n");
}

fn runOverlong() void {
    fill('d', 9000);
    const end = put(9000, "\nafter\n");
    var src = initWith(g_data[0..end], stepsSplit[0..0]);
    var lr = mk(&src);
    expectFill(rd(&lr, g_out[0..]), 'd', 8192, "overlong prefix");
    expectFill(rd(&lr, g_out[0..]), 'd', 808, "overlong continuation");
    expectLine(rd(&lr, g_out[0..]), "after", "overlong after");
    expectClosed(rd(&lr, g_out[0..]), "overlong closed");
    io.write("overlong 8192 808\n");
}

pub fn main() void {
    runSplit();
    runBlockBeforeCr();
    runBlockAfterCr();
    runBoundaryCr();
    runOverflowRetry();
    runExactMultiple();
    runOverlong();
    io.write("tls line ok\n");
}
