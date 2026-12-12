#!/bin/sh
# prepare_m16_kit.sh - generate the git-ignored UNDERSANDED M16 Win9x kit
# (plan 2026-11-12-undersanded-m16-win98-ship-plan Task 1; spec §22, §32,
# §34, §36, §38 P44).
#
# Emits the GUI entry `main.zig` with `-osw` into `lin_bin/undersanded_m16_kit/`
# (override with KIT=...). The kit carries the emitted C/H, the compiler's
# generated build scripts, the static-CRT GUI wrappers (`build_owc_gui.bat`
# for OpenWatcom 1.9, `build_msvc_gui.bat` for MSVC 6), `data.z98`,
# `sample.txt`, the asset manifest, every `.zsp`, all five WAVs, and a
# README.txt with the exact OWC/MSVC commands and the DX7 prerequisite.
#
# OWC/MSVC must produce `under.exe` on real Win98SE hardware (Tasks 2-3);
# that is the gate. The optional Linux/mingw compile below is EVIDENCE ONLY:
# it proves the emitted C89 can be compiled by the cross fallback, not that
# Win98SE or OpenWatcom works. GUI no-CRT OWC is unsupported; the wrappers use
# the static CRT.
#
# Env: ZIG     compiler (default /tmp/seed151_build/zig1_5_clean)
#      KIT     kit output dir (default <repo>/lin_bin/undersanded_m16_kit)
#      VERIFY  1 (default) run completeness + Linux/mingw evidence;
#              0 skip both (generation only)
#
# Run from anywhere. Exits non-zero on a generation or verification failure.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
UNDDIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$UNDDIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/seed151_build/zig1_5_clean}"
KIT="${KIT:-$ROOT/lin_bin/undersanded_m16_kit}"
VERIFY="${VERIFY:-1}"
ENTRY="examples/z98/undersanded/main.zig"
DATA="$UNDDIR/data.z98"
SAMPLE="$SCRIPT_DIR/fixtures/sample.txt"
ASSETS="$UNDDIR/assets"
CROSS_GCC="${CROSS_GCC:-i686-w64-mingw32-gcc}"

fail() {
    echo "M16_KIT FAIL: $1"
    exit 1
}

[ -x "$ZIG" ] || fail "compiler not found: $ZIG"
[ -f "$ENTRY" ] || fail "entry missing: $ENTRY"
[ -f "$DATA" ] || fail "data missing: $DATA"
[ -f "$SAMPLE" ] || fail "sample missing: $SAMPLE"
[ -f "$ASSETS/assets.man" ] || fail "asset manifest missing: $ASSETS/assets.man"
case "$KIT" in
    ""|"/"|".") fail "refusing unsafe KIT path: '$KIT'" ;;
esac

# write_bat <path> : stdin -> CRLF file (Win98 Notepad/command.com safe).
write_bat() {
    awk 'BEGIN { ORS = "\r\n" } { print }' > "$1"
}

echo "== M16 kit: emit $ENTRY ( -osw ) =="
rm -rf "$KIT"
mkdir -p "$KIT/assets/out" "$KIT/assets/audio" || fail "mkdir $KIT"
cd "$ROOT" || fail "cannot cd to $ROOT"

if ! timeout 300 "$ZIG" -osw -o "$KIT" "$ENTRY" >"$KIT/emit.log" 2>&1; then
    tail -30 "$KIT/emit.log"
    fail "-osw emit"
fi
rm -f "$KIT"/.zig1_*.tmp "$KIT/emit.log"
echo "ok   - emitted C/H + generated build scripts"

# ---- compiler-generated GUI wrappers -------------------------------------
# The emitted MSVC static-CRT script already links user32/gdi32/winmm but
# targets the console subsystem and prog.exe; the OWC static-CRT script does
# not link the GUI import libraries. Both wrappers call the generated script
# to compile every emitted .c, then relink the same objects as a GUI
# under.exe. OWC GUI uses `system nt_win` (windowed); `system nt` is
# character-mode. GUI no-CRT OWC is unsupported, so both use the static CRT.
write_bat "$KIT/build_owc_gui.bat" <<'EOF'
@echo off
REM build_owc_gui.bat - M16 kit wrapper (OpenWatcom 1.9, static CRT, GUI).
REM PREREQ: run C:\WATCOM\OWSETENV.BAT in this window first (sets INCLUDE/LIB).
REM Compiles with the generator's build_owc_crt.bat, then relinks the same
REM objects as system nt_win (GUI) with user32/gdi32/winmm and name under.exe.
REM The explicit mainCRTStartup start keeps the CRT console startup (the
REM windowed default would look for WinMain; Z98 emits main).
REM GUI no-CRT OWC is unsupported; this is the static-CRT path.
REM Output: under.exe. Do not rely on command.com process exit codes.
echo === build_owc_gui.bat ===
echo Compiling with OpenWatcom 1.9 (generated build_owc_crt.bat)...
call build_owc_crt.bat
if not exist c_exit.obj goto m16_nocompile
if exist under.exe del under.exe
if exist prog.exe del prog.exe
echo Linking GUI under.exe (system nt_win)...
if exist m16_link.lnk del m16_link.lnk
echo system nt_win > m16_link.lnk
echo option start=mainCRTStartup >> m16_link.lnk
echo option stack=2097152 >> m16_link.lnk
echo file *.obj >> m16_link.lnk
echo name under.exe >> m16_link.lnk
echo library kernel32,user32,gdi32,winmm >> m16_link.lnk
wlink @m16_link.lnk
if errorlevel 1 goto m16_retry
if exist under.exe goto m16_built
:m16_retry
echo First GUI link failed; retrying with _mainCRTStartup...
if exist under.exe del under.exe
if exist m16_link.lnk del m16_link.lnk
echo system nt_win > m16_link.lnk
echo option start=_mainCRTStartup >> m16_link.lnk
echo option stack=2097152 >> m16_link.lnk
echo file *.obj >> m16_link.lnk
echo name under.exe >> m16_link.lnk
echo library kernel32,user32,gdi32,winmm >> m16_link.lnk
wlink @m16_link.lnk
if errorlevel 1 goto m16_linkfail
if not exist under.exe goto m16_linkfail
:m16_built
echo Built: under.exe
goto m16_done
:m16_nocompile
echo BUILD FAILED: compile did not produce the .obj files (see 00.txt, *.err)
goto m16_done
:m16_linkfail
echo BUILD FAILED: GUI link did not produce under.exe (see 00.txt)
:m16_done
EOF

write_bat "$KIT/build_msvc_gui.bat" <<'EOF'
@echo off
REM build_msvc_gui.bat - M16 kit wrapper (MSVC 6, /MT static CRT, GUI).
REM PREREQ: run VCVARS32.BAT in a fresh window first; do not mix with Watcom.
REM Compiles with the generator's build_target_crt.bat, then relinks the same
REM objects as /subsystem:windows with user32/gdi32/winmm and /out:under.exe.
REM The explicit /entry keeps the CRT main startup (the GUI-subsystem default
REM would look for WinMain; Z98 emits main).
REM Output: under.exe. Do not rely on command.com process exit codes.
echo === build_msvc_gui.bat ===
echo Compiling with MSVC 6 /MT (generated build_target_crt.bat)...
call build_target_crt.bat
if "%LINK_EXE%"=="" set LINK_EXE=link
if not exist c_exit.obj goto m16_nocompile
if exist under.exe del under.exe
if exist prog.exe del prog.exe
echo Linking GUI under.exe (/subsystem:windows)...
if exist m16_link.rsp del m16_link.rsp
echo /nologo /subsystem:windows,4.0 /entry:_mainCRTStartup /STACK:2097152 /out:under.exe > m16_link.rsp
echo *.obj kernel32.lib winmm.lib user32.lib gdi32.lib >> m16_link.rsp
%LINK_EXE% @m16_link.rsp
if errorlevel 1 goto m16_retry
if exist under.exe goto m16_built
:m16_retry
echo First GUI link failed; retrying with undecorated mainCRTStartup...
if exist under.exe del under.exe
if exist m16_link.rsp del m16_link.rsp
echo /nologo /subsystem:windows,4.0 /entry:mainCRTStartup /STACK:2097152 /out:under.exe > m16_link.rsp
echo *.obj kernel32.lib winmm.lib user32.lib gdi32.lib >> m16_link.rsp
%LINK_EXE% @m16_link.rsp
if errorlevel 1 goto m16_linkfail
if not exist under.exe goto m16_linkfail
:m16_built
echo Built: under.exe
goto m16_done
:m16_nocompile
echo BUILD FAILED: compile did not produce the .obj files (see 00.txt)
goto m16_done
:m16_linkfail
echo BUILD FAILED: GUI link did not produce under.exe (see 00.txt)
:m16_done
EOF
echo "ok   - wrote build_owc_gui.bat / build_msvc_gui.bat"

# ---- installed content beside the exe (spec §32) -------------------------
cp "$SAMPLE" "$KIT/sample.txt" || fail "copy sample.txt"
cp "$DATA" "$KIT/data.z98" || fail "copy data.z98"
cp "$ASSETS/assets.man" "$KIT/assets/assets.man" || fail "copy assets.man"
for f in "$ASSETS"/out/*.zsp; do
    [ -f "$f" ] || fail "no .zsp in $ASSETS/out"
    cp "$f" "$KIT/assets/out/" || fail "copy $(basename "$f")"
done
for w in ambient hit subdue kill bosskill; do
    cp "$ASSETS/audio/$w.wav" "$KIT/assets/audio/" || fail "copy $w.wav"
done
echo "ok   - staged data.z98, sample.txt, assets/assets.man, .zsp, 5 WAVs"

# ---- README.txt ----------------------------------------------------------
write_bat "$KIT/README.txt" <<'EOF'
UNDERSANDED - Windows 9x hardware build kit (M16)
=================================================

This directory is generated and git-ignored. Edit
examples/z98/undersanded/tests/prepare_m16_kit.sh, not these files.

The .c/.h files and build_*.bat/.sh scripts were emitted by Z98 with
`-osw` from examples/z98/undersanded/main.zig (the UNDERSANDED GUI entry).
The two `*_gui.bat` files are kit wrappers: they call the generator's
static-CRT script to compile every emitted .c, then relink those objects as
a GUI-subsystem `under.exe` with user32, gdi32 and winmm.

Both OpenWatcom 1.9 and MSVC 6 are attempted. At least one must compile and
later launch `under.exe` on real Win98SE; if both fail, STOP. GUI no-CRT
OpenWatcom is unsupported - use the static-CRT wrapper below.

Contents
--------
  main_*.c, *.c, *.h                emitted C89 + runtime/support headers
  build_owc_crt.bat                 generated OWC 1.9 static-CRT script
  build_owc_nocrt.bat               generated OWC no-CRT (not used: GUI)
  build_target_crt.bat              generated MSVC 6 /MT static-CRT script
  build_target_nocrt.bat            generated MSVC no-CRT (not used: GUI)
  build_mingw_*.bat, build_target.sh  generated MinGW fallbacks (evidence only)
  build_target.bat, build_owc.bat   generated compatibility aliases
  build_owc_gui.bat                 OWC wrapper -> GUI under.exe (static CRT)
  build_msvc_gui.bat                MSVC wrapper -> GUI under.exe (/MT)
  data.z98                          game data
  sample.txt                        required beside the exe at boot
  assets/assets.man                 asset manifest
  assets/out/*.zsp                  all decoded sprites/backgrounds
  assets/audio/*.wav                ambient, hit, subdue, kill, bosskill
  linux_mingw_evidence.txt          optional Linux cross-build evidence only

Prerequisites
-------------
  * Windows 98SE, 64 MB, 256-colour (or better) desktop.
  * DirectX 7 runtime (or a later 9x-compatible DirectX) installed. The game
    loads DirectDraw/DirectSound dynamically; static DDRAW.DLL/DSOUND.DLL are
    rejected. The expected final imports are exactly
    KERNEL32, USER32, GDI32, WINMM.
  * OpenWatcom 1.9 (C:\WATCOM) and/or Visual C++ 6.0 (VC98), already
    installed. The compile step includes <windows.h>, <ddraw.h> and
    <mmsystem.h>; put the DirectX 7 SDK headers on the toolchain INCLUDE
    path if your installation does not already provide DirectDraw7 headers.
  * Keep data.z98, sample.txt and the whole assets/ tree in this directory,
    beside under.exe. The loader reads content from the exe directory.

OpenWatcom 1.9 (static CRT, GUI) - exact commands
-------------------------------------------------
Open an MS-DOS Prompt, then:

    C:\WATCOM\OWSETENV.BAT
    cd C:\<path>\undersanded_m16_kit
    build_owc_gui.bat

Expected result: `under.exe` in this directory. The wrapper runs the
generated build_owc_crt.bat, then relinks with

    system nt_win
    option start=mainCRTStartup
    option stack=2097152
    file *.obj
    name under.exe
    library kernel32,user32,gdi32,winmm

`system nt_win` is OpenWatcom's windowed (GUI) system; `system nt` is
character-mode and is not used for under.exe. The windowed default startup
expects WinMain, so the wrapper explicitly selects the CRT `mainCRTStartup`
(Z98 emits main). If that symbol spelling is not accepted, the wrapper retries
once with `_mainCRTStartup`. The default static CLIB supplies the CRT; no
`clib3r` helper library is listed.

MSVC 6 (/MT static CRT, GUI) - exact commands
---------------------------------------------
Open a fresh MS-DOS Prompt (not the Watcom one), then:

    "C:\Program Files\Microsoft Visual Studio\VC98\Bin\VCVARS32.BAT"
    cd C:\<path>\undersanded_m16_kit
    build_msvc_gui.bat

(Use your actual VC98 path if Visual Studio is installed elsewhere.)
Expected result: `under.exe` in this directory. The wrapper runs the
generated build_target_crt.bat, then relinks with

    /nologo /subsystem:windows,4.0 /entry:_mainCRTStartup /STACK:2097152 /out:under.exe
    *.obj kernel32.lib winmm.lib user32.lib gdi32.lib

The GUI-subsystem default entry would be WinMainCRTStartup/WinMain; Z98 emits
main, so the wrapper passes `/entry:_mainCRTStartup` explicitly. If that link
fails, it retries once with the undecorated `/entry:mainCRTStartup`.

Run it
------
    under.exe

Expected `under.exe`: a PE32 i386 GUI-subsystem executable that imports
exactly KERNEL32.DLL, USER32.DLL, GDI32.DLL and WINMM.DLL (no msvcrt.dll,
no static DDRAW.DLL/DSOUND.DLL). Under Win98SE it should open the
UNDERSANDED window and reach the dock before any gameplay check.

The MinGW .bat scripts and build_target.sh are emitted fallbacks for gcc
hosts; they are not the Win98 gate and the generated ones target the console
subsystem. Use the OWC/MSVC wrappers above for under.exe.

linux_mingw_evidence.txt is Linux-hosted cross-compile evidence only. It
does not prove Win98SE, OpenWatcom or DirectX behaviour.
EOF
echo "ok   - wrote README.txt"

# ---- completeness --------------------------------------------------------
[ "$VERIFY" = "1" ] || { echo "M16_KIT OK (verify skipped)"; echo "  $KIT"; exit 0; }

echo "== verify kit completeness =="
for f in build_target.sh build_target_crt.bat build_owc_crt.bat \
         build_target_nocrt.bat build_owc_nocrt.bat build_mingw_crt.bat \
         build_mingw_nocrt.bat build_target.bat build_owc.bat \
         build_owc_gui.bat build_msvc_gui.bat README.txt \
         data.z98 sample.txt assets/assets.man \
         zig_runtime.c zig_pal.c zig_nocrt.c c_exit.c; do
    [ -f "$KIT/$f" ] || fail "missing $f"
done
[ -n "$(find "$KIT" -maxdepth 1 -name 'main_*.c' -print 2>/dev/null)" ] \
    || fail "no emitted main_*.c"
[ -n "$(find "$KIT" -maxdepth 1 -name 'std_gfx_*.c' -print 2>/dev/null)" ] \
    || fail "no emitted std_gfx_*.c"
[ -n "$(find "$KIT" -maxdepth 1 -name 'std_gfx_pal_*.h' -print 2>/dev/null)" ] \
    || fail "no emitted std_gfx_pal_*.h"
[ -z "$(find "$KIT" -maxdepth 1 -name '.zig1_*.tmp' -print 2>/dev/null)" ] \
    || fail "compiler temp files left in kit"
SRC_ZSP=$(find "$ASSETS/out" -maxdepth 1 -name '*.zsp' -print | wc -l)
KIT_ZSP=$(find "$KIT/assets/out" -maxdepth 1 -name '*.zsp' -print | wc -l)
[ "$SRC_ZSP" -gt 0 ] || fail "no source .zsp"
[ "$SRC_ZSP" -eq "$KIT_ZSP" ] || fail "staged .zsp count $KIT_ZSP != $SRC_ZSP"
for w in ambient hit subdue kill bosskill; do
    [ -f "$KIT/assets/audio/$w.wav" ] || fail "missing assets/audio/$w.wav"
done
grep -q 'system nt_win' "$KIT/build_owc_gui.bat" || fail "OWC wrapper not GUI"
grep -q 'option start=mainCRTStartup' "$KIT/build_owc_gui.bat" \
    || fail "OWC wrapper missing CRT main startup"
grep -q 'subsystem:windows' "$KIT/build_msvc_gui.bat" || fail "MSVC wrapper not GUI"
grep -q 'entry:_mainCRTStartup' "$KIT/build_msvc_gui.bat" \
    || fail "MSVC wrapper missing CRT main entry"
grep -q 'user32' "$KIT/build_owc_gui.bat" || fail "OWC wrapper missing user32"
grep -q 'gdi32' "$KIT/build_owc_gui.bat" || fail "OWC wrapper missing gdi32"
grep -q 'winmm' "$KIT/build_owc_gui.bat" || fail "OWC wrapper missing winmm"
grep -q 'user32' "$KIT/build_msvc_gui.bat" || fail "MSVC wrapper missing user32"
grep -q 'under.exe' "$KIT/build_msvc_gui.bat" || fail "MSVC wrapper missing under.exe"
grep -qi 'DirectX 7\|DX7' "$KIT/README.txt" || fail "README missing DX7 prereq"
echo "ok   - all required files, .zsp count $KIT_ZSP, wrappers and README"

# ---- Linux/mingw evidence (NOT the Win9x/OWC gate) -----------------------
if ! command -v "$CROSS_GCC" >/dev/null 2>&1; then
    echo "skip - $CROSS_GCC not found; no Linux/mingw evidence"
    echo "M16_KIT OK"
    echo "  $KIT"
    exit 0
fi
echo "== Linux/mingw evidence compile (not Win9x/OWC proof) =="
EVID=$(mktemp -d "${TMPDIR:-/tmp}/m16_kit_evidence.XXXXXX") || fail "mktemp"
CC_FAIL=""
for src in "$KIT"/*.c; do
    [ -e "$src" ] || continue
    obj="$EVID/$(basename "${src%.c}").o"
    if ! "$CROSS_GCC" -std=c89 -m32 -DZIG_NO_CRT \
        -Wall -Wno-long-long -Wno-pointer-sign -I "$KIT" \
        -c "$src" -o "$obj" >>"$EVID/cc.log" 2>&1; then
        CC_FAIL=$(basename "$src")
        break
    fi
done
if [ -n "$CC_FAIL" ]; then
    tail -20 "$EVID/cc.log"
    rm -rf "$EVID"
    fail "Linux/mingw compile failed on $CC_FAIL"
fi
if ! "$CROSS_GCC" -m32 -nostdlib -o "$EVID/under.exe" "$EVID"/*.o \
    -Wl,-e,_mainCRTStartup -lgcc -lkernel32 -luser32 -lgdi32 -lwinmm \
    -Wl,--subsystem,windows >>"$EVID/ld.log" 2>&1; then
    tail -20 "$EVID/ld.log"
    rm -rf "$EVID"
    fail "Linux/mingw GUI link failed"
fi
SUBSYS=$(i686-w64-mingw32-objdump -p "$EVID/under.exe" \
    | sed -n 's/^Subsystem[[:space:]]*//p' | head -1)
IMPORTS=$(i686-w64-mingw32-objdump -p "$EVID/under.exe" \
    | sed -n 's/.*DLL Name: //p' | tr 'A-Z' 'a-z' | sort -u | tr '\n' ' ')
EXPECT="gdi32.dll kernel32.dll user32.dll winmm.dll "
if ! printf '%s' "$SUBSYS" | grep -q 'Windows GUI'; then
    rm -rf "$EVID"
    fail "Linux/mingw evidence exe is not GUI ($SUBSYS)"
fi
if [ "$IMPORTS" != "$EXPECT" ]; then
    rm -rf "$EVID"
    fail "Linux/mingw evidence imports '$IMPORTS' != '$EXPECT'"
fi
{
    echo "UNDERSANDED M16 kit - Linux/mingw evidence only (NOT Win9x/OWC)"
    echo "Compiler: $("$CROSS_GCC" --version 2>/dev/null | head -1)"
    echo "Kit: $KIT"
    echo "Compile: every emitted .c with -std=c89 -m32 -DZIG_NO_CRT -I kit"
    echo "Link: -m32 -nostdlib -Wl,-e,_mainCRTStartup -lgcc -lkernel32 -luser32 -lgdi32 -lwinmm -Wl,--subsystem,windows"
    echo "Result: COMPILE+LINK OK"
    echo "Subsystem: $SUBSYS"
    echo "DLL imports (exact): $IMPORTS"
    echo "This proves only that the emitted C89 compiles with mingw on Linux."
    echo "It does not prove Win98SE, OpenWatcom 1.9 or DirectX behaviour."
} > "$KIT/linux_mingw_evidence.txt"
echo "ok   - mingw evidence: GUI subsystem, exact imports GDI32/KERNEL32/USER32/WINMM"
rm -rf "$EVID"
echo "M16_KIT OK"
echo "  $KIT"
