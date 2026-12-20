// plain_http.zig -- shared app-level plain HTTP transport factory (Task 36).
//
// Caller-owned state and explicit connect/read/write timeout; no module-global
// timeout state. Uses the canonical std_http.TransportFactory/HttpTransport
// shape so apps can dispatch plain HTTP per URL without stdlib changes.

const arena_mod = @import("std_arena.zig");
const net = @import("std_net.zig");
const http = @import("std_http.zig");
const time = @import("std_time.zig");

pub const PlainState = struct {
    arena: *arena_mod.Arena,
    timeout_ms: u32,
    net_inited: bool,
};

const PlainConn = struct {
    fd: i32,
    timeout_ms: u32,
    closed: bool,
};

pub fn init(state: *PlainState, arena: *arena_mod.Arena, timeout_ms: u32) void {
    state.arena = arena;
    state.timeout_ms = timeout_ms;
    state.net_inited = false;
}

fn waitRead(fd: i32, ms: u32) http.HttpError!void {
    var fds: net.fd_set = undefined;
    net.fdZero(@ptrCast(*u8, &fds));
    net.fdSet(fd, @ptrCast(*u8, &fds));
    const sr = net.select(fd + 1, @ptrCast(*u8, &fds), null, null, @intCast(i32, ms));
    if (sr == 0) return error.Timeout;
    if (sr < 0) return error.ConnectFailed;
}

fn waitWrite(fd: i32, ms: u32) http.HttpError!void {
    var fds: net.fd_set = undefined;
    net.fdZero(@ptrCast(*u8, &fds));
    net.fdSet(fd, @ptrCast(*u8, &fds));
    const sr = net.select(fd + 1, null, @ptrCast(*u8, &fds), null, @intCast(i32, ms));
    if (sr == 0) return error.Timeout;
    if (sr < 0) return error.ConnectFailed;
}

fn plainRead(state: *void, buf: []u8) !usize {
    const c: *PlainConn = @ptrCast(*PlainConn, state);
    if (c.closed) return 0;
    if (buf.len == 0) return 0;
    while (true) {
        try waitRead(c.fd, c.timeout_ms);
        var sock: net.Socket = c.fd;
        const n = net.recvNonBlocking(&sock, buf) catch |e| {
            if (e == error.WouldBlock) continue;
            return error.ConnectFailed;
        };
        return n;
    }
}

fn plainWrite(state: *void, data: []const u8) !usize {
    const c: *PlainConn = @ptrCast(*PlainConn, state);
    if (c.closed) return error.ConnectFailed;
    if (data.len == 0) return 0;
    var sent: usize = 0;
    while (sent < data.len) {
        try waitWrite(c.fd, c.timeout_ms);
        var sock: net.Socket = c.fd;
        const n = net.sendNonBlocking(&sock, data[sent..]) catch |e| {
            if (e == error.WouldBlock) continue;
            return error.ConnectFailed;
        };
        if (n == 0) return error.ConnectFailed;
        sent += n;
    }
    return data.len;
}

fn plainClose(state: *void, force: bool) http.CloseStatus {
    _ = force;
    const c: *PlainConn = @ptrCast(*PlainConn, state);
    if (!c.closed) {
        net.close(c.fd);
        c.closed = true;
    }
    return http.CloseStatus.closed;
}

fn openPlain(state: *void, url: []const u8) http.HttpError!http.HttpTransport {
    const st: *PlainState = @ptrCast(*PlainState, state);
    const u = http.parseUrl(url) catch return error.BadUrl;
    if (!st.net_inited) {
        if (net.init() != 0) return error.ConnectFailed;
        st.net_inited = true;
    }
    const ip = net.resolve(u.host) catch return error.DnsFailed;
    const fd = net.tcpSocket() catch return error.ConnectFailed;
    net.connectToIp(fd, ip, u.port, st.timeout_ms) catch |e| {
        net.close(fd);
        if (e == error.Timeout) return error.Timeout;
        return error.ConnectFailed;
    };
    const raw = arena_mod.alloc(st.arena, @sizeOf(PlainConn)) catch {
        net.close(fd);
        return error.OutOfMemory;
    };
    const c: *PlainConn = @ptrCast(*PlainConn, raw);
    c.* = PlainConn{ .fd = fd, .timeout_ms = st.timeout_ms, .closed = false };
    return http.HttpTransport{
        .state = @ptrCast(*void, c),
        .read_fn = plainRead,
        .write_fn = plainWrite,
        .close_fn = plainClose,
    };
}

pub fn factory(state: *PlainState) http.TransportFactory {
    return http.TransportFactory{
        .state = @ptrCast(*void, state),
        .open_fn = openPlain,
    };
}

pub fn deadlineRemainingMs(start_ms: u32, now_ms: u32, total_ms: u32) u32 {
    const elapsed = now_ms -% start_ms;
    if (elapsed >= total_ms) return 0;
    return total_ms - elapsed;
}

pub fn deadlineConnectMs(start_ms: u32, now_ms: u32, connect_ms: u32, total_ms: u32) u32 {
    const rem = deadlineRemainingMs(start_ms, now_ms, total_ms);
    if (rem == 0) return 0;
    if (connect_ms == 0) return 0;
    if (connect_ms < rem) return connect_ms;
    return rem;
}

pub const TimedState = struct {
    arena: *arena_mod.Arena,
    net_inited: bool,
};

const TimedConn = struct {
    fd: i32,
    start_ms: u32,
    total_ms: u32,
    closed: bool,
};

pub fn timedInit(state: *TimedState, arena: *arena_mod.Arena) void {
    state.arena = arena;
    state.net_inited = false;
}

fn timedPlainRead(state: *void, buf: []u8) !usize {
    const c: *TimedConn = @ptrCast(*TimedConn, state);
    if (c.closed) return 0;
    if (buf.len == 0) return 0;
    while (true) {
        const rem = deadlineRemainingMs(c.start_ms, time.ticksMs(), c.total_ms);
        if (rem == 0) return error.Timeout;
        try waitRead(c.fd, rem);
        var sock: net.Socket = c.fd;
        const n = net.recvNonBlocking(&sock, buf) catch |e| {
            if (e == error.WouldBlock) continue;
            return error.ConnectFailed;
        };
        return n;
    }
}

fn timedPlainWrite(state: *void, data: []const u8) !usize {
    const c: *TimedConn = @ptrCast(*TimedConn, state);
    if (c.closed) return error.ConnectFailed;
    if (data.len == 0) return 0;
    var sent: usize = 0;
    while (sent < data.len) {
        const rem = deadlineRemainingMs(c.start_ms, time.ticksMs(), c.total_ms);
        if (rem == 0) return error.Timeout;
        try waitWrite(c.fd, rem);
        var sock: net.Socket = c.fd;
        const n = net.sendNonBlocking(&sock, data[sent..]) catch |e| {
            if (e == error.WouldBlock) continue;
            return error.ConnectFailed;
        };
        if (n == 0) return error.ConnectFailed;
        sent += n;
    }
    return data.len;
}

fn timedClose(state: *void, force: bool) http.CloseStatus {
    _ = force;
    const c: *TimedConn = @ptrCast(*TimedConn, state);
    if (!c.closed) {
        net.close(c.fd);
        c.closed = true;
    }
    return http.CloseStatus.closed;
}

pub fn openTimed(state: *TimedState, url: []const u8, start_ms: u32, connect_ms: u32, total_ms: u32) http.HttpError!http.HttpTransport {
    const u = http.parseUrl(url) catch return error.BadUrl;
    if (deadlineRemainingMs(start_ms, time.ticksMs(), total_ms) == 0) return error.Timeout;
    if (!state.net_inited) {
        if (net.init() != 0) return error.ConnectFailed;
        state.net_inited = true;
    }
    // Blocking OS DNS resolution (net.resolve -> gethostbyname) is outside the
    // 30 s hard network budget; no async DNS redesign (operator PE1-017 ruling).
    const ip = net.resolve(u.host) catch return error.DnsFailed;
    // Recheck the total deadline immediately after resolve before any connect.
    if (deadlineRemainingMs(start_ms, time.ticksMs(), total_ms) == 0) return error.Timeout;
    const cms = deadlineConnectMs(start_ms, time.ticksMs(), connect_ms, total_ms);
    if (cms == 0) return error.Timeout;
    const fd = net.tcpSocket() catch return error.ConnectFailed;
    net.connectToIp(fd, ip, u.port, cms) catch |e| {
        net.close(fd);
        if (e == error.Timeout) return error.Timeout;
        return error.ConnectFailed;
    };
    if (deadlineRemainingMs(start_ms, time.ticksMs(), total_ms) == 0) {
        net.close(fd);
        return error.Timeout;
    }
    const raw = arena_mod.alloc(state.arena, @sizeOf(TimedConn)) catch {
        net.close(fd);
        return error.OutOfMemory;
    };
    const c: *TimedConn = @ptrCast(*TimedConn, raw);
    c.* = TimedConn{ .fd = fd, .start_ms = start_ms, .total_ms = total_ms, .closed = false };
    return http.HttpTransport{
        .state = @ptrCast(*void, c),
        .read_fn = timedPlainRead,
        .write_fn = timedPlainWrite,
        .close_fn = timedClose,
    };
}
