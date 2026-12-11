// stdlib_ipp_xmod — STDLIB std_ipp (P5-M4D §6.8) pure-codec GREEN fixture.
//
// Drives the pure IPP 1.1 codec with caller buffers only (no sockets, no app
// state). Covered:
//   - minimal Get-Printer-Attributes request: exact header/group/attribute
//     byte layout, version 1.1, attribute order, and full-buffer consumption
//   - response decode: status and request-id passthrough (a patched header)
//   - request-id zero reject in the encoder
//   - round-trip of every listed value tag (integer, boolean, enum,
//     octetString, rangeOfInteger, textWithoutLanguage, nameWithoutLanguage,
//     keyword, uri, charset, naturalLanguage, mimeMediaType)
//   - multiple groups/group delimiters, including a revisited job group
//   - 1setOf repeated attributes with zero-length names
//   - an unknown value tag carrying a large value, surfaced zero-copy
//   - truncated input (every shorter prefix) and trailing bytes rejected
//   - every listed operation: Get-Printer-Attributes, Validate-Job, Print-Job,
//     Create-Job, Send-Document, Get-Job-Attributes, Get-Jobs, Cancel-Job,
//     CUPS-Get-Printers
//
// GREEN (contract): deterministic byte-exact stdout `ipp codec ok\n` (RUNRC=0).
// Any mismatch increments g_fail and calls @panic.
const std = @import("std");
const ipp = @import("std_ipp.zig");

var g_fail: u32 = 0;

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        g_fail += 1;
        @panic(what);
    }
}

fn eqBytes(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn mk(group: u8, name: []const u8, tag: u8, value: []const u8) ipp.Attr {
    return ipp.Attr{ .group = group, .name = name, .value_tag = tag, .value = value };
}

fn minimalAttrs() [2]ipp.Attr {
    return [2]ipp.Attr{
        mk(ipp.group_operation, "attributes-charset", ipp.tag_charset, "utf-8"),
        mk(ipp.group_operation, "attributes-natural-language", ipp.tag_natural_language, "en"),
    };
}

fn testMinimalEncode() void {
    var out: [256]u8 = undefined;
    var attrs = minimalAttrs();
    const n = ipp.ippEncode(out[0..], ipp.op_get_printer_attributes, 42, attrs[0..]) orelse {
        ck(false, "minimal encode");
        return;
    };

    ck(n == 72, "minimal length");
    ck(out[0] == 0x01, "minimal major");
    ck(out[1] == 0x01, "minimal minor");
    ck(out[2] == 0x00, "minimal op hi");
    ck(out[3] == 0x0B, "minimal op lo");
    ck(out[4] == 0x00, "minimal req id 0");
    ck(out[5] == 0x00, "minimal req id 1");
    ck(out[6] == 0x00, "minimal req id 2");
    ck(out[7] == 0x2A, "minimal req id 3");
    ck(out[8] == ipp.group_operation, "minimal group delimiter");
    ck(out[9] == ipp.tag_charset, "minimal charset tag");
    ck(out[10] == 0x00, "minimal charset name len hi");
    ck(out[11] == 0x12, "minimal charset name len lo");
    ck(eqBytes(out[12..30], "attributes-charset"), "minimal charset name");
    ck(out[30] == 0x00, "minimal charset value len hi");
    ck(out[31] == 0x05, "minimal charset value len lo");
    ck(eqBytes(out[32..37], "utf-8"), "minimal charset value");
    ck(out[37] == ipp.tag_natural_language, "minimal natural tag");
    ck(out[38] == 0x00, "minimal natural name len hi");
    ck(out[39] == 0x1B, "minimal natural name len lo");
    ck(eqBytes(out[40..67], "attributes-natural-language"), "minimal natural name");
    ck(out[67] == 0x00, "minimal natural value len hi");
    ck(out[68] == 0x02, "minimal natural value len lo");
    ck(eqBytes(out[69..71], "en"), "minimal natural value");
    ck(out[71] == ipp.group_end, "minimal end-of-attributes");

    var resp: ipp.IppResponse = undefined;
    var dec: [4]ipp.Attr = undefined;
    const used = ipp.ippDecode(out[0..n], &resp, dec[0..]) orelse {
        ck(false, "minimal decode");
        return;
    };
    ck(used == n, "minimal full-buffer consumption");
    ck(resp.major == 1 and resp.minor == 1, "minimal version passthrough");
    ck(resp.status == ipp.op_get_printer_attributes, "minimal operation passthrough");
    ck(resp.request_id == 42, "minimal request-id passthrough");
    ck(resp.attrs.len == 2, "minimal attr count");
    ck(resp.attrs[0].group == ipp.group_operation, "minimal attr0 group");
    ck(eqBytes(resp.attrs[0].name, "attributes-charset"), "minimal attr0 name");
    ck(resp.attrs[0].value_tag == ipp.tag_charset, "minimal attr0 tag");
    ck(eqBytes(resp.attrs[0].value, "utf-8"), "minimal attr0 value");
    ck(resp.attrs[1].group == ipp.group_operation, "minimal attr1 group");
    ck(eqBytes(resp.attrs[1].name, "attributes-natural-language"), "minimal attr1 name");
    ck(resp.attrs[1].value_tag == ipp.tag_natural_language, "minimal attr1 tag");
    ck(eqBytes(resp.attrs[1].value, "en"), "minimal attr1 value");
}

fn testHeaderPassthrough() void {
    var out: [256]u8 = undefined;
    var attrs = minimalAttrs();
    const n = ipp.ippEncode(out[0..], ipp.op_get_printer_attributes, 42, attrs[0..]) orelse {
        ck(false, "header encode");
        return;
    };

    out[2] = 0x04;
    out[3] = 0x00;
    out[4] = 0x01;
    out[5] = 0x02;
    out[6] = 0x03;
    out[7] = 0x04;

    var resp: ipp.IppResponse = undefined;
    var dec: [4]ipp.Attr = undefined;
    const used = ipp.ippDecode(out[0..n], &resp, dec[0..]) orelse {
        ck(false, "header decode");
        return;
    };
    ck(used == n, "header consumed");
    ck(resp.major == 1 and resp.minor == 1, "header version");
    ck(resp.status == 0x0400, "header status passthrough");
    ck(resp.request_id == 0x01020304, "header request-id passthrough");

    ck(ipp.ippEncode(out[0..], ipp.op_validate_job, 0, attrs[0..]) == null, "request-id zero reject");
}

fn testAttributeOrder() void {
    var out: [256]u8 = undefined;

    var swapped = minimalAttrs();
    swapped[0] = mk(ipp.group_operation, "attributes-natural-language",
        ipp.tag_natural_language, "en");
    swapped[1] = mk(ipp.group_operation, "attributes-charset", ipp.tag_charset, "utf-8");
    ck(ipp.ippEncode(out[0..], ipp.op_get_printer_attributes, 1, swapped[0..]) == null,
        "swapped prefix reject");

    var wrong_first = minimalAttrs();
    wrong_first[0].name = "attributes-charset-extra";
    ck(ipp.ippEncode(out[0..], ipp.op_get_printer_attributes, 1, wrong_first[0..]) == null,
        "wrong first name reject");

    var wrong_second = minimalAttrs();
    wrong_second[1].name = "attributes-natural-language-extra";
    ck(ipp.ippEncode(out[0..], ipp.op_get_printer_attributes, 1, wrong_second[0..]) == null,
        "wrong second name reject");

    var split_group = minimalAttrs();
    split_group[1].group = ipp.group_job;
    ck(ipp.ippEncode(out[0..], ipp.op_get_printer_attributes, 1, split_group[0..]) == null,
        "prefix group mismatch reject");

    var only_one = minimalAttrs();
    ck(ipp.ippEncode(out[0..], ipp.op_get_printer_attributes, 1, only_one[0..1]) == null,
        "missing prefix reject");

    var good = minimalAttrs();
    ck(ipp.ippEncode(out[0..], ipp.op_get_printer_attributes, 1, good[0..]) != null,
        "valid prefix accept");
}

fn testTruncatedAndTrailing() void {
    var out: [256]u8 = undefined;
    var attrs = minimalAttrs();
    const n = ipp.ippEncode(out[0..], ipp.op_get_printer_attributes, 42, attrs[0..]) orelse {
        ck(false, "trunc encode");
        return;
    };

    var resp: ipp.IppResponse = undefined;
    var dec: [4]ipp.Attr = undefined;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        ck(ipp.ippDecode(out[0..i], &resp, dec[0..]) == null, "truncated reject");
    }

    var tail: [257]u8 = undefined;
    i = 0;
    while (i < n) : (i += 1) tail[i] = out[i];
    tail[n] = 0x00;
    ck(ipp.ippDecode(tail[0 .. n + 1], &resp, dec[0..]) == null, "trailing byte reject");
    tail[n] = ipp.group_end;
    ck(ipp.ippDecode(tail[0 .. n + 1], &resp, dec[0..]) == null, "trailing end reject");
}

fn expectAttr(resp: ipp.IppResponse, idx: usize, group: u8, name: []const u8, tag: u8, what: []const u8) void {
    ck(idx < resp.attrs.len, what);
    const a = resp.attrs[idx];
    ck(a.group == group, what);
    ck(eqBytes(a.name, name), what);
    ck(a.value_tag == tag, what);
}

fn testRoundTripAllTags() void {
    const int_v = [_]u8{ 0x00, 0x00, 0x00, 0x2A };
    const bool_v = [_]u8{0x01};
    const enum_v = [_]u8{ 0x00, 0x00, 0x00, 0x03 };
    const octet_v = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF };
    const range_v = [_]u8{ 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x0A };
    const jobid_v = [_]u8{ 0x00, 0x00, 0x00, 0x07 };

    var large_v: [4096]u8 = undefined;
    var i: usize = 0;
    while (i < large_v.len) : (i += 1) large_v[i] = 0xAA;

    var attrs = [_]ipp.Attr{
        mk(ipp.group_operation, "attributes-charset", ipp.tag_charset, "utf-8"),
        mk(ipp.group_operation, "attributes-natural-language", ipp.tag_natural_language, "en"),
        mk(ipp.group_operation, "integer-attr", ipp.tag_integer, int_v[0..]),
        mk(ipp.group_operation, "boolean-attr", ipp.tag_boolean, bool_v[0..]),
        mk(ipp.group_operation, "enum-attr", ipp.tag_enum, enum_v[0..]),
        mk(ipp.group_operation, "octet-attr", ipp.tag_octet_string, octet_v[0..]),
        mk(ipp.group_operation, "range-attr", ipp.tag_range_of_integer, range_v[0..]),
        mk(ipp.group_operation, "text-attr", ipp.tag_text_without_language, "hello"),
        mk(ipp.group_operation, "name-attr", ipp.tag_name_without_language, "job-name"),
        mk(ipp.group_operation, "keyword-attr", ipp.tag_keyword, "draft"),
        mk(ipp.group_operation, "uri-attr", ipp.tag_uri, "ipp://printer/ipp/print"),
        mk(ipp.group_operation, "charset-attr", ipp.tag_charset, "us-ascii"),
        mk(ipp.group_operation, "natural-attr", ipp.tag_natural_language, "fr"),
        mk(ipp.group_operation, "mime-attr", ipp.tag_mime_media_type, "application/pdf"),
        mk(ipp.group_job, "job-id", ipp.tag_integer, jobid_v[0..]),
        mk(ipp.group_printer, "printer-name", ipp.tag_name_without_language, "lab"),
        mk(ipp.group_printer, "", ipp.tag_keyword, "color"),
        mk(ipp.group_printer, "", ipp.tag_keyword, "duplex"),
        mk(ipp.group_job, "job-name", ipp.tag_text_without_language, "second-job"),
        mk(ipp.group_unsupported, "unknown-large", 0x7F, large_v[0..]),
    };

    var out: [8192]u8 = undefined;
    const n = ipp.ippEncode(out[0..], ipp.op_print_job, 0x11223344, attrs[0..]) orelse {
        ck(false, "all-tags encode");
        return;
    };

    var resp: ipp.IppResponse = undefined;
    var dec: [32]ipp.Attr = undefined;
    const used = ipp.ippDecode(out[0..n], &resp, dec[0..]) orelse {
        ck(false, "all-tags decode");
        return;
    };

    ck(used == n, "all-tags full-buffer consumption");
    ck(resp.major == 1 and resp.minor == 1, "all-tags version");
    ck(resp.status == ipp.op_print_job, "all-tags operation passthrough");
    ck(resp.request_id == 0x11223344, "all-tags request-id passthrough");
    ck(resp.attrs.len == 20, "all-tags attr count");

    expectAttr(resp, 0, ipp.group_operation, "attributes-charset", ipp.tag_charset, "all-tags attr0");
    expectAttr(resp, 1, ipp.group_operation, "attributes-natural-language", ipp.tag_natural_language, "all-tags attr1");
    expectAttr(resp, 2, ipp.group_operation, "integer-attr", ipp.tag_integer, "all-tags integer");
    expectAttr(resp, 3, ipp.group_operation, "boolean-attr", ipp.tag_boolean, "all-tags boolean");
    expectAttr(resp, 4, ipp.group_operation, "enum-attr", ipp.tag_enum, "all-tags enum");
    expectAttr(resp, 5, ipp.group_operation, "octet-attr", ipp.tag_octet_string, "all-tags octet");
    expectAttr(resp, 6, ipp.group_operation, "range-attr", ipp.tag_range_of_integer, "all-tags range");
    expectAttr(resp, 7, ipp.group_operation, "text-attr", ipp.tag_text_without_language, "all-tags text");
    expectAttr(resp, 8, ipp.group_operation, "name-attr", ipp.tag_name_without_language, "all-tags name");
    expectAttr(resp, 9, ipp.group_operation, "keyword-attr", ipp.tag_keyword, "all-tags keyword");
    expectAttr(resp, 10, ipp.group_operation, "uri-attr", ipp.tag_uri, "all-tags uri");
    expectAttr(resp, 11, ipp.group_operation, "charset-attr", ipp.tag_charset, "all-tags charset");
    expectAttr(resp, 12, ipp.group_operation, "natural-attr", ipp.tag_natural_language, "all-tags natural");
    expectAttr(resp, 13, ipp.group_operation, "mime-attr", ipp.tag_mime_media_type, "all-tags mime");
    expectAttr(resp, 14, ipp.group_job, "job-id", ipp.tag_integer, "all-tags job-id");
    expectAttr(resp, 15, ipp.group_printer, "printer-name", ipp.tag_name_without_language, "all-tags printer name");
    expectAttr(resp, 16, ipp.group_printer, "", ipp.tag_keyword, "all-tags setof 1");
    expectAttr(resp, 17, ipp.group_printer, "", ipp.tag_keyword, "all-tags setof 2");
    expectAttr(resp, 18, ipp.group_job, "job-name", ipp.tag_text_without_language, "all-tags revisited job");
    expectAttr(resp, 19, ipp.group_unsupported, "unknown-large", 0x7F, "all-tags unknown large");

    ck(eqBytes(resp.attrs[2].value, int_v[0..]), "all-tags integer value");
    ck(eqBytes(resp.attrs[3].value, bool_v[0..]), "all-tags boolean value");
    ck(eqBytes(resp.attrs[4].value, enum_v[0..]), "all-tags enum value");
    ck(eqBytes(resp.attrs[5].value, octet_v[0..]), "all-tags octet value");
    ck(eqBytes(resp.attrs[6].value, range_v[0..]), "all-tags range value");
    ck(eqBytes(resp.attrs[7].value, "hello"), "all-tags text value");
    ck(eqBytes(resp.attrs[8].value, "job-name"), "all-tags name value");
    ck(eqBytes(resp.attrs[9].value, "draft"), "all-tags keyword value");
    ck(eqBytes(resp.attrs[10].value, "ipp://printer/ipp/print"), "all-tags uri value");
    ck(eqBytes(resp.attrs[11].value, "us-ascii"), "all-tags charset value");
    ck(eqBytes(resp.attrs[12].value, "fr"), "all-tags natural value");
    ck(eqBytes(resp.attrs[13].value, "application/pdf"), "all-tags mime value");
    ck(eqBytes(resp.attrs[14].value, jobid_v[0..]), "all-tags job-id value");

    ck(resp.attrs[16].name.len == 0, "all-tags setof empty name 1");
    ck(resp.attrs[17].name.len == 0, "all-tags setof empty name 2");
    ck(eqBytes(resp.attrs[16].value, "color"), "all-tags setof value 1");
    ck(eqBytes(resp.attrs[17].value, "duplex"), "all-tags setof value 2");

    ck(resp.attrs[19].value.len == 4096, "all-tags large value length");
    ck(resp.attrs[19].value[0] == 0xAA, "all-tags large value first");
    ck(resp.attrs[19].value[4095] == 0xAA, "all-tags large value last");
}

fn testOperations() void {
    ck(ipp.op_get_printer_attributes == 0x000B, "op get-printer-attributes");
    ck(ipp.op_validate_job == 0x0004, "op validate-job");
    ck(ipp.op_print_job == 0x0002, "op print-job");
    ck(ipp.op_create_job == 0x0005, "op create-job");
    ck(ipp.op_send_document == 0x0006, "op send-document");
    ck(ipp.op_get_job_attributes == 0x0009, "op get-job-attributes");
    ck(ipp.op_get_jobs == 0x000A, "op get-jobs");
    ck(ipp.op_cancel_job == 0x0008, "op cancel-job");
    ck(ipp.op_cups_get_printers == 0x4002, "op cups-get-printers");

    const ops = [_]u16{
        ipp.op_get_printer_attributes,
        ipp.op_validate_job,
        ipp.op_print_job,
        ipp.op_create_job,
        ipp.op_send_document,
        ipp.op_get_job_attributes,
        ipp.op_get_jobs,
        ipp.op_cancel_job,
        ipp.op_cups_get_printers,
    };
    var attrs = minimalAttrs();
    var out: [256]u8 = undefined;
    var resp: ipp.IppResponse = undefined;
    var dec: [4]ipp.Attr = undefined;

    var i: usize = 0;
    while (i < ops.len) : (i += 1) {
        const n = ipp.ippEncode(out[0..], ops[i], @intCast(u32, i) + 1, attrs[0..]) orelse {
            ck(false, "operation encode");
            return;
        };
        ck(out[2] == @intCast(u8, ops[i] >> 8), "operation hi byte");
        ck(out[3] == @intCast(u8, ops[i] & 0xFF), "operation lo byte");

        const used = ipp.ippDecode(out[0..n], &resp, dec[0..]) orelse {
            ck(false, "operation decode");
            return;
        };
        ck(used == n, "operation consumed");
        ck(resp.status == ops[i], "operation passthrough");
        ck(resp.request_id == @intCast(u32, i) + 1, "operation request-id");
    }
}

pub fn main() void {
    testMinimalEncode();
    testHeaderPassthrough();
    testAttributeOrder();
    testTruncatedAndTrailing();
    testRoundTripAllTags();
    testOperations();

    ck(g_fail == 0, "failures");
    std.io.write("ipp codec ok\n");
}
