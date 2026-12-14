// mock_http.zig — scripted std_http.HttpTransport factory for native tests.
//
// Each Exchange pairs the request bytes a caller is expected to send with the
// response bytes the mock serves. Open consumes exchanges in order from a
// caller arena, records the request and URL per connection, and hands response
// bytes back at most 64 at a time so streaming code crosses read boundaries.
// No socket, DNS, TLS, or live network is touched.

const arena_mod = @import("std_arena.zig");
const http = @import("std_http.zig");

pub const OpenError = error{ Transport, OutOfMemory };

pub const TransportFactory = http.TransportFactory;

pub const Exchange = struct {
    request: []const u8,
    response: []const u8,
};

pub const MAX_CONNS: usize = 32;
const REQUEST_CAP: usize = 8192;
const URL_CAP: usize = 1024;
const READ_CHUNK: usize = 64;

const Conn = struct {
    response: []const u8,
    pos: usize,
    request: [REQUEST_CAP]u8,
    request_len: usize,
    url: [URL_CAP]u8,
    url_len: usize,
    closed: bool,
};

pub const MockHttp = struct {
    arena: *arena_mod.Arena,
    exchanges: []const Exchange,
    next: usize,
    conns: [MAX_CONNS]*Conn,
    conn_count: usize,
};

fn copyInto(dst: []u8, src: []const u8) usize {
    var n: usize = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

pub fn init(m: *MockHttp, arena: *arena_mod.Arena, exchanges: []const Exchange) OpenError!void {
    if (exchanges.len > MAX_CONNS) return error.Transport;
    m.arena = arena;
    m.exchanges = exchanges;
    m.next = 0;
    m.conn_count = 0;
}

fn readFn(state: *void, buf: []u8) !usize {
    const c: *Conn = @ptrCast(*Conn, state);
    if (c.pos >= c.response.len) return 0;
    if (buf.len == 0) return 0;
    var take: usize = c.response.len - c.pos;
    if (take > READ_CHUNK) take = READ_CHUNK;
    if (take > buf.len) take = buf.len;
    var i: usize = 0;
    while (i < take) : (i += 1) buf[i] = c.response[c.pos + i];
    c.pos += take;
    return take;
}

fn writeFn(state: *void, data: []const u8) !usize {
    const c: *Conn = @ptrCast(*Conn, state);
    const n = copyInto(c.request[c.request_len..], data);
    c.request_len += n;
    return data.len;
}

fn closeFn(state: *void, force: bool) http.CloseStatus {
    _ = force;
    const c: *Conn = @ptrCast(*Conn, state);
    c.closed = true;
    return http.CloseStatus.closed;
}

pub fn open(m: *MockHttp, url: []const u8) OpenError!http.HttpTransport {
    if (m.next >= m.exchanges.len) return error.Transport;
    if (m.conn_count >= MAX_CONNS) return error.Transport;
    const raw = arena_mod.alloc(m.arena, @sizeOf(Conn)) catch return error.OutOfMemory;
    const c: *Conn = @ptrCast(*Conn, raw);
    c.response = m.exchanges[m.next].response;
    c.pos = 0;
    c.request_len = 0;
    c.url_len = copyInto(c.url[0..], url);
    c.closed = false;
    m.conns[m.conn_count] = c;
    m.conn_count += 1;
    m.next += 1;
    return http.HttpTransport{
        .state = @ptrCast(*void, c),
        .read_fn = readFn,
        .write_fn = writeFn,
        .close_fn = closeFn,
    };
}

fn openAdapter(state: *void, url: []const u8) http.HttpError!http.HttpTransport {
    const m: *MockHttp = @ptrCast(*MockHttp, state);
    return open(m, url) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return error.ConnectFailed;
    };
}

pub fn factory(m: *MockHttp) TransportFactory {
    return TransportFactory{
        .state = @ptrCast(*void, m),
        .open_fn = openAdapter,
    };
}

fn connAt(m: *const MockHttp, i: usize) ?*const Conn {
    if (i >= m.conn_count) return null;
    return m.conns[i];
}

pub fn requestAt(m: *const MockHttp, i: usize) []const u8 {
    const c = connAt(m, i) orelse return "";
    return c.request[0..c.request_len];
}

pub fn urlAt(m: *const MockHttp, i: usize) []const u8 {
    const c = connAt(m, i) orelse return "";
    return c.url[0..c.url_len];
}

pub fn closedAt(m: *const MockHttp, i: usize) bool {
    const c = connAt(m, i) orelse return false;
    return c.closed;
}

pub fn openCount(m: *const MockHttp) usize {
    return m.conn_count;
}

pub fn expectedRequest(m: *const MockHttp, i: usize) []const u8 {
    if (i >= m.exchanges.len) return "";
    return m.exchanges[i].request;
}
