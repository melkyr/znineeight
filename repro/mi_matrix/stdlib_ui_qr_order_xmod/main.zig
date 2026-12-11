// stdlib_ui_qr_order_xmod — D38 hostile import-order regression.
//
// Import std_ui before std_qr so the frozen compiler's first-emitted-module
// top-level constant resolution would otherwise make QR's MAX_CELLS use the
// UI value (4000) instead of 1681. The D38 workaround is unique-prefixed
// top-level constants; import order must not matter.
//
// GREEN: deterministic stdout `ui_qr order ok 4000/1681\n`, rc 0.
const std = @import("std");
const ui = @import("std_ui.zig");
const qr = @import("std_qr.zig");

fn ck(cond: bool, what: []const u8) void {
    if (!cond) @panic(what);
}

pub fn main() void {
    ck(ui.UI_MAX_CELLS == 4000, "UI_MAX_CELLS");
    ck(qr.QR_MAX_CELLS == 1681, "QR_MAX_CELLS");

    ck(@sizeOf([ui.UI_MAX_CELLS]ui.Cell) == 4000 * @sizeOf(ui.Cell), "ui array size");
    ck(@sizeOf([qr.QR_MAX_CELLS]u8) == 1681, "qr array size");
    ck(@sizeOf(qr.QrWorkspace) < 11000, "QrWorkspace uses its own bound");

    var q: qr.QrCode = undefined;
    qr.encodeBytes("HELLO", &q) catch @panic("qr encode");
    ck(q.version == 1 and q.size == 21, "qr runtime version");
    var cells: [qr.QR_MAX_CELLS]u8 = undefined;
    qr.renderCells(&q, cells[0..], qr.MAX_MODULES);
    ck(cells[4 * qr.MAX_MODULES + 4] == 1, "qr render first module");

    std.io.write("ui_qr order ok 4000/1681\n");
}
