#!/bin/sh
# prepare_p5_m4_kit.sh - generate the git-ignored P5-M4 Win98 source kit.
#
# Plan: docs/superpowers/plans/2026-12-07-z98-p5-m4c-publish-apps-plan.md
#       Task 16 (source-only folder kit, no zip).
# Spec: examples/P5-M4.txt (Part 1 R1-R6, Part 2 memory) with plan amendments.
#
# Emits each app with `-osw` from the committed v176 seed compiler into
# lin_bin/p5m4_kit/<app>/, keeps the emitted C/H and runtime support, and keeps
# the compiler-generated build_target*/build_mingw*/build_owc* scripts in the
# SAME app directory. It then writes one renamed manifest wrapper per app
# variant for OpenWatcom 1.9, MinGW, and MSVC:
#   <app>_<toolchain>_<shape>_<crt>
#
# Wrapper entry policy (Win9x COMMAND.COM safe): no `cd /d`, no `%~dp0`. The
# operator must change into the app directory before running a wrapper; the
# emitted c_exit.c is the guard that proves the current directory is the app
# directory. Logs live under <app>/logs/. OWC/MSVC use the compiler-generated
# build scripts as the compile step and then relink from all objects using the
# manifest libraries. MinGW uses the frozen compile/link line directly.
#
# The kit is a folder only: no zip is created, verified, or documented. No
# prebuilt EXE is shipped. OpenWatcom 1.9 / MSVC 6 / real Win98 hardware remain
# the operator gate; this script makes no compile or runtime success claim.
#
# Env: ZIG   v176 seed compiler (default /tmp/p5m4d_t14b_work/zig1_5_clean)
#      KIT   kit directory (default <repo>/lin_bin/p5m4_kit)
#
# Run from anywhere. Exits non-zero on generation or completeness failure.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m4d_t14b_work/zig1_5_clean}"
KIT="${KIT:-$ROOT/lin_bin/p5m4_kit}"

fail() {
    echo "P5_M4_KIT FAIL: $1"
    exit 1
}

[ -x "$ZIG" ] || fail "compiler not found or not executable: $ZIG"
case "$KIT" in
    ""|"/"|".") fail "refusing unsafe KIT path: '$KIT'" ;;
esac
KIT_NAME="$(basename "$KIT")"
LIN_BIN="$(dirname "$KIT")"

# Task 17 z98zip is included only when its source was built.
HAVE_ZIP=0
[ -f "$ROOT/examples/z98/z98zip/main.zig" ] && HAVE_ZIP=1

# Task 19 z98shot is included only when its PixelSource path is built.
HAVE_SHOT=0
[ -f "$ROOT/examples/z98/z98shot/main.zig" ] && HAVE_SHOT=1

# write_bat <path> : stdin -> CRLF file (Win98 Notepad/command.com safe).
write_bat() {
    while IFS= read -r line; do
        printf '%s\r\n' "$line"
    done > "$1"
}

# ---------------------------------------------------------------------------
# Manifest authority. The compiler scripts are generic; these rows own every
# app-specific output, subsystem, and library set.
#
# apps:     app|entry|config_sample
# variants: app|toolchain|crt|shape|output|subsystem|libs|wrapper
# ---------------------------------------------------------------------------
app_manifest() {
    cat <<'EOF'
z98view|examples/z98/z98view/main.zig|
z98wall|examples/z98/z98wall/main.zig|wall.ini.sample
z98res|examples/z98/z98res/main.zig|resident.ini.sample
z98drop|examples/z98/z98drop/main.zig|
z98arch|examples/z98/z98arch/main.zig|
z98sky|examples/z98/z98sky/main.zig|
z98up|examples/z98/z98up/main.zig|
z98clip|examples/z98/z98clip/main.zig|
qrtool|examples/z98/qrtool/main.zig|
z98tls|examples/z98/z98tls/main.zig|
tls_demo|examples/z98/demo/tls_demo/main.zig|
z98gem|examples/z98/z98gem/main.zig|
z98irc|examples/z98/z98irc/main.zig|
z98print|examples/z98/z98print/main.zig|
EOF
    if [ "$HAVE_ZIP" = 1 ]; then
        echo 'z98zip|examples/z98/z98zip/main.zig|'
    fi
    if [ "$HAVE_SHOT" = 1 ]; then
        echo 'z98shot|examples/z98/z98shot/main.zig|'
    fi
    return 0
}

variant_manifest() {
    cat <<'EOF'
z98view|owc|crt|console|z98view.exe|nt|kernel32,winmm,user32,gdi32,shell32,advapi32|z98view_owc_crt.bat
z98view|owc|nocrt|console|z98view.exe|nt|kernel32,winmm,user32,gdi32,shell32,advapi32|z98view_owc_nocrt.bat
z98view|mingw|crt|console|z98view.exe|console|-lkernel32 -lwinmm -luser32 -lgdi32 -lshell32 -ladvapi32|z98view_mingw_crt.sh
z98view|mingw|nocrt|console|z98view.exe|console|-lgcc -lkernel32 -lwinmm -luser32 -lgdi32 -lshell32 -ladvapi32|z98view_mingw_nocrt.sh
z98view|msvc|crt|console|z98view.exe|console|kernel32.lib winmm.lib user32.lib gdi32.lib shell32.lib advapi32.lib|z98view_msvc_crt.bat
z98view|msvc|nocrt|console|z98view.exe|console|kernel32.lib winmm.lib user32.lib gdi32.lib shell32.lib advapi32.lib|z98view_msvc_nocrt.bat
z98wall|owc|crt|console|z98wall.exe|nt|kernel32,winmm,user32,gdi32,shell32,advapi32,wsock32|z98wall_owc_crt.bat
z98wall|owc|nocrt|console|z98wall.exe|nt|kernel32,winmm,user32,gdi32,shell32,advapi32,wsock32|z98wall_owc_nocrt.bat
z98wall|mingw|crt|console|z98wall.exe|console|-lkernel32 -lwinmm -luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32|z98wall_mingw_crt.sh
z98wall|mingw|nocrt|console|z98wall.exe|console|-lgcc -lkernel32 -lwinmm -luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32|z98wall_mingw_nocrt.sh
z98wall|msvc|crt|console|z98wall.exe|console|kernel32.lib winmm.lib user32.lib gdi32.lib shell32.lib advapi32.lib wsock32.lib|z98wall_msvc_crt.bat
z98wall|msvc|nocrt|console|z98wall.exe|console|kernel32.lib winmm.lib user32.lib gdi32.lib shell32.lib advapi32.lib wsock32.lib|z98wall_msvc_nocrt.bat
z98res|owc|crt|console|z98res.exe|nt|kernel32,user32,gdi32,shell32,advapi32,wsock32|z98res_owc_crt.bat
z98res|owc|nocrt|console|z98res.exe|nt|kernel32,user32,gdi32,shell32,advapi32,wsock32|z98res_owc_nocrt.bat
z98res|mingw|crt|console|z98res.exe|console|-lkernel32 -luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32|z98res_mingw_crt.sh
z98res|mingw|nocrt|console|z98res.exe|console|-lgcc -lkernel32 -luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32|z98res_mingw_nocrt.sh
z98res|msvc|crt|console|z98res.exe|console|kernel32.lib user32.lib gdi32.lib shell32.lib advapi32.lib wsock32.lib|z98res_msvc_crt.bat
z98res|msvc|nocrt|console|z98res.exe|console|kernel32.lib user32.lib gdi32.lib shell32.lib advapi32.lib wsock32.lib|z98res_msvc_nocrt.bat
z98drop|owc|crt|console|z98drop.exe|nt|kernel32,user32,gdi32,shell32,advapi32,wsock32|z98drop_owc_crt.bat
z98drop|owc|nocrt|console|z98drop.exe|nt|kernel32,user32,gdi32,shell32,advapi32,wsock32|z98drop_owc_nocrt.bat
z98drop|mingw|crt|console|z98drop.exe|console|-lkernel32 -luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32|z98drop_mingw_crt.sh
z98drop|mingw|nocrt|console|z98drop.exe|console|-lgcc -lkernel32 -luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32|z98drop_mingw_nocrt.sh
z98drop|msvc|crt|console|z98drop.exe|console|kernel32.lib user32.lib gdi32.lib shell32.lib advapi32.lib wsock32.lib|z98drop_msvc_crt.bat
z98drop|msvc|nocrt|console|z98drop.exe|console|kernel32.lib user32.lib gdi32.lib shell32.lib advapi32.lib wsock32.lib|z98drop_msvc_nocrt.bat
z98arch|owc|crt|console|z98arch.exe|nt|kernel32,wsock32|z98arch_owc_crt.bat
z98arch|owc|nocrt|console|z98arch.exe|nt|kernel32,wsock32|z98arch_owc_nocrt.bat
z98arch|mingw|crt|console|z98arch.exe|console|-lkernel32 -lwsock32|z98arch_mingw_crt.sh
z98arch|mingw|nocrt|console|z98arch.exe|console|-lgcc -lkernel32 -lwsock32|z98arch_mingw_nocrt.sh
z98arch|msvc|crt|console|z98arch.exe|console|kernel32.lib wsock32.lib|z98arch_msvc_crt.bat
z98arch|msvc|nocrt|console|z98arch.exe|console|kernel32.lib wsock32.lib|z98arch_msvc_nocrt.bat
z98sky|owc|crt|console|z98sky.exe|nt|kernel32,wsock32|z98sky_owc_crt.bat
z98sky|owc|nocrt|console|z98sky.exe|nt|kernel32,wsock32|z98sky_owc_nocrt.bat
z98sky|mingw|crt|console|z98sky.exe|console|-lkernel32 -lwsock32|z98sky_mingw_crt.sh
z98sky|mingw|nocrt|console|z98sky.exe|console|-lgcc -lkernel32 -lwsock32|z98sky_mingw_nocrt.sh
z98sky|msvc|crt|console|z98sky.exe|console|kernel32.lib wsock32.lib|z98sky_msvc_crt.bat
z98sky|msvc|nocrt|console|z98sky.exe|console|kernel32.lib wsock32.lib|z98sky_msvc_nocrt.bat
z98up|owc|crt|console|z98up.exe|nt|kernel32,wsock32|z98up_owc_crt.bat
z98up|owc|nocrt|console|z98up.exe|nt|kernel32,wsock32|z98up_owc_nocrt.bat
z98up|mingw|crt|console|z98up.exe|console|-lkernel32 -lwsock32|z98up_mingw_crt.sh
z98up|mingw|nocrt|console|z98up.exe|console|-lgcc -lkernel32 -lwsock32|z98up_mingw_nocrt.sh
z98up|msvc|crt|console|z98up.exe|console|kernel32.lib wsock32.lib|z98up_msvc_crt.bat
z98up|msvc|nocrt|console|z98up.exe|console|kernel32.lib wsock32.lib|z98up_msvc_nocrt.bat
z98clip|owc|crt|console|z98clip.exe|nt|kernel32,user32,gdi32,shell32,advapi32,wsock32|z98clip_owc_crt.bat
z98clip|owc|nocrt|console|z98clip.exe|nt|kernel32,user32,gdi32,shell32,advapi32,wsock32|z98clip_owc_nocrt.bat
z98clip|mingw|crt|console|z98clip.exe|console|-lkernel32 -luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32|z98clip_mingw_crt.sh
z98clip|mingw|nocrt|console|z98clip.exe|console|-lgcc -lkernel32 -luser32 -lgdi32 -lshell32 -ladvapi32 -lwsock32|z98clip_mingw_nocrt.sh
z98clip|msvc|crt|console|z98clip.exe|console|kernel32.lib user32.lib gdi32.lib shell32.lib advapi32.lib wsock32.lib|z98clip_msvc_crt.bat
z98clip|msvc|nocrt|console|z98clip.exe|console|kernel32.lib user32.lib gdi32.lib shell32.lib advapi32.lib wsock32.lib|z98clip_msvc_nocrt.bat
qrtool|owc|crt|console|qrtool.exe|nt|kernel32,user32,gdi32|qrtool_owc_crt.bat
qrtool|owc|nocrt|console|qrtool.exe|nt|kernel32,user32,gdi32|qrtool_owc_nocrt.bat
qrtool|mingw|crt|console|qrtool.exe|console|-lkernel32 -luser32 -lgdi32|qrtool_mingw_crt.sh
qrtool|mingw|nocrt|console|qrtool.exe|console|-lgcc -lkernel32 -luser32 -lgdi32|qrtool_mingw_nocrt.sh
qrtool|msvc|crt|console|qrtool.exe|console|kernel32.lib user32.lib gdi32.lib|qrtool_msvc_crt.bat
qrtool|msvc|nocrt|console|qrtool.exe|console|kernel32.lib user32.lib gdi32.lib|qrtool_msvc_nocrt.bat
z98tls|owc|crt|console|z98tls.exe|nt|kernel32,wsock32|z98tls_owc_crt.bat
z98tls|owc|nocrt|console|z98tls.exe|nt|kernel32,wsock32|z98tls_owc_nocrt.bat
z98tls|mingw|crt|console|z98tls.exe|console|-lkernel32 -lwsock32|z98tls_mingw_crt.sh
z98tls|mingw|nocrt|console|z98tls.exe|console|-lgcc -lkernel32 -lwsock32|z98tls_mingw_nocrt.sh
z98tls|msvc|crt|console|z98tls.exe|console|kernel32.lib wsock32.lib|z98tls_msvc_crt.bat
z98tls|msvc|nocrt|console|z98tls.exe|console|kernel32.lib wsock32.lib|z98tls_msvc_nocrt.bat
tls_demo|owc|crt|console|tls_demo.exe|nt|kernel32,wsock32|tls_demo_owc_crt.bat
tls_demo|owc|nocrt|console|tls_demo.exe|nt|kernel32,wsock32|tls_demo_owc_nocrt.bat
tls_demo|mingw|crt|console|tls_demo.exe|console|-lkernel32 -lwsock32|tls_demo_mingw_crt.sh
tls_demo|mingw|nocrt|console|tls_demo.exe|console|-lgcc -lkernel32 -lwsock32|tls_demo_mingw_nocrt.sh
tls_demo|msvc|crt|console|tls_demo.exe|console|kernel32.lib wsock32.lib|tls_demo_msvc_crt.bat
tls_demo|msvc|nocrt|console|tls_demo.exe|console|kernel32.lib wsock32.lib|tls_demo_msvc_nocrt.bat
z98gem|owc|crt|console|z98gem.exe|nt|kernel32,user32,gdi32,wsock32|z98gem_owc_crt.bat
z98gem|owc|nocrt|console|z98gem.exe|nt|kernel32,user32,gdi32,wsock32|z98gem_owc_nocrt.bat
z98gem|mingw|crt|console|z98gem.exe|console|-lkernel32 -luser32 -lgdi32 -lwsock32|z98gem_mingw_crt.sh
z98gem|mingw|nocrt|console|z98gem.exe|console|-lgcc -lkernel32 -luser32 -lgdi32 -lwsock32|z98gem_mingw_nocrt.sh
z98gem|msvc|crt|console|z98gem.exe|console|kernel32.lib user32.lib gdi32.lib wsock32.lib|z98gem_msvc_crt.bat
z98gem|msvc|nocrt|console|z98gem.exe|console|kernel32.lib user32.lib gdi32.lib wsock32.lib|z98gem_msvc_nocrt.bat
z98irc|owc|crt|console|z98irc.exe|nt|kernel32,user32,gdi32,wsock32|z98irc_owc_crt.bat
z98irc|owc|nocrt|console|z98irc.exe|nt|kernel32,user32,gdi32,wsock32|z98irc_owc_nocrt.bat
z98irc|mingw|crt|console|z98irc.exe|console|-lkernel32 -luser32 -lgdi32 -lwsock32|z98irc_mingw_crt.sh
z98irc|mingw|nocrt|console|z98irc.exe|console|-lgcc -lkernel32 -luser32 -lgdi32 -lwsock32|z98irc_mingw_nocrt.sh
z98irc|msvc|crt|console|z98irc.exe|console|kernel32.lib user32.lib gdi32.lib wsock32.lib|z98irc_msvc_crt.bat
z98irc|msvc|nocrt|console|z98irc.exe|console|kernel32.lib user32.lib gdi32.lib wsock32.lib|z98irc_msvc_nocrt.bat
z98print|owc|crt|console|z98print.exe|nt|kernel32,user32,gdi32,wsock32|z98print_owc_crt.bat
z98print|owc|nocrt|console|z98print.exe|nt|kernel32,user32,gdi32,wsock32|z98print_owc_nocrt.bat
z98print|mingw|crt|console|z98print.exe|console|-lkernel32 -luser32 -lgdi32 -lwsock32|z98print_mingw_crt.sh
z98print|mingw|nocrt|console|z98print.exe|console|-lgcc -lkernel32 -luser32 -lgdi32 -lwsock32|z98print_mingw_nocrt.sh
z98print|msvc|crt|console|z98print.exe|console|kernel32.lib user32.lib gdi32.lib wsock32.lib|z98print_msvc_crt.bat
z98print|msvc|nocrt|console|z98print.exe|console|kernel32.lib user32.lib gdi32.lib wsock32.lib|z98print_msvc_nocrt.bat
EOF
    if [ "$HAVE_ZIP" = 1 ]; then
        cat <<'EOF'
z98zip|owc|crt|console|z98zip.exe|nt|kernel32,winmm|z98zip_owc_crt.bat
z98zip|owc|nocrt|console|z98zip.exe|nt|kernel32,winmm|z98zip_owc_nocrt.bat
z98zip|mingw|crt|console|z98zip.exe|console|-lkernel32 -lwinmm|z98zip_mingw_crt.sh
z98zip|mingw|nocrt|console|z98zip.exe|console|-lgcc -lkernel32 -lwinmm|z98zip_mingw_nocrt.sh
z98zip|msvc|crt|console|z98zip.exe|console|kernel32.lib winmm.lib|z98zip_msvc_crt.bat
z98zip|msvc|nocrt|console|z98zip.exe|console|kernel32.lib winmm.lib|z98zip_msvc_nocrt.bat
EOF
    fi
    if [ "$HAVE_SHOT" = 1 ]; then
        cat <<'EOF'
z98shot|owc|crt|console|z98shot.exe|nt|kernel32,user32,gdi32,shell32,advapi32|z98shot_owc_crt.bat
z98shot|owc|nocrt|console|z98shot.exe|nt|kernel32,user32,gdi32,shell32,advapi32|z98shot_owc_nocrt.bat
z98shot|mingw|crt|console|z98shot.exe|console|-lkernel32 -luser32 -lgdi32 -lshell32 -ladvapi32|z98shot_mingw_crt.sh
z98shot|mingw|nocrt|console|z98shot.exe|console|-lgcc -lkernel32 -luser32 -lgdi32 -lshell32 -ladvapi32|z98shot_mingw_nocrt.sh
z98shot|msvc|crt|console|z98shot.exe|console|kernel32.lib user32.lib gdi32.lib shell32.lib advapi32.lib|z98shot_msvc_crt.bat
z98shot|msvc|nocrt|console|z98shot.exe|console|kernel32.lib user32.lib gdi32.lib shell32.lib advapi32.lib|z98shot_msvc_nocrt.bat
EOF
    fi
    return 0
}

find_app_entry() {
    case "$1" in
        z98view) echo "examples/z98/z98view/main.zig" ;;
        z98wall) echo "examples/z98/z98wall/main.zig" ;;
        z98res) echo "examples/z98/z98res/main.zig" ;;
        z98drop) echo "examples/z98/z98drop/main.zig" ;;
        z98arch) echo "examples/z98/z98arch/main.zig" ;;
        z98sky) echo "examples/z98/z98sky/main.zig" ;;
        z98up) echo "examples/z98/z98up/main.zig" ;;
        z98clip) echo "examples/z98/z98clip/main.zig" ;;
        qrtool) echo "examples/z98/qrtool/main.zig" ;;
        z98tls) echo "examples/z98/z98tls/main.zig" ;;
        tls_demo) echo "examples/z98/demo/tls_demo/main.zig" ;;
        z98gem) echo "examples/z98/z98gem/main.zig" ;;
        z98irc) echo "examples/z98/z98irc/main.zig" ;;
        z98print) echo "examples/z98/z98print/main.zig" ;;
        z98zip) echo "examples/z98/z98zip/main.zig" ;;
        z98shot) echo "examples/z98/z98shot/main.zig" ;;
        *) fail "unknown app in manifest: $1" ;;
    esac
}

find_app_config() {
    case "$1" in
        z98wall) echo "wall.ini.sample" ;;
        z98res) echo "resident.ini.sample" ;;
        z98view|z98drop|z98arch|z98sky|z98up|z98clip|qrtool|z98zip|z98tls|tls_demo) echo "" ;;
        z98gem|z98irc|z98print|z98shot) echo "" ;;
        *) fail "unknown app in manifest: $1" ;;
    esac
}

# ---- Step 1: clean only the old generated M4A kit -------------------------
echo "== clean old generated M4A kit =="
rm -f "$LIN_BIN"/*.zip 2>/dev/null || true
rm -rf "$KIT" || fail "remove old $KIT"
mkdir -p "$KIT" || fail "mkdir $KIT"
cd "$ROOT" || fail "cannot cd to $ROOT"

APP_LIST="$KIT/.apps"
VARIANT_LIST="$KIT/.variants"
app_manifest > "$APP_LIST" || fail "write app manifest"
variant_manifest > "$VARIANT_LIST" || fail "write variant manifest"
APP_COUNT="$(wc -l < "$APP_LIST" | tr -d ' ')"

# ---- Step 2/3: emit each app ----------------------------------------------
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
    # Compiler-generated scripts stay in the app directory.
    [ -f "$KIT/$app/c_exit.c" ] || fail "$app did not emit c_exit.c"
    for s in build_owc_crt.bat build_owc_nocrt.bat build_mingw_crt.bat \
             build_mingw_nocrt.bat build_target_crt.bat build_target_nocrt.bat; do
        [ -f "$KIT/$app/$s" ] || fail "$app did not emit $s"
    done
    echo "ok   - $app C/H + compiler scripts in the app directory"
done < "$APP_LIST"

# ---- app fixtures (source only) -------------------------------------------
echo "== copy app fixtures =="
mkdir -p "$KIT/z98tls/tests/fixtures" || fail "mkdir z98tls fixtures"
for f in ca_store.bin server_classical.bin server_pq.bin NOTES.md; do
    [ -f "$ROOT/examples/z98/z98tls/tests/fixtures/$f" ] \
        || fail "missing z98tls fixture: $f"
    cp "$ROOT/examples/z98/z98tls/tests/fixtures/$f" \
        "$KIT/z98tls/tests/fixtures/$f" || fail "copy z98tls fixture: $f"
done
[ -f "$ROOT/examples/z98/demo/tls_demo/ca_store.bin" ] \
    || fail "missing tls_demo ca_store.bin"
cp "$ROOT/examples/z98/demo/tls_demo/ca_store.bin" "$KIT/tls_demo/ca_store.bin" \
    || fail "copy tls_demo ca_store.bin"
echo "ok   - app fixtures (z98tls tests/fixtures, tls_demo ca_store.bin)"

# ---- manifest file (authoritative for wrappers and verification) ----------
{
    echo "# P5-M4 kit manifest (generated by scripts/win32_cross/prepare_p5_m4_kit.sh)."
    echo "# app|entry|config_samples|toolchain|crt|shape|output|subsystem|libs|wrapper"
    while IFS='|' read -r app toolchain crt shape output subsystem libs wrapper; do
        [ -n "$app" ] || continue
        entry="$(find_app_entry "$app")"
        config="$(find_app_config "$app")"
        printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' \
            "$app" "$entry" "$config" "$toolchain" "$crt" "$shape" \
            "$output" "$subsystem" "$libs" "$wrapper"
    done < "$VARIANT_LIST"
} > "$KIT/manifest.txt" || fail "write manifest.txt"

# ---- OWC wrappers (compiler-generated compile script, then relink) --------
write_owc_console() {
    app="$1"; crt="$2"; output="$3"; libs="$4"; wrapper="$5"
    compile="build_owc_${crt}.bat"
    base="${wrapper%.*}"
    log="logs\\${base}.log"
    genlog="logs\\${base}_00.txt"
    if [ "$crt" = nocrt ]; then
        extra="echo option nodefaultlibs >> p5_link.lnk
echo option start=_mainCRTStartup >> p5_link.lnk"
        crt_note="no-CRT"
    else
        extra=""
        crt_note="CRT"
    fi
    write_bat "$KIT/$app/$wrapper" <<EOF
@echo off
REM $wrapper - $app P5-M4 kit wrapper (OpenWatcom 1.9, $crt_note, console).
REM Generated by scripts/win32_cross/prepare_p5_m4_kit.sh from manifest.txt.
REM PREREQ: run C:\\WATCOM\\OWSETENV.BAT in this window first.
REM Entry point: CHANGE TO THE $app APP DIRECTORY and run this wrapper there.
REM This wrapper does not change directory; c_exit.c proves the app directory.
REM Compiler script: $compile (same app directory). Final link: system nt.
REM Manifest libs: $libs
REM Wrapper log: $log. Compiler log: $genlog plus logs\\${base}_<tu>.err.
set OUT=$output
set LOG=$log
if not exist c_exit.c goto p5_noappdir
if "%OUT%"=="" goto p5_noout
if not exist logs mkdir logs
if exist "%LOG%" del "%LOG%"
if exist ${genlog} del ${genlog}
if exist logs\\${base}_*.err for %%f in (logs\\${base}_*.err) do del "%%f"
if exist 00.txt del 00.txt
if exist *.err del *.err
if exist *.obj del *.obj
if exist %OUT% del %OUT%
if exist prog.exe del prog.exe
if exist p5_link.lnk del p5_link.lnk
if exist z98_cc.rsp del z98_cc.rsp
if exist z98_link.lnk del z98_link.lnk
echo === $wrapper ($app, OpenWatcom 1.9, $crt_note, console) === > "%LOG%"
echo Compiling with OpenWatcom 1.9 ($compile)...
echo Compiling with OpenWatcom 1.9 ($compile) >> "%LOG%"
call $compile
if exist 00.txt copy 00.txt "${genlog}" >nul
if exist 00.txt del 00.txt
if exist "${genlog}" type "${genlog}" >> "%LOG%"
if exist *.err for %%f in (*.err) do copy "%%f" "logs\\${base}_%%f" >nul
if exist *.err for %%f in (*.err) do del "%%f"
if exist logs\\${base}_*.err for %%f in (logs\\${base}_*.err) do type "%%f" >> "%LOG%"
if not exist c_exit.obj goto p5_nocompile
if exist %OUT% del %OUT%
if exist prog.exe del prog.exe
echo Linking console ${output} (system nt)...
echo Linking console ${output} (system nt)... >> "%LOG%"
if exist p5_link.lnk del p5_link.lnk
echo system nt > p5_link.lnk
$extra
echo option stack=2097152 >> p5_link.lnk
echo file *.obj >> p5_link.lnk
echo name ${output} >> p5_link.lnk
echo library $libs >> p5_link.lnk
wlink @p5_link.lnk >> "%LOG%"
if errorlevel 1 goto p5_linkfail
if not exist %OUT% goto p5_linkfail
echo Built: %OUT%
echo Built: %OUT% >> "%LOG%"
goto p5_done
:p5_nocompile
echo BUILD FAILED: compile did not produce c_exit.obj
echo FAILED COMMAND: call $compile
echo WRAPPER LOG: %LOG%
echo COMPILER LOG: ${genlog}
echo COMPILER ERR: logs\\${base}_<tu>.err
if exist "%LOG%" type "%LOG%"
if exist "${genlog}" type "${genlog}"
if exist logs\\${base}_*.err for %%f in (logs\\${base}_*.err) do type "%%f"
goto p5_done
:p5_linkfail
echo BUILD FAILED: link did not produce ${output}
echo FAILED COMMAND: wlink @p5_link.lnk
echo WRAPPER LOG: %LOG%
echo COMPILER LOG: ${genlog}
if exist "%LOG%" type "%LOG%"
goto p5_done
:p5_noappdir
echo BUILD FAILED: c_exit.c not found in the current directory.
echo Run this wrapper from the $app app directory.
echo For example: cd C:\\P5KIT\\$app
echo Then run $wrapper again.
goto p5_done
:p5_noout
echo BUILD FAILED: output name is empty
goto p5_done
:p5_done
EOF
}

# ---- MinGW wrappers (frozen compile line, manifest relink) ----------------
write_mingw() {
    app="$1"; crt="$2"; output="$3"; libs="$4"; wrapper="$5"
    base="${wrapper%.*}"
    log="logs/${base}.log"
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
# $wrapper - $app P5-M4 kit wrapper (MinGW, $crt_note, console).
# Generated by scripts/win32_cross/prepare_p5_m4_kit.sh from manifest.txt.
# Frozen warning line: -std=c89 -O2 -pedantic -Wall -Wno-long-long only.
# Deliberately does NOT inherit -Wno-pointer-sign or
# -Wno-implicit-function-declaration from build_target.sh.
# Entry point: CHANGE TO THE $app APP DIRECTORY and run this wrapper there.
# This wrapper does not cd; c_exit.c proves the app directory.
# Compiler-generated scripts stay in this app directory; this wrapper uses the
# frozen compile/link line directly. Run with a POSIX sh/MSYS/Wine harness;
# Win9x command.com is not MinGW evidence.
set -u
if [ ! -f c_exit.c ]; then
    echo "BUILD FAILED: c_exit.c not found in the current directory." >&2
    echo "Run this wrapper from the $app app directory." >&2
    echo "For example: cd <path>/$app" >&2
    echo "Then run $wrapper again." >&2
    exit 1
fi
OUT=$output
LOG=$log
mkdir -p logs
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
    echo "LOG: \$LOG" >&3
    echo "LOG: \$LOG"
    exit 1
}
for src in *.c; do
    echo "\$CC \$CFLAGS \$src"
    "\$CC" \$CFLAGS "\$src" || fail "compile failed: \$CC \$CFLAGS \$src"
done
[ -f c_exit.o ] || fail "compile sentinel c_exit.o missing"
echo "Linking console \$OUT with manifest libs: \$LIBS"
# shellcheck disable=SC2086
"\$CC" -m32 -mconsole -static-libgcc $linkextra -o "\$OUT" *.o \$LIBS || fail "link failed: \$CC -m32 -mconsole -static-libgcc $linkextra -o \$OUT *.o \$LIBS"
[ -f "\$OUT" ] || fail "link did not produce \$OUT"
echo "Built: \$OUT"
echo "Built: \$OUT" >&3
EOF
    chmod +x "$KIT/$app/$wrapper"
}

# ---- MSVC wrappers (compiler-generated compile script, then relink) ------
write_msvc() {
    app="$1"; crt="$2"; output="$3"; subsystem="$4"; libs="$5"; wrapper="$6"
    compile="build_target_${crt}.bat"
    base="${wrapper%.*}"
    log="logs\\${base}.log"
    genlog="logs\\${base}_00.txt"
    if [ "$crt" = nocrt ]; then
        crt_note="no-CRT"
        # Mirror build_target_nocrt.bat: no default libs, Z98's __stdcall
        # mainCRTStartup is decorated as _mainCRTStartup@0. No libcmt.
        linkopts="/NODEFAULTLIB /entry:_mainCRTStartup@0 "
    else
        crt_note="CRT"
        linkopts=""
    fi
    write_bat "$KIT/$app/$wrapper" <<EOF
@echo off
REM $wrapper - $app P5-M4 kit wrapper (MSVC cl, $crt_note, console).
REM Generated by scripts/win32_cross/prepare_p5_m4_kit.sh from manifest.txt.
REM PREREQ: fresh window + VCVARS32.BAT first; not with the Watcom env.
REM Entry point: CHANGE TO THE $app APP DIRECTORY and run this wrapper there.
REM This wrapper does not change directory; c_exit.c proves the app directory.
REM Compiler script: $compile (same app directory). Final link: manifest .libs.
REM Manifest libs: $libs
REM Wrapper log: $log. Compiler log: $genlog (never mixed with OWC/MinGW).
REM no-CRT variants: no default libs + decorated Z98 entry; no libcmt.
REM Use an NT/2000+ cmd.exe or MSVC CI for stderr capture;
REM a Win9x command.com capture is not MSVC evidence.
set OUT=$output
set LIBS=$libs
set LOG=$log
if not exist c_exit.c goto p5_noappdir
if "%OUT%"=="" goto p5_noout
if not exist logs mkdir logs
if exist "%LOG%" del "%LOG%"
if exist ${genlog} del ${genlog}
if exist 00.txt del 00.txt
if exist *.obj del *.obj
if exist %OUT% del %OUT%
if exist prog.exe del prog.exe
if exist p5_msvc.rsp del p5_msvc.rsp
if exist z98_cc.rsp del z98_cc.rsp
if exist z98_link.rsp del z98_link.rsp
echo === $wrapper ($app, MSVC cl, $crt_note, console) === > "%LOG%"
echo Compiling with $compile... >> "%LOG%"
call $compile >> "%LOG%" 2>&1
if exist 00.txt copy 00.txt "${genlog}" >nul
if exist 00.txt del 00.txt
if exist "${genlog}" type "${genlog}" >> "%LOG%"
if not exist c_exit.obj goto p5_nocompile
if "%LINK_EXE%"=="" set LINK_EXE=link
if exist %OUT% del %OUT%
if exist prog.exe del prog.exe
echo Linking console ${output} (/SUBSYSTEM:CONSOLE)...
echo Linking console ${output} (/SUBSYSTEM:CONSOLE)... >> "%LOG%"
if exist p5_msvc.rsp del p5_msvc.rsp
echo /nologo /subsystem:$subsystem,4.0 /STACK:2097152 $linkopts /out:${output} > p5_msvc.rsp
echo *.obj %LIBS% >> p5_msvc.rsp
%LINK_EXE% @p5_msvc.rsp >> "%LOG%" 2>&1
if errorlevel 1 goto p5_linkfail
if not exist %OUT% goto p5_linkfail
echo Built: %OUT%
echo Built: %OUT% >> "%LOG%"
goto p5_done
:p5_nocompile
echo BUILD FAILED: compile did not produce c_exit.obj
echo FAILED COMMAND: call $compile
echo WRAPPER LOG: %LOG%
echo COMPILER LOG: ${genlog}
if exist "%LOG%" type "%LOG%"
goto p5_done
:p5_linkfail
echo BUILD FAILED: link did not produce ${output}
echo FAILED COMMAND: %LINK_EXE% @p5_msvc.rsp
echo WRAPPER LOG: %LOG%
echo COMPILER LOG: ${genlog}
if exist "%LOG%" type "%LOG%"
goto p5_done
:p5_noappdir
echo BUILD FAILED: c_exit.c not found in the current directory.
echo Run this wrapper from the $app app directory.
echo For example: cd C:\\P5KIT\\$app
echo Then run $wrapper again.
goto p5_done
:p5_noout
echo BUILD FAILED: output name is empty
goto p5_done
:p5_done
EOF
}

# ---- generate every wrapper from the manifest ------------------------------
VARIANT_COUNT=0
while IFS='|' read -r app toolchain crt shape output subsystem libs wrapper; do
    [ -n "$app" ] || continue
    [ "$shape" = console ] || fail "M4A kit only supports console shape: $app $shape"
    case "$toolchain" in
        owc) write_owc_console "$app" "$crt" "$output" "$libs" "$wrapper" ;;
        mingw) write_mingw "$app" "$crt" "$output" "$libs" "$wrapper" ;;
        msvc) write_msvc "$app" "$crt" "$output" "$subsystem" "$libs" "$wrapper" ;;
        *) fail "unknown toolchain in manifest: $toolchain" ;;
    esac
    VARIANT_COUNT=$((VARIANT_COUNT + 1))
done < "$VARIANT_LIST"
echo "ok   - $VARIANT_COUNT manifest wrappers written"

# ---- log separation helper -------------------------------------------------
cat > "$KIT/check_logs.sh" <<'EOF'
#!/bin/sh
# check_logs.sh - reject missing, empty, or cross-toolchain logs in this kit.
# usage: check_logs.sh [owc] [mingw] [msvc]
# With no args all three toolchains are expected. For every supported wrapper
# <app>_<toolchain>_<shape>_<crt> its wrapper log <app>/logs/<wrapper>.log must
# exist and be non-empty. OWC/MSVC compiler transcripts stay under <app>/logs/
# and are checked when present. Cross-toolchain signatures fail.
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
check_tool_signatures() {
    f=$1; tool=$2
    case "$tool" in
        owc)
            bad "$f" 'undefined reference|gcc:|error:' 'gcc diagnostics'
            bad "$f" 'error C[0-9][0-9][0-9][0-9]|fatal error C[0-9][0-9][0-9][0-9]' 'MSVC diagnostics'
            ;;
        mingw)
            bad "$f" 'Error! E[0-9][0-9][0-9][0-9]|Warning! W[0-9][0-9][0-9][0-9]|Note! I[0-9][0-9][0-9][0-9]' 'OpenWatcom diagnostics'
            bad "$f" 'error C[0-9][0-9][0-9][0-9]|fatal error C[0-9][0-9][0-9][0-9]' 'MSVC diagnostics'
            ;;
        msvc)
            bad "$f" 'Error! E[0-9][0-9][0-9][0-9]|Warning! W[0-9][0-9][0-9][0-9]|Note! I[0-9][0-9][0-9][0-9]' 'OpenWatcom diagnostics'
            bad "$f" 'undefined reference|gcc:|error:' 'gcc diagnostics'
            ;;
    esac
}
check_wrappers() {
    tool=$1; ext=$2
    for d in */; do
        d=${d%/}; case "$d" in .*|'') continue ;; esac
        for w in "$d/${d}_${tool}_"*."$ext"; do
            [ -e "$w" ] || continue
            base=${w%.*}
            base=${base##*/}
            log="$d/logs/$base.log"
            require "$log" || continue
            check_tool_signatures "$log" "$tool"
            case "$tool" in
                owc)
                    g="$d/logs/${base}_00.txt"
                    if [ -f "$g" ]; then
                        require "$g"
                        check_tool_signatures "$g" "$tool"
                    fi
                    for e in "$d/logs/${base}_"*.err; do
                        [ -e "$e" ] || continue
                        [ -s "$e" ] || err "empty log: $e"
                        check_tool_signatures "$e" "$tool"
                    done
                    ;;
                msvc)
                    g="$d/logs/${base}_00.txt"
                    if [ -f "$g" ]; then
                        require "$g"
                        check_tool_signatures "$g" "$tool"
                    fi
                    ;;
            esac
        done
    done
}
if [ "$#" -eq 0 ]; then
    set -- owc mingw msvc
fi
for t in "$@"; do
    case "$t" in
        owc) check_wrappers owc bat ;;
        mingw) check_wrappers mingw sh ;;
        msvc) check_wrappers msvc bat ;;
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

# ---- safe sample config (no tokens, no machine paths) --------------------
write_bat "$KIT/z98wall/wall.ini.sample" <<'EOF'
mode=folder
folder=C:\PICS
collection=COLLECT
keep=5
manifest_url=
source=static
api_key=DEMO_KEY
credit=
EOF
echo "ok   - sample config (z98wall)"

write_bat "$KIT/z98res/resident.ini.sample" <<'EOF'
; resident.ini.sample -- z98res tray hub (P5-M4C).
; Copy to resident.ini beside z98res.exe. Relative paths resolve against the
; writable directory (the exe directory when writable).
[resident]
autostart=0
state_dir=C:\Z98
lan_ip=
[drop]
host=
port=8080
inbox=C:\INBOX
outbox=C:\OUTBOX
max_file_mb=32
max_conn=4
[shot]
outdir=C:\OUTBOX
delay=0
cursor=0
; Shared clipboard handoff (z98clip). Disabled by default; set clip_enabled=1
; before starting it from the z98res Share clipboard menu (or directly).
[clip]
clip_enabled=0
clip_ttl=300
host=
port=8081
[menu.0]
label=Refresh wallpaper now
exe=z98wall.exe
args=--once
command_id=108
mode=spawn_wait
timeout_ms=120000
singleton=true
[menu.1]
label=Show drop QR
exe=z98res.exe
args=
command_id=109
mode=in_process
timeout_ms=0
singleton=false
[menu.2]
label=Choose LAN address
exe=z98res.exe
args=
command_id=110
mode=in_process
timeout_ms=0
singleton=false
; Publish CLIs launch detached; the resident never stores their credentials.
; Set args=<file> for a fixed target (the resident does not pick files).
[menu.3]
label=Publish to Internet Archive...
exe=z98arch.exe
args=
command_id=112
mode=spawn_detached
timeout_ms=0
singleton=false
[menu.4]
label=Post to Bluesky...
exe=z98sky.exe
args=
command_id=113
mode=spawn_detached
timeout_ms=0
singleton=false
[menu.5]
label=Upload to YouTube...
exe=z98up.exe
args=
command_id=114
mode=spawn_detached
timeout_ms=0
singleton=false
[menu.6]
label=Open collection
exe=z98res.exe
args=
command_id=115
mode=in_process
timeout_ms=0
singleton=false
EOF
echo "ok   - sample config (z98res)"

# ---- root README ----------------------------------------------------------
write_bat "$KIT/README.txt" <<'EOF'
P5-M4 Win98 / OpenWatcom + MinGW + MSVC source kit
==================================================

Generated by scripts/win32_cross/prepare_p5_m4_kit.sh from the committed v176
seed compiler. This directory is git-ignored. Edit the generator, not these
generated files.

This kit contains Z98-emitted C89 sources, runtime support, the compiler-
generated OWC/MinGW/MSVC scripts in each app directory, and manifest-driven
wrappers for the P5-M4 apps. It is a folder only (no zip). It ships NO prebuilt
EXE. OpenWatcom 1.9 / MSVC 6 / real Win98 hardware remain the operator gate;
this kit makes no compile or runtime success claim.

Apps
----
  z98view   image viewer (PNG/JPEG/GIF/BMP/TGA/PNM)
  z98wall   wallpaper composer/setter + collection/HTTPS fetch + resident task
  z98res    resident tray hub + wall worker launcher + in-process drop QR
  z98drop   foreground LAN upload/download + standalone `--qr` window
  z98arch   Internet Archive image publish (KERNEL32 + WSOCK32)
  z98sky    Bluesky image post (KERNEL32 + WSOCK32)
  z98up     YouTube video upload with OAuth device flow (KERNEL32 + WSOCK32)
  z98clip   clipboard handoff server + QR/BMP (USER32/GDI32/WSOCK32/SHELL32/ADVAPI32)
  qrtool    QR -> BMP export + capacity report (USER32/GDI32)
  z98tls    PQ TLS capability probe (KERNEL32 + WSOCK32 only)
  tls_demo  HTTPS GET/POST with --pq/--aes256 offers (KERNEL32 + WSOCK32 only)
  z98gem    Gemini browser over TLS + TOFU (KERNEL32/USER32/GDI32/WSOCK32)
  z98irc    IRC client over TLS + SASL (KERNEL32/USER32/GDI32/WSOCK32)
  z98print  IPP/CUPS print client (KERNEL32/USER32/GDI32/WSOCK32)
  z98shot   screenshot export + PixelSource (KERNEL32/USER32/GDI32/SHELL32/ADVAPI32)
  z98zip    optional ZIP list/extract (included when Task 17 was built)

Entry points
------------
CHANGE INTO THE APP DIRECTORY FIRST, then run ONLY the renamed wrapper:
  <app>_<toolchain>_<shape>_<crt>.<ext>
Examples:
  cd C:\P5KIT\z98view
  z98view_owc_crt.bat
  z98wall_mingw_nocrt.sh
  z98res_owc_nocrt.bat
  z98drop_mingw_crt.sh
  z98arch_owc_nocrt.bat
  z98sky_mingw_nocrt.sh
  z98up_mingw_crt.sh
  z98clip_owc_nocrt.bat
  qrtool_owc_crt.bat
  z98tls_owc_nocrt.bat
  tls_demo_mingw_nocrt.sh
  z98gem_owc_nocrt.bat
  z98irc_mingw_nocrt.sh
  z98print_owc_crt.bat
  z98shot_owc_nocrt.bat
  z98zip_msvc_crt.bat
The wrappers never use cd /d or %~dp0. They check for c_exit.c in the current
directory; if it is missing, change to the app directory and try again.
The compiler-generated build_target*, build_mingw*, and build_owc* scripts stay
in the same app directory but are NOT entry points. Run the wrapper.

Manifest
--------
manifest.txt is authoritative for every variant: toolchain, CRT/no-CRT, output
name, subsystem, and complete library set. Compiler-generated build scripts are
a lower bound; the wrappers relink from all objects with the manifest libraries.

Variants
--------
Each app has OWC CRT/no-CRT, MinGW CRT/no-CRT, and MSVC CRT/no-CRT console
variants. z98wall, z98res, z98drop, and z98clip link WSOCK32; z98arch, z98sky,
z98up, z98tls, tls_demo, z98gem, z98irc, and z98print link WSOCK32.
z98gem/z98irc/z98print also link USER32 + GDI32 for the std_ui/std_gfx display.
z98shot links USER32 + GDI32 + SHELL32 + ADVAPI32 but not WSOCK32. qrtool links
USER32 + GDI32 but not WSOCK32; z98view links GDI32 but not WSOCK32; z98zip
links neither. Window/DIB apps link GDI32; z98res/z98drop/z98clip/z98shot
also link SHELL32 + ADVAPI32 for shell/registry, clipboard, or capture paths.
See manifest.txt for the exact output/subsystem/libs per variant.

Credentials
-----------
The publish tools store credentials beside the executable through std_state
CRC + rollback. Use `--set-key` (z98arch), `--set-app-password` (z98sky), or
`--set-client` / `--paste-refresh-token` (z98up); `--forget` removes them.
z98irc stores IRC SASL credentials in plaintext at rest through the shared
credential slot; `--set-password`/`--forget` manage it. Gemini TOFU pins
(z98gem) and IPPS pins (z98print) are local plaintext files; TOFU replaces
chain trust only and still verifies CertificateVerify/key possession. A
mismatch is a hard block; live services and hardware remain PENDING.
Never put credentials in wall.ini/resident.ini or a wrapper. Crash backtraces
are redacted before crash.log is written. Bilibili is not supported: no
Bilibili/upos/cookie/WBI code or sample is shipped.

Prerequisites
-------------
  * OpenWatcom 1.9 for OWC wrappers (run C:\WATCOM\OWSETENV.BAT first).
  * MinGW gcc for MinGW wrappers, run from POSIX sh/MSYS/Wine.
  * MSVC 6 cl/link for MSVC wrappers (run VCVARS32.BAT in a fresh window).
  * Keep each app's emitted files together in its own directory.

OWC build commands (MS-DOS Prompt; repeat per app)
--------------------------------------------------
    C:\WATCOM\OWSETENV.BAT
    cd C:\<path>\p5m4_kit\z98view
    z98view_owc_crt.bat
    REM or z98view_owc_nocrt.bat for the no-CRT shape
    REM logs are under logs\ in the same app directory.

MinGW build commands (POSIX sh / MSYS / Wine)
---------------------------------------------
    cd <path>/p5m4_kit/z98view
    sh z98view_mingw_crt.sh
    REM or z98view_mingw_nocrt.sh
    REM log: logs/z98view_mingw_crt.log (stdout+stderr).

MSVC build commands (fresh cmd.exe + VCVARS32.BAT)
--------------------------------------------------
    cd C:\<path>\p5m4_kit\z98view
    z98view_msvc_crt.bat
    REM or z98view_msvc_nocrt.bat
    REM log: logs\z98view_msvc_crt.log. Use an NT/2000+ cmd.exe or CI.

Logs
----
  * Every wrapper writes exactly one logs/<wrapper>.log in the app directory.
  * Compiler-generated transcripts stay under <app>\logs\:
      OWC:  <wrapper>_00.txt plus <wrapper>_<tu>.err
      MSVC: <wrapper>_00.txt
    (MinGW wrappers capture both streams in the wrapper log.)
  * On failure a wrapper prints the exact failing command and the log paths.
  * Logs never mix OWC/MinGW/MSVC diagnostics. check_logs.sh rejects missing
    or empty wrapper logs and cross-toolchain signatures. Run it with no args
    to require all three, or `sh check_logs.sh mingw` after a MinGW pass. A
    Win9x command.com capture is not MinGW or MSVC evidence.

Sample config
-------------
  z98wall\wall.ini.sample      copy to wall.ini
  z98res\resident.ini.sample   copy to resident.ini

resident.ini sample includes [menu.0]-[menu.6]: wallpaper refresh, drop QR,
LAN picker, Internet Archive/Bluesky/YouTube launch entries, and Open
collection. Copy it beside z98res.exe. The collection/ingest directory comes
from wall.ini; the photo-ingest stage budget is 24,000,000 bytes (10M+8M+6M),
not 8 MB. The sample contains no real tokens and no machine-specific paths.
Set the directories, source, and network values for your machine.

Verification boundary
---------------------
Generation proves only the -osw C/H dump, manifest, wrapper text, and layout.
It does not prove that OWC, MinGW, or MSVC compiles or links, nor that any app
runs on Win98. Record exact OWC/MSVC hardware results and first-run smoke on the
P4 machine before claiming success. Live archive.org/bsky.social/YouTube
acceptance, OOB/OAuth consent, and Win98 tray/menu/QR/clipboard behavior are
operator-only PENDING; Wine is evidence only.
EOF

# ---- cookbook.md ----------------------------------------------------------
cat > "$KIT/cookbook.md" <<'EOF'
# P5-M4C/M4D Win9x kit cookbook

This folder is a source kit for a Pentium 4 PC running Windows 98/ME/2000/XP.
It contains Z98-emitted C89 source and build wrappers from seed v176. No EXE is
included.

## 1. Copy the kit

Copy the whole `p5m4_kit` folder to a short path such as `C:\P5M4`.
Keep every app folder and its files together.

## 2. Pick a compiler

- **OpenWatcom 1.9:** run `C:\WATCOM\OWSETENV.BAT` in the same DOS window.
- **MSVC 6:** run `VCVARS32.BAT` in a fresh command window.
- **MinGW:** use MSYS/POSIX shell. Stock Win98 `COMMAND.COM` cannot run `.sh`.

## 3. Build one app

Change into the app folder first, then run one wrapper:

```bat
C:\P5M4\z98view> z98view_owc_nocrt.bat
```

Variants (same pattern for every app, including `z98tls` and `tls_demo`):

- OWC: `z98view_owc_nocrt.bat` or `z98view_owc_crt.bat`
- MSVC: `z98view_msvc_nocrt.bat` or `z98view_msvc_crt.bat`
- MinGW: `sh z98view_mingw_nocrt.sh` or `sh z98view_mingw_crt.sh`

Do **not** run `build_owc_*.bat`, `build_target_*.bat`, or
`build_mingw_*.sh` directly. The wrappers do the compile and relink.

Expected success:

```text
Built: z98view.exe
```

`z98wall`, `z98res`, `z98drop`, and `z98clip` link WSOCK32; `z98arch`,
`z98sky`, `z98up`, `z98tls`, `tls_demo`, `z98gem`, `z98irc`, and `z98print`
link WSOCK32. The three native clients also link USER32 + GDI32.
`z98shot` links USER32 + GDI32 + SHELL32 + ADVAPI32 but not WSOCK32.
`qrtool` links USER32 + GDI32; `z98view` links GDI32. Window/DIB apps link
GDI32; z98res/z98drop/z98clip/z98shot also link SHELL32 + ADVAPI32. Logs are
written under `logs\` in the same app folder. If the wrapper says `c_exit.c`
is missing, you are in the wrong folder.

## 4. Run the apps

### z98view

```bat
z98view.exe C:\PICS\IMAGE.JPG
z98view.exe C:\PICS\IMAGE.JPG --fit
z98view.exe C:\PICS\IMAGE.PNG --save OUT.BMP
```

`--fit` fits the image into the window. `--save` writes a 24-bit BMP.
`--esc-test` is a self-test hook and exits 0 with `z98view: esc-test ok`.
JPEG and PNG read dimensions first and decode scaled (`full`,
`jpeg-scale=1/2|1/4|1/8`, or `png-downscale=WxH`) to the work-area target,
capped at 2,000,000 output pixels; GIF/BMP/TGA/PNM decode full.
Before opening a file it prints `Opening <FORMAT> image...`. Interlaced (Adam7)
PNG is unsupported: it prints `unsupported image feature; convert to a basic
non-interlaced PNG, JPEG, or BMP` and exits. Convert such files outside the app.

### z98wall

Copy `wall.ini.sample` to `wall.ini` first. Create a `COLLECT` folder next to
`z98wall.exe` for collection/fetch mode.

```bat
z98wall.exe --once C:\PICS\IMAGE.JPG
z98wall.exe --folder C:\PICS
z98wall.exe --resident
```

`--once` composes `wall.bmp` and sets it as the wallpaper.
`--folder` scans a folder and sets a supported image.
`--resident` runs one self-test tick; production hosting is z98res, which
spawns no-arg `z98wall.exe --once` at startup and every 6 hours.
JPEG/PNG wallpaper sources also use the scaled decode path and the same
2,000,000-pixel output cap; the compose budget stays 24,000,000 bytes.

The overlay is a top-right calendar for the PC's local date (`GetLocalTime`):
uppercase month/year title, `S M T W T F S` header, 7x6 day grid, and a white
disc on today. Scale is 1x at width <= 800 and 2x above; margin is
`max(8, width/64)`. Optional `credit=` in `wall.ini` adds a right-aligned line
under the calendar (default empty). Interlaced (Adam7) PNG is unsupported; it is
skipped and the previous wallpaper stays. Convert it outside the app; z98wall
does not convert source files.

Expected: `z98wall: wallpaper set`.

### z98res

Copy `resident.ini.sample` to `resident.ini` first. `z98res.exe` is the resident
tray hub: it runs the clock/drop/shot tasks and its own in-process drop
listener. `[menu.0]` spawns no-arg `z98wall.exe --once` with cwd = exe dir and a
120 s bounded wait; `[menu.1]` opens the in-process drop QR window (it never
starts `z98drop`); `[menu.2]` chooses the LAN address and persists `lan_ip=`.
`[menu.3]`-`[menu.5]` launch the Internet Archive, Bluesky, and YouTube CLIs
detached; `[menu.6]` opens the configured ingest collection (from `wall.ini`).
The resident never stores publish credentials; each CLI owns its own store.
Set `args=<file>` in a publish menu section for a fixed target; the resident
does not pick files.

```bat
z98res.exe
z98res.exe --install
z98res.exe --uninstall
z98res.exe --self-test
```

Real Win98 tray/menu, QR scan, Run-key persistence, 6-hour timer, and shutdown
flush are PENDING. Wine/Xvfb is evidence only.

### z98drop

```bat
z98drop.exe
z98drop.exe --qr
```

`z98drop.exe` is the foreground LAN upload/download harness on port 8080
(default). `--qr` opens a real resident window for the token URL; a URL longer
than 134 bytes or a failed window open logs the reason and writes
`z98drop-qr.bmp`. Real Win98 networking and throughput are PENDING.

### z98arch — Internet Archive publish

Folder: `C:\P5KIT\z98arch`.

```bat
z98arch.exe C:\PICS\IMAGE.JPG
z98arch.exe --set-key <access>:<secret>
z98arch.exe --forget
```

One image is streamed to `https://s3.us.archive.org/<identifier>/<filename>`
with IA LOW auth and a deterministic network identifier. `--set-key` stores the
pair in `z98arch.cred` beside the executable (CRC + rollback); `--forget`
removes it. The key is never printed or logged, and crash backtraces are
redacted. Files at/above 4 GiB and non-images are rejected before any PUT.
Live archive.org acceptance is **PENDING**.

### z98sky — Bluesky post

Folder: `C:\P5KIT\z98sky`.

```bat
z98sky.exe C:\PICS\IMAGE.JPG
z98sky.exe --set-app-password <handle>:<password>
z98sky.exe --forget
```

The image is fitted to 1000 px and posted through the AT Protocol XRPC API as
a fixed-Huffman PNG blob (text-only fallback if it cannot fit the 1 MB blob
cap). The app password lives in `z98sky.cred` (CRC + rollback); JWTs and the
password are never printed or logged, and crash backtraces are redacted. The
post URL is printed and rendered as a BMP. Live bsky.social acceptance is
**PENDING**.

### z98up — YouTube upload

Folder: `C:\P5KIT\z98up`.

```bat
z98up.exe --youtube C:\PICS\VIDEO.MP4
z98up.exe --set-client <id>:<secret>
z98up.exe --paste-refresh-token <token>
z98up.exe --forget
```

Uses the BYO OAuth client device flow with a 256 KiB resumable upload chunk and
persisted session state for restart. The client pair, refresh token, and
session live beside the executable; tokens are never printed or logged, and
crash backtraces are redacted. Live YouTube acceptance and OAuth consent are
**PENDING**.

### z98clip — clipboard handoff (P11)

Folder: `C:\P5KIT\z98clip`. z98clip is default off; set `clip_enabled=1` in the
`[clip]` section of `resident.ini` and start it from the z98res `Share
clipboard` menu (or run it directly). It serves `GET /clip?t=TOKEN` (textarea)
and `POST /clip?t=TOKEN` (set the clipboard), prints a QR/BMP for the URL, and
expires after `clip_ttl` (default 300 s, max 3600 s). Only the shared ANSI
filter is used; the 32 KiB cap holds. Real Win98 clipboard/QR behavior is
**PENDING**.

### P15 photo ingest

Copy an image into `COLLECT\INBOX` beside the running z98res. z98res polls every
5 s, claims one file through `INBOX\WORK`, and spawns
`z98wall.exe --ingest` (detached, quoted path). z98wall accepts
PNG/JPEG/GIF/BMP/TGA/PNM, moves the original into `COLLECT` as `IMGnnn.EXT`,
appends `MANIFEST.INI`, and sets the wallpaper. Duplicates, WebP, and
over-budget files go to `INBOX\REJECT`. The image stage budget is
**24,000,000 bytes (10M+8M+6M), not 8 MB**. Real hardware and wall-clock 5 s
timing on 9x are **PENDING**.

### qrtool

```bat
qrtool.exe <payload> OUT.BMP
qrtool.exe <payload> --show
qrtool.exe --capacity
```

The headless BMP path never imports std_gfx; `--show` is the Windows 80x40 cell
window and is bounded by `showFits` (larger matrices print
`QR too large for preview; use --bmp`). Payloads above 134 bytes are rejected
before any file is opened.

### z98gem — Gemini browser

Folder: `C:\P5KIT\z98gem`.

```bat
z98gem.exe gemini://HOST/
```

TLS + TOFU, first-contact and mismatch modals, pin state `new`/`pinned`/
`CHANGED`, text/gemini rendering, link navigation, back/forward, bookmarks,
and save body. `known_hosts.ini` is plaintext local pin state; a mismatch is
a hard block. Live capsules remain **PENDING**.

### z98irc — IRC client

Folder: `C:\P5KIT\z98irc`.

```bat
z98irc.exe --set-password <user:password>
z98irc.exe --profile profile.ini
z98irc.exe --forget
```

TLS 1.3-only transport with CAP/SASL PLAIN, 2000-line scrollback ring,
completion/history/flood bucket, reconnect/backoff, and overlong-line discard.
IRC credentials are stored in plaintext at rest through the shared credential
slot; crash text is redacted. No DCC. Live Libera/hardware results are
**PENDING**.

### z98print — IPP/CUPS print client

Folder: `C:\P5KIT\z98print`.

```bat
z98print.exe --list ipp://CUPS/
z98print.exe --printer ipp://CUPS/printers/NAME --file PAGE.TXT
z98print.exe --printer ipps://CUPS/printers/NAME --file PHOTO.PNG
```

Discovers printers, validates and prints text (Level 2 PostScript) and images
(PNG/JPEG/PWG negotiation). `ipp://` is plain HTTP on 631; `ipps://` uses TOFU
TLS with per-`(host, port)` fingerprint pins. Pins are plaintext at rest; a
mismatch is a hard block. No screen capture or resident spooler. Live CUPS and
hardware results are **PENDING**.

### z98shot — screenshot export

Folder: `C:\P5KIT\z98shot`.

```bat
z98shot.exe --out C:\OUTBOX --delay 0 --cursor
z98shot.exe --out C:\OUTBOX --pnm SAMPLE.PPM
```

Writes a 24-bit BMP through the shared PixelSource (GDI screen or headless
PNM). `z98print` never captures. Pixel content on real hardware is **PENDING**.

### Credentials and removed platform

All publish credentials are stored beside the executable through std_state CRC
+ rollback and never written to `wall.ini`/`resident.ini` or a wrapper. `z98irc`
stores IRC SASL credentials in plaintext at rest (`--set-password`/`--forget`);
Gemini TOFU pins (`z98gem`) and IPPS pins (`z98print`) are local plaintext files.
TOFU replaces chain trust only and still verifies CertificateVerify/key
possession; a mismatch is a hard block. Crash backtraces are redacted before
`crash.log` is written. Do not commit credentials, pins, logs, or crash state.
Live IRC/Gemini/CUPS services and hardware remain **PENDING**.

Bilibili is **not supported**. No Bilibili, upos, cookie jar (`std_cookies`),
WBI, `bili_jct`, `SESSDATA`, `qrcode_key`, or `X-Upos-Auth` code or sample is
shipped.

### z98zip

```bat
z98zip.exe list ARCHIVE.ZIP
z98zip.exe extract ARCHIVE.ZIP OUTDIR
```

`extract` rejects path traversal, absolute/drive paths, and CRC mismatch.

### z98tls — PQ TLS capability probe

Folder: `C:\P5KIT\z98tls`. Copy `tests\fixtures\ca_store.bin` next to
`z98tls.exe` (8.3-safe name recommended, e.g. `CA_STORE.BIN`).

```bat
cd C:\P5KIT\z98tls
z98tls_owc_nocrt.bat
z98tls.exe --probe example.com --store CA_STORE.BIN --clock <unix>
z98tls.exe --probe example.com --store CA_STORE.BIN --json
```

`--probe` runs one handshake with `offer_pq=true`. Expected key=value lines:
`version=`, `group=`, `cert_sig=`, `fallback=`. `group=classical` with
`fallback=true` means the PQ offer fell back to a classical group;
`group=x25519mlkem768`/`secp256r1mlkem768` means a hybrid was selected. `--json`
prints the same facts as one fixed JSON line. The recorded fixtures under
`tests\fixtures\` are test-only replay inputs (`--replay --seed 305419896`),
never live captures. Real Win98 PQ results are **PENDING**; Wine is evidence
only.

### tls_demo — HTTPS GET/POST with PQ/AES-256 offers

Folder: `C:\P5KIT\tls_demo`. Copy `ca_store.bin` next to `tls_demo.exe`.

```bat
cd C:\P5KIT\tls_demo
tls_demo_owc_nocrt.bat
tls_demo.exe https://example.com/ ca_store.bin
tls_demo.exe --pq https://example.com/ ca_store.bin
tls_demo.exe --aes256 https://example.com/ ca_store.bin
tls_demo.exe --pq --aes256 https://example.com/ ca_store.bin
```

Default behavior is unchanged (no extra offers). `--pq` enables the RFC 10024
hybrid groups/signatures; `--aes256` also offers `TLS_AES_256_GCM_SHA384`; both
default off and may be combined. After the `tls_demo ok ...` resource line the
app prints `tls_group=` (`x25519mlkem768`, `secp256r1mlkem768`, or `classical`)
and `tls_fallback=` (`true` only when `--pq` fell back to a classical group).
No secrets are printed. Real Win98 networking/TLS results are **PENDING**.

## 5. Limits

- Decode cap: 2,000,000 pixels; encoded source cap: 10,000,000 bytes.
- Live image-pipeline budget: 24,000,000 bytes.
- Photo-ingest stage budget: 24,000,000 bytes (10M+8M+6M), **not 8 MB**.
- Larger inputs print `image too large`.
- Extreme-aspect fit or near-cap 4:4:4 JPEG can return `out of memory`;
  the previous wallpaper remains because `setWallpaper` is not called.

## 6. Logs and troubleshooting

- Every wrapper writes `logs\<wrapper>.log` in its app folder.
- OWC/MSVC compiler transcripts also stay under `logs\`.
- `sh check_logs.sh mingw` checks MinGW wrapper logs.
- On failure read the log; do not edit the emitted `.c`/`.h` files.
- Real Win98/OWC/MSVC hardware results remain the operator gate.
EOF
echo "ok   - cookbook.md"

# ---- per-app README -------------------------------------------------------
app_desc() {
    case "$1" in
        z98view) echo "image viewer (USER32/GDI32/SHELL32/ADVAPI32)" ;;
        z98wall) echo "wallpaper composer/setter + fetch/resident (USER32/GDI32/SHELL32/ADVAPI32/WSOCK32)" ;;
        z98res) echo "resident tray hub + wall worker + drop QR (USER32/GDI32/SHELL32/ADVAPI32/WSOCK32)" ;;
        z98drop) echo "foreground LAN upload/download + --qr (USER32/GDI32/SHELL32/ADVAPI32/WSOCK32)" ;;
        z98arch) echo "Internet Archive image publish (KERNEL32/WSOCK32)" ;;
        z98sky) echo "Bluesky image post (KERNEL32/WSOCK32)" ;;
        z98up) echo "YouTube OAuth upload (KERNEL32/WSOCK32)" ;;
        z98clip) echo "clipboard handoff server + QR/BMP (USER32/GDI32/SHELL32/ADVAPI32/WSOCK32)" ;;
        qrtool) echo "QR BMP export + capacity report (USER32/GDI32)" ;;
        z98tls) echo "PQ TLS capability probe (KERNEL32/WSOCK32)" ;;
        tls_demo) echo "HTTPS GET/POST with --pq/--aes256 offers (KERNEL32/WSOCK32)" ;;
        z98gem) echo "Gemini browser over TLS + TOFU (KERNEL32/USER32/GDI32/WSOCK32)" ;;
        z98irc) echo "IRC client over TLS + SASL (KERNEL32/USER32/GDI32/WSOCK32)" ;;
        z98print) echo "IPP/CUPS print client (KERNEL32/USER32/GDI32/WSOCK32)" ;;
        z98shot) echo "screenshot export + PixelSource (KERNEL32/USER32/GDI32/SHELL32/ADVAPI32)" ;;
        z98zip) echo "optional ZIP list/extract (KERNEL32)" ;;
        *) echo "$1" ;;
    esac
}

while IFS='|' read -r app entry config_sample; do
    [ -n "$app" ] || continue
    {
        echo "$app - Win98/OWC/MinGW/MSVC source kit"
        echo "========================================="
        echo "Generated from $entry with the committed v176 seed compiler (-osw)."
        echo "Source only; no EXE and no zip are shipped."
        echo
        echo "Description: $(app_desc "$app")"
        echo
        echo "Entry points (from manifest.txt)"
        echo "--------------------------------"
        while IFS='|' read -r vapp toolchain crt shape output subsystem libs wrapper; do
            [ "$vapp" = "$app" ] || continue
            echo "  $toolchain $crt $shape -> $output (subsystem $subsystem)"
            echo "    wrapper: $wrapper"
            echo "    log:     logs/${wrapper%.*}.log"
            echo "    libs:    $libs"
        done < "$VARIANT_LIST"
        echo
        echo "Change to this app directory first. The wrapper checks for c_exit.c"
        echo "in the current directory and never uses cd /d or %~dp0."
        echo
        echo "Compiler-generated build_target*, build_mingw*, and build_owc*"
        echo "scripts stay in this same app directory. Run the wrappers above, not"
        echo "those. Compiler transcripts stay under logs/ as"
        echo "<wrapper>_00.txt plus <wrapper>_<tu>.err (OWC/MSVC)."
        echo
        echo "Logs"
        echo "----"
        echo "  Wrapper log: logs/<wrapper>.log (one per wrapper)."
        echo "  Compiler logs: logs/<wrapper>_00.txt + logs/<wrapper>_<tu>.err."
        echo "  OWC, MinGW, and MSVC diagnostics are never mixed."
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
    [ -f "$d/c_exit.c" ] || fail "$app missing c_exit.c"
    [ -n "$(find "$d" -maxdepth 1 -name '*.c' -print 2>/dev/null)" ] \
        || fail "$app has no emitted .c"
    [ -n "$(find "$d" -maxdepth 1 -name '*.h' -print 2>/dev/null)" ] \
        || fail "$app has no emitted .h"
    [ -f "$d/zig_runtime.c" ] || fail "$app missing zig_runtime.c"
    [ -f "$d/zig_pal.c" ] || fail "$app missing zig_pal.c"
    [ -f "$d/zig_nocrt.c" ] || fail "$app missing zig_nocrt.c"
    for s in build_owc_crt.bat build_owc_nocrt.bat build_mingw_crt.bat \
             build_mingw_nocrt.bat build_target_crt.bat build_target_nocrt.bat; do
        [ -f "$d/$s" ] || fail "$app missing app-root $s"
    done
    [ -z "$(find "$d" -type d -name generated -print 2>/dev/null)" ] \
        || fail "$app has a generated/ directory"
    [ -z "$(find "$d" -type f \( -name '*.obj' -o -name '*.o' \
            -o -name '*.lnk' -o -name '*.rsp' -o -name '*.exe' \
            -o -iname '*.err' -o -iname '*.log' \) -print 2>/dev/null)" ] \
        || fail "$app contains build artifacts (obj/lnk/rsp/exe/err/log)"
    [ -z "$(find "$d" -maxdepth 1 -name '.zig1_*.tmp' -print 2>/dev/null)" ] \
        || fail "$app left .zig1_*.tmp files"
    [ ! -f "$d/emit.log" ] || fail "$app left emit.log"
done < "$APP_LIST"

variant_check() {
    app="$1"; toolchain="$2"; crt="$3"; shape="$4"; output="$5"
    subsystem="$6"; libs="$7"; wrapper="$8"
    f="$KIT/$app/$wrapper"
    base="${wrapper%.*}"
    [ -f "$f" ] || fail "$app missing wrapper $wrapper"
    if grep -F -e 'cd /d' "$f" >/dev/null; then
        fail "$app $wrapper still uses cd /d"
    fi
    if grep -F -e '%~dp0' "$f" >/dev/null; then
        fail "$app $wrapper still uses %~dp0"
    fi
    case "$app" in
        z98wall|z98res|z98drop|z98clip)
            case "$libs" in
                *wsock32*|*WSOCK32*) ;;
                *) fail "$app $wrapper missing wsock32" ;;
            esac
            case "$libs" in
                *gdi32*|*GDI32*) ;;
                *) fail "$app $wrapper missing gdi32" ;;
            esac
            ;;
        z98arch|z98sky|z98up)
            case "$libs" in
                *wsock32*|*WSOCK32*) ;;
                *) fail "$app $wrapper missing wsock32" ;;
            esac
            case "$libs" in
                *gdi32*|*GDI32*) fail "$app $wrapper must not link gdi32" ;;
            esac
            case "$libs" in
                *user32*|*USER32*) fail "$app $wrapper must not link user32" ;;
            esac
            ;;
        z98gem|z98irc|z98print)
            case "$libs" in
                *wsock32*|*WSOCK32*) ;;
                *) fail "$app $wrapper missing wsock32" ;;
            esac
            case "$libs" in
                *gdi32*|*GDI32*) ;;
                *) fail "$app $wrapper missing gdi32" ;;
            esac
            case "$libs" in
                *user32*|*USER32*) ;;
                *) fail "$app $wrapper missing user32" ;;
            esac
            ;;
        z98shot)
            case "$libs" in
                *wsock32*|*WSOCK32*) fail "$app $wrapper must not link wsock32" ;;
            esac
            case "$libs" in
                *gdi32*|*GDI32*) ;;
                *) fail "$app $wrapper missing gdi32" ;;
            esac
            case "$libs" in
                *user32*|*USER32*) ;;
                *) fail "$app $wrapper missing user32" ;;
            esac
            ;;
        z98view|qrtool)
            case "$libs" in
                *wsock32*|*WSOCK32*) fail "$app $wrapper must not link wsock32" ;;
            esac
            case "$libs" in
                *gdi32*|*GDI32*) ;;
                *) fail "$app $wrapper missing gdi32" ;;
            esac
            case "$libs" in
                *user32*|*USER32*) ;;
                *) fail "$app $wrapper missing user32" ;;
            esac
            ;;
        z98tls|tls_demo)
            case "$libs" in
                *wsock32*|*WSOCK32*) ;;
                *) fail "$app $wrapper missing wsock32" ;;
            esac
            case "$libs" in
                *gdi32*|*GDI32*) fail "$app $wrapper must not link gdi32" ;;
            esac
            case "$libs" in
                *user32*|*USER32*) fail "$app $wrapper must not link user32" ;;
            esac
            ;;
        z98zip)
            case "$libs" in
                *wsock32*|*WSOCK32*) fail "$app $wrapper must not link wsock32" ;;
            esac
            ;;
    esac
    case "$toolchain" in
        owc)
            grep -F -e "set OUT=$output" "$f" >/dev/null \
                || fail "$app $wrapper output"
            grep -F -e "set LOG=logs\\$base.log" "$f" >/dev/null \
                || fail "$app $wrapper log name"
            grep -F -e "if not exist c_exit.c goto p5_noappdir" "$f" >/dev/null \
                || fail "$app $wrapper app-directory guard"
            grep -F -e "call build_owc_${crt}.bat" "$f" >/dev/null \
                || fail "$app $wrapper app-root compile path"
            grep -F -e "system nt" "$f" >/dev/null \
                || fail "$app $wrapper console subsystem"
            if grep -F -e "system nt_win" "$f" >/dev/null; then
                fail "$app $wrapper console wrapper is windowed"
            fi
            grep -F -e "library $libs" "$f" >/dev/null \
                || fail "$app $wrapper libs"
            grep -F -e "echo name $output" "$f" >/dev/null \
                || fail "$app $wrapper literal link name"
            if [ "$crt" = nocrt ]; then
                case ",$libs," in
                    *,clib3r,*) fail "$app $wrapper no-CRT libs still contain clib3r" ;;
                esac
                grep -F -e "option nodefaultlibs" "$f" >/dev/null \
                    || fail "$app $wrapper no-CRT missing nodefaultlibs"
                grep -F -e "option start=_mainCRTStartup" "$f" >/dev/null \
                    || fail "$app $wrapper no-CRT missing decorated entry"
            fi
            ;;
        mingw)
            grep -F -e '[ ! -f c_exit.c ]' "$f" >/dev/null \
                || fail "$app $wrapper app-directory guard"
            if grep -F -e 'cd "$(dirname "$0")"' "$f" >/dev/null; then
                fail "$app $wrapper still cd's to its own directory"
            fi
            grep -F -e "OUT=$output" "$f" >/dev/null \
                || fail "$app $wrapper output"
            grep -F -e "LOG=logs/$base.log" "$f" >/dev/null \
                || fail "$app $wrapper log name"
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
            grep -F -e "set LOG=logs\\$base.log" "$f" >/dev/null \
                || fail "$app $wrapper log name"
            grep -F -e "if not exist c_exit.c goto p5_noappdir" "$f" >/dev/null \
                || fail "$app $wrapper app-directory guard"
            grep -F -e "call build_target_${crt}.bat" "$f" >/dev/null \
                || fail "$app $wrapper app-root compile path"
            grep -F -e "/subsystem:$subsystem,4.0" "$f" >/dev/null \
                || fail "$app $wrapper subsystem"
            grep -F -e "set LIBS=$libs" "$f" >/dev/null \
                || fail "$app $wrapper libs"
            grep -F -e 'if "%LINK_EXE%"=="" set LINK_EXE=link' "$f" >/dev/null \
                || fail "$app $wrapper missing LINK_EXE fallback"
            grep -F -e '%LINK_EXE% @p5_msvc.rsp' "$f" >/dev/null \
                || fail "$app $wrapper missing LINK_EXE relink"
            grep -F -e "/out:$output" "$f" >/dev/null \
                || fail "$app $wrapper literal MSVC output"
            if [ "$crt" = nocrt ]; then
                grep -F -e "/NODEFAULTLIB" "$f" >/dev/null \
                    || fail "$app $wrapper missing /NODEFAULTLIB"
                grep -F -e "/entry:_mainCRTStartup@0" "$f" >/dev/null \
                    || fail "$app $wrapper missing decorated no-CRT entry"
            else
                if grep -F -e "/entry:" "$f" >/dev/null; then
                    fail "$app $wrapper console CRT has an explicit entry"
                fi
            fi
            if grep -F -e "set LIBS=" "$f" | grep -F -e "libcmt" >/dev/null; then
                fail "$app $wrapper links libcmt"
            fi
            ;;
    esac
    printf '  ok   %-6s %-5s %-5s %-7s -> %s\n' \
        "$app" "$toolchain" "$crt" "$shape" "$output"
}

while IFS='|' read -r app toolchain crt shape output subsystem libs wrapper; do
    [ -n "$app" ] || continue
    variant_check "$app" "$toolchain" "$crt" "$shape" "$output" \
        "$subsystem" "$libs" "$wrapper"
done < "$VARIANT_LIST"

[ -f "$KIT/manifest.txt" ] || fail "manifest.txt missing"
[ -f "$KIT/check_logs.sh" ] || fail "check_logs.sh missing"
[ -f "$KIT/z98wall/wall.ini.sample" ] || fail "missing wall.ini.sample"
[ -f "$KIT/z98res/resident.ini.sample" ] || fail "missing resident.ini.sample"
[ -f "$KIT/tls_demo/ca_store.bin" ] || fail "missing tls_demo/ca_store.bin"
for f in ca_store.bin server_classical.bin server_pq.bin; do
    [ -f "$KIT/z98tls/tests/fixtures/$f" ] \
        || fail "missing z98tls tests/fixtures/$f"
done
[ -z "$(find "$KIT" -type d -name generated -print 2>/dev/null)" ] \
    || fail "kit still contains a generated/ directory"
[ -z "$(find "$KIT" -type f \( -name '*.obj' -o -name '*.o' \
        -o -name '*.lnk' -o -name '*.rsp' -o -name '*.exe' \
        -o -iname '*.err' -o -iname '*.log' \) -print 2>/dev/null)" ] \
    || fail "kit contains build artifacts (obj/lnk/rsp/exe/err/log)"
[ -z "$(find "$KIT" -iname '*.zip' -print 2>/dev/null)" ] \
    || fail "kit contains a zip"
if [ "$LIN_BIN" = "$ROOT/lin_bin" ]; then
    [ -z "$(find "$LIN_BIN" -maxdepth 1 -iname '*.zip' -print 2>/dev/null)" ] \
        || fail "lin_bin contains a zip"
fi
echo "ok   - $APP_COUNT apps, $VARIANT_COUNT manifest variants, samples, READMEs, manifest, check_logs"

rm -f "$APP_LIST" "$VARIANT_LIST"

echo "P5_M4_KIT OK"
echo "  $KIT"
echo "  manifest variants: $VARIANT_COUNT"
