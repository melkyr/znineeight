#!/bin/sh
# prepare_p5_all_kit.sh - generate one P5 kit for every milestone.
#
# Output (git-ignored):
#   lin_bin/p5_all_kit/
#     README.txt
#     cookbook.md
#     manifest.txt
#     prebuilt/<app>/<app>.exe + minimal config/sample + tests/
#     src/<app>/ emitted C/H, runtime, OWC/MinGW/MSVC wrappers + tests/
#
# The prebuilt tree is no-CRT MinGW PE32 built with the v176 seed compiler.
# The source tree is the existing M4 source kit plus z98time, so OWC/MinGW/MSVC
# wrappers are available. No EXE/OBJ/log is placed in the source tree.
#
# Env:
#   ZIG  seed compiler (default /tmp/p5m4d_t14b_work/zig1_5_clean)
#   KIT  output directory (default <repo>/lin_bin/p5_all_kit)
#
# Run from anywhere. Exit non-zero on generation or build failure.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m4d_t14b_work/zig1_5_clean}"
KIT="${KIT:-$ROOT/lin_bin/p5_all_kit}"
BUILD="$KIT/.build"
SRC="$KIT/src"
PRE="$KIT/prebuilt"

fail() {
    echo "P5_ALL_KIT FAIL: $1"
    exit 1
}

[ -x "$ZIG" ] || fail "compiler not found or not executable: $ZIG"
case "$KIT" in
    ""|"/"|".") fail "refusing unsafe KIT path: '$KIT'" ;;
esac

write_crlf() {
    while IFS= read -r line; do
        printf '%s\r\n' "$line"
    done
}

# app|milestone|entry|libs
app_rows() {
    cat <<'EOF'
z98time|M1|examples/z98/z98time/main.zig|-lkernel32 -lwinmm -lwsock32
qrtool|M1|examples/z98/qrtool/main.zig|-lkernel32 -luser32 -lgdi32
z98res|M2|examples/z98/z98res/main.zig|-lkernel32 -luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32
z98drop|M2|examples/z98/z98drop/main.zig|-lkernel32 -luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32
z98shot|M2|examples/z98/z98shot/main.zig|-lkernel32 -luser32 -lgdi32 -lshell32 -ladvapi32
z98view|M3|examples/z98/z98view/main.zig|-lkernel32 -lwinmm -luser32 -lgdi32 -lshell32 -ladvapi32
z98wall|M3|examples/z98/z98wall/main.zig|-lkernel32 -lwinmm -luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32
z98zip|M3|examples/z98/z98zip/main.zig|-lkernel32 -lwinmm
z98tls|M4B|examples/z98/z98tls/main.zig|-lkernel32 -lwsock32
tls_demo|M4B|examples/z98/demo/tls_demo/main.zig|-lkernel32 -lwsock32
z98arch|M4C|examples/z98/z98arch/main.zig|-lkernel32 -lwsock32
z98sky|M4C|examples/z98/z98sky/main.zig|-lkernel32 -lwsock32
z98up|M4C|examples/z98/z98up/main.zig|-lkernel32 -lwsock32
z98clip|M4C|examples/z98/z98clip/main.zig|-lkernel32 -luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32
z98gem|M4D|examples/z98/z98gem/main.zig|-lkernel32 -luser32 -lgdi32 -lwsock32
z98irc|M4D|examples/z98/z98irc/main.zig|-lkernel32 -luser32 -lgdi32 -lwsock32
z98print|M4D|examples/z98/z98print/main.zig|-lkernel32 -luser32 -lgdi32 -lwsock32
EOF
}

app_tests_dir() {
    case "$1" in
        tls_demo) echo "examples/z98/demo/tls_demo/tests" ;;
        *) echo "examples/z98/$1/tests" ;;
    esac
}

copy_tests() {
    app="$1"
    dest="$2"
    src_tests="$(app_tests_dir "$app")"
    if [ -d "$ROOT/$src_tests" ]; then
        mkdir -p "$dest" || fail "mkdir $dest"
        cp -R "$ROOT/$src_tests/." "$dest/" || fail "copy tests for $app"
    fi
}

copy_configs() {
    app="$1"
    dest="$2"
    case "$app" in
        z98time)
            [ -f "$SRC/z98time/z98time.ini.sample" ] && cp "$SRC/z98time/z98time.ini.sample" "$dest/z98time.ini"
            ;;
        z98wall)
            [ -f "$SRC/z98wall/wall.ini.sample" ] && cp "$SRC/z98wall/wall.ini.sample" "$dest/wall.ini"
            ;;
        z98res|z98clip)
            [ -f "$SRC/z98res/resident.ini.sample" ] && cp "$SRC/z98res/resident.ini.sample" "$dest/resident.ini"
            ;;
        z98irc)
            cp "$ROOT/examples/z98/z98irc/tests/fixtures/profile.ini" "$dest/profile.ini.sample" || true
            {
                echo "server=irc.libera.chat"
                echo "port=6697"
                echo "nick=z98test"
                echo "user=z98test"
                echo "realname=Z98 IRC Test"
                echo "channel=#z98"
                echo "cred_file=z98irc.cred"
                echo "time_state=time_state.ini"
            } | write_crlf > "$dest/profile.ini"
            ;;
        z98gem)
            cp "$ROOT/examples/z98/z98gem/tests/fixtures/known_hosts.ini" "$dest/known_hosts.ini.sample" || true
            ;;
        z98print)
            cp "$ROOT/examples/z98/z98print/tests/fixtures/known_hosts.ini" "$dest/known_hosts.ini.sample" || true
            ;;
        tls_demo)
            cp "$ROOT/examples/z98/demo/tls_demo/ca_store.bin" "$dest/ca_store.bin" || true
            ;;
        z98tls)
            cp -R "$ROOT/examples/z98/z98tls/tests/fixtures/." "$dest/" || true
            ;;
    esac
}

copy_samples() {
    app="$1"
    dest="$2"
    case "$app" in
        z98view|z98wall)
            cp "$ROOT/examples/z98/z98view/tests/fixtures/img.bmp" "$dest/sample.bmp" || true
            ;;
        z98arch|z98sky)
            cp "$ROOT/examples/z98/z98view/tests/fixtures/img.png" "$dest/sample.png" || true
            ;;
        z98print)
            cp "$ROOT/examples/z98/z98print/tests/fixtures/page.ps" "$dest/sample.ps" || true
            cp "$ROOT/examples/z98/z98print/tests/fixtures/image.png" "$dest/sample.png" || true
            ;;
        z98up)
            printf 'test upload file\n' > "$dest/sample.txt"
            ;;
    esac
}

write_prebuilt_readme() {
    app="$1"
    dir="$2"
    {
        echo "$app - prebuilt"
        echo ""
        echo "Run $app.exe from this folder."
        echo "If a .ini or .sample file is here, read it before running."
        echo "The tests folder has recorded files used by the source kit test scripts."
        echo ""
        echo "This is a test build. It has no live-service or Win98 hardware claim."
    } | write_crlf > "$dir/README.txt"
}

# ---- clean and make the two trees -----------------------------------------
echo "== clean $KIT =="
rm -rf "$KIT" || fail "remove old kit"
mkdir -p "$SRC" "$PRE" "$BUILD" || fail "mkdir kit"
app_rows > "$BUILD/apps" || fail "write app list"

# ---- source tree: M4 source kit, then add z98time --------------------------
echo "== source kit: M4 apps =="
KIT="$SRC" ZIG="$ZIG" sh "$ROOT/scripts/win32_cross/prepare_p5_m4_kit.sh" \
    || fail "M4 source kit generation failed"

echo "== source kit: add z98time =="
TIME_KIT="$BUILD/time_src"
KIT="$TIME_KIT" ZIG="$ZIG" sh "$ROOT/scripts/win32_cross/prepare_p5_m2_kit.sh" \
    || fail "M2 z98time source generation failed"
[ -d "$TIME_KIT/z98time" ] || fail "z98time source dir missing"
cp -R "$TIME_KIT/z98time" "$SRC/z98time" || fail "copy z98time source"
rm -rf "$TIME_KIT"

# Copy fixtures/tests into the source tree for every app.
while IFS='|' read -r app milestone entry libs; do
    [ -n "$app" ] || continue
    copy_tests "$app" "$SRC/$app/tests"
done < "$BUILD/apps"

# ---- prebuilt tree: no-CRT PE32 for every app ------------------------------
echo "== prebuilt: no-CRT builds =="
mkdir -p "$BUILD/logs" || fail "mkdir build logs"
while IFS='|' read -r app milestone entry libs; do
    [ -n "$app" ] || continue
    [ -f "$ROOT/$entry" ] || fail "entry missing: $entry"
    outdir="$PRE/$app"
    mkdir -p "$outdir" || fail "mkdir $outdir"
    log="$BUILD/logs/$app.log"
    echo "== build $app ($milestone) =="
    if ! ROOT="$ROOT" DUMP_TARGET="-osw" EXTRA_CFLAGS="-O2" EXTRA_LIBS="$libs" \
        bash "$ROOT/scripts/win32_cross/cross_nocrt.sh" \
        "$ZIG" "$entry" "$BUILD/work/$app" "$outdir/$app.exe" \
        >"$log" 2>&1; then
        echo "build failed: $app"
        sed -n '1,80p' "$log"
        fail "prebuilt build failed: $app"
    fi
    [ -f "$outdir/$app.exe" ] || fail "prebuilt EXE missing: $app"
    copy_configs "$app" "$outdir"
    copy_samples "$app" "$outdir"
    copy_tests "$app" "$outdir/tests"
    write_prebuilt_readme "$app" "$outdir"
done < "$BUILD/apps"

# ---- manifest --------------------------------------------------------------
{
    echo "# P5 all-milestones kit manifest"
    echo "# app|milestone|source_entry|prebuilt_exe|source_dir|prebuilt_dir"
    while IFS='|' read -r app milestone entry libs; do
        [ -n "$app" ] || continue
        echo "$app|$milestone|$entry|prebuilt/$app/$app.exe|src/$app|prebuilt/$app"
    done < "$BUILD/apps"
} > "$KIT/manifest.txt" || fail "write manifest"

# ---- plain-English top-level docs -----------------------------------------
cat > "$KIT/README.txt" <<'EOF'
P5 ALL-MILESTONES TEST KIT
==========================

This kit has two folders.

1. prebuilt
   Ready-to-run Windows programs. Open a program folder and double-click the
   EXE. Keep the EXE in its own folder; the settings files live beside it.

2. src
   Source code and build files. Use this folder if you want to build the
   programs yourself with OpenWatcom, MinGW, or MSVC.

Start with cookbook.md. It tells you what to open and what to type.

Every program is a test build. Nothing here proves real Windows 98 hardware,
OpenWatcom, MSVC, or live Internet services.

Seed: v176. This kit is for testing only.
EOF
write_crlf < "$KIT/README.txt" > "$KIT/README.txt.crlf" && mv "$KIT/README.txt.crlf" "$KIT/README.txt"

cat > "$KIT/cookbook.md" <<'EOF'
# P5 test kit cookbook

This cookbook is written in plain English. No build theory.

## What is in this kit

There are two main folders.

- `prebuilt` has ready-to-run `.exe` files. That is the fastest way to test.
- `src` has the source code and the build scripts. Use this when you want to
  build with OpenWatcom, MinGW, or MSVC.

The `manifest.txt` file lists every program, its milestone, its source file,
and where its EXE is.

## Before you start

Use a Windows 98 or Windows XP test machine, or a virtual machine.

Copy the whole `p5_all_kit` folder to the test machine first. Do not run
programs from a read-only CD or from a network share.

For network tests, the machine needs a working network card and a correct
clock. Programs that talk to the Internet are marked below.

## Test a prebuilt program

1. Open `prebuilt`.
2. Open the folder for the program, for example `z98view`.
3. Read `README.txt` in that folder.
4. Double-click the `.exe`.
5. If the program needs a settings file, edit the `.ini` in that same folder
   before you run it. Keep the EXE and the INI together.
6. If the program opens a window, try the buttons, close it, and open it again.

Do not move the EXE to the desktop by itself. Run it from its own folder.

## Test all prebuilt programs quickly

Open a Command Prompt in `prebuilt` and run these one at a time. Replace
`C:\P5KIT` with the folder where you copied the kit.

```bat
cd /d C:\P5KIT\prebuilt\z98time
z98time.exe --status

cd /d C:\P5KIT\prebuilt\qrtool
qrtool.exe HELLO Q.BMP

cd /d C:\P5KIT\prebuilt\z98res
z98res.exe

cd /d C:\P5KIT\prebuilt\z98drop
z98drop.exe

cd /d C:\P5KIT\prebuilt\z98shot
z98shot.exe SHOT.BMP

cd /d C:\P5KIT\prebuilt\z98view
z98view.exe sample.bmp

cd /d C:\P5KIT\prebuilt\z98wall
z98wall.exe --once sample.bmp

cd /d C:\P5KIT\prebuilt\z98zip
REM Copy a small ZIP file here first.
z98zip.exe list YOUR.ZIP

cd /d C:\P5KIT\prebuilt\z98tls
z98tls.exe --probe example.com

cd /d C:\P5KIT\prebuilt\tls_demo
tls_demo.exe -h

cd /d C:\P5KIT\prebuilt\z98arch
z98arch.exe sample.png

cd /d C:\P5KIT\prebuilt\z98sky
z98sky.exe sample.png

cd /d C:\P5KIT\prebuilt\z98up
z98up.exe --youtube sample.txt

cd /d C:\P5KIT\prebuilt\z98clip
z98clip.exe

cd /d C:\P5KIT\prebuilt\z98gem
z98gem.exe gemini://geminiprotocol.net/

cd /d C:\P5KIT\prebuilt\z98irc
z98irc.exe

cd /d C:\P5KIT\prebuilt\z98print
z98print.exe
```

If a program prints how to use it, that is normal. Follow the printed help.

## Build with OpenWatcom

1. Install OpenWatcom 1.9 on the test machine.
2. Open a Command Prompt.
3. Run `C:\WATCOM\OWSETENV.BAT`.
4. Go to the source folder for one program, for example:

```bat
cd /d C:\P5KIT\src\z98view
z98view_owc_nocrt.bat
```

The build script writes a log under `logs`. If the EXE appears in the same
folder, the build worked. If it does not, open the log and keep the last lines.

The source folder also has MinGW and MSVC scripts. Use the one that matches the
compiler you have installed.

## Test a source build

After a successful build, run the EXE from the same source folder. The source
folder has the same settings samples as the prebuilt folder.

## What needs the Internet or hardware

These need a live service, a real printer, or real hardware. They are not
proven by this kit:

- `z98time`: live time server.
- `z98res`: tray, menu, timers, real desktop.
- `z98drop`: real network transfer.
- `z98wall`: live wallpaper, real screen, fetch services.
- `z98tls`: live TLS/PQ endpoint.
- `tls_demo`: live HTTPS endpoint.
- `z98arch`: live Internet Archive.
- `z98sky`: live Bluesky.
- `z98up`: live YouTube OAuth.
- `z98clip`: real clipboard and tray.
- `z98gem`: live Gemini capsule.
- `z98irc`: live IRC server.
- `z98print`: live CUPS/IPP printer.

Offline tests that should work with the recorded files are under each app's
`tests` folder. Those tests are meant for the Linux/Wine test host, not for
double-clicking on Windows 98.

## If something fails

Keep these things:

1. The program folder, especially its `.ini` file.
2. Any `logs` folder.
3. The exact words on the screen.
4. The Windows version and whether it is real hardware or a virtual machine.

Do not send passwords or tokens in a bug report.
EOF
write_crlf < "$KIT/cookbook.md" > "$KIT/cookbook.md.crlf" && mv "$KIT/cookbook.md.crlf" "$KIT/cookbook.md"

# ---- checks ----------------------------------------------------------------
echo "== checks =="
app_count="$(app_rows | wc -l | tr -d ' ')"
pre_count="$(find "$PRE" -maxdepth 2 -name '*.exe' | wc -l | tr -d ' ')"
src_count="$(find "$SRC" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
[ "$app_count" = "17" ] || fail "expected 17 apps, got $app_count"
[ "$pre_count" = "17" ] || fail "expected 17 prebuilt EXEs, got $pre_count"
[ "$src_count" = "17" ] || fail "expected 17 source app dirs, got $src_count"

# Source tree must not contain build outputs.
bad="$(find "$SRC" -type f \( -name '*.o' -o -name '*.obj' -o -name '*.exe' -o -name '*.log' -o -name '*.zip' \) -print -quit)"
[ -z "$bad" ] || fail "source kit contains build output: $bad"

# Prebuilt tree must not contain source build artifacts.
bad="$(find "$PRE" -type f \( -name '*.o' -o -name '*.obj' -o -name '*.c' -o -name '*.h' -o -name '*.log' -o -name '*.zip' \) -print -quit)"
[ -z "$bad" ] || fail "prebuilt kit contains source/build output: $bad"

echo "P5_ALL_KIT OK: 17 apps, 17 prebuilt EXEs, two trees"
echo "prebuilt: $PRE"
echo "source:   $SRC"
