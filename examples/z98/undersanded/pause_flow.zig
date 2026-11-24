// pause_flow.zig — UNDERSANDED M12 pure pause-on-focus state (spec §29/§34).
//
// No I/O, no rendering, no audio: the window loop feeds focus and key events
// here. Focus loss pauses; focus regain never resumes (no auto-resume); only
// an explicit C confirms the resume. The caller owns the audio Stop/Start and
// keeps the last visual frame while paused.

const options = @import("options.zig");

pub const Pause = struct {
    paused: bool,
};

pub fn init() Pause {
    return Pause{ .paused = false };
}

// True only when this call newly entered the paused state. A repeated focus
// loss while already paused is idempotent and returns false.
pub fn onFocusLost(p: *Pause) bool {
    if (p.paused) return false;
    p.paused = true;
    return true;
}

// Focus regain must not resume. The player confirms with C.
pub fn onFocusGained(p: *Pause) void {
    _ = p;
}

// The configured Continue bind resumes while paused; true when it did. Every
// other key is ignored so the paused frame stays frozen.
pub fn resumeKey(p: *Pause, ch: i32) bool {
    if (!p.paused) return false;
    if (ch < 0 or ch > 255) return false;
    if (!options.keyMatches(options.ACTION_CONTINUE, @intCast(u8, ch))) return false;
    p.paused = false;
    return true;
}

pub fn isPaused(p: *const Pause) bool {
    return p.paused;
}
