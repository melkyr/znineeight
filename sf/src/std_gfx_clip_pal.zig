// std_gfx_clip_pal.zig — Z98 std_gfx clip-tier PAL leaf.
//
// Uses the shared Win32 clipboard helper in std_clipboard_pal.zig with the gfx
// policy: hwnd ownership, one OpenClipboard attempt, no MAX_CLIP cap, and
// LF->CRLF expansion on CF_TEXT writes. Public names are re-exported by the
// std_gfx_pal.zig facade.

const core = @import("std_gfx_core_pal.zig");
const arena_mod = @import("std_arena.zig");
const clipboard_pal = @import("std_clipboard_pal.zig");

fn gfxConfig(st: *core.State) clipboard_pal.Config {
    return clipboard_pal.Config{
        .hwnd = st.hwnd,
        .require_hwnd = true,
        .open_attempts = 1,
        .max_clip = 0,
        .expand_crlf = true,
    };
}

pub fn clipboardSet(st: *core.State, s: []const u8) bool {
    if (core.isNull(st.hwnd)) return false;
    return clipboard_pal.setText(s, gfxConfig(st));
}

pub fn clipboardGet(st: *core.State, arena: *arena_mod.Arena) ?[]u8 {
    if (core.isNull(st.hwnd)) return null;
    return clipboard_pal.getText(arena, gfxConfig(st));
}
