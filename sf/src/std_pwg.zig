// std_pwg.zig — Z98 std lib L5: pure PWG Raster encoder (P5-M4D design §6.10).
//
// Pure encoder: caller-provided buffers, no allocation, no files, no sockets,
// no app state. `sf/src/std.zig` is NOT modified (L5 modules are imported by
// path).
//
//   PwgPage{ width, height, dpi }
//       8-bit sRGB page geometry. `dpi` must be 600. `width`/`height` are in
//       pixels and are bounded by 5100x6600.
//   pwgHeader(page, out) usize
//       write the 1796-byte PWG 5102.4 page header. Returns 1796, or 0 for an
//       invalid page or a short output buffer.
//   pwgRow(page, row, rgb, out) usize
//       encode one 8-bit sRGB row as PWG page bitmap data: the 1-byte line
//       repetition count (always 0 here, one line) followed by the
//       PackBits-like run-length encoding from PWG 5102.4 §4.4. `rgb.len` must
//       be `width * 3`. Returns the bytes written, or 0 for an invalid
//       page/row/row length or a short output buffer.
//
// A PWG Raster file starts with the 4-byte synchronization word "RaS2"
// (0x52,0x61,0x53,0x32) before the first page header. That stream signature is
// outside this page encoder; the caller writes it once per file. Every function
// writes from the start of `out` and returns its byte count, so a caller appends
// by passing the unused tail of its buffer (`out[used..]`).
//
// The header and rows are deterministic: integers are network byte order,
// reserved fields are zero, and `pwgRow` always emits line repetition count 0
// so rows can be streamed in any order without a full-page buffer.

pub const PwgPage = struct {
    width: u32,
    height: u32,
    dpi: u32,
};

const header_size: usize = 1796;
const max_width: u32 = 5100;
const max_height: u32 = 6600;
const required_dpi: u32 = 600;
const pixel_bytes: usize = 3;

fn putU32(out: []u8, pos: usize, v: u32) void {
    out[pos] = @intCast(u8, (v >> 24) & 0xff);
    out[pos + 1] = @intCast(u8, (v >> 16) & 0xff);
    out[pos + 2] = @intCast(u8, (v >> 8) & 0xff);
    out[pos + 3] = @intCast(u8, v & 0xff);
}

fn putCString(out: []u8, pos: usize, s: []const u8) void {
    var i: usize = 0;
    while (i < 64) : (i += 1) out[pos + i] = 0;
    i = 0;
    while (i < s.len and i < 63) : (i += 1) out[pos + i] = s[i];
}

fn pageOk(page: PwgPage) bool {
    if (page.dpi != required_dpi) return false;
    if (page.width == 0 or page.width > max_width) return false;
    if (page.height == 0 or page.height > max_height) return false;
    return true;
}

fn pixelEq(rgb: []const u8, a: usize, b: usize) bool {
    return rgb[a] == rgb[b] and rgb[a + 1] == rgb[b + 1] and rgb[a + 2] == rgb[b + 2];
}

pub fn pwgHeader(page: PwgPage, out: []u8) usize {
    if (!pageOk(page)) return 0;
    if (out.len < header_size) return 0;

    var i: usize = 0;
    while (i < header_size) : (i += 1) out[i] = 0;

    // Standard page device fields (PWG 5102.4 table 1).
    putCString(out, 0, "PwgRaster");
    putU32(out, 276, page.dpi); // HWResolution[0]
    putU32(out, 280, page.dpi); // HWResolution[1]
    putU32(out, 340, 1); // NumCopies
    putU32(out, 352, page.width * 72 / page.dpi); // PageSize[0] in points
    putU32(out, 356, page.height * 72 / page.dpi); // PageSize[1] in points
    putU32(out, 372, page.width); // Width
    putU32(out, 376, page.height); // Height
    putU32(out, 384, 8); // BitsPerColor
    putU32(out, 388, 24); // BitsPerPixel
    putU32(out, 392, page.width * 3); // BytesPerLine
    putU32(out, 396, 0); // ColorOrder: chunky
    putU32(out, 400, 19); // ColorSpace: sRGB
    putU32(out, 420, 3); // NumColors
    putU32(out, 452, 1); // TotalPageCount
    putU32(out, 456, 1); // CrossFeedTransform: normal
    putU32(out, 460, 1); // FeedTransform: normal
    putU32(out, 480, 0x00ffffff); // AlternatePrimary: white
    return header_size;
}

pub fn pwgRow(page: PwgPage, row: u32, rgb: []const u8, out: []u8) usize {
    if (!pageOk(page)) return 0;
    if (row >= page.height) return 0;

    const bytes_per_line: usize = @intCast(usize, page.width) * pixel_bytes;
    if (rgb.len != bytes_per_line) return 0;
    if (out.len < 1) return 0;

    var pos: usize = 0;
    out[pos] = 0; // line repetition count: one line
    pos += 1;

    const end: usize = bytes_per_line;
    const last: usize = end - pixel_bytes;
    var ptr: usize = 0;

    while (ptr < end) {
        const start = ptr;
        ptr += pixel_bytes;

        if (ptr == end) {
            if (pos + 1 + pixel_bytes > out.len) return 0;
            out[pos] = 0;
            pos += 1;
            out[pos] = rgb[start];
            out[pos + 1] = rgb[start + 1];
            out[pos + 2] = rgb[start + 2];
            pos += pixel_bytes;
        } else if (pixelEq(rgb, start, ptr)) {
            var count: usize = 2;
            while (count < 128 and ptr < last) {
                if (!pixelEq(rgb, ptr, ptr + pixel_bytes)) break;
                count += 1;
                ptr += pixel_bytes;
            }
            if (pos + 1 + pixel_bytes > out.len) return 0;
            out[pos] = @intCast(u8, count - 1);
            pos += 1;
            out[pos] = rgb[ptr];
            out[pos + 1] = rgb[ptr + 1];
            out[pos + 2] = rgb[ptr + 2];
            pos += pixel_bytes;
            ptr += pixel_bytes;
        } else {
            var count: usize = 1;
            while (count < 128 and ptr < last) {
                if (pixelEq(rgb, ptr, ptr + pixel_bytes)) break;
                count += 1;
                ptr += pixel_bytes;
            }
            if (ptr >= last and count < 128) {
                count += 1;
                ptr += pixel_bytes;
            }
            const run_bytes = count * pixel_bytes;
            if (pos + 1 + run_bytes > out.len) return 0;
            out[pos] = @intCast(u8, (257 - count) & 0xff);
            pos += 1;
            var i: usize = 0;
            while (i < run_bytes) : (i += 1) out[pos + i] = rgb[start + i];
            pos += run_bytes;
        }
    }

    return pos;
}
