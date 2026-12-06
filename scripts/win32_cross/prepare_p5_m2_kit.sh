#!/bin/sh
# prepare_p5_m2_kit.sh - generate the git-ignored P5-M2 Win98 source kit.
#
# Plan: docs/superpowers/plans/2026-12-04-z98-p5-m2-bytes-in-out-plan.md
#       F2 after I1/I2 (OWC + MinGW + MSVC manifest kit).
# Spec: docs/superpowers/specs/2026-12-04-z98-build-toolchain-investigation.md
#       section 11 (frozen F2 contract).
#
# Emits each app with `-osw` from the committed v161 seed compiler into
# lin_bin/p5_m2_kit/<app>/, keeps the emitted C/H, runtime support, and the
# compiler-generated scripts, removes compiler temp spill files, then writes a
# manifest-driven wrapper per app variant for OpenWatcom 1.9, MinGW, and MSVC.
#
# App-specific link libraries, subsystem, output name, and the DirectX7
# preflight are owned by the manifest below; compiler-generated scripts stay
# generic and are never trusted as the final app link.
#
# Logs are separated per toolchain: OWC uses owc_00.txt + owc_<tu>.err; MinGW
# uses mingw_build.log (POSIX/Wine/MSYS, stdout+stderr); MSVC uses
# msvc_build.log. A Win9x command.com capture is not MinGW or MSVC evidence.
#
# The kit ships source only: no prebuilt EXE. OpenWatcom 1.9 / MSVC 6 / real
# Win98 hardware remain the operator gate; this script makes no compile or
# runtime success claim.
#
# Env: ZIG      v161 seed compiler (default /tmp/p5m2_f2_std/zig1_5_clean)
#      KIT      kit directory (default <repo>/lin_bin/p5_m2_kit)
#      ZIPFILE  output zip (default <repo>/lin_bin/p5_m2_kit.zip)
#      ZIP_BIN  zip executable (default `zip`, python3 fallback)
#
# Run from anywhere. Exits non-zero on generation, completeness, or zip failure.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m2_f2_std/zig1_5_clean}"
KIT="${KIT:-$ROOT/lin_bin/p5_m2_kit}"
ZIPFILE="${ZIPFILE:-$ROOT/lin_bin/p5_m2_kit.zip}"
ZIP_BIN="${ZIP_BIN:-zip}"
APPS="z98time qrtool z98shot z98drop z98res"

fail() {
    echo "P5_M2_KIT FAIL: $1"
    exit 1
}

[ -x "$ZIG" ] || fail "compiler not found or not executable: $ZIG"
case "$KIT" in
    ""|"/"|".") fail "refusing unsafe KIT path: '$KIT'" ;;
esac
case "$ZIPFILE" in
    ""|"/"|".") fail "refusing unsafe ZIPFILE path: '$ZIPFILE'" ;;
esac
if command -v "$ZIP_BIN" >/dev/null 2>&1; then
    ZIP_MODE=zip
    ZIP_PATH="$(command -v "$ZIP_BIN")"
elif command -v python3 >/dev/null 2>&1; then
    ZIP_MODE=python
else
    fail "zip executable not found and python3 unavailable: $ZIP_BIN"
fi
KIT_NAME="$(basename "$KIT")"
LIN_BIN="$(dirname "$KIT")"

# write_bat <path> : stdin -> CRLF file (Win98 Notepad/command.com safe).
write_bat() {
    while IFS= read -r line; do
        printf '%s\r\n' "$line"
    done > "$1"
}

# ---------------------------------------------------------------------------
# Manifest authority. The compiler scripts are generic; these rows own every
# app-specific output, subsystem, library set, and DirectX7 preflight.
#
# apps:     app|entry|config_sample
# variants: app|toolchain|crt|shape|output|subsystem|needs_dx7|libs|wrapper
# ---------------------------------------------------------------------------
app_manifest() {
    cat <<'EOF'
z98time|examples/z98/z98time/main.zig|z98time.ini.sample
qrtool|examples/z98/qrtool/main.zig|
z98shot|examples/z98/z98shot/main.zig|
z98drop|examples/z98/z98drop/main.zig|resident.ini.sample
z98res|examples/z98/z98res/main.zig|resident.ini.sample
EOF
}

variant_manifest() {
    cat <<'EOF'
z98time|owc|crt|console|z98time.exe|nt|0|kernel32,winmm,wsock32|build_owc_console_crt.bat
z98time|owc|nocrt|console|z98time.exe|nt|0|kernel32,clib3r,winmm,wsock32|build_owc_console_nocrt.bat
z98time|mingw|crt|console|z98time.exe|console|0|-lkernel32 -lwinmm -lwsock32|build_mingw_console_crt.sh
z98time|mingw|nocrt|console|z98time.exe|console|0|-lgcc -lkernel32 -lwinmm -lwsock32|build_mingw_console_nocrt.sh
z98time|msvc|crt|console|z98time.exe|console|0|kernel32.lib winmm.lib wsock32.lib|build_msvc_console_crt.bat
z98time|msvc|nocrt|console|z98time.exe|console|0|kernel32.lib winmm.lib wsock32.lib|build_msvc_console_nocrt.bat
qrtool|owc|crt|console|qrtool.exe|nt|0|kernel32,winmm,user32,gdi32|build_owc_console_crt.bat
qrtool|owc|nocrt|console|qrtool.exe|nt|0|kernel32,clib3r,winmm,user32,gdi32|build_owc_console_nocrt.bat
qrtool|owc|crt|gui|qrtool_gui.exe|nt_win|1|kernel32,winmm,user32,gdi32|build_owc_gui_crt.bat
qrtool|owc|nocrt|gui|qrtool_gui.exe|nt_win|1|kernel32,clib3r,winmm,user32,gdi32|build_owc_gui_nocrt.bat
qrtool|mingw|crt|console|qrtool.exe|console|0|-lkernel32 -lwinmm -luser32 -lgdi32|build_mingw_console_crt.sh
qrtool|mingw|nocrt|console|qrtool.exe|console|0|-lgcc -lkernel32 -lwinmm -luser32 -lgdi32|build_mingw_console_nocrt.sh
qrtool|msvc|crt|console|qrtool.exe|console|0|kernel32.lib winmm.lib user32.lib gdi32.lib|build_msvc_console_crt.bat
qrtool|msvc|nocrt|console|qrtool.exe|console|0|kernel32.lib winmm.lib user32.lib gdi32.lib|build_msvc_console_nocrt.bat
qrtool|msvc|crt|gui|qrtool_gui.exe|windows|1|kernel32.lib winmm.lib user32.lib gdi32.lib|build_msvc_gui_crt.bat
qrtool|msvc|nocrt|gui|qrtool_gui.exe|windows|1|kernel32.lib winmm.lib user32.lib gdi32.lib|build_msvc_gui_nocrt.bat
z98shot|owc|crt|console|z98shot.exe|nt|0|kernel32,winmm,user32,gdi32,shell32,advapi32|build_owc_console_crt.bat
z98shot|owc|nocrt|console|z98shot.exe|nt|0|kernel32,clib3r,winmm,user32,gdi32,shell32,advapi32|build_owc_console_nocrt.bat
z98shot|mingw|crt|console|z98shot.exe|console|0|-lkernel32 -lwinmm -luser32 -lgdi32 -lshell32 -ladvapi32|build_mingw_console_crt.sh
z98shot|mingw|nocrt|console|z98shot.exe|console|0|-lgcc -lkernel32 -lwinmm -luser32 -lgdi32 -lshell32 -ladvapi32|build_mingw_console_nocrt.sh
z98shot|msvc|crt|console|z98shot.exe|console|0|kernel32.lib winmm.lib user32.lib gdi32.lib shell32.lib advapi32.lib|build_msvc_console_crt.bat
z98shot|msvc|nocrt|console|z98shot.exe|console|0|kernel32.lib winmm.lib user32.lib gdi32.lib shell32.lib advapi32.lib|build_msvc_console_nocrt.bat
z98drop|owc|crt|console|z98drop.exe|nt|0|kernel32,winmm,wsock32,user32,shell32,advapi32|build_owc_console_crt.bat
z98drop|owc|nocrt|console|z98drop.exe|nt|0|kernel32,clib3r,winmm,wsock32,user32,shell32,advapi32|build_owc_console_nocrt.bat
z98drop|mingw|crt|console|z98drop.exe|console|0|-lkernel32 -lwinmm -lwsock32 -luser32 -lshell32 -ladvapi32|build_mingw_console_crt.sh
z98drop|mingw|nocrt|console|z98drop.exe|console|0|-lgcc -lkernel32 -lwinmm -lwsock32 -luser32 -lshell32 -ladvapi32|build_mingw_console_nocrt.sh
z98drop|msvc|crt|console|z98drop.exe|console|0|kernel32.lib winmm.lib wsock32.lib user32.lib shell32.lib advapi32.lib|build_msvc_console_crt.bat
z98drop|msvc|nocrt|console|z98drop.exe|console|0|kernel32.lib winmm.lib wsock32.lib user32.lib shell32.lib advapi32.lib|build_msvc_console_nocrt.bat
z98res|owc|crt|gui|z98res.exe|nt_win|0|kernel32,winmm,user32,shell32,wsock32,advapi32,gdi32|build_owc_gui_crt.bat
z98res|owc|nocrt|gui|z98res.exe|nt_win|0|kernel32,clib3r,winmm,user32,shell32,wsock32,advapi32,gdi32|build_owc_gui_nocrt.bat
z98res|mingw|crt|console|z98res.exe|console|0|-lkernel32 -lwinmm -luser32 -lshell32 -lwsock32 -ladvapi32 -lgdi32|build_mingw_console_crt.sh
z98res|mingw|nocrt|console|z98res.exe|console|0|-lgcc -lkernel32 -lwinmm -luser32 -lshell32 -lwsock32 -ladvapi32 -lgdi32|build_mingw_console_nocrt.sh
z98res|msvc|crt|gui|z98res.exe|windows|0|kernel32.lib winmm.lib user32.lib shell32.lib wsock32.lib advapi32.lib gdi32.lib|build_msvc_gui_crt.bat
z98res|msvc|nocrt|gui|z98res.exe|windows|0|kernel32.lib winmm.lib user32.lib shell32.lib wsock32.lib advapi32.lib gdi32.lib|build_msvc_gui_nocrt.bat
EOF
}

find_app_entry() {
    case "$1" in
        z98time) echo "examples/z98/z98time/main.zig" ;;
        qrtool) echo "examples/z98/qrtool/main.zig" ;;
        z98shot) echo "examples/z98/z98shot/main.zig" ;;
        z98drop) echo "examples/z98/z98drop/main.zig" ;;
        z98res) echo "examples/z98/z98res/main.zig" ;;
        *) fail "unknown app in manifest: $1" ;;
    esac
}

find_app_config() {
    case "$1" in
        z98time) echo "z98time.ini.sample" ;;
        z98drop) echo "resident.ini.sample" ;;
        z98res) echo "resident.ini.sample" ;;
        qrtool|z98shot) echo "" ;;
        *) fail "unknown app in manifest: $1" ;;
    esac
}

# ---- Step 1: clean only the old generated kits ------------------------------
echo "== clean old generated kits =="
for f in "$ROOT"/lin_bin/undersanded_paint_kit* \
         "$ROOT"/lin_bin/z9edit_paint_kit*; do
    [ -e "$f" ] || continue
    rm -rf "$f" || fail "remove old kit $f"
    echo "removed $f"
done
for keep in README.md k_dl.gb sample.txt; do
    [ -f "$ROOT/lin_bin/$keep" ] || fail "kept base file missing: lin_bin/$keep"
done

rm -rf "$KIT" || fail "remove old $KIT"
rm -f "$ZIPFILE" || fail "remove old $ZIPFILE"
mkdir -p "$KIT" || fail "mkdir $KIT"
cd "$ROOT" || fail "cannot cd to $ROOT"

APP_LIST="$KIT/.apps"
VARIANT_LIST="$KIT/.variants"
app_manifest > "$APP_LIST" || fail "write app manifest"
variant_manifest > "$VARIANT_LIST" || fail "write variant manifest"

# ---- Step 2/3: emit all five apps -----------------------------------------
while IFS='|' read -r app entry config_sample; do
    [ -n "$app" ] || continue
    [ -f "$entry" ] || fail "entry missing: $entry"
    mkdir -p "$KIT/$app" || fail "mkdir $KIT/$app"
    echo "== $app: emit $entry ( -osw ) =="
    if ! timeout 300 "$ZIG" -osw -o "$KIT/$app" "$entry" \
            >"$KIT/$app/emit.log" 2>&1; then
        tail -40 "$KIT/$app/emit.log" || true
        fail "-osw emit for $app"
    fi
    rm -f "$KIT/$app"/.zig1_*.tmp "$KIT/$app/emit.log"
    [ -f "$KIT/$app/build_owc_crt.bat" ] \
        || fail "$app did not emit build_owc_crt.bat"
    [ -f "$KIT/$app/build_mingw_crt.bat" ] \
        || fail "$app did not emit build_mingw_crt.bat"
    [ -f "$KIT/$app/build_target_crt.bat" ] \
        || fail "$app did not emit build_target_crt.bat"
    echo "ok   - $app C/H + generated OWC/MinGW/MSVC scripts"
done < "$APP_LIST"

# ---- manifest file (authoritative for wrappers and verification) ----------
{
    echo "# P5-M2 kit manifest (generated by scripts/win32_cross/prepare_p5_m2_kit.sh)."
    echo "# app|entry|config_samples|toolchain|crt|shape|output|subsystem|needs_dx7|libs|wrapper"
    while IFS='|' read -r app toolchain crt shape output subsystem needs_dx7 libs wrapper; do
        [ -n "$app" ] || continue
        entry="$(find_app_entry "$app")"
        config="$(find_app_config "$app")"
        printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' \
            "$app" "$entry" "$config" "$toolchain" "$crt" "$shape" \
            "$output" "$subsystem" "$needs_dx7" "$libs" "$wrapper"
    done < "$VARIANT_LIST"
} > "$KIT/manifest.txt" || fail "write manifest.txt"
# ---- DirectX7 preflight ---------------------------------------------------
write_dx7_probe() {
    app="$1"
    cat > "$KIT/$app/p5_dx7_probe.c" <<'EOF'
/* Generated DirectX7 header probe for qrtool. Compile-only; no link. */
#include <ddraw.h>
int z98_dx7_probe(void) { return 0; }
EOF
}

write_owc_preflight() {
    app="$1"
    write_bat "$KIT/$app/owc_preflight_dx7.bat" <<'EOF'
@echo off
REM owc_preflight_dx7.bat - generated DirectX7 header preflight (OpenWatcom).
REM The emitted qrtool source includes <ddraw.h>. This probe makes a missing
REM DirectX7 SDK include path fail clearly before the app build.
set P5LOG=owc_preflight_dx7.log
if exist %P5LOG% del %P5LOG%
if exist owc_dx7_ok del owc_dx7_ok
if exist p5_dx7_probe.obj del p5_dx7_probe.obj
if exist p5_dx7_probe.err del p5_dx7_probe.err
echo === qrtool DirectX7 header preflight (OpenWatcom) === > %P5LOG%
echo Checking ^<ddraw.h^> on the OWC INCLUDE path... >> %P5LOG%
wcc386 /fpc /bt=nt /d_WIN32 /dWINVER=0x0410 /dZIG_WIN32 /i=. p5_dx7_probe.c >> %P5LOG%
if errorlevel 1 goto p5_dx7_fail
if not exist p5_dx7_probe.obj goto p5_dx7_fail
echo DirectX7 preflight OK: ^<ddraw.h^> compiled. >> %P5LOG%
echo ok> owc_dx7_ok
goto p5_dx7_done
:p5_dx7_fail
if exist p5_dx7_probe.err type p5_dx7_probe.err >> %P5LOG%
echo. >> %P5LOG%
echo DIRECTX7 PREFLIGHT FAILED for qrtool (OpenWatcom). >> %P5LOG%
echo ^<ddraw.h^> was not found or did not compile. >> %P5LOG%
echo Add the DirectX 7 SDK INCLUDE directory to the OWC INCLUDE path, >> %P5LOG%
echo then rerun this wrapper. See %P5LOG%. >> %P5LOG%
echo DIRECTX7 PREFLIGHT FAILED: see %P5LOG%
:p5_dx7_done
EOF
}

write_msvc_preflight() {
    app="$1"
    write_bat "$KIT/$app/msvc_preflight_dx7.bat" <<'EOF'
@echo off
REM msvc_preflight_dx7.bat - generated DirectX7 header preflight (MSVC cl).
REM The emitted qrtool source includes <ddraw.h>. Run under a stderr-capable
REM cmd.exe (NT/2000+) or MSVC CI; Win9x command.com is not MSVC evidence.
set P5LOG=msvc_preflight_dx7.log
if exist %P5LOG% del %P5LOG%
if exist msvc_dx7_ok del msvc_dx7_ok
if exist p5_dx7_probe.obj del p5_dx7_probe.obj
echo === qrtool DirectX7 header preflight (MSVC) === > %P5LOG%
echo Checking ^<ddraw.h^> on the MSVC INCLUDE path... >> %P5LOG%
if "%CL_EXE%"=="" set CL_EXE=cl
%CL_EXE% /c /nologo /D_WIN32 /DZIG_WIN32 /DWINVER=0x0410 /D_WIN32_WINNT=0x0410 /I. p5_dx7_probe.c >> %P5LOG% 2>&1
if errorlevel 1 goto p5_dx7_fail
if not exist p5_dx7_probe.obj goto p5_dx7_fail
echo DirectX7 preflight OK: ^<ddraw.h^> compiled. >> %P5LOG%
echo ok> msvc_dx7_ok
goto p5_dx7_done
:p5_dx7_fail
echo. >> %P5LOG%
echo DIRECTX7 PREFLIGHT FAILED for qrtool (MSVC). >> %P5LOG%
echo ^<ddraw.h^> was not found or did not compile. >> %P5LOG%
echo Add the DirectX 7 SDK INCLUDE directory to the MSVC INCLUDE path, >> %P5LOG%
echo then rerun this wrapper. See %P5LOG%. >> %P5LOG%
echo DIRECTX7 PREFLIGHT FAILED: see %P5LOG%
:p5_dx7_done
EOF
}

# ---- OWC wrappers (compile with generated script, then relink) ------------
write_owc_console() {
    app="$1"; crt="$2"; output="$3"; libs="$4"; wrapper="$5"; needs_dx7="$6"
    compile="build_owc_${crt}.bat"
    if [ "$crt" = nocrt ]; then
        extra="echo option nodefaultlibs >> p5_link.lnk
echo option start=_mainCRTStartup >> p5_link.lnk"
        crt_note="no-CRT"
    else
        extra=""
        crt_note="CRT"
    fi
    if [ "$needs_dx7" = 1 ]; then
        preflight="if exist owc_dx7_ok del owc_dx7_ok
call owc_preflight_dx7.bat
if not exist owc_dx7_ok goto p5_preflightfail"
    else
        preflight=""
    fi
    write_bat "$KIT/$app/$wrapper" <<EOF
@echo off
REM $wrapper - $app P5-M2 kit wrapper (OpenWatcom 1.9, $crt_note, console).
REM Generated by scripts/win32_cross/prepare_p5_m2_kit.sh from manifest.txt.
REM PREREQ: run C:\\WATCOM\\OWSETENV.BAT in this window first.
REM Compile: generated $compile. Final link: system nt with manifest libs.
REM Manifest libs: $libs
REM Logs: owc_00.txt plus per-TU owc_<tu>.err. Do not rely on exit codes.
set OUT=$output
set LOG=owc_00.txt
if exist owc_00.txt del owc_00.txt
if exist owc_*.err del owc_*.err
if exist 00.txt del 00.txt
if exist *.err del *.err
if exist *.obj del *.obj
if exist %OUT% del %OUT%
if exist prog.exe del prog.exe
if exist p5_link.lnk del p5_link.lnk
$preflight
echo === $wrapper ($app) ===
echo Compiling with OpenWatcom 1.9 ($compile)...
call $compile
if exist 00.txt ren 00.txt owc_00.txt
if exist *.err for %%f in (*.err) do ren "%%f" "owc_%%f"
if not exist c_exit.obj goto p5_nocompile
if exist %OUT% del %OUT%
if exist prog.exe del prog.exe
echo Linking console %OUT% (system nt)... >> %LOG%
if exist p5_link.lnk del p5_link.lnk
echo system nt > p5_link.lnk
$extra
echo option stack=2097152 >> p5_link.lnk
echo file *.obj >> p5_link.lnk
echo name %OUT% >> p5_link.lnk
echo library $libs >> p5_link.lnk
wlink @p5_link.lnk >> %LOG%
if errorlevel 1 goto p5_linkfail
if not exist %OUT% goto p5_linkfail
echo Built: %OUT%
goto p5_done
:p5_nocompile
echo BUILD FAILED: compile did not produce c_exit.obj (see %LOG%, owc_*.err)
goto p5_done
:p5_linkfail
echo BUILD FAILED: link did not produce %OUT% (see %LOG%)
goto p5_done
:p5_preflightfail
echo BUILD FAILED: DirectX7 preflight failed (see owc_preflight_dx7.log)
:p5_done
EOF
}

write_owc_gui() {
    app="$1"; crt="$2"; output="$3"; libs="$4"; wrapper="$5"; needs_dx7="$6"
    compile="build_owc_${crt}.bat"
    if [ "$crt" = nocrt ]; then
        extra="echo option nodefaultlibs >> p5_gui.lnk"
        crt_note="no-CRT"
    else
        extra=""
        crt_note="CRT"
    fi
    if [ "$needs_dx7" = 1 ]; then
        preflight="if exist owc_dx7_ok del owc_dx7_ok
call owc_preflight_dx7.bat
if not exist owc_dx7_ok goto p5_preflightfail"
    else
        preflight=""
    fi
    write_bat "$KIT/$app/$wrapper" <<EOF
@echo off
REM $wrapper - $app P5-M2 kit wrapper (OpenWatcom 1.9, $crt_note, GUI).
REM Generated by scripts/win32_cross/prepare_p5_m2_kit.sh from manifest.txt.
REM PREREQ: run C:\\WATCOM\\OWSETENV.BAT in this window first.
REM Compile: generated $compile. Final link: system nt_win, manifest libs.
REM Manifest libs: $libs
REM The explicit mainCRTStartup start keeps the CRT console startup (the
REM windowed default would look for WinMain; Z98 emits main). If that spelling
REM is not accepted, this wrapper retries once with _mainCRTStartup.
REM Logs: owc_00.txt plus per-TU owc_<tu>.err. Do not rely on exit codes.
set OUT=$output
set LOG=owc_00.txt
if exist owc_00.txt del owc_00.txt
if exist owc_*.err del owc_*.err
if exist 00.txt del 00.txt
if exist *.err del *.err
if exist *.obj del *.obj
if exist %OUT% del %OUT%
if exist prog.exe del prog.exe
if exist p5_gui.lnk del p5_gui.lnk
$preflight
echo === $wrapper ($app) ===
echo Compiling with OpenWatcom 1.9 ($compile)...
call $compile
if exist 00.txt ren 00.txt owc_00.txt
if exist *.err for %%f in (*.err) do ren "%%f" "owc_%%f"
if not exist c_exit.obj goto p5_nocompile
if exist %OUT% del %OUT%
if exist prog.exe del prog.exe
echo Linking GUI %OUT% (system nt_win)... >> %LOG%
if exist p5_gui.lnk del p5_gui.lnk
echo system nt_win > p5_gui.lnk
$extra
echo option start=mainCRTStartup >> p5_gui.lnk
echo option stack=2097152 >> p5_gui.lnk
echo file *.obj >> p5_gui.lnk
echo name %OUT% >> p5_gui.lnk
echo library $libs >> p5_gui.lnk
wlink @p5_gui.lnk >> %LOG%
if errorlevel 1 goto p5_retry
if exist %OUT% goto p5_built
:p5_retry
echo First GUI link failed; retrying with _mainCRTStartup... >> %LOG%
if exist %OUT% del %OUT%
if exist p5_gui.lnk del p5_gui.lnk
echo system nt_win > p5_gui.lnk
$extra
echo option start=_mainCRTStartup >> p5_gui.lnk
echo option stack=2097152 >> p5_gui.lnk
echo file *.obj >> p5_gui.lnk
echo name %OUT% >> p5_gui.lnk
echo library $libs >> p5_gui.lnk
wlink @p5_gui.lnk >> %LOG%
if errorlevel 1 goto p5_linkfail
if not exist %OUT% goto p5_linkfail
:p5_built
echo Built: %OUT%
goto p5_done
:p5_nocompile
echo BUILD FAILED: compile did not produce c_exit.obj (see %LOG%, owc_*.err)
goto p5_done
:p5_linkfail
echo BUILD FAILED: GUI link did not produce %OUT% (see %LOG%)
goto p5_done
:p5_preflightfail
echo BUILD FAILED: DirectX7 preflight failed (see owc_preflight_dx7.log)
:p5_done
EOF
}

# ---- MinGW wrappers (frozen compile line, manifest relink) ----------------
write_mingw() {
    app="$1"; crt="$2"; output="$3"; libs="$4"; wrapper="$5"
    if [ "$crt" = nocrt ]; then
        defs="-DZIG_NO_CRT"
        linkextra="-nostdlib -Wl,-e,_mainCRTStartup"
        crt_note="no-CRT"
    else
        defs=""
        linkextra=""
        crt_note="CRT"
    fi
    cat > "$KIT/$app/$wrapper" <<EOF
#!/bin/sh
# $wrapper - $app P5-M2 kit wrapper (MinGW, $crt_note, console).
# Generated by scripts/win32_cross/prepare_p5_m2_kit.sh from manifest.txt.
# Frozen warning line: -std=c89 -O2 -pedantic -Wall -Wno-long-long only.
# Deliberately does NOT inherit -Wno-pointer-sign or
# -Wno-implicit-function-declaration from build_target.sh.
# Run with a POSIX sh/MSYS/Wine harness; Win9x command.com is not MinGW evidence.
set -u
cd "\$(dirname "\$0")" || exit 1
OUT=$output
LOG=mingw_build.log
rm -f "\$LOG" *.o "\$OUT"
exec 3>&1
exec >"\$LOG" 2>&1
echo "=== $wrapper ($app) ==="
CC="\${CC:-i686-w64-mingw32-gcc}"
CFLAGS="-m32 -mconsole -static-libgcc -std=c89 -O2 -pedantic -Wall -Wno-long-long -c -D_WIN32 -DZIG_WIN32 $defs -DWINVER=0x0410 -D_WIN32_WINNT=0x0410 -D_CRT_SECURE_NO_WARNINGS -D_CRT_NONSTDC_NO_DEPRECATE -I."
LIBS="$libs"
fail() {
    echo "BUILD FAILED: \$1" >&3
    echo "BUILD FAILED: \$1"
    echo "see \$LOG" >&3
    exit 1
}
for src in *.c; do
    echo "\$CC \$CFLAGS \$src"
    "\$CC" \$CFLAGS "\$src" || fail "compile \$src"
done
[ -f c_exit.o ] || fail "compile sentinel c_exit.o missing"
echo "Linking console \$OUT with manifest libs: \$LIBS"
# shellcheck disable=SC2086
"\$CC" -m32 -mconsole -static-libgcc $linkextra -o "\$OUT" *.o \$LIBS || fail "link"
[ -f "\$OUT" ] || fail "link did not produce \$OUT"
echo "Built: \$OUT"
echo "Built: \$OUT" >&3
EOF
    chmod +x "$KIT/$app/$wrapper"
}

# ---- MSVC wrappers (generated compile script, manifest relink) ------------
write_msvc() {
    app="$1"; crt="$2"; shape="$3"; output="$4"; subsystem="$5"
    libs="$6"; wrapper="$7"; needs_dx7="$8"
    compile="build_target_${crt}.bat"
    if [ "$shape" = gui ]; then
        sysver="windows,4.0"
        sysdesc="GUI (/SUBSYSTEM:WINDOWS)"
    else
        sysver="console,4.0"
        sysdesc="console (/SUBSYSTEM:CONSOLE)"
    fi
    if [ "$crt" = nocrt ]; then
        crt_note="no-CRT"
        # Mirror build_target_nocrt.bat: no default libs, Z98's __stdcall
        # mainCRTStartup is decorated as _mainCRTStartup@0. No libcmt.
        linkopts="/NODEFAULTLIB /entry:_mainCRTStartup@0 "
        retry=""
    else
        crt_note="CRT"
        if [ "$shape" = gui ]; then
            # M16 pattern: try _mainCRTStartup, then undecorated.
            linkopts="/entry:_mainCRTStartup "
            retry="/entry:mainCRTStartup "
        else
            linkopts=""
            retry=""
        fi
    fi
    if [ -n "$retry" ]; then
        retry_block="if errorlevel 1 goto p5_retry
if exist %OUT% goto p5_built
:p5_retry
echo First GUI link failed; retrying with undecorated mainCRTStartup... >> %LOG%
if exist %OUT% del %OUT%
if exist p5_msvc.rsp del p5_msvc.rsp
echo /nologo /subsystem:$sysver /STACK:2097152 $retry /out:%OUT% > p5_msvc.rsp
echo *.obj %LIBS% >> p5_msvc.rsp
%LINK_EXE% @p5_msvc.rsp >> %LOG% 2>&1
:p5_built"
    else
        retry_block=""
    fi
    if [ "$needs_dx7" = 1 ]; then
        preflight="if exist msvc_dx7_ok del msvc_dx7_ok
call msvc_preflight_dx7.bat
if not exist msvc_dx7_ok goto p5_preflightfail"
    else
        preflight=""
    fi
    write_bat "$KIT/$app/$wrapper" <<EOF
@echo off
REM $wrapper - $app P5-M2 kit wrapper (MSVC cl, $crt_note, $shape).
REM Generated by scripts/win32_cross/prepare_p5_m2_kit.sh from manifest.txt.
REM PREREQ: fresh window + VCVARS32.BAT first; not with the Watcom env.
REM Compile: generated $compile. Final link: manifest .lib set.
REM Manifest libs: $libs
REM no-CRT variants: no default libs + decorated Z98 entry; no libcmt.
REM Log: msvc_build.log (stdout+stderr). Use an NT/2000+ cmd.exe or MSVC CI;
REM a Win9x command.com capture is not MSVC evidence.
set OUT=$output
set LIBS=$libs
set LOG=msvc_build.log
if exist %LOG% del %LOG%
if exist 00.txt del 00.txt
if exist *.obj del *.obj
if exist %OUT% del %OUT%
if exist prog.exe del prog.exe
if exist p5_msvc.rsp del p5_msvc.rsp
$preflight
echo === $wrapper ($app) === > %LOG%
echo Compiling with generated $compile... >> %LOG%
call $compile >> %LOG% 2>&1
if exist 00.txt type 00.txt >> %LOG%
if not exist c_exit.obj goto p5_nocompile
if "%LINK_EXE%"=="" set LINK_EXE=link
if exist %OUT% del %OUT%
if exist prog.exe del prog.exe
echo Linking $sysdesc %OUT%... >> %LOG%
if exist p5_msvc.rsp del p5_msvc.rsp
echo /nologo /subsystem:$sysver /STACK:2097152 $linkopts /out:%OUT% > p5_msvc.rsp
echo *.obj %LIBS% >> p5_msvc.rsp
%LINK_EXE% @p5_msvc.rsp >> %LOG% 2>&1
$retry_block
if errorlevel 1 goto p5_linkfail
if not exist %OUT% goto p5_linkfail
echo Built: %OUT%
goto p5_done
:p5_nocompile
echo BUILD FAILED: compile did not produce c_exit.obj (see %LOG%)
goto p5_done
:p5_linkfail
echo BUILD FAILED: link did not produce %OUT% (see %LOG%)
goto p5_done
:p5_preflightfail
echo BUILD FAILED: DirectX7 preflight failed (see msvc_preflight_dx7.log)
:p5_done
EOF
}

# ---- generate every wrapper from the manifest ------------------------------
VARIANT_COUNT=0
while IFS='|' read -r app toolchain crt shape output subsystem needs_dx7 libs wrapper; do
    [ -n "$app" ] || continue
    case "$toolchain" in
        owc)
            case "$shape" in
                console) write_owc_console "$app" "$crt" "$output" "$libs" "$wrapper" "$needs_dx7" ;;
                gui) write_owc_gui "$app" "$crt" "$output" "$libs" "$wrapper" "$needs_dx7" ;;
                *) fail "unknown OWC shape: $shape" ;;
            esac
            ;;
        mingw)
            [ "$shape" = console ] || fail "MinGW GUI variant not allowed: $app $shape"
            write_mingw "$app" "$crt" "$output" "$libs" "$wrapper" "$needs_dx7"
            ;;
        msvc)
            write_msvc "$app" "$crt" "$shape" "$output" "$subsystem" "$libs" "$wrapper" "$needs_dx7"
            ;;
        *)
            fail "unknown toolchain in manifest: $toolchain"
            ;;
    esac
    if [ "$needs_dx7" = 1 ]; then
        write_dx7_probe "$app"
        case "$toolchain" in
            owc) write_owc_preflight "$app" ;;
            msvc) write_msvc_preflight "$app" ;;
            *) fail "needs_dx7 unsupported for toolchain: $toolchain" ;;
        esac
    fi
    VARIANT_COUNT=$((VARIANT_COUNT + 1))
done < "$VARIANT_LIST"
echo "ok   - $VARIANT_COUNT manifest wrappers written"

# ---- log separation helper -------------------------------------------------
cat > "$KIT/check_logs.sh" <<'EOF'
#!/bin/sh
# check_logs.sh - reject missing, empty, or cross-toolchain logs in this kit.
# usage: check_logs.sh [owc] [mingw] [msvc]
# With no args all three toolchains are expected. A toolchain is expected in
# every app directory that has a wrapper for it; its main log must exist and be
# non-empty. Per-TU OWC .err files and preflight logs are checked when present.
set -u
here=$(cd "$(dirname "$0")" && pwd)
cd "$here" || exit 1
rc=0
err() { echo "LOG CHECK FAIL: $*"; rc=1; }
bad() {
    f=$1; pat=$2; what=$3
    [ -f "$f" ] || return 0
    if grep -E -i "$pat" "$f" >/dev/null 2>&1; then
        err "$f contains $what"
    fi
}
require() {
    f=$1
    if [ ! -f "$f" ]; then
        err "missing expected log: $f"
        return 1
    fi
    [ -s "$f" ] || err "empty log: $f"
}
has_wrap() {
    d=$1; shift
    for w in "$@"; do
        [ -e "$w" ] && return 0
    done
    return 1
}
check_owc() {
    for d in */; do
        d=${d%/}; case "$d" in .*|'') continue ;; esac
        has_wrap "$d" "$d"/build_owc_console_*.bat \
            "$d"/build_owc_gui_*.bat || continue
        if require "$d/owc_00.txt"; then
            bad "$d/owc_00.txt" 'undefined reference|gcc:|error:' 'gcc diagnostics'
            bad "$d/owc_00.txt" 'error C[0-9][0-9][0-9][0-9]|fatal error C[0-9][0-9][0-9][0-9]' 'MSVC diagnostics'
        fi
        for f in "$d"/owc_*.err; do
            [ -e "$f" ] || continue
            [ -s "$f" ] || err "empty log: $f"
            bad "$f" 'undefined reference|gcc:|error:' 'gcc diagnostics'
            bad "$f" 'error C[0-9][0-9][0-9][0-9]|fatal error C[0-9][0-9][0-9][0-9]' 'MSVC diagnostics'
        done
        f="$d/owc_preflight_dx7.log"
        if [ -f "$f" ]; then
            require "$f"
            bad "$f" 'undefined reference|gcc:|error:' 'gcc diagnostics'
            bad "$f" 'error C[0-9][0-9][0-9][0-9]|fatal error C[0-9][0-9][0-9][0-9]' 'MSVC diagnostics'
        fi
    done
}
check_mingw() {
    for d in */; do
        d=${d%/}; case "$d" in .*|'') continue ;; esac
        has_wrap "$d" "$d"/build_mingw_console_*.sh || continue
        if require "$d/mingw_build.log"; then
            bad "$d/mingw_build.log" 'Error! E[0-9][0-9][0-9][0-9]|Warning! W[0-9][0-9][0-9][0-9]|Note! I[0-9][0-9][0-9][0-9]' 'OpenWatcom diagnostics'
            bad "$d/mingw_build.log" 'error C[0-9][0-9][0-9][0-9]|fatal error C[0-9][0-9][0-9][0-9]' 'MSVC diagnostics'
        fi
    done
}
check_msvc() {
    for d in */; do
        d=${d%/}; case "$d" in .*|'') continue ;; esac
        has_wrap "$d" "$d"/build_msvc_console_*.bat \
            "$d"/build_msvc_gui_*.bat || continue
        if require "$d/msvc_build.log"; then
            bad "$d/msvc_build.log" 'Error! E[0-9][0-9][0-9][0-9]|Warning! W[0-9][0-9][0-9][0-9]|Note! I[0-9][0-9][0-9][0-9]' 'OpenWatcom diagnostics'
            bad "$d/msvc_build.log" 'undefined reference|gcc:|error:' 'gcc diagnostics'
        fi
        f="$d/msvc_preflight_dx7.log"
        if [ -f "$f" ]; then
            require "$f"
            bad "$f" 'Error! E[0-9][0-9][0-9][0-9]|Warning! W[0-9][0-9][0-9][0-9]|Note! I[0-9][0-9][0-9][0-9]' 'OpenWatcom diagnostics'
            bad "$f" 'undefined reference|gcc:|error:' 'gcc diagnostics'
        fi
    done
}
if [ "$#" -eq 0 ]; then
    set -- owc mingw msvc
fi
for t in "$@"; do
    case "$t" in
        owc) check_owc ;;
        mingw) check_mingw ;;
        msvc) check_msvc ;;
        *) err "unknown toolchain: $t" ;;
    esac
done
if [ "$rc" -eq 0 ]; then
    echo "LOG CHECK OK"
else
    echo "LOG CHECK FAILED"
fi
exit "$rc"
EOF
chmod +x "$KIT/check_logs.sh"

# ---- safe sample configs (no tokens, no machine paths) --------------------
write_bat "$KIT/z98time/z98time.ini.sample" <<'EOF'
[time]
floor=1767225600
slack=86400
timeout_ms=1500
servers=pool.ntp.org,time.windows.com
state=z98time.st
allow_approximate=false
EOF

write_bat "$KIT/z98drop/resident.ini.sample" <<'EOF'
[drop]
host=
port=8080
inbox=INBOX
outbox=OUTBOX
max_file_mb=32
max_conn=4
EOF

write_bat "$KIT/z98res/resident.ini.sample" <<'EOF'
[resident]
autostart=0
state_dir=Z98

[drop]
host=
port=8080
inbox=INBOX
outbox=OUTBOX
max_file_mb=32
max_conn=4

[shot]
outdir=OUTBOX
delay=0
cursor=0
EOF
echo "ok   - sample configs (z98time, z98drop, z98res)"

# ---- root README ----------------------------------------------------------
write_bat "$KIT/README.txt" <<'EOF'
P5-M2 Win98 / OpenWatcom + MinGW + MSVC source kit
==================================================

Generated by scripts/win32_cross/prepare_p5_m2_kit.sh from the committed v161
seed compiler. This directory is git-ignored. Edit the generator, not these
generated files.

This kit contains Z98-emitted C89 sources, runtime support, the compiler-
generated OWC/MinGW/MSVC scripts, and manifest-driven wrappers for five P5-M2
apps. It ships NO prebuilt EXE. OpenWatcom 1.9 / MSVC 6 / real Win98 hardware
remain the operator gate; this kit makes no compile or runtime success claim.

Manifest
--------
manifest.txt is authoritative for every variant: toolchain, CRT/no-CRT, output
name, subsystem, complete library set, and DirectX7 preflight requirement.
Compiler-generated build scripts are a lower bound; the wrappers relink from all
objects with the manifest libraries. The supported app build path is the
wrapper, not the generated script.

Apps and variants
-----------------
  z98time   console clock rescue
  qrtool    console QR/BMP export + GUI preview
  z98shot   console screenshot export
  z98drop   console LAN upload/download
  z98res    GUI/tray resident hub (OWC/MSVC); MinGW console is intentional

Each app has OWC CRT/no-CRT, MinGW CRT/no-CRT (console), and MSVC CRT/no-CRT
variants. qrtool adds OWC GUI and MSVC GUI variants. z98res uses OWC/MSVC GUI
and MinGW console. See manifest.txt for the exact output/subsystem/libs per
variant.

Prerequisites
-------------
  * OpenWatcom 1.9 for OWC wrappers (run C:\WATCOM\OWSETENV.BAT first).
  * MinGW gcc for MinGW wrappers, run from POSIX sh/MSYS/Wine.
  * MSVC 6 cl/link for MSVC wrappers (run VCVARS32.BAT in a fresh window).
  * DirectX 7 SDK headers for qrtool: the emitted std_gfx source includes
    <ddraw.h> for every qrtool build because @isWindows() folds true. The GUI
    wrappers run an explicit preflight; console builds fail at compile if the
    header is absent. DirectDraw is loaded dynamically; no DDRAW import library
    is linked.
  * Keep each app's emitted files together in its own directory.

OWC build commands (MS-DOS Prompt; repeat per app)
--------------------------------------------------
    C:\WATCOM\OWSETENV.BAT
    cd C:\<path>\p5_m2_kit\z98time
    build_owc_console_crt.bat
    REM or build_owc_console_nocrt.bat for the no-CRT shape

MinGW build commands (POSIX sh / MSYS / Wine)
---------------------------------------------
    cd <path>/p5_m2_kit/z98time
    sh build_mingw_console_nocrt.sh
    REM log: mingw_build.log (stdout+stderr). The .bat files are not evidence.

MSVC build commands (fresh cmd.exe + VCVARS32.BAT)
--------------------------------------------------
    cd C:\<path>\p5_m2_kit\z98time
    build_msvc_console_crt.bat
    REM log: msvc_build.log. Use an NT/2000+ cmd.exe or MSVC CI.

Logs
----
  * OWC:    owc_00.txt plus per-TU owc_<tu>.err.
  * MinGW:  mingw_build.log (both streams; POSIX/Wine/MSYS harness only).
  * MSVC:   msvc_build.log (both streams on a stderr-capable cmd.exe).
  * Each wrapper clears only its own log names at start. check_logs.sh rejects
    missing/empty logs and cross-toolchain diagnostics (OWC Error!/Warning!/
    Note!, gcc undefined reference/error:, MSVC error C####). Win9x command.com
    is not MinGW or MSVC evidence. Run `sh check_logs.sh mingw` after a MinGW
    pass, `sh check_logs.sh owc` after OWC, `sh check_logs.sh msvc` after MSVC,
    or no args to require all three.


Sample configs
--------------
  z98time\z98time.ini.sample    copy to z98time.ini
  z98drop\resident.ini.sample   copy to resident.ini
  z98res\resident.ini.sample    copy to resident.ini

The samples contain no real tokens and no machine-specific paths. Set the
directories, host, and network values for your machine.

Verification boundary
---------------------
Generation proves only the -osw C/H dump, manifest, and wrapper text. It does
not prove that OWC, MinGW, or MSVC compiles or links, nor that any app runs on
Win98. Record exact OWC/MSVC hardware results and first-run smoke on the P4
machine before claiming success.
EOF

# ---- per-app README -------------------------------------------------------
app_desc() {
    case "$1" in
        z98time) echo "console clock rescue (WSOCK32)" ;;
        qrtool) echo "console QR/BMP export + GUI preview (USER32/GDI32)" ;;
        z98shot) echo "console screenshot export (USER32/GDI32/SHELL32/ADVAPI32)" ;;
        z98drop) echo "console LAN upload/download (WSOCK32/USER32/SHELL32/ADVAPI32)" ;;
        z98res) echo "GUI/tray resident hub (USER32/SHELL32/WSOCK32/ADVAPI32/GDI32)" ;;
        *) echo "$1" ;;
    esac
}

while IFS='|' read -r app entry config_sample; do
    [ -n "$app" ] || continue
    {
        echo "$app - Win98/OWC/MinGW/MSVC source kit"
        echo "========================================="
        echo "Generated from $entry with the committed v161 seed compiler (-osw)."
        echo "Source only; no EXE is shipped."
        echo
        echo "Description: $(app_desc "$app")"
        echo
        echo "Variants (from manifest.txt)"
        echo "-----------------------------"
        while IFS='|' read -r vapp toolchain crt shape output subsystem needs_dx7 libs wrapper; do
            [ "$vapp" = "$app" ] || continue
            echo "  $toolchain $crt $shape -> $output (subsystem $subsystem)"
            echo "    wrapper: $wrapper"
            echo "    libs:    $libs"
            if [ "$needs_dx7" = 1 ]; then
                echo "    requires DirectX7 headers; wrapper runs the preflight"
            fi
        done < "$VARIANT_LIST"
        echo
        if [ "$app" = qrtool ]; then
            echo "DirectX 7"
            echo "---------"
            echo "The emitted std_gfx source includes <ddraw.h> for every qrtool"
            echo "build because @isWindows() folds true. The GUI wrappers run an"
            echo "explicit OWC/MSVC preflight; console builds fail at compile if the"
            echo "header is missing. DirectDraw is loaded dynamically at runtime."
            echo
        fi
        echo "Logs"
        echo "----"
        echo "  OWC:   owc_00.txt + owc_<tu>.err"
        echo "  MinGW: mingw_build.log (POSIX/Wine/MSYS; not command.com)"
        echo "  MSVC:  msvc_build.log (NT/2000+ cmd.exe or MSVC CI)"
        echo
        if [ -n "$config_sample" ]; then
            echo "Config: copy $config_sample to its real name. The sample has no"
            echo "real tokens and no machine-specific paths."
            echo
        fi
        echo "No OWC/MSVC compile or Win98 runtime success is claimed."
        echo "Real hardware is the gate."
    } | write_bat "$KIT/$app/README.txt"
done < "$APP_LIST"
echo "ok   - root README.txt + per-app README.txt"

# ---- Step 5: completeness checks ------------------------------------------
echo "== verify kit layout =="
while IFS='|' read -r app entry config_sample; do
    [ -n "$app" ] || continue
    d="$KIT/$app"
    [ -f "$d/README.txt" ] || fail "$app missing README.txt"
    [ -n "$(find "$d" -maxdepth 1 -name '*.c' -print 2>/dev/null)" ] \
        || fail "$app has no emitted .c"
    [ -n "$(find "$d" -maxdepth 1 -name '*.h' -print 2>/dev/null)" ] \
        || fail "$app has no emitted .h"
    [ -f "$d/zig_runtime.c" ] || fail "$app missing zig_runtime.c"
    [ -f "$d/zig_pal.c" ] || fail "$app missing zig_pal.c"
    [ -f "$d/zig_nocrt.c" ] || fail "$app missing zig_nocrt.c"
    [ -f "$d/build_owc_crt.bat" ] || fail "$app missing build_owc_crt.bat"
    [ -f "$d/build_owc_nocrt.bat" ] || fail "$app missing build_owc_nocrt.bat"
    [ -f "$d/build_mingw_crt.bat" ] || fail "$app missing build_mingw_crt.bat"
    [ -f "$d/build_mingw_nocrt.bat" ] || fail "$app missing build_mingw_nocrt.bat"
    [ -f "$d/build_target_crt.bat" ] || fail "$app missing build_target_crt.bat"
    [ -f "$d/build_target_nocrt.bat" ] || fail "$app missing build_target_nocrt.bat"
    [ -z "$(find "$d" -maxdepth 1 -name '.zig1_*.tmp' -print 2>/dev/null)" ] \
        || fail "$app left .zig1_*.tmp files"
    [ ! -f "$d/emit.log" ] || fail "$app left emit.log"
done < "$APP_LIST"

variant_check() {
    app="$1"; toolchain="$2"; crt="$3"; shape="$4"; output="$5"
    subsystem="$6"; needs_dx7="$7"; libs="$8"; wrapper="$9"
    f="$KIT/$app/$wrapper"
    [ -f "$f" ] || fail "$app missing wrapper $wrapper"
    case "$toolchain" in
        owc)
            grep -F -e "set OUT=$output" "$f" >/dev/null \
                || fail "$app $wrapper output"
            if [ "$shape" = gui ]; then
                grep -F -e "system nt_win" "$f" >/dev/null \
                    || fail "$app $wrapper GUI subsystem"
            else
                grep -F -e "system nt" "$f" >/dev/null \
                    || fail "$app $wrapper console subsystem"
                if grep -F -e "system nt_win" "$f" >/dev/null; then
                    fail "$app $wrapper console wrapper is windowed"
                fi
            fi
            grep -F -e "library $libs" "$f" >/dev/null \
                || fail "$app $wrapper libs"
            ;;
        mingw)
            grep -F -e "OUT=$output" "$f" >/dev/null \
                || fail "$app $wrapper output"
            grep -F -e "-mconsole" "$f" >/dev/null \
                || fail "$app $wrapper subsystem"
            grep -F -e "LIBS=\"$libs\"" "$f" >/dev/null \
                || fail "$app $wrapper libs"
            if grep -F -e "CFLAGS=" "$f" | grep -F -e "-Wno-pointer-sign" >/dev/null; then
                fail "$app $wrapper inherits -Wno-pointer-sign"
            fi
            if grep -F -e "CFLAGS=" "$f" | grep -F -e "-Wno-implicit-function-declaration" >/dev/null; then
                fail "$app $wrapper inherits -Wno-implicit-function-declaration"
            fi
            if ! grep -F -e "CFLAGS=" "$f" | grep -F -e "-std=c89 -O2 -pedantic -Wall -Wno-long-long" >/dev/null; then
                fail "$app $wrapper frozen warning line"
            fi
            ;;
        msvc)
            grep -F -e "set OUT=$output" "$f" >/dev/null \
                || fail "$app $wrapper output"
            grep -F -e "/subsystem:$subsystem,4.0" "$f" >/dev/null \
                || fail "$app $wrapper subsystem"
            grep -F -e "set LIBS=$libs" "$f" >/dev/null \
                || fail "$app $wrapper libs"
            grep -F -e 'if "%LINK_EXE%"=="" set LINK_EXE=link' "$f" >/dev/null \
                || fail "$app $wrapper missing LINK_EXE fallback"
            grep -F -e '%LINK_EXE% @p5_msvc.rsp' "$f" >/dev/null \
                || fail "$app $wrapper missing LINK_EXE relink"
            if grep -F -e "set LIBS=" "$f" | grep -F -e "libcmt" >/dev/null; then
                fail "$app $wrapper links libcmt"
            fi
            if [ "$crt" = nocrt ]; then
                grep -F -e "/NODEFAULTLIB" "$f" >/dev/null \
                    || fail "$app $wrapper missing /NODEFAULTLIB"
                grep -F -e "/entry:_mainCRTStartup@0" "$f" >/dev/null \
                    || fail "$app $wrapper missing decorated no-CRT entry"
            else
                if [ "$shape" = gui ]; then
                    grep -F -e "/entry:_mainCRTStartup " "$f" >/dev/null \
                        || fail "$app $wrapper missing GUI CRT entry"
                    grep -F -e "/entry:mainCRTStartup " "$f" >/dev/null \
                        || fail "$app $wrapper missing GUI CRT entry retry"
                else
                    if grep -F -e "/entry:" "$f" >/dev/null; then
                        fail "$app $wrapper console CRT has an explicit entry"
                    fi
                fi
            fi
            ;;

    esac
    if [ "$needs_dx7" = 1 ]; then
        case "$toolchain" in
            owc)
                [ -f "$KIT/$app/owc_preflight_dx7.bat" ] \
                    || fail "$app missing OWC DX7 preflight"
                grep -F -e "call owc_preflight_dx7.bat" "$f" >/dev/null \
                    || fail "$app $wrapper missing preflight call"
                ;;
            msvc)
                [ -f "$KIT/$app/msvc_preflight_dx7.bat" ] \
                    || fail "$app missing MSVC DX7 preflight"
                grep -F -e "call msvc_preflight_dx7.bat" "$f" >/dev/null \
                    || fail "$app $wrapper missing preflight call"
                ;;
        esac
    fi
    printf '  ok   %-6s %-5s %-5s %-7s -> %s\n' \
        "$app" "$toolchain" "$crt" "$shape" "$output"
}

while IFS='|' read -r app toolchain crt shape output subsystem needs_dx7 libs wrapper; do
    [ -n "$app" ] || continue
    variant_check "$app" "$toolchain" "$crt" "$shape" "$output" \
        "$subsystem" "$needs_dx7" "$libs" "$wrapper"
done < "$VARIANT_LIST"

[ -f "$KIT/manifest.txt" ] || fail "manifest.txt missing"
[ -f "$KIT/check_logs.sh" ] || fail "check_logs.sh missing"
for s in z98time/z98time.ini.sample z98drop/resident.ini.sample \
         z98res/resident.ini.sample; do
    [ -f "$KIT/$s" ] || fail "missing sample config $s"
done
grep -qi 'DirectX 7' "$KIT/README.txt" || fail "root README missing DX7 note"
grep -qi 'DirectX' "$KIT/qrtool/README.txt" || fail "qrtool README missing DX7 note"
echo "ok   - five apps, $VARIANT_COUNT manifest variants, samples, READMEs, manifest, check_logs"

rm -f "$APP_LIST" "$VARIANT_LIST"

# ---- zip ------------------------------------------------------------------
echo "== zip kit =="
LIN_BIN="$(dirname "$KIT")"
[ "$LIN_BIN" = "$ROOT/lin_bin" ] || fail "KIT is not under lin_bin: $KIT"
[ -d "$LIN_BIN" ] || fail "lin_bin missing: $LIN_BIN"
if [ "$ZIP_MODE" = zip ]; then
    ( cd "$LIN_BIN" && "$ZIP_PATH" -qr "$ZIPFILE" "$KIT_NAME" ) \
        || fail "zip creation"
else
    python3 - "$LIN_BIN" "$KIT_NAME" "$ZIPFILE" <<'PY' || fail "zip creation"
import os
import sys
import zipfile

base, name, out = sys.argv[1], sys.argv[2], sys.argv[3]
root = os.path.join(base, name)
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames.sort()
        filenames.sort()
        for filename in filenames:
            path = os.path.join(dirpath, filename)
            z.write(path, os.path.relpath(path, base))
PY
fi
if command -v unzip >/dev/null 2>&1; then
    unzip -t "$ZIPFILE" >/dev/null || fail "zip test"
else
    python3 - "$ZIPFILE" <<'PY' || fail "zip test"
import sys
import zipfile

z = zipfile.ZipFile(sys.argv[1])
bad = z.testzip()
if bad is not None:
    print("bad zip member:", bad)
    sys.exit(1)
PY
fi
echo "ok   - $ZIPFILE"

echo "P5_M2_KIT OK"
echo "  $KIT"
echo "  $ZIPFILE"
echo "  manifest variants: $VARIANT_COUNT"
