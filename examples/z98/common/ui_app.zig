// ui_app.zig — app-common cross-app UI conventions over std_ui.
//
// Target-neutral helpers shared by the P5M5 interactive clients: F1 key-map
// modal open/close with focus trap and focus restore, Ctrl+T theme-cycle
// all-cells-dirty hook, Esc hierarchy stack, inline attention row wiring,
// destructive-confirm modal text/count/warning and accept/cancel, and
// progress-cancel callback wiring.

const std_ui = @import("std_ui.zig");
const std_ui_keys = @import("std_ui_keys.zig");

pub const ATTENTION_MAX: usize = 128;
pub const CONFIRM_TEXT_MAX: usize = 192;
pub const ESC_MAX: usize = 8;

fn focusId(ui: *std_ui.Ui, id: u16, now: u32) void {
    var ev = std_ui.UiEvent{
        .kind = .focus_in,
        .target = id,
        .ch = 0,
        .code = 0,
        .mods = 0,
        .x = 0,
        .y = 0,
        .button = 0,
        .clicks = 1,
        .wheel = 0,
        .cols = @intCast(u32, ui.cols),
        .rows = @intCast(u32, ui.rows),
        .cmd = 0,
        .now_ms = now,
    };
    _ = std_ui.uiHandle(ui, &ev);
}

fn findWidget(ui: *std_ui.Ui, id: u16) ?usize {
    var i: usize = 0;
    while (i < @intCast(usize, ui.widget_count)) : (i += 1) {
        if (ui.widgets[i].id == id) return i;
    }
    return null;
}

fn pushModal(ui: *std_ui.Ui, root: u16) bool {
    if (ui.modal_count >= 2) return false;
    ui.modals[@intCast(usize, ui.modal_count)] = root;
    ui.modal_count += 1;
    return true;
}

fn popModal(ui: *std_ui.Ui) void {
    if (ui.modal_count == 0) return;
    ui.modal_count -= 1;
    ui.modals[@intCast(usize, ui.modal_count)] = 0;
}

pub const HelpState = struct {
    open: bool,
    root: u16,
    default_id: u16,
    saved_focus: u16,
};

pub fn helpConfigure(h: *HelpState, root: u16, default_id: u16) void {
    h.open = false;
    h.root = root;
    h.default_id = default_id;
    h.saved_focus = 0;
}

pub fn helpOpen(ui: *std_ui.Ui, h: *HelpState, now: u32) bool {
    if (h.open) return false;
    if (!pushModal(ui, h.root)) return false;
    h.saved_focus = ui.focus;
    h.open = true;
    focusId(ui, h.default_id, now);
    return true;
}

pub fn helpClose(ui: *std_ui.Ui, h: *HelpState, now: u32) bool {
    if (!h.open) return false;
    popModal(ui);
    h.open = false;
    focusId(ui, h.saved_focus, now);
    return true;
}
pub fn helpModalClose(ctx: *void, ui: *std_ui.Ui, now: u32) bool {
    const h: *HelpState = @ptrCast(*HelpState, ctx);
    if (!h.open) return false;
    return helpClose(ui, h, now);
}


pub fn handleF1(ui: *std_ui.Ui, ev: *const std_ui.UiEvent, h: *HelpState) bool {
    if (ev.kind != .key) return false;
    if (h.open) {
        if (ev.code == std_ui_keys.KEY_F1 or ev.code == std_ui.KEY_ESC or ev.code == std_ui.KEY_ENTER) {
            return helpClose(ui, h, ev.now_ms);
        }
        return false;
    }
    if (ev.code == std_ui_keys.KEY_F1) {
        return helpOpen(ui, h, ev.now_ms);
    }
    return false;
}

pub fn handleCtrlT(ui: *std_ui.Ui, ev: *const std_ui.UiEvent, ctx: *void, cycle_fn: fn (*void) bool) bool {
    if (ev.kind != .key) return false;
    if ((ev.mods & std_ui.MOD_CTRL) == 0) return false;
    if (ev.code != 84 and ev.code != 116) return false;
    _ = cycle_fn(ctx);
    std_ui.uiThemeChanged(ui);
    return true;
}

pub const EscStack = struct {
    levels: [ESC_MAX]u16,
    depth: u8,
    ctx: *void,
    on_level: fn (*void, u16) void,
    modal_ctx: *void,
    modal_close_fn: fn (*void, *std_ui.Ui, u32) bool,
};

fn defaultModalClose(ctx: *void, ui: *std_ui.Ui, now: u32) bool {
    _ = ctx;
    _ = ui;
    _ = now;
    return false;
}

pub fn escConfigure(s: *EscStack, ctx: *void, on_level: fn (*void, u16) void) void {
    s.depth = 0;
    s.ctx = ctx;
    s.on_level = on_level;
    s.modal_ctx = ctx;
    s.modal_close_fn = defaultModalClose;
    var i: usize = 0;
    while (i < ESC_MAX) : (i += 1) s.levels[i] = 0;
}

pub fn escSetModalCloser(s: *EscStack, ctx: *void, close_fn: fn (*void, *std_ui.Ui, u32) bool) void {
    s.modal_ctx = ctx;
    s.modal_close_fn = close_fn;
}

pub fn escPush(s: *EscStack, id: u16) bool {
    if (s.depth >= ESC_MAX) return false;
    s.levels[@intCast(usize, s.depth)] = id;
    s.depth += 1;
    return true;
}

fn clearFocus(ui: *std_ui.Ui) void {
    var i: usize = 0;
    while (i < std_ui.MAX_WIDGETS) : (i += 1) {
        ui.states[i].focused = false;
    }
    ui.focus = 0;
}

pub fn escHandle(ui: *std_ui.Ui, s: *EscStack, ev: *const std_ui.UiEvent) bool {
    if (ev.kind != .key or ev.code != std_ui.KEY_ESC) return false;
    if (ui.modal_count > 0) {
        if (s.modal_close_fn(s.modal_ctx, ui, ev.now_ms)) return true;
        _ = std_ui.uiHandle(ui, ev);
        return true;
    }
    if (s.depth == 0) return false;
    s.depth -= 1;
    s.levels[@intCast(usize, s.depth)] = 0;
    var id: u16 = 0;
    if (s.depth > 0) id = s.levels[@intCast(usize, s.depth - 1)];
    if (id != 0) focusId(ui, id, ev.now_ms) else clearFocus(ui);
    s.on_level(s.ctx, id);
    return true;
}

pub fn attentionSet(ui: *std_ui.Ui, id: u16, text: []const u8, buf: []u8) ?usize {
    const idx = findWidget(ui, id) orelse return null;
    const cap = if (buf.len < ATTENTION_MAX) buf.len else ATTENTION_MAX;
    var n: usize = 0;
    while (n < text.len and n < cap) : (n += 1) {
        buf[n] = text[n];
    }
    ui.widgets[idx].text = buf[0..n];
    std_ui.uiSetAttention(ui, id, true);
    return n;
}

pub fn attentionClear(ui: *std_ui.Ui) void {
    std_ui.uiSetAttention(ui, 0, false);
}

pub const ConfirmState = struct {
    open: bool,
    root: u16,
    label_id: u16,
    confirm_id: u16,
    cancel_id: u16,
    saved_focus: u16,
    action_ctx: *void,
    action_fn: fn (*void) void,
    count: u32,
    text: [CONFIRM_TEXT_MAX]u8,
    text_len: usize,
};

pub fn confirmConfigure(cs: *ConfirmState, root: u16, action_ctx: *void, action_fn: fn (*void) void) void {
    cs.open = false;
    cs.root = root;
    cs.label_id = 0;
    cs.confirm_id = 0;
    cs.cancel_id = 0;
    cs.saved_focus = 0;
    cs.action_ctx = action_ctx;
    cs.action_fn = action_fn;
    cs.count = 0;
    cs.text_len = 0;
}

fn confirmPutStr(buf: []u8, p: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len and p.* < buf.len) : (i += 1) {
        buf[p.*] = s[i];
        p.* += 1;
    }
}

fn confirmPutU32(buf: []u8, p: *usize, v: u32) void {
    var digits: [12]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        digits[0] = '0';
        n = 1;
    } else {
        while (x > 0) {
            digits[n] = @intCast(u8, 48 + (x % 10));
            n += 1;
            x = x / 10;
        }
    }
    var k: usize = 0;
    while (k < n and p.* < buf.len) : (k += 1) {
        buf[p.*] = digits[n - 1 - k];
        p.* += 1;
    }
}

pub fn confirmOpen(ui: *std_ui.Ui, cs: *ConfirmState, label_id: u16, confirm_id: u16, cancel_id: u16, count: u32, now: u32) bool {
    if (cs.open) return false;
    if (!pushModal(ui, cs.root)) return false;
    cs.label_id = label_id;
    cs.confirm_id = confirm_id;
    cs.cancel_id = cancel_id;
    cs.count = count;
    cs.saved_focus = ui.focus;
    var p: usize = 0;
    confirmPutStr(cs.text[0..], &p, "Confirm ");
    confirmPutU32(cs.text[0..], &p, count);
    confirmPutStr(cs.text[0..], &p, " item(s). This action is irreversible.");
    cs.text_len = p;
    if (findWidget(ui, label_id)) |li| {
        ui.widgets[li].text = cs.text[0..cs.text_len];
    }
    cs.open = true;
    if (cancel_id != 0) focusId(ui, cancel_id, now);
    return true;
}

pub fn confirmClose(ui: *std_ui.Ui, cs: *ConfirmState, now: u32) bool {
    if (!cs.open) return false;
    popModal(ui);
    cs.open = false;
    if (cs.saved_focus != 0) focusId(ui, cs.saved_focus, now);
    return true;
}

pub fn confirmCancel(ui: *std_ui.Ui, cs: *ConfirmState, now: u32) bool {
    return confirmClose(ui, cs, now);
}
pub fn confirmModalClose(ctx: *void, ui: *std_ui.Ui, now: u32) bool {
    const cs: *ConfirmState = @ptrCast(*ConfirmState, ctx);
    if (!cs.open) return false;
    return confirmCancel(ui, cs, now);
}


pub fn confirmAccept(ui: *std_ui.Ui, cs: *ConfirmState, now: u32) bool {
    if (!cs.open) return false;
    _ = confirmClose(ui, cs, now);
    cs.action_fn(cs.action_ctx);
    return true;
}

pub fn wireProgressCancel(m: *std_ui.ProgressModel, ctx: *void, cancel_fn: fn (*void) void) void {
    m.ctx = ctx;
    m.cancel_fn = cancel_fn;
}

pub fn progressCancelKey(ev: *const std_ui.UiEvent) bool {
    if (ev.kind != .key) return false;
    return ev.code == std_ui.KEY_ESC or ev.code == std_ui.KEY_DELETE;
}

pub fn progressCancelIf(ev: *const std_ui.UiEvent, m: *std_ui.ProgressModel) bool {
    if (!progressCancelKey(ev)) return false;
    m.cancel_fn(m.ctx);
    return true;
}
