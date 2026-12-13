// lan_http_pal.zig — Z98 LAN HTTP std-side PAL: the Windows crypto random
// binding (P5-P1 Task 27 fix round 1).
//
// This is the only module in the LAN HTTP helper set that may carry a Windows
// header. lan_http.zig stays header-neutral and the @isWindows() decision is
// folded here; cryptRandom returns false immediately on POSIX so the caller's
// xorshift fallback runs unchanged. On Windows the Acquire/GenRandom/Release
// sequence produces the bytes and returns true; a failed context or read
// returns false.
//
// Z98 subset only; free functions, no generics, strict @intCast, switch else.

@cInclude("<std_os_prelude.h>\n#ifdef _WIN32\n#include <wincrypt.h>\n#endif");

const PROV_RSA_FULL: u32 = 1;
const CRYPT_VERIFYCONTEXT: u32 = @intCast(u32, 0xF0000000);

pub extern "stdcall" fn CryptAcquireContextA(phProv: *void, szContainer: [*]const u8, szProvider: [*]const u8, dwProvType: u32, dwFlags: u32) i32;
pub extern "stdcall" fn CryptGenRandom(hProv: u32, dwLen: u32, pbBuffer: [*]u8) i32;
pub extern "stdcall" fn CryptReleaseContext(hProv: u32, dwFlags: u32) i32;

fn nullCstr() [*]const u8 {
    return @intToPtr([*]const u8, @intCast(usize, 0));
}

pub fn cryptRandom(buf: []u8) bool {
    if (@isWindows()) {
        var prov: u32 = 0;
        if (CryptAcquireContextA(@ptrCast(*void, &prov), nullCstr(), nullCstr(), PROV_RSA_FULL, CRYPT_VERIFYCONTEXT) != 0) {
            const ok = CryptGenRandom(prov, @intCast(u32, buf.len), buf.ptr) != 0;
            _ = CryptReleaseContext(prov, 0);
            if (ok) return true;
        }
    }
    return false;
}
