#!/bin/sh
# verify_ddraw_stop_package.sh - verify a DDraw STOP package against the
# baseline/shared/final manifest contract (Task E3/S/D5).
#
# Usage: bash scripts/win32_cross/verify_ddraw_stop_package.sh <package_dir>
#
# Checks: manifest header fields, complete sha256 file coverage (every file
# except manifest.txt), required binaries/fixtures/assets/kit (baseline/shared)
# or minimal final runtime plus README/validation scripts including split
# non-under/under scripts, D6 partial, and undersanded-last order
# (final), all required Win98 target command forms (no host wine mislabeled),
# and kit manifest shape.

set -u

if [ "$#" -ne 1 ]; then
    echo "usage: bash scripts/win32_cross/verify_ddraw_stop_package.sh <package_dir>" >&2
    exit 2
fi
DIR="$1"
[ -d "$DIR" ] || { echo "FAIL: package directory missing: $DIR"; exit 1; }
MAN="$DIR/manifest.txt"
[ -f "$MAN" ] || { echo "FAIL: manifest missing: $MAN"; exit 1; }
MAN_NORM="$(mktemp)"
PARTIAL_LF="$(mktemp)"
NONUNDER_LF="$(mktemp)"
UNDER_LF="$(mktemp)"
INNER_LF="$(mktemp)"
trap 'rm -f "$MAN_NORM" "$PARTIAL_LF" "$NONUNDER_LF" "$UNDER_LF" "$INNER_LF"' EXIT
tr -d '\r' < "$MAN" > "$MAN_NORM"
: > "$PARTIAL_LF"
if [ -f "$DIR/validate_d6_partial.bat" ]; then
    tr -d '\r' < "$DIR/validate_d6_partial.bat" > "$PARTIAL_LF"
fi
: > "$NONUNDER_LF"
if [ -f "$DIR/validate_d5_nonunder.bat" ]; then
    tr -d '\r' < "$DIR/validate_d5_nonunder.bat" > "$NONUNDER_LF"
fi
: > "$UNDER_LF"
if [ -f "$DIR/validate_d5_under.bat" ]; then
    tr -d '\r' < "$DIR/validate_d5_under.bat" > "$UNDER_LF"
fi
: > "$INNER_LF"
if [ -f "$DIR/validate_d5_inner.bat" ]; then
    tr -d '\r' < "$DIR/validate_d5_inner.bat" > "$INNER_LF"
fi

PASS=0
FAIL=0
pass_case() { echo "ok   - $1"; PASS=$((PASS + 1)); }
fail_case() { echo "FAIL - $1"; FAIL=$((FAIL + 1)); }

check_file() {
    if [ -f "$DIR/$1" ]; then
        pass_case "artifact present: $1"
    else
        fail_case "artifact missing: $1"
    fi
}

# Win9x CRLF + COMMAND.COM safety.
if awk '/\r$/{ n++; next } { bad++ } END { exit !(n > 0 && bad == 0) }' "$MAN"; then
    pass_case "manifest CRLF line endings"
else
    fail_case "manifest is not CRLF (Win9x command.com/Notepad)"
fi
if awk 'length($0) > 900 { bad = 1 } END { exit bad ? 1 : 0 }' "$MAN"; then
    pass_case "manifest lines within COMMAND.COM-safe length"
else
    fail_case "manifest has line longer than 900 chars"
fi
grep -q '^target_setup=set PRESENT_HARDWARE=win98-p4-dd7$' "$MAN_NORM" \
    && pass_case "manifest target_setup sets Win98 hardware id (no trailing space)" \
    || fail_case "manifest target_setup missing/invalid"

# Header fields (parsed from CR-stripped copy).
MAN_LABEL="$(grep -m1 '^label=' "$MAN_NORM" | cut -d= -f2-)"
MAN_SEED="$(grep -m1 '^seed=' "$MAN_NORM" | cut -d= -f2-)"
grep -q '^label=\(baseline\|shared\|final\)$' "$MAN_NORM" && pass_case "manifest label" || fail_case "manifest label"
grep -q '^seed=\(v183\|v184\|v185\)$' "$MAN_NORM" && pass_case "manifest seed" || fail_case "manifest seed"
if { [ "$MAN_LABEL" = "baseline" ] && [ "$MAN_SEED" = "v183" ]; } || \
   { [ "$MAN_LABEL" = "shared" ] && [ "$MAN_SEED" = "v184" ]; } || \
   { [ "$MAN_LABEL" = "final" ] && [ "$MAN_SEED" = "v185" ]; }; then
    pass_case "manifest label/seed pairing ($MAN_LABEL/$MAN_SEED)"
else
    fail_case "manifest label/seed pairing mismatch ($MAN_LABEL/$MAN_SEED)"
fi
grep -q '^fixed_point=f6f7fc8adecc6c38802e2acfa04000aa$' "$MAN_NORM" && pass_case "manifest fixed_point" || fail_case "manifest fixed_point"
if grep -q "^compiler=.*md5 .*fixed point verified.*seed $MAN_SEED archive md5 [0-9a-f][0-9a-f]*; lib manifest md5 [0-9a-f][0-9a-f]*.*verified against release/seed/CHANGELOG.md" "$MAN_NORM"; then
    pass_case "manifest compiler seed/lib/archive provenance verified"
else
    fail_case "manifest compiler seed/lib/archive provenance missing or unverified"
fi
grep -q '^source_head=[0-9a-f]\{40\}' "$MAN_NORM" && pass_case "manifest source_head" || fail_case "manifest source_head"
if [ "$MAN_LABEL" = "final" ]; then
    if grep -q '^kit_manifest=' "$MAN_NORM"; then
        fail_case "final manifest must not reference an embedded kit"
    else
        pass_case "final manifest has no embedded kit reference"
    fi
else
    grep -q '^kit_manifest=kit/manifest.txt$' "$MAN_NORM" && pass_case "manifest kit_manifest ref" || fail_case "manifest kit_manifest ref"
fi

# Required layout.
if [ "$MAN_LABEL" = "final" ]; then
    for f in \
        bin/z9edit_harness.exe bin/gfx_demo.exe bin/z98view.exe \
        bin/z9gb.exe bin/present_bench.exe \
        bin/undersanded/under.exe bin/undersanded/data.z98 \
        bin/undersanded/sample.txt bin/undersanded/assets/assets.man \
        bin/undersanded/assets/out/bg_a.zsp bin/undersanded/assets/audio/ambient.wav \
        data/minimal.gb fixtures/edit_smoke.z98 fixtures/img_big.png \
        README.txt validate_d5.bat validate_d5_inner.bat \
        validate_d5_nonunder.bat validate_d5_under.bat validate_d6_partial.bat; do
        check_file "$f"
    done
    if [ ! -e "$DIR/kit" ]; then
        pass_case "final package embeds no source kit"
    else
        fail_case "final package must not embed a source kit (kit/ present)"
    fi
    if [ ! -e "$DIR/bin/z9edit.exe" ]; then
        pass_case "final package is minimal benchmark runtime (no z9edit.exe)"
    else
        fail_case "final package must not include non-benchmark z9edit.exe"
    fi
    if awk '/\r$/{ n++; next } { bad++ } END { exit !(n > 0 && bad == 0) }' "$DIR/README.txt" 2>/dev/null; then
        pass_case "final README CRLF line endings"
    else
        fail_case "final README is not CRLF"
    fi
    if awk '/\r$/{ n++; next } { bad++ } END { exit !(n > 0 && bad == 0) }' "$DIR/validate_d5.bat" 2>/dev/null \
        && awk '/\r$/{ n++; next } { bad++ } END { exit !(n > 0 && bad == 0) }' "$DIR/validate_d5_inner.bat" 2>/dev/null \
        && awk '/\r$/{ n++; next } { bad++ } END { exit !(n > 0 && bad == 0) }' "$DIR/validate_d5_nonunder.bat" 2>/dev/null \
        && awk '/\r$/{ n++; next } { bad++ } END { exit !(n > 0 && bad == 0) }' "$DIR/validate_d5_under.bat" 2>/dev/null \
        && awk '/\r$/{ n++; next } { bad++ } END { exit !(n > 0 && bad == 0) }' "$DIR/validate_d6_partial.bat" 2>/dev/null; then
        pass_case "final validation scripts CRLF line endings"
    else
        fail_case "final validation script is not CRLF"
    fi
    if { grep -v '^rem ' "$DIR/validate_d5.bat"; grep -v '^rem ' "$DIR/validate_d5_inner.bat"; grep -v '^rem ' "$DIR/validate_d5_nonunder.bat"; grep -v '^rem ' "$DIR/validate_d5_under.bat"; grep -v '^rem ' "$DIR/validate_d6_partial.bat"; } \
        | grep -Eq '%ERRORLEVEL%|2>&1|&&|\|\||setlocal|exit /b'; then
        fail_case "final validation script uses cmd.exe-only syntax"
    else
        pass_case "final validation scripts are COMMAND.COM-safe"
    fi
    if grep -Eq 'if (not )?errorlevel [0-9]+ echo' "$DIR/validate_d5_inner.bat" \
        || grep -Eq 'if (not )?errorlevel [0-9]+ echo' "$DIR/validate_d5_nonunder.bat" \
        || grep -Eq 'if (not )?errorlevel [0-9]+ echo' "$DIR/validate_d5_under.bat" \
        || grep -Eq 'if (not )?errorlevel [0-9]+ echo' "$DIR/validate_d6_partial.bat"; then
        fail_case "final validation script uses IF+redirect status capture (truncates rc file)"
    else
        pass_case "final validation inner/nonunder/under/partial use goto/label status capture"
    fi
    SCRIPT_MISS=0
    grep -Fq 'command.com /E:4096 /C validate_d5_inner.bat' "$DIR/validate_d5.bat" \
        || { echo "       wrapper missing command.com /E:4096 /C inner launch"; SCRIPT_MISS=$((SCRIPT_MISS + 1)); }
    for flag in --d3d7-align --d3d7-cell-check --d3d7-pixel-check \
        --d3d7-px-wrapper-check --d3d7-scroll-check --shared-test; do
        grep -Fq -- "$flag" "$DIR/validate_d5_inner.bat" || {
            echo "       validation inner missing $flag"
            SCRIPT_MISS=$((SCRIPT_MISS + 1))
        }
    done
    for req in \
        'set PRESENT_HARDWARE=win98-p4-dd7' \
        'set Z98_GFX_D3D7_DIAG=1' \
        'set Z98_GFX_PRESENTER=auto' \
        'set Z98_GFX_SOFTWARE=0' \
        'set Z98_GFX_PRESENTER=glyph' \
        'set Z98_GFX_SOFTWARE=1' \
        'set Z98_GFX_PRESENTER=memory' \
        'if errorlevel 1 goto f1' \
        'echo OK > d5_out\align_rc.txt' \
        'echo FAIL > d5_out\align_rc.txt' \
        'set Z98_UNDER_DIAG=1' \
        'if exist under_boot.txt del under_boot.txt' \
        'if exist under_crash.txt del under_crash.txt' \
        'if exist under_boot.txt copy under_boot.txt d5_out\under_boot.txt' \
        'if exist under_crash.txt copy under_crash.txt d5_out\under_crash.txt' \
        'set Z98_UNDER_DIAG=0'; do
        grep -Fq -- "$req" "$DIR/validate_d5_inner.bat" || {
            echo "       validation inner missing required line: $req"
            SCRIPT_MISS=$((SCRIPT_MISS + 1))
        }
    done
    grep -Fq 'Dr Watson is optional if present' "$DIR/validate_d5_inner.bat" || {
        echo "       validation inner missing optional Dr Watson wording"
        SCRIPT_MISS=$((SCRIPT_MISS + 1))
    }
    grep -Fq 'under.exe itself writes under_boot.txt' "$DIR/validate_d5_inner.bat" || {
        echo "       validation inner missing under.exe boot/crash write wording"
        SCRIPT_MISS=$((SCRIPT_MISS + 1))
    }
    if grep -Fq 'MANUAL PREFLIGHT: start DRWATSON.EXE manually now' "$DIR/validate_d5_inner.bat" \
        || grep -Fq 'Ensure C:\WINDOWS\DRWATSON\ is writable.' "$DIR/validate_d5_inner.bat"; then
        echo "       validation inner retains mandatory Dr Watson preflight"
        SCRIPT_MISS=$((SCRIPT_MISS + 1))
    fi
    for flag in --d3d7-align --d3d7-cell-check --d3d7-px-wrapper-check; do
        grep -Fq -- "$flag" "$DIR/validate_d6_partial.bat" || {
            echo "       D6 partial validation script missing $flag"
            SCRIPT_MISS=$((SCRIPT_MISS + 1))
        }
    done
    for req in \
        'set PRESENT_HARDWARE=win98-p4-dd7' \
        'set Z98_GFX_D3D7_DIAG=1' \
        'set Z98_GFX_PRESENTER=auto' \
        'set Z98_GFX_SOFTWARE=0' \
        'set Z98_GFX_FORCE_DDRAW=0' \
        'set Z98_GFX_FORCE_TEXT_FALLBACK=0' \
        'set Z98_GFX_NO_GLYPH_CACHE=0' \
        'set Z98_D3D7_ALPHA_BLEND_DIAG=0' \
        'set Z98_D3D7_ALPHA_BLEND_DIAG=1' \
        'echo PRESENT_HARDWARE=%PRESENT_HARDWARE% > d5_out\d6_env.txt' \
        'echo Z98_GFX_D3D7_DIAG=%Z98_GFX_D3D7_DIAG% >> d5_out\d6_env.txt' \
        'echo Z98_GFX_PRESENTER=%Z98_GFX_PRESENTER% >> d5_out\d6_env.txt' \
        'echo Z98_GFX_SOFTWARE=%Z98_GFX_SOFTWARE% >> d5_out\d6_env.txt' \
        'echo Z98_GFX_FORCE_DDRAW=%Z98_GFX_FORCE_DDRAW% >> d5_out\d6_env.txt' \
        'echo Z98_GFX_FORCE_TEXT_FALLBACK=%Z98_GFX_FORCE_TEXT_FALLBACK% >> d5_out\d6_env.txt' \
        'echo Z98_GFX_NO_GLYPH_CACHE=%Z98_GFX_NO_GLYPH_CACHE% >> d5_out\d6_env.txt' \
        'echo Z98_D3D7_ALPHA_BLEND_DIAG=%Z98_D3D7_ALPHA_BLEND_DIAG% >> d5_out\d6_env.txt' \
        'echo Z98_D3D7_ALPHA_BLEND_DIAG=1 >> d5_out\d6_env.txt' \
        'bin\present_bench.exe --d3d7-align > d5_out\d6_align.txt' \
        'bin\present_bench.exe --d3d7-align > d5_out\d6_align_blend.txt' \
        'bin\present_bench.exe --d3d7-cell-check > d5_out\d6_cell_blend.txt' \
        'bin\present_bench.exe --d3d7-px-wrapper-check > d5_out\d6_wrapper.txt' \
        'if errorlevel 1 goto f1' \
        'if errorlevel 1 goto f2' \
        'if errorlevel 1 goto f3' \
        'if errorlevel 1 goto f4' \
        'echo OK > d5_out\d6_align_rc.txt' \
        'echo FAIL > d5_out\d6_align_rc.txt' \
        'echo OK > d5_out\d6_align_blend_rc.txt' \
        'echo FAIL > d5_out\d6_align_blend_rc.txt' \
        'echo OK > d5_out\d6_cell_blend_rc.txt' \
        'echo FAIL > d5_out\d6_cell_blend_rc.txt' \
        'echo OK > d5_out\d6_wrapper_rc.txt' \
        'echo FAIL > d5_out\d6_wrapper_rc.txt' \
        'set PRESENT_HARDWARE=' \
        'set Z98_GFX_D3D7_DIAG=0'; do
        grep -Fq -- "$req" "$PARTIAL_LF" || {
            echo "       D6 partial validation script missing required line: $req"
            SCRIPT_MISS=$((SCRIPT_MISS + 1))
        }
    done
    if grep -Eq 'under\.exe|undersanded|Z98_UNDER_DIAG|under_diag|under_boot|under_crash' "$PARTIAL_LF"; then
        fail_case "D6 partial validation script must not reference undersanded/under diagnostics"
    else
        pass_case "D6 partial validation script has no undersanded/under commands or outputs"
    fi
    if grep -Eq 'under\.exe|undersanded|Z98_UNDER_DIAG|under_diag|under_boot|under_crash' "$NONUNDER_LF"; then
        fail_case "final non-under validation script must not reference undersanded/under diagnostics"
    else
        pass_case "final non-under validation script has no undersanded/under commands or outputs"
    fi
    UNDER_MISS=0
    for req in \
        'if not exist d5_out mkdir d5_out' \
        'set PRESENT_HARDWARE=win98-p4-dd7' \
        'set Z98_GFX_D3D7_DIAG=1' \
        'set Z98_GFX_PRESENTER=auto' \
        'set Z98_GFX_SOFTWARE=0' \
        'set Z98_GFX_FORCE_DDRAW=0' \
        'set Z98_GFX_FORCE_TEXT_FALLBACK=0' \
        'set Z98_GFX_NO_GLYPH_CACHE=0' \
        'set Z98_UNDER_DIAG=1' \
        'if exist under_boot.txt del under_boot.txt' \
        'if exist under_crash.txt del under_crash.txt' \
        'bin\undersanded\under.exe --present-bench --windowed --mode shared --scenario all --frames 30 --verify > d5_out\undersanded_cell.txt' \
        'if errorlevel 1 goto f1' \
        'echo OK > d5_out\undersanded_cell_rc.txt' \
        'echo FAIL > d5_out\undersanded_cell_rc.txt' \
        'if exist under_boot.txt copy under_boot.txt d5_out\under_boot.txt' \
        'if exist under_crash.txt copy under_crash.txt d5_out\under_crash.txt' \
        'set PRESENT_HARDWARE=' \
        'set Z98_GFX_D3D7_DIAG=0' \
        'set Z98_GFX_PRESENTER=auto' \
        'set Z98_GFX_SOFTWARE=0' \
        'set Z98_GFX_FORCE_DDRAW=0' \
        'set Z98_GFX_FORCE_TEXT_FALLBACK=0' \
        'set Z98_GFX_NO_GLYPH_CACHE=0' \
        'set Z98_UNDER_DIAG=0'; do
        grep -Fq -- "$req" "$UNDER_LF" || {
            echo "       under validation script missing required line: $req"
            UNDER_MISS=$((UNDER_MISS + 1))
        }
    done
    grep -Fq 'WARNING: under.exe crash risk' "$UNDER_LF" || {
        echo "       under validation script missing crash-risk warning"
        UNDER_MISS=$((UNDER_MISS + 1))
    }
    grep -Fq 'Dr Watson is optional if present' "$UNDER_LF" || {
        echo "       under validation script missing optional Dr Watson wording"
        UNDER_MISS=$((UNDER_MISS + 1))
    }
    grep -Fq 'under.exe itself writes under_boot.txt' "$UNDER_LF" || {
        echo "       under validation script missing under.exe boot/crash write wording"
        UNDER_MISS=$((UNDER_MISS + 1))
    }
    if grep -Fq 'MANUAL PREFLIGHT: start DRWATSON.EXE manually now' "$UNDER_LF" \
        || grep -Fq 'Ensure C:\WINDOWS\DRWATSON\ is writable.' "$UNDER_LF"; then
        echo "       under validation script retains mandatory Dr Watson preflight"
        UNDER_MISS=$((UNDER_MISS + 1))
    fi
    grep -nx -F 'pause' "$UNDER_LF" >/dev/null || {
        echo "       under validation script missing manual pause"
        UNDER_MISS=$((UNDER_MISS + 1))
    }
    UNDER_BIN_COUNT="$(grep -c '^bin\\' "$UNDER_LF")"
    if [ "$UNDER_BIN_COUNT" -ne 1 ] \
        || ! grep -Fq 'bin\undersanded\under.exe --present-bench --windowed --mode shared --scenario all --frames 30 --verify > d5_out\undersanded_cell.txt' "$UNDER_LF"; then
        echo "       under validation script must run only the under command"
        UNDER_MISS=$((UNDER_MISS + 1))
    fi
    U_UNDER_LINE="$(grep -n '^bin\\undersanded\\under.exe --present-bench' "$UNDER_LF" | head -1 | cut -d: -f1)"
    U_ON_LINE="$(grep -n -x -F 'set Z98_UNDER_DIAG=1' "$UNDER_LF" | head -1 | cut -d: -f1)"
    U_DEL_LINE="$(grep -n -x -F 'if exist under_boot.txt del under_boot.txt' "$UNDER_LF" | head -1 | cut -d: -f1)"
    U_DEL_CRASH_LINE="$(grep -n -x -F 'if exist under_crash.txt del under_crash.txt' "$UNDER_LF" | head -1 | cut -d: -f1)"
    U_PAUSE_LINE="$(grep -n -x -F 'pause' "$UNDER_LF" | head -1 | cut -d: -f1)"
    U_COPY_LINE="$(grep -n -x -F 'if exist under_boot.txt copy under_boot.txt d5_out\under_boot.txt' "$UNDER_LF" | head -1 | cut -d: -f1)"
    U_COPY_CRASH_LINE="$(grep -n -x -F 'if exist under_crash.txt copy under_crash.txt d5_out\under_crash.txt' "$UNDER_LF" | head -1 | cut -d: -f1)"
    U_OFF_LINE="$(awk -v u="${U_UNDER_LINE:-0}" 'NR > u && $0 == "set Z98_UNDER_DIAG=0" { print NR; exit }' "$UNDER_LF")"
    if [ -z "$U_UNDER_LINE" ] || [ -z "$U_ON_LINE" ] || [ -z "$U_DEL_LINE" ] \
        || [ -z "$U_DEL_CRASH_LINE" ] \
        || [ -z "$U_PAUSE_LINE" ] || [ -z "$U_COPY_LINE" ] || [ -z "$U_COPY_CRASH_LINE" ] \
        || [ -z "$U_OFF_LINE" ] \
        || [ "$U_ON_LINE" -ge "$U_UNDER_LINE" ] || [ "$U_DEL_LINE" -ge "$U_UNDER_LINE" ] \
        || [ "$U_DEL_CRASH_LINE" -ge "$U_UNDER_LINE" ] \
        || [ "$U_PAUSE_LINE" -ge "$U_UNDER_LINE" ] || [ "$U_COPY_LINE" -le "$U_UNDER_LINE" ] \
        || [ "$U_COPY_CRASH_LINE" -le "$U_UNDER_LINE" ] \
        || [ "$U_OFF_LINE" -le "$U_COPY_LINE" ] || [ "$U_OFF_LINE" -le "$U_COPY_CRASH_LINE" ]; then
        echo "       under validation script preflight/run/copy/reset order invalid"
        UNDER_MISS=$((UNDER_MISS + 1))
    fi
    if [ "$UNDER_MISS" -eq 0 ]; then
        pass_case "final under validation script has optional Dr Watson preflight, Z98_UNDER_DIAG marker/crash copy, under-only run, and env reset"
    else
        fail_case "final under validation script gaps: $UNDER_MISS"
    fi
    if [ "$SCRIPT_MISS" -eq 0 ]; then
        pass_case "final validation script covers required D5 matrix/D6 partial/env/rc capture"
    else
        fail_case "final validation script gaps: $SCRIPT_MISS"
    fi
    UNDER_LINE="$(grep -n '^bin\\undersanded\\under.exe --present-bench' "$DIR/validate_d5_inner.bat" | head -1 | cut -d: -f1)"
    OTHER_LAST="$(grep -n '^bin\\' "$DIR/validate_d5_inner.bat" | grep -v 'undersanded' | tail -1 | cut -d: -f1)"
    RESET_LAST="$(grep -n -F 'set Z98_GFX_NO_GLYPH_CACHE=0' "$DIR/validate_d5_inner.bat" | tail -1 | cut -d: -f1)"
    INNER_ON="$(grep -n -x -F 'set Z98_UNDER_DIAG=1' "$INNER_LF" | head -1 | cut -d: -f1)"
    INNER_DEL="$(grep -n -x -F 'if exist under_boot.txt del under_boot.txt' "$INNER_LF" | head -1 | cut -d: -f1)"
    INNER_DEL_CRASH="$(grep -n -x -F 'if exist under_crash.txt del under_crash.txt' "$INNER_LF" | head -1 | cut -d: -f1)"
    INNER_PAUSE="$(grep -n -x -F 'pause' "$INNER_LF" | head -1 | cut -d: -f1)"
    INNER_COPY="$(grep -n -x -F 'if exist under_boot.txt copy under_boot.txt d5_out\under_boot.txt' "$INNER_LF" | head -1 | cut -d: -f1)"
    INNER_COPY_CRASH="$(grep -n -x -F 'if exist under_crash.txt copy under_crash.txt d5_out\under_crash.txt' "$INNER_LF" | head -1 | cut -d: -f1)"
    INNER_OFF="$(awk -v u="${UNDER_LINE:-0}" 'NR > u && $0 == "set Z98_UNDER_DIAG=0" { print NR; exit }' "$INNER_LF")"
    if [ -n "$UNDER_LINE" ] && [ -n "$OTHER_LAST" ] && [ -n "$RESET_LAST" ] \
        && [ -n "$INNER_ON" ] && [ -n "$INNER_DEL" ] && [ -n "$INNER_DEL_CRASH" ] \
        && [ -n "$INNER_PAUSE" ] && [ -n "$INNER_COPY" ] && [ -n "$INNER_COPY_CRASH" ] \
        && [ -n "$INNER_OFF" ] \
        && [ "$UNDER_LINE" -gt "$OTHER_LAST" ] && [ "$UNDER_LINE" -gt "$RESET_LAST" ] \
        && [ "$INNER_ON" -lt "$UNDER_LINE" ] && [ "$INNER_DEL" -lt "$UNDER_LINE" ] \
        && [ "$INNER_DEL_CRASH" -lt "$UNDER_LINE" ] && [ "$INNER_PAUSE" -lt "$UNDER_LINE" ] \
        && [ "$INNER_COPY" -gt "$UNDER_LINE" ] && [ "$INNER_COPY_CRASH" -gt "$UNDER_LINE" ] \
        && [ "$INNER_OFF" -gt "$INNER_COPY" ] && [ "$INNER_OFF" -gt "$INNER_COPY_CRASH" ]; then
        pass_case "final validation undersanded test runs last after env reset with marker/crash copies"
    else
        fail_case "final validation undersanded test is not last after env reset"
    fi
    P_ALIGN="$(grep -n -F 'bin\present_bench.exe --d3d7-align > d5_out\d6_align.txt' "$PARTIAL_LF" | head -1 | cut -d: -f1)"
    P_INIT_OFF="$(grep -n -x -F 'set Z98_D3D7_ALPHA_BLEND_DIAG=0' "$PARTIAL_LF" | head -1 | cut -d: -f1)"
    P_ON="$(grep -n -x -F 'set Z98_D3D7_ALPHA_BLEND_DIAG=1' "$PARTIAL_LF" | head -1 | cut -d: -f1)"
    P_ALIGN_BLEND="$(grep -n -F 'bin\present_bench.exe --d3d7-align > d5_out\d6_align_blend.txt' "$PARTIAL_LF" | head -1 | cut -d: -f1)"
    P_CELL_BLEND="$(grep -n -F 'bin\present_bench.exe --d3d7-cell-check > d5_out\d6_cell_blend.txt' "$PARTIAL_LF" | head -1 | cut -d: -f1)"
    P_MID_OFF="$(awk -v c="$P_CELL_BLEND" 'NR > c && $0 == "set Z98_D3D7_ALPHA_BLEND_DIAG=0" { print NR; exit }' "$PARTIAL_LF")"
    P_WRAPPER="$(grep -n -F 'bin\present_bench.exe --d3d7-px-wrapper-check > d5_out\d6_wrapper.txt' "$PARTIAL_LF" | head -1 | cut -d: -f1)"
    RESET_BAD=0
    for r in \
        'set PRESENT_HARDWARE=' \
        'set Z98_GFX_D3D7_DIAG=0' \
        'set Z98_GFX_PRESENTER=auto' \
        'set Z98_GFX_SOFTWARE=0' \
        'set Z98_GFX_FORCE_DDRAW=0' \
        'set Z98_GFX_FORCE_TEXT_FALLBACK=0' \
        'set Z98_GFX_NO_GLYPH_CACHE=0' \
        'set Z98_D3D7_ALPHA_BLEND_DIAG=0'; do
        RL="$(grep -n -x -F "$r" "$PARTIAL_LF" | tail -1 | cut -d: -f1)"
        if [ -z "$RL" ] || [ -z "$P_WRAPPER" ] || [ "$RL" -le "$P_WRAPPER" ]; then
            RESET_BAD=$((RESET_BAD + 1))
        fi
    done
    if [ -n "$P_ALIGN" ] && [ -n "$P_INIT_OFF" ] && [ -n "$P_ON" ] \
        && [ -n "$P_ALIGN_BLEND" ] && [ -n "$P_CELL_BLEND" ] && [ -n "$P_MID_OFF" ] \
        && [ -n "$P_WRAPPER" ] && [ "$RESET_BAD" -eq 0 ] \
        && [ "$P_INIT_OFF" -lt "$P_ALIGN" ] && [ "$P_ALIGN" -lt "$P_ON" ] \
        && [ "$P_ON" -lt "$P_ALIGN_BLEND" ] && [ "$P_ALIGN_BLEND" -lt "$P_CELL_BLEND" ] \
        && [ "$P_CELL_BLEND" -lt "$P_MID_OFF" ] && [ "$P_MID_OFF" -lt "$P_WRAPPER" ]; then
        pass_case "D6 partial diagnostics run align, blend enable align/cell, blend disable wrapper, then reset env"
    else
        fail_case "D6 partial diagnostics order or env reset check failed"
    fi
else
    for f in \
        bin/z9edit.exe bin/z9edit_harness.exe bin/gfx_demo.exe bin/z98view.exe \
        bin/z9gb.exe bin/present_bench.exe \
        bin/undersanded/under.exe bin/undersanded/data.z98 \
        bin/undersanded/sample.txt bin/undersanded/assets/assets.man \
        bin/undersanded/assets/out/bg_a.zsp bin/undersanded/assets/audio/ambient.wav \
        data/minimal.gb fixtures/edit_smoke.z98 fixtures/img_big.png \
        kit/README.txt kit/cookbook.md kit/manifest.txt; do
        check_file "$f"
    done

    # Kit manifest must list 20 prebuilt apps and every prebuilt exe must exist.
    KITMAN="$DIR/kit/manifest.txt"
    if [ -f "$KITMAN" ]; then
        KIT_ROWS="$(awk -F'|' '!/^#/ && NF >= 6 {n++} END{print n+0}' "$KITMAN")"
        if [ "$KIT_ROWS" -eq 20 ]; then
            pass_case "kit manifest has 20 apps"
        else
            fail_case "kit manifest app count=$KIT_ROWS (want 20)"
        fi
        KIT_MISSING=0
        while IFS='|' read -r app milestone entry prebuilt rest; do
            case "$app" in ''|'#'*) continue ;; esac
            [ -f "$DIR/kit/$prebuilt" ] || KIT_MISSING=$((KIT_MISSING + 1))
        done < "$KITMAN"
        if [ "$KIT_MISSING" -eq 0 ]; then
            pass_case "kit prebuilt executables present"
        else
            fail_case "kit prebuilt executables missing: $KIT_MISSING"
        fi
    fi
fi

# sha256 coverage: every file except manifest.txt appears exactly once with a
# matching hash, and no manifest hash entry points at a missing file.
HASH_LIST="$(mktemp)"
ACTUAL_LIST="$(mktemp)"
grep -E '^[0-9a-f]{64}  ' "$MAN_NORM" > "$HASH_LIST" || true
if [ -s "$HASH_LIST" ]; then
    if ( cd "$DIR" && sha256sum -c "$HASH_LIST" ) >/dev/null 2>&1; then
        pass_case "manifest sha256 checksums match files"
    else
        fail_case "manifest sha256 checksum mismatch"
    fi
else
    fail_case "manifest has no sha256 entries"
fi
( cd "$DIR" && find . -type f ! -path './manifest.txt' -printf '%P\n' | LC_ALL=C sort ) > "$ACTUAL_LIST"
grep -E '^[0-9a-f]{64}  ' "$MAN_NORM" | awk '{print $2}' | LC_ALL=C sort > "$HASH_LIST.paths"
if cmp -s "$ACTUAL_LIST" "$HASH_LIST.paths"; then
    pass_case "manifest covers every package file except manifest.txt"
else
    fail_case "manifest file list mismatch (missing/extra paths)"
    diff -u "$ACTUAL_LIST" "$HASH_LIST.paths" | sed -n '1,40p' | sed 's/^/       /'
fi
rm -f "$HASH_LIST" "$ACTUAL_LIST" "$HASH_LIST.paths"

# Command contract: required app/scenario/mode/display forms, Win98 target
# hardware id, no host-wine command mislabeled as target. Baseline packages
# freeze legacy commands; shared/final packages freeze shared-mode commands.
CMD_MODE="legacy"
[ "$MAN_LABEL" = "shared" ] && CMD_MODE="shared"
[ "$MAN_LABEL" = "final" ] && CMD_MODE="shared"
CMD_TMP="$(mktemp)"
grep '^command=' "$MAN_NORM" > "$CMD_TMP" || true
require_cmd() {
    app="$1"; sc="$2"; mode="$3"; disp="$4"
    if awk -F'|' -v a="$app" -v s="$sc" -v m="$mode" -v d="$disp" '
        $1 == "command=" a && $2 == s && $3 == m && $4 == d { found = 1 }
        END { exit found ? 0 : 1 }' "$CMD_TMP"; then
        return 0
    fi
    return 1
}
require_cmd_sub() {
    app="$1"; sc="$2"; mode="$3"; needle="$4"
    if awk -F'|' -v a="$app" -v s="$sc" -v m="$mode" -v n="$needle" '
        $1 == "command=" a && $2 == s && $3 == m && index($5, n) { found = 1 }
        END { exit found ? 0 : 1 }' "$CMD_TMP"; then
        return 0
    fi
    return 1
}
CMD_MISS=0
if [ "$MAN_LABEL" = "final" ]; then
    for flag in d3d7_align d3d7_cell_check d3d7_pixel_check \
        d3d7_px_wrapper_check d3d7_scroll_check; do
        require_cmd present_bench "$flag" "$CMD_MODE" windowed || {
            echo "       missing command present_bench|$flag|$CMD_MODE|windowed"
            CMD_MISS=$((CMD_MISS+1))
        }
    done
    for sc in cell_typing cell_mouse_move cell_scroll cell_theme cell_idle; do
        require_cmd z9edit "$sc" "$CMD_MODE" windowed || { echo "       missing command z9edit|$sc|$CMD_MODE|windowed"; CMD_MISS=$((CMD_MISS+1)); }
    done
    for sc in cell_full cell_idle; do
        require_cmd gfx_demo "$sc" "$CMD_MODE" windowed || { echo "       missing command gfx_demo|$sc|$CMD_MODE|windowed"; CMD_MISS=$((CMD_MISS+1)); }
    done
    for sc in pixel_pan pixel_scale; do
        require_cmd z98view "$sc" "$CMD_MODE" windowed || { echo "       missing command z98view|$sc|$CMD_MODE|windowed"; CMD_MISS=$((CMD_MISS+1)); }
    done
    for sc in cell_typing cell_full; do
        require_cmd undersanded "$sc" "$CMD_MODE" windowed || { echo "       missing command undersanded|$sc|$CMD_MODE|windowed"; CMD_MISS=$((CMD_MISS+1)); }
    done
    for scale in 1 2 3 4; do
        if awk -F'|' -v s="pixel_scale" -v sc="$scale" -v m="$CMD_MODE" '
            $1 == "command=z9gb" && $2 == s && $3 == m && $4 == "windowed" && index($5, "--scale " sc) { found = 1 }
            END { exit found ? 0 : 1 }' "$CMD_TMP"; then
            :
        else
            echo "       missing command z9gb|pixel_scale|$CMD_MODE|windowed scale=$scale"
            CMD_MISS=$((CMD_MISS+1))
        fi
    done
    require_cmd present_bench all "$CMD_MODE" headless || { echo "       missing command present_bench|all|$CMD_MODE|headless"; CMD_MISS=$((CMD_MISS+1)); }
    require_cmd present_bench all "$CMD_MODE" windowed || { echo "       missing command present_bench|all|$CMD_MODE|windowed"; CMD_MISS=$((CMD_MISS+1)); }
    for p in d3d7 glyph gdi; do
        require_cmd_sub present_bench all "$CMD_MODE" "--presenter $p" || {
            echo "       missing command present_bench|all|$CMD_MODE ... --presenter $p"
            CMD_MISS=$((CMD_MISS+1))
        }
    done
    require_cmd gfx_demo shared_test "$CMD_MODE" windowed || { echo "       missing command gfx_demo|shared_test|$CMD_MODE|windowed"; CMD_MISS=$((CMD_MISS+1)); }
else
    for sc in cell_typing cell_mouse_move cell_scroll cell_theme cell_idle; do
        require_cmd z9edit "$sc" "$CMD_MODE" headless || { echo "       missing command z9edit|$sc|$CMD_MODE|headless"; CMD_MISS=$((CMD_MISS+1)); }
        require_cmd z9edit "$sc" "$CMD_MODE" windowed || { echo "       missing command z9edit|$sc|$CMD_MODE|windowed"; CMD_MISS=$((CMD_MISS+1)); }
    done
    for sc in cell_full cell_idle; do
        require_cmd gfx_demo "$sc" "$CMD_MODE" headless || { echo "       missing command gfx_demo|$sc|$CMD_MODE|headless"; CMD_MISS=$((CMD_MISS+1)); }
        require_cmd gfx_demo "$sc" "$CMD_MODE" windowed || { echo "       missing command gfx_demo|$sc|$CMD_MODE|windowed"; CMD_MISS=$((CMD_MISS+1)); }
    done
    for sc in pixel_pan pixel_scale; do
        require_cmd z98view "$sc" "$CMD_MODE" windowed || { echo "       missing command z98view|$sc|$CMD_MODE|windowed"; CMD_MISS=$((CMD_MISS+1)); }
    done
    for sc in cell_typing cell_full; do
        require_cmd undersanded "$sc" "$CMD_MODE" windowed || { echo "       missing command undersanded|$sc|$CMD_MODE|windowed"; CMD_MISS=$((CMD_MISS+1)); }
    done
    for scale in 1 2 3 4; do
        if awk -F'|' -v s="pixel_scale" -v sc="$scale" -v m="$CMD_MODE" '
            $1 == "command=z9gb" && $2 == s && $3 == m && $4 == "windowed" && index($5, "--scale " sc) { found = 1 }
            END { exit found ? 0 : 1 }' "$CMD_TMP"; then
            :
        else
            echo "       missing command z9gb|pixel_scale|$CMD_MODE|windowed scale=$scale"
            CMD_MISS=$((CMD_MISS+1))
        fi
    done
    for sc in pixel_scale; do
        require_cmd present_bench all "$CMD_MODE" headless || { echo "       missing command present_bench|all|$CMD_MODE|headless"; CMD_MISS=$((CMD_MISS+1)); }
        require_cmd present_bench all "$CMD_MODE" windowed || { echo "       missing command present_bench|all|$CMD_MODE|windowed"; CMD_MISS=$((CMD_MISS+1)); }
    done
fi
if [ "$CMD_MISS" -eq 0 ]; then
    pass_case "manifest has required app/scenario commands"
else
    fail_case "manifest command gaps: $CMD_MISS"
fi

# Target commands must be direct COMMAND.COM-safe executable invocations;
# hardware id is set by target_setup=, never inline set&&cmd; no host wine.
if [ -s "$CMD_TMP" ] && awk -F'|' '
    NF != 5 { bad = 1 }
    $5 !~ /^bin\\/ { bad = 1 }
    $5 ~ /[&|<>^%]/ { bad = 1 }
    $5 ~ /(^|[ ;])(set|setlocal|call|if|for|goto|exit)([ ;]|$)/ { bad = 1 }
    $5 ~ /(^|[;&| ])wine([ .]|$)/ { bad = 1 }
    END { exit bad ? 1 : 0 }' "$CMD_TMP"; then
    pass_case "target commands are direct COMMAND.COM-safe invocations (no cmd syntax/host wine)"
else
    fail_case "target command syntax is not COMMAND.COM-safe or mislabels host wine"
fi
if grep -v '^#' "$MAN_NORM" | grep -q 'wine '; then
    fail_case "non-comment manifest line invokes host wine"
else
    pass_case "host wine commands are comment-only"
fi
rm -f "$CMD_TMP"

# Every package executable must pass the closed-world Win9x import gate.
CHECK="$(cd "$(dirname "$0")" && pwd)/check_win9x_imports.sh"
IMPORT_BAD=0
if [ "$MAN_LABEL" = "final" ]; then
    FIND_ROOTS="bin"
else
    FIND_ROOTS="bin kit/prebuilt"
fi
for exe in $(cd "$DIR" && find $FIND_ROOTS -name '*.exe' -type f 2>/dev/null | LC_ALL=C sort); do
    if ! bash "$CHECK" "$DIR/$exe" 9x >/dev/null 2>&1; then
        echo "       Win9x import gate failed: $exe"
        IMPORT_BAD=$((IMPORT_BAD + 1))
    fi
done
if [ "$IMPORT_BAD" -eq 0 ]; then
    pass_case "Win9x import gate on all package executables"
else
    fail_case "Win9x import gate failed for $IMPORT_BAD executable(s)"
fi

echo
echo "== verify_ddraw_stop_package summary: $PASS passed, $FAIL failed =="
[ "$FAIL" -eq 0 ] || { echo "VERIFY_DDRAW_STOP_PACKAGE FAIL"; exit 1; }
echo "VERIFY_DDRAW_STOP_PACKAGE PASS"
exit 0
