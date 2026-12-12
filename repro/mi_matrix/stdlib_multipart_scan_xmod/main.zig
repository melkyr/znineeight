// stdlib_multipart_scan_xmod — STDLIB std_multipart (M2 §8.2) streaming scanner.
//
// Python 3.11.2 email.parser + bytes.find oracle (transient, not committed):
//   python3 /tmp/m2_oracle/multipart_oracle.py
// Recorded in sf/docs/tech_docs/14_p5_tool_suite.md.
const io = @import("std_io.zig");
const mp = @import("std_multipart.zig");

const B: []const u8 = "----z98mp";

const multi: []const u8 = "------z98mp\r\nContent-Disposition: form-data; name=\"field\"\r\n\r\nhello\r\n------z98mp\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a b.txt\"\r\nContent-Type: text/plain\r\n\r\nline1\r\nline2\r\n------z98mp--\r\n";
const zero: []const u8 = "------z98mp\r\nContent-Disposition: form-data; name=\"empty\"\r\n\r\n\r\n------z98mp\r\nContent-Disposition: form-data; name=\"tail\"\r\n\r\nx\r\n------z98mp--\r\n";
const qfile: []const u8 = "------z98mp\r\nContent-Disposition: form-data; name=\"up\"; filename=\"semi;colon.txt\"\r\nContent-Type: application/octet-stream\r\n\r\nABC\r\n------z98mp--\r\n";
const nofn: []const u8 = "------z98mp\r\nContent-Disposition: form-data; name=\"plain\"\r\n\r\nnodatafile\r\n------z98mp--\r\n";
const epi: []const u8 = "------z98mp\r\nContent-Disposition: form-data; name=\"field\"\r\n\r\nhello\r\n------z98mp\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a b.txt\"\r\nContent-Type: text/plain\r\n\r\nline1\r\nline2\r\n------z98mp--\r\nthis epilogue is discarded\r\n--not-a-boundary\r\n";
const payload: []const u8 = "------z98mp\r\nContent-Disposition: form-data; name=\"bin\"\r\n\r\nbefore ------z98mp after\r\n------z98mpextra\r\nend\r\n------z98mp--\r\n";

const multi_names = [_][]const u8{ "field", "file" };
const multi_data = [_][]const u8{ "hello", "line1\r\nline2" };

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

fn eq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn showEsc(s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c == '\r') {
            io.write("\\r");
        } else if (c == '\n') {
            io.write("\\n");
        } else if (c == '\\') {
            io.write("\\\\");
        } else {
            io.writeByte(c);
        }
    }
}

fn printEvent(label: []const u8, st: *mp.MpState, ev: mp.MpEvent) void {
    io.write(label);
    if (ev == mp.MpEvent.part_begin) {
        io.write(" begin name=");
        io.write(st.part.name[0..st.part.name_len]);
        io.write(" filename=");
        io.write(st.part.filename[0..st.part.filename_len]);
        io.write(" ct=");
        io.write(st.part.content_type[0..st.part.ct_len]);
        io.write("\n");
    } else if (ev == mp.MpEvent.part_data) {
        io.write(" data len=");
        io.printInt(@intCast(i32, st.data.len));
        io.write(" bytes=");
        showEsc(st.data);
        io.write("\n");
    } else if (ev == mp.MpEvent.part_end) {
        io.write(" end\n");
    } else if (ev == mp.MpEvent.done) {
        io.write(" done\n");
    } else if (ev == mp.MpEvent.malformed) {
        io.write(" malformed\n");
    } else {
        io.write(" need_more\n");
    }
}

fn pump(label: []const u8, body: []const u8, boundary: []const u8) void {
    var hdr: [9000]u8 = undefined;
    var st = mp.init(hdr[0..], boundary);
    var ev = mp.feed(&st, body);
    printEvent(label, &st, ev);
    while (ev != mp.MpEvent.need_more and ev != mp.MpEvent.done and ev != mp.MpEvent.malformed) {
        ev = mp.next(&st);
        printEvent(label, &st, ev);
    }
}

fn appendStr(dst: []u8, n: *usize, s: []const u8) void {
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        dst[n.*] = s[i];
        n.* += 1;
    }
}

fn appendByte(dst: []u8, n: *usize, c: u8) void {
    dst[n.*] = c;
    n.* += 1;
}

fn buildMany(dst: []u8, b: []const u8, count: usize, name_tag: u8, data_tag: u8) []const u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < count) : (i += 1) {
        const d: u8 = @intCast(u8, i);
        appendStr(dst, &n, "--");
        appendStr(dst, &n, b);
        appendStr(dst, &n, "\r\nContent-Disposition: form-data; name=\"");
        appendByte(dst, &n, name_tag);
        appendByte(dst, &n, '0' + d);
        appendStr(dst, &n, "\"\r\n\r\n");
        appendByte(dst, &n, data_tag);
        appendByte(dst, &n, '0' + d);
        appendStr(dst, &n, "\r\n");
    }
    appendStr(dst, &n, "--");
    appendStr(dst, &n, b);
    appendStr(dst, &n, "--\r\n");
    return dst[0..n];
}

fn buildOne(dst: []u8, b: []const u8, name: []const u8, data: []const u8) []const u8 {
    var n: usize = 0;
    appendStr(dst, &n, "--");
    appendStr(dst, &n, b);
    appendStr(dst, &n, "\r\nContent-Disposition: form-data; name=\"");
    appendStr(dst, &n, name);
    appendStr(dst, &n, "\"\r\n\r\n");
    appendStr(dst, &n, data);
    appendStr(dst, &n, "\r\n--");
    appendStr(dst, &n, b);
    appendStr(dst, &n, "--\r\n");
    return dst[0..n];
}

fn fillA(dst: []u8) void {
    var i: usize = 0;
    while (i < dst.len) : (i += 1) dst[i] = 'a';
}

fn process(st: *mp.MpState, ev: mp.MpEvent, idx: *usize, agg: []u8, agglen: *usize, names: []const []const u8, want: []const []const u8, ok: *bool) void {
    if (ev == mp.MpEvent.part_begin) {
        if (idx.* >= names.len) {
            ok.* = false;
            return;
        }
        if (!eq(st.part.name[0..st.part.name_len], names[idx.*])) ok.* = false;
        agglen.* = 0;
    } else if (ev == mp.MpEvent.part_data) {
        if (agglen.* + st.data.len > agg.len) {
            ok.* = false;
            return;
        }
        var i: usize = 0;
        while (i < st.data.len) : (i += 1) {
            agg[agglen.* + i] = st.data[i];
        }
        agglen.* += st.data.len;
    } else if (ev == mp.MpEvent.part_end) {
        if (idx.* >= want.len) {
            ok.* = false;
            return;
        }
        if (agglen.* != want[idx.*].len or !eq(agg[0..agglen.*], want[idx.*])) ok.* = false;
        idx.* += 1;
    }
}

fn checkStream(body: []const u8, names: []const []const u8, want: []const []const u8, label: []const u8, step: usize) void {
    var hdr: [9000]u8 = undefined;
    var st = mp.init(hdr[0..], B);
    var agg: [512]u8 = undefined;
    var agglen: usize = 0;
    var idx: usize = 0;
    var ok = true;
    var pos: usize = 0;
    var done = false;
    var ev = mp.MpEvent.need_more;
    while (pos < body.len) {
        var take = step;
        if (take > body.len - pos) take = body.len - pos;
        ev = mp.feed(&st, body[pos .. pos + take]);
        pos += take;
        while (true) {
            if (ev == mp.MpEvent.done) {
                done = true;
                break;
            }
            if (ev == mp.MpEvent.malformed) {
                ok = false;
                break;
            }
            if (ev == mp.MpEvent.need_more) break;
            process(&st, ev, &idx, agg[0..], &agglen, names, want, &ok);
            ev = mp.next(&st);
        }
        if (done or !ok) break;
    }
    ck(ok and done and idx == names.len, label);
    io.write(label);
    io.write(" ok\n");
}

fn checkSplits(body: []const u8, names: []const []const u8, want: []const []const u8, label: []const u8) void {
    var split: usize = 1;
    while (split < body.len) : (split += 1) {
        var hdr: [9000]u8 = undefined;
        var st = mp.init(hdr[0..], B);
        var agg: [512]u8 = undefined;
        var agglen: usize = 0;
        var idx: usize = 0;
        var ok = true;
        var done = false;
        var fed2 = false;
        var ev = mp.feed(&st, body[0..split]);
        while (true) {
            if (ev == mp.MpEvent.done) {
                done = true;
                break;
            }
            if (ev == mp.MpEvent.malformed) {
                ok = false;
                break;
            }
            if (ev == mp.MpEvent.need_more) {
                if (!fed2) {
                    ev = mp.feed(&st, body[split..]);
                    fed2 = true;
                    continue;
                }
                ok = false;
                break;
            }
            process(&st, ev, &idx, agg[0..], &agglen, names, want, &ok);
            ev = mp.next(&st);
        }
        ck(ok and done and idx == names.len, label);
    }
    io.write(label);
    io.write(" ok\n");
}

pub fn main() void {
    pump("multi", multi, B);
    pump("zero", zero, B);
    pump("qfile", qfile, B);
    pump("nofn", nofn, B);
    pump("epi", epi, B);
    pump("pinpayload", payload, B);

    var eight_buf: [2048]u8 = undefined;
    const eight = buildMany(eight_buf[0..], B, 8, 'p', 'd');
    pump("eight", eight, B);

    var nine_buf: [2048]u8 = undefined;
    const nine = buildMany(nine_buf[0..], B, 9, 'q', 'e');
    pump("nine", nine, B);

    var b71: [71]u8 = undefined;
    fillA(b71[0..]);
    pump("b71", "x", b71[0..]);

    var b70: [70]u8 = undefined;
    fillA(b70[0..]);
    var b70_buf: [256]u8 = undefined;
    const b70_body = buildOne(b70_buf[0..], b70[0..], "ok", "z");
    pump("b70", b70_body, b70[0..]);

    checkStream(multi, multi_names[0..], multi_data[0..], "bytewise", 1);
    checkSplits(multi, multi_names[0..], multi_data[0..], "split");
}
