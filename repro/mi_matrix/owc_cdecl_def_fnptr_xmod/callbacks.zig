// Cross-module definition half of owc_cdecl_def_fnptr_xmod.
//
// Default-cdecl Z98 function whose address is taken by main.zig. Its emitted
// header forward declaration and C definition are the sites that must carry
// Z98_CDECL after F1.
pub fn handler(x: i32) void {
    _ = x;
}
