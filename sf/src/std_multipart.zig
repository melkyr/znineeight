const St = enum(u8) {
    start = 0,
    headers = 1,
    data = 2,
    done = 3,
    malformed = 4,
};

const MAX_BOUNDARY: usize = 70;
const MAX_PARTS: usize = 8;
const MAX_PART_HEADERS: usize = 8192;


pub const MpEvent = enum(u8) {
    need_more,
    part_begin,
    part_data,
    part_end,
    done,
    malformed,
};

pub const Part = struct {
    name: [64]u8,
    name_len: usize,
    filename: [128]u8,
    filename_len: usize,
    content_type: [64]u8,
    ct_len: usize,
};

pub const MpState = struct {
    data: []const u8,
    part: Part,
    buf: []u8,
    bnd: [70]u8,
    bnd_len: usize,
    pattern_len: usize,
    shift: [256]u8,
    carry: [80]u8,
    carry_len: usize,
    carry_skip: usize,
    chunk: []const u8,
    pos: usize,
    header_len: usize,
    parts: usize,
    state: St,
};

fn emptyPart() Part {
    var p: Part = undefined;
    p.name_len = 0;
    p.filename_len = 0;
    p.ct_len = 0;
    return p;
}

fn lowerByte(c: u8) u8 {
    if (c >= 'A' and c <= 'Z') return c + @intCast(u8, 32);
    return c;
}

fn eqIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (lowerByte(a[i]) != lowerByte(b[i])) return false;
    }
    return true;
}

fn trimOws(s: []const u8) []const u8 {
    var a: usize = 0;
    while (a < s.len and (s[a] == ' ' or s[a] == '\t')) : (a += 1) {}
    var b: usize = s.len;
    while (b > a and (s[b - 1] == ' ' or s[b - 1] == '\t')) : (b -= 1) {}
    return s[a..b];
}

fn patByte(st: *const MpState, i: usize) u8 {
    if (i == 0) return '\r';
    if (i == 1) return '\n';
    if (i == 2) return '-';
    if (i == 3) return '-';
    return st.bnd[i - 4];
}

fn vlen(st: *const MpState) usize {
    return st.carry_len + (st.chunk.len - st.pos);
}

fn vb(st: *const MpState, idx: usize) u8 {
    if (idx < st.carry_len) return st.carry[idx];
    return st.chunk[st.pos + (idx - st.carry_len)];
}

pub fn init(buf: []u8, boundary: []const u8) MpState {
    var st: MpState = undefined;
    st.data = boundary[0..0];
    st.part = emptyPart();
    st.buf = buf;
    st.bnd_len = 0;
    st.pattern_len = 0;
    st.carry_len = 0;
    st.carry_skip = 0;
    st.chunk = boundary[0..0];
    st.pos = 0;
    st.header_len = 0;
    st.parts = 0;

    var i: usize = 0;
    while (i < 256) : (i += 1) st.shift[i] = 0;

    if (boundary.len > MAX_BOUNDARY) {
        st.state = St.malformed;
        return st;
    }

    st.bnd_len = boundary.len;
    st.pattern_len = 4 + boundary.len;
    i = 0;
    while (i < boundary.len) : (i += 1) st.bnd[i] = boundary[i];

    i = 0;
    while (i < 256) : (i += 1) st.shift[i] = @intCast(u8, st.pattern_len);
    i = 0;
    while (i + 1 < st.pattern_len) : (i += 1) {
        st.shift[patByte(&st, i)] = @intCast(u8, st.pattern_len - 1 - i);
    }

    st.state = St.start;
    return st;
}

fn matchPattern(st: *const MpState, start: usize) bool {
    var i: usize = 0;
    while (i < st.pattern_len) : (i += 1) {
        if (vb(st, start + i) != patByte(st, i)) return false;
    }
    return true;
}

fn matchToken(st: *const MpState, start: usize) bool {
    const n = st.pattern_len - 2;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        if (vb(st, start + i) != patByte(st, i + 2)) return false;
    }
    return true;
}

fn validTrail(st: *const MpState, g: usize) bool {
    const t0 = vb(st, g + st.pattern_len);
    const t1 = vb(st, g + st.pattern_len + 1);
    if (t0 == '-' and t1 == '-') return true;
    if (t0 == '\r' and t1 == '\n') return true;
    return false;
}

fn isFinalTrail(st: *const MpState, g: usize) bool {
    const t0 = vb(st, g + st.pattern_len);
    const t1 = vb(st, g + st.pattern_len + 1);
    return t0 == '-' and t1 == '-';
}

fn bmhFind(st: *const MpState, start: usize) usize {
    const n = st.chunk.len;
    const p = st.pattern_len;
    if (p == 0) return n;
    var i = start;
    while (i + p <= n) {
        var j: usize = p;
        var matched = true;
        while (j > 0) {
            j -= 1;
            if (st.chunk[i + j] != patByte(st, j)) {
                matched = false;
                break;
            }
        }
        if (matched) return i;
        i += @intCast(usize, st.shift[st.chunk[i + p - 1]]);
    }
    return n;
}

const FindRes = struct {
    found: bool,
    start: usize,
    unresolved: bool,
    unresolved_start: usize,
};

fn notFound() FindRes {
    var r: FindRes = undefined;
    r.found = false;
    r.start = 0;
    r.unresolved = false;
    r.unresolved_start = 0;
    return r;
}

fn foundAt(g: usize) FindRes {
    var r: FindRes = undefined;
    r.found = true;
    r.start = g;
    r.unresolved = false;
    r.unresolved_start = 0;
    return r;
}

fn unresolvedAt(g: usize) FindRes {
    var r: FindRes = undefined;
    r.found = false;
    r.start = 0;
    r.unresolved = true;
    r.unresolved_start = g;
    return r;
}

fn findDelim(st: *const MpState) FindRes {
    const total = vlen(st);

    var j: usize = 0;
    while (j < st.carry_len) : (j += 1) {
        if (j + st.pattern_len > total) return unresolvedAt(j);
        if (matchPattern(st, j)) {
            if (j + st.pattern_len + 2 > total) return unresolvedAt(j);
            if (validTrail(st, j)) return foundAt(j);
        }
    }

    var cpos = st.pos;
    while (cpos + st.pattern_len <= st.chunk.len) {
        const p = bmhFind(st, cpos);
        if (p + st.pattern_len > st.chunk.len) break;
        const g = st.carry_len + (p - st.pos);
        if (g + st.pattern_len + 2 > total) return unresolvedAt(g);
        if (validTrail(st, g)) return foundAt(g);
        cpos = p + 1;
    }

    return notFound();
}

fn shiftCarry(st: *MpState, n: usize) void {
    if (n == 0) return;
    var i: usize = 0;
    while (i + n < st.carry_len) : (i += 1) st.carry[i] = st.carry[i + n];
    st.carry_len -= n;
}

fn consumeN(st: *MpState, n: usize) void {
    var left = n;
    if (left <= st.carry_len) {
        shiftCarry(st, left);
        return;
    }
    left -= st.carry_len;
    st.carry_len = 0;
    st.pos += left;
}

fn emitBefore(st: *MpState, g: usize) MpEvent {
    if (g <= st.carry_len) {
        st.data = st.carry[0..g];
        st.carry_skip = g;
        return MpEvent.part_data;
    }
    if (st.carry_len > 0) {
        st.data = st.carry[0..st.carry_len];
        st.carry_len = 0;
        return MpEvent.part_data;
    }
    st.data = st.chunk[st.pos .. st.pos + g];
    st.pos += g;
    return MpEvent.part_data;
}

fn emitNoDelim(st: *MpState, has_unres: bool, unres: usize) MpEvent {
    const total = vlen(st);
    const keep = if (st.pattern_len > 0) st.pattern_len - 1 else 0;
    var retain: usize = 0;
    if (total > keep) retain = total - keep;
    if (has_unres and unres < retain) retain = unres;

    if (retain == 0) {
        var i: usize = 0;
        while (i < total) : (i += 1) st.carry[i] = vb(st, i);
        st.carry_len = total;
        st.pos = st.chunk.len;
        return MpEvent.need_more;
    }

    if (st.carry_len > 0) {
        if (retain >= st.carry_len) {
            st.data = st.carry[0..st.carry_len];
            st.carry_len = 0;
            return MpEvent.part_data;
        }
        st.data = st.carry[0..retain];
        st.carry_skip = retain;
        return MpEvent.part_data;
    }

    const n = retain;
    st.data = st.chunk[st.pos .. st.pos + n];
    const tail = st.chunk.len - (st.pos + n);
    var i: usize = 0;
    while (i < tail) : (i += 1) st.carry[i] = st.chunk[st.pos + n + i];
    st.carry_len = tail;
    st.pos = st.chunk.len;
    return MpEvent.part_data;
}

fn consumeDataDelim(st: *MpState) MpEvent {
    const final = isFinalTrail(st, 0);
    consumeN(st, st.pattern_len + 2);
    if (final) {
        st.state = St.done;
    } else {
        st.state = St.headers;
        st.header_len = 0;
    }
    return MpEvent.part_end;
}

fn advanceData(st: *MpState) MpEvent {
    const r = findDelim(st);
    if (r.found) {
        if (r.start > 0) return emitBefore(st, r.start);
        return consumeDataDelim(st);
    }
    return emitNoDelim(st, r.unresolved, r.unresolved_start);
}

fn retainStart(st: *MpState, from: usize) MpEvent {
    consumeN(st, from);
    const total = vlen(st);
    var i: usize = 0;
    while (i < total) : (i += 1) st.carry[i] = vb(st, i);
    st.carry_len = total;
    st.pos = st.chunk.len;
    return MpEvent.need_more;
}

fn advanceStart(st: *MpState) MpEvent {
    const total = vlen(st);
    const token_len = st.pattern_len - 2;

    var s: usize = 0;
    while (s < total) : (s += 1) {
        if (s + token_len > total) return retainStart(st, s);
        if (matchToken(st, s)) {
            if (s + token_len + 2 > total) return retainStart(st, s);
            const t0 = vb(st, s + token_len);
            const t1 = vb(st, s + token_len + 1);
            const final = t0 == '-' and t1 == '-';
            const regular = t0 == '\r' and t1 == '\n';
            if (final or regular) {
                consumeN(st, s);
                consumeN(st, token_len + 2);
                if (final) {
                    st.state = St.done;
                    return MpEvent.done;
                }
                st.state = St.headers;
                st.header_len = 0;
                return advanceHeaders(st);
            }
        }
    }

    return retainStart(st, total);
}

fn readQuoted(src: []const u8, i: *usize, dst: [*]u8, dlen: *usize, cap: usize) bool {
    var n: usize = 0;
    while (i.* < src.len) {
        const c = src[i.*];
        i.* += 1;
        if (c == '"') {
            dlen.* = n;
            return true;
        }
        if (c == '\\') {
            if (i.* >= src.len) return false;
            const e = src[i.*];
            i.* += 1;
            if (n >= cap) return false;
            dst[n] = e;
            n += 1;
        } else {
            if (n >= cap) return false;
            dst[n] = c;
            n += 1;
        }
    }
    return false;
}

fn skipQuoted(src: []const u8, i: *usize) bool {
    while (i.* < src.len) {
        const c = src[i.*];
        i.* += 1;
        if (c == '"') return true;
        if (c == '\\') {
            if (i.* >= src.len) return false;
            i.* += 1;
        }
    }
    return false;
}

fn copyParam(dst: [*]u8, dlen: *usize, cap: usize, val: []const u8) bool {
    if (val.len > cap) return false;
    var i: usize = 0;
    while (i < val.len) : (i += 1) dst[i] = val[i];
    dlen.* = val.len;
    return true;
}

fn parseContentDisposition(st: *MpState, value: []const u8) bool {
    var i: usize = 0;
    while (i < value.len) {
        while (i < value.len and value[i] != ';') : (i += 1) {}
        if (i >= value.len) break;
        i += 1;
        while (i < value.len and (value[i] == ' ' or value[i] == '\t')) : (i += 1) {}

        const ns = i;
        while (i < value.len and value[i] != '=' and value[i] != ';') : (i += 1) {}
        const name = trimOws(value[ns..i]);
        if (i >= value.len or value[i] != '=') continue;
        i += 1;
        while (i < value.len and (value[i] == ' ' or value[i] == '\t')) : (i += 1) {}

        const is_name = eqIgnoreCase(name, "name");
        const is_fn = eqIgnoreCase(name, "filename");

        if (i < value.len and value[i] == '"') {
            i += 1;
            if (is_name) {
                if (!readQuoted(value, &i, &st.part.name[0], &st.part.name_len, 64)) return false;
            } else if (is_fn) {
                if (!readQuoted(value, &i, &st.part.filename[0], &st.part.filename_len, 128)) return false;
            } else {
                if (!skipQuoted(value, &i)) return false;
            }
        } else {
            const vs = i;
            while (i < value.len and value[i] != ';') : (i += 1) {}
            const val = trimOws(value[vs..i]);
            if (is_name) {
                if (!copyParam(&st.part.name[0], &st.part.name_len, 64, val)) return false;
            } else if (is_fn) {
                if (!copyParam(&st.part.filename[0], &st.part.filename_len, 128, val)) return false;
            }
        }
    }
    return true;
}

fn parseHeaderLine(st: *MpState, line: []const u8) bool {
    if (line.len == 0) return true;
    var colon: usize = 0;
    while (colon < line.len and line[colon] != ':') : (colon += 1) {}
    if (colon == 0 or colon >= line.len) return false;
    const name = line[0..colon];
    const value = trimOws(line[colon + 1 ..]);
    if (eqIgnoreCase(name, "content-disposition")) return parseContentDisposition(st, value);
    if (eqIgnoreCase(name, "content-type")) {
        if (value.len > 64) return false;
        var i: usize = 0;
        while (i < value.len) : (i += 1) st.part.content_type[i] = value[i];
        st.part.ct_len = value.len;
    }
    return true;
}

fn parseHeaders(st: *MpState, block_len: usize) bool {
    st.part = emptyPart();
    var pos: usize = 0;
    while (pos < block_len) {
        var e = pos;
        while (e + 1 < block_len) : (e += 1) {
            if (st.buf[e] == '\r' and st.buf[e + 1] == '\n') break;
        }
        var line_end = e;
        if (e + 1 >= block_len) line_end = block_len;
        if (!parseHeaderLine(st, st.buf[pos..line_end])) return false;
        if (e + 1 >= block_len) {
            pos = block_len;
        } else {
            pos = e + 2;
        }
    }
    return true;
}

fn advanceHeaders(st: *MpState) MpEvent {
    var i = st.pos;
    while (i < st.chunk.len) : (i += 1) {
        if (st.header_len >= st.buf.len or st.header_len >= MAX_PART_HEADERS) {
            st.state = St.malformed;
            return MpEvent.malformed;
        }
        st.buf[st.header_len] = st.chunk[i];
        st.header_len += 1;
        if (st.header_len >= 4) {
            const n = st.header_len;
            if (st.buf[n - 4] == '\r' and st.buf[n - 3] == '\n' and
                st.buf[n - 2] == '\r' and st.buf[n - 1] == '\n') {
                const block_len = n - 4;
                st.pos = i + 1;
                if (!parseHeaders(st, block_len)) {
                    st.state = St.malformed;
                    return MpEvent.malformed;
                }
                if (st.parts >= MAX_PARTS) {
                    st.state = St.malformed;
                    return MpEvent.malformed;
                }
                st.parts += 1;
                st.state = St.data;
                return MpEvent.part_begin;
            }
        }
    }
    st.pos = st.chunk.len;
    return MpEvent.need_more;
}

fn advance(st: *MpState) MpEvent {
    if (st.carry_skip > 0) {
        const s = st.carry_skip;
        st.carry_skip = 0;
        shiftCarry(st, s);
    }
    if (st.state == St.malformed) return MpEvent.malformed;
    if (st.state == St.done) return MpEvent.done;
    if (st.state == St.start) return advanceStart(st);
    if (st.state == St.headers) return advanceHeaders(st);
    if (st.state == St.data) return advanceData(st);
    st.state = St.malformed;
    return MpEvent.malformed;
}

pub fn feed(st: *MpState, chunk: []const u8) MpEvent {
    st.chunk = chunk;
    st.pos = 0;
    return advance(st);
}

pub fn next(st: *MpState) MpEvent {
    return advance(st);
}
