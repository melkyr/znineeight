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
# The prebuilt tree is no-CRT MinGW PE32 built with the seed v184
# (rotated shared CPU stdlib) fixed-point compiler (md5
# f6f7fc8adecc6c38802e2acfa04000aa, -ffast).
# The source tree contains the M4/M5 apps plus z98time, so OWC/MinGW/MSVC
# wrappers are available. No EXE/OBJ/log is placed in the source tree.
#
# Env:
#   ZIG  required seed v184 (rotated shared CPU stdlib) compiler path
#        (no default; set ZIG=/path/to/zig1_5_clean)
#   KIT  output directory (default <repo>/lin_bin/p5_all_kit)
#   KIT_SEED_LABEL  seed label for generated docs (default v184)
#   KIT_SEED_DESC   seed description for generated docs (default seed <label> rotated shared CPU stdlib)
#
# Run from anywhere. Exit non-zero on generation or build failure.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ZIG="${ZIG:-}"
KIT="${KIT:-$ROOT/lin_bin/p5_all_kit}"
KIT_SEED_LABEL="${KIT_SEED_LABEL:-v184}"
KIT_SEED_DESC="${KIT_SEED_DESC:-seed $KIT_SEED_LABEL (rotated shared CPU stdlib)}"
BUILD="$KIT/.build"
SRC="$KIT/src"
PRE="$KIT/prebuilt"

fail() {
    echo "P5_ALL_KIT FAIL: $1"
    exit 1
}

if [ -z "$ZIG" ]; then
    echo "usage: ZIG=/path/to/seed-built/zig1_5_clean [KIT=<dir>] sh scripts/win32_cross/prepare_p5_all_kit.sh" >&2
    fail "ZIG is required (no default compiler path)"
fi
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
z98dav|P5M5|examples/z98/z98dav/main.zig|-lkernel32 -lwsock32 -luser32 -lgdi32
z98feed|P5M5|examples/z98/z98feed/main.zig|-lkernel32 -lwsock32 -luser32 -lgdi32 -lshell32 -ladvapi32
z98epub|P5M5|examples/z98/z98epub/main.zig|-lkernel32 -luser32 -lgdi32 -lshell32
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

# ---- inlined M4/M2 source-kit generation (seed v184 fixed-point canonical) --
write_bat() {
    while IFS= read -r line; do
        printf '%s\r\n' "$line"
    done > "$1"
}

HAVE_ZIP=0
[ -f "$ROOT/examples/z98/z98zip/main.zig" ] && HAVE_ZIP=1
HAVE_SHOT=0
[ -f "$ROOT/examples/z98/z98shot/main.zig" ] && HAVE_SHOT=1

m4_app_manifest() {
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
z98dav|examples/z98/z98dav/main.zig|
z98feed|examples/z98/z98feed/main.zig|
z98epub|examples/z98/z98epub/main.zig|
EOF
    if [ "$HAVE_ZIP" = 1 ]; then
        echo 'z98zip|examples/z98/z98zip/main.zig|'
    fi
    if [ "$HAVE_SHOT" = 1 ]; then
        echo 'z98shot|examples/z98/z98shot/main.zig|'
    fi
    return 0
}

m4_variant_manifest() {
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
z98dav|owc|crt|console|z98dav.exe|nt|kernel32,wsock32,user32,gdi32|z98dav_owc_crt.bat
z98dav|owc|nocrt|console|z98dav.exe|nt|kernel32,wsock32,user32,gdi32|z98dav_owc_nocrt.bat
z98dav|mingw|crt|console|z98dav.exe|console|-lkernel32 -lwsock32 -luser32 -lgdi32|z98dav_mingw_crt.sh
z98dav|mingw|nocrt|console|z98dav.exe|console|-lgcc -lkernel32 -lwsock32 -luser32 -lgdi32|z98dav_mingw_nocrt.sh
z98dav|msvc|crt|console|z98dav.exe|console|kernel32.lib wsock32.lib user32.lib gdi32.lib|z98dav_msvc_crt.bat
z98dav|msvc|nocrt|console|z98dav.exe|console|kernel32.lib wsock32.lib user32.lib gdi32.lib|z98dav_msvc_nocrt.bat
z98feed|owc|crt|console|z98feed.exe|nt|kernel32,wsock32,user32,gdi32,shell32,advapi32|z98feed_owc_crt.bat
z98feed|owc|nocrt|console|z98feed.exe|nt|kernel32,wsock32,user32,gdi32,shell32,advapi32|z98feed_owc_nocrt.bat
z98feed|mingw|crt|console|z98feed.exe|console|-lkernel32 -lwsock32 -luser32 -lgdi32 -lshell32 -ladvapi32|z98feed_mingw_crt.sh
z98feed|mingw|nocrt|console|z98feed.exe|console|-lgcc -lkernel32 -lwsock32 -luser32 -lgdi32 -lshell32 -ladvapi32|z98feed_mingw_nocrt.sh
z98feed|msvc|crt|console|z98feed.exe|console|kernel32.lib wsock32.lib user32.lib gdi32.lib shell32.lib advapi32.lib|z98feed_msvc_crt.bat
z98feed|msvc|nocrt|console|z98feed.exe|console|kernel32.lib wsock32.lib user32.lib gdi32.lib shell32.lib advapi32.lib|z98feed_msvc_nocrt.bat
z98epub|owc|crt|console|z98epub.exe|nt|kernel32,user32,gdi32,shell32|z98epub_owc_crt.bat
z98epub|owc|nocrt|console|z98epub.exe|nt|kernel32,user32,gdi32,shell32|z98epub_owc_nocrt.bat
z98epub|mingw|crt|console|z98epub.exe|console|-lkernel32 -luser32 -lgdi32 -lshell32|z98epub_mingw_crt.sh
z98epub|mingw|nocrt|console|z98epub.exe|console|-lgcc -lkernel32 -luser32 -lgdi32 -lshell32|z98epub_mingw_nocrt.sh
z98epub|msvc|crt|console|z98epub.exe|console|kernel32.lib user32.lib gdi32.lib shell32.lib|z98epub_msvc_crt.bat
z98epub|msvc|nocrt|console|z98epub.exe|console|kernel32.lib user32.lib gdi32.lib shell32.lib|z98epub_msvc_nocrt.bat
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

m4_find_entry() {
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
        z98dav) echo "examples/z98/z98dav/main.zig" ;;
        z98feed) echo "examples/z98/z98feed/main.zig" ;;
        z98epub) echo "examples/z98/z98epub/main.zig" ;;
        *) fail "unknown app in M4 manifest: $1" ;;
    esac
}

m4_find_config() {
    case "$1" in
        z98wall) echo "wall.ini.sample" ;;
        z98res) echo "resident.ini.sample" ;;
        z98view|z98drop|z98arch|z98sky|z98up|z98clip|qrtool|z98zip|z98tls|tls_demo) echo "" ;;
        z98gem|z98irc|z98print|z98shot|z98dav|z98feed|z98epub) echo "" ;;
        *) fail "unknown app in M4 manifest: $1" ;;
    esac
}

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
    write_bat "$SRC/$app/$wrapper" <<EOF
@echo off
REM $wrapper - $app P5 kit wrapper (OpenWatcom 1.9, $crt_note, console).
REM Generated by scripts/win32_cross/prepare_p5_all_kit.sh from manifest.txt.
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
    cat > "$SRC/$app/$wrapper" <<EOF
#!/bin/sh
# $wrapper - $app P5 kit wrapper (MinGW, $crt_note, console).
# Generated by scripts/win32_cross/prepare_p5_all_kit.sh from manifest.txt.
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
    chmod +x "$SRC/$app/$wrapper"
}

write_msvc() {
    app="$1"; crt="$2"; output="$3"; subsystem="$4"; libs="$5"; wrapper="$6"
    compile="build_target_${crt}.bat"
    base="${wrapper%.*}"
    log="logs\\${base}.log"
    genlog="logs\\${base}_00.txt"
    if [ "$crt" = nocrt ]; then
        crt_note="no-CRT"
        linkopts="/NODEFAULTLIB /entry:_mainCRTStartup@0 "
    else
        crt_note="CRT"
        linkopts=""
    fi
    write_bat "$SRC/$app/$wrapper" <<EOF
@echo off
REM $wrapper - $app P5 kit wrapper (MSVC cl, $crt_note, console).
REM Generated by scripts/win32_cross/prepare_p5_all_kit.sh from manifest.txt.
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

write_z98time_owc() {
    crt="$1"; output="$2"; libs="$3"; wrapper="$4"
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
    write_bat "$SRC/z98time/$wrapper" <<EOF
@echo off
cd /d "%~dp0"
REM $wrapper - z98time P5 kit wrapper (OpenWatcom 1.9, $crt_note, console).
REM Generated by scripts/win32_cross/prepare_p5_all_kit.sh from manifest.txt.
REM PREREQ: run C:\\WATCOM\\OWSETENV.BAT in this window first.
REM Entry point: run this wrapper from the z98time directory (it also cd's here).
REM Compiler script: $compile (same app directory). Final link: system nt.
REM Manifest libs: $libs
REM Wrapper log: $log
REM Compiler log: $genlog plus logs\\${base}_<tu>.err.
set OUT=$output
set LOG=$log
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
echo === $wrapper (z98time, OpenWatcom 1.9, $crt_note, console) === > "%LOG%"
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
:p5_noout
echo BUILD FAILED: output name is empty
goto p5_done
:p5_done
EOF
}

write_z98time_mingw() {
    crt="$1"; output="$2"; libs="$3"; wrapper="$4"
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
    cat > "$SRC/z98time/$wrapper" <<EOF
#!/bin/sh
# $wrapper - z98time P5 kit wrapper (MinGW, $crt_note, console).
# Generated by scripts/win32_cross/prepare_p5_all_kit.sh from manifest.txt.
# Frozen warning line: -std=c89 -O2 -pedantic -Wall -Wno-long-long only.
# Deliberately does NOT inherit -Wno-pointer-sign or
# -Wno-implicit-function-declaration from build_target.sh.
# Compiler-generated scripts stay in this app directory; this wrapper uses the
# frozen compile/link line directly. Run from the app directory or the kit root.
# Run with a POSIX sh/MSYS/Wine harness; Win9x command.com is not MinGW evidence.
set -u
cd "\$(dirname "\$0")" || exit 1
OUT=$output
LOG=$log
mkdir -p logs
rm -f "\$LOG" *.o "\$OUT"
exec 3>&1
exec >"\$LOG" 2>&1
echo "=== $wrapper (z98time) ==="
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
    chmod +x "$SRC/z98time/$wrapper"
}

write_z98time_msvc() {
    crt="$1"; output="$2"; libs="$3"; wrapper="$4"
    compile="build_target_${crt}.bat"
    base="${wrapper%.*}"
    log="logs\\${base}.log"
    genlog="logs\\${base}_00.txt"
    if [ "$crt" = nocrt ]; then
        crt_note="no-CRT"
        linkopts="/NODEFAULTLIB /entry:_mainCRTStartup@0 "
    else
        crt_note="CRT"
        linkopts=""
    fi
    write_bat "$SRC/z98time/$wrapper" <<EOF
@echo off
cd /d "%~dp0"
REM $wrapper - z98time P5 kit wrapper (MSVC cl, $crt_note, console).
REM Generated by scripts/win32_cross/prepare_p5_all_kit.sh from manifest.txt.
REM PREREQ: fresh window + VCVARS32.BAT first; not with the Watcom env.
REM Entry point: run this wrapper from the z98time directory (it also cd's here).
REM Compiler script: $compile (same app directory). Final link: manifest .libs.
REM Manifest libs: $libs
REM Wrapper log: $log. Compiler log: $genlog (never mixed with OWC/MinGW).
REM no-CRT variants: no default libs + decorated Z98 entry; no libcmt.
REM Use an NT/2000+ cmd.exe or MSVC CI for stderr capture;
REM a Win9x command.com capture is not MSVC evidence.
set OUT=$output
set LIBS=$libs
set LOG=$log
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
echo === $wrapper (z98time, MSVC cl, $crt_note, console) === > "%LOG%"
echo Compiling with $compile... >> "%LOG%"
call $compile >> "%LOG%" 2>&1
if exist 00.txt copy 00.txt "${genlog}" >nul
if exist 00.txt del 00.txt
if exist "${genlog}" type "${genlog}" >> "%LOG%"
if not exist c_exit.obj goto p5_nocompile
if "%LINK_EXE%"=="" set LINK_EXE=link
if exist %OUT% del %OUT%
if exist prog.exe del prog.exe
echo Linking console ${output} (/SUBSYSTEM:CONSOLE)... >> "%LOG%"
if exist p5_msvc.rsp del p5_msvc.rsp
echo /nologo /subsystem:console,4.0 /STACK:2097152 $linkopts /out:${output} > p5_msvc.rsp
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
:p5_noout
echo BUILD FAILED: output name is empty
goto p5_done
:p5_done
EOF
}

# ---- clean and make the two trees -----------------------------------------
echo "== clean $KIT =="
rm -rf "$KIT" || fail "remove old kit"
mkdir -p "$SRC" "$PRE" "$BUILD" || fail "mkdir kit"
app_rows > "$BUILD/apps" || fail "write app list"

# ---- source tree: inlined M4 apps + z98time -------------------------------
echo "== source tree: M4 apps =="
cd "$ROOT" || fail "cannot cd to $ROOT"
M4_APPS="$BUILD/m4_apps"
M4_VARIANTS="$BUILD/m4_variants"
m4_app_manifest > "$M4_APPS" || fail "write M4 app manifest"
m4_variant_manifest > "$M4_VARIANTS" || fail "write M4 variant manifest"

while IFS='|' read -r app entry config_sample; do
    [ -n "$app" ] || continue
    [ -f "$entry" ] || fail "entry missing: $entry"
    mkdir -p "$SRC/$app" || fail "mkdir $SRC/$app"
    echo "== $app: emit $entry ( -osw -ffast ) =="
    if ! timeout 300 "$ZIG" -osw -ffast -o "$SRC/$app" "$entry" \
            >"$SRC/$app/emit.log" 2>&1; then
        tail -40 "$SRC/$app/emit.log" || true
        fail "-osw -ffast emit for $app"
    fi
    rm -f "$SRC/$app"/.zig1_*.tmp "$SRC/$app/emit.log"
    [ -f "$SRC/$app/c_exit.c" ] || fail "$app did not emit c_exit.c"
    for s in build_owc_crt.bat build_owc_nocrt.bat build_mingw_crt.bat \
             build_mingw_nocrt.bat build_target_crt.bat build_target_nocrt.bat; do
        [ -f "$SRC/$app/$s" ] || fail "$app did not emit $s"
    done
    echo "ok   - $app C/H + compiler scripts in the app directory"
done < "$M4_APPS"

echo "== copy app fixtures =="
mkdir -p "$SRC/z98tls/tests/fixtures" || fail "mkdir z98tls fixtures"
for f in ca_store.bin server_classical.bin server_pq.bin NOTES.md; do
    [ -f "$ROOT/examples/z98/z98tls/tests/fixtures/$f" ] \
        || fail "missing z98tls fixture: $f"
    cp "$ROOT/examples/z98/z98tls/tests/fixtures/$f" \
        "$SRC/z98tls/tests/fixtures/$f" || fail "copy z98tls fixture: $f"
done
[ -f "$ROOT/examples/z98/demo/tls_demo/ca_store.bin" ] \
    || fail "missing tls_demo ca_store.bin"
cp "$ROOT/examples/z98/demo/tls_demo/ca_store.bin" "$SRC/tls_demo/ca_store.bin" \
    || fail "copy tls_demo ca_store.bin"
echo "ok   - app fixtures (z98tls tests/fixtures, tls_demo ca_store.bin)"

{
    echo "# P5 source kit manifest (generated by scripts/win32_cross/prepare_p5_all_kit.sh)."
    echo "# app|entry|config_samples|toolchain|crt|shape|output|subsystem|libs|wrapper"
    while IFS='|' read -r app toolchain crt shape output subsystem libs wrapper; do
        [ -n "$app" ] || continue
        entry="$(m4_find_entry "$app")"
        config="$(m4_find_config "$app")"
        printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' \
            "$app" "$entry" "$config" "$toolchain" "$crt" "$shape" \
            "$output" "$subsystem" "$libs" "$wrapper"
    done < "$M4_VARIANTS"
} > "$SRC/manifest.txt" || fail "write source manifest.txt"

M4_VARIANT_COUNT=0
while IFS='|' read -r app toolchain crt shape output subsystem libs wrapper; do
    [ -n "$app" ] || continue
    [ "$shape" = console ] || fail "source kit only supports console shape: $app $shape"
    case "$toolchain" in
        owc) write_owc_console "$app" "$crt" "$output" "$libs" "$wrapper" ;;
        mingw) write_mingw "$app" "$crt" "$output" "$libs" "$wrapper" ;;
        msvc) write_msvc "$app" "$crt" "$output" "$subsystem" "$libs" "$wrapper" ;;
        *) fail "unknown toolchain in M4 manifest: $toolchain" ;;
    esac
    M4_VARIANT_COUNT=$((M4_VARIANT_COUNT + 1))
done < "$M4_VARIANTS"
echo "ok   - $M4_VARIANT_COUNT M4 manifest wrappers written"

echo "== source tree: add z98time =="
mkdir -p "$SRC/z98time" || fail "mkdir z98time"
if ! timeout 300 "$ZIG" -osw -ffast -o "$SRC/z98time" examples/z98/z98time/main.zig \
        >"$SRC/z98time/emit.log" 2>&1; then
    tail -40 "$SRC/z98time/emit.log" || true
    fail "-osw -ffast emit for z98time"
fi
rm -f "$SRC/z98time"/.zig1_*.tmp "$SRC/z98time/emit.log"
[ -f "$SRC/z98time/c_exit.c" ] || fail "z98time did not emit c_exit.c"
for s in build_owc_crt.bat build_owc_nocrt.bat build_mingw_crt.bat \
         build_mingw_nocrt.bat build_target_crt.bat build_target_nocrt.bat; do
    [ -f "$SRC/z98time/$s" ] || fail "z98time did not emit $s"
done
Z98TIME_VARIANTS="$BUILD/z98time_variants"
cat > "$Z98TIME_VARIANTS" <<'EOF'
z98time|owc|crt|console|z98time.exe|nt|0|kernel32,winmm,wsock32|z98time_owc_console_crt.bat
z98time|owc|nocrt|console|z98time.exe|nt|0|kernel32,winmm,wsock32|z98time_owc_console_nocrt.bat
z98time|mingw|crt|console|z98time.exe|console|0|-lkernel32 -lwinmm -lwsock32|z98time_mingw_console_crt.sh
z98time|mingw|nocrt|console|z98time.exe|console|0|-lgcc -lkernel32 -lwinmm -lwsock32|z98time_mingw_console_nocrt.sh
z98time|msvc|crt|console|z98time.exe|console|0|kernel32.lib winmm.lib wsock32.lib|z98time_msvc_console_crt.bat
z98time|msvc|nocrt|console|z98time.exe|console|0|kernel32.lib winmm.lib wsock32.lib|z98time_msvc_console_nocrt.bat
EOF
Z98TIME_VARIANT_COUNT=0
while IFS='|' read -r app toolchain crt shape output subsystem needs_dx7 libs wrapper; do
    [ -n "$app" ] || continue
    [ "$needs_dx7" = 0 ] || fail "z98time unexpected DX7 preflight: $app"
    case "$toolchain" in
        owc) write_z98time_owc "$crt" "$output" "$libs" "$wrapper" ;;
        mingw) write_z98time_mingw "$crt" "$output" "$libs" "$wrapper" ;;
        msvc) write_z98time_msvc "$crt" "$output" "$libs" "$wrapper" ;;
        *) fail "unknown toolchain in z98time manifest: $toolchain" ;;
    esac
    Z98TIME_VARIANT_COUNT=$((Z98TIME_VARIANT_COUNT + 1))
done < "$Z98TIME_VARIANTS"
echo "ok   - z98time C/H + $Z98TIME_VARIANT_COUNT manifest wrappers"
echo "ok   - z98time C/H + compiler scripts in the app directory"

write_bat "$SRC/z98time/z98time.ini.sample" <<'EOF'
[time]
floor=1767225600
slack=86400
timeout_ms=1500
servers=pool.ntp.org,time.windows.com
state=z98time.st
allow_approximate=false
EOF

# ---- source-kit log helper, configs, and docs ------------------------------
cat > "$SRC/check_logs.sh" <<'EOF'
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
chmod +x "$SRC/check_logs.sh"

write_bat "$SRC/z98wall/wall.ini.sample" <<'EOF'
mode=folder
folder=C:\PICS
collection=COLLECT
keep=5
manifest_url=
source=static
api_key=DEMO_KEY
credit=
EOF
write_bat "$SRC/z98res/resident.ini.sample" <<'EOF'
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

write_bat "$SRC/README.txt" <<'EOF'
P5 Win98 / OpenWatcom + MinGW + MSVC source kit
===============================================

Generated by scripts/win32_cross/prepare_p5_all_kit.sh from @@KIT_SEED_DESC@@
fixed-point compiler (md5 f6f7fc8adecc6c38802e2acfa04000aa, -ffast). This
directory is git-ignored. Edit the generator, not these generated files.

This source tree contains Z98-emitted C89 sources, runtime support, the
compiler-generated OWC/MinGW/MSVC scripts in each app directory, and manifest-
driven wrappers. It is source only: no prebuilt EXE is shipped here. OpenWatcom
1.9 / MSVC 6 / real Win98 hardware remain the operator gate; this kit makes no
compile or runtime success claim.

Entry points
------------
CHANGE INTO THE APP DIRECTORY FIRST, then run ONLY the renamed wrapper:
  <app>_<toolchain>_<shape>_<crt>.<ext>
The z98time wrappers use the M2-style name <app>_<toolchain>_console_<crt>.
The compiler-generated build_target*, build_mingw*, and build_owc* scripts stay
in the same app directory but are NOT entry points. Run the wrapper.

Manifest
--------
manifest.txt is authoritative for the M4 app variants: toolchain, CRT/no-CRT,
output name, subsystem, and complete library set. Compiler-generated build
scripts are a lower bound; the wrappers relink from all objects with the
manifest libraries.

Logs
----
  * Every wrapper writes exactly one logs/<wrapper>.log in the app directory.
  * Compiler-generated transcripts stay under <app>\logs\:
      OWC:  <wrapper>_00.txt plus <wrapper>_<tu>.err
      MSVC: <wrapper>_00.txt
    (MinGW wrappers capture both streams in the wrapper log.)
  * check_logs.sh rejects missing or empty wrapper logs and cross-toolchain
    signatures.

Sample configs
--------------
  z98time\z98time.ini.sample    copy to z98time.ini
  z98wall\wall.ini.sample       copy to wall.ini
  z98res\resident.ini.sample    copy to resident.ini
  z98dav uses --cred FILE or z98dav.cred beside the EXE (no sample).
  z98feed stores feeds.ini/feedNNN.dat/refresh.state beside the EXE.
  z98epub stores LIBRARY\ beside the EXE (no credential/config file).

Verification boundary
---------------------
Generation proves only the -osw C/H dump, manifest, wrapper text, and layout.
It does not prove that OWC, MinGW, or MSVC compiles or links, nor that any app
runs on Win98. Record exact OWC/MSVC hardware results and first-run smoke on the
P4 machine before claiming success. Live services, OAuth consent, and Win98
tray/menu/QR/clipboard behavior are operator-only PENDING; Wine is evidence
only.
EOF
sed "s/@@KIT_SEED_DESC@@/$KIT_SEED_DESC/g" "$SRC/README.txt" > "$SRC/README.txt.seedtmp" \
    && mv "$SRC/README.txt.seedtmp" "$SRC/README.txt" || fail "replace seed label in src README"

cat > "$SRC/cookbook.md" <<'EOF'
# P5 Win9x source kit cookbook

This folder is the source half of the P5 all-milestones kit. It contains
Z98-emitted C89 source and build wrappers from @@KIT_SEED_DESC@@ fixed-point
compiler (-ffast, md5 f6f7fc8adecc6c38802e2acfa04000aa). No EXE is included
here; see the top-level README.txt and cookbook.md for the operator field
guide and prebuilt apps.

## Build one app

Change into the app folder first, then run one wrapper:

```bat
cd C:\P5KIT\src\z98view
z98view_owc_nocrt.bat
```

Variants (same pattern for every M4 app, including `z98tls` and `tls_demo`):

- OWC: `z98view_owc_nocrt.bat` or `z98view_owc_crt.bat`
- MSVC: `z98view_msvc_nocrt.bat` or `z98view_msvc_crt.bat`
- MinGW: `sh z98view_mingw_nocrt.sh` or `sh z98view_mingw_crt.sh`

z98time uses the M2-style wrapper names, for example
`z98time_owc_console_nocrt.bat` and `z98time_mingw_console_crt.sh`.

Do **not** run `build_owc_*.bat`, `build_target_*.bat`, or
`build_mingw_*.sh` directly. The wrappers do the compile and relink.

Expected success:

```text
Built: z98view.exe
```

Logs are written under `logs\` in the same app folder. If the wrapper says
`c_exit.c` is missing, you are in the wrong folder. OWC/MSVC compiler
transcripts stay under `logs\`; `sh check_logs.sh mingw` checks MinGW logs.
Real Win98/OWC/MSVC hardware results remain the operator gate.
EOF
sed "s/@@KIT_SEED_DESC@@/$KIT_SEED_DESC/g" "$SRC/cookbook.md" > "$SRC/cookbook.md.seedtmp" \
    && mv "$SRC/cookbook.md.seedtmp" "$SRC/cookbook.md" || fail "replace seed label in src cookbook"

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
        z98time) echo "console clock rescue (WSOCK32)" ;;
        z98dav) echo "WebDAV CLI + dual-pane commander (USER32/GDI32/WSOCK32)" ;;
        z98feed) echo "RSS/Atom feed refresh service + reader UI (USER32/GDI32/SHELL32/ADVAPI32/WSOCK32)" ;;
        z98epub) echo "EPUB import/library + paginated reader UI (USER32/GDI32/SHELL32)" ;;
        *) echo "$1" ;;
    esac
}

while IFS='|' read -r app entry config_sample; do
    [ -n "$app" ] || continue
    {
        echo "$app - Win98/OWC/MinGW/MSVC source kit"
        echo "========================================="
        echo "Generated from $entry with $KIT_SEED_DESC fixed-point compiler (-osw -ffast, md5 f6f7fc8adecc6c38802e2acfa04000aa)."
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
        done < "$M4_VARIANTS"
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
    } | write_bat "$SRC/$app/README.txt"
done < "$M4_APPS"

{
    echo "z98time - Win98/OWC/MinGW/MSVC source kit"
    echo "========================================="
    echo "Generated from examples/z98/z98time/main.zig with $KIT_SEED_DESC fixed-point compiler (-osw -ffast, md5 f6f7fc8adecc6c38802e2acfa04000aa)."
    echo "Source only; no EXE and no zip are shipped."
    echo
    echo "Description: $(app_desc z98time)"
    echo
    echo "Entry points (from the inline M2 variant list)"
    echo "--------------------------------"
    while IFS='|' read -r vapp toolchain crt shape output subsystem needs_dx7 libs wrapper; do
        [ "$vapp" = "z98time" ] || continue
        echo "  $toolchain $crt $shape -> $output (subsystem $subsystem)"
        echo "    wrapper: $wrapper"
        echo "    log:     logs/${wrapper%.*}.log"
        echo "    libs:    $libs"
    done < "$Z98TIME_VARIANTS"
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
    echo "Config: copy z98time.ini.sample to z98time.ini. The sample has no"
    echo "real tokens and no machine-specific paths."
    echo
    echo "No OWC/MSVC compile or Win98 runtime success is claimed."
    echo "Real hardware is the gate."
} | write_bat "$SRC/z98time/README.txt"
echo "ok   - source root README.txt + cookbook.md + per-app README.txt"

EXPECTED_M4_VARIANTS="$(wc -l < "$M4_VARIANTS" | tr -d ' ')"
EXPECTED_Z98TIME_VARIANTS="$(wc -l < "$Z98TIME_VARIANTS" | tr -d ' ')"
if [ "$M4_VARIANT_COUNT" -ne "$EXPECTED_M4_VARIANTS" ] \
        || [ "$Z98TIME_VARIANT_COUNT" -ne "$EXPECTED_Z98TIME_VARIANTS" ]; then
    fail "unexpected source wrapper counts: M4=$M4_VARIANT_COUNT (want $EXPECTED_M4_VARIANTS) z98time=$Z98TIME_VARIANT_COUNT (want $EXPECTED_Z98TIME_VARIANTS)"
fi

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
    if ! ROOT="$ROOT" DUMP_TARGET="-osw -ffast" EXTRA_CFLAGS="-O2" EXTRA_LIBS="$libs" \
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

This kit contains 20 programs: the 17 M1-M4D apps plus z98dav, z98feed, and
z98epub. It has two folders.

1. prebuilt
   Ready-to-run Windows programs. Open a program folder and double-click the
   EXE. Keep the EXE in its own folder; the settings files live beside it.

2. src
   Source code and build files. Use this folder if you want to build the
   programs yourself with OpenWatcom, MinGW, or MSVC.

Start with cookbook.md. It tells you what to open and what to type.

Every program is a test build. Nothing here proves real Windows 98 hardware,
OpenWatcom, MSVC, or live Internet services.

Compiler: @@KIT_SEED_DESC@@ fixed point f6f7fc8adecc6c38802e2acfa04000aa (-ffast). This kit is for testing only.
EOF
sed "s/@@KIT_SEED_DESC@@/$KIT_SEED_DESC/g" "$KIT/README.txt" > "$KIT/README.txt.seedtmp" \
    && mv "$KIT/README.txt.seedtmp" "$KIT/README.txt" || fail "replace seed label in kit README"
write_crlf < "$KIT/README.txt" > "$KIT/README.txt.crlf" && mv "$KIT/README.txt.crlf" "$KIT/README.txt"

cat > "$KIT/cookbook.md" <<'EOF'
# P5 all-milestones field-test cookbook

This is an operator field guide, not build theory and not API documentation.
It tells you how to run each program in a way that does useful work or proves a
specific behaviour, what success looks like, and what to record when it fails.

Use `prebuilt` first. Use `src` only when you want to build the programs
yourself with OpenWatcom, MinGW, or MSVC.

## 1. Copy and start

Copy the whole `p5_all_kit` folder to the test machine. This example assumes
`C:\P5KIT`; use your real folder if it is different.

Do not run a program from a read-only CD, a network share, or the desktop.
Keep every EXE in its own folder with its `.ini` and sample files.

Open a Command Prompt and switch to the kit like this:

```bat
C:
cd \P5KIT
dir
```

Use `C:` first. On Windows 98, the `cd` drive-switch option is not reliable.

The `tests` folders are maintainer evidence for a Linux/Wine host. Do not
double-click them on Windows 98. The field tests in this cookbook use the EXEs.

## 2. Short smoke test

This is the fast check. Do the commands in each app section for the real
workflow.

| App | Fast command | Pass when |
|---|---|---|
| `z98time` | `z98time.exe --status` | it prints a time/state report and exits 0 |
| `qrtool` | `qrtool.exe HELLO Q.BMP` | `Q.BMP` exists and scans as `HELLO` |
| `z98shot` | `z98shot.exe --out . --delay 1000 --cursor` | a new `SHOT.BMP` shows the screen |
| `z98view` | `z98view.exe sample.bmp` | the image opens; Esc closes it |
| `z98wall` | `z98wall.exe --once sample.bmp` | desktop wallpaper changes and `wall.bmp` exists |
| `z98zip` | `z98zip.exe list YOUR.ZIP` | entries are listed, not `not a zip archive` |
| `z98tls` | `z98tls.exe --probe pq.test --replay server_pq.bin --seed 305419896 --store ca_store.bin --clock 1800000000` | `tls_group=x25519mlkem768` |
| `tls_demo` | `tls_demo.exe --pq https://www.google.com/` | HTTPS body and `tls_group=` line print |
| `z98drop` | `z98drop.exe --qr` | a QR window and `http://.../?t=` URL appear |
| `z98clip` | enable `[clip]` then `z98clip.exe` | a QR window and `clipboard sharing active` appear |
| `z98res` | `z98res.exe` | tray icon and menu appear |
| `z98arch` | `z98arch.exe --set-key YOUR_ACCESS:YOUR_SECRET` then `z98arch.exe sample.png` | item/file URLs and a QR are printed |
| `z98sky` | `z98sky.exe --set-app-password YOUR_HANDLE:YOUR_APP_PASSWORD` then `z98sky.exe sample.png` | a post URL and QR are printed |
| `z98up` | `z98up.exe --set-client YOUR_ID:YOUR_SECRET` then `z98up.exe --youtube MYVIDEO.MP4` | device URL/code and QR; upload finishes after consent |
| `z98gem` | `z98gem.exe gemini://geminiprotocol.net/` | page text renders; links work; TOFU prompt appears |
| `z98irc` | `z98irc.exe` | TLS 1.3 connect, join, messages, and topic appear |
| `z98print` | `z98print.exe --list ipp://YOUR_CUPS_HOST` | printer names are listed |
| `z98dav` | `z98dav.exe ui` (or `z98dav.exe ls REMOTE --url URL --cred FILE`) | commander window opens; CLI lists/transfers with exit 0 |
| `z98feed` | `z98feed.exe ui` (or `z98feed.exe --refresh`) | reader opens on the local store; refresh exits 0 or documented 1-4 |
| `z98epub` | `z98epub.exe ui` (or `z98epub.exe --import BOOK.EPUB`) | library window opens; import prints `imported <id>` |

## 3. Before live network tests

1. Run `z98time.exe --ensure` or `z98time.exe --set-manual YYYY-MM-DDTHH:MM:SSZ`
   so certificate and OAuth checks see a plausible clock.
2. Check the network card, DNS, and that port 443 is reachable.
3. Do not test with real passwords on a shared machine.
4. Publishing tools store credentials beside the EXE. Use `--forget` when done.
5. Do not send `crash.dmp` or credential files in a bug report.

## 4. App field guide

### z98time - repair or inspect the clock

Useful result: make HTTPS and OAuth work on a machine with a dead CMOS clock,
or inspect what the clock layer believes.

```bat
C:
cd \P5KIT\prebuilt\z98time
z98time.exe --status
z98time.exe --ensure
z98time.exe --query
z98time.exe --set-manual 2026-01-01T00:00:00Z
```

Pass: `--status` prints RTC, state, source, and validity; `--ensure` exits 0
with `ready` when the clock is usable; `--query` prints `server=`, `unix=`,
`offset_ms=`, `rtt_ms=`, and `stratum=`; `--set-manual` sets the clock.

If there is no network, use `--set-manual` and continue. Do not trust
`approximate` unless you deliberately enabled `allow_approximate=true`.

### qrtool - make a scannable QR BMP

Useful result: put a URL or short text on screen as a real QR code.

```bat
C:
cd \P5KIT\prebuilt\qrtool
qrtool.exe --capacity
qrtool.exe HELLO Q.BMP
qrtool.exe https://example.com URL.BMP
```

Pass: `--capacity` prints the version table; `Q.BMP` and `URL.BMP` exist and
scan with a phone. Payload limit is 134 bytes at ECC L.

`qrtool.exe HELLO --show` is Windows-only and opens an 80x40 preview. Press
`q`, `Q`, or Esc to close it.

### z98res - resident tray hub

Useful result: one tray icon that owns clock sync, drop, screenshot, wallpaper,
photo ingest, LAN selection, clipboard sharing, and publish launchers.

First make the hub usable. The tray menu looks for its worker EXEs beside
`z98res.exe`, not in the sibling folders:

```bat
C:
cd \P5KIT\prebuilt\z98res
copy ..\z98wall\z98wall.exe .
copy ..\z98shot\z98shot.exe .
copy ..\z98clip\z98clip.exe .
copy ..\z98arch\z98arch.exe .
copy ..\z98sky\z98sky.exe .
copy ..\z98up\z98up.exe .
copy ..\z98wall\wall.ini .
notepad resident.ini
```

In `resident.ini`, at minimum check:

```ini
[drop]
inbox=C:\INBOX
outbox=C:\OUTBOX
[shot]
outdir=C:\OUTBOX
[clip]
clip_enabled=1
```

Create the folders if needed, then run:

```bat
mkdir C:\INBOX
mkdir C:\OUTBOX
mkdir C:\Z98
z98res.exe
```

Useful tests from the tray menu:

- **Refresh wallpaper now** - should launch `z98wall.exe --once`; desktop changes.
- **Show drop QR** - shows a QR for the in-process drop listener; no second
  listener starts.
- **Choose LAN address** - lists private addresses and saves `lan_ip=`.
- **Capture screenshot** - writes `SHOT.BMP` or `SHOT~N.BMP` to the shot outdir.
- **Share clipboard** - starts `z98clip.exe`; edit `[clip] clip_enabled=1` first.
- **Open inbox/outbox** - should open the configured folders.
- **Publish menus** - launch `z98arch.exe`, `z98sky.exe`, or `z98up.exe`. The
  sample has empty `args=`; set `args=C:\PICS\sample.png` (or your file) in the
  matching `[menu.N]` section, or run those CLIs directly.

Pass: tray menu works, the wall worker exits, the QR window closes on Esc or
click, and the resident keeps running.

### z98drop - transfer files with a browser or phone

Useful result: upload a file from another machine or phone to this PC, and
download screenshots back.

```bat
C:
cd \P5KIT\prebuilt\z98drop
z98drop.exe --qr
```

Scan the QR or open the printed `http://HOST:PORT/?t=TOKEN` URL. Use the upload
form, then check the configured inbox. Visit `/shots` to list BMP screenshots.

Pass: the page loads with the token, a small upload lands in the inbox, and a
wrong token returns 403. `drop.log` records the same status lines.

### z98shot - save a screenshot

Useful result: capture the screen to a BMP for a bug report or wallpaper test.

```bat
C:
cd \P5KIT\prebuilt\z98shot
z98shot.exe --out . --delay 1000 --cursor
```

Pass: a new `SHOT.BMP` appears after the delay; it opens in `z98view`. Existing
names become `SHOT~1.BMP`, `SHOT~2.BMP`, and so on.

### z98view - inspect an image

Useful result: open a PNG, JPEG, GIF, BMP, TGA, or PNM, fit it, or export what
the viewer shows.

```bat
C:
cd \P5KIT\prebuilt\z98view
z98view.exe sample.bmp
z98view.exe sample.bmp --fit
z98view.exe sample.bmp --save OUT.BMP
z98view.exe sample.bmp --save OUT.BMP --esc-test
```

Pass: the image appears and Esc closes it; `--fit` preserves aspect ratio with
bars; `--save` writes a 24-bit BMP; `--esc-test` prints `z98view: esc-test ok`
and exits 0.

Interlaced PNG and progressive JPEG are rejected with a conversion message.
That is expected; use a basic PNG/JPEG/BMP.

### z98wall - set wallpaper and calendar

Useful result: fit a picture to the actual screen, add the top-right calendar,
write `wall.bmp`, and set it as the wallpaper.

```bat
C:
cd \P5KIT\prebuilt\z98wall
z98wall.exe --once sample.bmp
```

Pass: the desktop wallpaper changes, `wall.bmp` appears in the current folder,
and the calendar matches the PC's local date. `credit=` in `wall.ini` adds an
optional line.

For the configured worker test, edit `wall.ini` `folder=C:\PICS`, put images
there, then run `z98wall.exe --once` with no image. For photo ingest, put an
image in `C:\PICS\COLLECT\INBOX` and let `z98res` poll it.

### z98zip - list and extract a ZIP

Useful result: inspect an archive and extract it safely.

```bat
C:
cd \P5KIT\prebuilt\z98zip
z98zip.exe list C:\DOWNLOADS\YOUR.ZIP
mkdir C:\OUTDIR
z98zip.exe extract C:\DOWNLOADS\YOUR.ZIP C:\OUTDIR
```

Pass: `list` prints one line per entry with method and sizes; `extract` reports
the entry count and files appear under `C:\OUTDIR`. Traversal, absolute paths,
drive/ADS paths, and CRC failures are rejected.

No sample ZIP is shipped. Copy any small ZIP from another machine. The
`tests` folder is for the Linux/Wine recorded gate, not for Win98.

### z98tls - probe TLS and PQ negotiation

Useful result: prove that this machine can negotiate modern TLS and record
whether a server selected a PQ hybrid group or classical fallback.

Live:

```bat
C:
cd \P5KIT\prebuilt\z98tls
z98tls.exe --probe example.com
z98tls.exe --probe example.com --json
```

Offline recorded test:

```bat
z98tls.exe --probe pq.test --replay server_classical.bin --seed 305419896 --store ca_store.bin --clock 1800000000
z98tls.exe --probe pq.test --replay server_pq.bin --seed 305419896 --store ca_store.bin --clock 1800000000
```

Pass: live prints `tls_version=`, `tls_group=`, `cert_sig=`, and
`fallback=`; the classical replay prints `fallback=true`; the PQ replay prints
`tls_group=x25519mlkem768` and `fallback=false`. `--json` emits one object.

### tls_demo - HTTPS GET/POST demo

Useful result: prove a full HTTPS request, or test the opt-in PQ and AES-256
offers.

```bat
C:
cd \P5KIT\prebuilt\tls_demo
tls_demo.exe https://www.google.com/
tls_demo.exe --pq https://www.google.com/
tls_demo.exe --aes256 https://www.google.com/
tls_demo.exe --post https://httpbin.org/post --body sample.txt
```

Pass: the response body prints and `tls_group=` / `tls_fallback=` are shown. If
the PC clock is wrong, run `z98time.exe --ensure` first or pass a correct
`--clock` value.

This demo does not follow 301/302 redirects by itself. Use a URL that returns
the final document.

### z98arch - publish an image to Internet Archive

Useful result: upload an image and get item, file, and metadata URLs plus a
scannable QR.

```bat
C:
cd \P5KIT\prebuilt\z98arch
z98arch.exe --set-key YOUR_ACCESS:YOUR_SECRET
z98arch.exe sample.png
z98arch.exe --forget
```

Pass: the upload prints item/file/metadata URLs and writes `z98arch-qr.bmp`.
`--set-key` stores `z98arch.cred` beside the EXE; `--forget` removes it.

This is a live-service test. Do not run it with someone else's key. Files at or
above 4 GiB are rejected before any upload.

### z98sky - publish an image to Bluesky

Useful result: create a Bluesky post with one image and get its public URL.

```bat
C:
cd \P5KIT\prebuilt\z98sky
z98sky.exe --set-app-password YOUR_HANDLE:YOUR_APP_PASSWORD
z98sky.exe sample.png
z98sky.exe --forget
```

Pass: the session is created, the image is downscaled/uploaded if needed, the
post URL prints, and `z98sky-qr.bmp` is written. The text is ASCII and at most
300 bytes.

Use an app password, not your main Bluesky password. Delete
`known_hosts.ini.sample` or ignore it unless you are running the recorded test;
it contains the test host `pq.test`, not a real Bluesky pin.

### z98up - upload a video to YouTube

Useful result: complete the Google device flow and upload a resumable video.

```bat
C:
cd \P5KIT\prebuilt\z98up
z98up.exe --set-client YOUR_CLIENT_ID:YOUR_CLIENT_SECRET
z98up.exe --youtube C:\VIDEO\MYVIDEO.MP4
```

The first upload prints a verification URL, a large user code, and a QR. Open
the URL on a phone or browser, enter the code, and approve access. The app then
uploads in 262144-byte chunks and reports progress.

Pass: the device flow completes, the video is uploaded, and the app prints
`watch:`. `z98up.state` lets a restart resume the same session. Use
`z98up.exe --paste-refresh-token TOKEN` only if you already have a refresh
token. `--forget` removes client, token, and state.

`sample.txt` is only a recorded-test body. Use a small real video for a useful
upload.

### z98clip - pass clipboard text to a phone

Useful result: share a URL or short text with a phone over the LAN, or paste
text from the phone to the PC.

First edit `resident.ini` beside `z98clip.exe`:

```ini
[clip]
clip_enabled=1
clip_ttl=300
host=
port=8081
```

Then run:

```bat
C:
cd \P5KIT\prebuilt\z98clip
z98clip.exe
```

Pass: a tray tip and QR window appear; the phone page loads; text copied on the
PC appears in the phone textarea; text posted from the phone becomes the PC
clipboard. The sharing session ends at `clip_ttl` (default 300 seconds).

`clip_enabled=1` is required. With `0`, the app exits without starting.

### z98gem - browse a Gemini capsule

Useful result: read Gemini pages with TLS, TOFU pinning, links, history, and
bookmarks.

```bat
C:
cd \P5KIT\prebuilt\z98gem
z98gem.exe gemini://geminiprotocol.net/
```

Pass: the page text renders; Tab/Enter follows links; `Ctrl+1..9` opens links;
`Alt+Left`/`Alt+Right` go back/forward; `Ctrl+D` bookmarks; `Ctrl+S` saves the
body. On first contact, TOFU shows `new`; accept only if you trust the host.
A later fingerprint mismatch is `CHANGED` and must be blocked.

Pins live in `known_hosts.ini` beside the EXE. The shipped sample is for the
recorded `pq.test` fixture, not for the public capsule.

### z98irc - chat over TLS 1.3

Useful result: connect to an IRC server, join a channel, and use a real IRC
client UI.

Edit `profile.ini` first. Change the nick and channel to values you are allowed
to use:

```ini
server=irc.libera.chat
port=6697
nick=YOURNICK
user=YOURNICK
realname=Z98 Field Test
channel=#YOURCHANNEL
cred_file=z98irc.cred
time_state=time_state.ini
```

If your nick is registered, store SASL PLAIN:

```bat
C:
cd \P5KIT\prebuilt\z98irc
z98irc.exe --set-password YOURNICK:YOURPASSWORD
z98irc.exe
```

Pass: the status line reaches connected, the channel tab opens, joining and
messages work, and reconnect/backoff runs after a lost link. TLS 1.2-only
servers are rejected. `--forget` removes the credential.

### z98print - print text or an image through IPP

Useful result: list CUPS printers, inspect attributes, and print a real job.

```bat
C:
cd \P5KIT\prebuilt\z98print
z98print.exe --list ipp://YOUR_CUPS_HOST
z98print.exe --attrs ipp://YOUR_CUPS_HOST/printers/YOUR_PRINTER
z98print.exe --printer ipp://YOUR_CUPS_HOST/printers/YOUR_PRINTER --file sample.ps
z98print.exe --printer ipps://YOUR_CUPS_HOST/printers/YOUR_PRINTER --file sample.png
```

Pass: `--list` prints printer names; `--attrs` prints state and supported
formats; a text file prints as PostScript text; a PNG/JPEG prints as PNG,
JPEG pass-through, or PWG Raster as negotiated. The no-argument form opens the
picker.

Exit codes: 0 success, 1 job/protocol failure, 2 bad arguments, 3 transport
failure, 4 unsupported input/format. IPPS uses TOFU pins in `known_hosts.ini`;
the shipped sample is for `print.test`, not a real printer.

### z98dav - WebDAV CLI and dual-pane commander

Useful result: list, transfer, and manage files on a WebDAV server, or browse
and queue transfers in the 100x40 commander.

CLI (argv `z98dav <sub> [flags] args`; flags `--url`, `--cred`, `--depth`,
`--overwrite`; env `Z98DAV_URL`, `Z98DAV_CRED`):

```bat
C:
cd \P5KIT\prebuilt\z98dav
z98dav.exe ls REMOTE --url https://nas.example/remote.php/dav/files/me/ --cred z98dav.cred
z98dav.exe get REMOTE\FILE.TXT OUT.TXT --url https://nas.example/dav/ --cred z98dav.cred
z98dav.exe put OUT.TXT REMOTE\FILE.TXT --url https://nas.example/dav/ --cred z98dav.cred
z98dav.exe ui
```

Credential file (`--cred` > `Z98DAV_CRED` > `z98dav.cred` beside the EXE):

```ini
[dav]
url = https://nas.example/remote.php/dav/
user = alice
pass = app-password
```

Pass: CLI `ls` prints `name<TAB>size<TAB>date` lines and exits 0; errors go to
stderr; exit codes are 0 success, 1 local/transfer, 2 bad args/path, 3
auth/transport/HTTP, 4 partial/rejected. `ui` opens the dual-pane commander;
`F5`/`F6` copy/move, `F7` mkdir, `F8` delete, `F9` connect, `F10` quit, `F1`
help. Local downloads use 8.3-safe names under the local root. Live NAS/TLS
and real Win98/OWC/MSVC results remain operator evidence.

### z98feed - feed refresh service and reader

Useful result: refresh RSS/Atom feeds into a local store and read items with
preview, search, and bookmarks.

```bat
C:
cd \P5KIT\prebuilt\z98feed
z98feed.exe --resident
z98feed.exe --refresh [--feed N] [--quiet]
z98feed.exe ui
```

The store lives beside the EXE: `feeds.ini`, `feedNNN.dat`, `refresh.state`,
`known_hosts.ini`, optional `z98feed.cred` (`Z98FEED_CRED` override),
`resident.log`. The reader opens the local store without network; refresh is a
separate process-per-run worker (resident timer 3600 s spawns `--refresh`).

Pass: `--refresh` exits 0 success, 1 local/store failure, 2 bad args, 3
transport/HTTP/auth failure, 4 partial/malformed; caches are CRC-guarded and
keep the 512 KiB global budget. `ui` shows tabs/table/preview; `Enter` marks
read and focuses the pager, `r`/`R` mark read/confirm all, `o` shows article QR,
`Ctrl+C` copies URL, `Ctrl+R` refreshes, `a`/`d` add/remove, `/` search, `F1`
help. Live feed/TLS and real Win98/OWC/MSVC results remain operator evidence.

### z98epub - EPUB import and library/reader

Useful result: import EPUB books into a local library and read them with TOC,
bookmarks, search, and measure control.

```bat
C:
cd \P5KIT\prebuilt\z98epub
z98epub.exe --import BOOK.EPUB
z98epub.exe ui
```

The library lives in `LIBRARY` beside the EXE (`LIBRARY\bookNNN.ini`,
`LIBRARY\bookNNN\chNNN.xhtml`, `LIBRARY\bookNNN\chapters.map`); archive
import cap is 2 MiB, chapter cap is 1 MiB. No credential/config file is used.

Pass: `--import` prints `imported <id>` and exits 0; exit codes are 0 success,
1 local failure, 2 bad args (`ui` on non-Windows), 3 unused, 4 rejected input
(corrupt container/OPF, traversal, caps). `ui` shows the library and reader;
`Ctrl+I` import, `Del` remove, `/` search, `Enter` open, `t` TOC, `b`/`B`
bookmarks, `g` goto, `[`/`]` measure, `1..9` links, `F1` help. Live
hardware/Win98/OWC/MSVC results remain operator evidence.

## 5. Resident hub test sequence

Use this when testing the full P5 integration:

1. Prepare `prebuilt\z98res` as shown above.
2. Set `[clip] clip_enabled=1`.
3. Set `[menu.0] args=--once` and copy `wall.ini`; set `folder=C:\PICS`.
4. Start `z98res.exe`.
5. Refresh wallpaper; confirm `wall.bmp` and calendar.
6. Show drop QR; open it from a phone; upload a file to `C:\INBOX`.
7. Capture screenshot; confirm `C:\OUTBOX\SHOT.BMP`.
8. Enable clipboard sharing; open the QR; paste both directions; wait for TTL.
9. Put an image in `C:\PICS\COLLECT\INBOX`; wait 5 seconds; confirm it moves to
   `COLLECT` and the wallpaper updates.
10. Try a publish menu after setting its `args=` to a real file.

Pass: the resident stays responsive, no second listener appears, the worker
exits, and the tray menu remains usable.

## 6. Build from source

Each `src\<app>` folder has emitted C/H, runtime sources, and wrapper scripts.
Use the `nocrt` wrapper for Windows 98.

OpenWatcom:

```bat
C:
cd \P5KIT\src\z98view
C:\WATCOM\OWSETENV.BAT
z98view_owc_nocrt.bat
```

The wrapper writes `logs\<wrapper>.log`. If the EXE appears in the app folder,
the build worked. If not, keep the tail of the log.

MinGW and MSVC wrappers follow the same pattern with `_mingw_` and `_msvc_`.
The `src` folders also contain the app config samples and test fixtures. Run
the built EXE from its own source folder so relative paths and config samples
are found.

## 7. Recorded tests and what is not proven

Each app has a `tests` folder for the Linux/Wine recorded gate. Those scripts
build cross-target PEs, replay fixtures, and check import gates. They are not a
Windows 98 operator workflow.

These remain live/hardware checks and are not proven by the kit alone:

- real Win98 tray, menu, timers, wallpaper, clipboard, and screenshot pixels;
- live SNTP, Gemini, IRC, CUPS/IPP, Internet Archive, Bluesky, YouTube;
- OpenWatcom/MSVC builds and real printer output;
- PQ endpoints and certificate chains outside the recorded fixtures.

## 8. Report a failure

Keep:

1. The app folder, especially the `.ini` and credential file names (not values).
2. The emitted `logs` folder if you built from source.
3. `crash.log`, but not `crash.dmp` if credentials were loaded.
4. The exact screen text.
5. The Windows version and whether it is real hardware or a VM.

Never send passwords, app passwords, refresh tokens, access keys, or
`crash.dmp` from a credential-using app.
EOF
write_crlf < "$KIT/cookbook.md" > "$KIT/cookbook.md.crlf" && mv "$KIT/cookbook.md.crlf" "$KIT/cookbook.md"

# ---- checks ----------------------------------------------------------------
echo "== checks =="
app_count="$(app_rows | wc -l | tr -d ' ')"
pre_count="$(find "$PRE" -maxdepth 2 -name '*.exe' | wc -l | tr -d ' ')"
src_count="$(find "$SRC" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
[ "$pre_count" = "$app_count" ] || fail "expected $app_count prebuilt EXEs, got $pre_count"
[ "$src_count" = "$app_count" ] || fail "expected $app_count source app dirs, got $src_count"

# Source tree must not contain build outputs.
bad="$(find "$SRC" -type f \( -name '*.o' -o -name '*.obj' -o -name '*.exe' -o -name '*.log' -o -name '*.zip' \) -print -quit)"
[ -z "$bad" ] || fail "source kit contains build output: $bad"

# Prebuilt tree must not contain source build artifacts.
bad="$(find "$PRE" -type f \( -name '*.o' -o -name '*.obj' -o -name '*.c' -o -name '*.h' -o -name '*.log' -o -name '*.zip' \) -print -quit)"
[ -z "$bad" ] || fail "prebuilt kit contains source/build output: $bad"

wrapper_count="$(find "$SRC" -mindepth 2 -maxdepth 2 -type f \( -name '*_owc_*.bat' -o -name '*_mingw_*.sh' -o -name '*_msvc_*.bat' \) ! -name 'build_*' | wc -l | tr -d ' ')"
expected_wrapper_count="$(cat "$M4_VARIANTS" "$Z98TIME_VARIANTS" | grep -c .)"
[ "$wrapper_count" = "$expected_wrapper_count" ] || fail "expected $expected_wrapper_count app wrappers from row lists, got $wrapper_count"
generated_ch="$(find "$SRC" -type f \( -name '*.c' -o -name '*.h' \) | wc -l | tr -d ' ')"
# Derived from the A7 generator run over the 20-app row list (not guessed).
# E3 adds z98view --present-bench (present_metrics + std_time modules): +7 C/H.
# S1 v184 rotates the shared CPU stdlib: std_ui/std_gfx apps now emit
# std_cell/std_present (and cell Gfx pulls std_gpa/std_page/std_page_pal):
# +71 C/H across the 20-app row list vs the v183 baseline kit (2245 -> 2316).
EXPECTED_GENERATED_CH=2316
[ "$generated_ch" = "$EXPECTED_GENERATED_CH" ] || fail "expected $EXPECTED_GENERATED_CH generated C/H files, got $generated_ch"
[ -f "$SRC/manifest.txt" ] || fail "source manifest.txt missing"
[ -f "$SRC/check_logs.sh" ] || fail "source check_logs.sh missing"
[ -f "$SRC/z98time/z98time.ini.sample" ] || fail "z98time.ini.sample missing"
[ -f "$SRC/z98tls/tests/fixtures/ca_store.bin" ] || fail "z98tls fixture missing"
[ -f "$SRC/tls_demo/ca_store.bin" ] || fail "tls_demo ca_store.bin missing"
for app in $(cut -d'|' -f1 "$SRC/manifest.txt" | grep -v '^#'); do
    [ -f "$SRC/$app/README.txt" ] || fail "$app missing source README.txt"
done
[ -f "$SRC/z98time/README.txt" ] || fail "z98time missing source README.txt"
echo "source wrappers: $wrapper_count"
echo "source generated C/H: $generated_ch"

echo "P5_ALL_KIT OK: $app_count apps, $pre_count prebuilt EXEs, two trees ($wrapper_count wrappers, $generated_ch generated C/H)"
echo "prebuilt: $PRE"
echo "source:   $SRC"
