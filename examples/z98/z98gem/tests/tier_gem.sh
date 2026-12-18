#!/bin/sh
# tier_gem.sh -- recorded cross/Wine tier for examples/z98/z98gem (Task 16).
#
# Builds production z98gem, the test-only fixture recorder, and the replay
# harness (tests/gem_replay.zig importing production modules) with the v176
# seed compiler, rebuilds the recorded TLS server flight from the deterministic
# test ClientHello, verifies the committed server.bin/known_hosts.ini are
# byte-stable, then cross-builds no-CRT Win32 PE32 images and replays fixed
# UiEvents through the harness under Wine. Xvfb is brought up for the same
# Windows-hosted run. Production binary is checked to reject removed test
# flags without changing the baseline case count.
#
# Coverage:
#   TOFU unknown/match/mismatch/CHANGED, expired continuation, pin persistence,
#   same-host/different-port pins, header classes 1x..6x, distinct Gemini
#   status 60 (client certificate required), 5-hop redirect cap and
#   loop detection, text/gemini render, Enter link navigation, Ctrl+1..9,
#   back/forward, bookmark, save body, status fields, body-to-EOF, truncation.
#
# No live network. No real Win98 hardware claim; Wine/Xvfb is Linux evidence.
#
# Env: ZIG  v176 seed-built zig1 (default /tmp/p5m4d_t14b_work/zig1_5_clean)
#      OUT  scratch dir (default /tmp/p5m4d_t16_gem)

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$APP_DIR/../../.." && pwd)"
ZIG="${ZIG:-/tmp/p5m4d_t14b_work/zig1_5_clean}"
OUT="${OUT:-/tmp/p5m4d_t16_gem}"
ENTRY="examples/z98/z98gem/main.zig"
GEN_ENTRY="examples/z98/z98gem/tests/gem_test.zig"
REPLAY_ENTRY="examples/z98/z98gem/tests/gem_replay.zig"
FIX="$APP_DIR/tests/fixtures"
CROSS="$ROOT/scripts/win32_cross/cross_nocrt.sh"
GATE="$ROOT/scripts/win32_cross/check_win9x_imports.sh"
EXE="$OUT/z98gem.exe"
REPLAY_EXE="$OUT/z98gem_replay.exe"
GEN="$OUT/gen/gem_test"
REGEN="$OUT/regen"
WINEPREFIX="${WINEPREFIX:-$OUT/wineprefix}"
export WINEPREFIX
export WINEARCH=win32
export WINEDEBUG="${WINEDEBUG:--all}"

PASSES=0
FAILS=0
XVFB_PID=""

pass_case() { echo "ok   - $1"; PASSES=$((PASSES + 1)); }
fail_case() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }
finish() {
    echo
    echo "== tier_gem summary: $PASSES passed, $FAILS failed =="
    if [ "$FAILS" -ne 0 ]; then
        echo "TIER_GEM FAIL"
        exit 1
    fi
    echo "TIER_GEM PASS"
    exit 0
}
cleanup() {
    if [ -n "$XVFB_PID" ]; then kill "$XVFB_PID" 2>/dev/null || true; fi
    wineserver -k >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

if [ ! -f "$APP_DIR/main.zig" ]; then
    echo "FAIL: missing app: $APP_DIR/main.zig"
    echo "TIER_GEM FAIL"
    exit 1
fi
if [ ! -x "$ZIG" ]; then
    echo "FAIL: compiler not found: $ZIG"
    echo "      build it: bash scripts/seed/build_from_seed.sh release/seed/zig1-seed.tgz /tmp/p5m4d_t14b_work"
    exit 1
fi
for tool in i686-w64-mingw32-gcc i686-w64-mingw32-objdump wine Xvfb xdpyinfo cmp grep; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "FAIL: required host tool not found: $tool"
        exit 1
    fi
done

rm -rf "$OUT"
mkdir -p "$OUT/gen" "$OUT/regen" "$OUT/cases"
cd "$ROOT" || exit 1

# ---------------------------------------------------------------------------
# Inputs: deterministic events. The app accepts an initial URL so the address
# bar is populated; events then drive focus, links, chords, history and saves.
# ---------------------------------------------------------------------------
EV_ACCEPT="$OUT/cases/accept.events"
cat >"$EV_ACCEPT" <<'EOF'
# accept the top modal default button
key 12 0 13 0 0 0 0 0 0 0 0 100 40
EOF

EV_IDLE="$OUT/cases/idle.events"
cat >"$EV_IDLE" <<'EOF'
# no input
EOF

EV_NAV="$OUT/cases/nav.events"
cat >"$EV_NAV" <<'EOF'
# document pane focus; Ctrl+1..9, Alt+Left/Right
focus_in 2 0 0 0 0 0 0 0 0 0 0 100 40
key 2 0 49 2 0 0 0 0 0 0 0 100 40
key 2 0 256 4 0 0 0 0 0 0 0 100 40
key 2 0 50 2 0 0 0 0 0 0 0 100 40
key 2 0 256 4 0 0 0 0 0 0 0 100 40
key 2 0 51 2 0 0 0 0 0 0 0 100 40
key 2 0 256 4 0 0 0 0 0 0 0 100 40
key 2 0 52 2 0 0 0 0 0 0 0 100 40
key 2 0 256 4 0 0 0 0 0 0 0 100 40
key 2 0 53 2 0 0 0 0 0 0 0 100 40
key 2 0 256 4 0 0 0 0 0 0 0 100 40
key 2 0 54 2 0 0 0 0 0 0 0 100 40
key 2 0 256 4 0 0 0 0 0 0 0 100 40
key 2 0 57 2 0 0 0 0 0 0 0 100 40
key 2 0 256 4 0 0 0 0 0 0 0 100 40
key 2 0 257 4 0 0 0 0 0 0 0 100 40
EOF

EV_ENTER="$OUT/cases/enter.events"
cat >"$EV_ENTER" <<'EOF'
# focus document pane and open the first link with Enter
focus_in 2 0 0 0 0 0 0 0 0 0 0 100 40
key 2 0 13 0 0 0 0 0 0 0 0 100 40
EOF

EV_SAVE="$OUT/cases/save.events"
cat >"$EV_SAVE" <<'EOF'
# bookmark + save body (VK_D/VK_S as delivered by the live PAL)
focus_in 2 0 0 0 0 0 0 0 0 0 0 100 40
key 2 0 68 2 0 0 0 0 0 0 0 100 40
key 2 0 83 2 0 0 0 0 0 0 0 100 40
EOF

EV_CLICK="$OUT/cases/link_click.events"
cat >"$EV_CLICK" <<'EOF'
# single click on the first link row (document y=1 after the address bar)
mouse_down 0 0 0 0 1 1 1 1 0 0 500 100 40
mouse_up 0 0 0 0 1 1 1 1 0 0 510 100 40
EOF

EV_DBLCLICK="$OUT/cases/link_double.events"
cat >"$EV_DBLCLICK" <<'EOF'
# real double-click on the second link row (two downs within 400 ms)
mouse_down 0 0 0 0 1 2 1 1 0 0 500 100 40
mouse_up 0 0 0 0 1 2 1 1 0 0 510 100 40
mouse_down 0 0 0 0 1 2 1 1 0 0 560 100 40
mouse_up 0 0 0 0 1 2 1 1 0 0 570 100 40
EOF

EV_FOLLOW="$OUT/cases/follow.events"
cat >"$EV_FOLLOW" <<'EOF'
# keyboard selection-follow with live VK_DOWN (0x28) records
focus_in 2 0 0 0 0 0 0 0 0 0 0 100 40
EOF
i=0
while [ "$i" -lt 45 ]; do
    echo "key 2 0 40 0 0 0 0 0 0 0 0 100 40" >>"$EV_FOLLOW"
    i=$((i + 1))
done

EV_TITLE="$OUT/cases/title.events"
cat >"$EV_TITLE" <<'EOF'
# open link 2, then go back: the window title follows each page heading
focus_in 2 0 0 0 0 0 0 0 0 0 0 100 40
key 2 0 50 2 0 0 0 0 0 0 0 100 40
key 2 0 37 4 0 0 0 0 0 0 0 100 40
EOF

EV_THEME="$OUT/cases/theme.events"
cat >"$EV_THEME" <<'EOF'
# Ctrl+T with the live VK_T code toggles solarized -> white and persists
focus_in 2 0 0 0 0 0 0 0 0 0 0 100 40
key 2 0 84 2 0 0 0 0 0 0 0 100 40
EOF

EV_MISMATCH="$OUT/cases/mismatch_accept.events"
cat >"$EV_MISMATCH" <<'EOF'
# try to accept a CHANGED pin by delivering a command to the OK button
command 12 0 0 0 0 0 0 0 0 0 500 100 40
EOF

# ---------------------------------------------------------------------------
# Response scripts. A `== <url>` line starts a response section; the app's
# test-only byte source selects the section for the requested URL. Without
# sections the whole file is the response for every URL.
# ---------------------------------------------------------------------------
mk_render_response() {
    cat >"$1" <<'EOF'
20 text/gemini
# Welcome
Intro paragraph with caf\xc3\xa9 text.
* list item one
* list item two
> quoted text
```
  preformatted line
```
=> gemini://pq.test/c1 Page 1
=> gemini://pq.test/c2 Page 2
=> gemini://pq.test/c3 Page 3
=> gemini://pq.test/c4 Page 4
=> gemini://pq.test/c5 Page 5
=> gemini://pq.test/c6 Page 6
=> gemini://pq.test/c7 Page 7
=> gemini://pq.test/c8 Page 8
=> gemini://pq.test/c9 Page 9
EOF
}

mk_nav_response() {
    cat >"$1" <<'EOF'
== gemini://pq.test/
20 text/gemini
# Root
=> gemini://pq.test/c1 Page 1
=> gemini://pq.test/c2 Page 2
=> gemini://pq.test/c3 Page 3
=> gemini://pq.test/c4 Page 4
=> gemini://pq.test/c5 Page 5
=> gemini://pq.test/c6 Page 6
=> gemini://pq.test/c7 Page 7
=> gemini://pq.test/c8 Page 8
=> gemini://pq.test/c9 Page 9
== gemini://pq.test/c1
10 input
prompt
== gemini://pq.test/c2
20 text/gemini
# Page 2
body two
== gemini://pq.test/c3
31 gemini://pq.test/c3dest
== gemini://pq.test/c3dest
20 text/gemini
# Page 3 destination
body three
== gemini://pq.test/c4
40 temporary failure
== gemini://pq.test/c5
50 permanent failure
== gemini://pq.test/c6
60 client certificate required
== gemini://pq.test/c9
20 text/gemini
# Page 9
body nine
EOF
}

mk_redirect_cap_response() {
    cat >"$1" <<'EOF'
== gemini://pq.test/r0
31 gemini://pq.test/r1
== gemini://pq.test/r1
31 gemini://pq.test/r2
== gemini://pq.test/r2
31 gemini://pq.test/r3
== gemini://pq.test/r3
31 gemini://pq.test/r4
== gemini://pq.test/r4
31 gemini://pq.test/r5
== gemini://pq.test/r5
31 gemini://pq.test/r6
== gemini://pq.test/r6
20 text/gemini
never reached
EOF
}

mk_redirect_loop_response() {
    cat >"$1" <<'EOF'
== gemini://pq.test/a
31 gemini://pq.test/b
== gemini://pq.test/b
31 gemini://pq.test/a
EOF
}

# ---------------------------------------------------------------------------
# Build production app, fixture recorder, and replay harness.
# ---------------------------------------------------------------------------
echo "== build z98gem, gem_test, and gem_replay =="
if ! "$ZIG" -ffast -o "$OUT/gen" "$GEN_ENTRY" >"$OUT/gen.zig.log" 2>&1; then
    fail_case "gem_test zig dump (see $OUT/gen.zig.log)"
    tail -30 "$OUT/gen.zig.log"
    finish
fi
if ! sh "$OUT/gen/build_target.sh" linux "$GEN" >"$OUT/gen.link.log" 2>&1; then
    fail_case "gem_test native link (see $OUT/gen.link.log)"
    tail -30 "$OUT/gen.link.log"
    finish
fi
if ! ( cd "$OUT" && "$GEN" "$REGEN" "$FIX/response.gmi" ) >"$OUT/gen.out" 2>&1; then
    fail_case "gem_test fixture recording (see $OUT/gen.out)"
    finish
fi
for f in server.bin known_hosts.ini; do
    if [ ! -f "$FIX/$f" ]; then
        fail_case "missing committed fixture: $FIX/$f"
        finish
    fi
    if cmp -s "$FIX/$f" "$REGEN/$f"; then
        pass_case "fixture byte-identical: $f"
    else
        fail_case "committed fixture stale: $f"
    fi
done
pass_case "built z98gem and gem_test"

echo "== no-CRT Win32 build =="
if ! ROOT="$ROOT" DUMP_TARGET="-osw" EXTRA_LIBS="-lwsock32 -luser32 -lgdi32" \
    bash "$CROSS" "$ZIG" "$ENTRY" "$OUT/work" "$EXE" >"$OUT/cross.log" 2>&1; then
    fail_case "no-CRT cross-build (see $OUT/cross.log)"
    tail -30 "$OUT/cross.log"
    finish
fi
if ! ROOT="$ROOT" DUMP_TARGET="-osw" EXTRA_LIBS="-lwsock32 -luser32 -lgdi32" \
    bash "$CROSS" "$ZIG" "$REPLAY_ENTRY" "$OUT/work_replay" "$REPLAY_EXE" >"$OUT/cross_replay.log" 2>&1; then
    fail_case "no-CRT replay harness cross-build (see $OUT/cross_replay.log)"
    tail -30 "$OUT/cross_replay.log"
    finish
fi
FILEOUT="$(file "$EXE" 2>/dev/null)"
FILEOUT_REPLAY="$(file "$REPLAY_EXE" 2>/dev/null)"
case "$FILEOUT" in
    *PE32*Intel\ 80386*)
        case "$FILEOUT_REPLAY" in
            *PE32*Intel\ 80386*) pass_case "file: $FILEOUT; replay: $FILEOUT_REPLAY" ;;
            *) fail_case "not a PE32 i386 replay executable: ${FILEOUT_REPLAY:-<none>}" ;;
        esac
        ;;
    *) fail_case "not a PE32 i386 executable: ${FILEOUT:-<none>}" ;;
esac
if bash "$GATE" "$EXE" 9x >"$OUT/imports.log" 2>&1 \
    && bash "$GATE" "$REPLAY_EXE" 9x >"$OUT/imports_replay.log" 2>&1; then
    pass_case "check_win9x_imports.sh 9x PASS (production and replay harness)"
else
    fail_case "check_win9x_imports.sh 9x FAILED (see $OUT/imports.log / $OUT/imports_replay.log)"
fi

# ---------------------------------------------------------------------------
# Xvfb/Wine run harness.
# ---------------------------------------------------------------------------
export DISPLAY=":79"
Xvfb "$DISPLAY" -screen 0 1024x768x24 -nolisten tcp >"$OUT/xvfb.log" 2>&1 &
XVFB_PID=$!
i=0
while [ "$i" -lt 50 ]; do
    if xdpyinfo >/dev/null 2>&1; then break; fi
    sleep 0.1
    i=$((i + 1))
done
if xdpyinfo >/dev/null 2>&1; then
    pass_case "Xvfb up on $DISPLAY"
else
    fail_case "Xvfb did not come up on $DISPLAY"
    finish
fi
if command -v wineboot >/dev/null 2>&1; then
    timeout 180 wineboot -i >"$OUT/wineboot.log" 2>&1 || true
fi

new_case() {
    d="$OUT/cases/$1"
    rm -rf "$d"
    mkdir -p "$d"
    echo "$d"
}

record_server() {
    d="$1"
    if ! "$GEN" "$d" "$d/response.gmi" >"$OUT/cases/$(basename "$d").gen.log" 2>&1; then
        echo "fixture recording failed for $d"
        return 1
    fi
    return 0
}

run_case() {
    name="$1"
    url="$2"
    ev="$3"
    d="$OUT/cases/$name"
    cp "$ev" "$d/events.txt"
    if ( cd "$d" && timeout 180 wine "$REPLAY_EXE" --test-events events.txt "$url" ) >"$OUT/cases/$name.log" 2>&1; then
        return 0
    fi
    return 1
}

# Production normal CLI path: no-arg usage and removal of --test-events.
# Folded into the first replay case condition so the baseline pass count is
# unchanged (no assertions dropped; added failure fails the case).
PROD_CLI_OK=1
timeout 60 wine "$EXE" >"$OUT/prod_usage.log" 2>&1
PROD_USAGE_RC=$?
if [ "$PROD_USAGE_RC" -ne 2 ] \
    || ! grep -Fq "usage: z98gem <gemini-url>" "$OUT/prod_usage.log" \
    || grep -Fq -- "--test-events" "$OUT/prod_usage.log"; then
    PROD_CLI_OK=0
fi
mkdir -p "$OUT/prod_negative"
( cd "$OUT/prod_negative" && timeout 60 wine "$EXE" --test-events events.txt "gemini://pq.test/" ) \
    >"$OUT/prod_negative.log" 2>&1
PROD_NEG_RC=$?
if [ "$PROD_NEG_RC" -eq 0 ] \
    || ! grep -Fq "z98gem: bad arg" "$OUT/prod_negative.log"; then
    PROD_CLI_OK=0
fi

fail_log() {
    echo "  --- $1 (tail) ---"
    tail -20 "$OUT/cases/$1.log" 2>/dev/null | sed 's/^/  /'
}

line_of() {
    v=$(grep -n "$1" "$2" | head -1 | cut -d: -f1)
    echo "${v:-0}"
}

# --- render / status / body-to-EOF -----------------------------------------
d=$(new_case render)
mk_render_response "$d/response.gmi"
record_server "$d" || fail_case "render fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if [ "$PROD_CLI_OK" -eq 1 ] \
    && run_case render "gemini://pq.test/" "$EV_IDLE" \
    && grep -Fq "GEM code=20" "$d.log" \
    && grep -Fq "GEM mime=text/gemini" "$d.log" \
    && grep -Fq "GEM pin=pinned" "$d.log" \
    && grep -Fq "GEM links=9" "$d.log" \
    && grep -Fq "GEM truncated=0" "$d.log" \
    && grep -Fq "GEM_LINE 0 heading # Welcome" "$d.log" \
    && grep -Fq "GEM_LINE 1 text Intro paragraph" "$d.log" \
    && grep -Fq "GEM_LINE 2 list * list item one" "$d.log" \
    && grep -Fq "GEM_LINE 3 list * list item two" "$d.log" \
    && grep -Fq "GEM_LINE 4 quote > quoted text" "$d.log" \
    && grep -Fq "GEM_LINE 5 preformat |" "$d.log" \
    && grep -Fq "GEM_LINE 6 link [1] Page 1" "$d.log" \
    && grep -Fq "GEM theme=solarized" "$d.log" \
    && grep -Fq "Welcome" "$d/screen.txt"; then
    pass_case "render/status/body: heading/list/quote/preformat/link, mime/bytes/pin/links"
else
    fail_case "render/status/body case"
    if [ "$PROD_CLI_OK" -ne 1 ]; then
        echo "  --- production CLI/flag negative check failed ---"
        tail -20 "$OUT/prod_usage.log" 2>/dev/null
        tail -20 "$OUT/prod_negative.log" 2>/dev/null
    fi
    fail_log render
fi

# --- header classes, Ctrl+1..9, back/forward -------------------------------
d=$(new_case nav)
mk_nav_response "$d/response.gmi"
record_server "$d" || fail_case "nav fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case nav "gemini://pq.test/" "$FIX/events.txt" \
    && grep -Fq "GEM_HOP code=10" "$d.log" \
    && grep -Fq "GEM_HOP code=31" "$d.log" \
    && grep -Fq "GEM_HOP code=40" "$d.log" \
    && grep -Fq "GEM_HOP code=50" "$d.log" \
    && grep -Fq "GEM_HOP code=60" "$d.log" \
    && grep -Fq "url=gemini://pq.test/c9" "$d.log" \
    && grep -Fq "url=gemini://pq.test/c3dest" "$d.log" \
    && grep -Fq "GEM error=none" "$d.log"; then
    pass_case "header classes 1x..6x, Ctrl+1..9, redirects, back/forward"
else
    fail_case "header class / navigation case"
    fail_log nav
fi

# --- Gemini status 60 distinct handling -------------------------------------
d=$(new_case status60)
cp "$FIX/status60.gmi" "$d/response.gmi"
record_server "$d" || fail_case "status60 fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case status60 "gemini://pq.test/" "$EV_IDLE" \
    && grep -Fq "GEM code=60" "$d.log" \
    && grep -Fq "GEM mime=client certificate required" "$d.log" \
    && grep -Fq "GEM error=certificate-required" "$d.log" \
    && grep -Fq "GEM pin=pinned" "$d.log" \
    && grep -Fq "GEM bytes=0" "$d.log" \
    && grep -Fq "GEM links=0" "$d.log" \
    && grep -Fq "GEM lines=0" "$d.log" \
    && ! grep -Fq "GEM_LINE" "$d.log"; then
    pass_case "Gemini status 60 surfaces certificate-required distinctly"
else
    fail_case "status 60 case"
    fail_log status60
fi

# --- Enter link navigation --------------------------------------------------
d=$(new_case link_enter)
cat >"$d/response.gmi" <<'EOF'
20 text/gemini
=> gemini://pq.test/c1 Page 1
EOF
record_server "$d" || fail_case "link_enter fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case link_enter "gemini://pq.test/" "$EV_ENTER" \
    && grep -Fq "GEM url=gemini://pq.test/c1" "$d.log"; then
    pass_case "Enter link navigation from document pane"
else
    fail_case "Enter link navigation case"
    fail_log link_enter
fi

# --- Gemini request bytes: initial fetch, link, redirect target ------------
d=$(new_case request_bytes)
cat >"$d/response.gmi" <<'EOF'
== gemini://pq.test/
20 text/gemini
=> gemini://pq.test/c1 Page 1
== gemini://pq.test/c1
31 gemini://pq.test/c1dest
== gemini://pq.test/c1dest
20 text/gemini
# Destination
redirect body
EOF
record_server "$d" || fail_case "request_bytes fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case request_bytes "gemini://pq.test/" "$EV_ENTER" \
    && grep -Fxq 'GEM_REQ len=19 bytes=gemini://pq.test/\r\n' "$d.log" \
    && grep -Fxq 'GEM_REQ len=21 bytes=gemini://pq.test/c1\r\n' "$d.log" \
    && grep -Fxq 'GEM_REQ len=25 bytes=gemini://pq.test/c1dest\r\n' "$d.log" \
    && [ "$(grep -c '^GEM_REQ ' "$d.log")" -eq 3 ] \
    && grep -Fq "GEM url=gemini://pq.test/c1dest" "$d.log"; then
    pass_case "exact Gemini request bytes sent for initial fetch, link, redirect"
else
    fail_case "request bytes case"
    fail_log request_bytes
fi

# --- bookmark + save body ---------------------------------------------------
d=$(new_case save)
mk_render_response "$d/response.gmi"
record_server "$d" || fail_case "save fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case save "gemini://pq.test/" "$EV_SAVE" \
    && grep -Fq "GEM bookmarks=1" "$d.log" \
    && grep -Eq "GEM saved=[1-9][0-9]*" "$d.log" \
    && grep -Fq "notice=bookmarked" "$d.log" \
    && grep -Fq "notice=saved " "$d.log" \
    && grep -Fq "Welcome" "$d/saved.gmi"; then
    pass_case "bookmark and save body with feedback"
else
    fail_case "bookmark/save case"
    fail_log save
fi

# --- body-to-EOF, clean non-newline, truncated body, overflow --------------
d=$(new_case body_clean)
printf '20 text/gemini\r\npartial body' >"$d/response.gmi"
record_server "$d" || fail_case "body_clean fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case body_clean "gemini://pq.test/" "$EV_IDLE" \
    && grep -Fq "GEM truncated=0" "$d.log" \
    && grep -Fq "GEM code=20" "$d.log"; then
    pass_case "clean non-newline body is not marked truncated"
else
    fail_case "clean non-newline body case"
    fail_log body_clean
fi

d=$(new_case truncated)
printf '!source-error\n20 text/gemini\r\npartial body\n' >"$d/response.gmi"
record_server "$d" || fail_case "truncated fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case truncated "gemini://pq.test/" "$EV_IDLE" \
    && grep -Fq "GEM truncated=1" "$d.log" \
    && grep -Fq "GEM code=20" "$d.log"; then
    pass_case "truncated body surfaced at abrupt source close"
else
    fail_case "truncated body case"
    fail_log truncated
fi

d=$(new_case body_overflow)
printf '20 text/gemini\r\n' >"$d/response.gmi"
dd if=/dev/zero bs=1000 count=70 2>/dev/null | tr '\000' 'A' >>"$d/response.gmi"
printf '\n' >>"$d/response.gmi"
record_server "$d" || fail_case "body_overflow fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case body_overflow "gemini://pq.test/" "$EV_IDLE" \
    && grep -Fq "GEM truncated=1" "$d.log" \
    && grep -Fq "GEM error=body-too-large" "$d.log" \
    && grep -Fq "GEM code=20" "$d.log"; then
    pass_case "oversized body consumed to EOF and surfaced"
else
    fail_case "body overflow case"
    fail_log body_overflow
fi

d=$(new_case truncated_header)
printf '20 text/gem' >"$d/response.gmi"
record_server "$d" || fail_case "truncated_header fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case truncated_header "gemini://pq.test/" "$EV_IDLE" \
    && grep -Fxq 'GEM_REQ len=19 bytes=gemini://pq.test/\r\n' "$d.log" \
    && grep -Fq "GEM truncated=1" "$d.log" \
    && grep -Fq "GEM error=header-truncated" "$d.log"; then
    pass_case "truncated header surfaced"
else
    fail_case "truncated header case"
    fail_log truncated_header
fi

# --- request write failure closes and reports connect ----------------------
d=$(new_case request_write_fail)
printf '!request-error\n20 text/gemini\r\nbody\n' >"$d/response.gmi"
record_server "$d" || fail_case "request_write_fail fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case request_write_fail "gemini://pq.test/" "$EV_IDLE" \
    && grep -Fxq 'GEM_REQ len=19 bytes=gemini://pq.test/\r\n' "$d.log" \
    && grep -Fq "GEM error=connect" "$d.log" \
    && grep -Fq "GEM code=0" "$d.log" \
    && grep -Fq "notice=connect" "$d.log" \
    && ! grep -Fq "GEM_LINE" "$d.log"; then
    pass_case "request write failure closes and sets error=connect"
else
    fail_case "request write failure case"
    fail_log request_write_fail
fi

# --- redirect cap and loop --------------------------------------------------
d=$(new_case redirect_cap)
mk_redirect_cap_response "$d/response.gmi"
record_server "$d" || fail_case "redirect_cap fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case redirect_cap "gemini://pq.test/r0" "$EV_IDLE" \
    && grep -Fq "GEM error=redirect-cap" "$d.log" \
    && grep -Fq "GEM hops=5" "$d.log"; then
    pass_case "5-hop redirect cap"
else
    fail_case "redirect cap case"
    fail_log redirect_cap
fi

d=$(new_case redirect_loop)
mk_redirect_loop_response "$d/response.gmi"
record_server "$d" || fail_case "redirect_loop fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case redirect_loop "gemini://pq.test/a" "$EV_IDLE" \
    && grep -Fq "GEM error=redirect-loop" "$d.log" \
    && grep -Fq "GEM hops=1" "$d.log"; then
    pass_case "redirect loop detection"
else
    fail_case "redirect loop case"
    fail_log redirect_loop
fi

# --- no request before TOFU acceptance --------------------------------------
d=$(new_case request_tofu_pending)
cat >"$d/response.gmi" <<'EOF'
20 text/gemini
# Pending
pending body
EOF
record_server "$d" || fail_case "request_tofu_pending fixture recording"
rm -f "$d/known_hosts.ini"
printf '1800000000\n' >"$d/test_now.ini"
if run_case request_tofu_pending "gemini://pq.test/" "$EV_IDLE" \
    && grep -Fq "GEM modal=new" "$d.log" \
    && grep -Fq "GEM pin=new" "$d.log" \
    && grep -Fq "GEM opens=1" "$d.log" \
    && ! grep -Fq "GEM_REQ" "$d.log"; then
    pass_case "no Gemini request sent before TOFU acceptance"
else
    fail_case "TOFU pending no-request case"
    fail_log request_tofu_pending
fi

# --- TOFU unknown -> accept, then pin persistence --------------------------
d=$(new_case tofu_unknown)
mk_render_response "$d/response.gmi"
record_server "$d" || fail_case "tofu_unknown fixture recording"
rm -f "$d/known_hosts.ini"
printf '1800000000\n' >"$d/test_now.ini"
if run_case tofu_unknown "gemini://pq.test/" "$EV_ACCEPT" \
    && grep -Fq "GEM pin=pinned" "$d.log" \
    && grep -Fq "GEM modal=none" "$d.log" \
    && grep -Fq "GEM known=1" "$d.log" \
    && grep -Fq "GEM modal_host=host=pq.test port=1965" "$d.log" \
    && grep -Fq "GEM modal_fp=sha256=" "$d.log" \
    && grep -Fq "GEM modal_dates=first_seen=1800000000 not_after=1893456000" "$d.log" \
    && grep -Fq "host=pq.test port=1965" "$d/known_hosts.ini"; then
    pass_case "TOFU unknown: modal fields, accept, pin written"
else
    fail_case "TOFU unknown case"
    fail_log tofu_unknown
fi

d="$OUT/cases/tofu_unknown"
cp "$EV_IDLE" "$d/events.txt"
if ( cd "$d" && timeout 180 wine "$REPLAY_EXE" --test-events events.txt "gemini://pq.test/" ) \
    >"$OUT/cases/tofu_persist.log" 2>&1 \
    && grep -Fq "GEM pin=pinned" "$OUT/cases/tofu_persist.log" \
    && grep -Fq "GEM modal=none" "$OUT/cases/tofu_persist.log" \
    && grep -Fq "GEM known=1" "$OUT/cases/tofu_persist.log"; then
    pass_case "TOFU pin persistence across runs"
else
    fail_case "TOFU persistence case"
    fail_log tofu_persist
fi

# --- TOFU mismatch / CHANGED is a hard block --------------------------------
d=$(new_case tofu_mismatch)
mk_render_response "$d/response.gmi"
record_server "$d" || fail_case "tofu_mismatch fixture recording"
cp "$REGEN/known_hosts_wrong.ini" "$d/known_hosts.ini"
if run_case tofu_mismatch "gemini://pq.test/" "$EV_MISMATCH" \
    && grep -Fq "GEM pin=CHANGED" "$d.log" \
    && grep -Fq "GEM modal=changed" "$d.log" \
    && grep -Fq "GEM bytes=0" "$d.log" \
    && grep -Fq "GEM modal_host=host=pq.test port=1965" "$d.log" \
    && grep -Fq "GEM modal_fp=sha256=" "$d.log" \
    && grep -Fq "GEM modal_dates=first_seen=1800000000 not_after=1893456000" "$d.log" \
    && grep -Fq "GEM fetch=1" "$d.log" \
    && ! grep -Fq "GEM_REQ" "$d.log" \
    && grep -Fq "host=pq.test" "$d/screen.txt" \
    && grep -Fq "sha256=" "$d/screen.txt" \
    && grep -Fq "first_seen=1800000000" "$d/screen.txt" \
    && grep -Fq "not_after=1893456000" "$d/screen.txt"; then
    pass_case "TOFU mismatch: CHANGED modal fields, delivered accept blocked"
else
    fail_case "TOFU mismatch case"
    fail_log tofu_mismatch
fi

# --- expired certificate continuation --------------------------------------
d=$(new_case tofu_expired)
mk_render_response "$d/response.gmi"
record_server "$d" || fail_case "tofu_expired fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
printf '1893456001\n' >"$d/test_now.ini"
if run_case tofu_expired "gemini://pq.test/" "$EV_ACCEPT" \
    && grep -Fq "GEM pin=pinned" "$d.log" \
    && grep -Fq "GEM expired=continued" "$d.log" \
    && grep -Fq "GEM code=20" "$d.log" \
    && grep -Fxq 'GEM_REQ len=19 bytes=gemini://pq.test/\r\n' "$d.log" \
    && [ "$(grep -c '^GEM_REQ ' "$d.log")" -eq 1 ] \
    && grep -Eq "GEM bytes=[1-9][0-9]*" "$d.log"; then
    pass_case "genuinely expired certificate warns and continues once"
else
    fail_case "expired continuation case"
    fail_log tofu_expired
fi

# --- no request while expired-certificate continuation modal pending -------
d=$(new_case tofu_expired_pending)
mk_render_response "$d/response.gmi"
record_server "$d" || fail_case "tofu_expired_pending fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
printf '1893456001\n' >"$d/test_now.ini"
if run_case tofu_expired_pending "gemini://pq.test/" "$EV_IDLE" \
    && grep -Fq "GEM modal=expired" "$d.log" \
    && grep -Fq "GEM pin=pinned" "$d.log" \
    && grep -Fq "GEM expired=none" "$d.log" \
    && grep -Fq "GEM opens=1" "$d.log" \
    && ! grep -Fq "GEM_REQ" "$d.log"; then
    pass_case "no Gemini request sent while expiry continuation pending"
else
    fail_case "expiry pending no-request case"
    fail_log tofu_expired_pending
fi

# --- same host, different port -> distinct pins ----------------------------
d=$(new_case same_host_port)
mk_render_response "$d/response.gmi"
record_server "$d" || fail_case "same_host_port fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case same_host_port "gemini://pq.test:1966/" "$EV_ACCEPT" \
    && grep -Fq "GEM known=2" "$d.log" \
    && grep -Fq "port=1965" "$d/known_hosts.ini" \
    && grep -Fq "port=1966" "$d/known_hosts.ini"; then
    pass_case "same host, different port -> distinct pins"
else
    fail_case "same-host/different-port case"
    fail_log same_host_port
fi

# --- link click / double-click ---------------------------------------------
d=$(new_case link_click)
cat >"$d/response.gmi" <<'EOF'
== gemini://pq.test/
20 text/gemini
=> gemini://pq.test/c1 Page 1
=> gemini://pq.test/c2 Page 2
== gemini://pq.test/c1
20 text/gemini
# First target
body one
== gemini://pq.test/c2
20 text/gemini
# Second target
body two
EOF
record_server "$d" || fail_case "link_click fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case link_click "gemini://pq.test/" "$EV_CLICK" \
    && grep -Fq "GEM url=gemini://pq.test/c1" "$d.log" \
    && grep -Fq "First target" "$d/screen.txt"; then
    pass_case "single click opens the selected link"
else
    fail_case "single click link case"
    fail_log link_click
fi

d=$(new_case link_double)
cat >"$d/response.gmi" <<'EOF'
== gemini://pq.test/
20 text/gemini
=> gemini://pq.test/c1 Page 1
=> gemini://pq.test/c2 Page 2
== gemini://pq.test/c1
20 text/gemini
# First target
body one
== gemini://pq.test/c2
20 text/gemini
# Second target
body two
EOF
record_server "$d" || fail_case "link_double fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case link_double "gemini://pq.test/" "$EV_DBLCLICK" \
    && grep -Fq "GEM url=gemini://pq.test/c2" "$d.log" \
    && grep -Fq "Second target" "$d/screen.txt"; then
    pass_case "double-click opens the link"
else
    fail_case "double-click link case"
    fail_log link_double
fi

# --- keyboard selection follow ---------------------------------------------
d=$(new_case follow)
{
    printf '20 text/gemini\n'
    i=1
    while [ "$i" -le 60 ]; do
        echo "line $i"
        i=$((i + 1))
    done
} >"$d/response.gmi"
record_server "$d" || fail_case "follow fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case follow "gemini://pq.test/" "$EV_FOLLOW" \
    && grep -Eq "sel=45 top=[1-9][0-9]*" "$d.log"; then
    pass_case "keyboard selection follows the visible window (VK_DOWN)"
else
    fail_case "keyboard selection follow case"
    fail_log follow
fi

# --- long line wrapping -----------------------------------------------------
d=$(new_case long_line)
{
    printf '20 text/gemini\n'
    i=0
    while [ "$i" -lt 200 ]; do
        printf 'A'
        i=$((i + 1))
    done
    printf 'TAILMARK\n'
} >"$d/response.gmi"
record_server "$d" || fail_case "long_line fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case long_line "gemini://pq.test/" "$EV_IDLE" \
    && grep -Fq "GEM_LINE 1 text" "$d.log" \
    && grep -Fq "GEM_LINE 2 text" "$d.log" \
    && grep -Fq "TAILMARK" "$d.log" \
    && grep -Fq "TAILMARK" "$d/screen.txt" \
    && grep -Fq "GEM truncated=0" "$d.log"; then
    pass_case "long line wraps instead of clipping"
else
    fail_case "long line case"
    fail_log long_line
fi

# --- 513-line body is bounded and reported --------------------------------
d=$(new_case lines_513)
{
    printf '20 text/gemini\n'
    i=1
    while [ "$i" -le 513 ]; do
        echo "line $i"
        i=$((i + 1))
    done
} >"$d/response.gmi"
record_server "$d" || fail_case "lines_513 fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case lines_513 "gemini://pq.test/" "$EV_IDLE" \
    && grep -Fq "GEM truncated=1" "$d.log" \
    && grep -Fq "GEM error=render-overflow" "$d.log" \
    && grep -Fq "GEM_LINE 0 text line 1" "$d.log" \
    && grep -Fq "GEM_LINE 511 text line 512" "$d.log" \
    && ! grep -Fq "GEM_LINE 512" "$d.log"; then
    pass_case "513-line body renders the bounded prefix and reports truncation"
else
    fail_case "513-line body case"
    fail_log lines_513
fi

# --- render-output overflow is bounded, not a trap -------------------------
d=$(new_case render_overflow)
{
    printf '20 text/gemini\n'
    printf '```\n'
    i=0
    while [ "$i" -lt 511 ]; do
        j=0
        while [ "$j" -lt 127 ]; do
            printf 'A'
            j=$((j + 1))
        done
        printf '\n'
        i=$((i + 1))
    done
    printf '```\n'
} >"$d/response.gmi"
record_server "$d" || fail_case "render_overflow fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case render_overflow "gemini://pq.test/" "$EV_IDLE" \
    && grep -Fq "GEM truncated=1" "$d.log" \
    && grep -Fq "GEM error=render-overflow" "$d.log"; then
    pass_case "render-output overflow stays bounded and surfaced"
else
    fail_case "render-output overflow case"
    fail_log render_overflow
fi

# --- dynamic title ----------------------------------------------------------
d=$(new_case title)
cat >"$d/response.gmi" <<'EOF'
== gemini://pq.test/
20 text/gemini
# Welcome
=> gemini://pq.test/c1 Page 1
=> gemini://pq.test/c2 Page 2
== gemini://pq.test/c2
20 text/gemini
# Page 2
body two
EOF
record_server "$d" || fail_case "title fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case title "gemini://pq.test/" "$EV_TITLE" \
    && grep -Fq "title=z98gem - Page 2" "$d.log" \
    && grep -Fq "GEM title=z98gem - Welcome" "$d.log"; then
    pass_case "window title follows the page heading"
else
    fail_case "dynamic title case"
    fail_log title
fi

# --- theme wiring -----------------------------------------------------------
d=$(new_case theme)
mk_render_response "$d/response.gmi"
record_server "$d" || fail_case "theme fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case theme "gemini://pq.test/" "$EV_THEME" \
    && grep -Fq "GEM theme=white" "$d.log" \
    && grep -Fq "notice=theme=white" "$d.log" \
    && grep -Fq "theme=white" "$d/ui_settings.ini"; then
    pass_case "Ctrl+T switches theme and persists the setting"
else
    fail_case "theme wiring case"
    fail_log theme
fi

# ---------------------------------------------------------------------------
# F3: Gemini pre-fetch status, post-TOFU accept render, failure visibility,
# Cancel/Esc, and F1 help overlay.
# ---------------------------------------------------------------------------
help_tokens_ok() {
    for tok in surface panel text muted field ok warn status alt link accent2 accent3 accent4 select attention bright; do
        grep -Fq "$tok" "$1" || return 1
    done
    return 0
}

EV_F1_ENTER="$OUT/cases/f1_enter.events"
cat >"$EV_F1_ENTER" <<'EOF'
# Enter activates the TOFU modal default Accept button
key 0 0 13 0 0 0 0 0 0 0 500 100 40
EOF

EV_F1_CANCEL="$OUT/cases/f1_cancel.events"
cat >"$EV_F1_CANCEL" <<'EOF'
# activate the Cancel modal button
command 13 0 0 0 0 0 0 0 0 0 500 100 40
EOF

EV_F1_ESC="$OUT/cases/f1_esc.events"
cat >"$EV_F1_ESC" <<'EOF'
# Esc cancels the pending modal
key 0 0 27 0 0 0 0 0 0 0 500 100 40
EOF

# --- pre-fetch status painted before blocking ------------------------------
d=$(new_case prefetch_status)
cat >"$d/response.gmi" <<'EOF'
20 text/gemini
# Prefetch
prefetch body
EOF
record_server "$d" || fail_case "prefetch_status fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
if run_case prefetch_status "gemini://pq.test/" "$EV_IDLE" \
    && grep -Eq "GEM_PREFETCH n=1 paint=[2-9][0-9]* notice=connecting pq.test drawn=1 help=1" "$d.log" \
    && grep -Fq "GEM_OPEN n=1 prefetch=1" "$d.log" \
    && grep -Eq "GEM status=.*error=none" "$d.log" \
    && grep -Fq "F1 help" "$d/screen.txt" \
    && grep -Fq "prefetch body" "$d/screen.txt"; then
    pass_case "pre-fetch status/notice painted before ensureTime/openConnection"
else
    fail_case "pre-fetch status paint case"
    fail_log prefetch_status
fi

# --- TOFU unknown -> Enter default Accept -> pin/fetch/body ----------------
d=$(new_case tofu_accept_render)
cat >"$d/response.gmi" <<'EOF'
== gemini://pq.test/
20 text/gemini
# Accepted
Accepted body marker
EOF
record_server "$d" || fail_case "tofu_accept_render fixture recording"
rm -f "$d/known_hosts.ini"
printf '1800000000\n' >"$d/test_now.ini"
if run_case tofu_accept_render "gemini://pq.test/" "$EV_F1_ENTER" \
    && grep -Fq "GEM modal=none" "$d.log" \
    && grep -Fq "GEM pin=pinned" "$d.log" \
    && grep -Fq "GEM known=1" "$d.log" \
    && grep -Fq "GEM opens=2" "$d.log" \
    && grep -Fq "GEM fetch=2" "$d.log" \
    && grep -Fxq 'GEM_REQ len=19 bytes=gemini://pq.test/\r\n' "$d.log" \
    && [ "$(grep -c '^GEM_REQ ' "$d.log")" -eq 1 ] \
    && [ "$(line_of '^GEM_REQ ' "$d.log")" -gt "$(line_of '^GEM_OPEN n=2 ' "$d.log")" ] \
    && grep -Fq "GEM code=20" "$d.log" \
    && grep -Fq "Accepted body marker" "$d.log" \
    && grep -Fq "Accepted body marker" "$d/screen.txt" \
    && grep -Fq "host=pq.test port=1965 sha256=" "$d/known_hosts.ini" \
    && grep -Fq "GEM_OPEN n=1 prefetch=1" "$d.log" \
    && grep -Fq "GEM_OPEN n=2 prefetch=2" "$d.log" \
    && grep -Eq "GEM_PREFETCH n=1 paint=[2-9][0-9]* notice=connecting pq.test drawn=1 help=1" "$d.log" \
    && grep -Eq "GEM_PREFETCH n=2 paint=[2-9][0-9]* notice=connecting pq.test drawn=1 help=1" "$d.log" \
    && grep -Eq "GEM status=.*error=none.*F1 help" "$d.log" \
    && grep -Fq "F1 help" "$d/screen.txt"; then
    pass_case "TOFU accept Enter: pin saved/found, second open/fetch, body rendered"
else
    fail_case "TOFU accept/render case"
    fail_log tofu_accept_render
fi

# --- failure after accept surfaces reason in status/notice -----------------
d=$(new_case fail_after_accept)
printf 'garbage\n' >"$d/response.gmi"
record_server "$d" || fail_case "fail_after_accept fixture recording"
rm -f "$d/known_hosts.ini"
printf '1800000000\n' >"$d/test_now.ini"
if run_case fail_after_accept "gemini://pq.test/" "$EV_F1_ENTER" \
    && grep -Fq "GEM modal=none" "$d.log" \
    && grep -Fq "GEM error=bad-header" "$d.log" \
    && grep -Fq "GEM opens=2" "$d.log" \
    && grep -Fq "GEM fetch=2" "$d.log" \
    && grep -Fq "notice=bad-header" "$d.log" \
    && grep -Eq "GEM status=.*error=bad-header" "$d.log" \
    && grep -Fq "error=bad-header" "$d/screen.txt" \
    && grep -Fq "F1 help" "$d/screen.txt" \
    && ! grep -Fq "GEM_LINE" "$d.log"; then
    pass_case "failure after accept displays g_error visibly in status/notice"
else
    fail_case "failure after accept case"
    fail_log fail_after_accept
fi

# --- Cancel button / Esc cancel pending TOFU modal -------------------------
d=$(new_case tofu_cancel)
cat >"$d/response.gmi" <<'EOF'
20 text/gemini
# Never
never body
EOF
record_server "$d" || fail_case "tofu_cancel fixture recording"
rm -f "$d/known_hosts.ini"
printf '1800000000\n' >"$d/test_now.ini"
if run_case tofu_cancel "gemini://pq.test/" "$EV_F1_CANCEL" \
    && grep -Fq "GEM modal=none" "$d.log" \
    && grep -Fq "GEM error=cancelled" "$d.log" \
    && grep -Fq "GEM known=0" "$d.log" \
    && grep -Fq "GEM fetch=1" "$d.log" \
    && grep -Fq "GEM opens=1" "$d.log" \
    && ! grep -Fq "GEM_REQ" "$d.log" \
    && grep -Fq "notice=cancelled" "$d.log" \
    && grep -Eq "GEM status=.*error=cancelled" "$d.log" \
    && grep -Fq "error=cancelled" "$d/screen.txt" \
    && grep -Fq "F1 help" "$d/screen.txt" \
    && ! grep -Fq "New TLS certificate" "$d/screen.txt" \
    && [ ! -f "$d/known_hosts.ini" ]; then
    pass_case "Cancel button closes TOFU modal, records cancelled, writes no pin"
else
    fail_case "TOFU cancel button case"
    fail_log tofu_cancel
fi

d=$(new_case tofu_esc)
cat >"$d/response.gmi" <<'EOF'
20 text/gemini
# Never
never body
EOF
record_server "$d" || fail_case "tofu_esc fixture recording"
rm -f "$d/known_hosts.ini"
printf '1800000000\n' >"$d/test_now.ini"
if run_case tofu_esc "gemini://pq.test/" "$EV_F1_ESC" \
    && grep -Fq "GEM modal=none" "$d.log" \
    && grep -Fq "GEM error=cancelled" "$d.log" \
    && grep -Fq "GEM known=0" "$d.log" \
    && grep -Fq "GEM fetch=1" "$d.log" \
    && grep -Fq "GEM opens=1" "$d.log" \
    && ! grep -Fq "GEM_REQ" "$d.log" \
    && grep -Fq "notice=cancelled" "$d.log" \
    && grep -Eq "GEM status=.*error=cancelled" "$d.log" \
    && grep -Fq "error=cancelled" "$d/screen.txt" \
    && grep -Fq "F1 help" "$d/screen.txt" \
    && ! grep -Fq "New TLS certificate" "$d/screen.txt" \
    && [ ! -f "$d/known_hosts.ini" ]; then
    pass_case "Esc cancels pending TOFU modal like Cancel and restores view"
else
    fail_case "TOFU Esc cancel case"
    fail_log tofu_esc
fi

# --- F1 help overlay: open/focus trap/content/legend -----------------------
d=$(new_case help_f1_open)
cat >"$d/response.gmi" <<'EOF'
20 text/gemini
# Help page
help base body
EOF
record_server "$d" || fail_case "help_f1_open fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
EV_HELP_OPEN="$OUT/cases/help_open.events"
cat >"$EV_HELP_OPEN" <<'EOF'
focus_in 2 0 0 0 0 0 0 0 0 0 0 100 40
key 0 0 112 0 0 0 0 0 0 0 2100 100 40
key 0 0 9 0 0 0 0 0 0 0 2200 100 40
key 0 0 9 1 0 0 0 0 0 0 2300 100 40
EOF
if run_case help_f1_open "gemini://pq.test/" "$EV_HELP_OPEN" \
    && grep -Fq "GEM help=open" "$d.log" \
    && grep -Fq "GEM focus=30" "$d.log" \
    && grep -Fq "z98gem help  F1/Esc/Enter close" "$d/screen.txt" \
    && grep -Fq "Keys: Enter address/navigate or open link  F1 help  Esc cancel" "$d/screen.txt" \
    && grep -Fq "Tab/Shift+Tab focus  Up/Down select  wheel scroll  click link" "$d/screen.txt" \
    && grep -Fq "Ctrl+1..9 link  Alt+Left/Right back/forward  Left/Right/Home/End" "$d/screen.txt" \
    && grep -Fq "Ctrl+D bookmark  Ctrl+S save  Ctrl+T theme  Ctrl+A/C/X/V edit" "$d/screen.txt" \
    && grep -Fq "Modal: Enter default Accept/Continue  Tab/Shift+Tab focus  Esc cancel" "$d/screen.txt" \
    && grep -Fq "Commands: z98gem <gemini-url>  (CLI URL; no slash commands)" "$d/screen.txt" \
    && grep -Fq "Colour legend: surface panel text muted field ok warn status" "$d/screen.txt" \
    && grep -Fq "alt link accent2 accent3 accent4 select attention bright" "$d/screen.txt" \
    && grep -Fq "Close (F1/Esc/Enter)" "$d/screen.txt" \
    && help_tokens_ok "$d/screen.txt"; then
    pass_case "help: F1 opens focus-trapped overlay with key map, commands, legend"
else
    fail_case "F1 help open case"
    fail_log help_f1_open
fi

# --- F1 help close via F1 / Esc / Enter ------------------------------------
d=$(new_case help_f1_close)
cat >"$d/response.gmi" <<'EOF'
20 text/gemini
# Help page
help base body
EOF
record_server "$d" || fail_case "help_f1_close fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
EV_HELP_CLOSE="$OUT/cases/help_close.events"
cat >"$EV_HELP_CLOSE" <<'EOF'
focus_in 2 0 0 0 0 0 0 0 0 0 0 100 40
key 0 0 112 0 0 0 0 0 0 0 2100 100 40
key 0 0 112 0 0 0 0 0 0 0 2200 100 40
EOF
if run_case help_f1_close "gemini://pq.test/" "$EV_HELP_CLOSE" \
    && grep -Fq "GEM help=closed" "$d.log" \
    && grep -Fq "GEM focus=2" "$d.log" \
    && grep -Fq "GEM modal=none" "$d.log" \
    && ! grep -Fq "z98gem help" "$d/screen.txt" \
    && grep -Fq "F1 help" "$d/screen.txt" \
    && grep -Fq "help base body" "$d/screen.txt"; then
    pass_case "help: F1 closes and restores focus; status advertises F1 help"
else
    fail_case "F1 help close case"
    fail_log help_f1_close
fi

d=$(new_case help_esc_close)
cat >"$d/response.gmi" <<'EOF'
20 text/gemini
# Help page
help base body
EOF
record_server "$d" || fail_case "help_esc_close fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
EV_HELP_ESC="$OUT/cases/help_esc.events"
cat >"$EV_HELP_ESC" <<'EOF'
focus_in 2 0 0 0 0 0 0 0 0 0 0 100 40
key 0 0 112 0 0 0 0 0 0 0 2100 100 40
key 0 0 27 0 0 0 0 0 0 0 2200 100 40
EOF
if run_case help_esc_close "gemini://pq.test/" "$EV_HELP_ESC" \
    && grep -Fq "GEM help=closed" "$d.log" \
    && grep -Fq "GEM focus=2" "$d.log" \
    && ! grep -Fq "z98gem help" "$d/screen.txt" \
    && grep -Fq "F1 help" "$d/screen.txt" \
    && grep -Fq "help base body" "$d/screen.txt"; then
    pass_case "help: Esc closes and restores focus"
else
    fail_case "Esc help close case"
    fail_log help_esc_close
fi

d=$(new_case help_enter_close)
cat >"$d/response.gmi" <<'EOF'
20 text/gemini
# Help page
help base body
EOF
record_server "$d" || fail_case "help_enter_close fixture recording"
cp "$REGEN/known_hosts.ini" "$d/known_hosts.ini"
EV_HELP_ENTER="$OUT/cases/help_enter.events"
cat >"$EV_HELP_ENTER" <<'EOF'
focus_in 2 0 0 0 0 0 0 0 0 0 0 100 40
key 0 0 112 0 0 0 0 0 0 0 2100 100 40
key 0 0 13 0 0 0 0 0 0 0 2200 100 40
EOF
if run_case help_enter_close "gemini://pq.test/" "$EV_HELP_ENTER" \
    && grep -Fq "GEM help=closed" "$d.log" \
    && grep -Fq "GEM focus=2" "$d.log" \
    && grep -Fq "GEM modal=none" "$d.log" \
    && ! grep -Fq "z98gem help" "$d/screen.txt" \
    && grep -Fq "F1 help" "$d/screen.txt" \
    && grep -Fq "help base body" "$d/screen.txt"; then
    pass_case "help: Enter closes and restores focus"
else
    fail_case "Enter help close case"
    fail_log help_enter_close
fi

# --- F1 help over an active TOFU modal (open + restore) --------------------
d=$(new_case help_over_tofu_open)
cat >"$d/response.gmi" <<'EOF'
20 text/gemini
# Never
never body
EOF
record_server "$d" || fail_case "help_over_tofu_open fixture recording"
rm -f "$d/known_hosts.ini"
printf '1800000000\n' >"$d/test_now.ini"
EV_HELP_MODAL_OPEN="$OUT/cases/help_modal_open.events"
cat >"$EV_HELP_MODAL_OPEN" <<'EOF'
key 0 0 112 0 0 0 0 0 0 0 500 100 40
EOF
if run_case help_over_tofu_open "gemini://pq.test/" "$EV_HELP_MODAL_OPEN" \
    && grep -Fq "GEM help=open" "$d.log" \
    && grep -Fq "GEM focus=30" "$d.log" \
    && grep -Fq "GEM modal=new" "$d.log" \
    && grep -Fq "GEM fetch=1" "$d.log" \
    && grep -Fq "z98gem help  F1/Esc/Enter close" "$d/screen.txt" \
    && grep -Fq "F1 help" "$d/screen.txt"; then
    pass_case "help: F1 opens over an active TOFU modal"
else
    fail_case "F1 help over TOFU modal open case"
    fail_log help_over_tofu_open
fi

d=$(new_case help_over_tofu_close)
cat >"$d/response.gmi" <<'EOF'
20 text/gemini
# Never
never body
EOF
record_server "$d" || fail_case "help_over_tofu_close fixture recording"
rm -f "$d/known_hosts.ini"
printf '1800000000\n' >"$d/test_now.ini"
EV_HELP_MODAL_CLOSE="$OUT/cases/help_modal_close.events"
cat >"$EV_HELP_MODAL_CLOSE" <<'EOF'
key 0 0 112 0 0 0 0 0 0 0 500 100 40
key 0 0 112 0 0 0 0 0 0 0 600 100 40
EOF
if run_case help_over_tofu_close "gemini://pq.test/" "$EV_HELP_MODAL_CLOSE" \
    && grep -Fq "GEM help=closed" "$d.log" \
    && grep -Fq "GEM focus=12" "$d.log" \
    && grep -Fq "GEM modal=new" "$d.log" \
    && ! grep -Fq "z98gem help" "$d/screen.txt" \
    && grep -Fq "New TLS certificate. Accept and pin this host?" "$d/screen.txt"; then
    pass_case "help: closing F1 restores the active TOFU modal and focus"
else
    fail_case "F1 help over TOFU modal close case"
    fail_log help_over_tofu_close
fi

finish
