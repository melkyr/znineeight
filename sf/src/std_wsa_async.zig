// std_wsa_async.zig — WinSock WSAAsyncSelect binding for the resident message
// loop (spec §8.6). The socket is implicitly non-blocking after a successful
// call; FD_WRITE is the backpressure resume signal. No blocking recv/send is
// performed here.
//
// Prototypes come from net_prelude.h (winsock.h on _WIN32). WSAGETSELECTEVENT
// and WSAGETSELECTERROR are C macros, so event/eventError reproduce
// LOWORD/HIWORD in Z98. On non-Windows targets bindToWindow returns error.Io
// without referencing any Win32 symbol, which keeps the module native-clean.

@cInclude("<net_prelude.h>");

const net = @import("std_net.zig");

// winsock.h FD_* notification bits.
pub const FD_READ: u32 = @intCast(u32, 0x01);
pub const FD_WRITE: u32 = @intCast(u32, 0x02);
pub const FD_ACCEPT: u32 = @intCast(u32, 0x08);
pub const FD_CLOSE: u32 = @intCast(u32, 0x20);

// WSAAsyncSelect(SOCKET s, HWND hWnd, u_int wMsg, long lEvent).
extern "stdcall" fn WSAAsyncSelect(s: i32, hwnd: *void, msg: u32, events: i32) i32;

pub fn bindToWindow(s: *net.Socket, hwnd: *void, msg: u32, events: u32) net.NetError!void {
    if (@isWindows()) {
        const rc = WSAAsyncSelect(s.*, hwnd, msg, @intCast(i32, events));
        if (rc != 0) return error.Io;
        return;
    } else {
        return error.Io;
    }
}

// WSAGETSELECTEVENT(lParam) == LOWORD(lParam).
pub fn event(lparam: i32) u32 {
    return @bitCast(u32, lparam) & @intCast(u32, 0xFFFF);
}

// WSAGETSELECTERROR(lParam) == HIWORD(lParam).
pub fn eventError(lparam: i32) u32 {
    return (@bitCast(u32, lparam) >> 16) & @intCast(u32, 0xFFFF);
}
