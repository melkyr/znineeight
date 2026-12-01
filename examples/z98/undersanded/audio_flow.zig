// audio_flow.zig — UNDERSANDED M12 pure cue/ambient flow (spec §31).
//
// No I/O, no std_audio, no floats: the native-testable state machine that
// decides when ambient starts and how the transient cue mask maps to a frame's
// playback plan. The Windows owner audio.zig applies this plan to DirectSound;
// fight/expedition/nav only raise def.CUE_* bits.

const def = @import("def.zig");

pub const CuePlan = struct {
    hit: bool,
    hit_slot: i32,
    subdue: bool,
    kill: bool,
    bosskill: bool,
};

pub const Flow = struct {
    ambient_started: bool,
    hit_next: i32,
};

pub fn init() Flow {
    return Flow{ .ambient_started = false, .hit_next = 0 };
}

// True only on the first call, so ambient starts at most once per session.
pub fn takeAmbient(f: *Flow) bool {
    if (f.ambient_started) return false;
    f.ambient_started = true;
    return true;
}

// One-shot failure gate for the Windows audio owner: true only the first time
// a given category (device open, WAV load, play) fails, so errors log once.
pub fn firstFailure(logged: *bool) bool {
    if (logged.*) return false;
    logged.* = true;
    return true;
}

// Read every cue bit, clear the mask exactly once, and rotate HIT between the
// two hit buffers on successive hits.
pub fn take(f: *Flow, mask: *i32) CuePlan {
    const bits = mask.*;
    mask.* = 0;

    var plan = CuePlan{
        .hit = false,
        .hit_slot = 0,
        .subdue = false,
        .kill = false,
        .bosskill = false,
    };

    if ((bits & def.CUE_HIT) != 0) {
        plan.hit = true;
        plan.hit_slot = f.hit_next;
        if (f.hit_next == 0) {
            f.hit_next = 1;
        } else {
            f.hit_next = 0;
        }
    }
    plan.subdue = (bits & def.CUE_SUBDUE) != 0;
    plan.kill = (bits & def.CUE_KILL) != 0;
    plan.bosskill = (bits & def.CUE_BOSSKILL) != 0;
    return plan;
}
