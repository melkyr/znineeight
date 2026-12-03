@cInclude("<std_os_prelude.h>");

pub extern "stdcall" fn CreateFileA(lpFileName: [*]const u8, dwDesiredAccess: u32, dwShareMode: u32, lpSecurityAttributes: *void, dwCreationDisposition: u32, dwFlagsAndAttributes: u32, hTemplateFile: *void) *void;

pub fn main() void {
    var scratch: u8 = 0;
    const nil: *void = @ptrCast(*void, &scratch);
    const handle = CreateFileA("probe.txt", 0, 0, nil, 0, 0, nil);
    _ = handle;
}
