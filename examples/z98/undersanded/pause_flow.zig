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

// M16/P45 focus-gained repair plan: always force one full repaint including the
// pause overlay, restore the cell surfaces and (when present) the px surfaces,
// and never auto-resume audio. Pure so native tests can pin the seam.
pub const FocusPlan = struct {
    force_repaint: bool,
    restore_px: bool,
    restore_cell: bool,
    resume_audio: bool,
};

pub fn focusGainedPlan(has_px: bool) FocusPlan {
    return FocusPlan{
        .force_repaint = true,
        .restore_px = has_px,
        .restore_cell = true,
        .resume_audio = false,
    };
}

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

fn upper(c: u8) u8 {
    if (c >= 'a' and c <= 'z') return c - 32;
    return c;
}

// "Paused - [<Continue key>]ontinue": the configured ACTION_CONTINUE bind,
// uppercased to keep the historical prompt. Writes ASCII into buf.
pub fn pauseText(buf: []u8) []const u8 {
    const prefix: []const u8 = "Paused - [";
    const suffix: []const u8 = "]ontinue";
    const k = upper(options.current.keys[options.ACTION_CONTINUE]);
    var at: usize = 0;
    var i: usize = 0;
    while (i < prefix.len and at < buf.len) : (i += 1) {
        buf[at] = prefix[i];
        at += 1;
    }
    if (at < buf.len) {
        buf[at] = k;
        at += 1;
    }
    i = 0;
    while (i < suffix.len and at < buf.len) : (i += 1) {
        buf[at] = suffix[i];
        at += 1;
    }
    return buf[0..at];
}
