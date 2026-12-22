#!/bin/sh
# verify_ddraw_stop_package.sh - verify a DDraw STOP package against the
# baseline/shared manifest contract (Task E3).
#
# Usage: bash scripts/win32_cross/verify_ddraw_stop_package.sh <package_dir>
#
# Checks: manifest header fields, complete sha256 file coverage (every file
# except manifest.txt), required binaries/fixtures/assets/kit, all required
# Win98 target command forms (no host wine mislabeled), and kit manifest shape.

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
trap 'rm -f "$MAN_NORM"' EXIT
tr -d '\r' < "$MAN" > "$MAN_NORM"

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
grep -q '^label=\(baseline\|shared\)$' "$MAN_NORM" && pass_case "manifest label" || fail_case "manifest label"
grep -q '^seed=\(v183\|v184\)$' "$MAN_NORM" && pass_case "manifest seed" || fail_case "manifest seed"
if { [ "$MAN_LABEL" = "baseline" ] && [ "$MAN_SEED" = "v183" ]; } || \
   { [ "$MAN_LABEL" = "shared" ] && [ "$MAN_SEED" = "v184" ]; }; then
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
grep -q '^kit_manifest=kit/manifest.txt$' "$MAN_NORM" && pass_case "manifest kit_manifest ref" || fail_case "manifest kit_manifest ref"

# Required layout.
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
# freeze legacy commands; shared packages freeze shared-mode commands.
CMD_MODE="legacy"
[ "$MAN_LABEL" = "shared" ] && CMD_MODE="shared"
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
CMD_MISS=0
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
for exe in $(cd "$DIR" && find bin kit/prebuilt -name '*.exe' -type f 2>/dev/null | LC_ALL=C sort); do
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
