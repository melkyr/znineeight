// queue.zig — z98dav serialized transfer queue model.
//
// Fixed-capacity (<= 64 KB) virtual queue shared by the commander UI and the
// transfer executor. Ordering for display is active, queued, failed, done.
// The queue stores metadata only; execution is owned by app.zig so the one
// active blocking transfer can be driven cooperatively via RequestSource /
// ResponseSink callbacks and idle-timeout checks. Throughput is computed over
// a rolling 5 s sample window. Failed transfers remain with a DavError name
// reason and can be retried.

const std = @import("std");
const std_dav = @import("std_dav.zig");

pub const MAX_QUEUE: usize = 64;
pub const RATE_WINDOW_MS: u32 = 5000;
pub const IDLE_TIMEOUT_MS: u32 = 120000;
pub const QUEUE_VISIBLE_ROWS: usize = 5;
pub const NAME_CAP: usize = 48;
pub const PATH_CAP: usize = 256;
pub const REASON_CAP: usize = 32;
const SAMPLE_CAP: usize = 32;

pub const STATE_ACTIVE: u8 = 0;
pub const STATE_QUEUED: u8 = 1;
pub const STATE_FAILED: u8 = 2;
pub const STATE_DONE: u8 = 3;

pub const DIR_UP: u8 = 0;   // local -> remote
pub const DIR_DOWN: u8 = 1; // remote -> local

pub const OP_COPY: u8 = 0;
pub const OP_MOVE: u8 = 1;

pub const POLICY_NONE: u8 = 0;
pub const POLICY_OVERWRITE: u8 = 1;
pub const POLICY_SKIP: u8 = 2;
pub const POLICY_RENAME: u8 = 3;
pub const POLICY_CANCEL: u8 = 4;

pub const Transfer = struct {
    id: u32,
    batch: u32,
    state: u8,
    op: u8,
    dir: u8,
    policy: u8,
    awaiting_conflict: bool,
    cancelled: bool,
    src_path: [PATH_CAP]u8,
    src_path_len: u16,
    dst_dir: [PATH_CAP]u8,
    dst_dir_len: u16,
    src_name: [NAME_CAP]u8,
    src_name_len: u8,
    dst_name: [NAME_CAP]u8,
    dst_name_len: u8,
    size: u64,
    done: u64,
    start_ms: u32,
    last_ms: u32,
    reason: [REASON_CAP]u8,
    reason_len: u8,
    detail: [REASON_CAP]u8,
    detail_len: u8,
};

pub const Queue = struct {
    items: [MAX_QUEUE]Transfer,
    count: u16,
    next_id: u32,
    next_batch: u32,
    selected_id: u32,
    apply_all: bool,
    apply_all_policy: u8,
    apply_all_batch: u32,
    sample_ms: [SAMPLE_CAP]u32,
    sample_bytes: [SAMPLE_CAP]u64,
    sample_count: u8,
    sample_head: u8,
    total_bytes: u64,
};

pub fn init(q: *Queue) void {
    q.count = 0;
    q.next_id = 1;
    q.next_batch = 1;
    q.selected_id = 0;
    q.apply_all = false;
    q.apply_all_policy = POLICY_NONE;
    q.apply_all_batch = 0;
    q.sample_count = 0;
    q.sample_head = 0;
    q.total_bytes = 0;
    var i: usize = 0;
    while (i < MAX_QUEUE) : (i += 1) {
        q.items[i] = Transfer{
            .id = 0,
            .batch = 0,
            .state = 0,
            .op = 0,
            .dir = 0,
            .policy = POLICY_NONE,
            .awaiting_conflict = false,
            .cancelled = false,
            .src_path = undefined,
            .src_path_len = 0,
            .dst_dir = undefined,
            .dst_dir_len = 0,
            .src_name = undefined,
            .src_name_len = 0,
            .dst_name = undefined,
            .dst_name_len = 0,
            .size = 0,
            .done = 0,
            .start_ms = 0,
            .last_ms = 0,
            .reason = undefined,
            .reason_len = 0,
            .detail = undefined,
            .detail_len = 0,
        };
    }
    var j: usize = 0;
    while (j < SAMPLE_CAP) : (j += 1) {
        q.sample_ms[j] = 0;
        q.sample_bytes[j] = 0;
    }
}

fn copyInto(dst: []u8, src: []const u8) usize {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

pub fn newBatch(q: *Queue) u32 {
    const b = q.next_batch;
    q.next_batch += 1;
    if (q.next_batch == 0) q.next_batch = 1;
    return b;
}

pub fn add(
    q: *Queue,
    dir: u8,
    op: u8,
    batch: u32,
    src_path: []const u8,
    dst_dir: []const u8,
    src_name: []const u8,
    dst_name: []const u8,
    size: u64,
    now_ms: u32,
) i32 {
    if (q.count >= @intCast(u16, MAX_QUEUE)) return -1;
    const idx: usize = @intCast(usize, q.count);
    const t = &q.items[idx];
    t.id = q.next_id;
    q.next_id += 1;
    if (q.next_id == 0) q.next_id = 1;
    t.batch = batch;
    t.state = STATE_QUEUED;
    t.op = op;
    t.dir = dir;
    t.policy = POLICY_NONE;
    t.awaiting_conflict = false;
    t.cancelled = false;
    t.src_path_len = @intCast(u16, copyInto(t.src_path[0..], src_path));
    t.dst_dir_len = @intCast(u16, copyInto(t.dst_dir[0..], dst_dir));
    t.src_name_len = @intCast(u8, copyInto(t.src_name[0..], src_name));
    t.dst_name_len = @intCast(u8, copyInto(t.dst_name[0..], dst_name));
    t.size = size;
    t.done = 0;
    t.start_ms = now_ms;
    t.last_ms = now_ms;
    t.reason_len = 0;
    t.detail_len = 0;
    q.count += 1;
    if (q.selected_id == 0) q.selected_id = t.id;
    return @intCast(i32, idx);
}

pub fn srcPath(t: *const Transfer) []const u8 {
    return t.src_path[0..@intCast(usize, t.src_path_len)];
}

pub fn dstDir(t: *const Transfer) []const u8 {
    return t.dst_dir[0..@intCast(usize, t.dst_dir_len)];
}

pub fn srcName(t: *const Transfer) []const u8 {
    return t.src_name[0..@intCast(usize, t.src_name_len)];
}

pub fn dstName(t: *const Transfer) []const u8 {
    return t.dst_name[0..@intCast(usize, t.dst_name_len)];
}

pub fn reasonText(t: *const Transfer) []const u8 {
    return t.reason[0..@intCast(usize, t.reason_len)];
}

pub fn detailText(t: *const Transfer) []const u8 {
    return t.detail[0..@intCast(usize, t.detail_len)];
}

pub fn setReason(t: *Transfer, s: []const u8) void {
    t.reason_len = @intCast(u8, copyInto(t.reason[0..], s));
}

pub fn setDetail(t: *Transfer, s: []const u8) void {
    t.detail_len = @intCast(u8, copyInto(t.detail[0..], s));
}

pub fn setDstName(t: *Transfer, s: []const u8) void {
    t.dst_name_len = @intCast(u8, copyInto(t.dst_name[0..], s));
}

fn rank(state: u8) u32 {
    if (state == STATE_ACTIVE) return 0;
    if (state == STATE_QUEUED) return 1;
    if (state == STATE_FAILED) return 2;
    return 3;
}

pub fn transferAt(q: *Queue, slot: i32) *Transfer {
    return &q.items[@intCast(usize, slot)];
}

fn slotAtDisplay(q: *const Queue, disp: u16) i32 {
    if (@intCast(u16, q.count) <= disp) return -1;
    var taken: [MAX_QUEUE]bool = undefined;
    var i: usize = 0;
    while (i < MAX_QUEUE) : (i += 1) taken[i] = false;
    var d: u16 = 0;
    while (d <= disp) : (d += 1) {
        var best: i32 = -1;
        var best_r: u32 = 99;
        var best_id: u32 = 0;
        i = 0;
        while (i < @intCast(usize, q.count)) : (i += 1) {
            if (taken[i]) continue;
            const r = rank(q.items[i].state);
            const id = q.items[i].id;
            if (best < 0 or r < best_r or (r == best_r and id < best_id)) {
                best = @intCast(i32, i);
                best_r = r;
                best_id = id;
            }
        }
        if (best < 0) return -1;
        taken[@intCast(usize, best)] = true;
        if (d == disp) return best;
    }
    return -1;
}

pub fn displaySlot(q: *const Queue, disp: u16) i32 {
    return slotAtDisplay(q, disp);
}

pub fn displayIndexOfId(q: *const Queue, id: u32) i32 {
    var d: u16 = 0;
    while (d < @intCast(u16, q.count)) : (d += 1) {
        const slot = displaySlot(q, d);
        if (slot >= 0) {
            const t = &q.items[@intCast(usize, slot)];
            if (t.id == id) return @intCast(i32, d);
        }
    }
    return -1;
}

pub fn findSlotById(q: *const Queue, id: u32) i32 {
    var i: usize = 0;
    while (i < @intCast(usize, q.count)) : (i += 1) {
        if (q.items[i].id == id) return @intCast(i32, i);
    }
    return -1;
}

pub fn ensureSelection(q: *Queue) void {
    _ = selectedSlot(q);
}

pub fn selectedSlot(q: *Queue) i32 {
    if (q.selected_id == 0 or findSlotById(q, q.selected_id) < 0) {
        q.selected_id = 0;
        const s0 = displaySlot(q, 0);
        if (s0 >= 0 and q.count > 0) {
            const tt = &q.items[@intCast(usize, s0)];
            q.selected_id = tt.id;
        }
    }
    if (q.selected_id == 0) return -1;
    return findSlotById(q, q.selected_id);
}

pub fn moveSelection(q: *Queue, delta: i32) void {
    _ = selectedSlot(q);
    if (q.count == 0) return;
    var idx: i32 = displayIndexOfId(q, q.selected_id);
    if (idx < 0) idx = 0;
    idx += delta;
    const last: i32 = @intCast(i32, q.count) - 1;
    if (idx < 0) idx = 0;
    if (idx > last) idx = last;
    const sl = displaySlot(q, @intCast(u16, idx));
    if (sl >= 0) {
        const tt = &q.items[@intCast(usize, sl)];
        q.selected_id = tt.id;
    }
}

pub fn countState(q: *const Queue, st: u8) u32 {
    var n: u32 = 0;
    var i: usize = 0;
    while (i < @intCast(usize, q.count)) : (i += 1) {
        if (q.items[i].state == st) n += 1;
    }
    return n;
}

pub fn unfinished(q: *const Queue) u32 {
    return countState(q, STATE_ACTIVE) + countState(q, STATE_QUEUED);
}

pub fn findActiveSlot(q: *Queue) i32 {
    var d: u16 = 0;
    while (d < @intCast(u16, q.count)) : (d += 1) {
        const sl = displaySlot(q, d);
        if (sl >= 0) {
            const t = &q.items[@intCast(usize, sl)];
            if (t.state == STATE_ACTIVE) return sl;
        }
    }
    return -1;
}

pub fn findNextQueuedSlot(q: *Queue) i32 {
    var d: u16 = 0;
    while (d < @intCast(u16, q.count)) : (d += 1) {
        const sl = displaySlot(q, d);
        if (sl >= 0) {
            const t = &q.items[@intCast(usize, sl)];
            if (t.state == STATE_QUEUED) return sl;
        }
    }
    return -1;
}

// Returns 1 when an active transfer had cancellation requested, 2 when the
// selected queued transfer was cancelled, 0 otherwise.
pub fn cancelSelected(q: *Queue, now_ms: u32) u8 {
    const sl = selectedSlot(q);
    if (sl < 0) return 0;
    const t = &q.items[@intCast(usize, sl)];
    if (t.state == STATE_ACTIVE) {
        t.cancelled = true;
        t.last_ms = now_ms;
        return 1;
    }
    if (t.state == STATE_QUEUED) {
        t.state = STATE_DONE;
        setDetail(t, "cancelled");
        t.done = 0;
        return 2;
    }
    return 0;
}

pub fn cancelActive(q: *Queue, now_ms: u32) bool {
    const sl = findActiveSlot(q);
    if (sl >= 0) {
        const t = &q.items[@intCast(usize, sl)];
        t.cancelled = true;
        t.last_ms = now_ms;
        return true;
    }
    return false;
}

pub fn retrySelected(q: *Queue) bool {
    const sl = selectedSlot(q);
    if (sl < 0) return false;
    const t = &q.items[@intCast(usize, sl)];
    if (t.state != STATE_FAILED) return false;
    t.state = STATE_QUEUED;
    t.done = 0;
    t.policy = POLICY_NONE;
    t.awaiting_conflict = false;
    t.cancelled = false;
    t.reason_len = 0;
    t.detail_len = 0;
    return true;
}

pub fn abortAll(q: *Queue, now_ms: u32) u32 {
    _ = now_ms;
    var n: u32 = 0;
    var i: usize = 0;
    while (i < @intCast(usize, q.count)) : (i += 1) {
        const t = &q.items[i];
        if (t.state == STATE_ACTIVE or t.state == STATE_QUEUED) {
            t.cancelled = true;
            t.awaiting_conflict = false;
            t.state = STATE_DONE;
            t.done = 0;
            setDetail(t, "aborted");
            n += 1;
        }
    }
    q.apply_all = false;
    q.apply_all_policy = POLICY_NONE;
    q.apply_all_batch = 0;
    return n;
}

pub fn applyAllFor(q: *const Queue, batch: u32) u8 {
    if (!q.apply_all) return POLICY_NONE;
    if (q.apply_all_batch != batch) return POLICY_NONE;
    return q.apply_all_policy;
}

pub fn recordBytes(q: *Queue, now_ms: u32, delta: u64) void {
    q.total_bytes += delta;
    if (q.sample_count < @intCast(u8, SAMPLE_CAP)) {
        const idx: usize = @intCast(usize, q.sample_count);
        q.sample_ms[idx] = now_ms;
        q.sample_bytes[idx] = q.total_bytes;
        q.sample_count += 1;
        q.sample_head = @intCast(u8, (idx + 1) % SAMPLE_CAP);
    } else {
        const idx: usize = @intCast(usize, q.sample_head);
        q.sample_ms[idx] = now_ms;
        q.sample_bytes[idx] = q.total_bytes;
        q.sample_head = @intCast(u8, (idx + 1) % SAMPLE_CAP);
    }
}

pub fn rateBps(q: *const Queue, now_ms: u32) u32 {
    if (q.sample_count == 0) return 0;
    var have_old = false;
    var old_age: u32 = 0;
    var old_ms: u32 = 0;
    var old_bytes: u64 = 0;
    var have_new = false;
    var new_age: u32 = 0;
    var new_ms: u32 = 0;
    var new_bytes: u64 = 0;
    var i: usize = 0;
    while (i < @intCast(usize, q.sample_count)) : (i += 1) {
        const sm = q.sample_ms[i];
        const age = if (now_ms >= sm) now_ms - sm else 0;
        if (age > RATE_WINDOW_MS) continue;
        if (!have_old or age > old_age) {
            have_old = true;
            old_age = age;
            old_ms = sm;
            old_bytes = q.sample_bytes[i];
        }
        if (!have_new or age < new_age) {
            have_new = true;
            new_age = age;
            new_ms = sm;
            new_bytes = q.sample_bytes[i];
        }
    }
    if (!have_old or !have_new) return 0;
    if (new_ms <= old_ms or new_bytes < old_bytes) return 0;
    const dt: u64 = @intCast(u64, new_ms - old_ms);
    const db: u64 = new_bytes - old_bytes;
    const bps = (db * 1000) / dt;
    if (bps > 4294967295) return 4294967295;
    return @intCast(u32, bps);
}

fn appendBytes(out: []u8, pos: *usize, s: []const u8) bool {
    if (pos.* + s.len > out.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) out[pos.* + i] = s[i];
    pos.* += s.len;
    return true;
}

fn appendU32(out: []u8, pos: *usize, v_in: u32) bool {
    var tmp: [12]u8 = undefined;
    var n: usize = 0;
    var v = v_in;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (v > 0) : (v = v / 10) {
            tmp[n] = @intCast(u8, 48 + (v % 10));
            n += 1;
        }
    }
    if (pos.* + n > out.len) return false;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        out[pos.* + i] = tmp[n - 1 - i];
    }
    pos.* += n;
    return true;
}

// Conflict rename target: name~N.ext (extension includes the dot when present).
// A leading dot is treated as part of the stem, not an extension separator.
pub fn renameCandidate(name: []const u8, n_in: u32, out: []u8) ?usize {
    if (name.len == 0 or name.len > NAME_CAP) return null;
    var dot: usize = name.len;
    var i: usize = name.len;
    while (i > 0) {
        i -= 1;
        if (name[i] == '.') {
            if (i > 0) dot = i;
            break;
        }
    }
    const stem = name[0..dot];
    const ext = name[dot..];
    var pos: usize = 0;
    if (!appendBytes(out, &pos, stem)) return null;
    if (!appendBytes(out, &pos, "~")) return null;
    if (!appendU32(out, &pos, n_in)) return null;
    if (!appendBytes(out, &pos, ext)) return null;
    return pos;
}

pub fn errorName(e: std_dav.DavError) []const u8 {
    if (e == error.OutOfMemory) return "OutOfMemory";
    if (e == error.HttpFailed) return "HttpFailed";
    if (e == error.BadResponse) return "BadResponse";
    if (e == error.RedirectDenied) return "RedirectDenied";
    if (e == error.TooManyEntries) return "TooManyEntries";
    if (e == error.EntryTooLarge) return "EntryTooLarge";
    if (e == error.InvalidPath) return "InvalidPath";
    if (e == error.Conflict) return "Conflict";
    if (e == error.AuthRequired) return "AuthRequired";
    return "BadResponse";
}
