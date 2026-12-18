// std_ui_keys.zig — shared Win32 virtual-key constants for std_ui consumers.
//
// One home for the extended keys (PgUp/PgDn/Insert/F1..F10). The numeric
// values are Win32 virtual-key codes and also the std_ui key-event codes for
// these keys. ui_replay normalizes raw pump codes through mapRawVk so live
// input and 14-field replay records cannot drift.

pub const KEY_PGUP: u16 = 0x21;
pub const KEY_PGDN: u16 = 0x22;
pub const KEY_INSERT: u16 = 0x2D;
pub const KEY_F1: u16 = 0x70;
pub const KEY_F2: u16 = 0x71;
pub const KEY_F3: u16 = 0x72;
pub const KEY_F4: u16 = 0x73;
pub const KEY_F5: u16 = 0x74;
pub const KEY_F6: u16 = 0x75;
pub const KEY_F7: u16 = 0x76;
pub const KEY_F8: u16 = 0x77;
pub const KEY_F9: u16 = 0x78;
pub const KEY_F10: u16 = 0x79;

// Map a raw Win32 VK for the extended keys to the shared std_ui key code.
// Existing arrow/Home/End/Delete remapping lives in ui_replay.normalizeEventCode
// because those UiEvent codes differ from their VK wire values.
pub fn mapRawVk(code: u16) u16 {
    if (code == KEY_PGUP) return KEY_PGUP;
    if (code == KEY_PGDN) return KEY_PGDN;
    if (code == KEY_INSERT) return KEY_INSERT;
    if (code == KEY_F1) return KEY_F1;
    if (code == KEY_F2) return KEY_F2;
    if (code == KEY_F3) return KEY_F3;
    if (code == KEY_F4) return KEY_F4;
    if (code == KEY_F5) return KEY_F5;
    if (code == KEY_F6) return KEY_F6;
    if (code == KEY_F7) return KEY_F7;
    if (code == KEY_F8) return KEY_F8;
    if (code == KEY_F9) return KEY_F9;
    if (code == KEY_F10) return KEY_F10;
    return code;
}
