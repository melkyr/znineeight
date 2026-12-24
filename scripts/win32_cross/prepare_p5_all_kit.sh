#!/bin/sh
# prepare_p5_all_kit.sh - generate one minimal P5 kit for every milestone.
#
# Output (git-ignored):
#   lin_bin/p5_all_kit/
#     README.txt (CRLF)
#     manifest.txt
#     prebuilt/<app>/<app>.exe + required ini/config + per-app README.txt
#     src/README.txt (CRLF), src/manifest.txt, src/check_logs.sh
#     src/<app>/ emitted C/H, runtime, OWC/MinGW/MSVC wrappers + per-app README.txt
#
# The slim kit intentionally omits tests/, fixtures/, cookbook.md, and unused
# duplicate copies. The prebuilt tree is no-CRT MinGW PE32 built with the seed
# v185 (rotated D3D7 presentation stdlib) fixed-point compiler (md5
# f6f7fc8adecc6c38802e2acfa04000aa, -ffast).
# The source tree contains the M4/M5 apps plus z98time, so OWC/MinGW/MSVC
# wrappers are available. No EXE/OBJ/log is placed in the source tree.
#
# Env:
#   ZIG  required seed v185 (rotated D3D7 presentation stdlib) compiler path
#        (no default; set ZIG=/path/to/zig1_5_clean)
#   KIT  output directory (default <repo>/lin_bin/p5_all_kit)
#   KIT_SEED_LABEL  seed label for generated docs (default v185)
#   KIT_SEED_DESC   seed description for generated docs (default seed <label> rotated D3D7 presentation stdlib)
#
# Run from anywhere. Exit non-zero on generation or build failure.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ZIG="${ZIG:-}"
KIT="${KIT:-$ROOT/lin_bin/p5_all_kit}"
KIT_SEED_LABEL="${KIT_SEED_LABEL:-v185}"
KIT_SEED_DESC="${KIT_SEED_DESC:-seed $KIT_SEED_LABEL (rotated D3D7 presentation stdlib)}"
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
        echo ""
        echo "This is a test build. It has no live-service or Win98 hardware claim."
    } | write_crlf > "$dir/README.txt"
}

# ---- inlined M4/M2 source-kit generation (seed v185 fixed-point canonical) --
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
echo "ok   - source root README.txt + per-app README.txt"

EXPECTED_M4_VARIANTS="$(wc -l < "$M4_VARIANTS" | tr -d ' ')"
EXPECTED_Z98TIME_VARIANTS="$(wc -l < "$Z98TIME_VARIANTS" | tr -d ' ')"
if [ "$M4_VARIANT_COUNT" -ne "$EXPECTED_M4_VARIANTS" ] \
        || [ "$Z98TIME_VARIANT_COUNT" -ne "$EXPECTED_Z98TIME_VARIANTS" ]; then
    fail "unexpected source wrapper counts: M4=$M4_VARIANT_COUNT (want $EXPECTED_M4_VARIANTS) z98time=$Z98TIME_VARIANT_COUNT (want $EXPECTED_Z98TIME_VARIANTS)"
fi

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
   programs yourself with OpenWatcom, MinGW, or MSVC. Each app folder has a
   README.txt listing its entry-point wrappers.

This slim kit has no tests/, fixtures/, or cookbook; prebuilt apps include
their ini/config files, and source app folders include the generated C/H,
compiler scripts, manifest wrappers, and per-app README.

Every program is a test build. Nothing here proves real Windows 98 hardware,
OpenWatcom, MSVC, or live Internet services.

Compiler: @@KIT_SEED_DESC@@ fixed point f6f7fc8adecc6c38802e2acfa04000aa (-ffast). This kit is for testing only.
EOF
sed "s/@@KIT_SEED_DESC@@/$KIT_SEED_DESC/g" "$KIT/README.txt" > "$KIT/README.txt.seedtmp" \
    && mv "$KIT/README.txt.seedtmp" "$KIT/README.txt" || fail "replace seed label in kit README"
write_crlf < "$KIT/README.txt" > "$KIT/README.txt.crlf" && mv "$KIT/README.txt.crlf" "$KIT/README.txt"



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

# Slim kit must not contain tests/fixtures/cookbook or duplicate copies.
bad="$(find "$KIT" -type d \( -name tests -o -name fixtures \) -print -quit)"
[ -z "$bad" ] || fail "slim kit contains tests/fixtures directory: $bad"
[ ! -e "$KIT/cookbook.md" ] || fail "slim kit must not contain top-level cookbook.md"
[ ! -e "$SRC/cookbook.md" ] || fail "slim kit must not contain src/cookbook.md"
if awk '/\r$/{ n++; next } { bad++ } END { exit !(n > 0 && bad == 0) }' "$KIT/README.txt" \
    && awk '/\r$/{ n++; next } { bad++ } END { exit !(n > 0 && bad == 0) }' "$SRC/README.txt"; then
    :
else
    fail "slim kit README.txt files must be CRLF"
fi
for f in \
    "$PRE/z98time/z98time.ini" "$PRE/z98wall/wall.ini" \
    "$PRE/z98res/resident.ini" "$PRE/z98clip/resident.ini" \
    "$PRE/z98irc/profile.ini" "$PRE/z98irc/profile.ini.sample" \
    "$PRE/z98gem/known_hosts.ini.sample" "$PRE/z98print/known_hosts.ini.sample" \
    "$PRE/tls_demo/ca_store.bin"; do
    [ -f "$f" ] || fail "prebuilt config/asset missing: $f"
done

wrapper_count="$(find "$SRC" -mindepth 2 -maxdepth 2 -type f \( -name '*_owc_*.bat' -o -name '*_mingw_*.sh' -o -name '*_msvc_*.bat' \) ! -name 'build_*' | wc -l | tr -d ' ')"
expected_wrapper_count="$(cat "$M4_VARIANTS" "$Z98TIME_VARIANTS" | grep -c .)"
[ "$wrapper_count" = "$expected_wrapper_count" ] || fail "expected $expected_wrapper_count app wrappers from row lists, got $wrapper_count"
generated_ch="$(find "$SRC" -type f \( -name '*.c' -o -name '*.h' \) | wc -l | tr -d ' ')"
# Derived from the A7 generator run over the 20-app row list (not guessed).
# E3 adds z98view --present-bench (present_metrics + std_time modules): +7 C/H.
# S1 v184 rotates the shared CPU stdlib: std_ui/std_gfx apps now emit
# std_cell/std_present (and cell Gfx pulls std_gpa/std_page/std_page_pal):
# +71 C/H across the 20-app row list vs the v183 baseline kit (2245 -> 2316).
# D5 v185 includes D1-D4 D3D7 modules: std_gfx_d3d7_pal is pulled by the 12
# gfx/pixel apps (+2 C/H each = +24; 2316 -> 2340).
EXPECTED_GENERATED_CH=2340
[ "$generated_ch" = "$EXPECTED_GENERATED_CH" ] || fail "expected $EXPECTED_GENERATED_CH generated C/H files, got $generated_ch"
[ -f "$SRC/manifest.txt" ] || fail "source manifest.txt missing"
[ -f "$SRC/check_logs.sh" ] || fail "source check_logs.sh missing"
[ -f "$SRC/z98time/z98time.ini.sample" ] || fail "z98time.ini.sample missing"
for app in $(cut -d'|' -f1 "$SRC/manifest.txt" | grep -v '^#'); do
    [ -f "$SRC/$app/README.txt" ] || fail "$app missing source README.txt"
done
[ -f "$SRC/z98time/README.txt" ] || fail "z98time missing source README.txt"
echo "source wrappers: $wrapper_count"
echo "source generated C/H: $generated_ch"

echo "P5_ALL_KIT OK: $app_count apps, $pre_count prebuilt EXEs, two trees ($wrapper_count wrappers, $generated_ch generated C/H)"
echo "prebuilt: $PRE"
echo "source:   $SRC"
rm -rf "$BUILD" || fail "remove kit build scratch"
