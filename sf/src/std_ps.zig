// std_ps.zig — Z98 std lib L5: pure Level 2 text PostScript renderer
// (P5-M4D design §6.9).
//
// Pure renderer: caller-provided buffers, no allocation, no files, no sockets,
// no app state. `sf/src/std.zig` is NOT modified (L5 modules are imported by
// path).
//
//   psBegin(page, out) ?usize
//       write the Level 2 header, a BoundingBox from the page size, and select
//       Courier at `page.font_size_pt`. Returns the bytes written, or null for
//       a short output buffer.
//   psText(page, x_cells, y_cells, text, out) ?usize
//       write one `moveto` / `show` line. `x_cells`/`y_cells` are top-left cell
//       coordinates: `x = x_cells * cell_w_pt` and
//       `y = height_pt - (y_cells + 1) * cell_h_pt`, so the baseline sits on
//       the bottom edge of the addressed cell. `(`, `)`, and `\` are escaped
//       with a backslash. Returns the bytes written, or null for a short
//       output buffer.
//   psEnd(out) ?usize
//       write `showpage`, the trailer, and `%%EOF`. Returns the bytes written,
//       or null for a short output buffer.
//
// Every function writes from the start of `out` and returns its byte count, so
// a caller appends by passing the unused tail of its buffer (`out[used..]`).

pub const PsPage = struct {
    width_pt: u32,
    height_pt: u32,
    cell_w_pt: u32,
    cell_h_pt: u32,
    font_size_pt: u32,
};

fn writeByte(out: []u8, pos: *usize, b: u8) bool {
    if (pos.* >= out.len) return false;
    out[pos.*] = b;
    pos.* += 1;
    return true;
}

fn writeBytes(out: []u8, pos: *usize, bytes: []const u8) bool {
    if (pos.* > out.len) return false;
    if (bytes.len > out.len - pos.*) return false;
    var i: usize = 0;
    while (i < bytes.len) : (i += 1) {
        out[pos.* + i] = bytes[i];
    }
    pos.* += bytes.len;
    return true;
}

fn writeU32(out: []u8, pos: *usize, v: u32) bool {
    var tmp: [10]u8 = undefined;
    var len: usize = 0;
    var x: u32 = v;
    if (x == 0) {
        tmp[0] = '0';
        len = 1;
    } else {
        while (x > 0) {
            tmp[len] = '0' + @intCast(u8, x % 10);
            len += 1;
            x = x / 10;
        }
    }
    if (pos.* > out.len) return false;
    if (len > out.len - pos.*) return false;
    var i: usize = 0;
    while (i < len) : (i += 1) {
        out[pos.* + i] = tmp[len - 1 - i];
    }
    pos.* += len;
    return true;
}

pub fn psBegin(page: PsPage, out: []u8) ?usize {
    var pos: usize = 0;
    if (!writeBytes(out, &pos, "%!PS-Adobe-3.0\n%%BoundingBox: 0 0 ")) return null;
    if (!writeU32(out, &pos, page.width_pt)) return null;
    if (!writeByte(out, &pos, ' ')) return null;
    if (!writeU32(out, &pos, page.height_pt)) return null;
    if (!writeBytes(out, &pos, "\n%%Pages: 1\n%%EndComments\n/Courier findfont ")) return null;
    if (!writeU32(out, &pos, page.font_size_pt)) return null;
    if (!writeBytes(out, &pos, " scalefont setfont\n")) return null;
    return pos;
}

pub fn psText(page: PsPage, x_cells: u32, y_cells: u32, text: []const u8, out: []u8) ?usize {
    const x_pt = x_cells * page.cell_w_pt;
    const y_pt = page.height_pt - (y_cells + 1) * page.cell_h_pt;

    var pos: usize = 0;
    if (!writeU32(out, &pos, x_pt)) return null;
    if (!writeByte(out, &pos, ' ')) return null;
    if (!writeU32(out, &pos, y_pt)) return null;
    if (!writeBytes(out, &pos, " moveto\n(")) return null;

    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        const c = text[i];
        if (c == '(' or c == ')' or c == '\\') {
            if (!writeByte(out, &pos, '\\')) return null;
        }
        if (!writeByte(out, &pos, c)) return null;
    }

    if (!writeBytes(out, &pos, ") show\n")) return null;
    return pos;
}

pub fn psEnd(out: []u8) ?usize {
    var pos: usize = 0;
    if (!writeBytes(out, &pos, "showpage\n%%Trailer\n%%EOF\n")) return null;
    return pos;
}
