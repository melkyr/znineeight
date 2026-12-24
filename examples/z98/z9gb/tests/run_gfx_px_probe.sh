#!/bin/sh
# run_gfx_px_probe.sh — focused Win32/no-CRT probe for the shared RGB32+scaled
# pixel presenter used by z9gb (Task M6).
#
# Builds a Win32-only probe (no-CRT mingw harness, -osw) that imports
# std_gfx_px, exercises memory RGB32 lock/fill/damage/presentScaled 1..4, then
# opens a 160x144 windowed RGB32 surface, verifies gfxPxWindowHandle/info,
# resizes the client to 160*scale x 144*scale, fills a deterministic pattern,
# presents with gfxPxPresentScaled at scale 1..4, and reads pixels back through
# GDI GetPixel at nearest-neighbour mapping boundaries. Stats are asserted
# numerically (presents/pixel_rects/forced/cleared damage).
#
# Env: ZIG       compiler (first positional arg, else $ZIG)
#      OUT       scratch dir (default /tmp/z9gb_gfx_px_probe)
#      WINEPREFIX (default $OUT/wineprefix; isolated from $HOME/.wine)
#
# Exits non-zero on any failure.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
Z9DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$Z9DIR/../../.." && pwd)"
export ROOT
ZIG="${1:-${ZIG:-/tmp/z9gb_p2_seed/zig1_5_clean}}"
OUT="${OUT:-/tmp/z9gb_gfx_px_probe}"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
CHECK="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
SRC="$OUT/gfx_px_probe.zig"
EXE="$OUT/gfx_px_probe.exe"
WINEPREFIX="${WINEPREFIX:-$OUT/wineprefix}"
export WINEPREFIX
export WINEARCH=win32
export WINEDEBUG="${WINEDEBUG:--all}"

PASSES=0
FAILS=0
pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }

fail_summary() {
    echo
    echo "== gfx px probe summary: $PASSES passed, $FAILS failed =="
    echo "GFX_PX_PROBE FAIL"
    exit 1
}

if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    exit 1
fi
for tool in i686-w64-mingw32-gcc i686-w64-mingw32-objdump file wine xvfb-run timeout; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT"

cat >"$SRC" <<'ZIG'
const px = @import("std_gfx_px.zig");
const io = @import("std_io.zig");
const os = @import("std_os.zig");

pub extern "stdcall" fn GetDC(hwnd: *void) *void;
pub extern "stdcall" fn ReleaseDC(hwnd: *void, hdc: *void) i32;
pub extern "stdcall" fn GetPixel(hdc: *void, x: i32, y: i32) u32;
pub extern "stdcall" fn AdjustWindowRect(rc: *void, style: u32, menu: i32) i32;
pub extern "stdcall" fn SetWindowPos(hwnd: *void, after: *void,
    x: i32, y: i32, w: i32, h: i32, flags: u32) i32;

const W: i32 = 160;
const H: i32 = 144;
const WINDOW_STYLE: u32 = 0x00CA0000;
const SWP_NOMOVE: u32 = 0x0002;
const SWP_NOZORDER: u32 = 0x0004;
const SWP_NOACTIVATE: u32 = 0x0010;

const Rect = struct { left: i32, top: i32, right: i32, bottom: i32 };

fn nullVoid() *void {
    return @ptrCast(*void, @intToPtr(*void, 0));
}

fn ck(cond: bool, what: []const u8) void {
    if (!cond) {
        io.write("gfxpx FAIL ");
        io.write(what);
        io.write("\n");
        os.exit(1);
    }
}

fn strEq(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        if (a[i] != b[i]) return false;
    }
    return true;
}

fn pattern(x: i32, y: i32) u32 {
    const r: u32 = @intCast(u32, x & 255);
    const g: u32 = @intCast(u32, (y * 3) & 255);
    const b: u32 = @intCast(u32, (x + y) & 255);
    return (r << 16) | (g << 8) | b;
}

// COLORREF is 0x00BBGGRR; RGB32 source lanes are 0x00RRGGBB.
fn colorref(v: u32) u32 {
    const r: u32 = (v >> 16) & 255;
    const g: u32 = (v >> 8) & 255;
    const b: u32 = v & 255;
    return r | (g << 8) | (b << 16);
}

fn fillSurface(g: *px.Gfx, w: i32, h: i32) void {
    const lock_opt = px.gfxPxRgb32Lock(g);
    if (lock_opt) |slice| {
        ck(slice.len == @intCast(usize, w * h), "rgb32 lock length");
        var y: i32 = 0;
        while (y < h) : (y += 1) {
            var x: i32 = 0;
            while (x < w) : (x += 1) {
                slice[@intCast(usize, y * w + x)] = pattern(x, y);
            }
        }
    } else {
        ck(false, "rgb32 lock");
    }
    px.gfxPxRgb32Unlock(g);
}

fn resizeClient(hwnd: *void, w: u32, h: u32) bool {
    var rc = Rect{
        .left = 0,
        .top = 0,
        .right = @intCast(i32, w),
        .bottom = @intCast(i32, h),
    };
    if (AdjustWindowRect(@ptrCast(*void, &rc), WINDOW_STYLE, 0) == 0) return false;
    const ow: i32 = rc.right - rc.left;
    const oh: i32 = rc.bottom - rc.top;
    const flags: u32 = SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE;
    return SetWindowPos(hwnd, nullVoid(), 0, 0, ow, oh, flags) != 0;
}

fn checkMapped(dc: *void, scale: i32, sx: i32, sy: i32) void {
    const dx0 = sx * scale;
    const dy0 = sy * scale;
    const dx1 = dx0 + scale - 1;
    const dy1 = dy0 + scale - 1;
    const want = colorref(pattern(sx, sy));
    const g0 = GetPixel(dc, dx0, dy0);
    const g1 = GetPixel(dc, dx1, dy1);
    if (g0 != want or g1 != want) {
        io.write("gfxpx pixel-bad scale=");
        io.printInt(scale);
        io.write(" src=");
        io.printInt(sx);
        io.write(",");
        io.printInt(sy);
        io.write("\n");
        os.exit(1);
    }
}

fn memoryCheck() void {
    const gm = px.gfxPxOpenRgb32Memory(8, 4) catch {
        ck(false, "memory open");
        return;
    };
    const info = px.gfxPxPresenterInfo(gm);
    ck(@enumToInt(info.kind) == 0, "memory kind");
    ck(strEq(info.name, "memory"), "memory name");
    ck(@ptrToInt(px.gfxPxWindowHandle(gm)) == 0, "memory hwnd null");
    fillSurface(gm, 8, 4);
    px.gfxPxDamage(gm, 0, 0, 8, 4);
    var s: u8 = 1;
    while (s <= 4) : (s += 1) {
        ck(px.gfxPxPresentScaled(gm, s, 0), "memory scaled");
    }
    ck(!px.gfxPxPresentScaled(gm, 0, 0), "memory reject scale 0");
    ck(!px.gfxPxPresentScaled(gm, 5, 0), "memory reject scale 5");
    ck(!px.gfxPxPresentScaled(gm, 2, 1), "memory reject bilinear");
    var st: px.PresenterStats = undefined;
    px.gfxPxPresenterStats(gm, &st);
    ck(st.presents == 4 and st.pixel_rects == 4 and st.forced_presents == 0,
        "memory stats");
    ck(gm.opaque.damage_count == 0, "memory damage cleared");
    px.gfxPxClose(gm);
    io.write("pxprobe memory ok\n");
}

fn windowCheck() void {
    const g = px.gfxPxOpenRgb32("z9gb shared px probe", @intCast(u32, W),
        @intCast(u32, H)) catch {
        ck(false, "window open");
        return;
    };
    const hwnd = px.gfxPxWindowHandle(g);
    ck(@ptrToInt(hwnd) != 0, "window hwnd non-null");
    ck(@ptrToInt(hwnd) == @ptrToInt(g.opaque.win), "window hwnd matches state");
    const info = px.gfxPxPresenterInfo(g);
    ck(@enumToInt(info.kind) == 2, "window kind gdi");
    ck(strEq(info.name, "gdi"), "window name gdi");
    var st: px.PresenterStats = undefined;
    px.gfxPxPresenterStats(g, &st);
    ck(st.presents == 0 and st.pixel_rects == 0, "window stats zero");
    fillSurface(g, W, H);

    var scale: u32 = 1;
    while (scale <= 4) : (scale += 1) {
        const sc: i32 = @intCast(i32, scale);
        ck(resizeClient(hwnd, @intCast(u32, W * sc), @intCast(u32, H * sc)),
            "resize client");
        px.gfxPxDamage(g, 0, 0, W, H);
        ck(px.gfxPxPresentScaled(g, @intCast(u8, scale), 0), "present scaled");
        px.gfxPxPresenterStats(g, &st);
        ck(st.presents == scale and st.pixel_rects == scale
            and st.forced_presents == 0, "window stats");
        ck(g.opaque.damage_count == 0, "window damage cleared");
        const dc = GetDC(hwnd);
        ck(@ptrToInt(dc) != 0, "GetDC");
        checkMapped(dc, sc, 0, 0);
        checkMapped(dc, sc, 159, 0);
        checkMapped(dc, sc, 0, 143);
        checkMapped(dc, sc, 159, 143);
        checkMapped(dc, sc, 80, 72);
        checkMapped(dc, sc, 17, 33);
        _ = ReleaseDC(hwnd, dc);
        io.write("pxprobe scale=");
        io.printInt(sc);
        io.write(" PASS\n");
    }
    ck(!px.gfxPxPresentScaled(g, 0, 0), "window reject scale 0");
    ck(!px.gfxPxPresentScaled(g, 5, 0), "window reject scale 5");
    ck(!px.gfxPxPresentScaled(g, 2, 1), "window reject bilinear");
    px.gfxPxClose(g);
    io.write("pxprobe shared ok\n");
}

pub fn main() void {
    memoryCheck();
    windowCheck();
    os.exit(0);
}
ZIG

cd "$ROOT" || exit 1

echo "== build probe (-osw, -I $ROOT/sf/src) =="
BUILD_LOG="$OUT/build.log"
EXTRA_LIBS="-luser32 -lgdi32" \
    DUMP_TARGET="-osw -I $ROOT/sf/src" \
    bash "$CROSS" "$ZIG" "$SRC" "$OUT/work" "$EXE" >"$BUILD_LOG" 2>&1
BUILD_RC=$?
tail -5 "$BUILD_LOG" | sed 's/^/       /'
if [ "$BUILD_RC" -eq 0 ] && [ -f "$EXE" ]; then
    pass_case "no-CRT build produced gfx_px_probe.exe"
else
    fail_case "no-CRT build failed (rc=$BUILD_RC; see $BUILD_LOG)"
    fail_summary
fi

FILEOUT="$(file "$EXE" 2>/dev/null)"
case "$FILEOUT" in
    *PE32*Intel\ 80386*) pass_case "file: $FILEOUT" ;;
    *) fail_case "not a PE32 i386 executable: ${FILEOUT:-<none>}" ;;
esac

IMPORTS="$OUT/imports.log"
if bash "$CHECK" "$EXE" 9x >"$IMPORTS" 2>&1; then
    pass_case "check_win9x_imports.sh 9x PASS"
else
    fail_case "check_win9x_imports.sh 9x FAILED (see $IMPORTS)"
fi
sed 's/^/       /' "$IMPORTS"

DLLS="$(i686-w64-mingw32-objdump -p "$EXE" 2>/dev/null \
    | sed -n 's/.*DLL Name: //p' | tr -d '\r' | tr '[:lower:]' '[:upper:]' | sort -u)"
echo "$DLLS" | sed 's/^/       DLL /'
if echo "$DLLS" | grep -qx 'DDRAW.DLL'; then
    fail_case "DDRAW.DLL imported (must be loaded dynamically)"
else
    pass_case "no DDRAW.DLL import (loaded dynamically)"
fi

wineserver -k >/dev/null 2>&1 || true
# This probe keeps pinning the pre-D3D7 GDI/DD software RGB32 scaling path;
# D3D7 pixel exactness is covered by present_bench --d3d7-pixel-check.
if Z98_GFX_PRESENTER=gdi timeout 180 xvfb-run -a -s "-screen 0 1024x768x24" \
    wine "$EXE" >"$OUT/run.log" 2>&1; then
    pass_case "windowed shared RGB32 probe exited 0"
else
    fail_case "windowed shared RGB32 probe failed (see $OUT/run.log)"
fi
sed 's/^/       /' "$OUT/run.log" 2>/dev/null || true
wineserver -k >/dev/null 2>&1 || true

if grep -qx '^pxprobe memory ok$' "$OUT/run.log" 2>/dev/null; then
    pass_case "memory RGB32 lock/fill/scale 1..4/stats"
else
    fail_case "memory RGB32 checks missing"
fi
SCALES_OK=1
for s in 1 2 3 4; do
    grep -qx "pxprobe scale=$s PASS" "$OUT/run.log" 2>/dev/null || SCALES_OK=0
done
if [ "$SCALES_OK" -eq 1 ]; then
    pass_case "windowed RGB32 scale 1..4 readback + stats"
else
    fail_case "windowed RGB32 scale 1..4 checks missing/failed"
fi
if grep -qx 'pxprobe shared ok' "$OUT/run.log" 2>/dev/null; then
    pass_case "probe marker pxprobe shared ok"
else
    fail_case "probe marker pxprobe shared ok missing"
fi

echo
echo "== gfx px probe summary: $PASSES passed, $FAILS failed =="
if [ "$FAILS" -ne 0 ]; then
    echo "GFX_PX_PROBE FAIL"
    exit 1
fi
echo "GFX_PX_PROBE PASS"
exit 0
