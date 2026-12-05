#!/bin/sh
# prepare_p5_m2_kit.sh - generate the git-ignored P5-M2 Win98/OWC source kit.
#
# Plan: docs/superpowers/plans/2026-12-04-z98-p5-m2-bytes-in-out-plan.md
#       Extra Task A (P4 Win98 OWC kit).
#
# Emits each app entry with `-osw` from the v160 seed compiler into
# lin_bin/p5_m2_kit/<app>/, keeps the emitted C/H, runtime support, and the
# compiler-generated OWC script, removes compiler temp spill files, then adds
# small app-specific OpenWatcom wrappers, per-app notes, and safe sample
# configs. A zip of the tree is written beside it.
#
# The kit ships source only: no prebuilt EXE. OpenWatcom 1.9 and real Win98
# hardware remain the operator gate; this script makes no compile or runtime
# success claim.
#
# Env: ZIG      v160 seed compiler (default /tmp/p5m2_binding_std/zig1_5_clean)
#      KIT      kit directory (default <repo>/lin_bin/p5_m2_kit)
#      ZIPFILE  output zip (default <repo>/lin_bin/p5_m2_kit.zip)
#      ZIP_BIN  zip executable (default `zip`)
#
# Run from anywhere. Exits non-zero on generation, completeness, or zip failure.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m2_binding_std/zig1_5_clean}"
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
command -v "$ZIP_BIN" >/dev/null 2>&1 || fail "zip executable not found: $ZIP_BIN"
ZIP_BIN="$(command -v "$ZIP_BIN")"
KIT_NAME="$(basename "$KIT")"
LIN_BIN="$(dirname "$KIT")"

# write_bat <path> : stdin -> CRLF file (Win98 Notepad/command.com safe).
write_bat() {
    while IFS= read -r line; do
        printf '%s\r\n' "$line"
    done > "$1"
}

# ---- Step 1: clean only the old generated paint kits ----------------------
echo "== clean old generated paint kits =="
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

# ---- Step 2/3: emit all five apps -----------------------------------------
for app in $APPS; do
    entry="examples/z98/$app/main.zig"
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
    echo "ok   - $app C/H + generated OWC script"
done

# ---- wrappers (M16 pattern: compile with generated script, relink) --------
write_console_wrapper() {
    app="$1"
    out="$2"
    libs="$3"
    write_bat "$KIT/$app/build_owc.bat" <<EOF
@echo off
REM build_owc.bat - $app P5-M2 kit wrapper (OpenWatcom 1.9, console).
REM PREREQ: run C:\WATCOM\OWSETENV.BAT in this window first.
REM Calls the compiler-generated build_owc_crt.bat to compile every emitted
REM .c, then relinks those objects as a console EXE named $out.
REM Output: $out. Do not rely on command.com process exit codes.
echo === build_owc.bat ($app) ===
echo Compiling with OpenWatcom 1.9 (generated build_owc_crt.bat)...
call build_owc_crt.bat
if not exist c_exit.obj goto p5_nocompile
if exist $out del $out
if exist prog.exe del prog.exe
echo Linking console $out...
if exist p5_link.lnk del p5_link.lnk
echo system nt > p5_link.lnk
echo option stack=2097152 >> p5_link.lnk
echo file *.obj >> p5_link.lnk
echo name $out >> p5_link.lnk
echo library $libs >> p5_link.lnk
wlink @p5_link.lnk
if errorlevel 1 goto p5_linkfail
if not exist $out goto p5_linkfail
echo Built: $out
goto p5_done
:p5_nocompile
echo BUILD FAILED: compile did not produce the .obj files (see 00.txt, *.err)
goto p5_done
:p5_linkfail
echo BUILD FAILED: console link did not produce $out (see 00.txt)
:p5_done
EOF
}

write_gui_wrapper() {
    app="$1"
    out="$2"
    libs="$3"
    write_bat "$KIT/$app/build_owc_gui.bat" <<EOF
@echo off
REM build_owc_gui.bat - $app P5-M2 kit wrapper (OpenWatcom 1.9, static CRT, GUI).
REM PREREQ: run C:\WATCOM\OWSETENV.BAT in this window first.
REM Compiles with the generator's build_owc_crt.bat, then relinks the same
REM objects as system nt_win (GUI) with $libs and name $out.
REM The explicit mainCRTStartup start keeps the CRT console startup (the
REM windowed default would look for WinMain; Z98 emits main). If that spelling
REM is not accepted, this wrapper retries once with _mainCRTStartup.
REM Output: $out. Do not rely on command.com process exit codes.
echo === build_owc_gui.bat ($app) ===
echo Compiling with OpenWatcom 1.9 (generated build_owc_crt.bat)...
call build_owc_crt.bat
if not exist c_exit.obj goto p5_nocompile
if exist $out del $out
if exist prog.exe del prog.exe
echo Linking GUI $out (system nt_win)...
if exist p5_gui.lnk del p5_gui.lnk
echo system nt_win > p5_gui.lnk
echo option start=mainCRTStartup >> p5_gui.lnk
echo option stack=2097152 >> p5_gui.lnk
echo file *.obj >> p5_gui.lnk
echo name $out >> p5_gui.lnk
echo library $libs >> p5_gui.lnk
wlink @p5_gui.lnk
if errorlevel 1 goto p5_retry
if exist $out goto p5_built
:p5_retry
echo First GUI link failed; retrying with _mainCRTStartup...
if exist $out del $out
if exist p5_gui.lnk del p5_gui.lnk
echo system nt_win > p5_gui.lnk
echo option start=_mainCRTStartup >> p5_gui.lnk
echo option stack=2097152 >> p5_gui.lnk
echo file *.obj >> p5_gui.lnk
echo name $out >> p5_gui.lnk
echo library $libs >> p5_gui.lnk
wlink @p5_gui.lnk
if errorlevel 1 goto p5_linkfail
if not exist $out goto p5_linkfail
:p5_built
echo Built: $out
goto p5_done
:p5_nocompile
echo BUILD FAILED: compile did not produce the .obj files (see 00.txt, *.err)
goto p5_done
:p5_linkfail
echo BUILD FAILED: GUI link did not produce $out (see 00.txt)
:p5_done
EOF
}

write_console_wrapper z98time z98time.exe "kernel32,wsock32"
write_console_wrapper qrtool qrtool.exe "kernel32,user32,gdi32"
write_gui_wrapper qrtool qrtool_gui.exe "kernel32,user32,gdi32"
write_console_wrapper z98shot z98shot.exe \
    "kernel32,user32,gdi32,shell32,advapi32"
write_console_wrapper z98drop z98drop.exe \
    "kernel32,wsock32,user32,shell32,advapi32"
write_gui_wrapper z98res z98res.exe \
    "kernel32,user32,shell32,wsock32,advapi32,gdi32"
echo "ok   - wrappers written"

# ---- Step 4: safe sample configs (no tokens, no machine paths) ------------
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
P5-M2 Win98 / OpenWatcom source kit
===================================

Generated by scripts/win32_cross/prepare_p5_m2_kit.sh. This directory is
git-ignored. Edit the generator, not these generated files.

This kit contains Z98-emitted C89 sources, runtime support, the generated OWC
scripts, and small OpenWatcom wrappers for five P5-M2 apps. It ships NO
prebuilt EXE. OpenWatcom 1.9 on real Win98 hardware is the authority; this kit
makes no OWC compile or Win98 runtime success claim.

Apps
----
  z98time   console clock rescue                  (WSOCK32)
  qrtool    console QR/BMP export + GUI preview   (USER32/GDI32)
  z98shot   console screenshot export             (USER32/GDI32/SHELL32/ADVAPI32)
  z98drop   console LAN upload/download           (WSOCK32/USER32/SHELL32/ADVAPI32)
  z98res    GUI/tray resident hub                 (USER32/SHELL32/WSOCK32/ADVAPI32/GDI32)

Prerequisites
-------------
  * Windows 98SE with OpenWatcom 1.9 installed at C:\WATCOM.
  * For qrtool --show: DirectX 7 headers on the OWC INCLUDE path. The emitted
    std_gfx source includes <ddraw.h>; DirectDraw is loaded dynamically at
    runtime, so no DDRAW import library is linked.
  * Keep each app's emitted files together in its own directory.

Build commands (Open an MS-DOS Prompt; repeat per app)
------------------------------------------------------
    C:\WATCOM\OWSETENV.BAT
    cd C:\<path>\p5_m2_kit\z98time
    build_owc.bat

Per-app output:

  z98time\build_owc.bat      -> z98time.exe   (console)
  qrtool\build_owc.bat       -> qrtool.exe    (console)
  qrtool\build_owc_gui.bat   -> qrtool_gui.exe (GUI; use for --show)
  z98shot\build_owc.bat      -> z98shot.exe   (console)
  z98drop\build_owc.bat      -> z98drop.exe   (console)
  z98res\build_owc_gui.bat   -> z98res.exe    (GUI/tray)

Exact per-app command lines:

    C:\WATCOM\OWSETENV.BAT
    cd C:\<path>\p5_m2_kit\z98time
    build_owc.bat

    C:\WATCOM\OWSETENV.BAT
    cd C:\<path>\p5_m2_kit\qrtool
    build_owc.bat
    REM For the --show preview:
    build_owc_gui.bat
    qrtool_gui.exe HELLO --show

    C:\WATCOM\OWSETENV.BAT
    cd C:\<path>\p5_m2_kit\z98shot
    build_owc.bat

    C:\WATCOM\OWSETENV.BAT
    cd C:\<path>\p5_m2_kit\z98drop
    build_owc.bat

    C:\WATCOM\OWSETENV.BAT
    cd C:\<path>\p5_m2_kit\z98res
    build_owc_gui.bat

The build_owc.bat wrappers call the compiler-generated build_owc_crt.bat to
compile every emitted .c, then relink the same objects as console `system nt`
with the app import libraries. The GUI wrappers relink as `system nt_win` with
explicit `option start=mainCRTStartup` and retry `_mainCRTStartup`, as in the
M16 kit. The generated build_owc_crt.bat remains available and is called by
each wrapper; do not edit it by hand.

Sample configs
--------------
  z98time\z98time.ini.sample    copy to z98time.ini
  z98drop\resident.ini.sample   copy to resident.ini
  z98res\resident.ini.sample    copy to resident.ini

The samples contain no real tokens and no machine-specific paths. Set the
directories, host, and network values for your machine.

Verification boundary
---------------------
Generation proves only the -osw C/H dump and kit layout. It does not prove
that OpenWatcom compiles, links, or that any app runs on Win98. Record exact
OWC results and first-run smoke on the P4 machine before claiming success.
EOF

# ---- per-app notes --------------------------------------------------------
write_bat "$KIT/z98time/README.txt" <<'EOF'
z98time - Win98/OWC source kit
==============================
Generated from examples/z98/z98time/main.zig with the v160 seed compiler
(`-osw`). Source only; no EXE is shipped.

Commands
--------
    C:\WATCOM\OWSETENV.BAT
    cd C:\<path>\p5_m2_kit\z98time
    build_owc.bat

Expected output: z98time.exe (console `system nt`). The wrapper calls the
generated build_owc_crt.bat, then relinks the objects as z98time.exe with
kernel32,wsock32.

Config: copy z98time.ini.sample to z98time.ini. The sample has no real tokens
or machine-specific paths.

No OWC compile or Win98 runtime success is claimed. Real hardware is the gate.
EOF

write_bat "$KIT/qrtool/README.txt" <<'EOF'
qrtool - Win98/OWC source kit
=============================
Generated from examples/z98/qrtool/main.zig with the v160 seed compiler
(`-osw`). Source only; no EXE is shipped.

Console commands (BMP export, capacity)
---------------------------------------
    C:\WATCOM\OWSETENV.BAT
    cd C:\<path>\p5_m2_kit\qrtool
    build_owc.bat

Expected output: qrtool.exe (console `system nt`) linked with
kernel32,user32,gdi32.

GUI --show commands (requires DirectX 7 headers)
------------------------------------------------
    C:\WATCOM\OWSETENV.BAT
    cd C:\<path>\p5_m2_kit\qrtool
    build_owc_gui.bat
    qrtool_gui.exe HELLO --show

Expected output: qrtool_gui.exe (GUI `system nt_win`, explicit
mainCRTStartup with _mainCRTStartup retry) linked with kernel32,user32,gdi32.
The emitted std_gfx source includes <ddraw.h>, so the DirectX 7 SDK headers
must be on the OWC INCLUDE path for --show. DirectDraw itself is loaded
dynamically at runtime.

No OWC compile or Win98 runtime success is claimed. Real hardware is the gate.
EOF

write_bat "$KIT/z98shot/README.txt" <<'EOF'
z98shot - Win98/OWC source kit
==============================
Generated from examples/z98/z98shot/main.zig with the v160 seed compiler
(`-osw`). Source only; no EXE is shipped.

Commands
--------
    C:\WATCOM\OWSETENV.BAT
    cd C:\<path>\p5_m2_kit\z98shot
    build_owc.bat

Expected output: z98shot.exe (console `system nt`). The wrapper calls the
generated build_owc_crt.bat, then relinks the objects as z98shot.exe with
kernel32,user32,gdi32,shell32,advapi32.

No OWC compile or Win98 runtime success is claimed. Real hardware is the gate.
EOF

write_bat "$KIT/z98drop/README.txt" <<'EOF'
z98drop - Win98/OWC source kit
==============================
Generated from examples/z98/z98drop/main.zig with the v160 seed compiler
(`-osw`). Source only; no EXE is shipped.

Commands
--------
    C:\WATCOM\OWSETENV.BAT
    cd C:\<path>\p5_m2_kit\z98drop
    build_owc.bat

Expected output: z98drop.exe (console `system nt`). The wrapper calls the
generated build_owc_crt.bat, then relinks the objects as z98drop.exe with
kernel32,wsock32,user32,shell32,advapi32.

Config: copy resident.ini.sample to resident.ini. The sample has no real token
and no machine-specific paths.

No OWC compile or Win98 runtime success is claimed. Real hardware is the gate.
EOF

write_bat "$KIT/z98res/README.txt" <<'EOF'
z98res - Win98/OWC source kit
=============================
Generated from examples/z98/z98res/main.zig with the v160 seed compiler
(`-osw`). Source only; no EXE is shipped.

Commands
--------
    C:\WATCOM\OWSETENV.BAT
    cd C:\<path>\p5_m2_kit\z98res
    build_owc_gui.bat

Expected output: z98res.exe (GUI/tray `system nt_win`, explicit
mainCRTStartup with _mainCRTStartup retry) linked with
kernel32,user32,shell32,wsock32,advapi32,gdi32.

Config: copy resident.ini.sample to resident.ini. The sample has no real token
and no machine-specific paths.

No OWC compile or Win98 runtime success is claimed. Real hardware is the gate.
EOF
echo "ok   - root README.txt + per-app README.txt"

# ---- Step 5: completeness checks ------------------------------------------
echo "== verify kit layout =="
for app in $APPS; do
    d="$KIT/$app"
    [ -f "$d/build_owc_crt.bat" ] || fail "$app missing build_owc_crt.bat"
    [ -f "$d/README.txt" ] || fail "$app missing README.txt"
    [ -n "$(find "$d" -maxdepth 1 -name '*.c' -print 2>/dev/null)" ] \
        || fail "$app has no emitted .c"
    [ -n "$(find "$d" -maxdepth 1 -name '*.h' -print 2>/dev/null)" ] \
        || fail "$app has no emitted .h"
    [ -f "$d/zig_runtime.c" ] || fail "$app missing zig_runtime.c"
    [ -f "$d/zig_pal.c" ] || fail "$app missing zig_pal.c"
    [ -f "$d/zig_nocrt.c" ] || fail "$app missing zig_nocrt.c"
    [ -z "$(find "$d" -maxdepth 1 -name '.zig1_*.tmp' -print 2>/dev/null)" ] \
        || fail "$app left .zig1_*.tmp files"
    [ ! -f "$d/emit.log" ] || fail "$app left emit.log"
done

[ -f "$KIT/z98time/build_owc.bat" ] || fail "z98time missing console wrapper"
[ -f "$KIT/qrtool/build_owc.bat" ] || fail "qrtool missing console wrapper"
[ -f "$KIT/qrtool/build_owc_gui.bat" ] || fail "qrtool missing GUI wrapper"
[ -f "$KIT/z98shot/build_owc.bat" ] || fail "z98shot missing console wrapper"
[ -f "$KIT/z98drop/build_owc.bat" ] || fail "z98drop missing console wrapper"
[ -f "$KIT/z98res/build_owc_gui.bat" ] || fail "z98res missing GUI wrapper"

grep -q 'system nt' "$KIT/z98time/build_owc.bat" || fail "z98time not console"
grep -q 'library kernel32,wsock32' "$KIT/z98time/build_owc.bat" \
    || fail "z98time wrapper libs"
grep -q 'library kernel32,user32,gdi32' "$KIT/qrtool/build_owc.bat" \
    || fail "qrtool console wrapper libs"
grep -q 'system nt_win' "$KIT/qrtool/build_owc_gui.bat" \
    || fail "qrtool GUI wrapper not windowed"
grep -q 'option start=mainCRTStartup' "$KIT/qrtool/build_owc_gui.bat" \
    || fail "qrtool GUI wrapper missing CRT startup"
grep -q 'option start=_mainCRTStartup' "$KIT/qrtool/build_owc_gui.bat" \
    || fail "qrtool GUI wrapper missing retry startup"
grep -q 'library kernel32,user32,gdi32' "$KIT/qrtool/build_owc_gui.bat" \
    || fail "qrtool GUI wrapper libs"
grep -q 'library kernel32,user32,gdi32,shell32,advapi32' \
    "$KIT/z98shot/build_owc.bat" || fail "z98shot wrapper libs"
grep -q 'library kernel32,wsock32,user32,shell32,advapi32' \
    "$KIT/z98drop/build_owc.bat" || fail "z98drop wrapper libs"
grep -q 'system nt_win' "$KIT/z98res/build_owc_gui.bat" \
    || fail "z98res not GUI"
grep -q 'option start=mainCRTStartup' "$KIT/z98res/build_owc_gui.bat" \
    || fail "z98res GUI wrapper missing CRT startup"
grep -q 'option start=_mainCRTStartup' "$KIT/z98res/build_owc_gui.bat" \
    || fail "z98res GUI wrapper missing retry startup"
grep -q 'library kernel32,user32,shell32,wsock32,advapi32,gdi32' \
    "$KIT/z98res/build_owc_gui.bat" || fail "z98res wrapper libs"

for s in z98time/z98time.ini.sample z98drop/resident.ini.sample \
         z98res/resident.ini.sample; do
    [ -f "$KIT/$s" ] || fail "missing sample config $s"
done
grep -qi 'DirectX 7' "$KIT/README.txt" || fail "root README missing DX7 note"
grep -qi 'DirectX 7' "$KIT/qrtool/README.txt" \
    || fail "qrtool README missing DX7 note"
echo "ok   - five apps, wrappers, samples, and READMEs present"

# ---- zip ------------------------------------------------------------------
echo "== zip kit =="
[ "$LIN_BIN" = "$ROOT/lin_bin" ] || fail "KIT is not under lin_bin: $KIT"
[ -d "$LIN_BIN" ] || fail "lin_bin missing: $LIN_BIN"
( cd "$LIN_BIN" && "$ZIP_BIN" -qr "$ZIPFILE" "$KIT_NAME" ) \
    || fail "zip creation"
"$ZIP_BIN" -T "$ZIPFILE" >/dev/null || fail "zip test"
echo "ok   - $ZIPFILE"

echo "P5_M2_KIT OK"
echo "  $KIT"
echo "  $ZIPFILE"
