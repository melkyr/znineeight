// present_metrics.zig — app-common schema v2 presentation metrics and pure
// deterministic benchmark scenario model.
//
// This module is platform-neutral and allocation-free: it formats/parses the
// exact schema-v2 PRESENT_METRIC TSV line, owns the canonical scenario order,
// and models the deterministic legacy benchmark scripts so host tests and the
// Windows harness agree on counts, dumps, and FNV-1a hashes.

pub const Sample = struct {
    mode: []const u8,
    scenario: []const u8,
    app: []const u8,
    hardware: []const u8,
    presenter: []const u8,
    fallback: bool,
    cells: u32,
    runs: u32,
    presents: u32,
    skips: u32,
    glyph_blits: u32,
    glyph_hits: u32,
    glyph_misses: u32,
    fills: u32,
    scroll_us: u64,
    paint_us: u64,
    present_us: u64,
    total_us: u64,
    mem_bytes: u64,
};

pub const Scenario = enum(u8) {
    cell_typing,
    cell_mouse_move,
    cell_scroll,
    cell_full,
    cell_theme,
    cell_idle,
    pixel_pan,
    pixel_scale,
};

pub const SCENARIO_COUNT: usize = 8;
const FIELD_COUNT: usize = 21;

fn strEq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn validValue(s: []const u8) bool {
    if (s.len == 0) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] <= 32 or s[i] > 126) return false;
    }
    return true;
}

fn validMode(s: []const u8) bool {
    return strEq(s, "legacy") or strEq(s, "shared");
}

fn validPresenter(s: []const u8) bool {
    return strEq(s, "memory") or strEq(s, "glyph") or
        strEq(s, "gdi") or strEq(s, "d3d7");
}

pub fn allScenarioAlias() []const u8 {
    return "all";
}

pub fn scenarioName(s: Scenario) []const u8 {
    switch (s) {
        .cell_typing => return "cell_typing",
        .cell_mouse_move => return "cell_mouse_move",
        .cell_scroll => return "cell_scroll",
        .cell_full => return "cell_full",
        .cell_theme => return "cell_theme",
        .cell_idle => return "cell_idle",
        .pixel_pan => return "pixel_pan",
        .pixel_scale => return "pixel_scale",
        else => return "",
    }
}
pub fn scenarioFromName(name: []const u8, out: *Scenario) bool {
    if (strEq(name, "cell_typing")) {
        out.* = .cell_typing;
        return true;
    }
    if (strEq(name, "cell_mouse_move")) {
        out.* = .cell_mouse_move;
        return true;
    }
    if (strEq(name, "cell_scroll")) {
        out.* = .cell_scroll;
        return true;
    }
    if (strEq(name, "cell_full")) {
        out.* = .cell_full;
        return true;
    }
    if (strEq(name, "cell_theme")) {
        out.* = .cell_theme;
        return true;
    }
    if (strEq(name, "cell_idle")) {
        out.* = .cell_idle;
        return true;
    }
    if (strEq(name, "pixel_pan")) {
        out.* = .pixel_pan;
        return true;
    }
    if (strEq(name, "pixel_scale")) {
        out.* = .pixel_scale;
        return true;
    }
    return false;
}

pub fn scenarioAt(index: usize, out: *Scenario) bool {
    if (index == 0) {
        out.* = .cell_typing;
        return true;
    }
    if (index == 1) {
        out.* = .cell_mouse_move;
        return true;
    }
    if (index == 2) {
        out.* = .cell_scroll;
        return true;
    }
    if (index == 3) {
        out.* = .cell_full;
        return true;
    }
    if (index == 4) {
        out.* = .cell_theme;
        return true;
    }
    if (index == 5) {
        out.* = .cell_idle;
        return true;
    }
    if (index == 6) {
        out.* = .pixel_pan;
        return true;
    }
    if (index == 7) {
        out.* = .pixel_scale;
        return true;
    }
    return false;
}

pub fn scenarioIsCell(s: Scenario) bool {
    return @enumToInt(s) < 6;
}

pub fn scenarioIsPixel(s: Scenario) bool {
    return @enumToInt(s) >= 6;
}

pub fn expandScenario(name: []const u8, out: *[SCENARIO_COUNT]Scenario) usize {
    if (strEq(name, "all")) {
        var i: usize = 0;
        while (i < SCENARIO_COUNT) : (i += 1) {
            _ = scenarioAt(i, &out[i]);
        }
        return SCENARIO_COUNT;
    }
    var s: Scenario = undefined;
    if (scenarioFromName(name, &s)) {
        out[0] = s;
        return 1;
    }
    return 0;
}

fn appendBytes(out: []u8, pos: *usize, s: []const u8) bool {
    if (pos.* + s.len > out.len) return false;
    var i: usize = 0;
    while (i < s.len) : (i += 1) out[pos.* + i] = s[i];
    pos.* += s.len;
    return true;
}

fn appendU64(out: []u8, pos: *usize, v: u64) bool {
    var tmp: [24]u8 = undefined;
    var n: usize = 0;
    var x: u64 = v;
    if (x == 0) {
        tmp[0] = '0';
        n = 1;
    } else {
        while (x > 0) {
            const d: u64 = x % 10;
            tmp[n] = @intCast(u8, 48 + d);
            n += 1;
            x = x / 10;
        }
    }
    if (pos.* + n > out.len) return false;
    var i: usize = 0;
    while (i < n) : (i += 1) out[pos.* + i] = tmp[n - 1 - i];
    pos.* += n;
    return true;
}

fn appendU32(out: []u8, pos: *usize, v: u32) bool {
    return appendU64(out, pos, @intCast(u64, v));
}

pub fn formatLine(s: *const Sample, out: []u8) ?[]const u8 {
    if (!validMode(s.mode)) return null;
    var fmt_sc: Scenario = undefined;
    if (!scenarioFromName(s.scenario, &fmt_sc)) return null;
    if (!validValue(s.app)) return null;
    if (!validValue(s.hardware)) return null;
    if (!validPresenter(s.presenter)) return null;

    var p: usize = 0;
    if (!appendBytes(out, &p, "PRESENT_METRIC\tversion=2\tmode=")) return null;
    if (!appendBytes(out, &p, s.mode)) return null;
    if (!appendBytes(out, &p, "\tscenario=")) return null;
    if (!appendBytes(out, &p, s.scenario)) return null;
    if (!appendBytes(out, &p, "\tapp=")) return null;
    if (!appendBytes(out, &p, s.app)) return null;
    if (!appendBytes(out, &p, "\thardware=")) return null;
    if (!appendBytes(out, &p, s.hardware)) return null;
    if (!appendBytes(out, &p, "\tpresenter=")) return null;
    if (!appendBytes(out, &p, s.presenter)) return null;
    if (!appendBytes(out, &p, "\tfallback=")) return null;
    if (s.fallback) {
        if (!appendBytes(out, &p, "1")) return null;
    } else {
        if (!appendBytes(out, &p, "0")) return null;
    }
    if (!appendBytes(out, &p, "\tcells=")) return null;
    if (!appendU32(out, &p, s.cells)) return null;
    if (!appendBytes(out, &p, "\truns=")) return null;
    if (!appendU32(out, &p, s.runs)) return null;
    if (!appendBytes(out, &p, "\tpresents=")) return null;
    if (!appendU32(out, &p, s.presents)) return null;
    if (!appendBytes(out, &p, "\tskips=")) return null;
    if (!appendU32(out, &p, s.skips)) return null;
    if (!appendBytes(out, &p, "\tglyph_blits=")) return null;
    if (!appendU32(out, &p, s.glyph_blits)) return null;
    if (!appendBytes(out, &p, "\tglyph_hits=")) return null;
    if (!appendU32(out, &p, s.glyph_hits)) return null;
    if (!appendBytes(out, &p, "\tglyph_misses=")) return null;
    if (!appendU32(out, &p, s.glyph_misses)) return null;
    if (!appendBytes(out, &p, "\tfills=")) return null;
    if (!appendU32(out, &p, s.fills)) return null;
    if (!appendBytes(out, &p, "\tscroll_us=")) return null;
    if (!appendU64(out, &p, s.scroll_us)) return null;
    if (!appendBytes(out, &p, "\tpaint_us=")) return null;
    if (!appendU64(out, &p, s.paint_us)) return null;
    if (!appendBytes(out, &p, "\tpresent_us=")) return null;
    if (!appendU64(out, &p, s.present_us)) return null;
    if (!appendBytes(out, &p, "\ttotal_us=")) return null;
    if (!appendU64(out, &p, s.total_us)) return null;
    if (!appendBytes(out, &p, "\tmem_bytes=")) return null;
    if (!appendU64(out, &p, s.mem_bytes)) return null;
    return out[0..p];
}

fn keyValue(tok: []const u8, key: []const u8, val: *[]const u8) bool {
    if (tok.len <= key.len) return false;
    if (tok[key.len] != '=') return false;
    var i: usize = 0;
    while (i < key.len) : (i += 1) {
        if (tok[i] != key[i]) return false;
    }
    val.* = tok[key.len + 1 ..];
    return validValue(val.*);
}

fn parseDecU64(s: []const u8, out: *u64) bool {
    if (s.len == 0) return false;
    if (s.len > 1 and s[0] == '0') return false;
    var v: u64 = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c < '0' or c > '9') return false;
        const d: u64 = @intCast(u64, c - '0');
        if (v > 1844674407370955161) return false;
        if (v == 1844674407370955161 and d > 5) return false;
        v = v * 10 + d;
    }
    out.* = v;
    return true;
}

fn parseDecU32(s: []const u8, out: *u32) bool {
    if (s.len == 0) return false;
    if (s.len > 1 and s[0] == '0') return false;
    var v: u64 = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c < '0' or c > '9') return false;
        const d: u64 = @intCast(u64, c - '0');
        if (v > 429496729) return false;
        if (v == 429496729 and d > 5) return false;
        v = v * 10 + d;
    }
    out.* = @intCast(u32, v);
    return true;
}

pub fn parseLine(line: []const u8, out: *Sample) bool {
    var toks: [FIELD_COUNT][]const u8 = undefined;
    var n: usize = 0;
    var start: usize = 0;
    var i: usize = 0;
    while (i <= line.len) : (i += 1) {
        if (i == line.len or line[i] == '\t') {
            if (i == start) return false;
            if (n >= FIELD_COUNT) return false;
            toks[n] = line[start..i];
            n += 1;
            if (i == line.len) break;
            start = i + 1;
        }
    }
    if (n != FIELD_COUNT) return false;
    if (!strEq(toks[0], "PRESENT_METRIC")) return false;
    if (!strEq(toks[1], "version=2")) return false;

    var mode: []const u8 = undefined;
    var scenario: []const u8 = undefined;
    var app: []const u8 = undefined;
    var hardware: []const u8 = undefined;
    var presenter: []const u8 = undefined;
    var fallback_s: []const u8 = undefined;
    var num: []const u8 = undefined;

    if (!keyValue(toks[2], "mode", &mode)) return false;
    if (!validMode(mode)) return false;
    if (!keyValue(toks[3], "scenario", &scenario)) return false;
    var parse_sc: Scenario = undefined;
    if (!scenarioFromName(scenario, &parse_sc)) return false;
    if (!keyValue(toks[4], "app", &app)) return false;
    if (!keyValue(toks[5], "hardware", &hardware)) return false;
    if (!keyValue(toks[6], "presenter", &presenter)) return false;
    if (!validPresenter(presenter)) return false;
    if (!keyValue(toks[7], "fallback", &fallback_s)) return false;
    var fallback = false;
    if (strEq(fallback_s, "1")) {
        fallback = true;
    } else if (!strEq(fallback_s, "0")) {
        return false;
    }

    var s = Sample{
        .mode = mode,
        .scenario = scenario,
        .app = app,
        .hardware = hardware,
        .presenter = presenter,
        .fallback = fallback,
        .cells = 0,
        .runs = 0,
        .presents = 0,
        .skips = 0,
        .glyph_blits = 0,
        .glyph_hits = 0,
        .glyph_misses = 0,
        .fills = 0,
        .scroll_us = 0,
        .paint_us = 0,
        .present_us = 0,
        .total_us = 0,
        .mem_bytes = 0,
    };

    if (!keyValue(toks[8], "cells", &num)) return false;
    if (!parseDecU32(num, &s.cells)) return false;
    if (!keyValue(toks[9], "runs", &num)) return false;
    if (!parseDecU32(num, &s.runs)) return false;
    if (!keyValue(toks[10], "presents", &num)) return false;
    if (!parseDecU32(num, &s.presents)) return false;
    if (!keyValue(toks[11], "skips", &num)) return false;
    if (!parseDecU32(num, &s.skips)) return false;
    if (!keyValue(toks[12], "glyph_blits", &num)) return false;
    if (!parseDecU32(num, &s.glyph_blits)) return false;
    if (!keyValue(toks[13], "glyph_hits", &num)) return false;
    if (!parseDecU32(num, &s.glyph_hits)) return false;
    if (!keyValue(toks[14], "glyph_misses", &num)) return false;
    if (!parseDecU32(num, &s.glyph_misses)) return false;
    if (!keyValue(toks[15], "fills", &num)) return false;
    if (!parseDecU32(num, &s.fills)) return false;
    if (!keyValue(toks[16], "scroll_us", &num)) return false;
    if (!parseDecU64(num, &s.scroll_us)) return false;
    if (!keyValue(toks[17], "paint_us", &num)) return false;
    if (!parseDecU64(num, &s.paint_us)) return false;
    if (!keyValue(toks[18], "present_us", &num)) return false;
    if (!parseDecU64(num, &s.present_us)) return false;
    if (!keyValue(toks[19], "total_us", &num)) return false;
    if (!parseDecU64(num, &s.total_us)) return false;
    if (!keyValue(toks[20], "mem_bytes", &num)) return false;
    if (!parseDecU64(num, &s.mem_bytes)) return false;

    out.* = s;
    return true;
}

pub fn ticksToUs(delta: u64, freq: u64) u64 {
    if (freq == 0) return 0;
    const secs = delta / freq;
    const rem = delta % freq;
    return secs * 1000000 + (rem * 1000000) / freq;
}

pub fn hashBytes(data: []const u8) u32 {
    var h: u32 = 2166136261;
    var i: usize = 0;
    while (i < data.len) : (i += 1) {
        h = (h ^ @intCast(u32, data[i])) *% 16777619;
    }
    return h;
}

// --- Pure deterministic scenario model ------------------------------------

pub const MODEL_COLS: u32 = 64;
pub const MODEL_ROWS: u32 = 20;
pub const EDIT_ROW: u32 = 5;
pub const EDIT_X: u32 = 2;
pub const EDIT_COL: u32 = 8;
pub const EDIT_WIDTH: u32 = 48;
pub const SCROLL_X: u32 = 2;
pub const SCROLL_Y: u32 = 2;
pub const SCROLL_W: u32 = 60;
pub const SCROLL_H: u32 = 10;
pub const SCROLL_DY: u32 = 3;
pub const MODEL_PX_W: u32 = 240;
pub const MODEL_PX_H: u32 = 120;
pub const MODEL_IMG_W: u32 = 320;
pub const MODEL_IMG_H: u32 = 240;

pub const ModelCell = struct {
    ch: u8,
    fg: u8,
    bg: u8,
};

pub const ModelOutcome = struct {
    cells: u32,
    runs: u32,
    presents: u32,
    skips: u32,
    fills: u32,
    hash: u32,
};

pub fn headerText() []const u8 {
    return "z98 present_bench legacy";
}

pub fn statusBaseText() []const u8 {
    return "status: ready";
}

pub fn docLine(row: u32) []const u8 {
    if (row == 2) return "doc 02: deterministic legacy cell surface";
    if (row == 3) return "doc 03: 0123456789 ABCDEFGHIJKLMNOPQRSTUVWXYZ";
    if (row == 4) return "doc 04: the quick brown fox jumps over the lazy dog";
    if (row == 5) return "edit: ";
    if (row == 6) return "doc 06: cell diff runs and presents";
    if (row == 7) return "doc 07: scroll equivalence checks";
    if (row == 8) return "doc 08: theme cycle keeps grid identical";
    if (row == 9) return "doc 09: idle frames skip clean presents";
    if (row == 10) return "doc 10: deterministic hash payload";
    if (row == 11) return "doc 11: preserved legacy behavior";
    return "";
}

pub fn typingChar(frame: u32) u8 {
    const pattern: []const u8 = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ";
    const idx: u32 = (frame + frame / EDIT_WIDTH) % 36;
    return pattern[@intCast(usize, idx)];
}

pub fn typingCol(frame: u32) u32 {
    return EDIT_COL + (frame % EDIT_WIDTH);
}

pub fn themeForFrame(frame: u32) u8 {
    return @intCast(u8, frame % 3);
}

pub const MOUSE_X0: u32 = 4;
pub const MOUSE_Y0: u32 = 3;
pub const MOUSE_SPAN_X: u32 = 40;
pub const MOUSE_SPAN_Y: u32 = 12;

pub fn mouseMoveCell(frame: u32, x: *u32, y: *u32) void {
    x.* = MOUSE_X0 + (frame % MOUSE_SPAN_X);
    y.* = MOUSE_Y0 + ((frame / 5) % MOUSE_SPAN_Y);
}

pub fn fullStatusText(frame: u32, out: []u8) []const u8 {
    var p: usize = 0;
    if (!appendBytes(out, &p, "status: full f=")) return out[0..0];
    if (!appendU32(out, &p, frame)) return out[0..0];
    return out[0..p];
}

pub fn scrollLineText(frame: u32, slot: u32, out: []u8) []const u8 {
    var p: usize = 0;
    if (!appendBytes(out, &p, "scroll f=")) return out[0..0];
    if (!appendU32(out, &p, frame)) return out[0..0];
    if (!appendBytes(out, &p, " slot=")) return out[0..0];
    if (!appendU32(out, &p, slot)) return out[0..0];
    if (!appendBytes(out, &p, " deterministic line")) return out[0..0];
    return out[0..p];
}

fn cellIndex(cols: u32, x: u32, y: u32) usize {
    return @intCast(usize, y * cols + x);
}

pub fn modelClear(cells: []ModelCell, cols: u32, rows: u32, fg: u8, bg: u8) void {
    const n: usize = @intCast(usize, cols * rows);
    var i: usize = 0;
    while (i < n) : (i += 1) {
        cells[i] = ModelCell{ .ch = ' ', .fg = fg, .bg = bg };
    }
}

pub fn modelFillRect(cells: []ModelCell, cols: u32, rows: u32,
    x: u32, y: u32, w: u32, h: u32, fg: u8, bg: u8) void {
    if (x >= cols or y >= rows) return;
    var x1: u32 = x + w;
    if (x1 > cols) x1 = cols;
    var y1: u32 = y + h;
    if (y1 > rows) y1 = rows;
    if (x1 <= x or y1 <= y) return;
    var yy: u32 = y;
    while (yy < y1) : (yy += 1) {
        var xx: u32 = x;
        while (xx < x1) : (xx += 1) {
            cells[cellIndex(cols, xx, yy)] =
                ModelCell{ .ch = ' ', .fg = fg, .bg = bg };
        }
    }
}

pub fn modelWriteText(cells: []ModelCell, cols: u32, rows: u32,
    x: u32, y: u32, text: []const u8, fg: u8, bg: u8) void {
    if (x >= cols or y >= rows) return;
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        const xx: u32 = x + @intCast(u32, i);
        if (xx >= cols) break;
        cells[cellIndex(cols, xx, y)] =
            ModelCell{ .ch = text[i], .fg = fg, .bg = bg };
    }
}

pub fn modelBase(cells: []ModelCell, cols: u32, rows: u32) void {
    modelClear(cells, cols, rows, 7, 0);
    modelFillRect(cells, cols, rows, 0, 0, cols, 1, 0, 1);
    modelWriteText(cells, cols, rows, 1, 0, headerText(), 0, 1);
    var row: u32 = 2;
    while (row <= 11) : (row += 1) {
        modelWriteText(cells, cols, rows, 2, row, docLine(row), 7, 0);
    }
    modelFillRect(cells, cols, rows, 0, 19, cols, 1, 0, 7);
    modelWriteText(cells, cols, rows, 1, 19, statusBaseText(), 0, 7);
}

pub fn modelFullFrame(cells: []ModelCell, cols: u32, rows: u32, frame: u32) void {
    modelClear(cells, cols, rows, 7, 0);
    modelFillRect(cells, cols, rows, 0, 0, cols, 1, 0, 1);
    modelWriteText(cells, cols, rows, 1, 0, headerText(), 0, 1);
    var row: u32 = 2;
    while (row <= 11) : (row += 1) {
        modelWriteText(cells, cols, rows, 2, row, docLine(row), 7, 0);
    }
    modelFillRect(cells, cols, rows, 0, 19, cols, 1, 0, 7);
    var sbuf: [80]u8 = undefined;
    const st = fullStatusText(frame, sbuf[0..]);
    modelWriteText(cells, cols, rows, 1, 19, st, 0, 7);
}

pub fn modelTypingFrame(cells: []ModelCell, cols: u32, rows: u32, frame: u32) bool {
    const col = typingCol(frame);
    if (col >= cols or EDIT_ROW >= rows) return false;
    const ch = typingChar(frame);
    const idx = cellIndex(cols, col, EDIT_ROW);
    if (cells[idx].ch == ch) return false;
    cells[idx] = ModelCell{ .ch = ch, .fg = 14, .bg = 0 };
    return true;
}

pub fn modelScrollFrame(cells: []ModelCell, cols: u32, rows: u32, frame: u32) void {
    var rr: u32 = 0;
    while (rr + SCROLL_DY < SCROLL_H) : (rr += 1) {
        var xx: u32 = 0;
        while (xx < SCROLL_W) : (xx += 1) {
            const dx = SCROLL_X + xx;
            const dy = SCROLL_Y + rr;
            const sy = dy + SCROLL_DY;
            if (dx < cols and dy < rows and sy < rows) {
                cells[cellIndex(cols, dx, dy)] = cells[cellIndex(cols, dx, sy)];
            }
        }
    }
    rr = SCROLL_H - SCROLL_DY;
    while (rr < SCROLL_H) : (rr += 1) {
        var xx: u32 = 0;
        while (xx < SCROLL_W) : (xx += 1) {
            const dx = SCROLL_X + xx;
            const dy = SCROLL_Y + rr;
            if (dx < cols and dy < rows) {
                cells[cellIndex(cols, dx, dy)] =
                    ModelCell{ .ch = ' ', .fg = 0, .bg = 0 };
            }
        }
    }
    var slot: u32 = 0;
    while (slot < SCROLL_DY) : (slot += 1) {
        var lbuf: [80]u8 = undefined;
        const line = scrollLineText(frame, slot, lbuf[0..]);
        const row = SCROLL_Y + SCROLL_H - SCROLL_DY + slot;
        modelWriteText(cells, cols, rows, SCROLL_X, row, line, 14, 0);
    }
}

pub fn modelCellDumpGrid(cells: []const ModelCell, cols: u32, rows: u32, out: []u8) ?[]const u8 {
    var p: usize = 0;
    var y: u32 = 0;
    while (y < rows) : (y += 1) {
        const row_start = p;
        var x: u32 = 0;
        while (x < cols) : (x += 1) {
            if (p >= out.len) return null;
            out[p] = cells[cellIndex(cols, x, y)].ch;
            p += 1;
        }
        while (p > row_start and out[p - 1] == ' ') p -= 1;
        if (p >= out.len) return null;
        out[p] = '\n';
        p += 1;
    }
    return out[0..p];
}

// --- Pure deterministic pixel model ---------------------------------------

pub fn pixelImageIndex(x: u32, y: u32) u8 {
    const a: u32 = x * 7 + y * 13 + ((x / 5) ^ (y / 7));
    return @intCast(u8, a & 15);
}

pub fn pixelLutColor(k: u8) u16 {
    const v: u32 = @intCast(u32, k & 15);
    const r: u32 = (v * 3 + 1) & 31;
    const g: u32 = (v * 5 + 2) & 63;
    const b: u32 = (v * 7 + 3) & 31;
    return @intCast(u16, (r << 11) | (g << 5) | b);
}

pub fn pixelPanOffsets(frame: u32, ox: *u32, oy: *u32) void {
    const span_x: u32 = MODEL_IMG_W - MODEL_PX_W + 1;
    const span_y: u32 = MODEL_IMG_H - MODEL_PX_H + 1;
    ox.* = ((frame % span_x) * 3) % span_x;
    oy.* = ((frame % span_y) * 2) % span_y;
}

pub fn pixelScaleParams(frame: u32, scale: *u32, ox: *u32, oy: *u32) void {
    const s: u32 = 1 + (frame % 4);
    const sw: u32 = MODEL_PX_W / s;
    const sh: u32 = MODEL_PX_H / s;
    const span_x: u32 = MODEL_IMG_W - sw + 1;
    const span_y: u32 = MODEL_IMG_H - sh + 1;
    scale.* = s;
    ox.* = ((frame % span_x) * 5) % span_x;
    oy.* = ((frame % span_y) * 3) % span_y;
}

fn hashPixel(color: u16, h_in: u32) u32 {
    var h = h_in;
    h = (h ^ @intCast(u32, color & 255)) *% 16777619;
    h = (h ^ @intCast(u32, (color >> 8) & 255)) *% 16777619;
    return h;
}

pub fn modelPixelOutcome(scenario: Scenario, frames: u32) ModelOutcome {
    var out = ModelOutcome{
        .cells = 0,
        .runs = 0,
        .presents = frames,
        .skips = 0,
        .fills = 0,
        .hash = 2166136261,
    };
    if (scenario != .pixel_pan and scenario != .pixel_scale) return out;
    const last: u32 = if (frames == 0) 0 else frames - 1;
    var h: u32 = 2166136261;
    var y: u32 = 0;
    if (scenario == .pixel_pan) {
        var ox: u32 = 0;
        var oy: u32 = 0;
        pixelPanOffsets(last, &ox, &oy);
        while (y < MODEL_PX_H) : (y += 1) {
            var x: u32 = 0;
            while (x < MODEL_PX_W) : (x += 1) {
                const idx = pixelImageIndex(ox + x, oy + y);
                h = hashPixel(pixelLutColor(idx), h);
            }
        }
    } else {
        var scale: u32 = 1;
        var ox: u32 = 0;
        var oy: u32 = 0;
        pixelScaleParams(last, &scale, &ox, &oy);
        while (y < MODEL_PX_H) : (y += 1) {
            var x: u32 = 0;
            const sy = oy + y / scale;
            while (x < MODEL_PX_W) : (x += 1) {
                const sx = ox + x / scale;
                const idx = pixelImageIndex(sx, sy);
                h = hashPixel(pixelLutColor(idx), h);
            }
        }
    }
    out.hash = h;
    return out;
}

pub fn modelCellOutcome(scenario: Scenario, frames: u32, cells: []ModelCell) ModelOutcome {
    if (scenarioIsPixel(scenario)) return modelPixelOutcome(scenario, frames);
    const cols = MODEL_COLS;
    const rows = MODEL_ROWS;
    const needed: usize = @intCast(usize, cols * rows);
    if (cells.len < needed) {
        return ModelOutcome{
            .cells = 0, .runs = 0, .presents = 0,
            .skips = 0, .fills = 0, .hash = 0,
        };
    }

    var out = ModelOutcome{
        .cells = 0,
        .runs = 0,
        .presents = 0,
        .skips = 0,
        .fills = 0,
        .hash = 0,
    };
    if (scenario == .cell_typing) {
        modelBase(cells, cols, rows);
        var f: u32 = 0;
        while (f < frames) : (f += 1) {
            if (modelTypingFrame(cells, cols, rows, f)) {
                out.cells += 1;
                out.runs += 1;
                out.presents += 1;
            } else {
                out.skips += 1;
            }
        }
    } else if (scenario == .cell_mouse_move) {
        modelBase(cells, cols, rows);
        var mx: u32 = 0;
        var my: u32 = 0;
        var f: u32 = 0;
        while (f < frames) : (f += 1) {
            mouseMoveCell(f, &mx, &my);
        }
        out.skips = frames;
    } else if (scenario == .cell_idle) {
        modelBase(cells, cols, rows);
        out.skips = frames;
    } else if (scenario == .cell_scroll) {
        modelBase(cells, cols, rows);
        var f: u32 = 0;
        while (f < frames) : (f += 1) {
            modelScrollFrame(cells, cols, rows, f);
            out.cells += SCROLL_W * SCROLL_DY;
            out.runs += SCROLL_DY;
            out.fills += SCROLL_DY;
            out.presents += 1;
        }
    } else if (scenario == .cell_full) {
        var f: u32 = 0;
        while (f < frames) : (f += 1) {
            modelFullFrame(cells, cols, rows, f);
            out.cells += cols * rows;
            out.runs += 12;
            out.fills += 11;
            out.presents += 1;
        }
    } else if (scenario == .cell_theme) {
        var f: u32 = 0;
        while (f < frames) : (f += 1) {
            modelBase(cells, cols, rows);
            out.cells += cols * rows;
            out.runs += 12;
            out.fills += 11;
            out.presents += 1;
        }
    }

    var dumpbuf: [1408]u8 = undefined;
    const dump = modelCellDumpGrid(cells, cols, rows, dumpbuf[0..]) orelse return out;
    out.hash = hashBytes(dump);
    return out;
}
