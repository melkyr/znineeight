// perf.zig — UNDERSANDED M9 frame-time summary (spec §26/§35).
//
// Pure math + formatting: no I/O, no gfx, no game imports. The Windows loop
// feeds high-res tick deltas here and app.zig appends the one summary line to
// errors.log when `under.exe --perf` exits. Frame timings are never a gate.

const text_scan = @import("text_scan.zig");

pub const MAX_FRAMES: usize = 1024;

// M16/P46 split categories; each accumulates truncated whole milliseconds.
pub const SLICE_PAGE_TEXT: i32 = 0;
pub const SLICE_ART_PAINT: i32 = 1;
pub const SLICE_DIRTY_PRESENT: i32 = 2;
pub const SLICE_FULL_PRESENT: i32 = 3;

pub const Perf = struct {
    samples: [MAX_FRAMES]i64,
    n: usize,
    // M16/P45 idle accounting: separate from the frame-time sample line so the
    // existing `perf frames=...` shape and golden stay byte-identical.
    idle_wakes: i64,
    frames: i64,
    // M16/P46 split timings, also on their own line.
    page_text_ms: i64,
    art_paint_ms: i64,
    dirty_present_ms: i64,
    full_present_ms: i64,
};

pub fn reset(p: *Perf) void {
    p.n = 0;
    p.idle_wakes = 0;
    p.frames = 0;
    p.page_text_ms = 0;
    p.art_paint_ms = 0;
    p.dirty_present_ms = 0;
    p.full_present_ms = 0;
}

pub fn addMs(p: *Perf, ms: i64) void {
    if (p.n >= MAX_FRAMES) return;
    p.samples[p.n] = ms;
    p.n += 1;
}

// Idle accounting: one wake per blocked wait timeout with no event, one frame
// per actually drawn/presented frame. Pure counters, never samples.
pub fn addIdleWake(p: *Perf) void {
    p.idle_wakes += 1;
}

pub fn addFrame(p: *Perf) void {
    p.frames += 1;
}

// Whole milliseconds from a high-res tick delta (integer division, truncated).
pub fn ticksToMs(delta: u64, freq: u64) i64 {
    if (freq == 0) return 0;
    const ms: u64 = delta * @intCast(u64, 1000) / freq;
    return @intCast(i64, ms);
}

pub fn addTicks(p: *Perf, delta: u64, freq: u64) void {
    addMs(p, ticksToMs(delta, freq));
}

// Accumulate one split category in whole milliseconds (truncated, like addTicks).
pub fn addSliceTicks(p: *Perf, kind: i32, delta: u64, freq: u64) void {
    const ms = ticksToMs(delta, freq);
    if (kind == SLICE_PAGE_TEXT) {
        p.page_text_ms += ms;
    } else if (kind == SLICE_ART_PAINT) {
        p.art_paint_ms += ms;
    } else if (kind == SLICE_DIRTY_PRESENT) {
        p.dirty_present_ms += ms;
    } else if (kind == SLICE_FULL_PRESENT) {
        p.full_present_ms += ms;
    }
}

// Copy up to out.len samples and sort them ascending (insertion sort keeps the
// module dependency-free and deterministic). Returns the copied count.
pub fn sortedCopy(p: *const Perf, out: []i64) usize {
    var n = p.n;
    if (n > out.len) n = out.len;
    var i: usize = 0;
    while (i < n) : (i += 1) out[i] = p.samples[i];

    i = 1;
    while (i < n) : (i += 1) {
        const v = out[i];
        var j = i;
        while (j > 0 and out[j - 1] > v) : (j -= 1) {
            out[j] = out[j - 1];
        }
        out[j] = v;
    }
    return n;
}

// Nearest-rank percentile over an ascending array; pct is 0..100. Rank is
// ceil(pct * n / 100), clamped to [1, n]. Empty input returns 0.
pub fn percentileSorted(sorted: []const i64, pct: i32) i64 {
    if (sorted.len == 0) return 0;
    const n: i64 = @intCast(i64, sorted.len);
    const p: i64 = @intCast(i64, pct);
    var rank: i64 = (p * n + 99) / 100;
    if (rank < 1) rank = 1;
    if (rank > n) rank = n;
    return sorted[@intCast(usize, rank - 1)];
}

// One line, no trailing newline: `perf frames=N p50=Xms p95=Yms p99=Zms`.
pub fn format(p: *const Perf, out: []u8) []const u8 {
    var scratch: [MAX_FRAMES]i64 = undefined;
    const n = sortedCopy(p, scratch[0..]);
    const p50 = percentileSorted(scratch[0..n], 50);
    const p95 = percentileSorted(scratch[0..n], 95);
    const p99 = percentileSorted(scratch[0..n], 99);

    var at: usize = 0;
    text_scan.appendText(out, &at, "perf frames=");
    text_scan.appendInt(out, &at, @intCast(i64, n));
    text_scan.appendText(out, &at, " p50=");
    text_scan.appendInt(out, &at, p50);
    text_scan.appendText(out, &at, "ms p95=");
    text_scan.appendInt(out, &at, p95);
    text_scan.appendText(out, &at, "ms p99=");
    text_scan.appendInt(out, &at, p99);
    text_scan.appendText(out, &at, "ms");
    return out[0..at];
}

// Separate idle summary line (M16/P45): `perf idle_wakes=N frames=N`. The
// frame-time `format` line above is unchanged.
pub fn formatIdle(p: *const Perf, out: []u8) []const u8 {
    var at: usize = 0;
    text_scan.appendText(out, &at, "perf idle_wakes=");
    text_scan.appendInt(out, &at, p.idle_wakes);
    text_scan.appendText(out, &at, " frames=");
    text_scan.appendInt(out, &at, p.frames);
    return out[0..at];
}

// Separate split summary (M16/P46): `perf split page_text=Nms art_paint=Nms
// dirty_present=Nms full_present=Nms`. The two lines above stay unchanged.
pub fn formatSplit(p: *const Perf, out: []u8) []const u8 {
    var at: usize = 0;
    text_scan.appendText(out, &at, "perf split page_text=");
    text_scan.appendInt(out, &at, p.page_text_ms);
    text_scan.appendText(out, &at, "ms art_paint=");
    text_scan.appendInt(out, &at, p.art_paint_ms);
    text_scan.appendText(out, &at, "ms dirty_present=");
    text_scan.appendInt(out, &at, p.dirty_present_ms);
    text_scan.appendText(out, &at, "ms full_present=");
    text_scan.appendInt(out, &at, p.full_present_ms);
    text_scan.appendText(out, &at, "ms");
    return out[0..at];
}
