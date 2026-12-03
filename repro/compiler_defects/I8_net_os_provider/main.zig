// I8: <winsock.h> alone does not define the `*_os` spellings. Only
// net_prelude.h maps accept_os/connect_os to the winsock accept/connect names.
@cInclude("<winsock.h>");

extern "stdcall" fn accept_os(s: i32, addr: *void, addrlen: *void) i32;
extern "stdcall" fn connect_os(s: i32, name: *const void, namelen: i32) i32;

fn probe() i32 {
    const a = accept_os(1, @ptrCast(*void, @intToPtr(*void, 0)), @ptrCast(*void, @intToPtr(*void, 0)));
    const b = connect_os(1, @ptrCast(*const void, @intToPtr(*void, 0)), 0);
    return a + b;
}

pub fn main() void {
    _ = probe();
}
