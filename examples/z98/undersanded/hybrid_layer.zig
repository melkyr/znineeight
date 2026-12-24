// hybrid_layer.zig — pure layer-transition state for Undersanded's cell +
// attached-pixel hybrid window. Target-neutral so native tests can drive every
// layer/size/theme/restore/fallback/reset transition without a window.

pub const LAYER_NONE: u8 = 0;
pub const LAYER_CELL: u8 = 1;
pub const LAYER_PIXEL: u8 = 2;

pub const REASON_NONE: u8 = 0;
pub const REASON_INIT: u8 = 1;
pub const REASON_LAYER: u8 = 2;
pub const REASON_SIZE: u8 = 3;
pub const REASON_THEME: u8 = 4;
pub const REASON_RESTORE: u8 = 5;
pub const REASON_FALLBACK: u8 = 6;
pub const REASON_RESET: u8 = 7;

pub const Metrics = struct {
    cols: u32,
    rows: u32,
    cw: u32,
    ch: u32,
    off_col: u32,
    off_row: u32,
    theme: u8,
};

pub const State = struct {
    have: bool,
    layer: u8,
    cols: u32,
    rows: u32,
    cw: u32,
    ch: u32,
    off_col: u32,
    off_row: u32,
    theme: u8,
    forced: bool,
    last_reason: u8,
    layer_switches: u32,
    full_invalidations: u32,
};

pub fn init() State {
    return State{
        .have = false,
        .layer = LAYER_NONE,
        .cols = 0,
        .rows = 0,
        .cw = 0,
        .ch = 0,
        .off_col = 0,
        .off_row = 0,
        .theme = 0,
        .forced = false,
        .last_reason = REASON_NONE,
        .layer_switches = 0,
        .full_invalidations = 0,
    };
}

pub fn forceFull(s: *State) void {
    s.forced = true;
}

fn metricsChanged(s: *const State, m: Metrics) bool {
    return s.cols != m.cols or s.rows != m.rows
        or s.cw != m.cw or s.ch != m.ch
        or s.off_col != m.off_col or s.off_row != m.off_row;
}

// Returns true when the target layer requires full invalidation before the
// frame is painted. Precedence: init, restore, fallback, layer switch, size,
// theme, explicit reset; otherwise the frame is dirty-capable.
pub fn begin(s: *State, layer: u8, m: Metrics, restored: bool, fallback: bool) bool {
    var reason: u8 = REASON_NONE;
    var full: bool = false;
    if (!s.have) {
        reason = REASON_INIT;
        full = true;
    } else if (restored) {
        reason = REASON_RESTORE;
        full = true;
    } else if (fallback) {
        reason = REASON_FALLBACK;
        full = true;
    } else if (layer != s.layer) {
        reason = REASON_LAYER;
        full = true;
    } else if (metricsChanged(s, m)) {
        reason = REASON_SIZE;
        full = true;
    } else if (m.theme != s.theme) {
        reason = REASON_THEME;
        full = true;
    } else if (s.forced) {
        reason = REASON_RESET;
        full = true;
    }

    if (s.have and layer != s.layer) {
        s.layer_switches += 1;
    }
    if (full) {
        s.full_invalidations += 1;
    }
    s.have = true;
    s.layer = layer;
    s.cols = m.cols;
    s.rows = m.rows;
    s.cw = m.cw;
    s.ch = m.ch;
    s.off_col = m.off_col;
    s.off_row = m.off_row;
    s.theme = m.theme;
    s.forced = false;
    s.last_reason = reason;
    return full;
}
