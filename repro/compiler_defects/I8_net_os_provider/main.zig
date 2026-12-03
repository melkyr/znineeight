// I8: <winsock.h> alone does not define the `*_os` spellings. Only
// net_prelude.h maps every accept_os/connect_os/send_os/recv_os/select_os
// spelling to the corresponding winsock function.
@cInclude("<winsock.h>");

extern "stdcall" fn accept_os(s: i32, addr: *void, addrlen: *void) i32;
extern "stdcall" fn connect_os(s: i32, name: *const void, namelen: i32) i32;
extern "stdcall" fn send_os(s: i32, buf: *const void, len: i32, flags: i32) i32;
extern "stdcall" fn recv_os(s: i32, buf: *void, len: i32, flags: i32) i32;
extern "stdcall" fn select_os(nfds: i32, readfds: *void, writefds: *void, exceptfds: *void, timeout: *void) i32;

fn probe() i32 {
    const a = accept_os(1, @ptrCast(*void, @intToPtr(*void, 0)), @ptrCast(*void, @intToPtr(*void, 0)));
    const b = connect_os(1, @ptrCast(*const void, @intToPtr(*void, 0)), 0);
    const c = send_os(1, @ptrCast(*const void, @intToPtr(*void, 0)), 0, 0);
    const d = recv_os(1, @ptrCast(*void, @intToPtr(*void, 0)), 0, 0);
    const e = select_os(0, @ptrCast(*void, @intToPtr(*void, 0)), @ptrCast(*void, @intToPtr(*void, 0)), @ptrCast(*void, @intToPtr(*void, 0)), @ptrCast(*void, @intToPtr(*void, 0)));
    return a + b + c + d + e;
}

pub fn main() void {
    _ = probe();
}
