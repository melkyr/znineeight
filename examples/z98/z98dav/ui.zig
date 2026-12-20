// ui.zig — z98dav 100x40 dual-pane commander state, widgets, and rendering.
//
// App-only module over the frozen std_ui contract. Every visible cell is
// painted by std_ui widgets into the semantic Cell buffer (no gfxDumpGrid).
// Background widgets: row0 connection roots, two 49-col table panes with
// headers, row32 attention/separator, 5-row virtual queue, exact row38 status
// and row39 hint. Modals: F1 key map, Connect, Conflict, prompt (mkdir/rename/
// root), and destructive Delete/Quit confirm.

const std_ui = @import("std_ui.zig");
const std_ui_keys = @import("std_ui_keys.zig");
const std_arena = @import("std_arena.zig");
const std_http = @import("std_http.zig");
const std_time = @import("std_time.zig");
const queue = @import("queue.zig");
const ui_app = @import("../common/ui_app.zig");

pub const COLS: u32 = 100;
pub const ROWS: u32 = 40;
pub const MAX_LIST: usize = 1008;
pub const NAME_MAX: usize = 40;
pub const DATE_MAX: usize = 8;
pub const URL_CAP: usize = 256;
pub const PATH_CAP: usize = 256;
pub const AUTH_CAP: usize = 512;
pub const HOST_CAP: usize = 64;
pub const MODAL_LINE_CAP: usize = 220;

pub const HINT_TEXT: []const u8 = "[Tab] pane [F5] copy [F6] move [F7] mkdir [F8] del [F9] connect [F10] quit";

pub const MODAL_NONE: u8 = 0;
pub const MODAL_HELP: u8 = 1;
pub const MODAL_CONNECT: u8 = 2;
pub const MODAL_CONFLICT: u8 = 3;
pub const MODAL_PROMPT: u8 = 4;
pub const MODAL_CONFIRM: u8 = 5;

pub const PROMPT_MKDIR: u8 = 1;
pub const PROMPT_RENAME: u8 = 2;
pub const PROMPT_LOCAL_ROOT: u8 = 3;
pub const PROMPT_REMOTE_ROOT: u8 = 4;

pub const CONFIRM_DELETE: u8 = 1;
pub const CONFIRM_QUIT: u8 = 2;

// Pane entry flags.
pub const PF_DIR: u8 = 1;
pub const PF_MARKED: u8 = 2;
pub const PF_PARENT: u8 = 4;
pub const PF_PLACEHOLDER: u8 = 8;
pub const PF_ERROR: u8 = 16;

// Widget ids.
pub const W_BAR_L: u16 = 1;
pub const W_BAR_R: u16 = 2;
pub const W_PANE_L: u16 = 3;
pub const W_PANE_R: u16 = 4;
pub const W_SEP: u16 = 5;
pub const W_QUEUE: u16 = 6;
pub const W_STATUS: u16 = 7;
pub const W_HINT: u16 = 8;

pub const W_HELP: u16 = 20;
pub const W_HELP_TITLE: u16 = 21;
pub const W_HELP_KEYS1: u16 = 22;
pub const W_HELP_KEYS2: u16 = 23;
pub const W_HELP_KEYS3: u16 = 24;
pub const W_HELP_KEYS4: u16 = 25;
pub const W_HELP_MODAL1: u16 = 26;
pub const W_HELP_MODAL2: u16 = 27;
pub const W_HELP_LEG1: u16 = 28;
pub const W_HELP_LEG2: u16 = 29;
pub const W_HELP_CLOSE: u16 = 30;

pub const W_CONN: u16 = 31;
pub const W_CONN_TITLE: u16 = 32;
pub const W_CONN_LBL_URL: u16 = 33;
pub const W_CONN_URL: u16 = 34;
pub const W_CONN_LBL_USER: u16 = 35;
pub const W_CONN_USER: u16 = 36;
pub const W_CONN_LBL_PASS: u16 = 37;
pub const W_CONN_PASS: u16 = 38;
pub const W_CONN_LINE: u16 = 39;
pub const W_CONN_REMEMBER: u16 = 40;
pub const W_CONN_OK: u16 = 41;
pub const W_CONN_DISCONNECT: u16 = 42;
pub const W_CONN_CANCEL: u16 = 43;

pub const W_CONFLICT: u16 = 50;
pub const W_CONFLICT_TITLE: u16 = 51;
pub const W_CONFLICT_LINE1: u16 = 52;
pub const W_CONFLICT_LINE2: u16 = 53;
pub const W_CONFLICT_OVERWRITE: u16 = 54;
pub const W_CONFLICT_SKIP: u16 = 55;
pub const W_CONFLICT_RENAME: u16 = 56;
pub const W_CONFLICT_CANCEL: u16 = 57;
pub const W_CONFLICT_APPLYALL: u16 = 58;

pub const W_PROMPT: u16 = 60;
pub const W_PROMPT_TITLE: u16 = 61;
pub const W_PROMPT_LABEL: u16 = 62;
pub const W_PROMPT_INPUT: u16 = 63;
pub const W_PROMPT_OK: u16 = 64;
pub const W_PROMPT_CANCEL: u16 = 65;

pub const W_CONFIRM: u16 = 70;
pub const W_CONFIRM_TITLE: u16 = 71;
pub const W_CONFIRM_MSG: u16 = 72;
pub const W_CONFIRM_OK: u16 = 73;
pub const W_CONFIRM_CANCEL: u16 = 74;

pub const DISPLAY_POOL_CAP: usize = 19456;
pub const HREF_POOL_CAP: usize = 24576;

pub const PaneList = struct {
    table: std_ui.TableModel,
    sizes: [MAX_LIST]u64,
    date_code: [MAX_LIST]u16,
    name_off: [MAX_LIST]u16,
    name_len: [MAX_LIST]u8,
    href_off: [MAX_LIST]u16,
    href_len: [MAX_LIST]u8,
    local_off: [MAX_LIST]u16,
    local_len: [MAX_LIST]u8,
    flags: [MAX_LIST]u8,
    count: u16,
    display_used: u16,
    href_used: u16,
    display_pool: [DISPLAY_POOL_CAP]u8,
    href_pool: [HREF_POOL_CAP]u8,
};

pub const State = struct {
    ui: std_ui.Ui,
    arena: *std_arena.Arena,
    factory: *std_http.TransportFactory,
    active_pane: u8,
    connected: bool,
    base_url: [URL_CAP]u8,
    base_url_len: u16,
    auth_buf: [AUTH_CAP]u8,
    auth_len: u16,
    remote_path: [PATH_CAP]u8,
    remote_path_len: u16,
    remote_host: [HOST_CAP]u8,
    remote_host_len: u8,
    local_root: [PATH_CAP]u8,
    local_root_len: u16,
    left: PaneList,
    right: PaneList,
    queue: queue.Queue,
    queue_expanded: bool,
    modal: u8,
    help: ui_app.HelpState,

    esc_stack: ui_app.EscStack,
    confirm: ui_app.ConfirmState,
    confirm_kind: u8,
    prompt_kind: u8,
    saved_focus: u16,
    conflict_xfer_id: u32,
    resume_conflict_id: u32,
    conflict_choice: u8,
    conflict_apply_all: bool,
    remember: bool,
    enter_download_id: u32,
    pass_buf: [128]u8,
    pass_len: u16,
    edit_url_buf: [URL_CAP]u8,
    edit_user_buf: [128]u8,
    edit_prompt_buf: [PATH_CAP]u8,
    modal_line1_buf: [MODAL_LINE_CAP]u8,
    modal_line1_len: u16,
    modal_line2_buf: [MODAL_LINE_CAP]u8,
    modal_line2_len: u16,
    confirm_msg_buf: [ui_app.CONFIRM_TEXT_MAX]u8,
    notice_buf: [ui_app.ATTENTION_MAX]u8,
    notice_is_error: bool,
    status_buf: [192]u8,
    status_len: u16,
    theme_ctx: *void,
    theme_cycle_fn: fn (*void) bool,
    clock_ctx: *void,
    clock_fn: fn (*void) u32,
    progress_ctx: *void,
    progress_hook: fn (*void) void,
    now_ms: u32,
    quit_requested: bool,
    cred_path: [PATH_CAP]u8,
    cred_path_len: u16,
    item_queue: std_ui.ItemSource,
    item_status: std_ui.ItemSource,
    item_hint: std_ui.ItemSource,
    item_bar_l: std_ui.ItemSource,
    item_bar_r: std_ui.ItemSource,
    item_pass: std_ui.ItemSource,
};

fn noopEvent(ctx: *void, id: u16, ev: *const std_ui.UiEvent) bool {
    _ = ctx;
    _ = id;
    _ = ev;
    return false;
}

fn noopProgress(ctx: *void) void {
    _ = ctx;
}

fn noopThemeCycle(ctx: *void) bool {
    _ = ctx;
    return false;
}

fn defaultClock(ctx: *void) u32 {
    _ = ctx;
    return std_time.ticksMs();
}

pub fn copyBytes(dst: []u8, src: []const u8) usize {
    var n = src.len;
    if (n > dst.len) n = dst.len;
    var i: usize = 0;
    while (i < n) : (i += 1) dst[i] = src[i];
    return n;
}

pub fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn lowerByte(c: u8) u8 {
    if (c >= 'A' and c <= 'Z') return c + 32;
    return c;
}

pub fn eqNoCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (lowerByte(a[i]) != lowerByte(b[i])) return false;
    }
    return true;
}

pub fn paneName(p: *const PaneList, i: usize) []const u8 {
    const off: usize = @intCast(usize, p.name_off[i]);
    const ln: usize = @intCast(usize, p.name_len[i]);
    return p.display_pool[off .. off + ln];
}

pub fn paneHref(p: *const PaneList, i: usize) []const u8 {
    if (i >= @intCast(usize, p.count)) return "";
    const off: usize = @intCast(usize, p.href_off[i]);
    const ln: usize = @intCast(usize, p.href_len[i]);
    return p.href_pool[off .. off + ln];
}

pub fn paneLocalName(p: *const PaneList, i: usize) []const u8 {
    if (i >= @intCast(usize, p.count)) return "";
    if (p.local_len[i] == 0) return paneName(p, i);
    const off: usize = @intCast(usize, p.local_off[i]);
    const ln: usize = @intCast(usize, p.local_len[i]);
    return p.display_pool[off .. off + ln];
}

pub fn paneDateCode(p: *const PaneList, i: usize) u16 {
    if (i >= @intCast(usize, p.count)) return 0;
    return p.date_code[i];
}

pub fn paneClear(p: *PaneList) void {
    p.count = 0;
    p.display_used = 0;
    p.href_used = 0;
    p.table.selected = 0;
    p.table.top_row = 0;
}

fn paneAddFull(p: *PaneList, name: []const u8, href: []const u8, local: []const u8, date_code: u16, size: u64, flags: u8) bool {
    if (p.count >= @intCast(u16, MAX_LIST)) return false;
    if (name.len > 255 or href.len > 255 or local.len > 255) return false;
    const du: usize = @intCast(usize, p.display_used);
    const hu: usize = @intCast(usize, p.href_used);
    if (du + name.len + local.len > DISPLAY_POOL_CAP) return false;
    if (hu + href.len > HREF_POOL_CAP) return false;
    const idx: usize = @intCast(usize, p.count);
    p.name_off[idx] = @intCast(u16, du);
    p.name_len[idx] = @intCast(u8, copyBytes(p.display_pool[du .. du + name.len], name));
    p.local_off[idx] = @intCast(u16, du + name.len);
    p.local_len[idx] = @intCast(u8, copyBytes(p.display_pool[du + name.len .. du + name.len + local.len], local));
    p.display_used = @intCast(u16, du + name.len + local.len);
    p.href_off[idx] = @intCast(u16, hu);
    p.href_len[idx] = @intCast(u8, copyBytes(p.href_pool[hu .. hu + href.len], href));
    p.href_used = @intCast(u16, hu + href.len);
    p.date_code[idx] = date_code;
    p.sizes[idx] = size;
    p.flags[idx] = flags;
    p.count += 1;
    return true;
}

pub fn paneAdd(p: *PaneList, name: []const u8, date_code: u16, size: u64, flags: u8) bool {
    return paneAddFull(p, name, "", "", date_code, size, flags);
}

pub fn paneAddRemote(p: *PaneList, name: []const u8, href: []const u8, local: []const u8, date_code: u16, size: u64, flags: u8) bool {
    return paneAddFull(p, name, href, local, date_code, size, flags);
}

pub fn paneAddParent(p: *PaneList) void {
    _ = paneAdd(p, "..", 0, 0, PF_DIR | PF_PARENT);
}

pub fn paneAddPlaceholder(p: *PaneList, msg: []const u8, is_error: bool) void {
    var fl: u8 = PF_PLACEHOLDER;
    if (is_error) fl |= PF_ERROR;
    _ = paneAdd(p, msg, 0, 0, fl);
}

pub fn paneFind(p: *const PaneList, name: []const u8) ?u16 {
    var i: usize = 0;
    while (i < @intCast(usize, p.count)) : (i += 1) {
        const fl = p.flags[i];
        if ((fl & (PF_PLACEHOLDER | PF_PARENT)) != 0) continue;
        if (eqNoCase(paneName(p, i), name)) return @intCast(u16, i);
    }
    return null;
}

pub fn paneFindHref(p: *const PaneList, href: []const u8) ?u16 {
    if (href.len == 0) return null;
    var i: usize = 0;
    while (i < @intCast(usize, p.count)) : (i += 1) {
        const fl = p.flags[i];
        if ((fl & (PF_PLACEHOLDER | PF_PARENT)) != 0) continue;
        const h = paneHref(p, i);
        if (h.len == 0) continue;
        if (eqNoCase(h, href)) return @intCast(u16, i);
    }
    return null;
}

pub fn paneRemoveAt(p: *PaneList, idx: usize) void {
    if (idx >= @intCast(usize, p.count)) return;
    var i = idx;
    while (i + 1 < @intCast(usize, p.count)) : (i += 1) {
        p.name_off[i] = p.name_off[i + 1];
        p.name_len[i] = p.name_len[i + 1];
        p.href_off[i] = p.href_off[i + 1];
        p.href_len[i] = p.href_len[i + 1];
        p.local_off[i] = p.local_off[i + 1];
        p.local_len[i] = p.local_len[i + 1];
        p.date_code[i] = p.date_code[i + 1];
        p.sizes[i] = p.sizes[i + 1];
        p.flags[i] = p.flags[i + 1];
    }
    p.count -= 1;
    if (p.table.selected >= @intCast(u32, p.count) and p.count > 0) {
        p.table.selected = @intCast(u32, p.count - 1);
    }
    if (p.table.selected >= @intCast(u32, p.count)) p.table.selected = 0;
}

fn paneAllocStrings(p: *PaneList, idx: usize, name: []const u8, href: []const u8, local: []const u8) bool {
    if (name.len > 255 or href.len > 255 or local.len > 255) return false;
    const du: usize = @intCast(usize, p.display_used);
    const hu: usize = @intCast(usize, p.href_used);
    if (du + name.len + local.len > DISPLAY_POOL_CAP) return false;
    if (hu + href.len > HREF_POOL_CAP) return false;
    p.name_off[idx] = @intCast(u16, du);
    p.name_len[idx] = @intCast(u8, copyBytes(p.display_pool[du .. du + name.len], name));
    p.local_off[idx] = @intCast(u16, du + name.len);
    p.local_len[idx] = @intCast(u8, copyBytes(p.display_pool[du + name.len .. du + name.len + local.len], local));
    p.display_used = @intCast(u16, du + name.len + local.len);
    p.href_off[idx] = @intCast(u16, hu);
    p.href_len[idx] = @intCast(u8, copyBytes(p.href_pool[hu .. hu + href.len], href));
    p.href_used = @intCast(u16, hu + href.len);
    return true;
}

pub fn paneUpsertRemote(p: *PaneList, name: []const u8, href: []const u8, local: []const u8, date_code: u16, size: u64, flags: u8) void {
    var found: i32 = -1;
    if (paneFindHref(p, href)) |hidx| {
        found = @intCast(i32, hidx);
    } else if (paneFind(p, name)) |nidx| {
        found = @intCast(i32, nidx);
    }
    if (found >= 0) {
        const i: usize = @intCast(usize, found);
        _ = paneAllocStrings(p, i, name, href, local);
        p.date_code[i] = date_code;
        p.sizes[i] = size;
        p.flags[i] = (p.flags[i] & PF_MARKED) | flags;
        return;
    }
    if (p.count > 0) {
        const last: usize = @intCast(usize, p.count - 1);
        if ((p.flags[last] & PF_PLACEHOLDER) != 0) {
            const t_name_off = p.name_off[last];
            const t_name_len = p.name_len[last];
            const t_href_off = p.href_off[last];
            const t_href_len = p.href_len[last];
            const t_local_off = p.local_off[last];
            const t_local_len = p.local_len[last];
            const t_date = p.date_code[last];
            const t_size = p.sizes[last];
            const t_flags = p.flags[last];
            p.count -= 1;
            if (!paneAddFull(p, name, href, local, date_code, size, flags)) {
                const li: usize = @intCast(usize, p.count);
                p.name_off[li] = t_name_off;
                p.name_len[li] = t_name_len;
                p.href_off[li] = t_href_off;
                p.href_len[li] = t_href_len;
                p.local_off[li] = t_local_off;
                p.local_len[li] = t_local_len;
                p.date_code[li] = t_date;
                p.sizes[li] = t_size;
                p.flags[li] = t_flags;
                p.count += 1;
                return;
            }
            if (p.count < @intCast(u16, MAX_LIST)) {
                const pi: usize = @intCast(usize, p.count);
                p.name_off[pi] = t_name_off;
                p.name_len[pi] = t_name_len;
                p.href_off[pi] = t_href_off;
                p.href_len[pi] = t_href_len;
                p.local_off[pi] = t_local_off;
                p.local_len[pi] = t_local_len;
                p.date_code[pi] = t_date;
                p.sizes[pi] = t_size;
                p.flags[pi] = t_flags;
                p.count += 1;
            }
            return;
        }
    }
    _ = paneAddFull(p, name, href, local, date_code, size, flags);
}

pub fn paneCountMarked(p: *const PaneList) u32 {
    var n: u32 = 0;
    var i: usize = 0;
    while (i < @intCast(usize, p.count)) : (i += 1) {
        if ((p.flags[i] & PF_MARKED) != 0) n += 1;
    }
    return n;
}

pub fn paneClearMarks(p: *PaneList) void {
    var i: usize = 0;
    while (i < @intCast(usize, p.count)) : (i += 1) {
        if ((p.flags[i] & PF_MARKED) != 0) {
            p.flags[i] = p.flags[i] - PF_MARKED;
        }
    }
}

pub fn paneToggleMark(p: *PaneList, idx: usize) void {
    if (idx >= @intCast(usize, p.count)) return;
    const fl = p.flags[idx];
    if ((fl & (PF_PARENT | PF_PLACEHOLDER)) != 0) return;
    if ((fl & PF_MARKED) != 0) p.flags[idx] = fl - PF_MARKED else p.flags[idx] = fl | PF_MARKED;
}

pub fn paneIsDir(p: *const PaneList, idx: usize) bool {
    if (idx >= @intCast(usize, p.count)) return false;
    return (p.flags[idx] & PF_DIR) != 0;
}

pub fn paneIsParent(p: *const PaneList, idx: usize) bool {
    if (idx >= @intCast(usize, p.count)) return false;
    return (p.flags[idx] & PF_PARENT) != 0;
}

pub fn paneIsPlaceholder(p: *const PaneList, idx: usize) bool {
    if (idx >= @intCast(usize, p.count)) return true;
    return (p.flags[idx] & PF_PLACEHOLDER) != 0;
}

pub fn paneIsReal(p: *const PaneList, idx: usize) bool {
    if (idx >= @intCast(usize, p.count)) return false;
    const fl = p.flags[idx];
    return (fl & (PF_PARENT | PF_PLACEHOLDER)) == 0;
}

pub fn initPane(p: *PaneList, widths: [3]u16) void {
    p.count = 0;
    p.display_used = 0;
    p.href_used = 0;
    var i: usize = 0;
    while (i < MAX_LIST) : (i += 1) {
        p.name_off[i] = 0;
        p.name_len[i] = 0;
        p.href_off[i] = 0;
        p.href_len[i] = 0;
        p.local_off[i] = 0;
        p.local_len[i] = 0;
        p.date_code[i] = 0;
        p.sizes[i] = 0;
        p.flags[i] = 0;
    }
    p.table = std_ui.TableModel{
        .kind = @intCast(u8, @enumToInt(std_ui.WidgetKind.table)),
        .sort_dir = std_ui.TABLE_SORT_NONE,
        .col_count = 3,
        .source = std_ui.ItemSource{ .ctx = @ptrCast(*void, p), .count = paneCountFn, .render = paneRenderFn },
        .widths = undefined,
        .aligns = undefined,
        .sort_col = -1,
        .selected = 0,
        .top_row = 0,
        .headers = undefined,
    };
    var k: usize = 0;
    while (k < 8) : (k += 1) {
        p.table.widths[k] = 0;
        p.table.aligns[k] = 0;
        p.table.headers[k] = "";
    }
    p.table.widths[0] = widths[0];
    p.table.widths[1] = widths[1];
    p.table.widths[2] = widths[2];
    p.table.aligns[0] = 0;
    p.table.aligns[1] = 0;
    p.table.aligns[2] = 0;
    p.table.headers[0] = "Name";
    p.table.headers[1] = "Size";
    p.table.headers[2] = "Date";
}

pub fn paneVisibleRows(s: *State) usize {
    const id: u16 = if (s.active_pane == 1) W_PANE_R else W_PANE_L;
    if (findWidgetIndex(s, id)) |idx| {
        const h = s.ui.widgets[idx].h;
        if (h <= 1) return 1;
        return @intCast(usize, h - 1);
    }
    return 30;
}

fn putU32(buf: []u8, pos: *usize, v_in: u32) void {
    var tmp: [12]u8 = undefined;
    var n: usize = 0;
    var v = v_in;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (v > 0) : (v /= 10) {
            tmp[n] = @intCast(u8, 48 + (v % 10));
            n += 1;
        }
    }
    var i: usize = 0;
    while (i < n and pos.* < buf.len) : (i += 1) {
        buf[pos.*] = tmp[n - 1 - i];
        pos.* += 1;
    }
}

fn putU64(buf: []u8, pos: *usize, v_in: u64) void {
    var tmp: [24]u8 = undefined;
    var n: usize = 0;
    var v = v_in;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (v > 0) : (v /= 10) {
            tmp[n] = @intCast(u8, 48 + (v % 10));
            n += 1;
        }
    }
    var i: usize = 0;
    while (i < n and pos.* < buf.len) : (i += 1) {
        buf[pos.*] = tmp[n - 1 - i];
        pos.* += 1;
    }
}

fn putStr(buf: []u8, pos: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and pos.* < buf.len) : (i += 1) {
        buf[pos.*] = s[i];
        pos.* += 1;
    }
}

fn twoDigits(v: i32, out: []u8) void {
    var x = v;
    if (x < 0) x = 0;
    if (x > 99) x = 99;
    out[0] = @intCast(u8, 48 + (x / 10));
    out[1] = @intCast(u8, 48 + (x % 10));
}

// Format MM-DD from a Unix timestamp; returns 5 (or 2 for "--").
pub fn dateFromUnix(unix: i64, out: []u8) usize {
    if (out.len < 5) return 0;
    const st = std_time.unixToSystemTime(unix) catch {
        out[0] = '-';
        out[1] = '-';
        return 2;
    };
    twoDigits(st.month, out[0..2]);
    out[2] = '-';
    twoDigits(st.day, out[3..5]);
    return 5;
}

// Format MM-DD from an RFC1123 modified string; returns 5 (or 2 for "--").
pub fn dateFromRfc1123(raw: []const u8, out: []u8) usize {
    if (out.len < 5) return 0;
    const unix = std_time.parseRfc1123HttpDate(raw) orelse {
        out[0] = '-';
        out[1] = '-';
        return 2;
    };
    return dateFromUnix(unix, out);
}

pub fn dateCodeFromUnix(unix: i64) u16 {
    const st = std_time.unixToSystemTime(unix) catch return 0;
    return @intCast(u16, st.month * 100 + st.day);
}

pub fn dateCodeFromRfc1123(raw: []const u8) u16 {
    const unix = std_time.parseRfc1123HttpDate(raw) orelse return 0;
    return dateCodeFromUnix(unix);
}

pub fn formatDateCode(code: u16, out: []u8) usize {
    if (code == 0 or out.len < 5) return 0;
    const m: i32 = @intCast(i32, code / 100);
    const d: i32 = @intCast(i32, code % 100);
    twoDigits(m, out[0..2]);
    out[2] = '-';
    twoDigits(d, out[3..5]);
    return 5;
}

pub fn formatSizeCompact(v: u64, out: []u8) usize {
    var pos: usize = 0;
    if (v >= 1048576) {
        const mb = v / 1048576;
        if (mb < 10) {
            const tenths = (v % 1048576) / 104858; // approx 0.1 MB = 104857.6
            putU64(out, &pos, mb);
            putStr(out, &pos, ".");
            putU32(out, &pos, @intCast(u32, tenths));
        } else {
            putU64(out, &pos, mb);
        }
        putStr(out, &pos, "M");
    } else if (v >= 1024) {
        putU64(out, &pos, v / 1024);
        putStr(out, &pos, "K");
    } else {
        putU64(out, &pos, v);
    }
    return pos;
}

fn formatRate(bps: u32, out: []u8) usize {
    var pos: usize = 0;
    if (bps >= 1048576) {
        putU32(out, &pos, bps / 1048576);
        putStr(out, &pos, " MB/s");
    } else if (bps >= 1024) {
        putU32(out, &pos, bps / 1024);
        putStr(out, &pos, " KB/s");
    } else {
        putU32(out, &pos, bps);
        putStr(out, &pos, " B/s");
    }
    return pos;
}

fn appendU32To(buf: []u8, pos: *usize, v: u32) void {
    putU32(buf, pos, v);
}

pub fn formatStatus(s: *State) void {
    var p: usize = 0;
    const q = &s.queue;
    putU32(s.status_buf[0..], &p, queue.countState(q, queue.STATE_ACTIVE));
    putStr(s.status_buf[0..], &p, " active ");
    if (p + 2 <= s.status_buf.len) {
        s.status_buf[p] = 0xC2;
        s.status_buf[p + 1] = 0xB7;
        p += 2;
    }
    putStr(s.status_buf[0..], &p, " ");
    putU32(s.status_buf[0..], &p, queue.countState(q, queue.STATE_DONE));
    putStr(s.status_buf[0..], &p, " done ");
    if (p + 2 <= s.status_buf.len) {
        s.status_buf[p] = 0xC2;
        s.status_buf[p + 1] = 0xB7;
        p += 2;
    }
    putStr(s.status_buf[0..], &p, " ");
    putU32(s.status_buf[0..], &p, queue.countState(q, queue.STATE_QUEUED));
    putStr(s.status_buf[0..], &p, " queued   ");
    var rbuf: [24]u8 = undefined;
    const rl = formatRate(queue.rateBps(q, s.now_ms), rbuf[0..]);
    putStr(s.status_buf[0..], &p, rbuf[0..rl]);
    putStr(s.status_buf[0..], &p, "   ");
    if (s.connected and s.remote_host_len > 0) {
        putStr(s.status_buf[0..], &p, s.remote_host[0..@intCast(usize, s.remote_host_len)]);
    } else {
        putStr(s.status_buf[0..], &p, "-");
    }
    putStr(s.status_buf[0..], &p, " ");
    if (p + 2 <= s.status_buf.len) {
        s.status_buf[p] = 0xC2;
        s.status_buf[p + 1] = 0xB7;
        p += 2;
    }
    putStr(s.status_buf[0..], &p, " ");
    if (s.connected) putStr(s.status_buf[0..], &p, "connected") else putStr(s.status_buf[0..], &p, "disconnected");
    s.status_len = @intCast(u16, p);
}

pub fn statusText(s: *State) []const u8 {
    formatStatus(s);
    return s.status_buf[0..@intCast(usize, s.status_len)];
}

fn cellAt(cells: []std_ui.Cell, idx: usize) *std_ui.Cell {
    return &cells[idx];
}

fn fillCells(cells: []std_ui.Cell, fg: u8, bg: u8) void {
    var i: usize = 0;
    while (i < cells.len) : (i += 1) {
        cells[i] = std_ui.Cell{ .ch = ' ', .fg = fg, .bg = bg, .attr = 0 };
    }
}

fn putTextCells(cells: []std_ui.Cell, start: usize, width: usize, text: []const u8, fg: u8, bg: u8) usize {
    var i: usize = 0;
    var col: usize = 0;
    while (i < text.len and col < width and start + col < cells.len) {
        const b = text[i];
        i += 1;
        var ch: u8 = '?';
        if (b < 0x80) {
            if (b >= 32 and b <= 126) {
                ch = b;
            } else if (b == '\t') {
                ch = ' ';
            } else {
                ch = '?';
            }
        } else if (b == 0xC2 and i < text.len and text[i] == 0xB7) {
            i += 1;
            ch = 0xB7;
        } else {
            // Keep advancing over UTF-8 continuation bytes.
            while (i < text.len and (text[i] & 0xC0) == 0x80) : (i += 1) {}
            ch = '?';
        }
        cells[start + col] = std_ui.Cell{ .ch = ch, .fg = fg, .bg = bg, .attr = 0 };
        col += 1;
    }
    return col;
}

fn rightText(cells: []std_ui.Cell, start: usize, width: usize, text: []const u8, fg: u8, bg: u8) void {
    var tw: usize = 0;
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        if (text[i] == 0xC2 and i + 1 < text.len and text[i + 1] == 0xB7) {
            tw += 1;
            i += 1;
        } else if ((text[i] & 0xC0) != 0x80) {
            tw += 1;
        }
    }
    var sx = start;
    if (tw < width) sx = start + (width - tw);
    _ = putTextCells(cells, sx, width, text, fg, bg);
}

fn emitRowText(cells: []std_ui.Cell, text: []const u8, fg: u8, bg: u8) u32 {
    fillCells(cells, fg, bg);
    _ = putTextCells(cells, 0, cells.len, text, fg, bg);
    return @intCast(u32, cells.len);
}

fn paneCountFn(ctx: *void) u32 {
    const p: *PaneList = @ptrCast(*PaneList, ctx);
    return @intCast(u32, p.count);
}

fn paneRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    const p: *PaneList = @ptrCast(*PaneList, ctx);
    if (p.count == 0) return 0;
    const idx: usize = @intCast(usize, row);
    if (idx >= @intCast(usize, p.count)) return 0;
    const token_text: u8 = @enumToInt(std_ui.ThemeToken.text);
    const token_muted: u8 = @enumToInt(std_ui.ThemeToken.muted);
    const token_panel: u8 = @enumToInt(std_ui.ThemeToken.panel);
    const token_accent3: u8 = @enumToInt(std_ui.ThemeToken.accent3);
    const token_attention: u8 = @enumToInt(std_ui.ThemeToken.attention);
    const fl = p.flags[idx];
    var fg = token_text;
    if ((fl & PF_ERROR) != 0) fg = token_attention else if ((fl & (PF_PLACEHOLDER | PF_PARENT)) != 0) fg = token_muted else if ((fl & PF_DIR) != 0) fg = token_accent3;
    fillCells(cells, fg, token_panel);
    const name = paneName(p, idx);
    if ((fl & PF_PLACEHOLDER) != 0) {
        _ = putTextCells(cells, 0, cells.len, name, fg, token_panel);
        return @intCast(u32, cells.len);
    }
    const selected = @intCast(usize, p.table.selected) == idx;
    if (selected and cells.len > 0) cells[0] = std_ui.Cell{ .ch = '>', .fg = fg, .bg = token_panel, .attr = 0 };
    if ((fl & PF_MARKED) != 0 and cells.len > 1) cells[1] = std_ui.Cell{ .ch = '*', .fg = token_attention, .bg = token_panel, .attr = 0 };
    _ = putTextCells(cells, 2, 28, name, fg, token_panel);
    var sbuf: [20]u8 = undefined;
    var sl: usize = 0;
    if ((fl & (PF_DIR | PF_PARENT)) != 0) {
        sbuf[0] = '-';
        sl = 1;
    } else {
        sl = formatSizeCompact(p.sizes[idx], sbuf[0..]);
    }
    rightText(cells, 30, 9, sbuf[0..sl], fg, token_panel);
    var dbuf: [8]u8 = undefined;
    const dl = formatDateCode(p.date_code[idx], dbuf[0..]);
    if (dl > 0 and cells.len > 40) {
        _ = putTextCells(cells, 40, 9, dbuf[0..dl], token_muted, token_panel);
    }
    return @intCast(u32, cells.len);
}

fn queueCountFn(ctx: *void) u32 {
    const s: *State = @ptrCast(*State, ctx);
    return @intCast(u32, s.queue.count);
}

fn queueRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    const s: *State = @ptrCast(*State, ctx);
    const qslot = queue.displaySlot(&s.queue, @intCast(u16, row));
    if (qslot < 0) return 0;
    const t = &s.queue.items[@intCast(usize, qslot)];
    const token_text: u8 = @enumToInt(std_ui.ThemeToken.text);
    const token_panel: u8 = @enumToInt(std_ui.ThemeToken.panel);
    const token_alt: u8 = @enumToInt(std_ui.ThemeToken.alt);
    const token_accent2: u8 = @enumToInt(std_ui.ThemeToken.accent2);
    const token_attention: u8 = @enumToInt(std_ui.ThemeToken.attention);
    const token_ok: u8 = @enumToInt(std_ui.ThemeToken.ok);
    const token_muted: u8 = @enumToInt(std_ui.ThemeToken.muted);
    const token_select: u8 = @enumToInt(std_ui.ThemeToken.select);
    const token_surface: u8 = @enumToInt(std_ui.ThemeToken.surface);
    var fg = token_text;
    var bg = token_panel;
    if (t.state == queue.STATE_ACTIVE) {
        fg = token_accent2;
        bg = token_alt;
    } else if (t.state == queue.STATE_FAILED) {
        fg = token_attention;
    } else if (t.state == queue.STATE_DONE) {
        fg = token_ok;
    } else {
        fg = token_text;
    }
    fillCells(cells, fg, bg);
    var glyph: u8 = '+';
    if (t.state == queue.STATE_ACTIVE or t.state == queue.STATE_QUEUED) {
        if (t.dir == queue.DIR_UP) glyph = '^' else glyph = 'v';
    } else if (t.state == queue.STATE_FAILED) {
        glyph = '!';
    }
    if (cells.len > 0) cells[0] = std_ui.Cell{ .ch = glyph, .fg = fg, .bg = bg, .attr = 0 };
    const sname = queue.srcName(t);
    const dname = queue.dstName(t);
    var name_col: usize = 2;
    if (t.state == queue.STATE_DONE and queue.detailText(t).len > 0) {
        // still show source name, detail later
    }
    _ = putTextCells(cells, name_col, 26, sname, fg, bg);
    name_col += 26;
    if (!eqBytes(sname, dname)) {
        _ = putTextCells(cells, name_col, 2, "->", token_muted, bg);
        _ = putTextCells(cells, name_col + 3, 28, dname, fg, bg);
        name_col += 3 + 28;
    } else {
        name_col += 2;
    }
    if (name_col < 30) name_col = 30;
    if (t.state == queue.STATE_QUEUED) {
        _ = putTextCells(cells, name_col, 20, "queued", token_muted, bg);
    } else if (t.state == queue.STATE_FAILED) {
        _ = putTextCells(cells, name_col, 8, "FAILED ", token_attention, bg);
        _ = putTextCells(cells, name_col + 7, cells.len, queue.reasonText(t), token_attention, bg);
        if (queue.detailText(t).len > 0 and name_col + 7 + queue.reasonText(t).len + 2 < cells.len) {
            _ = putTextCells(cells, name_col + 7 + queue.reasonText(t).len + 1, cells.len, queue.detailText(t), token_attention, bg);
        }
    } else if (t.state == queue.STATE_DONE) {
        const det = queue.detailText(t);
        if (det.len > 0) {
            _ = putTextCells(cells, name_col, cells.len, det, token_muted, bg);
        } else {
            _ = putTextCells(cells, name_col, 20, "done", token_ok, bg);
        }
    } else {
        if (t.awaiting_conflict) {
            _ = putTextCells(cells, name_col, 30, "waiting conflict", token_attention, bg);
        } else {
            var pct: u32 = 0;
            if (t.size > 0) {
                var done = t.done;
                if (done > t.size) done = t.size;
                pct = @intCast(u32, (done * 100) / t.size);
            }
            var bar_w: usize = 12;
            if (name_col + bar_w + 30 > cells.len) bar_w = 4;
            var filled: usize = @intCast(usize, (pct * @intCast(u32, bar_w)) / 100);
            if (filled > bar_w) filled = bar_w;
            var bi: usize = 0;
            while (bi < bar_w) : (bi += 1) {
                const ch: u8 = if (bi < filled) '#' else '-';
                const cf: u8 = if (bi < filled) token_surface else token_muted;
                const cb: u8 = if (bi < filled) token_select else bg;
                if (name_col + bi < cells.len) cells[name_col + bi] = std_ui.Cell{ .ch = ch, .fg = cf, .bg = cb, .attr = 0 };
            }
            var pos = name_col + bar_w + 1;
            var pbuf: [24]u8 = undefined;
            var pn: usize = 0;
            putU32(pbuf[0..], &pn, pct);
            putStr(pbuf[0..], &pn, "% ");
            var db: [20]u8 = undefined;
            const dl = formatSizeCompact(t.done, db[0..]);
            putStr(pbuf[0..], &pn, db[0..dl]);
            putStr(pbuf[0..], &pn, "/");
            const tl = formatSizeCompact(t.size, db[0..]);
            putStr(pbuf[0..], &pn, db[0..tl]);
            _ = putTextCells(cells, pos, cells.len - pos, pbuf[0..pn], fg, bg);
            pos += pn;
            _ = pos;
        }
    }
    return @intCast(u32, cells.len);
}

fn passRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    _ = row;
    const s: *State = @ptrCast(*State, ctx);
    const token_text: u8 = @enumToInt(std_ui.ThemeToken.text);
    const token_field: u8 = @enumToInt(std_ui.ThemeToken.field);
    fillCells(cells, token_text, token_field);
    const n: usize = @intCast(usize, s.pass_len);
    var i: usize = 0;
    while (i < n and i < cells.len) : (i += 1) {
        cells[i] = std_ui.Cell{ .ch = '*', .fg = token_text, .bg = token_field, .attr = 0 };
    }
    return @intCast(u32, cells.len);
}

fn oneCountFn(ctx: *void) u32 {
    _ = ctx;
    return 1;
}

fn statusRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    _ = row;
    const s: *State = @ptrCast(*State, ctx);
    formatStatus(s);
    const fg: u8 = @enumToInt(std_ui.ThemeToken.text);
    const bg: u8 = @enumToInt(std_ui.ThemeToken.panel);
    return emitRowText(cells, s.status_buf[0..@intCast(usize, s.status_len)], fg, bg);
}

fn hintRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    _ = ctx;
    _ = row;
    const fg: u8 = @enumToInt(std_ui.ThemeToken.muted);
    const bg: u8 = @enumToInt(std_ui.ThemeToken.panel);
    return emitRowText(cells, HINT_TEXT, fg, bg);
}

fn barLeftRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    _ = row;
    const s: *State = @ptrCast(*State, ctx);
    const token_surface: u8 = @enumToInt(std_ui.ThemeToken.surface);
    const token_accent2: u8 = @enumToInt(std_ui.ThemeToken.accent2);
    const token_text: u8 = @enumToInt(std_ui.ThemeToken.text);
    const token_muted: u8 = @enumToInt(std_ui.ThemeToken.muted);
    const token_panel: u8 = @enumToInt(std_ui.ThemeToken.panel);
    const active = s.active_pane == 0;
    const fg: u8 = if (active) token_surface else token_muted;
    const bg: u8 = if (active) token_accent2 else token_panel;
    fillCells(cells, fg, bg);
    const root = s.local_root[0..@intCast(usize, s.local_root_len)];
    const text: []const u8 = if (root.len > 0) root else "(local)";
    _ = putTextCells(cells, 0, cells.len, text, fg, bg);
    _ = token_text;
    return @intCast(u32, cells.len);
}

fn barRightRenderFn(ctx: *void, row: u32, cells: []std_ui.Cell) u32 {
    _ = row;
    const s: *State = @ptrCast(*State, ctx);
    const token_surface: u8 = @enumToInt(std_ui.ThemeToken.surface);
    const token_accent2: u8 = @enumToInt(std_ui.ThemeToken.accent2);
    const token_text: u8 = @enumToInt(std_ui.ThemeToken.text);
    const token_muted: u8 = @enumToInt(std_ui.ThemeToken.muted);
    const token_panel: u8 = @enumToInt(std_ui.ThemeToken.panel);
    const active = s.active_pane == 1;
    const fg: u8 = if (active) token_surface else token_muted;
    const bg: u8 = if (active) token_accent2 else token_panel;
    fillCells(cells, fg, bg);
    const url = s.base_url[0..@intCast(usize, s.base_url_len)];
    const text: []const u8 = if (s.connected and url.len > 0) url else "(disconnected)";
    _ = putTextCells(cells, 0, cells.len, text, fg, bg);
    _ = token_text;
    return @intCast(u32, cells.len);
}

fn mkWidget(
    id: u16,
    parent: u16,
    kind: std_ui.WidgetKind,
    flags: u32,
    text: []const u8,
    edit_buf: []u8,
    items: *const std_ui.ItemSource,
    app_ptr: *void,
) std_ui.Widget {
    const cap = if (kind == .edit) edit_buf.len else 0;
    return std_ui.Widget{
        .id = id,
        .parent = parent,
        .kind = kind,
        .dock = .none,
        .want_w = 0,
        .want_h = 0,
        .x = 0,
        .y = 0,
        .w = 0,
        .h = 0,
        .flags = flags,
        .text = text,
        .edit_buf = if (kind == .edit) edit_buf else edit_buf[0..0],
        .edit_cap = cap,
        .items = items,
        .on_event = noopEvent,
        .app = app_ptr,
    };
}

fn buildWidgets(s: *State, out: []std_ui.Widget) usize {
    var n: usize = 0;
    const sp: *void = @ptrCast(*void, s);
    const hidden: u32 = 4;
    // Background.
    out[n] = mkWidget(W_BAR_L, 0, .list, 0, "", s.edit_url_buf[0..0], &s.item_bar_l, sp); n += 1;
    out[n] = mkWidget(W_BAR_R, 0, .list, 0, "", s.edit_url_buf[0..0], &s.item_bar_r, sp); n += 1;
    out[n] = mkWidget(W_PANE_L, 0, .table, 1, "", s.edit_url_buf[0..0], &s.item_status, @ptrCast(*void, &s.left.table)); n += 1;
    out[n] = mkWidget(W_PANE_R, 0, .table, 1, "", s.edit_url_buf[0..0], &s.item_status, @ptrCast(*void, &s.right.table)); n += 1;
    out[n] = mkWidget(W_SEP, 0, .label, 0, s.notice_buf[0..0], s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_QUEUE, 0, .list, 1, "", s.edit_url_buf[0..0], &s.item_queue, sp); n += 1;
    out[n] = mkWidget(W_STATUS, 0, .list, 0, "", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HINT, 0, .list, 0, "", s.edit_url_buf[0..0], &s.item_hint, sp); n += 1;

    // Help.
    out[n] = mkWidget(W_HELP, 0, .panel, hidden, "", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_TITLE, W_HELP, .label, hidden, "z98dav help  F1/Esc/Enter close", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_KEYS1, W_HELP, .label, hidden, "Keys: Tab pane  F5 copy  F6 move  F7 mkdir  F8 del  F9 connect  F10 quit", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_KEYS2, W_HELP, .label, hidden, "      Enter dir/download  Ins mark  Ctrl+A mark all  F2 rename", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_KEYS3, W_HELP, .label, hidden, "      Ctrl+L local root  Ctrl+R remote root  Ctrl+Q queue  c cancel  r retry", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_KEYS4, W_HELP, .label, hidden, "      Up/Down/j/k/Home/End/PgUp/PgDn  Esc close/collapse/up", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_MODAL1, W_HELP, .label, hidden, "Modals: Connect URL/User/Password/Remember; Conflict Overwrite/Skip/Rename/Cancel/Apply to all", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_MODAL2, W_HELP, .label, hidden, "        Delete count+irreversible; Quit Abort and quit/Cancel; no shell-open", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_LEG1, W_HELP, .label, hidden, "Colour legend: surface panel text muted field ok warn status", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_LEG2, W_HELP, .label, hidden, "alt link accent2 accent3 accent4 select attention bright", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_HELP_CLOSE, W_HELP, .button, 1 | 8 | hidden, "Close (F1/Esc/Enter)", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;

    // Connect.
    out[n] = mkWidget(W_CONN, 0, .panel, hidden, "", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONN_TITLE, W_CONN, .label, hidden, "Connect", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONN_LBL_URL, W_CONN, .label, hidden, "URL", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONN_URL, W_CONN, .edit, 1 | hidden, "", s.edit_url_buf[0..], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONN_LBL_USER, W_CONN, .label, hidden, "User", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONN_USER, W_CONN, .edit, 1 | hidden, "", s.edit_user_buf[0..], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONN_LBL_PASS, W_CONN, .label, hidden, "Password", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONN_PASS, W_CONN, .list, 1 | hidden, "", s.edit_url_buf[0..0], &s.item_pass, sp); n += 1;
    out[n] = mkWidget(W_CONN_LINE, W_CONN, .label, hidden, "Connect to WebDAV; Remember writes credential file", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONN_REMEMBER, W_CONN, .button, 1 | hidden, "Remember: off", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONN_OK, W_CONN, .button, 1 | 8 | hidden, "Connect", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONN_DISCONNECT, W_CONN, .button, 1 | hidden, "Disconnect", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONN_CANCEL, W_CONN, .button, 1 | hidden, "Cancel", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;

    // Conflict.
    out[n] = mkWidget(W_CONFLICT, 0, .panel, hidden, "", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONFLICT_TITLE, W_CONFLICT, .label, hidden, "Conflict", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONFLICT_LINE1, W_CONFLICT, .label, hidden, "", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONFLICT_LINE2, W_CONFLICT, .label, hidden, "", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONFLICT_OVERWRITE, W_CONFLICT, .button, 1 | hidden, "Overwrite", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONFLICT_SKIP, W_CONFLICT, .button, 1 | hidden, "Skip", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONFLICT_RENAME, W_CONFLICT, .button, 1 | hidden, "Rename", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONFLICT_CANCEL, W_CONFLICT, .button, 1 | hidden, "Cancel", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONFLICT_APPLYALL, W_CONFLICT, .button, 1 | 8 | hidden, "Apply to all: off", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;

    // Prompt.
    out[n] = mkWidget(W_PROMPT, 0, .panel, hidden, "", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_PROMPT_TITLE, W_PROMPT, .label, hidden, "Prompt", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_PROMPT_LABEL, W_PROMPT, .label, hidden, "Name", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_PROMPT_INPUT, W_PROMPT, .edit, 1 | hidden, "", s.edit_prompt_buf[0..], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_PROMPT_OK, W_PROMPT, .button, 1 | 8 | hidden, "OK", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_PROMPT_CANCEL, W_PROMPT, .button, 1 | hidden, "Cancel", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;

    // Confirm.
    out[n] = mkWidget(W_CONFIRM, 0, .panel, hidden, "", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONFIRM_TITLE, W_CONFIRM, .label, hidden, "Confirm", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONFIRM_MSG, W_CONFIRM, .label, hidden, "", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONFIRM_OK, W_CONFIRM, .button, 1 | hidden, "OK", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    out[n] = mkWidget(W_CONFIRM_CANCEL, W_CONFIRM, .button, 1 | 8 | hidden, "Cancel", s.edit_url_buf[0..0], &s.item_status, sp); n += 1;
    return n;
}

pub fn initState(s: *State, arena: *std_arena.Arena, backend: std_ui.UiBackend, factory: *std_http.TransportFactory, cred_path: []const u8) void {
    s.arena = arena;
    s.factory = factory;
    s.active_pane = 0;
    s.connected = false;
    s.base_url_len = 0;
    s.auth_len = 0;
    s.remote_path_len = 0;
    s.remote_host_len = 0;
    s.local_root_len = 0;
    queue.init(&s.queue);
    s.queue_expanded = false;
    s.modal = MODAL_NONE;
    s.confirm_kind = 0;
    s.prompt_kind = 0;
    s.saved_focus = 0;
    s.conflict_xfer_id = 0;
    s.resume_conflict_id = 0;
    s.conflict_choice = queue.POLICY_OVERWRITE;
    s.conflict_apply_all = false;
    s.remember = false;
    s.enter_download_id = 0;
    s.pass_len = 0;
    s.modal_line1_len = 0;
    s.modal_line2_len = 0;
    s.notice_is_error = false;
    s.status_len = 0;
    s.theme_ctx = @ptrCast(*void, s);
    s.theme_cycle_fn = noopThemeCycle;
    s.clock_ctx = @ptrCast(*void, s);
    s.clock_fn = defaultClock;
    s.progress_ctx = @ptrCast(*void, s);
    s.progress_hook = noopProgress;
    s.now_ms = 0;
    s.quit_requested = false;
    s.cred_path_len = @intCast(u16, copyBytes(s.cred_path[0..], cred_path));
    var i: usize = 0;
    while (i < URL_CAP) : (i += 1) s.base_url[i] = 0;
    i = 0;
    while (i < AUTH_CAP) : (i += 1) s.auth_buf[i] = 0;
    i = 0;
    while (i < PATH_CAP) : (i += 1) s.remote_path[i] = 0;
    i = 0;
    while (i < HOST_CAP) : (i += 1) s.remote_host[i] = 0;
    i = 0;
    while (i < PATH_CAP) : (i += 1) s.local_root[i] = 0;
    i = 0;
    while (i < 128) : (i += 1) s.pass_buf[i] = 0;
    i = 0;
    while (i < URL_CAP) : (i += 1) s.edit_url_buf[i] = 0;
    i = 0;
    while (i < 128) : (i += 1) s.edit_user_buf[i] = 0;
    i = 0;
    while (i < PATH_CAP) : (i += 1) s.edit_prompt_buf[i] = 0;
    i = 0;
    while (i < MODAL_LINE_CAP) : (i += 1) {
        s.modal_line1_buf[i] = 0;
        s.modal_line2_buf[i] = 0;
    }
    i = 0;
    while (i < ui_app.CONFIRM_TEXT_MAX) : (i += 1) s.confirm_msg_buf[i] = 0;
    i = 0;
    while (i < ui_app.ATTENTION_MAX) : (i += 1) s.notice_buf[i] = 0;
    // Default row32 separator: 100 dashes.
    i = 0;
    while (i < 100) : (i += 1) s.notice_buf[i] = '-';
    s.notice_buf[100] = 0;
    i = 0;
    while (i < 192) : (i += 1) s.status_buf[i] = 0;

    const lw = [3]u16{ 30, 10, 9 };
    const rw = [3]u16{ 30, 10, 10 };
    initPane(&s.left, lw);
    initPane(&s.right, rw);

    s.item_queue = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = queueCountFn, .render = queueRenderFn };
    s.item_status = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = oneCountFn, .render = statusRenderFn };
    s.item_hint = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = oneCountFn, .render = hintRenderFn };
    s.item_bar_l = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = oneCountFn, .render = barLeftRenderFn };
    s.item_bar_r = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = oneCountFn, .render = barRightRenderFn };
    s.item_pass = std_ui.ItemSource{ .ctx = @ptrCast(*void, s), .count = oneCountFn, .render = passRenderFn };

    ui_app.helpConfigure(&s.help, W_HELP, W_HELP_CLOSE);
    ui_app.confirmConfigure(&s.confirm, W_CONFIRM, @ptrCast(*void, s), noopConfirmAction);
    ui_app.escConfigure(&s.esc_stack, s, noopEscLevel);
    s.esc_stack.modal_ctx = s;
    s.esc_stack.modal_close_fn = noopModalClose;

    var widgets: [64]std_ui.Widget = undefined;
    const wn = buildWidgets(s, widgets[0..]);
    std_ui.uiInit(&s.ui, backend, arena, widgets[0..wn]);
    var wi: usize = 0;
    while (wi < @intCast(usize, s.ui.widget_count)) : (wi += 1) {
        const wid = s.ui.widgets[wi].id;
        if (wid == W_BAR_L or wid == W_BAR_R or wid == W_STATUS or wid == W_HINT or wid == W_CONN_PASS) {
            s.ui.states[wi].sel_index = -1;
            s.ui.states[wi].top_index = 0;
        }
    }
    std_ui.uiResize(&s.ui, COLS, ROWS);
    setWidgetText(s, W_SEP, s.notice_buf[0..100]);
}

// The Esc stack fields live on State through these helpers from app.zig; the
// concrete stack is stored as a separate field on State only in app binding
// (see app.zig) — keep the placeholder hooks inert here.
pub const EscPlaceholder = struct { unused: u8 };

fn noopConfirmAction(ctx: *void) void {
    _ = ctx;
}

fn noopEscLevel(ctx: *void, id: u16) void {
    _ = ctx;
    _ = id;
}

fn noopModalClose(ctx: *void, ui: *std_ui.Ui, now: u32) bool {
    _ = ctx;
    _ = ui;
    _ = now;
    return false;
}

pub fn setEventHook(s: *State, cb: fn (*void, u16, *const std_ui.UiEvent) bool, ctx: *void) void {
    var i: usize = 0;
    while (i < @intCast(usize, s.ui.widget_count)) : (i += 1) {
        if (s.ui.widgets[i].kind == .button) {
            s.ui.widgets[i].on_event = cb;
            s.ui.widgets[i].app = ctx;
        }
    }
}

pub fn findWidgetIndex(s: *State, id: u16) ?usize {
    var i: usize = 0;
    while (i < @intCast(usize, s.ui.widget_count)) : (i += 1) {
        if (s.ui.widgets[i].id == id) return i;
    }
    return null;
}

pub fn setWidgetText(s: *State, id: u16, text: []const u8) void {
    if (findWidgetIndex(s, id)) |i| {
        s.ui.widgets[i].text = text;
    }
}

pub fn setWidgetVisible(s: *State, id: u16, visible: bool) void {
    if (findWidgetIndex(s, id)) |i| {
        const fl = s.ui.widgets[i].flags;
        if (visible) {
            if ((fl & 4) != 0) s.ui.widgets[i].flags = fl - 4;
        } else {
            if ((fl & 4) == 0) s.ui.widgets[i].flags = fl | 4;
        }
    }
}

pub fn setGroupVisible(s: *State, lo: u16, hi: u16, visible: bool) void {
    var i: usize = 0;
    while (i < @intCast(usize, s.ui.widget_count)) : (i += 1) {
        const id = s.ui.widgets[i].id;
        if (id < lo or id > hi) continue;
        const fl = s.ui.widgets[i].flags;
        if (visible) {
            if ((fl & 4) != 0) s.ui.widgets[i].flags = fl - 4;
        } else {
            if ((fl & 4) == 0) s.ui.widgets[i].flags = fl | 4;
        }
    }
}

pub fn setWidgetDisabled(s: *State, id: u16, disabled: bool) void {
    if (findWidgetIndex(s, id)) |i| {
        const fl = s.ui.widgets[i].flags;
        if (disabled) {
            if ((fl & 16) == 0) s.ui.widgets[i].flags = fl | 16;
        } else {
            if ((fl & 16) != 0) s.ui.widgets[i].flags = fl - 16;
        }
    }
}

pub fn setFocusId(s: *State, id: u16) void {
    s.ui.focus = id;
    var i: usize = 0;
    while (i < std_ui.MAX_WIDGETS) : (i += 1) s.ui.states[i].focused = false;
    i = 0;
    while (i < @intCast(usize, s.ui.widget_count)) : (i += 1) {
        if (s.ui.widgets[i].id == id and (s.ui.widgets[i].flags & 1) != 0 and (s.ui.widgets[i].flags & 4) == 0) {
            s.ui.states[i].focused = true;
        }
    }
}

pub fn setEditText(s: *State, id: u16, text: []const u8) void {
    const idx = findWidgetIndex(s, id) orelse return;
    const w = &s.ui.widgets[idx];
    const st = &s.ui.states[idx];
    var n = text.len;
    if (n > w.edit_buf.len) n = w.edit_buf.len;
    var i: usize = 0;
    while (i < n) : (i += 1) w.edit_buf[i] = text[i];
    w.edit_buf[n] = 0;
    st.text_len = @intCast(i32, n);
    st.cursor = @intCast(i32, n);
    st.sel_anchor = @intCast(i32, n);
    st.gap_start = @intCast(i32, n);
    st.gap_end = @intCast(i32, n);
    st.scroll_x = 0;
}

pub fn extractEditText(s: *State, id: u16, out: []u8) usize {
    const idx = findWidgetIndex(s, id) orelse return 0;
    const w = &s.ui.widgets[idx];
    const st = &s.ui.states[idx];
    var p: usize = 0;
    var i: i32 = 0;
    while (i < st.gap_start) : (i += 1) {
        if (p < out.len) {
            out[p] = w.edit_buf[@intCast(usize, i)];
            p += 1;
        }
    }
    i = st.gap_start;
    while (i < st.text_len) : (i += 1) {
        const off = st.gap_end + (i - st.gap_start);
        if (p < out.len) {
            out[p] = w.edit_buf[@intCast(usize, off)];
            p += 1;
        }
    }
    return p;
}

pub fn prepareLayout(s: *State) void {
    std_ui.uiLayout(&s.ui);
    // Expand/collapse queue visibility.
    const exp = s.queue_expanded;
    setWidgetVisible(s, W_PANE_L, !exp);
    setWidgetVisible(s, W_PANE_R, !exp);
    setWidgetVisible(s, W_SEP, !exp);
    setWidgetVisible(s, W_QUEUE, true);
    setRect(s, W_BAR_L, 0, 0, 49, 1);
    setRect(s, W_BAR_R, 50, 0, 50, 1);
    setRect(s, W_PANE_L, 0, 1, 49, 31);
    setRect(s, W_PANE_R, 50, 1, 49, 31);
    setRect(s, W_SEP, 0, 32, 100, 1);
    if (exp) setRect(s, W_QUEUE, 0, 1, 100, 37) else setRect(s, W_QUEUE, 0, 33, 100, 5);
    setRect(s, W_STATUS, 0, 38, 100, 1);
    setRect(s, W_HINT, 0, 39, 100, 1);
    placeHelp(s);
    placeConnect(s);
    placeConflict(s);
    placePrompt(s);
    placeConfirm(s);
    syncQueueState(s);
}

fn setRect(s: *State, id: u16, x: i32, y: i32, w: i32, h: i32) void {
    const idx = findWidgetIndex(s, id) orelse return;
    s.ui.widgets[idx].x = x;
    s.ui.widgets[idx].y = y;
    s.ui.widgets[idx].w = w;
    s.ui.widgets[idx].h = h;
}

fn placeHelp(s: *State) void {
    const x: i32 = 12;
    const y: i32 = 12;
    const w: i32 = 76;
    const h: i32 = 15;
    setRect(s, W_HELP, x, y, w, h);
    setRect(s, W_HELP_TITLE, x + 2, y + 1, w - 4, 1);
    setRect(s, W_HELP_KEYS1, x + 2, y + 2, w - 4, 1);
    setRect(s, W_HELP_KEYS2, x + 2, y + 3, w - 4, 1);
    setRect(s, W_HELP_KEYS3, x + 2, y + 4, w - 4, 1);
    setRect(s, W_HELP_KEYS4, x + 2, y + 5, w - 4, 1);
    setRect(s, W_HELP_MODAL1, x + 2, y + 6, w - 4, 1);
    setRect(s, W_HELP_MODAL2, x + 2, y + 7, w - 4, 1);
    setRect(s, W_HELP_LEG1, x + 2, y + 8, w - 4, 1);
    setRect(s, W_HELP_LEG2, x + 2, y + 9, w - 4, 1);
    setRect(s, W_HELP_CLOSE, x + 2, y + 11, 24, 1);
}

fn placeConnect(s: *State) void {
    const x: i32 = 18;
    const y: i32 = 14;
    const w: i32 = 64;
    const h: i32 = 11;
    setRect(s, W_CONN, x, y, w, h);
    setRect(s, W_CONN_TITLE, x + 2, y + 1, w - 4, 1);
    setRect(s, W_CONN_LINE, x + 2, y + 2, w - 4, 1);
    setRect(s, W_CONN_LBL_URL, x + 2, y + 4, 8, 1);
    setRect(s, W_CONN_URL, x + 11, y + 4, w - 14, 1);
    setRect(s, W_CONN_LBL_USER, x + 2, y + 5, 8, 1);
    setRect(s, W_CONN_USER, x + 11, y + 5, w - 14, 1);
    setRect(s, W_CONN_LBL_PASS, x + 2, y + 6, 8, 1);
    setRect(s, W_CONN_PASS, x + 11, y + 6, w - 14, 1);
    setRect(s, W_CONN_REMEMBER, x + 2, y + 8, 18, 1);
    setRect(s, W_CONN_OK, x + 22, y + 8, 10, 1);
    setRect(s, W_CONN_DISCONNECT, x + 33, y + 8, 12, 1);
    setRect(s, W_CONN_CANCEL, x + 47, y + 8, 10, 1);
}

fn placeConflict(s: *State) void {
    const x: i32 = 13;
    const y: i32 = 15;
    const w: i32 = 74;
    const h: i32 = 10;
    setRect(s, W_CONFLICT, x, y, w, h);
    setRect(s, W_CONFLICT_TITLE, x + 2, y + 1, w - 4, 1);
    setRect(s, W_CONFLICT_LINE1, x + 2, y + 2, w - 4, 1);
    setRect(s, W_CONFLICT_LINE2, x + 2, y + 3, w - 4, 1);
    setRect(s, W_CONFLICT_OVERWRITE, x + 2, y + 6, 12, 1);
    setRect(s, W_CONFLICT_SKIP, x + 15, y + 6, 8, 1);
    setRect(s, W_CONFLICT_RENAME, x + 24, y + 6, 10, 1);
    setRect(s, W_CONFLICT_CANCEL, x + 35, y + 6, 10, 1);
    setRect(s, W_CONFLICT_APPLYALL, x + 46, y + 6, 22, 1);
}

fn placePrompt(s: *State) void {
    const x: i32 = 22;
    const y: i32 = 15;
    const w: i32 = 56;
    const h: i32 = 9;
    setRect(s, W_PROMPT, x, y, w, h);
    setRect(s, W_PROMPT_TITLE, x + 2, y + 1, w - 4, 1);
    setRect(s, W_PROMPT_LABEL, x + 2, y + 2, w - 4, 1);
    setRect(s, W_PROMPT_INPUT, x + 2, y + 3, w - 4, 1);
    setRect(s, W_PROMPT_OK, x + 2, y + 5, 14, 1);
    setRect(s, W_PROMPT_CANCEL, x + 18, y + 5, 10, 1);
}

fn placeConfirm(s: *State) void {
    const x: i32 = 12;
    const y: i32 = 16;
    const w: i32 = 76;
    const h: i32 = 8;
    setRect(s, W_CONFIRM, x, y, w, h);
    setRect(s, W_CONFIRM_TITLE, x + 2, y + 1, w - 4, 1);
    setRect(s, W_CONFIRM_MSG, x + 2, y + 2, w - 4, 1);
    setRect(s, W_CONFIRM_OK, x + 2, y + 4, 20, 1);
    setRect(s, W_CONFIRM_CANCEL, x + 24, y + 4, 10, 1);
}

fn syncQueueState(s: *State) void {
    const idx = findWidgetIndex(s, W_QUEUE) orelse return;
    const st = &s.ui.states[idx];
    const w = &s.ui.widgets[idx];
    queue.ensureSelection(&s.queue);
    var disp = queue.displayIndexOfId(&s.queue, s.queue.selected_id);
    if (disp < 0) disp = 0;
    st.sel_index = disp;
    var top = st.top_index;
    const view: i32 = if (w.h > 0) w.h else 1;
    if (disp < top) top = disp;
    if (disp >= top + view) top = disp - view + 1;
    const max_top = if (@intCast(i32, s.queue.count) > view) @intCast(i32, s.queue.count) - view else 0;
    if (top < 0) top = 0;
    if (top > max_top) top = max_top;
    st.top_index = top;
    st.scroll_y = top;
}

pub fn drawState(s: *State, now_ms: u32) void {
    prepareLayout(s);
    _ = std_ui.uiDraw(&s.ui, now_ms);
}

pub fn dumpCells(s: *State, out: []u8) usize {
    return std_ui.uiDumpCells(&s.ui, out);
}

fn tokenName(tok: u8) []const u8 {
    if (tok == 0) return "surface";
    if (tok == 1) return "panel";
    if (tok == 2) return "text";
    if (tok == 3) return "muted";
    if (tok == 4) return "field";
    if (tok == 5) return "ok";
    if (tok == 6) return "warn";
    if (tok == 7) return "status";
    if (tok == 8) return "alt";
    if (tok == 9) return "link";
    if (tok == 10) return "accent2";
    if (tok == 11) return "accent3";
    if (tok == 12) return "accent4";
    if (tok == 13) return "select";
    if (tok == 14) return "attention";
    return "bright";
}

fn putOut(out: []u8, pos: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and pos.* < out.len) : (i += 1) {
        out[pos.*] = s[i];
        pos.* += 1;
    }
}

fn putOutByte(out: []u8, pos: *usize, b: u8) void {
    if (pos.* < out.len) {
        out[pos.*] = b;
        pos.* += 1;
    }
}

fn putOutU32(out: []u8, pos: *usize, v_in: u32) void {
    var tmp: [12]u8 = undefined;
    var n: usize = 0;
    var v = v_in;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (v > 0) : (v /= 10) {
            tmp[n] = @intCast(u8, 48 + (v % 10));
            n += 1;
        }
    }
    var i: usize = 0;
    while (i < n and pos.* < out.len) : (i += 1) {
        out[pos.*] = tmp[n - 1 - i];
        pos.* += 1;
    }
}

// Semantic token-grid golden in the task-pinned row format:
pub fn dumpSemantic(s: *State, out: []u8) usize {
    var p: usize = 0;
    const cols: usize = @intCast(usize, s.ui.cols);
    const rows: usize = @intCast(usize, s.ui.rows);
    var y: usize = 0;
    while (y < rows) : (y += 1) {
        const base = y * cols;
        var end = cols;
        while (end > 0) {
            const c = s.ui.front[base + end - 1];
            if (c.ch == ' ' or c.ch == 0) {
                end -= 1;
            } else break;
        }
        if (end == 0) {
            putOut(out, &p, "row ");
            if (y < 10) putOutByte(out, &p, '0');
            putOutU32(out, &p, @intCast(u32, y));
            putOut(out, &p, " |  | fg=text bg=surface\n");
            continue;
        }
        var x: usize = 0;
        while (x < end) {
            const c0 = s.ui.front[base + x];
            const fg = c0.fg;
            const bg = c0.bg;
            var run_end = x;
            while (run_end < end) : (run_end += 1) {
                const c = s.ui.front[base + run_end];
                if (c.fg != fg or c.bg != bg) break;
            }
            putOut(out, &p, "row ");
            if (y < 10) putOutByte(out, &p, '0');
            putOutU32(out, &p, @intCast(u32, y));
            putOut(out, &p, " | ");
            var k = x;
            while (k < run_end) : (k += 1) {
                const ch = s.ui.front[base + k].ch;
                if (ch == 0xB7) {
                    putOutByte(out, &p, 0xC2);
                    putOutByte(out, &p, 0xB7);
                } else if (ch >= 32 and ch <= 126) {
                    if (ch == '|') {
                        putOutByte(out, &p, '/');
                    } else {
                        putOutByte(out, &p, ch);
                    }
                } else if (ch == 0) {
                    putOutByte(out, &p, ' ');
                } else {
                    putOutByte(out, &p, '?');
                }
            }
            putOut(out, &p, " | fg=");
            putOut(out, &p, tokenName(fg));
            putOut(out, &p, " bg=");
            putOut(out, &p, tokenName(bg));
            putOutByte(out, &p, '\n');
            x = run_end;
        }
    }
    return p;
}
