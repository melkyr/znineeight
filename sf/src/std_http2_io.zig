const arena_mod = @import("std_arena.zig");
const h2 = @import("std_http2.zig");
const net = @import("std_net.zig");
const tls_mod = @import("std_tls.zig");
const tls_io = @import("std_tls_io.zig");

fn allocTransportPtr(a: *arena_mod.Arena, t: h2.Transport) h2.Http2Error!*h2.Transport {
    const raw = arena_mod.alloc(a, @sizeOf(h2.Transport)) catch return error.OutOfMemory;
    const p: *h2.Transport = @ptrCast(*h2.Transport, raw);
    p.* = t;
    return p;
}

pub fn http2MapTlsError(e: tls_io.TlsIoError) h2.Http2Error {
    if (e == error.CertificateExpired) return error.BadCertificate;
    if (e == error.CertificateNotYetValid) return error.BadCertificate;
    if (e == error.UnknownIssuer) return error.BadCertificate;
    if (e == error.HostnameMismatch) return error.BadCertificate;
    if (e == error.BadSignature) return error.BadCertificate;
    if (e == error.ChainTooLong) return error.BadCertificate;
    if (e == error.UnsupportedAlgorithm) return error.BadCertificate;
    if (e == error.WeakPublicKey) return error.BadCertificate;
    if (e == error.AuthenticationFailed) return error.AuthenticationFailed;
    if (e == error.HandshakeFailed) return error.AuthenticationFailed;
    if (e == error.Closed) return error.Closed;
    if (e == error.Corrupt) return error.Corrupt;
    if (e == error.BadConfig) return error.BadConfig;
    if (e == error.AppTooLarge) return error.TooLarge;
    if (e == error.OutputTooSmall) return error.TooLarge;
    if (e == error.RecordTooLarge) return error.TooLarge;
    if (e == error.WouldBlock) return error.Busy;
    return error.Io;
}

fn tlsErrorToTransport(e: tls_io.TlsIoError) h2.TransportError {
    const mapped = http2MapTlsError(e);
    if (mapped == error.Busy) return error.WouldBlock;
    if (mapped == error.Closed) return error.Closed;
    return error.Io;
}

fn tlsTransportRead(state: *void, dst: []u8) h2.TransportError!usize {
    const io: *tls_io.TlsIo = @ptrCast(*tls_io.TlsIo, state);
    const n = tls_io.tlsIoReadPump(io, dst) catch |e| {
        return tlsErrorToTransport(e);
    };
    return n;
}

fn tlsTransportWrite(state: *void, data: []const u8) h2.TransportError!usize {
    const io: *tls_io.TlsIo = @ptrCast(*tls_io.TlsIo, state);
    const n = tls_io.tlsIoWritePump(io, data) catch |e| {
        return tlsErrorToTransport(e);
    };
    return n;
}

pub fn http2TlsClose(io: *tls_io.TlsIo, force: bool) h2.CloseStatus {
    if (force) {
        tls_io.tlsIoCloseForce(io);
        return h2.CloseStatus.closed;
    }
    if (tls_io.tlsIoPending(io) or tls_io.tlsIoClosePending(io)) {
        var empty = [_]u8{0};
        _ = tls_io.tlsIoWritePump(io, empty[0..0]) catch false;
        if (tls_io.tlsIoPending(io) or tls_io.tlsIoClosePending(io)) return h2.CloseStatus.pending;
    }
    tls_io.tlsIoClose(io);
    if (tls_io.tlsIoPending(io) or tls_io.tlsIoClosePending(io)) return h2.CloseStatus.pending;
    return h2.CloseStatus.closed;
}

fn tlsTransportClose(state: *void, force: bool) h2.CloseStatus {
    const io: *tls_io.TlsIo = @ptrCast(*tls_io.TlsIo, state);
    return http2TlsClose(io, force);
}

pub fn http2OpenTls(arena: *arena_mod.Arena, io: *tls_io.TlsIo, cfg: h2.Http2Config) h2.Http2Error!*h2.Http2Conn {
    if (tls_mod.tlsAlpnSelected(io.sess) != tls_mod.AlpnProtocol.h2) return error.NotHttp2;
    const t = h2.Transport{
        .state = @ptrCast(*void, io),
        .read_fn = tlsTransportRead,
        .write_fn = tlsTransportWrite,
        .close_fn = tlsTransportClose,
    };
    const tp = try allocTransportPtr(arena, t);
    return h2.http2OpenTransport(arena, tp, cfg);
}

const TcpState = struct {
    sock: net.Socket,
};

fn netErrorToTransport(e: net.NetError) h2.TransportError {
    if (e == error.WouldBlock) return error.WouldBlock;
    return error.Io;
}

fn tcpTransportRead(state: *void, dst: []u8) h2.TransportError!usize {
    const ts: *TcpState = @ptrCast(*TcpState, state);
    const n = net.recvNonBlocking(&ts.sock, dst) catch |e| {
        return netErrorToTransport(e);
    };
    return n;
}

fn tcpTransportWrite(state: *void, data: []const u8) h2.TransportError!usize {
    const ts: *TcpState = @ptrCast(*TcpState, state);
    const n = net.sendNonBlocking(&ts.sock, data) catch |e| {
        return netErrorToTransport(e);
    };
    return n;
}

fn tcpTransportClose(state: *void, force: bool) h2.CloseStatus {
    _ = force;
    const ts: *TcpState = @ptrCast(*TcpState, state);
    net.close(ts.sock);
    return h2.CloseStatus.closed;
}

pub fn http2OpenTcp(arena: *arena_mod.Arena, sock: net.Socket, cfg: h2.Http2Config) h2.Http2Error!*h2.Http2Conn {
    const raw = arena_mod.alloc(arena, @sizeOf(TcpState)) catch return error.OutOfMemory;
    const ts: *TcpState = @ptrCast(*TcpState, raw);
    ts.sock = sock;
    const t = h2.Transport{
        .state = @ptrCast(*void, ts),
        .read_fn = tcpTransportRead,
        .write_fn = tcpTransportWrite,
        .close_fn = tcpTransportClose,
    };
    const tp = try allocTransportPtr(arena, t);
    return h2.http2OpenTransport(arena, tp, cfg);
}
