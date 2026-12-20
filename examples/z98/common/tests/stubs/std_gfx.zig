// std_gfx.zig — target-neutral Theme mirror for the native ui_settings gate.
//
// The real std_gfx module pulls the Win32/PAL layer, so a native Linux build
// cannot include it. This stub is added to the compiler include path only for
// ui_settings_test and exposes the one type the settings format needs. The
// variant order must stay identical to std_gfx.Theme.
pub const Theme = enum(u8) { white, solarized, dark };

pub const EventKind = enum {
    key_down,
    key_up,
    mouse_move,
    mouse_down,
    mouse_up,
    wheel,
    resize,
    close,
    focus_lost,
    focus_gained,
};

pub const Event = struct {
    kind: EventKind,
    ch: u8,
    code: u16,
    x: u32,
    y: u32,
    px: u32,
    py: u32,
    button: u8,
    wheel: i32,
    cols: u32,
    rows: u32,
    mods: u8,
};
